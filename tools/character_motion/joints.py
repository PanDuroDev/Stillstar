"""How far the joints of an arm go, and an arm that holds a handle without breaking them.

In the T-pose the palm looks down, which is as far as the forearm turns that way. So the turn of
the hand on the forearm runs from there, over the thumb up at 90 degrees, to the palm up at 180.
"""

import numpy as np

import hands
import moves as mv
import rig
from library import REST, frames, inv, mul, rotate, steady, turn, unit
from moves import X, Y, Z

# (lowest, highest) that is comfortable, and (lowest, highest) that is possible at all; degrees.
TURN = ((25.0, 145.0), (-5.0, 172.0))
# Of the wrist: to the back of the hand is positive, and to the thumb.
BEND = ((-35.0, 40.0), (-70.0, 65.0))
SIDE = ((-22.0, 12.0), (-34.0, 22.0))


def wrist(lower, hand, side):
    """Turn on the forearm, bend, and side bend of a hand; two arrays of rotations."""
    q = mul(inv(lower), hand)
    sign = 1.0 if side == "L" else -1.0
    turned = np.degrees(2 * np.arctan2(-q[..., 1], q[..., 0]))
    turned = (turned + 90.0) % 360.0 - 90.0
    # What is left without the turn moves the fingers off the line of the forearm.
    half = np.arctan2(q[..., 1], q[..., 0])
    twist = np.stack((np.cos(half), np.sin(half), 0 * half, 0 * half), -1)
    fingers = rotate(mul(inv(twist), mul(q, np.broadcast_to((1.0, 0, 0, 0), q.shape))), sign * X)
    # The whole angle, shared out between both bends: a hand folded right back is not a straight one.
    fold = np.degrees(np.arccos(np.clip(sign * fingers[..., 0], -1, 1)))
    size = np.maximum(np.hypot(fingers[..., 1], fingers[..., 2]), 1e-6)
    return turned, fold * fingers[..., 1] / size, fold * fingers[..., 2] / size


def strain(value, zone):
    """0 in the comfortable zone, about 1 at the end of the joint, and steep beyond it."""
    (low, high), (least, most) = zone
    over = np.maximum((low - value) / (low - least), (value - high) / (most - high))
    return np.maximum(over, 0) ** 2 + 12 * np.maximum(over - 1, 0) + 20 * np.maximum(over - 0.85, 0)


def across_all(along, side):
    """A direction across a moving line that never turns about the line itself."""
    first = np.cross(along[0], side)
    if np.linalg.norm(first) < 0.1:
        first = np.cross(along[0], Z)
    out = [unit(first)]
    for line in along[1:]:
        out.append(unit(out[-1] - line * (out[-1] @ line)))
    return np.array(out)


def arm(start, tip, swivel, down):
    """Elbow for a hand's place; swivel turns it round the line from shoulder to hand."""
    one = np.linalg.norm(REST["LowerArm.L"] - REST["UpperArm.L"])
    two = np.linalg.norm(REST["Hand.L"] - REST["LowerArm.L"])
    way = tip - start
    length = np.clip(np.linalg.norm(way, axis=-1, keepdims=True), abs(one - two) + 0.02, (one + two) * 0.995)
    along = unit(way)
    base = unit(down - along * (down * along).sum(-1, keepdims=True))
    other, angle = np.cross(along, base), np.radians(swivel)[..., None]
    out = base * np.cos(angle) + other * np.sin(angle)
    cosine = (one * one + length * length - two * two) / (2 * one * length)
    return start + along * one * cosine + out * one * np.sqrt(np.maximum(0, 1 - cosine * cosine)), start + along * length


def bones(side, start, elbow, tip):
    hinge = Y if side == "R" else -Y
    rest = unit(REST["Hand." + side] - REST["UpperArm." + side])
    normal = np.cross(elbow - start, tip - elbow)
    back = inv(frames(rest[None], hinge[None]))
    return [mul(frames(line, normal), np.broadcast_to(back, line.shape[:-1] + (4,))) for line in (elbow - start, tip - elbow)]


def collar(m, side, goal, most=14.0):
    """The collar bone and shoulder blade go along with a reach: about a third of the way they are
    asked to, and never far."""
    places = m.places()
    root, end = places["Shoulder." + side], places["UpperArm." + side]
    line, way = unit(end - root), unit(goal - end)
    axis = np.cross(line, way)
    size = np.linalg.norm(axis, axis=-1)
    asked = np.degrees(np.arctan2(size, (line * way).sum(-1)))
    far = np.clip(np.linalg.norm(goal - end, axis=-1) / mv.ARM_LENGTH, 0, 1)
    angle = mv.soften(most * np.tanh(asked * far / 3 / most), 2)
    half = np.radians(angle) / 2
    m = m.copy()
    change = np.concatenate((np.cos(half)[:, None], np.sin(half)[:, None] * unit(axis)), -1)
    for name in mv.below("Shoulder." + side):
        m.rot[name] = mul(change, m.rot[name])
    return m


def hold(m, side, grip, along, weight=1.0, down=None, fixed=None):
    """Closes a hand round a handle, thumb towards the blade, and picks the turn of the hand on the
    handle, its slant, and the place of the elbow together, for all frames at once.

    fixed: rotations of a hand that may not turn, as behind a shield; then only the elbow moves.
    """
    n = len(m)
    sign = 1.0 if side == "L" else -1.0
    palm = np.array((sign * rig.PALM, -rig.PALM_DEPTH, 0.0))
    chest = m.rot["UpperChest"]
    start = m.places()["UpperArm." + side]
    if down is None:
        # Elbows hang; above the shoulders they point outwards and ahead.
        rise = mv.ease(unit(grip - start)[:, 1:2] / 0.8)
        down = np.array((sign * 0.55, -1.0, -0.15)) * (1 - rise) + np.array((sign, 0.0, 0.5)) * rise
    down = rotate(turn(Y, mv.heading(rotate(chest, Z))), np.asarray(down, float))
    # The zero of the hand's turn goes along with the handle. Measured from the chest instead, it
    # would change sides, and the hand with it, whenever the handle points straight to one side.
    level = across_all(along, rotate(turn(Y, mv.heading(rotate(chest[:1], Z))), X)[0])

    def pose(at, spin, slant, swivel):
        if fixed is None:
            a = along[at]
            fingers = np.cross(level[at], a) * np.cos(np.radians(spin))[..., None] + level[at] * np.sin(np.radians(spin))[..., None]
            across = np.cross(a, fingers)
            tilt = np.radians(slant)[..., None]
            thumb = a * np.cos(tilt) + fingers * np.sin(tilt)
            fingers = np.cross(across, thumb)
            hand = mul(frames(thumb, fingers), np.broadcast_to(inv(frames(Z[None], (sign * X)[None])), a.shape[:-1] + (4,)))
        else:
            hand = fixed[at]
        tip = grip[at] - rotate(hand, palm)
        elbow, reached = arm(start[at], tip, swivel, down[at])
        return hand, elbow, reached, tip

    keys = np.unique(np.append(np.arange(0, n, 2), n - 1))
    spins = np.arange(0, 360, 15.0) if fixed is None else np.zeros(1)
    slants = np.array((-40.0, -25.0, -8.0, 10.0, 25.0, 40.0)) if fixed is None else np.zeros(1)
    swivels = np.arange(-60, 76, 15.0) if fixed is None else np.arange(-152, 153, 8.0)
    choice = np.stack(np.meshgrid(spins, slants, swivels, indexing="ij"), -1).reshape(-1, 3)
    at = np.broadcast_to(keys, (len(choice), len(keys)))
    spread = [np.broadcast_to(choice[:, i:i + 1], at.shape) for i in range(3)]
    hand, elbow, reached, tip = pose(at, *spread)
    upper, lower = bones(side, start[at], elbow, reached)
    turned, bend, aside = wrist(lower, hand, side)
    test = mv.solid(m.at(keys.astype(float)), 0.035)
    deep = np.max([test(elbow), test((elbow + reached) / 2)], axis=0)
    cost = (strain(turned, TURN) + strain(bend, BEND) + strain(aside, SIDE) + 40 * np.linalg.norm(reached - tip, axis=-1)
            + 30 * np.maximum(deep - 0.01, 0) + 0.25 * (spread[2] / 60) ** 2 + 0.1 * (spread[1] / 25) ** 2)
    keep = np.argsort((cost - cost.min(0)).min(-1) + 0.1 * (cost - cost.min(0)).mean(-1))[:1300]
    choice, cost = choice[keep], cost[keep]
    angle = np.radians(choice[:, 0])
    change = mv.apart(np.column_stack((np.cos(angle), np.sin(angle), choice[:, 1] / 60, choice[:, 2] / 60)))
    chosen = choice[mv.best_path(cost, 0.9 * change ** 2 + 0.03 * change)]
    chosen[:, 0] = np.degrees(np.unwrap(np.radians(chosen[:, 0])))
    smooth = mv.soften(np.stack([np.interp(np.arange(n), keys, chosen[:, i]) for i in range(3)], -1), 2)
    hand, elbow, reached, _ = pose(np.arange(n), smooth[:, 0], smooth[:, 1], smooth[:, 2])
    upper, lower = bones(side, start, elbow, reached)
    weight = np.broadcast_to(np.asarray(weight, float), n)
    out, before = m.copy(), m.rot["Hand." + side]
    for name, q in (("UpperArm.", upper), ("LowerArm.", lower), ("Hand.", hand)):
        out.rot[name + side] = mv.morph(m.rot[name + side], q, weight)
    for finger in rig.FINGERS:
        for joint in (1, 2, 3):
            name = "%s%d.%s" % (finger, joint, side)
            out.rot[name] = mul(out.rot["Hand." + side], mul(inv(before), m.rot[name]))
    return out


def both(m, weapon, grip, along, edge, offset):
    """Both hands on one handle; offset: where the left hand holds, along the weapon from the right."""
    second = grip + along * np.broadcast_to(np.asarray(offset, float), len(m))[:, None]
    m = collar(collar(m, "R", grip), "L", second)
    m = hold(hold(m, "R", grip, along), "L", second, along)
    m = hands.close(m, "L", weapon, along)
    return m, blade_of(along, edge)


def round_body(m, side, start, end):
    """Leads a free hand from one frame's place to another's round the outside of the trunk.

    Joint by joint the short way from behind the back to the front leads through the belly. Here the
    hand's place is read as an angle about the trunk, a distance from it, and a height. The elbow
    takes the turn that keeps the arm clear, and the ends of the way stay as they were.
    """
    sign = 1.0 if side == "L" else -1.0
    names = [n + side for n in ("UpperArm.", "LowerArm.", "Hand.")]
    places, count = m.places(), end - start + 1
    span = slice(start, end + 1)
    wide, deep, middle = mv.TRUNK
    yaw = np.radians(np.unwrap(mv.heading(rotate(m.rot["UpperChest"], Z)), period=360))
    hips, chest = places["Hips"], places["UpperChest"]

    def axis(height):
        share = np.clip((height - hips[:, 1]) / (chest[:, 1] - hips[:, 1]), 0, 1)[:, None]
        return hips + (chest - hips) * share

    wrist = places[names[2]]
    away = wrist - axis(wrist[:, 1])
    x = (away[:, 0] * np.cos(yaw) - away[:, 2] * np.sin(yaw)) * sign / wide
    z = (away[:, 0] * np.sin(yaw) + away[:, 2] * np.cos(yaw) - middle) / deep
    # 0 is ahead, 90 her own side, 180 behind.
    angle = (np.degrees(np.arctan2(x, z)) + 90) % 360 - 90
    far, height = np.hypot(x, z), wrist[:, 1] - hips[:, 1]
    go = mv.ease(np.arange(count) / (count - 1))
    way = lambda track: track[start] + (track[end] - track[start]) * go
    bulge = np.sin(np.pi * go) * 0.12
    turned, out = np.radians(way(angle)), np.maximum(way(far), 1.36 * np.clip(np.minimum(go, 1 - go) * 8, 0, 1)) + bulge
    local = np.stack((np.sin(turned) * out * wide * sign, 0 * out, np.cos(turned) * out * deep + middle), -1)
    high = way(height) + hips[span, 1]
    c, s = np.cos(yaw[span]), np.sin(yaw[span])
    full = np.zeros(len(m))
    full[span] = high
    goal = axis(full)[span] + np.stack((local[:, 0] * c + local[:, 2] * s, 0 * c, -local[:, 0] * s + local[:, 2] * c), -1)
    goal[:, 1] = high

    root, elbow_was = places[names[0]][span], places[names[1]][span]
    down = np.stack((-0.5 * s, -1.0 + 0 * c, -0.5 * c), -1)
    swivels = np.arange(-120, 121, 10.0)
    elbow, tip = arm(root[None], goal[None], np.broadcast_to(swivels[:, None], (len(swivels), count)), down[None])
    body = m.at(np.arange(start, end + 1).astype(float))
    test = mv.solid(body, 0.035)
    inside = np.max([test(elbow), test(elbow * 0.35 + tip * 0.65), test(elbow * 0.7 + tip * 0.3)], axis=0)
    cost = 60 * np.maximum(inside - 0.01, 0) + 0.15 * np.abs(swivels / 60)[:, None]
    cost[:, [0, -1]] += 30 * np.linalg.norm(elbow - elbow_was, axis=-1)[:, [0, -1]]
    change = (np.abs(swivels[:, None] - swivels) / 10) ** 2 * 0.12
    chosen = mv.soften(swivels[mv.best_path(cost, change)], 3)
    elbow, tip = arm(root, goal, chosen, down)
    upper, lower = bones(side, root, elbow, tip)
    # The wrist goes from its one bend to the other, whatever the forearm does meanwhile.
    bent = mul(inv(lower), m.rot[names[2]][span])
    palm = mul(lower, mv.morph(np.broadcast_to(bent[:1], bent.shape), np.broadcast_to(bent[-1:], bent.shape), go))
    # The ends keep the turn of their own bones.
    rim = np.clip(np.minimum(np.arange(count), np.arange(count)[::-1]) / 5, 0, 1)
    rim = mv.ease(rim)
    out_m = m.copy()
    before = m.rot[names[2]]
    for name, q in zip(names, (upper, lower, palm)):
        track = out_m.rot[name].copy()
        track[span] = mv.morph(m.rot[name][span], q, rim)
        out_m.rot[name] = track
    for bone in mv.below(names[2])[1:]:
        out_m.rot[bone] = mul(out_m.rot[names[2]], mul(inv(before), m.rot[bone]))
    return out_m


def blade_of(along, edge):
    """A weapon's rotations from where its blade and its edge point."""
    return mul(frames(along, edge), np.broadcast_to(inv(frames(Y[None], Z[None])), (len(along), 4)))


def about(axis, degrees):
    """A turn about a line that moves."""
    half = np.radians(np.broadcast_to(degrees, len(axis))) / 2
    return np.concatenate((np.cos(half)[:, None], np.sin(half)[:, None] * axis), -1)


def relaxed(m, side, held=None, most=76.0):
    """Brings a wrist that folds too far back within its limit. What the hand holds goes along with it.

    Returns the motion and the weapon's rotations."""
    places = m.places()
    line = unit(places["Hand." + side] - places["LowerArm." + side])
    fingers = rotate(m.rot["Hand." + side], X if side == "L" else -X)
    over = np.maximum(np.degrees(np.arccos(np.clip((line * fingers).sum(-1), -1, 1))) - most, 0)
    if not over.any():
        return m, held
    # The whole neighbourhood of the worst frame turns, so that the hand does not twitch there.
    wide = np.pad(over, 3, mode="edge")
    wide = np.max([wide[i:i + len(m)] for i in range(7)], axis=0)
    back = about(unit(np.cross(fingers, line)), mv.soften(wide, 3))
    m = m.copy()
    for name in mv.below("Hand." + side):
        m.rot[name] = mul(back, m.rot[name])
    return m, None if held is None else mul(back, held)


def swung(m, side, limit=0.02):
    """Turns the elbow about the line from the shoulder to the wrist where the arm lies in the body.
    The hand stays, and the arm keeps its own path wherever that is free."""
    names = [n + side for n in ("UpperArm.", "LowerArm.", "Hand.")]
    places, n = m.places(), len(m)
    root, elbow, tip = (places[name] for name in names)
    along, test = unit(tip - root), mv.solid(m, 0.03)
    base = root + along * ((elbow - root) * along).sum(-1, keepdims=True)
    angles = np.arange(-100, 101, 10.0)
    turns = np.stack([about(along, angle) for angle in angles])
    spot = base + rotate(turns, elbow - base)
    deep = np.max([test(spot), test((spot + tip) / 2), test(spot + (root - spot) * 0.35)], axis=0)
    hand = np.broadcast_to(m.rot[names[2]], turns.shape)
    turned, bend, aside = wrist(mul(turns, m.rot[names[1]]), hand, side)
    cost = 40 * np.maximum(deep - limit, 0) + (np.abs(angles) / 60)[:, None] * 0.4 + 0.3 * (strain(turned, TURN) + strain(bend, BEND) + strain(aside, SIDE))
    chosen = angles[mv.best_path(cost, (np.abs(angles[:, None] - angles) / 10) ** 2 * 0.1)]
    q = about(along, mv.soften(chosen, 3))
    out = m.copy()
    for name in names[:2]:
        out.rot[name] = mul(q, m.rot[name])
    return out
