"""What the body does between and beside its great movements: a blow struck aside, a guard that breaks,
a blow in the air, tired and cold and wet waiting, and falls to every side.

Nothing here is recorded. Each clip bends a pose of the libraries by the rules of clips.flinch(): the
part that is struck goes first, and what hangs from it follows late.
"""

import numpy as np

import holds
import moves as mv
import stage
from library import frames, inv, mul, rotate, turn
from moves import X, Y, Z
from travel import bump, free_legs

FINGERS = ("Index", "Middle", "Ring", "Little")


def arm(m, side, keys, fingers, palm, weight, pole=(-0.6, -1.0, -0.3), curl=(16, 20, 26, 32), thumb=0):
    """Brings a hand to places near the chest. Everything is given for the right side.

    keys: (frame, x, y, z from the upper chest); fingers, palm: where they point; curl: degrees
    for each joint of each finger.
    """
    n = len(m)
    flip = np.array((1.0 if side == "R" else -1.0, 1.0, 1.0))
    chest = turn(Y, mv.heading(rotate(m.rot["UpperChest"], Z)))
    track = np.stack([mv.curve(n, *[(k[0], k[i]) for k in keys]) for i in (1, 2, 3)], -1)
    names = ["%s.%s" % (bone, side) for bone in ("UpperArm", "LowerArm", "Hand")]
    posed = m.copy()
    places = m.places()
    wide = lambda v: rotate(chest, np.broadcast_to(np.asarray(v, float) * flip, (n, 3)))
    mv.limb(posed, places, *names, places["UpperChest"] + rotate(chest, track * flip), wide(pole))
    rest = frames((-X * flip)[None], -Y[None])
    posed.rot[names[2]] = mul(frames(wide(fingers), wide(palm)), inv(rest))
    bend = Z * flip[0]
    for finger, amount in zip(FINGERS, curl):
        for joint in (1, 2, 3):
            posed.rot["%s%d.%s" % (finger, joint, side)] = mul(posed.rot[names[2]], turn(bend, np.full(n, float(amount * joint))))
    for joint in (1, 2, 3):
        posed.rot["Thumb%d.%s" % (joint, side)] = mul(posed.rot[names[2]], turn(Y * -flip[0], np.full(n, float(thumb + 8 * joint))))
    return mv.mix(m, posed, mv.ARM[side], weight)


def parry(lib, weapon):
    """The blade meets the blow early and throws it out to her left, then comes back across.

    Returns the clip and the weapon's rotations."""
    n = 34
    t = np.arange(n, dtype=float)
    out = bump(n, (0, 0), (2, -0.18), (7, 1), (11, 0.94), (27, 0), (n - 1, 0))
    m = mv.hold(mv.gaze(lib["Sword_Block"], 8), 24, n)
    # The hips throw it, the chest follows, and the eyes stay on the enemy.
    lead = bump(n, (0, 0), (5, 1), (10, 0.9), (25, 0), (n - 1, 0))
    m = mv.lean(m, "Hips", Y, 5 * lead)
    m = mv.twist(m, Y, 20 * out)
    m = mv.lean(m, "Head", Y, -20 * out)
    m = mv.twist(m, X, 5 * lead)
    m.hips = m.hips + Z * (0.05 * lead)[:, None] - Y * (0.03 * lead)[:, None]
    return holds.across(m, weapon, np.stack((0.10 * out, 0.09 * out, 0.07 * out), -1), swing=(1.0 if weapon == "sword" else 0.55) * out)


def broken(lib, weapon):
    """A blow too heavy for the guard: the weapon is beaten down and aside, the back gives, and a step
    back catches the body. Then the weapon comes up again."""
    n = 46
    t = np.arange(n, dtype=float)
    end = 1 - mv.ease((t - 28) / 16)
    push = mv.ease(t / 3.0) * np.exp(-np.maximum(t - 4, 0) / 15) * end
    late = mv.ease((t - 2) / 5.0) * np.exp(-np.maximum(t - 8, 0) / 15) * end
    m = mv.hold(mv.gaze(lib["Sword_Block"], 8), 24, n)
    m = mv.twist(m, X, -24 * push)
    m = mv.twist(m, Y, -16 * late)
    m = mv.lean(m, "Head", X, 22 * push - 8 * late)
    m = mv.lean(m, "Head", Y, 10 * late)
    m.hips = m.hips - Z * (0.15 * late)[:, None] - Y * (0.075 * late)[:, None]
    foot = m.feet["R"][0]
    m = stage.heels(stage.steps(m, "R", [(2, 10, foot[0] - 0.02, foot[2] - 0.24, 0.0), (29, 42, foot[0], foot[2], 0.0)], 0.06))
    return holds.across(m, weapon, np.stack((-0.05 * late, -0.13 * late, -0.07 * push), -1), swing=-0.75 * late)


def struck_in_air(lib, fall):
    """Doubled over the blow with the limbs left behind, then opened out again for the ground."""
    n = 31
    t = np.arange(n, dtype=float)
    hit = mv.ease(t / 4.0) * np.exp(-np.maximum(t - 5, 0) / 9) * (1 - mv.ease((t - 18) / 12))
    late = mv.ease((t - 2) / 6.0) * np.exp(-np.maximum(t - 9, 0) / 9) * (1 - mv.ease((t - 18) / 12))
    m = mv.hold(fall, 66, n)
    m = mv.twist(m, X, 34 * hit)
    m = mv.lean(mv.lean(m, "Neck", X, 12 * late - 8 * hit), "Head", X, 12 * late - 8 * hit)
    for side, sign, more in (("L", 1.0, 1.0), ("R", -1.0, 0.75)):
        # What hangs from the trunk stays ahead while the trunk is thrown back.
        m = mv.lean(m, "UpperArm." + side, X, -38 * late * more)
        m = mv.lean(m, "UpperArm." + side, Z, sign * -14 * late)
        m = mv.lean(m, "UpperLeg." + side, X, -34 * hit * more)
        m = mv.lean(m, "LowerLeg." + side, X, 30 * late * more)
    return free_legs(m)


def hurt(lib, idle):
    """Out of strength: bent over the hips, weight on one leg, one arm across the ribs, breathing deep."""
    n = 151
    at = 2 * np.pi * np.arange(n) / (n - 1)
    # Two breaths; in takes less time than out.
    breath = np.sin(2 * at + 0.35 * np.sin(2 * at))
    m = idle.at(np.arange(n) % (len(idle) - 1))
    m.hips = m.hips + np.stack((-0.035 + 0.006 * np.sin(at), -0.055 - 0.006 * breath, -0.02 + 0 * at), -1)
    m = mv.lean(m, "Hips", X, np.full(n, 7.0))
    m = mv.twist(m, X, 19 - 4.0 * breath)
    m = mv.twist(m, Z, -4 + 1.2 * np.sin(at))
    m = mv.lean(mv.lean(m, "Neck", X, -6 + 1.5 * breath), "Head", X, -7 + 2.5 * np.roll(breath, 6))
    m = mv.lean(mv.lean(m, "Shoulder.L", Z, 3 + 2.5 * breath), "Shoulder.R", Z, -3 - 2.5 * breath)
    return arm(m, "L", [(0, -0.03, -0.27, 0.135)], (0.95, -0.15, 0.25), (0.1, 0.1, -1), 1.0, pole=(-1.0, -0.6, -0.1), curl=(14, 17, 20, 24))



def cold(lib, idle):
    """Shoulders up, hands together before the mouth; she rubs them, breathes on them, and shivers."""
    n = 226
    t = np.arange(n, dtype=float)
    up = mv.curve(n, (0, 0), (30, 1), (190, 1), (n - 1, 0))
    m = idle.at(np.arange(n) % (len(idle) - 1))
    shiver = up * np.sin(2 * np.pi * t / 7.5) * bump(n, (0, 0), (120, 0), (136, 1), (164, 1), (180, 0), (n - 1, 0))
    m = mv.lean(mv.lean(m, "Shoulder.L", Z, 9 * up + 0.8 * shiver), "Shoulder.R", Z, -9 * up - 0.8 * shiver)
    m = mv.twist(m, X, 7 * up)
    m = mv.twist(m, Y, 0.7 * shiver)
    m.hips = m.hips - Y * (0.018 * up)[:, None]
    rub = 0.022 * np.sin(2 * np.pi * t / 20) * bump(n, (0, 0), (34, 0), (46, 1), (112, 1), (124, 0), (n - 1, 0))
    blow = bump(n, (0, 0), (112, 0), (130, 1), (160, 1), (176, 0), (n - 1, 0))
    for side, sign in (("R", 1), ("L", -1)):
        spot = [(f, -0.032, -0.02 + 0.035 * blow[f] + sign * rub[f], 0.215 - 0.02 * blow[f]) for f in range(n)]
        m = arm(m, side, spot, (0.22, 0.95, 0.2), (1, -0.15, -0.1), up, pole=(-0.8, -1.0, 0.1), curl=(5, 6, 8, 10))
    m = mv.lean(mv.lean(m, "Neck", X, 5 * blow), "Head", X, 5 * blow)
    return m


def quiet(lib, idle, n):
    """The enemies' rest: the weapon hangs in the right hand, and only the rest of the body speaks."""
    return idle.at(np.arange(n) % (len(idle) - 1))


def loosen(lib, idle):
    """Rolls the head round and the free shoulder after it."""
    n = 170
    at = 2 * np.pi * mv.curve(n, (0, 0), (18, 0), (104, 1), (n - 1, 1))
    on = bump(n, (0, 0), (20, 1), (100, 1), (122, 0), (n - 1, 0))
    m = quiet(lib, idle, n)
    m = mv.lean(mv.lean(m, "Neck", Z, 9 * on * np.sin(at)), "Head", Z, 13 * on * np.sin(at))
    m = mv.lean(mv.lean(m, "Neck", X, 9 * on * np.cos(at)), "Head", X, 9 * on * np.cos(at))
    roll = 2 * np.pi * mv.curve(n, (0, 0), (70, 0), (142, 1), (n - 1, 1))
    lift = bump(n, (0, 0), (72, 0), (90, 1), (126, 1), (146, 0), (n - 1, 0))
    m = mv.lean(m, "Shoulder.L", Z, 11 * lift * (1 - np.cos(roll)) * 0.6)
    m = mv.lean(m, "Shoulder.L", Y, 12 * lift * np.sin(roll))
    return mv.twist(m, Y, 5 * lift * np.sin(roll))


def chat(lib, idle):
    """Speaks with the free hand: two beats, one low and one wide."""
    n = 150
    up = mv.curve(n, (0, 0), (24, 1), (112, 1), (n - 1, 0))
    beat = bump(n, (0, 0), (26, 0), (36, 1), (50, 0.1), (62, 0.8), (78, 0), (90, 0.5), (106, 0), (n - 1, 0))
    m = mv.twist(quiet(lib, idle, n), Y, 5 * up * np.sin(2 * np.pi * np.arange(n) / 110))
    keys = [(f, -0.21 - 0.05 * beat[f], -0.17 + 0.07 * beat[f], 0.24 + 0.04 * beat[f]) for f in range(n)]
    m = arm(m, "L", keys, (-0.15, 0.25, 0.95), (0.55, 0.75, -0.1), up, curl=(8, 11, 14, 18))
    return mv.lean(m, "Head", X, 5 * beat * up)


def call(lib, idle):
    """The free arm goes high and waves the others on, twice."""
    n = 116
    up = mv.curve(n, (0, 0), (18, 1), (84, 1), (n - 1, 0))
    wave = bump(n, (0, 0), (20, 0), (30, 1), (42, 0), (54, 1), (66, 0), (n - 1, 0))
    m = mv.twist(mv.twist(quiet(lib, idle, n), Y, 14 * up - 12 * wave), X, -5 * up + 7 * wave)
    keys = [(f, -0.22 - 0.02 * wave[f], 0.36 - 0.05 * wave[f], 0.02 + 0.16 * wave[f]) for f in range(n)]
    m = arm(m, "L", keys, (-0.05, 1.0, 0.1), (0.25, 0.1, 1), up, pole=(-1.0, -0.5, -0.2), curl=(5, 6, 8, 10))
    return mv.lean(m, "Head", Y, -12 * up + 10 * wave)


def shrink(lib, idle):
    """A shot goes past: down at once, the free arm over the head, and up again slowly."""
    n = 72
    low = bump(n, (0, 0), (9, 1), (38, 0.92), (n - 1, 0))
    m = quiet(lib, idle, n)
    m.hips = m.hips - Y * (0.24 * low)[:, None] - Z * (0.05 * low)[:, None]
    m = mv.twist(mv.lean(m, "Hips", X, 10 * low), X, 24 * low)
    m = mv.lean(m, "Head", Z, -10 * low)
    spot = m.places()["Head"] - m.places()["UpperChest"]
    keys = [(f, -0.06, spot[f, 1] + 0.17, spot[f, 2] + 0.12) for f in range(n)]
    return arm(m, "L", keys, (0.75, 0.55, -0.1), (0.1, -0.6, -0.8), low, pole=(-1.0, 0.2, 0.4), curl=(8, 10, 12, 15))


def beckon(lib, idle):
    """Come on, then: the open palm ahead, and the fingers call twice."""
    n = 110
    up = mv.curve(n, (0, 0), (20, 1), (80, 1), (n - 1, 0))
    fold = bump(n, (0, 0), (26, 0), (34, 1), (44, 0), (54, 1), (66, 0), (n - 1, 0))
    m = mv.twist(quiet(lib, idle, n), Y, -10 * up)
    m = mv.lean(mv.lean(m, "Head", Z, 8 * up), "Head", X, -5 * up)
    open_hand = arm(m, "L", [(0, -0.20, -0.02, 0.36)], (-0.05, 0.25, 1), (0.1, 1, -0.25), up, curl=(5, 7, 10, 13))
    shut = arm(m, "L", [(0, -0.20, 0.0, 0.34)], (-0.05, 0.5, 0.85), (0.1, 0.85, -0.5), up, curl=(52, 56, 60, 64))
    return mv.mix(open_hand, shut, mv.ARM["L"], fold)


def laugh(lib, idle):
    """Laughs behind the back of the free hand."""
    n = 116
    up = mv.curve(n, (0, 0), (20, 1), (86, 1), (n - 1, 0))
    shake = up * np.maximum(np.sin(2 * np.pi * (np.arange(n) - 24) / 15), 0) * bump(n, (0, 0), (24, 0), (30, 1), (70, 0.6), (84, 0), (n - 1, 0))
    m = mv.twist(quiet(lib, idle, n), X, -5 * up + 3 * shake)
    m = mv.lean(mv.lean(m, "Shoulder.L", Z, 4 * up + 4 * shake), "Shoulder.R", Z, -4 * up - 4 * shake)
    m = arm(m, "L", [(0, -0.05, 0.12, 0.17)], (0.62, 0.72, -0.15), (0.12, -0.2, -0.95), up, pole=(-0.5, -1.0, 0.1), curl=(12, 18, 24, 30))
    return mv.lean(m, "Head", X, -5 * up + 4 * shake)


def wave_off(lib, idle):
    """Not worth the trouble: the free hand sweeps the other away, and the head turns aside."""
    n = 104
    up = mv.curve(n, (0, 0), (16, 1), (66, 1), (n - 1, 0))
    m = mv.twist(quiet(lib, idle, n), Y, mv.curve(n, (0, 0), (18, -10), (36, 12), (66, 10), (n - 1, 0)))
    keys = [(0, 0.04, -0.10, 0.20), (18, 0.05, 0.03, 0.27), (36, -0.36, 0.06, 0.20), (66, -0.37, 0.03, 0.19), (n - 1, -0.26, -0.18, 0.12)]
    m = arm(m, "L", keys, (-0.45, 0.1, 0.88), (0.45, -0.85, 0.2), up, pole=(-0.8, -1.0, -0.1), curl=(5, 7, 9, 12))
    return mv.lean(m, "Head", Y, mv.curve(n, (0, 0), (18, 8), (40, -20), (66, -18), (n - 1, 0)))


# How thick the body is about its joints when it lies, in metres.
THICK = {"Head": 0.09, "UpperChest": 0.11, "Chest": 0.10, "Hips": 0.10, "LowerLeg.L": 0.055, "LowerLeg.R": 0.055,
         "LowerArm.L": 0.04, "LowerArm.R": 0.04, "Hand.L": 0.03, "Hand.R": 0.03, "ToeBase.L": 0.025, "ToeBase.R": 0.025}


def fall_ahead(lib, idle):
    """Struck from behind: the back arches, the knees give, and she goes down over them onto her front."""
    n = 84
    m = idle.at(np.arange(n) % (len(idle) - 1))
    pitch = bump(n, (0, 0), (8, 6), (26, 22), (44, 78), (50, 86), (55, 82), (62, 86), (n - 1, 86))
    knees = bump(n, (0, 0), (8, 12), (27, 88), (44, 46), (56, 1), (n - 1, 0))
    thighs = bump(n, (0, 0), (8, 6), (27, 26), (44, 10), (56, 0), (n - 1, 0))
    arch = bump(n, (0, 0), (6, -20), (20, -4), (38, 14), (50, 0), (n - 1, 0))
    rest = m.places()
    m = mv.twist(m, X, arch)
    m = mv.lean(m, "Head", X, bump(n, (0, 0), (6, -22), (22, 16), (40, -8), (52, -14), (n - 1, -12)))
    m = mv.lean(m, "Head", Y, bump(n, (0, 0), (30, 0), (50, 48), (n - 1, 52)))
    for side, sign, more in (("L", 1, 1.0), ("R", -1, 0.86)):
        # Both legs lie flat in the end, however they stood.
        line = rest["LowerLeg." + side] - rest["UpperLeg." + side]
        stood = np.degrees(np.arctan2(-line[:, 2], -line[:, 1]))
        m = mv.lean(m, "UpperLeg." + side, X, -thighs * more - stood * mv.ease((np.arange(n) - 26) / 22))
        shin = rest["Foot." + side] - rest["LowerLeg." + side]
        bent = np.degrees(np.arctan2(-shin[:, 2], -shin[:, 1])) - stood
        m = mv.lean(m, "LowerLeg." + side, X, knees * more - bent * mv.ease((np.arange(n) - 26) / 22))
        # The arms fly back with the blow, then reach ahead for the ground.
        m = mv.lean(m, "UpperArm." + side, X, bump(n, (0, 0), (8, 32), (24, 8), (42, -96), (52, -150), (n - 1, -158)) * more)
        m = mv.lean(m, "UpperArm." + side, Z, sign * bump(n, (0, 0), (10, 22), (42, 22), (n - 1, 30)))
        m = mv.lean(m, "LowerArm." + side, X, -bump(n, (0, 0), (24, 10), (42, 36), (54, 34), (n - 1, 30)))
        m.rot["Foot." + side] = mul(turn(X, bump(n, (0, 0), (20, 16), (50, 44), (n - 1, 46))), m.rot["Foot." + side])
        m.rot["ToeBase." + side] = mul(turn(X, bump(n, (0, 0), (20, 4), (50, 30), (n - 1, 30))), m.rot["ToeBase." + side])
    m = free_legs(mv.lean(m, "Hips", X, pitch))
    # Whatever is lowest rests on the ground, and it does not slide while the body turns over it.
    places = m.places()
    low = np.min([places[name][:, 1] - thick for name, thick in THICK.items()], axis=0)
    m.hips = m.hips - Y * mv.soften(low - bump(n, (0, low[0]), (12, 0), (n - 1, 0)), 1)[:, None]
    places = m.places()
    toes = (places["ToeBase.L"] + places["ToeBase.R"])[:, 2] / 2
    knee = (places["LowerLeg.L"] + places["LowerLeg.R"])[:, 2] / 2
    kneeling = mv.curve(n, (0, 0), (18, 0), (28, 1), (n - 1, 1))[1:]
    slip = np.diff(toes) * (1 - kneeling) + np.diff(knee) * kneeling
    m.hips = m.hips - Z * np.concatenate(((0.0,), np.cumsum(slip)))[:, None]
    return free_legs(m)
