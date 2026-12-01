"""The app's exercise library, in three tiers (24 Nov).

  checked   corrections from checks tested against clinician labels (Keraal 1A/2A)
  measured  the measured range of each repetition against a target the physio sets; only angles the
            trust table allows (Pillar 1, Vicon) are quoted. No clinician-labelled check.
  counted   repetitions, time and pace only; no angle is quoted or judged.

``LIBRARY`` is what the app lists (``GET /api/exercises``). Keraal's torso rotation (RTK) keeps its
own id for the evaluation scripts but is not listed: it has no validated check, and the app offers
the counted ``ROTATE`` instead.
"""
from __future__ import annotations

TIERS = {
    "checked": "Checked against clinicians: corrections come from checks tested on clinician-labelled recordings.",
    "measured": "Measured against your target: each repetition's range is compared with the target your "
                "physio set. Angles are shown only where the phone was checked against lab motion capture.",
    "counted": "Counted and timed: repetitions, time and pace. No angles are judged.",
}

LIBRARY: dict[str, dict] = {
    # ---- checked (Keraal) -------------------------------------------------------------------------
    "CTK": {"name": "Hiding face", "tier": "checked", "camera": "front",
            "description": "hiding face: raise both arms in front of the face, then lower them",
            "instruction": "Sit facing the phone. Raise both arms in front of your face, then lower them."},
    "ELK": {"name": "Flank stretch", "tier": "checked", "camera": "front",
            "description": "flank stretch: raise one arm over the head and bend the upper body to the opposite side",
            "instruction": "Sit facing the phone. Raise one arm over your head and bend your upper body to the "
                           "other side, then come back. Alternate sides."},
    "RTK": {"name": "Torso rotation (Keraal)", "tier": "checked", "camera": "front", "listed": False,
            "description": "torso rotation: arms held up in front, turn the upper body to one side and back",
            "instruction": "Hold your arms up in front and turn your upper body to one side and back."},
    # ---- measured against a target ----------------------------------------------------------------
    "ARM_SIDE": {"name": "Side arm raise", "tier": "measured", "camera": "front", "signal": "arm",
                 "description": "side arm raise: lift the arms out to the side, then lower them",
                 "instruction": "Stand facing the phone, arms by your sides. Lift your arms out to the side "
                                "up to the height your physio set, then lower them slowly. 5 to 10 times.",
                 "default_target": 90, "max_target": 110, "unit": "°",
                 "max_target_reason": "above shoulder height the phone reads arm angles about 25° too high"},
    "ARM_V": {"name": "V arm raise (scaption)", "tier": "measured", "camera": "front", "signal": "arm",
              "description": "V arm raise: lift the arms forwards and out in a V, thumbs up, then lower them",
              "instruction": "Stand facing the phone. Lift your arms in a V, slightly in front of your body with "
                             "thumbs up, up to the height your physio set, then lower them. 5 to 10 times.",
              "default_target": 90, "max_target": 110, "unit": "°",
              "max_target_reason": "above shoulder height the phone reads arm angles about 25° too high"},
    "BEND_SIDE": {"name": "Side bend", "tier": "measured", "camera": "front", "signal": "bend",
                  "description": "side bend: bend the upper body sideways, alternating sides",
                  "instruction": "Sit or stand facing the phone with your hips in view. Stay still for 2 "
                                 "seconds, then bend your upper body to one side and back, then the other side.",
                  "default_target": 20, "max_target": 60, "unit": "°",
                  "max_target_reason": "side bends beyond 60° were never part of the lab check"},
    # ---- counted and timed ------------------------------------------------------------------------
    "STS30": {"name": "30-second sit-to-stand", "tier": "counted", "camera": "front or side",
              "signal": "hip_up", "time_limit_s": 30, "noun": ("stand", "stands"), "min_sep_s": 1.0,
              "min_amp": 0.25,
              "description": "30-second sit-to-stand: stand up fully from a chair and sit down, as many times "
                             "as possible in 30 seconds, arms crossed",
              "instruction": "Sit on a chair with your arms crossed on your chest, whole body and chair in view. "
                             "On 'go', stand up fully and sit down as many times as you can in 30 seconds."},
    "SQUAT": {"name": "Mini squats", "tier": "counted", "camera": "front or side",
              "signal": "hip_down", "noun": ("squat", "squats"), "min_sep_s": 1.2, "min_amp": 0.12,
              "description": "mini squats: bend the knees a little and stand up again",
              "instruction": "Stand facing the phone, whole body in view. Bend your knees a little, as if to sit, "
                             "then stand up again. 8 to 10 times."},
    "ROTATE": {"name": "Torso rotation", "tier": "counted", "camera": "front",
               "signal": "turn", "noun": ("turn", "turns"), "min_sep_s": 1.0, "min_amp": 0.08,
               "description": "torso rotation: arms held up in front, turn the upper body to one side and back",
               "instruction": "Sit facing the phone, arms held up in front. Turn your upper body to one side and "
                              "back, then to the other side. 5 times each side."},
}


def listed() -> dict[str, dict]:
    """The exercises the app shows, with their tier."""
    return {k: v for k, v in LIBRARY.items() if v.get("listed", True)}


def tier(exercise: str) -> str | None:
    spec = LIBRARY.get(exercise)
    return spec["tier"] if spec else None


def check_target(exercise: str, target) -> float | None:
    """The physio's target for a measured exercise, or the default. Raises ValueError with a reason."""
    spec = LIBRARY[exercise]
    if spec["tier"] != "measured":
        if target is not None:
            raise ValueError(f"{exercise} takes no target (tier {spec['tier']})")
        return None
    if target is None:
        return float(spec["default_target"])
    try:
        t = float(target)
    except (TypeError, ValueError):
        raise ValueError("target must be a number of degrees") from None
    if not 5 <= t <= spec["max_target"]:
        raise ValueError(f"target for {spec['name']} must be between 5 and {spec['max_target']}{spec['unit']}: "
                         f"{spec['max_target_reason']}")
    return t
