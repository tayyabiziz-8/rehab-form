"""Findings for the measured and counted exercises (24 Nov; library in rehabform.exercises).

measured  one finding of kind "target": each repetition's top value against the physio's target.
          The measured number is quotable only when the trust table allows that angle for that
          exercise; the target and the repetition counts may always be quoted (they are not
          measurements of the body). status "ok" when the middle repetition reaches the target
          (within TOLERANCE), "error" otherwise.
counted   one finding of kind "count": repetitions (in the time limit, if any), seconds and pace.
          Always status "ok": counting judges nothing, so it never corrects.

Both return (findings, no_reps, skipped). ``skipped`` lists the exercise when the person was seen in
fewer than half of the frames (the caller shows the 'could not see you' message); ``no_reps`` is True
when the person was seen but no repetition was found.
"""
from __future__ import annotations

import numpy as np

from .angles import TrustTable
from .findings import MIN_VALID_FRACTION, Finding
from .session_features import FPS, count_reps, tier_signals

TOLERANCE_DEG = 5.0          # a repetition within 5 deg of the target counts as reaching it (lab error ~5 deg)
MIN_ARM_RAISE_DEG = 30.0     # smaller arm movements are not repetitions
MIN_BEND_DEG = 5.0
SLOWING_RATIO = 1.25         # second-half repetitions 25% slower than the first half -> "slowed down"

MEASURED = {
    "arm": {"measure": "arm_elevation", "min_amp": MIN_ARM_RAISE_DEG, "is_change": False},
    "bend": {"measure": "trunk_lean", "min_amp": MIN_BEND_DEG, "is_change": True},
}


def _rep_dicts(x: np.ndarray, reps: list) -> tuple[list[dict], list[float]]:
    tops = []
    for a, _p, b in reps:
        seg = x[a:b + 1]
        tops.append(float(np.nanmax(seg)) if np.isfinite(seg).any() else float("nan"))
    return ([{"start_s": round(a / FPS, 1), "end_s": round(b / FPS, 1),
              "peak": round(t, 3) if np.isfinite(t) else None} for (a, _p, b), t in zip(reps, tops)], tops)


def run_tier(bp: np.ndarray, exercise: str, spec: dict, target: float | None,
             trust: TrustTable) -> tuple[list[Finding], bool, list[str]]:
    sig = tier_signals(bp)
    kind = spec["signal"]
    x = sig[kind]
    if len(x) == 0 or np.isfinite(x).mean() < MIN_VALID_FRACTION:
        return [], False, [exercise]
    if spec["tier"] == "measured":
        return _measured(bp, exercise, spec, target, trust, sig, x)
    return _counted(exercise, spec, sig, x)


def _measured(bp, exercise, spec, target, trust, sig, x):
    cfg = MEASURED[spec["signal"]]
    reps = count_reps(x, min_sep_s=1.5, min_amp=cfg["min_amp"])
    if spec["signal"] == "bend":
        # repetitions from the raised arm too (a weak bend is still a repetition); keep whichever finds more
        arm_reps = count_reps(sig["arm"], min_sep_s=1.5, min_amp=MIN_ARM_RAISE_DEG) if np.isfinite(sig["arm"]).any() else []
        if len(arm_reps) > len(reps):
            reps = arm_reps
    if not reps:
        return [], True, []
    rep_list, tops = _rep_dicts(x, reps)
    ok_tops = [t for t in tops if np.isfinite(t)]
    if not ok_tops:
        return [], True, []
    value = float(np.median(ok_tops))
    reached = int(sum(t >= target - TOLERANCE_DEG for t in ok_tops))
    status = "ok" if value >= target - TOLERANCE_DEG else "error"
    d = trust.decide(cfg["measure"], exercise, value_deg=value)
    quotable = d.mode == "range" or (d.mode == "relative" and cfg["is_change"])
    k = int(np.nanargmin([t if np.isfinite(t) else np.inf for t in tops]))
    a, _p, b = reps[k]
    if spec["signal"] == "arm":
        sides = sig["arm_sides"]
        one = sides[0] if len(sides) == 1 else None
        side = {"l": "left", "r": "right"}[one] if one else None
        body_part = {"l": "LeftArm", "r": "RightArm"}[one] if one else "BothArms"
        what = f"your {side} arm" if side else "your arms"
        label = f"height of {what}"
        advice = {"error": f"lift {what} a little higher", "ok": f"{what} reached your target height"}
    else:
        side, body_part = None, "Spine"
        label = "sideways bend of your upper body"
        advice = {"error": "bend your upper body a little further to the side",
                  "ok": "your upper body bent as far as your target"}
    return [Finding(
        id="F1", detector=f"{exercise}_target", exercise=exercise, status=status,
        issue=f"{label} against the target your physio set", advice=advice[status], body_part=body_part,
        side=side, feature=f"tier_{spec['signal']}", measure_label=label, unit="°", quotable=quotable,
        value=float(int(round(value))) if quotable else None, typical=None, threshold=None, severity=None,
        start_s=round(a / FPS, 1), end_s=round(b / FPS, 1), trust_mode=d.mode, trust_note=d.note,
        evidence={"tier": "measured", "tolerance_deg": TOLERANCE_DEG, "trust": d.evidence,
                  "median_top_deg": round(value, 1)},
        window_source="worst_rep" if len(reps) >= 2 else "peak", reps=rep_list,
        kind="target", target=float(int(round(target))), counts={"reps": len(ok_tops), "reached": reached},
    )], False, []


def _counted(exercise, spec, sig, x):
    reps = count_reps(x, min_sep_s=spec.get("min_sep_s", 1.5), min_amp=spec.get("min_amp", 0.0))
    if not reps:
        return [], True, []
    # the clock starts when the first repetition starts to rise (not at the first frame of the video)
    from .session_features import _smooth
    sm = _smooth(x)
    a0, p0, _b0 = reps[0]
    base = float(np.nanmin(sm[a0:p0 + 1]))
    rise = np.flatnonzero(sm[a0:p0 + 1] > base + 0.1 * (sm[p0] - base))
    start = a0 + int(rise[0]) if rise.size else a0
    limit = spec.get("time_limit_s")
    if limit:
        counted = [r for r in reps if r[1] <= start + limit * FPS]
        seconds = int(round(min(limit, (len(x) - start) / FPS)))
    else:
        counted = reps
        seconds = int(round((reps[-1][2] - start) / FPS))
    rep_list, _tops = _rep_dicts(x, counted)
    peaks = [p for _a, p, _b in counted]
    pace = None
    if len(peaks) >= 4:
        gaps = np.diff(peaks) / FPS
        half = len(gaps) // 2
        first, second = float(np.mean(gaps[:half])), float(np.mean(gaps[half:]))
        pace = "slowed" if second > SLOWING_RATIO * first else "steady"
    one, many = spec["noun"]
    n = len(counted)
    return [Finding(
        id="F1", detector=f"{exercise}_count", exercise=exercise, status="ok",
        issue="repetitions, time and pace", advice=f"you completed {n} {one if n == 1 else many}",
        body_part="Spine" if spec["signal"] == "turn" else "WholeBody", side=None,
        feature=f"tier_{spec['signal']}", measure_label={"hip_up": "hip height", "hip_down": "squat depth",
                                                         "turn": "turn of your upper body"}[spec["signal"]],
        unit="", quotable=False, value=None, typical=None, threshold=None, severity=None,
        start_s=round(start / FPS, 1), end_s=round(counted[-1][2] / FPS, 1), trust_mode="timing_only",
        trust_note="repetitions and timing only; no size is judged", evidence={"tier": "counted", "pace": pace,
                                                                              "time_limit_s": limit},
        window_source="count", reps=rep_list, kind="count",
        counts={"count": n, "seconds": seconds},
    )], False, []
