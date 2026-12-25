"""Closes a hand around what it holds.

Lengths come from the character's hand mesh. Hand space: u runs from the wrist to the fingertips,
v out of the palm, and w towards the thumb. Each finger joint bends until its flesh meets the
surface of the handle, so the grip fits any shape and any slant.
"""

import numpy as np

import rig
from library import PARENT, REST, frames, inv, mul, rotate, slerp, steady, turn

KNUCKLE_V = -0.0074
FLESH = (0.0143, 0.0118, 0.0100)  # Bone to skin on the palm side, joint by joint.
TIPS = {"Index": 0.024, "Middle": 0.025, "Ring": 0.021, "Little": 0.019}
LIMITS = (95, 110, 80)
RADIUS = {"sword": 0.0142, "greatsword": 0.0152, "spear": 0.0135, "magazine": 0.0165}
INDEX = {True: (18, 50, 90), False: (4, 12, 20)}  # On the trigger, or resting along the frame.

# Where the thumb's joints and tip aim, as (u, v, w).
THUMBS = {
    "wrap": ((0.030, 0.041, 0.034), (0.056, 0.053, 0.034), (0.082, 0.040, 0.030)),
    "gun": ((0.026, 0.046, 0.034), (0.054, 0.055, 0.040), (0.084, 0.055, 0.044)),
    "under": ((0.017, 0.044, 0.036), (0.026, 0.062, 0.052), (0.036, 0.080, 0.068)),
    "over": ((0.034, 0.028, 0.046), (0.062, 0.030, 0.056), (0.092, 0.030, 0.060)),
}


# An empty hand: open, at rest, and a fist. Joint by joint, no finger bends like its neighbour, and
# the last joint bends half to three quarters as much as the one before it: one tendon pulls both.
FREE = {
    "Index": ((4, 8, 3), (20, 30, 12), (70, 94, 62)),
    "Middle": ((6, 10, 4), (27, 36, 15), (78, 95, 64)),
    "Ring": ((8, 12, 5), (32, 40, 17), (80, 93, 62)),
    "Little": ((8, 14, 6), (36, 42, 18), (78, 88, 50)),
}
SPREAD = {"Index": (7, 3, 0), "Middle": (1, 0, 0), "Ring": (-5, -2, 0), "Little": (-13, -7, -2)}
REST_AT = 0.4  # Where between open (0) and a fist (1) a hand comes to rest.
LATE = {"Little": 0.0, "Ring": 0.7, "Middle": 1.4, "Index": 2.2}  # Frames; the little finger leads.


def bends(m, side, finger):
    """How far each joint of a finger is bent, in degrees."""
    out = 1 if side == "L" else -1
    before, found = "Hand." + side, []
    for joint in (1, 2, 3):
        name = "%s%d.%s" % (finger, joint, side)
        way = rotate(mul(inv(m.rot[before]), m.rot[name]), np.array((out, 0.0, 0.0)))
        found.append(np.degrees(np.arctan2(-way[:, 1], way[:, 0] * out)))
        before = name
    return np.array(found)


def later(values, delay, loop):
    """A curve some frames later."""
    at = np.arange(len(values)) - delay
    return np.interp(at % (len(values) - 1) if loop else at, np.arange(len(values)), values)


def blur(values, width, loop):
    reach = int(width * 3)
    weights = np.exp(-0.5 * (np.arange(-reach, reach + 1) / width) ** 2)
    padded = values[np.arange(-reach, len(values) + reach) % (len(values) - 1)] if loop else np.pad(values, reach, mode="edge")
    return np.convolve(padded, weights / weights.sum(), "valid")


def free(m, side, curl=None, loop=False):
    """Gives an empty hand real fingers. The library bends all joints of a hand alike, like a mitten.

    curl: 0 open to 1 fist; without it, as far as the clip closes the hand. Hands that a clip has
    closed around something are left alone.
    """
    out = 1 if side == "L" else -1
    hand, wrist, n = m.rot["Hand." + side], REST["Hand." + side], len(m)
    was = {finger: bends(m, side, finger) for finger in FREE}
    mitten = np.max([np.abs(was[f][1] - was[f][2]) for f in FREE], axis=0)
    weight = np.clip((10 - mitten) / 7, 0, 1)
    if not weight.any():
        return m
    m = m.copy()
    if curl is None:
        curl = np.maximum(np.mean([was[f].mean(0) for f in FREE], axis=0) / 77.0 * 0.92, 0.3)
    curl = np.broadcast_to(np.asarray(curl, float), n).copy()
    # Fingers trail: a hand that moves palm first opens, back first closes. A wrist bent back closes them too.
    speed = np.gradient(m.places()["Hand." + side], axis=0) * rig.FRAME_RATE
    if loop:
        # A loop goes on where it starts.
        speed[0] = speed[-1] = (speed[0] + speed[-1]) / 2
        speed = speed - speed.mean(0)
    push = -(speed * rotate(hand, np.array((0.0, -1.0, 0.0)))).sum(-1)
    local = steady(mul(inv(m.rot[PARENT["Hand." + side]]), hand))
    back = np.degrees(np.arcsin(np.clip(rotate(local, np.array((out, 0.0, 0.0)))[:, 1], -1, 1)))
    trail = 0.13 * np.tanh(blur(push, 3, loop) / 2.5) + 0.0028 * blur(np.clip(back, -50, 50), 2, loop)
    # Even at rest the fingers are never quite still.
    alive = 0.018 * np.sin(2 * np.pi * np.arange(n) / (n - 1) * max(1, round(n / 90)))
    curl = np.clip(curl + trail * (1 - 0.6 * curl) + alive * loop, 0, 1)
    marks = (0.0, REST_AT, 1.0)
    for finger, poses in FREE.items():
        amount = later(curl, LATE[finger], loop)
        side_on = np.interp(amount, marks, SPREAD[finger])
        angle = np.zeros(n)
        for joint in range(3):
            angle = angle + np.interp(amount, marks, [pose[joint] for pose in poses])
            name = "%s%d.%s" % (finger, joint + 1, side)
            bent = mul(hand, mul(turn((0, 1, 0), -side_on * out), turn((0, 0, 1), -angle * out)))
            m.rot[name] = slerp(m.rot[name], bent, weight)
    amount = 0.8 * later(curl, 1.0, loop)[:, None]
    joints = [REST["Thumb%d.%s" % (k, side)] - wrist for k in (1, 2, 3)]
    joints.append(joints[2] + (joints[2] - joints[1]) * 1.05)
    aims = [np.array((q[0] * out, -q[1], q[2])) * (1 - amount) + np.array(aim) * amount for q, aim in zip(joints[1:], THUMBS["wrap"])]
    return thumb(m, side, aims, np.zeros((n, 2)), weight)


def box(u, v):
    """Points around a rectangle's edge, from (low, high) ranges."""
    steps = np.linspace(0, 1, 9)
    across, up = u[0] + (u[1] - u[0]) * steps, v[0] + (v[1] - v[0]) * steps
    return np.concatenate([np.stack(np.broadcast_arrays(a, b), -1) for a, b in ((across, v[0]), (across, v[1]), (u[0], up), (u[1], up))])


def section(weapon, side, w):
    """The held part's outline around the grip point, at a height w towards the thumb."""
    if weapon in RADIUS:
        angles = np.linspace(0, 2 * np.pi, 24, endpoint=False)
        return np.stack((np.cos(angles), np.sin(angles)), -1) * RADIUS[weapon], "wrap"
    if side == "R":
        slant, top = (-0.22, 0.038) if weapon == "pistol" else (-0.25, 0.034)
        low, high = rig.GUN_GRIP[weapon]
        shift = slant * (top - w)
        return box((low + shift, high + shift), (-0.0145, 0.0145)), "gun"
    if weapon == "rifle":
        return box((-0.021, 0.021), (-0.014, 0.04)), "under"
    # The other hand's fingers already cover the pistol's grip.
    return box((-0.05, 0.007), (-0.014, 0.020)), "over"


def close(m, side, weapon, along, weight=1.0, trigger=False):
    """Wraps the fingers and thumb of a hand around a handle that runs along a direction."""
    m = m.copy()
    out = 1 if side == "L" else -1
    hand, wrist = m.rot["Hand." + side], REST["Hand." + side]
    weight = np.broadcast_to(np.asarray(weight, float), len(m))
    lean = rotate(inv(hand), along)
    lean = lean * np.where(lean[:, 2:] < 0, -1, 1)
    upright = np.maximum(lean[:, 2], 0.75)
    for finger, tip in TIPS.items():
        joints = [REST["%s%d.%s" % (finger, n, side)] - wrist for n in (1, 2, 3)]
        lengths = [np.linalg.norm(joints[1] - joints[0]), np.linalg.norm(joints[2] - joints[1]), tip]
        w = joints[0][2]
        outline, _ = section(weapon, side, w)
        # A slanted handle passes each finger at another place and looks wider there.
        u = rig.PALM + outline[None, :, 0] / upright[:, None] + (lean[:, 0] * out / upright * w)[:, None]
        v = rig.PALM_DEPTH + outline[None, :, 1] - (lean[:, 1] / upright * w)[:, None]
        at_u, at_v, before = np.full(len(m), joints[0][0] * out), np.full(len(m), KNUCKLE_V), np.zeros(len(m))
        turns = []
        for n in range(3):
            if finger == "Index" and side == "R" and weapon in rig.GUNS:
                angle = np.full(len(m), float(INDEX[trigger][n]))
            else:
                far = np.hypot(u - at_u[:, None], v - at_v[:, None])
                towards = np.degrees(np.arctan2(v - at_v[:, None], u - at_u[:, None]))
                towards = np.where(towards < before[:, None] - 60, towards + 360, towards)
                stop = towards - np.degrees(np.arcsin(np.clip(FLESH[n] / np.maximum(far, 1e-6), 0, 1)))
                stop = np.where(far < lengths[n] + FLESH[n], stop, np.inf)
                angle = np.clip(stop.min(-1), before, before + LIMITS[n])
            turns.append(angle)
            at_u = at_u + np.cos(np.radians(angle)) * lengths[n]
            at_v = at_v + np.sin(np.radians(angle)) * lengths[n]
            before = angle
        # One tendon bends the last two joints, so the last can't stay straight while the other folds.
        middle, last = turns[1] - turns[0], turns[2] - turns[1]
        turns[1] = turns[1] - np.maximum(0, 0.5 * middle - last) / 1.5
        for n, angle in enumerate(turns):
            name = "%s%d.%s" % (finger, n + 1, side)
            m.rot[name] = slerp(m.rot[name], mul(hand, turn((0, 0, 1), -angle * out)), weight)
    # The thumb closes the ring from the other side, next to the index finger.
    slant = np.stack((lean[:, 0], lean[:, 1]), -1) / upright[:, None]
    return thumb(m, side, THUMBS[section(weapon, side, 0)[1]], slant, weight)


def thumb(m, side, aims, slant, weight):
    """Points the thumb's joints one after another at places in hand space."""
    out = 1 if side == "L" else -1
    hand, wrist = m.rot["Hand." + side], REST["Hand." + side]
    joints = [REST["Thumb%d.%s" % (n, side)] - wrist for n in (1, 2, 3)]
    joints.append(joints[2] + (joints[2] - joints[1]) * 1.05)
    place = np.broadcast_to(joints[0], (len(m), 3))
    for n in range(3):
        line = joints[n + 1] - joints[n]
        goal = np.broadcast_to(np.asarray(aims[n], float), (len(m), 3))
        aim = goal * (out, -1, 1) - place
        aim[:, :2] += slant * goal[:, 2:]
        aim = aim / np.linalg.norm(aim, axis=-1, keepdims=True)
        side_on = np.cross(line, aim)
        side_on = np.where(np.linalg.norm(side_on, axis=-1, keepdims=True) < 1e-7, np.cross(line, (0.0, 1.0, 0.0)), side_on)
        bent = mul(frames(aim, side_on), inv(frames(np.broadcast_to(line, aim.shape), side_on)))
        name = "Thumb%d.%s" % (n + 1, side)
        m.rot[name] = slerp(m.rot[name], mul(hand, bent), weight)
        place = place + aim * np.linalg.norm(line)
    return m
