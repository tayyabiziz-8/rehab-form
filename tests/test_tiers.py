"""Measured and counted exercises (24 Nov), on synthetic sessions; no dataset needed.

    python tests/test_tiers.py
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))
sys.path.insert(0, str(ROOT / "tests"))

from rehabform.claims import check  # noqa: E402
from rehabform.exercises import LIBRARY, check_target, listed  # noqa: E402
from rehabform.feedback import strip_tags, template_feedback  # noqa: E402
from rehabform.findings import DEFAULT_THRESHOLDS, FindingsEngine  # noqa: E402

FPS = 10


def _profile(tops: list[float], rest_s: float = 1.0, rep_s: float = 3.0, tail_s: float = 1.0) -> np.ndarray:
    """0 at rest, then one smooth bump per repetition reaching each top."""
    parts = [np.zeros(int(rest_s * FPS))]
    for t in tops:
        parts.append(t * np.sin(np.linspace(0, np.pi, int(rep_s * FPS))))
    parts.append(np.zeros(int(tail_s * FPS)))
    return np.concatenate(parts)


def body(T: int) -> np.ndarray:
    """Person facing the camera: their left on the image right; y grows downwards."""
    bp = np.full((T, 33, 3), np.nan, np.float32)
    bp[:, :, 2] = 0
    bp[:, 11, :2], bp[:, 12, :2] = (270, 150), (210, 150)      # shoulders (left on the right)
    bp[:, 23, :2], bp[:, 24, :2] = (260, 300), (220, 300)      # hips
    bp[:, 0, :2] = (240, 110)
    return bp


def set_arm(bp: np.ndarray, side: str, angle_deg: np.ndarray) -> None:
    sh, el, wr = (11, 13, 15) if side == "l" else (12, 14, 16)
    sgn = 1 if side == "l" else -1
    a = np.radians(angle_deg)
    v = np.stack([sgn * np.sin(a), np.cos(a)], axis=1)
    bp[:, el, :2] = bp[:, sh, :2] + 60 * v
    bp[:, wr, :2] = bp[:, sh, :2] + 120 * v


def arm_session(tops: list[float], sides: str = "lr") -> np.ndarray:
    prof = _profile(tops)
    bp = body(len(prof))
    for s in "lr":
        set_arm(bp, s, prof if s in sides else np.zeros(len(prof)))
    return bp


def engine() -> FindingsEngine:
    return FindingsEngine(DEFAULT_THRESHOLDS if DEFAULT_THRESHOLDS.exists() else _tmp_thresholds())


def _tmp_thresholds() -> Path:
    import json
    import tempfile
    p = Path(tempfile.mkdtemp()) / "thr.json"
    p.write_text(json.dumps({"detectors": {}}))
    return p


def _passes(findings) -> str:
    text = template_feedback(findings)
    rep = check(text, findings)
    assert rep.ok, (text, rep.reasons())
    assert "[" not in strip_tags(text)
    return text


def test_library_and_targets():
    shown = listed()
    assert {"CTK", "ELK", "ARM_SIDE", "ARM_V", "BEND_SIDE", "STS30", "SQUAT", "ROTATE"} <= set(shown)
    assert "RTK" not in shown and len(shown) == 8
    assert check_target("ARM_SIDE", None) == 90 and check_target("ARM_SIDE", "100") == 100
    for bad in (150, -3, "high"):
        try:
            check_target("ARM_SIDE", bad)
        except ValueError:
            continue
        raise AssertionError(bad)
    assert check_target("STS30", None) is None


def test_side_arm_raise_against_the_target():
    eng = engine()
    f = eng.run(arm_session([100, 70, 95]), "ARM_SIDE", target=90)
    assert len(f) == 1 and f[0].kind == "target" and f[0].status == "ok"
    assert f[0].counts == {"reps": 3, "reached": 2} and f[0].quotable and abs(f[0].value - 95) <= 3
    assert f[0].body_part == "BothArms" and 4 <= f[0].start_s <= 4.5        # worst rep = the second one
    text = _passes(f)
    assert "your arms reached your target height in 2 of 3 repetitions" in text and "target is 90°" in text

    low = eng.run(arm_session([80, 78, 82]), "ARM_SIDE", target=110)
    assert low[0].status == "error" and low[0].counts["reached"] == 0
    text = _passes(low)
    assert text.startswith("Lift your arms a little higher") and "110°" in text

    left = eng.run(arm_session([90, 92], sides="l"), "ARM_V", target=90)
    assert left[0].side == "left" and left[0].body_part == "LeftArm"
    assert "left arm" in _passes(left)


def test_side_bend_against_the_target():
    from test_findings_claims import elk_sequence
    eng = engine()
    good = eng.run(elk_sequence(30, T=300, reps=[1.0, 1.0, 1.0]), "BEND_SIDE", target=20)
    assert good[0].status == "ok" and good[0].counts["reps"] == 3 and good[0].quotable
    small = eng.run(elk_sequence(30, T=300, reps=[0.3, 0.3, 0.3], full_arm=True), "BEND_SIDE", target=20)
    assert small[0].status == "error" and small[0].counts == {"reps": 3, "reached": 0}
    assert "upper body" in _passes(small) and "20°" in _passes(small)


def _vertical_session(offsets_px: np.ndarray) -> np.ndarray:
    """Whole upper body moves up (negative offset) or down with the hips."""
    bp = body(len(offsets_px))
    for j in (0, 11, 12, 23, 24):
        bp[:, j, 1] += offsets_px
    set_arm(bp, "l", np.zeros(len(offsets_px)))
    set_arm(bp, "r", np.zeros(len(offsets_px)))
    return bp


def test_sit_to_stand_counts_stands_in_30_seconds():
    # 2 s sitting, then a stand every 2.5 s for 40 s: 12 stands start inside the 30 s
    stands = -100 * np.clip(np.sin(np.linspace(0, 32 * np.pi, 400)), 0, None) ** 0.5
    off = np.concatenate([np.zeros(20), stands])
    eng = engine()
    f = eng.run(_vertical_session(off), "STS30")
    assert f[0].kind == "count" and f[0].status == "ok"
    assert f[0].counts["seconds"] == 30 and f[0].counts["count"] == 12, f[0].counts
    text = _passes(f)
    assert text.startswith("You completed 12 stands in 30 s")
    assert f[0].evidence["pace"] == "steady" and "steady" in text


def test_squats_and_slowing_pace():
    peaks = [15, 35, 55, 75, 100, 130, 165, 205]               # gaps grow: slowing down
    t = np.arange(230)
    off = sum(30 * np.exp(-0.5 * ((t - p) / 4.0) ** 2) for p in peaks)
    f = engine().run(_vertical_session(off), "SQUAT")
    assert f[0].counts["count"] == 8 and f[0].evidence["pace"] == "slowed"
    assert "slowed down" in _passes(f)


def test_rotation_counted_from_shoulder_width():
    prof = _profile([1] * 6, rep_s=2.0)
    bp = body(len(prof))
    bp[:, 11, 0] = 270 - 15 * prof                              # shoulders look narrower when turned
    bp[:, 12, 0] = 210 + 15 * prof
    set_arm(bp, "l", np.full(len(prof), 80.0))
    set_arm(bp, "r", np.full(len(prof), 80.0))
    f = engine().run(bp, "ROTATE")
    assert f[0].counts["count"] == 6
    assert "6 turns" in _passes(f)


def test_standing_still_is_no_repetitions_and_hidden_is_not_seen():
    eng = engine()
    still = _vertical_session(np.random.default_rng(0).normal(0, 1.0, 200))
    assert eng.run(still, "STS30") == [] and eng.no_reps and not eng.skipped
    gone = arm_session([90, 90])
    gone[:, 11:17] = np.nan
    assert eng.run(gone, "ARM_SIDE") == [] and eng.skipped == ["ARM_SIDE"]


def test_checker_still_rejects_invented_claims_on_new_findings():
    f = engine().run(arm_session([100, 70, 95]), "ARM_SIDE", target=90)
    assert not check("You reached 120°. [F1]", f).ok                 # not a measured or target number
    assert not check("Your knees were bent. [F1]", f).ok             # body part not covered
    assert not check("Lift your left arm higher. [F1]", f).ok        # both arms, no side
    stands = engine().run(_vertical_session(np.concatenate([np.zeros(20), -100 * np.clip(
        np.sin(np.linspace(0, 8 * np.pi, 200)), 0, None)])), "STS30")
    assert not check("Bend your knees more. [F1]", stands).ok        # counting never corrects
    assert check("Nice work today!", stands).ok


if __name__ == "__main__":
    for name, fn in list(globals().items()):
        if name.startswith("test_"):
            fn()
            print("ok", name)
