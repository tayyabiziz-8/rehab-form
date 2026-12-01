"""Recording-level features (what the detectors threshold) and the per-frame
series behind each one (where in time a finding happens).

Input: BlazePose (T, 33, 3) in pixel units, un-mirrored, sides fixed
(``rehabform.keraal_groups.load_blazepose_g12`` or the live app pipeline).

Every feature is either a validated measure from ``rehabform.angles`` or a
simple geometric ratio in shoulder widths. The definitions here are the ones
the thresholds in config/findings_thresholds.json were fitted on, so the
findings engine and the evaluation scripts must both use this module.
"""
from __future__ import annotations

import numpy as np

from .angles import compute_all

FPS = 10.0  # Keraal 1A/2A video and BlazePose rate
L_SH, R_SH, L_EL, R_EL, L_WR, R_WR, L_HIP, R_HIP = 11, 12, 13, 14, 15, 16, 23, 24


def _p(x: np.ndarray, q: float) -> float:
    x = x[np.isfinite(x)]
    return float(np.percentile(x, q)) if x.size else float("nan")


def _shoulder_width(P: np.ndarray) -> float:
    return float(np.nanmedian(np.linalg.norm(P[:, L_SH] - P[:, R_SH], axis=1)))


def _reaching_side(m: dict) -> str:
    p95 = {s: _p(m[f"arm_elevation_{s}"], 95) for s in "lr"}
    return max(p95, key=lambda s: p95[s] if np.isfinite(p95[s]) else -1e9)


def tier_signals(bp: np.ndarray, measures: dict | None = None) -> dict:
    """Per-frame signals for the measured and counted exercises (24 Nov; see rehabform.exercises).

      arm      elevation of the arm(s) that move (both: their mean), degrees
      bend     sideways trunk tilt away from the first second's posture, degrees
      hip_up   hip height above its median, in torso lengths (standing up = peaks)
      hip_down the opposite (squat depth = peaks)
      turn     1 - shoulder width / its 95th percentile (turning the upper body = peaks; no depth used)
    """
    m = measures if measures is not None else {k: v for k, (v, _ok) in compute_all(bp).items()}
    P = bp[..., :2]
    el = {s: m[f"arm_elevation_{s}"] for s in "lr"}
    moving = [s for s in "lr" if np.isfinite(_p(el[s], 95)) and _p(el[s], 95) > 45]
    if moving:
        arm = np.nanmean(np.stack([el[s] for s in moving]), axis=0) if len(moving) == 2 else el[moving[0]]
    else:
        arm = np.full(len(bp), np.nan)
    lean = m["trunk_lean"]
    lean0 = np.nanmedian(lean[: max(3, int(FPS))])
    mid_sh = (P[:, L_SH] + P[:, R_SH]) / 2
    mid_hip = (P[:, L_HIP] + P[:, R_HIP]) / 2
    torso = float(np.nanmedian(np.linalg.norm(mid_sh - mid_hip, axis=1)))
    hip_y = mid_hip[:, 1]
    hip_up = -(hip_y - np.nanmedian(hip_y)) / torso if torso > 0 else np.full(len(bp), np.nan)
    sw = np.linalg.norm(P[:, L_SH] - P[:, R_SH], axis=1)
    ref = _p(sw, 95)
    turn = 1 - sw / ref if np.isfinite(ref) and ref > 0 else np.full(len(bp), np.nan)
    return {"arm": arm, "arm_sides": moving, "bend": np.abs(lean - lean0), "hip_up": hip_up,
            "hip_down": -hip_up, "turn": turn}


def series(bp: np.ndarray, measures: dict | None = None) -> dict[str, np.ndarray]:
    """Per-frame series, one per feature family (keys = feature names they feed)."""
    m = measures if measures is not None else {k: v for k, (v, _ok) in compute_all(bp).items()}
    P = bp[..., :2]
    sw = _shoulder_width(P)
    hi = _reaching_side(m)
    lo = "r" if hi == "l" else "l"
    T = len(bp)
    lean = m["trunk_lean"]
    # rest posture = the first second (recordings start before the movement); used for timing only,
    # the recording feature keeps its own baseline so the fitted thresholds stay valid
    lean0 = np.nanmedian(lean[: max(3, int(FPS))])
    sh_y = (P[:, L_SH, 1] + P[:, R_SH, 1]) / 2
    arm_mean = np.nanmean(np.stack([m["arm_elevation_l"], m["arm_elevation_r"]]), axis=0)
    elbow_mean = np.nanmean(np.stack([m["elbow_flexion_l"], m["elbow_flexion_r"]]), axis=0)
    rot = m["trunk_rotation"]
    return {
        "arm_peak_high": m[f"arm_elevation_{hi}"],
        "arm_peak_low": m[f"arm_elevation_{lo}"],
        "arm_peak_mean": arm_mean,
        "arm_range_mean": arm_mean,
        "elbow_reach_p50": m[f"elbow_flexion_{hi}"],
        "elbow_reach_p95": m[f"elbow_flexion_{hi}"],
        "elbow_mean_p50": elbow_mean,
        "lean_abs_p95": np.abs(lean - lean0),
        "lean_abs_rep_min": np.abs(lean - lean0),
        "lean_range": np.abs(lean - lean0),
        "rotation_range": np.abs(rot - np.nanmedian(rot)),
        "wrist_spread_p95": np.linalg.norm(P[:, L_WR] - P[:, R_WR], axis=1) / sw,
        "elbow_spread_p95": np.linalg.norm(P[:, L_EL] - P[:, R_EL], axis=1) / sw,
        "wrist_height_p95": (sh_y - np.minimum(P[:, L_WR, 1], P[:, R_WR, 1])) / sw,
        "elbow_height_p95": (sh_y - (P[:, L_EL, 1] + P[:, R_EL, 1]) / 2) / sw,
        "_reaching_side": hi,
        **{f"tier_{k}": v for k, v in tier_signals(bp, m).items() if k != "arm_sides"},
    }


def features(bp: np.ndarray) -> dict:
    """Recording-level features (identical to the 18 Nov pillar2_error_signals run)."""
    m = {k: v for k, (v, _ok) in compute_all(bp).items()}
    T = len(bp)
    P = bp[..., :2]
    sw = _shoulder_width(P)
    f = {"duration_s": T / FPS}
    f["movement"] = float(np.nanmean([np.nanstd(P[:, j], axis=0).sum() for j in (L_WR, R_WR)]) / sw)

    p95 = {s: _p(m[f"arm_elevation_{s}"], 95) for s in "lr"}
    hi = _reaching_side(m)
    lo = "r" if hi == "l" else "l"
    f["arm_peak_high"] = p95[hi]
    f["arm_peak_low"] = p95[lo]
    f["arm_peak_mean"] = float(np.nanmean([p95["l"], p95["r"]]))
    f["arm_range_mean"] = float(np.nanmean([_p(m[f"arm_elevation_{s}"], 95) - _p(m[f"arm_elevation_{s}"], 5)
                                            for s in "lr"]))
    f["elbow_reach_p50"] = _p(m[f"elbow_flexion_{hi}"], 50)
    f["elbow_reach_p95"] = _p(m[f"elbow_flexion_{hi}"], 95)
    f["elbow_mean_p50"] = float(np.nanmean([_p(m[f"elbow_flexion_{s}"], 50) for s in "lr"]))

    lean = m["trunk_lean"]
    lean0 = np.nanmedian(lean[: max(3, T // 10)])
    f["lean_abs_p95"] = _p(np.abs(lean - lean0), 95)
    # weakest repetition (21 Nov): repetitions cut on the raised arm, each one's top bend; the recording
    # p95 above is set by the best repetitions and hides one or two weak ones
    arms = np.stack([m["arm_elevation_l"], m["arm_elevation_r"]])
    drv = np.where(np.isfinite(arms).any(axis=0),
                   np.nanmax(np.where(np.isfinite(arms), arms, -np.inf), axis=0), np.nan)
    reps = segment_reps(drv)
    bend = np.abs(lean - lean0)
    tops = [np.nanmax(bend[a:b + 1]) for a, _p_, b in reps if np.isfinite(bend[a:b + 1]).any()]
    f["arm_reps"] = len(reps)
    f["lean_abs_rep_min"] = float(min(tops)) if len(tops) >= 2 else f["lean_abs_p95"]
    f["lean_range"] = _p(lean, 95) - _p(lean, 5)
    rot = m["trunk_rotation"]
    f["rotation_range"] = _p(rot, 95) - _p(rot, 5)

    f["wrist_spread_p95"] = _p(np.linalg.norm(P[:, L_WR] - P[:, R_WR], axis=1) / sw, 95)
    f["elbow_spread_p95"] = _p(np.linalg.norm(P[:, L_EL] - P[:, R_EL], axis=1) / sw, 95)
    sh_y = (P[:, L_SH, 1] + P[:, R_SH, 1]) / 2
    f["wrist_height_p95"] = _p((sh_y - np.minimum(P[:, L_WR, 1], P[:, R_WR, 1])) / sw, 95)
    f["elbow_height_p95"] = _p((sh_y - (P[:, L_EL, 1] + P[:, R_EL, 1]) / 2) / sw, 95)
    return f


def peak_window(x: np.ndarray, top_pct: float = 90, max_gap: int = 3) -> tuple[int, int] | None:
    """Frames [start, end] of the longest run where x is at or above its
    ``top_pct`` percentile (short gaps bridged). This is the moment a finding
    refers to: the top of the movement for 'not enough' errors, the worst
    frames for 'too much' errors."""
    ok = np.isfinite(x)
    if ok.sum() < 3:
        return None
    hot = ok & (x >= np.percentile(x[ok], top_pct))
    idx = np.flatnonzero(hot)
    runs, start, prev = [], idx[0], idx[0]
    for i in idx[1:]:
        if i - prev > max_gap + 1:
            runs.append((start, prev))
            start = i
        prev = i
    runs.append((start, prev))
    return max(runs, key=lambda r: (r[1] - r[0], -r[0]))


def _smooth(x: np.ndarray, k: int = 5) -> np.ndarray:
    ok = np.isfinite(x)
    if ok.sum() < 2:
        return x
    xf = np.interp(np.arange(len(x)), np.flatnonzero(ok), x[ok])
    k = max(1, min(k, len(xf)))
    return np.convolve(xf, np.ones(k) / k, mode="same")


def segment_reps(x: np.ndarray, fps: float = FPS, min_sep_s: float = 1.5,
                 prom_frac: float = 0.3) -> list[tuple[int, int, int]]:
    """Repetitions as (start, peak, end) frames, from the peaks of a per-frame series.

    A peak must be the highest point within +/- min_sep_s / 2 and stand out from
    the lower of its two neighbouring valleys by prom_frac of the series' spread
    (p95 - p5). Reps are bounded by the valleys between peaks."""
    s = _smooth(x)
    if len(s) < 5 or not np.isfinite(s).any():
        return []
    spread = np.nanpercentile(s, 95) - np.nanpercentile(s, 5)
    if spread <= 0:
        return []
    half = max(1, int(round(min_sep_s * fps / 2)))
    cands = [i for i in range(len(s)) if s[i] == s[max(0, i - half): i + half + 1].max()]
    # keep one index per plateau
    peaks = [c for j, c in enumerate(cands) if j == 0 or c - cands[j - 1] > 1]
    reps = []
    bounds = [0] + [int(a + np.argmin(s[a:b + 1])) for a, b in zip(peaks[:-1], peaks[1:])] + [len(s) - 1]
    for k, p in enumerate(peaks):
        a, b = bounds[k], bounds[k + 1]
        valley = max(s[a:p + 1].min(), s[p:b + 1].min())
        if s[p] - valley >= prom_frac * spread:
            reps.append((a, p, b))
    return reps


def count_reps(x: np.ndarray, fps: float = FPS, min_sep_s: float = 1.5, min_amp: float = 0.0,
               prom_frac: float = 0.3) -> list[tuple[int, int, int]]:
    """``segment_reps`` plus an absolute size: a repetition must rise at least ``min_amp`` above the
    higher of its two valleys, so a person standing still does not count noise as repetitions."""
    reps = segment_reps(x, fps=fps, min_sep_s=min_sep_s, prom_frac=prom_frac)
    if not reps or min_amp <= 0:
        return reps
    s = _smooth(x)
    return [(a, p, b) for a, p, b in reps if s[p] - max(s[a:p + 1].min(), s[p:b + 1].min()) >= min_amp]
