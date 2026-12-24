"""Walks and runs built from animators' rules: contact, down, passing, and up.

The library's gaits keep the hips from turning, hold the elbows behind the back, and run on two
rails. Here the hips turn with the leading leg and the chest against them, the foot rolls from
the heel over the ball to the toes, both feet land near the middle line, and what hangs from
the body follows a little late. The fingers still come from the library's clip.
"""

import numpy as np

import moves as mv
from library import ORDER, PARENT, REST, Motion, frames, inv, mul, rotate, turn, unit

X, Y, Z = np.eye(3)
TAU = 2 * np.pi
BALL = REST["ToeBase.L"] - REST["Foot.L"]
HEEL = 0.15  # From the ball of the foot back to the heel.

# speed: metres per second at which a planted foot stands still. stance: the part of the loop a foot
# is down. front: where the ball lands, ahead of the hips. line: from the middle to each foot.
# strike and push: the foot's angle as it lands and as it leaves, toes up being positive.
# swing: (part of the swing, ball ahead of the hips, ball above the ground, angle of the foot).
# rise and bob: the hips' middle height against standing, and half their rise and fall.
# hips and chest: (lean, turn, tilt). arm: (middle, half swing, elbow behind, elbow in front, out, across).
GAITS = {
    "Walk": dict(
        frames=80, speed=1.05, stance=0.6, front=0.40, line=0.045, strike=20, push=-52,
        swing=((0.3, -0.26, 0.10, -50), (0.55, 0.10, 0.05, -14), (0.8, 0.40, 0.055, 14)),
        rise=-0.022, bob=0.017, sway=0.022, hips=(2, 7, 5), chest=(4, 7, 2.5), head=9, arm=(-2, 21, 14, 34, 13, 12)),
    "Jog_Fwd": dict(
        frames=55, speed=2.8, stance=0.24, front=0.25, line=0.035, strike=7, push=-50,
        swing=((0.26, -0.44, 0.13, -72), (0.52, -0.10, 0.13, -46), (0.8, 0.27, 0.07, -4)),
        rise=-0.045, bob=0.03, sway=0.014, hips=(9, 9, 5), chest=(15, 14, 3), head=13, arm=(-14, 36, 72, 98, 17, 24)),
    "Sprint": dict(
        frames=40, speed=6.2, stance=0.17, front=0.25, line=0.025, strike=2, push=-58,
        swing=((0.24, -0.56, 0.24, -88), (0.52, -0.10, 0.24, -62), (0.8, 0.34, 0.11, -8)),
        rise=-0.055, bob=0.034, sway=0.01, hips=(15, 11, 5), chest=(25, 19, 3.5), head=17, arm=(-16, 52, 74, 108, 16, 26)),
}
# When each foot lands. scripts/player/player_animator.gd holds the same numbers.
LANDING = {"L": 0.04, "R": 0.54}
# How late the parts are that follow, as parts of the loop.
CHEST_LATE, HEAD_LATE, FOREARM_LATE = 0.03, 0.06, 0.045


def path(times, keys, start, end):
    """A smooth curve through (time, value) keys, with a given slope at each end."""
    t, v = np.array(keys, float).T
    n, gap = len(t), np.diff(t)
    system, right = np.zeros((n, n)), np.zeros(n)
    system[0, 0] = system[-1, -1] = 1
    right[0], right[-1] = start, end
    for i in range(1, n - 1):
        system[i, i - 1:i + 2] = 1 / gap[i - 1], 2 * (1 / gap[i - 1] + 1 / gap[i]), 1 / gap[i]
        right[i] = 3 * ((v[i] - v[i - 1]) / gap[i - 1] ** 2 + (v[i + 1] - v[i]) / gap[i] ** 2)
    slope = np.linalg.solve(system, right)
    i = np.clip(np.searchsorted(t, times, side="right") - 1, 0, n - 2)
    u, h = (times - t[i]) / gap[i], gap[i]
    return ((1 + 2 * u) * (1 - u) ** 2 * v[i] + u * (1 - u) ** 2 * h * slope[i]
            + u * u * (3 - 2 * u) * v[i + 1] + u * u * (u - 1) * h * slope[i + 1])


def ease(x):
    x = np.clip(x, 0, 1)
    return x * x * (3 - 2 * x)


def roll_foot(phase, g):
    """Ball of the foot (ahead, up), the foot's angle, and the toes' angle; phase 0 is the landing."""
    down = g["stance"]
    travel = g["speed"] * g["frames"] / 60 * down
    planted = phase < down
    u, s = phase / down, (phase - down) / (1 - down)
    pitch = g["strike"] * (1 - ease(u / 0.2)) + g["push"] * np.clip((u - 0.42) / 0.58, 0, 1) ** 1.7
    # While the toes are up, the foot stands on its heel.
    up = HEEL * np.sin(np.radians(np.maximum(pitch, 0)))
    ahead = g["front"] - travel * u
    slope = -travel * (1 - down) / down
    keys = g["swing"]
    last = 1.7 * g["push"] / 0.58 * (1 - down) / down
    lift = HEEL * np.sin(np.radians(max(g["strike"], 0)))
    ahead = np.where(planted, ahead, path(s, [(0, g["front"] - travel)] + [(k[0], k[1]) for k in keys] + [(1, g["front"])], slope, slope))
    up = np.where(planted, up, path(s, [(0, 0)] + [(k[0], k[2]) for k in keys] + [(1, lift)], 0.25, -0.25))
    pitch = np.where(planted, pitch, path(s, [(0, g["push"])] + [(k[0], k[3]) for k in keys] + [(1, g["strike"])], last * 0.6, 0))
    # On the ground the toes stay flat while the heel peels off; in the air they follow the foot.
    toes = np.where(planted, np.maximum(pitch, 0), pitch + (0 - pitch) * (1 - ease(s / 0.3)))
    return ahead, np.maximum(up, 0), pitch, toes


def pose(lean, yaw, tilt):
    """Leans forward, then tilts (left side up), then turns to the left; degrees."""
    return mul(turn(Y, yaw), mul(turn(Z, tilt), turn(X, lean)))


def build(name, source):
    """One loop of a gait, with the fingers and collar bones of the library's clip."""
    g = GAITS[name]
    count = g["frames"] + 1
    time = np.arange(count) / g["frames"]
    wave = lambda late=0.0, times=1: np.cos(TAU * times * (time - LANDING["L"] - late))
    source = source.at(np.linspace(0, len(source) - 1, count))
    local = {b: mul(inv(source.rot[PARENT[b]]), source.rot[b]) if PARENT[b] else source.rot[b] for b in ORDER}
    half = np.full(count, 1.0)

    # Down comes a quarter of a step after the landing, and up a quarter before the next one.
    height = REST["Hips"][1] + g["rise"] - g["bob"] * wave(0.125, 2)
    side = g["sway"] * wave(g["stance"] / 2)
    surge = 0.008 * wave(0.02, 2)
    hips = np.stack((side, height, REST["Hips"][2] + surge), -1)

    lean, yaw, tilt = g["hips"]
    pelvis = pose((lean + 1.5 * wave(0.125, 2)), -yaw * wave(-0.02), tilt * wave(g["stance"] / 2))
    lean, yaw, tilt = g["chest"]
    chest = pose(lean + 2.0 * wave(0.155, 2), yaw * wave(CHEST_LATE), -tilt * wave(g["stance"] / 2 + CHEST_LATE))
    rot = {"Hips": pelvis, "UpperChest": chest,
           "Spine": mv.slerp(pelvis, chest, 0.33 * half), "Chest": mv.slerp(pelvis, chest, 0.68 * half)}
    # The eyes stay on the road; the head only breathes with the steps.
    rot["Head"] = pose(g["head"] + 1.8 * wave(0.125 + HEAD_LATE, 2), 0.18 * yaw * wave(HEAD_LATE), 1.2 * wave(HEAD_LATE + 0.1))
    rot["Neck"] = mv.slerp(chest, rot["Head"], 0.5 * half)

    feet = {}
    for s, sign in (("L", 1), ("R", -1)):
        ahead, up, pitch, toes = roll_foot((time - LANDING[s]) % 1.0, g)
        # The toes point out a little, as they do under relaxed hips.
        out = turn(Y, np.full(count, sign * 5.0))
        rot["Foot." + s] = mul(out, turn(X, -pitch))
        rot["ToeBase." + s] = mul(out, turn(X, -toes))
        ball = np.stack((np.full(count, sign * g["line"]) + side * 0.25, REST["ToeBase.L"][1] + up, ahead), -1)
        feet[s] = ball - rotate(rot["Foot." + s], BALL * (sign, 1, 1))
        rot["UpperLeg." + s] = pelvis
        rot["LowerLeg." + s] = pelvis
    for b in ORDER:
        if b not in rot:
            rot[b] = mul(rot[PARENT[b]], local[b])
    m = Motion(rot, hips, feet)

    middle, swing, behind, front, outward, across = g["arm"]
    places = m.places()
    for s, sign in (("L", 1), ("R", -1)):
        # Each arm goes with the other leg; the forearm trails it.
        go = -sign * wave(0.0)
        trail = 0.5 - 0.5 * sign * wave(FOREARM_LATE)
        collar = mul(chest, mul(turn(Y, -sign * 5 * go), turn(Z, np.full(count, -sign * 4.0))))
        m.rot["Shoulder." + s] = collar
        shoulder = places["Shoulder." + s] + rotate(collar, REST["UpperArm." + s] - REST["Shoulder." + s])
        angle, spread = np.radians(middle + swing * go), np.radians(outward - 4 * go)
        upper = np.stack((sign * np.sin(spread), -np.cos(spread) * np.cos(angle), np.cos(spread) * np.sin(angle)), -1)
        bend = np.radians(behind + (front - behind) * trail)
        inward = np.radians(across * trail)
        ahead = unit(np.stack((-sign * np.sin(inward), np.zeros(count), np.cos(inward)), -1))
        ahead = unit(ahead - upper * (ahead * upper).sum(-1, keepdims=True))
        fore = upper * np.cos(bend)[:, None] + ahead * np.sin(bend)[:, None]
        one = np.linalg.norm(REST["LowerArm.L"] - REST["UpperArm.L"])
        two = np.linalg.norm(REST["Hand.L"] - REST["LowerArm.L"])
        turned = mv.slerp(chest, np.broadcast_to((1.0, 0, 0, 0), chest.shape), 0.35 * half)
        elbow = shoulder + rotate(turned, upper) * one
        hand = elbow + rotate(turned, fore) * two
        spots = {"UpperArm." + s: shoulder, "LowerArm." + s: elbow, "Hand." + s: hand}
        mv.limb(m, spots, "UpperArm." + s, "LowerArm." + s, "Hand." + s, hand, elbow - (shoulder + hand) / 2)
        # A loose wrist lags behind the forearm.
        loose = turn(Z, -sign * (6 + 7 * -sign * np.sin(TAU * (time - LANDING["L"] - FOREARM_LATE))))
        for b in ORDER:
            if b == "Hand." + s:
                m.rot[b] = mul(m.rot["LowerArm." + s], loose)
            elif b.endswith("." + s) and b[:-2].rstrip("123") in ("Thumb", "Index", "Middle", "Ring", "Little"):
                m.rot[b] = mul(m.rot[PARENT[b]], local[b])
    # Knees point where the toes do.
    places = m.places()
    for s, sign in (("L", 1), ("R", -1)):
        spots = {"UpperLeg." + s: places["UpperLeg." + s], "Foot." + s: feet[s]}
        spots["LowerLeg." + s] = (spots["UpperLeg." + s] + feet[s]) / 2 + rotate(turn(Y, np.full(count, sign * 4.0)), Z) * 0.2
        straight(m, spots, s)
    return m


def straight(m, spots, s):
    """Bends a leg from the T-pose with the knee forward, so its roll never comes from the source."""
    start, end = spots["UpperLeg." + s], spots["Foot." + s]
    one = np.linalg.norm(REST["LowerLeg.L"] - REST["UpperLeg.L"])
    two = np.linalg.norm(REST["Foot.L"] - REST["LowerLeg.L"])
    reach = end - start
    length = np.clip(np.linalg.norm(reach, axis=-1, keepdims=True), 0.1, (one + two) * 0.997)
    along = unit(reach)
    bend = spots["LowerLeg." + s] - start
    side = unit(bend - along * (bend * along).sum(-1, keepdims=True))
    cosine = (one * one + length * length - two * two) / (2 * one * length)
    knee = start + along * one * cosine + side * one * np.sqrt(np.maximum(0, 1 - cosine * cosine))
    tip = start + along * length
    hinge = unit(np.cross(side, along))
    for name, line, rest in (("UpperLeg.", knee - start, REST["LowerLeg." + s] - REST["UpperLeg." + s]),
                             ("LowerLeg.", tip - knee, REST["Foot." + s] - REST["LowerLeg." + s])):
        flat = unit(np.cross(Z, unit(rest)))
        m.rot[name + s] = mul(frames(line, hinge), inv(frames(unit(rest)[None], flat[None])))
