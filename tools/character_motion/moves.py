"""Editing tools for Motion clips: cutting, retiming, layering, and hand and foot placement."""

import numpy as np

import hands
import rig
from library import BONES, ORDER, PARENT, REST, Motion, frames, inv, mul, resample, rotate, slerp, steady, turn, unit

X, Y, Z = np.eye(3)
CHILDREN = {name: [b for b in BONES if PARENT[b] == name] for name in BONES}


def below(name):
    """The bone and everything it carries."""
    found = [name]
    for bone in found:
        found += CHILDREN[bone]
    return found


UPPER = below("Spine")
ARM = {side: below("Shoulder." + side) for side in "LR"}


def ease(value):
    value = np.clip(value, 0.0, 1.0)
    return value * value * value * (value * (value * 6 - 15) + 10)


def curve(length, *keys):
    """Smooth curve through (frame, value) keys that never overshoots."""
    channel = rig.Curve([(float(t), float(v)) for t, v in keys], length, False)
    return np.array([channel.at(t) for t in range(length)])


def cut(m, start, end=None):
    end = len(m) - 1 if end is None else end
    return m.at(np.arange(start, end + 0.5))


def retime(m, *keys):
    """keys: (new frame, source frame). Slows or speeds up without breaking the curves."""
    length = int(keys[-1][0]) + 1
    return m.at(curve(length, *keys))


def move(m, shift):
    m = m.copy()
    m.hips = m.hips + shift
    for side in "LR":
        m.feet[side] = m.feet[side] + shift
    return m


def spin(m, degrees):
    """Turns the whole clip, travel included, around the origin."""
    m, q = m.copy(), turn(Y, np.broadcast_to(degrees, len(m)))
    m.rot = {b: mul(q, r) for b, r in m.rot.items()}
    m.hips = rotate(q, m.hips)
    m.feet = {s: rotate(q, f) for s, f in m.feet.items()}
    return m


def join(a, b, blend=8, travel=True):
    """b follows a. The difference at the seam fades away inside b, so no speed is lost."""
    if travel:
        middle = lambda m, i: (m.feet["L"][i] + m.feet["R"][i]) / 2 * (1, 0, 1)
        b = move(b, middle(a, -1) - middle(b, 0))
    fade = 1 - ease(np.arange(len(b)) / max(blend, 1))
    rot = {}
    for bone in BONES:
        gap = mul(a.rot[bone][-1], inv(b.rot[bone][0]))
        gap = np.where(gap[0] < 0, -gap, gap)
        eased = slerp(np.broadcast_to((1.0, 0, 0, 0), (len(b), 4)), np.broadcast_to(gap, (len(b), 4)), fade)
        rot[bone] = steady(np.concatenate((a.rot[bone], mul(eased, b.rot[bone])[1:])))
    glue = lambda p, q: np.concatenate((p, (q + (p[-1] - q[0]) * fade[:, None])[1:]))
    return Motion(rot, glue(a.hips, b.hips), {s: glue(a.feet[s], b.feet[s]) for s in "LR"})


def close_loop(m, blend=20):
    """Makes the last frame equal the first by spreading the difference over the ending."""
    m = m.copy()
    length = len(m)
    fade = ease((np.arange(length) - (length - 1 - blend)) / blend)
    for bone in BONES:
        gap = mul(m.rot[bone][0], inv(m.rot[bone][-1]))
        gap = np.where(gap[0] < 0, -gap, gap)
        m.rot[bone] = mul(slerp(np.broadcast_to((1.0, 0, 0, 0), (length, 4)), np.broadcast_to(gap, (length, 4)), fade), m.rot[bone])
    m.hips = m.hips + (m.hips[0] - m.hips[-1]) * fade[:, None]
    for side in "LR":
        m.feet[side] = m.feet[side] + (m.feet[side][0] - m.feet[side][-1]) * fade[:, None]
    return m


def lean(m, bone, axis, degrees, bones=None):
    """Adds a rotation in model space to a bone and everything it carries."""
    m = m.copy()
    q = turn(axis, np.broadcast_to(degrees, len(m)))
    for name in bones or below(bone):
        m.rot[name] = mul(q, m.rot[name])
    return m


def twist(m, axis, degrees):
    """Spreads a rotation over the spine, so the back bends instead of breaking."""
    for bone, share in (("Spine", 0.3), ("Chest", 0.35), ("UpperChest", 0.35)):
        m = lean(m, bone, axis, np.asarray(degrees) * share)
    return m


def mix(a, b, bones, weight=1.0):
    """b's pose for some bones, on a's body, relative to the bone that carries them."""
    m = a.copy()
    weight = np.broadcast_to(weight, len(a)).astype(float)
    for name in [b_ for b_ in ORDER if b_ in bones]:
        above = PARENT[name]
        mine = mul(inv(a.rot[above]), a.rot[name])
        other = mul(inv(b.rot[above]), b.rot[name])
        m.rot[name] = mul(m.rot[above], slerp(mine, other, weight))
    return m


def drag(m, delays, loop):
    """Lets a joint trail the one that carries it by some frames, as loose limbs do."""
    out, length = m.copy(), len(m)
    for name in ORDER:
        above = PARENT[name]
        if above is None:
            continue
        local = steady(mul(inv(m.rot[above]), m.rot[name]))
        delay = delays.get(name, 0)
        if delay:
            times = np.arange(length) - delay
            if loop:
                period = length - 1
                wrapped = steady(np.concatenate((local[:-1], local[:-1], local[:1])))
                local = unit(resample(wrapped, times + period))
            else:
                local = unit(resample(local, np.clip(times, 0, length - 1)))
        out.rot[name] = mul(out.rot[above], local)
    return out


def limb(m, places, upper, lower, end, target, pole=None):
    """Bends a limb so its end reaches the target, keeping the way it already bends."""
    start, middle, stop = places[upper], places[lower], places[end]
    one = np.linalg.norm(REST[lower] - REST[upper])
    two = np.linalg.norm(REST[end] - REST[lower])
    reach = target - start
    length = np.clip(np.linalg.norm(reach, axis=-1, keepdims=True), abs(one - two) + 0.02, (one + two) * 0.9985)
    along = unit(reach)
    old = unit(stop - start)
    bend = (middle - start) - old * ((middle - start) * old).sum(-1, keepdims=True) if pole is None else pole
    # Carry the bend direction over to the new line first.
    if pole is None:
        axis = np.cross(old, along)
        sine = np.linalg.norm(axis, axis=-1)
        angle = np.degrees(np.arctan2(sine, (old * along).sum(-1)))
        half = np.radians(angle) / 2
        q = np.concatenate((np.cos(half)[:, None], np.sin(half)[:, None] * unit(axis)), -1)
        bend = rotate(q, bend)
    side = unit(bend - along * (bend * along).sum(-1, keepdims=True))
    cosine = (one * one + length * length - two * two) / (2 * one * length)
    knee = start + along * one * cosine + side * one * np.sqrt(np.maximum(0, 1 - cosine * cosine))
    tip = start + along * length
    if pole is not None:
        # An arm we pose ourselves takes its roll from the elbow's hinge in the T-pose. The source
        # arm cannot tell us: when it is nearly straight its hinge points anywhere.
        hinge = Y if upper.endswith("R") else -Y
        rest = unit(REST[end] - REST[upper])
        for name, line in ((upper, knee - start), (lower, tip - knee)):
            m.rot[name] = mul(frames(line, np.cross(knee - start, tip - knee)), inv(frames(rest[None], hinge[None])))
        return tip
    normal_old = np.cross(middle - start, stop - middle)
    normal_new = np.cross(knee - start, tip - knee)
    weak = np.linalg.norm(normal_old, axis=-1, keepdims=True) < 1e-5
    normal_old = np.where(weak, np.cross(middle - start, bend), normal_old)
    for name, a, b, c, d in ((upper, start, middle, start, knee), (lower, middle, stop, knee, tip)):
        q = mul(frames(d - c, normal_new), inv(frames(b - a, normal_old)))
        m.rot[name] = mul(q, m.rot[name])
    return tip


def plant(m):
    """Puts the ankles exactly where the animator had them, so planted feet do not slide."""
    m = m.copy()
    # Lower the hips a little where a leg cannot reach.
    places = m.places()
    most = np.linalg.norm(REST["LowerLeg.L"] - REST["UpperLeg.L"]) + np.linalg.norm(REST["Foot.L"] - REST["LowerLeg.L"])
    drop = np.zeros(len(m))
    for side in "LR":
        gap = places["UpperLeg." + side] - m.feet[side]
        flat = np.hypot(gap[:, 0], gap[:, 2])
        drop = np.maximum(drop, gap[:, 1] - np.sqrt(np.maximum(0, (most * 0.995) ** 2 - flat ** 2)))
    drop = np.minimum(drop, 0.06)
    smooth = np.convolve(np.pad(drop, 4, mode="edge"), np.hanning(11)[1:-1] / np.hanning(11).sum(), mode="valid")
    m.hips[:, 1] -= np.maximum(smooth, 0)
    places = m.places()
    for side in "LR":
        limb(m, places, "UpperLeg." + side, "LowerLeg." + side, "Foot." + side, m.feet[side])
    return m


# --- Weapons -----------------------------------------------------------------

# Blade or barrel (+Y) and edge or gun top (+Z) of a weapon, seen from the T-posed right hand:
# fingers along -X, palm down, thumb forwards.
HOLD = {
    "blade": (np.array((-0.30, 0.0, 1.0)), np.array((-1.0, 0.0, -0.30))),
    "gun": (np.array((-1.0, 0.0, 0.05)), np.array((0.0, 0.0, 1.0))),
}
GRIP = np.array((-rig.PALM, -rig.PALM_DEPTH, 0.0))


def held(m, weapon):
    """Weapon rotation and grip position for a weapon fixed in the right hand."""
    along, other = HOLD["gun" if weapon in rig.GUNS else "blade"]
    base = mul(frames(along[None], other[None]), inv(frames(Y[None], Z[None])))[0]
    hand = m.rot["Hand.R"]
    return mul(hand, np.broadcast_to(base, hand.shape)), m.places()["Hand.R"] + rotate(hand, GRIP)


TIP = {"sword": 0.83, "greatsword": 1.25, "spear": 1.6}
SECOND = {"greatsword": -0.17, "spear": 0.42}
ARM_LENGTH = np.linalg.norm(REST["LowerArm.L"] - REST["UpperArm.L"]) + np.linalg.norm(REST["Hand.L"] - REST["LowerArm.L"])


def soften(values, width=5):
    """Blurs a curve over time without moving its ends."""
    kernel = np.exp(-0.5 * (np.arange(-3 * width, 3 * width + 1) / width) ** 2)
    values = np.asarray(values, float)
    padded = np.pad(values, [(3 * width, 3 * width)] + [(0, 0)] * (values.ndim - 1), mode="edge")
    run = lambda column: np.convolve(column, kernel / kernel.sum(), mode="valid")
    return run(padded) if values.ndim == 1 else np.stack([run(c) for c in padded.T], -1)


def grasp(side, forearm, along, other, gun=False, inward=None):
    """Rotation of a hand closed around a handle, with a wrist that stays within reason."""
    fingers = X if side == "L" else -X
    if gun:
        return mul(frames(along, other), inv(frames(fingers[None], Z[None])))
    # Knuckles lean down when the handle runs along the forearm, so the wrist never flips over.
    # On a spear both palms turn up, so the knuckles lean inwards instead.
    forearm = unit(forearm - 0.35 * Y) if inward is None else unit(forearm + 0.45 * inward - 0.15 * Y)
    angle = np.degrees(np.arccos(np.clip((forearm * along).sum(-1), -1, 1)))
    axis = np.cross(forearm, along)
    size = np.linalg.norm(axis, axis=-1, keepdims=True)
    # A long handle lies slantwise across the palm as the arm stretches.
    tilt = np.clip(95 - angle, -20, 24) * ease(size[:, 0] / 0.15)
    half = np.radians(tilt) / 2
    q = np.concatenate((np.cos(half)[:, None], np.sin(half)[:, None] * unit(axis)), -1)
    handle = rotate(q, along)
    knuckles = unit(forearm - handle * (forearm * handle).sum(-1, keepdims=True))
    return mul(frames(handle, knuckles), inv(frames(Z[None], fingers[None])))


def reach(m, side, grip, along, other, weight=1.0, gun=False, pole=None, shape=None, inward=None):
    """Puts a hand on a handle; weight fades between the animator's arm and the grip."""
    m = m.copy()
    weight = np.broadcast_to(np.asarray(weight, float), len(m))
    palm = np.array((rig.PALM if side == "L" else -rig.PALM, -rig.PALM_DEPTH, 0.0))
    names = ["%s.%s" % (n, side) for n in ("UpperArm", "LowerArm", "Hand")]
    before = m.rot[names[2]].copy()
    places = m.places()
    source = places[names[2]]
    forearm = unit(source - places[names[1]])
    weapon = frames(along, other)
    for _ in range(5):
        if shape is None:
            hand = grasp(side, forearm, along, other, gun, inward)
            # The grip may turn on the handle, but only gradually.
            hand = mul(weapon, unit(soften(steady(mul(inv(weapon), hand)), 4)))
            if not gun:
                # Averaging can tip the hand off the handle; bring it back within a natural slant.
                thumb = rotate(hand, Z)
                tipped = np.degrees(np.arccos(np.clip((thumb * along).sum(-1), -1, 1)))
                back = np.maximum(0, tipped - 24)
                half = np.radians(back) / 2
                hand = mul(np.concatenate((np.cos(half)[:, None], np.sin(half)[:, None] * unit(np.cross(thumb, along))), -1), hand)
        else:
            hand = shape
        goal = source + (grip - rotate(hand, palm) - source) * weight[:, None]
        trial = m.copy()
        limb(trial, places, names[0], names[1], names[2], goal, pole)
        found = trial.places()
        forearm = unit(found[names[2]] - found[names[1]])
    m.rot[names[0]], m.rot[names[1]] = trial.rot[names[0]], trial.rot[names[1]]
    m.rot[names[2]] = slerp(before, hand, weight)
    for finger in rig.FINGERS:
        for joint in (1, 2, 3):
            name = "%s%d.%s" % (finger, joint, side)
            m.rot[name] = mul(m.rot[names[2]], mul(inv(before), m.rot[name]))
    return m



def clear_ground(m, weapon):
    """Lifts the wrist where a longer weapon than the animator's would cut into the ground."""
    q, grip = held(m, weapon)
    along = rotate(q, Y)
    low = np.maximum(0, 0.04 - (grip + along * TIP[weapon])[:, 1])
    if not low.any():
        return m
    need = np.degrees(np.arcsin(np.clip(low / TIP[weapon], 0, 0.6))) * 1.35
    need = soften(need, 4)
    m, axis = m.copy(), unit(np.cross(along, Y))
    half = np.radians(need) / 2
    change = np.concatenate((np.cos(half)[:, None], np.sin(half)[:, None] * axis), -1)
    for bone in below("Hand.R"):
        m.rot[bone] = mul(change, m.rot[bone])
    return m


def palms_up(m, side):
    """Inwards, as the chest sees it."""
    return rotate(m.rot["UpperChest"], -X if side == "L" else X)


def support(m, weapon, along, other, target, weight=1.0, pole=None):
    """The left hand under a rifle's handguard, or around the fingers that hold a pistol."""
    across = np.cross(along, other)
    if weapon == "rifle":
        angle = np.radians(38)
        fingers, thumb = across * np.cos(angle) + along * np.sin(angle), along * np.cos(angle) - across * np.sin(angle)
        axis = along
    else:
        angle = np.radians(28)
        fingers, thumb = along * np.cos(angle) - other * np.sin(angle), other * np.cos(angle) + along * np.sin(angle)
        axis = other
    shape = mul(frames(fingers, thumb), inv(frames(X[None], Z[None])))
    m = reach(m, "L", target, along, other, weight, True, pole, shape)
    return hands.close(m, "L", weapon, axis, weight)


def both_on_pistol(m, weight=1.0):
    q, grip = held(m, "pistol")
    return support(m, "pistol", rotate(q, Y), rotate(q, Z), grip + rotate(q, np.array(rig.SECOND_GRIP["pistol"])), weight)


def front_hand(shoulder, grip, along):
    """The front hand stays about a foot ahead; the shaft slides through it as it runs out of reach."""
    gap = shoulder - grip
    ahead = (gap * along).sum(-1)
    aside = np.linalg.norm(gap - along * ahead[:, None], axis=-1)
    return soften(np.clip(ahead + np.sqrt(np.maximum(0, 0.41 ** 2 - aside ** 2)), 0.1, 0.42), 3)


def two_hands(m, weapon, allow=1.0, turned=None):
    """The left hand joins the right on the weapon whenever the pose brings it near enough."""
    if turned is None:
        m = clear_ground(m, weapon)
    find = lambda: held(m, weapon) if turned is None else (turned, m.places()["Hand.R"] + rotate(m.rot["Hand.R"], GRIP))
    q, grip = find()
    along, other = rotate(q, Y), rotate(q, Z)
    shoulder = m.places()["UpperArm.L"]
    offset = SECOND[weapon]
    if weapon == "spear":
        offset = front_hand(shoulder, grip, along)
    target = grip + along * np.broadcast_to(offset, len(m))[:, None]
    far = np.linalg.norm(target - shoulder, axis=-1)
    pull = soften(np.clip(far - ARM_LENGTH, 0, 0.08) * (far < 0.7), 5) * allow
    shift = unit(shoulder - target) * pull[:, None]
    m = m.copy()
    places = m.places()
    kept = m.rot["Hand.R"].copy()
    limb(m, places, "UpperArm.R", "LowerArm.R", "Hand.R", places["Hand.R"] + shift)
    m.rot["Hand.R"] = kept
    q, grip = find()
    target = grip + along * np.broadcast_to(offset, len(m))[:, None]
    far = np.linalg.norm(target - m.places()["UpperArm.L"], axis=-1)
    inward = palms_up(m, "L") if weapon == "spear" else None
    trial = reach(m, "L", target, along, other, inward=inward)
    places = trial.places()
    forearm = unit(places["Hand.L"] - places["LowerArm.L"])
    bent = (forearm * rotate(trial.rot["Hand.L"], X)).sum(-1)
    # Let go when the arm is too short or the wrist would have to break.
    good = ((far < ARM_LENGTH + 0.03) & (bent > 0.35)).astype(float)
    good = (np.convolve(np.pad(good, 4, mode="edge"), np.ones(9), mode="valid") > 8.5).astype(float)
    weight = soften(good, 5) * allow
    m = reach(m, "L", target, along, other, weight, inward=inward)
    return hands.close(m, "L", weapon, along, weight)


def wield(m, weapon, grip, along, other, left=1.0, poles=(None, None)):
    """Sets the weapon where we want it and brings both hands to it."""
    gun = weapon in rig.GUNS
    across = np.cross(along, other)
    spear = weapon == "spear"
    m = reach(m, "R", grip, along, other, 1.0, gun, poles[1], inward=palms_up(m, "R") if spear else None)
    second = np.array(rig.SECOND_GRIP[weapon])
    target = grip + across * second[0] + along * second[1] + other * second[2]
    if weapon == "rifle":
        m = support(m, weapon, along, other, target, left, poles[0])
    elif spear:
        places = m.places()
        offset = front_hand(places["UpperArm.L"], grip, along)
        m = reach(m, "L", grip + along * offset[:, None], along, other, left, False, poles[0], inward=palms_up(m, "L"))
    else:
        m = reach(m, "L", target, along, other, left, gun, poles[0])
    if not gun:
        m = hands.close(m, "L", weapon, along, left)
    return m, mul(frames(along, other), inv(frames(Y[None], Z[None])))


def overlay(m, source, bones, amount=1.0, loop=True):
    """Adds how a clip moves, not where it is: breathing from an idle on any held pose."""
    m = m.copy()
    period = len(source) - 1
    index = np.arange(len(m)) % period if loop else np.minimum(np.arange(len(m)), period)
    for name in [b for b in ORDER if b in bones]:
        change = mul(source.rot[name], inv(source.rot[name][:1]))[index]
        change = np.where(change[:, :1] < 0, -change, change)
        change = slerp(np.broadcast_to((1.0, 0, 0, 0), change.shape), change, amount)
        m.rot[name] = mul(change, m.rot[name])
    m.hips = m.hips + (source.hips - source.hips[0])[index] * amount
    return m


def hold(m, frame, length):
    return m.at(np.full(length, float(frame)))


def gaze(m, up, steadiness=0.0):
    """Lifts the face; steadiness removes part of the head's own turning."""
    m = lean(lean(m, "Neck", X, -np.asarray(up) * 0.4), "Head", X, -np.asarray(up) * 0.6)
    if steadiness:
        head = m.rot["Head"]
        middle = unit(steady(head).mean(0))
        change = mul(slerp(head, np.broadcast_to(middle, head.shape), steadiness), inv(head))
        for name in below("Head"):
            m.rot[name] = mul(change, m.rot[name])
    return m


def strikes(m, weapon, count):
    """Frames where the weapon's tip, or the fist, is fastest."""
    if weapon:
        q, grip = held(m, weapon)
        tip = grip + rotate(q, Y) * 0.8
    else:
        places = m.places()
        tip = places["Hand.R"]
        other = places["Hand.L"]
        speed = np.maximum(np.linalg.norm(np.diff(tip, axis=0), axis=-1), np.linalg.norm(np.diff(other, axis=0), axis=-1))
    if weapon:
        speed = np.linalg.norm(np.diff(tip, axis=0), axis=-1)
    found = []
    for i in np.argsort(-speed):
        if all(abs(i - f) > 16 for f in found):
            found.append(int(i))
        if len(found) == count:
            break
    return sorted(found)
