"""Clips for the world around her: ledges, seats, water, and long waits.

On a ledge the game carries the body along `road`: how far up and how far ahead of the whole way it
is at each frame. The clip holds the rest, so one clip fits every height near its own.
"""

import numpy as np

import moves as mv
import stage
from library import frames, inv, mul, turn
from moves import X, Y, Z
from travel import bump, free_legs, finished, placed

LOW, HIGH = 1.0, 1.9


def off_the_road(m, up, on):
    """Takes the way of the body out of a clip. up, on: metres at each frame."""
    return mv.move(m, -np.stack((0 * up, up, on), -1))


def shares(way, n):
    """The road as parts of the whole, on every other frame, for the game."""
    return [round(float(v / way[-1]), 3) for v in way[::2]] + ([1.0] if n % 2 == 0 else [])


def vault(lib, idle):
    """Onto a ledge of one metre: the animator's own climb, and a few steps' worth of standing up."""
    m = mv.cut(lib["ClimbUp_1m"], 0, 31)
    more = 26
    start, end = m.hips[0], m.hips[-1]
    on_top = mv.move(mv.hold(idle, 0, more), end * (1, 0, 1) - idle.hips[0] * (1, 0, 1) + Y * LOW)
    m = mv.join(m, on_top, 24, travel=False)
    k = len(m)
    m = mv.between(mv.hold(idle, 0, k), mv.move(m, -start * (1, 0, 1)), mv.ease((np.arange(k) + 1) / 5))
    up = bump(k, (0, 0), (4, 0.0), (22, LOW), (k - 1, LOW))
    on = m.hips[:, 2] - m.hips[0, 2]
    on = bump(k, (0, 0), (8, float(on[8])), (18, float(on[18])), (30, float(on[30])), (k - 1, float(on[-1])))
    return off_the_road(m, up, on), dict(height=LOW, ahead=round(float(on[-1]), 3), up=shares(up, k), on=shares(on, k))


def haul(idle):
    """Leaps for an edge above her head, hangs for a moment, and pulls herself over it."""
    n = 76
    edge, wall = HIGH, 0.44
    m = mv.hold(idle, 0, n)
    y = bump(n, (0, 0.0), (5, -0.17), (14, 0.47), (20, 0.41), (28, 0.68), (38, 1.10), (46, 1.36), (56, 1.66), (68, 1.89), (n - 1, HIGH))
    z = bump(n, (0, 0.0), (5, -0.03), (13, 0.19), (20, 0.20), (28, 0.20), (38, 0.25), (46, 0.40), (56, 0.60), (n - 1, 0.68))
    m.hips = m.hips + np.stack((0 * y, y, z), -1)
    # Hangs with a long back, then folds over the edge, and unfolds on top.
    m = mv.lean(m, "Hips", X, bump(n, (0, 0), (5, 22), (12, -4), (18, -8), (28, 6), (38, 34), (46, 38), (56, 18), (68, 0), (n - 1, 0)))
    m = mv.twist(m, X, bump(n, (0, 0), (5, 12), (12, -8), (18, -10), (28, 6), (38, 16), (46, 14), (56, 8), (68, 0), (n - 1, 0)))
    m = mv.lean(m, "Head", X, bump(n, (0, 0), (5, -52), (12, -26), (18, -22), (28, -28), (38, -40), (46, -34), (56, -12), (68, 0), (n - 1, 0)))
    m = mv.lean(m, "Hips", Z, bump(n, (0, 0), (18, 0), (30, 7), (44, -5), (58, 0), (n - 1, 0)))
    start = {s: idle.feet[s][0] for s in "LR"}
    top = {s: start[s] + (0, HIGH, 0.68) for s in "LR"}
    # The soles push at the wall below the edge, then the right foot finds the top, then the left one.
    toes = lambda x, high, near=0.15: np.array((x, high, wall - near))
    paths = {
        "L": [(0, start["L"]), (6, start["L"]), (12, np.array((0.09, 0.42, 0.02))), (18, toes(0.10, 0.50)), (30, toes(0.10, 0.72)), (40, toes(0.11, 1.18, 0.20)), (50, np.array((0.12, 2.02, wall + 0.02))), (58, np.array((0.10, 2.10, 0.55))), (66, top["L"]), (n - 1, top["L"])],
        "R": [(0, start["R"]), (6, start["R"]), (12, np.array((-0.09, 0.36, -0.04))), (18, toes(-0.10, 0.36)), (28, toes(-0.11, 1.02, 0.17)), (36, np.array((-0.17, 1.86, wall - 0.12))), (43, top["R"] + (-0.05, 0, 0.0)), (58, top["R"] + (-0.05, 0, 0.0)), (66, top["R"]), (n - 1, top["R"])]}
    for side, keys in paths.items():
        m.feet[side] = np.stack([bump(n, *[(f, float(p[i])) for f, p in keys]) for i in range(3)], -1)
    toe = {"L": bump(n, (0, 0), (5, 14), (12, 52), (18, -28), (38, -20), (48, 45), (58, 25), (66, 0), (n - 1, 0)),
           "R": bump(n, (0, 0), (5, 14), (12, 56), (18, -24), (28, -20), (36, 30), (43, 0), (n - 1, 0))}
    for side in "LR":
        for bone in ("Foot.", "ToeBase."):
            m.rot[bone + side] = mul(turn(X, toe[side]), np.repeat(idle.rot[bone + side][:1], n, axis=0))
    m = mv.plant(m)
    # Both hands lie on the edge from the leap until the hips are over it.
    grip = bump(n, (0, 0), (4, 0), (11, 1), (46, 1), (57, 0), (n - 1, 0))
    for side, sign in (("L", 1), ("R", -1)):
        hold = m.copy()
        spot = np.array((sign * 0.19, edge + 0.035, wall + 0.03)) - np.stack((0 * y, 0 * y, bump(n, (0, 0), (12, 0), (n - 1, 0))), -1)
        # Under the edge the elbows hang below the hands; over it they point back.
        pole = np.stack((np.full(n, sign * 0.55), bump(n, (0, -1), (24, -1), (38, 0.5), (n - 1, 0.5)), bump(n, (0, 0.2), (24, -0.2), (38, -1), (n - 1, -1))), -1)
        mv.limb(hold, hold.places(), "UpperArm." + side, "LowerArm." + side, "Hand." + side, spot, pole)
        flat = mul(turn(Y, np.full(n, sign * -78.0)), turn(X, bump(n, (0, 0), (24, 0), (n - 1, 0))))
        hold.rot["Hand." + side] = flat
        for finger in ("Index", "Middle", "Ring", "Little"):
            for joint in (1, 2, 3):
                hold.rot["%s%d.%s" % (finger, joint, side)] = mul(turn(X, bump(n, (0, 18 * joint), (30, 18 * joint), (40, 4), (n - 1, 4))), flat)
        m = mv.mix(m, hold, mv.ARM[side], grip)
    up = bump(n, (0, 0), (6, 0), (12, 0.28), (18, 0.20), (28, 0.55), (38, 1.10), (50, 1.60), (62, HIGH), (n - 1, HIGH))
    on = bump(n, (0, 0), (18, 0.03), (34, 0.10), (50, 0.46), (66, 0.68), (n - 1, 0.68))
    return off_the_road(m, up, on), dict(height=HIGH, ahead=0.68, up=shares(up, n), on=shares(on, n))


def breathing(m, lib, length, amount=1.2):
    """A held pose that lives."""
    return mv.overlay(mv.hold(m, 0, length), lib["Idle"], mv.UPPER, amount)


def seats(lib, idle):
    down, up = lib["Sitting_Enter"], lib["Sitting_Exit"]
    lift = lambda m, a, b: mv.gaze(m, bump(len(m), (0, a), (len(m) - 1, b)))
    rest = mv.gaze(lib["Sitting_Idle"], 9)
    first = mv.between(lift(mv.retime(down, (0, 0), (62, 64), (74, 78)), 9, 9), mv.hold(idle, 0, 75), 1 - mv.ease(np.arange(75) / 14))
    last = lift(mv.retime(up, (0, 0), (50, 60)), 9, 9)
    last = mv.between(last, mv.hold(idle, 0, 51), mv.ease((np.arange(51) - 32) / 18))
    # On the ground: the animator's way up from lying, from the frame in which she sits.
    rise = free_legs(lib["LayToIdle"], bump(93, (0, 1), (20, 1), (40, 0), (92, 0)))
    pose = mv.gaze(mv.hold(rise, 40, 1), 6)
    n = 58
    get_up = mv.join(mv.hold(pose, 0, 3), mv.retime(rise, (0, 40), (24, 62), (n - 4, 92)), 8)
    k = len(get_up)
    home = mv.move(mv.hold(idle, 0, k), (get_up.feet["L"][-1] - idle.feet["L"][0]) * (1, 0, 1))
    get_up = mv.between(mv.gaze(get_up, bump(k, (0, 0), (k - 1, 9))), home, mv.ease((np.arange(k) - k + 20) / 19))
    get_down = get_up.at(np.arange(k)[::-1].astype(float))
    get_down = mv.retime(get_down, (0, 0), (k + 7, k - 1))
    return [
        ("Seat_Down", first, False, "Sits down on a bench"),
        ("Seat_Idle", breathing(rest, lib, 151, 0.8), True, "Sits upright"),
        ("Seat_Up", last, False, "Stands up from a bench"),
        ("Ground_Down", get_down, False, "Sits down on the ground"),
        ("Ground_Idle", breathing(pose, lib, 151), True, "Sits on the ground, a hand behind her"),
        ("Ground_Up", get_up, False, "Stands up from the ground"),
    ]


def water(lib, idle, swim, fall):
    """Feet first into the water until it carries her, and wading out of it again."""
    n = 54
    t = np.arange(n, dtype=float)
    tread = swim.at(np.mod(t, len(swim) - 1))
    m = mv.between(mv.hold(fall, 66, n), tread, mv.ease((t - 8) / 34))
    m.hips = tread.hips + np.stack((0 * t, bump(n, (0, 0.05), (12, -0.32), (32, 0.07), (44, -0.02), (n - 1, 0)), 0 * t), -1)
    # The water pushes the arms up as she sinks, and they press it down to come up again.
    for side, sign in (("L", 1), ("R", -1)):
        m = mv.lean(m, "UpperArm." + side, Z, sign * bump(n, (0, 0), (10, 42), (26, -12), (40, 0), (n - 1, 0)))
        m = mv.lean(m, "LowerLeg." + side, X, bump(n, (0, 0), (14, 30), (30, 0), (n - 1, 0)))
    m = mv.gaze(m, bump(n, (0, 0), (12, -8), (30, 14), (n - 1, 0)))
    m = free_legs(m)
    k = 48
    u = np.arange(k, dtype=float)
    out = mv.between(mv.hold(swim, 0, k), mv.hold(idle, 0, k), mv.ease(u / 30))
    out = mv.twist(out, X, bump(k, (0, 6), (12, 20), (28, 8), (k - 1, 0)))
    out.hips[:, 1] -= bump(k, (0, 0), (12, 0.10), (30, 0.02), (k - 1, 0))
    for side, sign in (("L", 1), ("R", -1)):
        out = mv.lean(out, "UpperArm." + side, Z, sign * bump(k, (0, 0), (14, 24), (34, 6), (k - 1, 0)))
    out = placed(out, "L", mv.hold(idle, 0, k), mv.ease(u / 10))
    out = placed(out, "R", mv.hold(idle, 0, k), mv.ease((u - 6) / 14))
    return [("Water_In", m, "Sinks in, comes up, treads"), ("Water_Out", finished(out), "Finds the ground and straightens up")]


def waits(lib, idle):
    """What she does while nobody asks anything of her. The feet stay, so any step ends it."""
    def calm(n):
        return idle.at(np.arange(n) % (len(idle) - 1))

    def weight(m, *keys):
        """Moves the weight over the left (+) or the right (-) leg."""
        side = bump(len(m), *keys)
        m = m.copy()
        m.hips = m.hips + np.stack((side * 0.05, -np.abs(side) * 0.012, 0 * side), -1)
        m = mv.lean(m, "Hips", Z, side * -4.0)
        return mv.lean(m, "Spine", Z, side * 5.0)

    n = 200
    look = weight(calm(n), (0, 0), (30, 1), (92, 1), (124, -0.8), (168, -0.8), (n - 1, 0))
    eyes = bump(n, (0, 0), (26, 40), (72, 44), (112, -38), (156, -42), (n - 1, 0))
    look = mv.twist(look, Y, np.roll(eyes, 7) * 0.32 * bump(n, (0, 0), (12, 1), (n - 14, 1), (n - 1, 0)))
    look = mv.lean(mv.lean(look, "Neck", Y, eyes * 0.3), "Head", Y, eyes * 0.5)

    n = 176
    up = bump(n, (0, 0), (44, 1), (104, 1), (142, 0), (n - 1, 0))
    reach = calm(n)
    arms = reach.copy()
    for side, sign in (("L", 1), ("R", -1)):
        places = arms.places()
        chest = places["UpperChest"]
        # Hands folded, pushed up over the head.
        spot = chest + np.stack((np.full(n, sign * 0.09), bump(n, (0, -0.15), (26, 0.10), (52, 0.62), (104, 0.63), (128, 0.30), (n - 1, -0.15)),
                                 bump(n, (0, 0.24), (26, 0.29), (52, 0.05), (104, 0.02), (128, 0.26), (n - 1, 0.2))), -1)
        pole = np.broadcast_to(np.array((sign * 1.0, -0.25, 0.25)), (n, 3))
        mv.limb(arms, places, "UpperArm." + side, "LowerArm." + side, "Hand." + side, spot, pole)
        # The fingers of both hands lie in one another, and the palms turn out and up.
        high = bump(n, (0, 0), (18, 0), (50, 1), (106, 1), (130, 0), (n - 1, 0))
        palm = np.stack((0 * high, 0.15 + high, np.cos(high * np.pi / 2) * (2 * high - 1)), -1)
        across = np.broadcast_to(np.array((-sign * 1.0, 0.0, 0.0)), (n, 3))
        hand = mul(frames(across, palm), inv(frames((X * sign)[None], -Y[None])))
        for bone in mv.below("Hand." + side):
            joint = bone[-3] if bone[-3].isdigit() else "0"
            curl = 0 if bone.startswith("Hand") else 14 * int(joint)
            arms.rot[bone] = mul(hand, turn(Z, np.full(n, -sign * float(curl))))
    reach = mv.mix(reach, arms, mv.ARM["L"] + mv.ARM["R"], bump(n, (0, 0), (24, 1), (124, 1), (156, 0), (n - 1, 0)))
    reach = mv.lean(mv.lean(reach, "Shoulder.L", Z, up * 16), "Shoulder.R", Z, up * -16)
    reach = mv.twist(reach, X, up * -9)
    reach = mv.twist(reach, Z, bump(n, (0, 0), (48, 0), (66, 7), (86, -7), (104, 0), (n - 1, 0)))
    reach = mv.lean(reach, "Head", X, up * -12)

    n = 236
    fold = weight(calm(n), (0, 0), (44, 0.9), (176, 0.9), (n - 1, 0))
    held = mv.gaze(lib["Idle_FoldArms"], 9).at(np.arange(n) % 150)
    fold = mv.mix(fold, held, mv.ARM["L"] + mv.ARM["R"], bump(n, (0, 0), (34, 1), (186, 1), (222, 0), (n - 1, 0)))
    tap = np.maximum(np.sin((np.arange(n) - 84) / 11 * np.pi), 0) * ((np.arange(n) > 84) & (np.arange(n) < 150))
    fold = mv.lean(fold, "Head", Z, bump(n, (0, 0), (60, 7), (170, 7), (n - 1, 0)))
    fold.rot["Foot.R"] = mul(turn(X, -14 * tap), fold.rot["Foot.R"])
    fold.rot["ToeBase.R"] = mul(turn(X, -14 * tap), fold.rot["ToeBase.R"])
    return [("Wait_Look", look, "Looks to one side and the other"), ("Wait_Stretch", reach, "Folds the hands and stretches"),
            ("Wait_Fold", fold, "Folds the arms and taps a foot")]


def arrive(lib, idle):
    """Comes in from a low leap and is ready at once."""
    m = mv.retime(lib["NinjaJump_Land"], (0, 1), (7, 9), (13, 14), (46, 74))
    n = len(m)
    m = mv.gaze(m, bump(n, (0, 4), (12, 16), (n - 1, 9)))
    return mv.between(m, mv.hold(idle, 0, n), mv.ease((np.arange(n) - 20) / 25))
