"""How deep a limb lies in the body, measured on the character's own mesh.

moves.solid is a simple hull with room to spare, for planning a way round the body. This is the
body itself: the shirt, the jacket, and the shorts, cut every 4 cm. The coat's tail is cloth that
gives way, so it is not part of it.
"""

import numpy as np

import joints
import moves as mv
import rig
from library import REST, mul, rotate, turn
from moves import X, Y, Z

# Centimetres from the middle line (z = 1 cm) to the surface: straight ahead, then every 30 degrees
# to her left until straight behind. Both sides are alike.
LEVELS = np.arange(0.76, 1.25, 0.04)
SURFACE = np.array((
    (8.6, 8.7, 13.7, 16.5, 15.8, 13.5, 9.7), (8.6, 10.3, 14.0, 16.5, 15.6, 13.8, 9.7), (9.8, 11.2, 14.0, 15.9, 15.4, 13.6, 10.8),
    (10.5, 11.6, 14.2, 15.3, 14.9, 13.2, 10.8), (10.2, 11.1, 13.7, 13.8, 13.0, 11.6, 9.8), (11.9, 12.5, 14.0, 13.8, 12.6, 11.2, 10.3),
    (10.7, 11.4, 12.1, 11.3, 8.8, 7.1, 6.9), (11.0, 11.5, 11.1, 9.6, 6.9, 5.6, 5.4), (11.0, 15.7, 15.8, 16.0, 14.7, 12.7, 12.5),
    (11.1, 15.6, 15.3, 16.0, 14.4, 11.7, 11.4), (11.3, 15.8, 15.4, 15.6, 15.8, 11.6, 10.6), (10.4, 15.2, 15.9, 15.9, 18.0, 12.2, 10.7),
    (7.2, 11.0, 14.6, 16.0, 19.2, 12.5, 10.9))) / 100
PARTS = (("Hips", 0.76, 0.96), ("Spine", 0.96, 1.073), ("Chest", 1.073, 1.181), ("UpperChest", 1.181, 1.24))
# Along each bone from 0 to 1: how thick the leg is there, and how far its middle lies behind the bone.
THIGH = ((0.0, 0.42, 0.46, 1.0), (0.090, 0.090, 0.062, 0.044), (0.0, 0.0, 0.0, 0.0))
SHIN = ((0.0, 0.35, 0.6, 1.0), (0.044, 0.050, 0.047, 0.038), (0.005, 0.026, 0.020, 0.002))
# Along the arm: from which bone to which, how far, and half the thickness there.
ARM = (("Hand", 0.10, 0.012), ("Hand", 0.05, 0.020), ("Hand", 0.0, 0.026), ("LowerArm", 0.70, 0.030), ("LowerArm", 0.35, 0.035), ("LowerArm", 0.0, 0.035))


def _legs(m):
    """The middle line and the thickness of both legs: side -> [(points, radii)], thigh and shin."""
    places, out = m.places(), {}
    for side in "LR":
        out[side] = []
        for a, b, (share, thick, behind) in (("UpperLeg", "LowerLeg", THIGH), ("LowerLeg", "Foot", SHIN)):
            at = np.linspace(0, 1, 13)
            start, end = places["%s.%s" % (a, side)], places["%s.%s" % (b, side)]
            back = rotate(m.rot["%s.%s" % (a, side)], -Z)
            line = start + (end - start) * at[:, None, None] + back * np.interp(at, share, behind)[:, None, None]
            out[side].append((line, np.interp(at, share, thick)))
    return out


def depth(m):
    """A test of how deep points (..., frames, 3) lie in the trunk or the legs."""
    places = m.places()
    legs = _legs(m)

    def test(points, half=0.0):
        worst = np.full(points.shape[:-1], -1.0)
        for bone, low, high in PARTS:
            axes = np.stack([rotate(m.rot[bone], axis) for axis in (X, Y, Z)], -1)
            local = np.einsum("...fi,fij->...fj", points - places[bone], axes) + REST[bone]
            angle = np.degrees(np.arctan2(np.abs(local[..., 0]), local[..., 2] - 0.01)) / 30
            level = np.clip((local[..., 1] - LEVELS[0]) / 0.04, 0, len(LEVELS) - 1)
            i, j = np.minimum(level.astype(int), len(LEVELS) - 2), np.minimum(angle.astype(int), 5)
            u, v = level - i, angle - j
            edge = (SURFACE[i, j] * (1 - v) + SURFACE[i, j + 1] * v) * (1 - u) + (SURFACE[i + 1, j] * (1 - v) + SURFACE[i + 1, j + 1] * v) * u
            inside = edge + half - np.hypot(local[..., 0], local[..., 2] - 0.01)
            worst = np.maximum(worst, np.where((local[..., 1] > low) & (local[..., 1] <= high), inside, -1))
        for side in "LR":
            for line, thick in legs[side]:
                for middle, wide in zip(line, thick):
                    worst = np.maximum(worst, wide + half - np.linalg.norm(points - middle, axis=-1))
        return worst

    return test


def arm_depth(m, side):
    """How deep an arm lies in the trunk or a leg in every frame; below zero it is free."""
    places, test = m.places(), depth(m)
    fingers = rotate(m.rot["Hand." + side], X if side == "L" else -X)
    elbow, wrist = places["LowerArm." + side], places["Hand." + side]
    spots = [(wrist + fingers * far if bone == "Hand" else elbow + (wrist - elbow) * far, half) for bone, far, half in ARM]
    return np.max([test(spot, half) for spot, half in spots], axis=0)


def leg_depth(m):
    """How deep the legs lie in each other from the lower half of the thigh down."""
    legs, worst = _legs(m), np.full(len(m), -1.0)
    left, right = (np.concatenate((legs[s][0][0][6:], legs[s][1][0])) for s in "LR")
    thick = np.concatenate((legs["L"][0][1][6:], legs["L"][1][1]))
    for a, wide in zip(left, thick):
        worst = np.maximum(worst, (wide + thick[:, None] - np.linalg.norm(a - right, axis=-1)).max(0))
    return worst


# Where a hand may give way to: 26 directions, near and far, in metres.
WAYS = np.array([(x, y, z) for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1) if x or y or z], float)
GIVE = np.concatenate((np.zeros((1, 3)), *[WAYS / np.linalg.norm(WAYS, axis=1, keepdims=True) * far for far in (0.03, 0.06, 0.09, 0.13)]))
SWIVELS = np.arange(-120, 121, 15.0)


def _elbow(m, side, shift, swivel):
    """Places of the elbow and the hand with the hand moved and the elbow turned."""
    places = m.places()
    root, elbow, tip = (places[name + side] for name in ("UpperArm.", "LowerArm.", "Hand."))
    line = joints.unit(tip - root)
    down = elbow - root - line * ((elbow - root) * line).sum(-1, keepdims=True)
    return joints.arm(root, tip + shift, np.broadcast_to(swivel, shift.shape[:-1]), down)


def _bent(m, side, shift, swivel):
    """The arm with its hand moved by shift and its elbow turned about the line to the hand; the
    hand keeps its own turn. Returns the rotations of both bones."""
    places = m.places()
    root, elbow, tip = (places[name + side] for name in ("UpperArm.", "LowerArm.", "Hand."))
    new_elbow, new_tip = _elbow(m, side, shift, swivel)
    bones = []
    for name, was, now in (("UpperArm.", elbow - root, new_elbow - root), ("LowerArm.", tip - elbow, new_tip - new_elbow)):
        # Round with the elbow first, and the short way for the rest, so that the arm never rolls.
        roll = joints.about(joints.unit(tip + shift - root), swivel)
        bones.append(mul(_short(rotate(roll, was), now), mul(roll, m.rot[name + side])))
    return bones


def _short(a, b):
    """The shortest turn from one direction to another."""
    a, b = joints.unit(a), joints.unit(b)
    return joints.unit(np.concatenate((1 + (a * b).sum(-1, keepdims=True), np.cross(a, b)), -1))


def freed(m, weapon="", limit=0.02):
    """Takes the arms out of the body. A hand gives way by as little as it needs, both hands together
    while both hold the weapon, and the elbow turns out. Blade, hand, and timing stay as they are."""
    # What a smooth way cannot free, because a quick blow is past in three frames, a tighter one may.
    for width in (3, 2, 1, 0):
        if max(arm_depth(m, "L").max(), arm_depth(m, "R").max()) <= limit + 0.005:
            break
        m = _give_way(m, weapon, limit, width)
    return m


def _give_way(m, weapon, limit, width):
    n = len(m)
    # Whatever ends as it began goes round, whether it is played so or not.
    loop = n > 20 and all(np.linalg.norm(places[0] - places[-1]) < 0.01 for places in (m.places()["Hand.L"], m.places()["Hand.R"], m.places()["Foot.L"]))
    tiled = m.at(np.arange(-n + 1, 2 * n - 2) % (n - 1) * 1.0) if loop else m
    count = len(tiled)
    # Only the neighbourhood of what is wrong is looked at; the middle one of three rounds of a loop.
    wrong = np.flatnonzero(np.maximum(arm_depth(tiled, "L"), arm_depth(tiled, "R")) > limit)
    if loop:
        wrong = wrong[(wrong >= n - 24) & (wrong < 2 * n + 22)]
    near = np.abs(np.arange(count)[:, None] - wrong).min(1) < 18
    step = 2 if near.sum() > 90 else 1
    keys = np.flatnonzero(near & ((np.arange(count) % step == 0) | ~np.roll(near, 1) | ~np.roll(near, -1)))
    body = tiled.at(keys.astype(float))
    test = depth(body)
    yaw = turn(Y, mv.heading(rotate(tiled.rot["UpperChest"], Z)))
    give = np.stack([rotate(yaw, np.broadcast_to(way, (count, 3))) for way in GIVE])
    far = np.linalg.norm(GIVE, axis=-1)
    blur = (lambda curve: mv.soften(curve, width)) if width else (lambda curve: curve)
    costs = {}
    for side in "LR":
        fingers = rotate(body.rot["Hand." + side], X if side == "L" else -X)
        table = np.zeros((len(GIVE), len(SWIVELS), len(keys)), np.float32)
        folded = _fold(body.places(), fingers, side)
        for j, swivel in enumerate(SWIVELS):
            for i, some in [(slice(k, k + 27), give[k:k + 27][:, keys]) for k in range(0, len(GIVE), 27)]:
                elbow, tip = _elbow(body, side, some, swivel)
                deep = np.max([test(tip + fingers * share if bone == "Hand" else elbow + (tip - elbow) * share, half) for bone, share, half in ARM], axis=0)
                line = joints.unit(tip - elbow)
                fold = np.degrees(np.arccos(np.clip((line * fingers).sum(-1), -1, 1)))
                missed = np.linalg.norm(tip - body.places()["Hand." + side] - some, axis=-1)
                table[i, j] = (60 * np.maximum(deep - limit + 0.006, 0) + 0.05 * np.maximum(fold - np.maximum(folded, 72), 0)
                               + 0.35 * abs(swivel) / 60 + 30 * np.maximum(missed - 0.004, 0))
        # A quick blow passes the body in three frames. The way out is there before and after them.
        wide = min(width, 2) * 2 // step
        padded = np.pad(table, ((0, 0), (0, 0), (wide, wide)), mode="edge")
        table = 0.5 * table + 0.5 * np.max([padded[..., k:k + len(keys)] for k in range(2 * wide + 1)], axis=0)
        costs[side] = table + 7 * far[:, None, None]
    # While the second hand is on the weapon, both go the same way.
    held = np.zeros(len(keys))
    if weapon in ("greatsword", "spear", "rifle", "pistol"):
        q, grip = mv.held(body, weapon)
        along = rotate(q, Z if weapon == "pistol" else Y)
        palm = body.places()["Hand.L"] + rotate(body.rot["Hand.L"], np.array((rig.PALM, -rig.PALM_DEPTH, 0.0)))
        off = palm - grip
        held = (np.linalg.norm(off - along * (off * along).sum(-1, keepdims=True), axis=-1) < 0.09).astype(float)
    apart = np.linalg.norm(GIVE[:, None] - GIVE, axis=-1)
    least = {side: costs[side].min(1) for side in "LR"}
    ways = {}
    for side, other in ("LR", "RL"):
        path = mv.best_path(least[side] + held * least[other], (apart / 0.03) ** 2 * 0.02 * max(width, 0.25) * step)
        ways[side] = blur(np.stack([np.interp(np.arange(count), keys, GIVE[path][:, i]) for i in range(3)], -1))
    together = mv.soften(np.interp(np.arange(count), keys, held), 3)[:, None]
    ways["L"] = ways["L"] * (1 - together) + ways["R"] * together
    out = tiled.copy()
    for side in "LR":
        # The nearest of the measured places stands for the one the hand really goes to.
        spot = np.linalg.norm(ways[side][keys][:, None] - GIVE, axis=-1).argmin(1)
        table = costs[side][spot, :, np.arange(len(keys))].T
        path = mv.best_path(table, (np.abs(SWIVELS[:, None] - SWIVELS) / 15) ** 2 * 0.007 * max(width, 0.25) * step)
        swivel = blur(np.interp(np.arange(count), keys, SWIVELS[path]))
        bones = _bent(tiled, side, rotate(yaw, ways[side]), swivel)
        for name, q in zip(("UpperArm.", "LowerArm."), bones):
            out.rot[name + side] = q
    return out.at(np.arange(n) + n - 1.0) if loop else out


def eased_wrist(m, held, second, most=74.0):
    """joints.relaxed for the right hand on a handle that the left one holds too: while it does, it
    goes along. second: where it holds, along the weapon from the right."""
    def spot(motion, turned):
        return motion.places()["Hand.R"] + rotate(motion.rot["Hand.R"], mv.GRIP) + rotate(turned, Y) * second

    eased, turned = joints.relaxed(m, "R", held, most)
    palm = m.places()["Hand.L"] + rotate(m.rot["Hand.L"], np.array((rig.PALM, -rig.PALM_DEPTH, 0.0)))
    holds = 1 - mv.ease((np.linalg.norm(palm - spot(m, held), axis=-1) - 0.02) / 0.10)
    bones = _bent(eased, "L", (spot(eased, turned) - spot(m, held)) * holds[:, None], np.zeros(len(m)))
    for name, q in zip(("UpperArm.L", "LowerArm.L"), bones):
        eased.rot[name] = q
    return eased, turned


def _fold(places, fingers, side):
    """How far a hand is folded on its forearm, in degrees."""
    line = joints.unit(places["Hand." + side] - places["LowerArm." + side])
    return np.degrees(np.arccos(np.clip((line * fingers).sum(-1), -1, 1)))


def free_all(made):
    """Every finished clip with its arms out of the body."""
    for one in made:
        one["motion"] = freed(one["motion"], one["weapon"])
    return made
