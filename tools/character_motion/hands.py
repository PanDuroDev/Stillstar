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


# Folded hands: how far each hand dips towards the knuckles in degrees, from the knuckles to the
# middle in metres, and how far a finger lies from its own hand's next one. Tuned by eye.
DIP, KNUCKLES, LANE = 16.0, 0.016, 0.0040
SPREAD = {"Index": 9.0, "Middle": 2.0, "Ring": -5.0, "Little": -12.0}


def folded(m, side, middle, palms, apart):
    """Where the wrist goes, and how the hand and its fingers turn, when both hands are folded.

    The fingers of each hand pass between those of the other below its knuckles, and bend round to
    rest on its back. So both hands dip towards the knuckles, and the heels of the hands lead.
    middle: the place between the hands. palms: which way they face, 0 up, 90 ahead, 180 down.
    apart: how far each hand is drawn out along its fingers.
    """
    out = 1 if side == "L" else -1
    clasp = turn((1, 0, 0), palms)
    # The arm of the left hand comes from her left, so its fingers point to her right.
    hand = mul(clasp, mul(turn((0, 0, 1), np.full(len(m), out * DIP)), np.broadcast_to(turn((0, 0, 1), np.array([180.0]))[0], (len(m), 4))))
    knuckles = np.array(((REST["Middle1." + side] - REST["Hand." + side])[0], 0.0, 0.0))
    seat = np.stack((out * KNUCKLES * np.ones(len(m)), 0 * apart, np.full(len(m), out * LANE)), -1)
    wrist = middle + rotate(clasp, seat) - rotate(hand, knuckles) - rotate(hand, np.array((out, 0.0, 0.0))) * apart[:, None]
    turns = {"Hand." + side: hand}
    straight = np.clip(apart / 0.06, 0, 1)
    for finger, spread in SPREAD.items():
        aside = mul(hand, np.broadcast_to(turn((0, 1, 0), np.array([-out * spread]))[0], hand.shape))
        for n, bend in ((1, 0.0), (2, 2 * DIP + 8), (3, 2 * DIP + 22)):
            turns["%s%d.%s" % (finger, n, side)] = mul(aside, turn((0, 0, 1), -out * (bend * (1 - straight) + 6 * n * straight)))
    for n, bend in ((1, 4), (2, 14), (3, 26)):
        turns["Thumb%d.%s" % (n, side)] = mul(hand, np.broadcast_to(turn((0, 1, 0), np.array([-out * float(bend)]))[0], hand.shape))
    return wrist, turns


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
