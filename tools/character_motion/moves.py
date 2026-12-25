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


def even_pace(m):
    """Moves the body of a gait to and fro until the foot that carries it goes back at one speed, so
    that it can stand still on the ground. No joint turns. Returns the gait and that speed in m/s."""
    places, n = m.places(), len(m) - 1
    feet = [places["ToeBase." + side][:n] for side in "LR"]
    back = np.stack([np.roll(foot[:, 2], -1) - foot[:, 2] for foot in feet])
    carries = np.stack([np.exp(-(foot[:, 1] - foot[:, 1].min()) / 0.008) * (speed < 0.005) + 1e-6 for foot, speed in zip(feet, back)])
    pace = (back * carries).sum(0) / carries.sum(0)
    kernel = np.hanning(11) / np.hanning(11).sum()
    pace = np.convolve(np.concatenate((pace[-5:], pace, pace[:5])), kernel, "valid")
    shift = np.concatenate(((0.0,), np.cumsum(pace.mean() - pace)))
    shift -= shift.mean()
    return move(m, np.stack((0 * shift, 0 * shift, shift), -1)), -pace.mean() * 60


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


def smooth_loop(m, width):
    """Blurs a loop over time, across its seam too, so that no speed jumps where it starts again."""
    m, n = m.copy(), len(m) - 1
    def blur(values):
        wide = soften(np.concatenate([values[:-1]] * 3 + [values[:1]]), width)
        return np.concatenate((wide[n:2 * n], wide[n:n + 1]))
    for bone in BONES:
        track = steady(m.rot[bone])
        if (track[0] * track[-1]).sum() < 0:
            raise ValueError("%s turns round once in every loop" % bone)
        m.rot[bone] = unit(blur(track))
    m.hips = blur(m.hips)
    m.feet = {s: blur(f) for s, f in m.feet.items()}
    return m


def between(a, b, amount):
    """From one motion to another of the same length: 0 is a, 1 is b."""
    m, amount = a.copy(), np.broadcast_to(np.asarray(amount, float), len(a))
    for name in ORDER:
        above = PARENT[name]
        local = lambda t: t.rot[name] if above is None else mul(inv(t.rot[above]), t.rot[name])
        turned = morph(local(a), local(b), amount)
        m.rot[name] = turned if above is None else mul(m.rot[above], turned)
    m.hips = a.hips + (b.hips - a.hips) * amount[:, None]
    m.feet = {s: a.feet[s] + (b.feet[s] - a.feet[s]) * amount[:, None] for s in "LR"}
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


def mix(a, b, bones, weight=1.0, one_way=False):
    """b's pose for some bones, on a's body, relative to the bone that carries them.

    one_way: no bone changes the way it turns in the middle of a fade; see morph()."""
    m = a.copy()
    weight = np.broadcast_to(weight, len(a)).astype(float)
    for name in [b_ for b_ in ORDER if b_ in bones]:
        above = PARENT[name]
        mine = mul(inv(a.rot[above]), a.rot[name])
        other = mul(inv(b.rot[above]), b.rot[name])
        m.rot[name] = mul(m.rot[above], (morph if one_way else slerp)(mine, other, weight))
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


def fist():
    """How a blade lies in the right hand; its turn from the hand's."""
    along, other = HOLD["blade"]
    return mul(frames(along[None], other[None]), inv(frames(Y[None], Z[None])))[0]


def held(m, weapon):
    """Weapon rotation and grip position for a weapon fixed in the right hand."""
    along, other = HOLD["gun" if weapon in rig.GUNS else "blade"]
    base = mul(frames(along[None], other[None]), inv(frames(Y[None], Z[None])))[0]
    hand = m.rot["Hand.R"]
    return mul(hand, np.broadcast_to(base, hand.shape)), m.places()["Hand.R"] + rotate(hand, GRIP)


TIP = {"sword": 0.83, "greatsword": 1.25, "spear": 1.8}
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
    m.rot[names[2]] = morph(before, hand, weight)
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


def fetch(m, weapon, stops):
    """The left hand leaves the gun, takes a fresh magazine from the hip, and seats it.

    stops: (frame, place, distance). Places are "gun", the usual support; "well", the fist on the
    magazine, `distance` short of its seat; "belt", the pouch on the left hip. The hand's own path
    is blended, not the arm's joints, so it runs straight where a magazine has to slide.
    """
    n = len(m)
    q, grip = held(m, weapon)
    seat, slide = (np.array(v) for v in rig.MAGAZINE[weapon])
    slide = slide / np.linalg.norm(slide)
    places = m.places()
    support_places = m.places()
    palm = np.array((rig.PALM, -rig.PALM_DEPTH, 0.0))
    # A fist around the magazine: thumb towards the gun, knuckles towards the muzzle.
    fist = mul(q, np.broadcast_to(mul(frames(slide[None], Y[None]), inv(frames(Z[None], X[None])))[0], q.shape))
    hips = m.rot["Hips"]
    pouch_turn = mul(hips, np.broadcast_to(mul(frames(np.array((0.0, 0.75, 0.65))[None], np.array((-0.15, -0.65, 0.75))[None]), inv(frames(Z[None], X[None])))[0], q.shape))
    pouch = places["Hips"] + rotate(hips, np.array((0.215, 0.03, 0.05)))
    spots, turns, grips = [], [], []
    for _, place, distance in stops:
        if place == "gun":
            spots.append(support_places["Hand.L"]), turns.append(m.rot["Hand.L"]), grips.append(0.0)
        elif place == "well":
            spots.append(grip + rotate(q, seat - slide * distance) - rotate(fist, palm)), turns.append(fist), grips.append(1.0)
        else:
            spots.append(pouch - rotate(pouch_turn, palm)), turns.append(pouch_turn), grips.append(1.0)
    path, hand, closed = spots[0].copy(), turns[0].copy(), np.zeros(n)
    for i in range(len(stops) - 1):
        a, b = stops[i][0], stops[i + 1][0]
        at = np.arange(n)
        part = ease((at - a) / max(b - a, 1))
        now = at >= a
        path[now] = (spots[i] + (spots[i + 1] - spots[i]) * part[:, None])[now]
        hand[now] = slerp(turns[i], turns[i + 1], part)[now]
        closed[now] = (grips[i] + (grips[i + 1] - grips[i]) * part)[now]
    away = soften((closed > 0.001).astype(float), 1)
    done = m.copy()
    pole = np.broadcast_to(np.array((0.8, -1.0, -0.35)), (n, 3))
    limb(done, places, "UpperArm.L", "LowerArm.L", "Hand.L", path, pole)
    before = m.rot["Hand.L"]
    for bone in ("UpperArm.L", "LowerArm.L"):
        done.rot[bone] = slerp(m.rot[bone], done.rot[bone], away)
    done.rot["Hand.L"] = hand
    for bone in below("Hand.L"):
        if bone != "Hand.L":
            done.rot[bone] = mul(hand, mul(inv(before), m.rot[bone]))
    return hands.close(done, "L", "magazine", rotate(hand, Z), closed)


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


def heading(v):
    """Degrees around the body: 0 ahead, positive to the left."""
    return np.degrees(np.arctan2(v[:, 0], v[:, 2]))


def face(m, *keys):
    """Turns the chest to given headings; the spine shares the turn and the head keeps its aim."""
    turned = curve(len(m), *keys) - np.degrees(np.unwrap(np.radians(heading(rotate(m.rot["UpperChest"], Z)))))
    return lean(twist(m, Y, turned), "Head", Y, -turned)


def carry(m, first, second, amount, behind=None):
    """Moves a weapon between two tracks of (grip, rotation) on an arc around the body.

    Blending joints takes the shortest way, even through the back. Here the hand and the blade
    travel around the front. `behind` is "R" when the first track ends behind the back, reached
    from the right, so the way home is the way it came.
    """
    center = m.places()["UpperChest"]
    amount = np.asarray(amount, float)
    parts = []
    for grip, q in (first, second):
        away, along = grip - center, rotate(q, Y)
        parts.append((heading(away), np.hypot(away[:, 0], away[:, 2]), away[:, 1], heading(along), np.degrees(np.arcsin(np.clip(along[:, 1], -1, 1)))))
    if behind == "R":
        for i in (0, 3):
            parts[0][i][parts[0][i] > 60] -= 360
    where, radius, height, course, rise = [a + (b - a) * amount for a, b in zip(*parts)]
    radius = radius + 0.07 * np.sin(np.pi * amount)
    place = center + np.stack((np.sin(np.radians(where)) * radius, height, np.cos(np.radians(where)) * radius), -1)
    flat = np.cos(np.radians(rise))
    along = np.stack((np.sin(np.radians(course)) * flat, np.sin(np.radians(rise)), np.cos(np.radians(course)) * flat), -1)
    q = slerp(first[1], second[1], amount)
    now = rotate(q, Y)
    axis = np.cross(now, along)
    half = np.arctan2(np.linalg.norm(axis, axis=-1), (now * along).sum(-1)) / 2
    q = mul(np.concatenate((np.cos(half)[:, None], np.sin(half)[:, None] * unit(axis)), -1), q)
    return place, q


# The clothed trunk in the T-pose, as an ellipse seen from above: half width, half depth, middle.
TRUNK = (0.185, 0.155, 0.012)


LEGS = (("UpperLeg", "LowerLeg", 0.108), ("LowerLeg", "Foot", 0.065))


def solid(m, margin=0.0):
    """A test of how deep points lie in the trunk or the legs; points end in (frames, 3).

    margin: half the thickness of what is tested.
    """
    places = m.places()
    trunk = []
    for bone, low, high in (("Hips", 0.74, 0.96), ("Spine", 0.96, 1.073), ("Chest", 1.073, 1.181), ("UpperChest", 1.181, 1.27)):
        axes = np.stack([rotate(m.rot[bone], axis) for axis in (X, Y, Z)], -1)
        trunk.append((places[bone], axes, REST[bone], low, high))
    legs = [(places["%s.%s" % (a, side)], places["%s.%s" % (b, side)], radius) for side in "LR" for a, b, radius in LEGS]

    def depth(points):
        worst = np.zeros(points.shape[:-1])
        for place, axes, rest, low, high in trunk:
            local = np.einsum("...fi,fij->...fj", points - place, axes) + rest
            size = np.hypot(local[..., 0] / TRUNK[0], (local[..., 2] - TRUNK[2]) / TRUNK[1])
            inside = np.where((local[..., 1] > low) & (local[..., 1] < high), (1 - size) * TRUNK[1] + margin, 0)
            worst = np.maximum(worst, inside)
        for a, b, radius in legs:
            along = np.clip(((points - a) * (b - a)).sum(-1) / ((b - a) ** 2).sum(-1), 0, 1)
            worst = np.maximum(worst, radius + margin - np.linalg.norm(points - a - (b - a) * along[..., None], axis=-1))
        return worst

    return depth


def best_path(cost, change):
    """The cheapest choice per frame: cost is (choices, frames), change (choices, choices)."""
    total, back = cost[:, 0], []
    for k in range(1, cost.shape[1]):
        ways = total[:, None] + change
        back.append(ways.argmin(0))
        total = ways.min(0) + cost[:, k]
    path = [total.argmin()]
    for step in reversed(back):
        path.append(step[path[-1]])
    return path[::-1]


def apart(choices):
    """Distances between all choices."""
    c = np.asarray(choices, np.float32)
    square = (c * c).sum(-1)
    return np.sqrt(np.maximum(square[:, None] + square - 2 * c @ c.T, 0))


def around(values):
    """The worst of each key and its neighbours, so smoothing between keys stays clear too."""
    wide = np.pad(values, ((0, 0), (1, 1)), mode="edge")
    return np.maximum(np.maximum(wide[:, :-2], wide[:, 2:]), values)


def options(step, limit):
    """Shifts on a grid, up to a distance."""
    line = np.arange(-int(limit / step), int(limit / step) + 1) * step
    grid = np.stack(np.meshgrid(line, line, line), -1).reshape(-1, 3)
    return grid[np.linalg.norm(grid, axis=-1) <= limit + 1e-6]


def clear_body(m, weapon, grip, q, ends):
    """Shifts and tilts a weapon where a part of it, from ends[0] to ends[1], is in the body.

    The change of all frames is chosen together: the path that stays clear and within the arm's
    reach with the least change. Choosing frame by frame can pick opposite sides, and the blend
    between them then runs through the body.
    """
    along, n = rotate(q, Y), len(m)
    spots = np.arange(ends[0], ends[1] + 0.01, 0.06)
    margin = {"spear": 0.012, "greatsword": 0.03}[weapon]
    if solid(m, margin)(grip + along * spots[:, None, None]).max() < 0.008:
        return grip, q, np.zeros(n)
    keys = np.unique(np.append(np.arange(0, n, 3), n - 1))
    body = m.at(keys.astype(float))
    test, shoulder = solid(body, margin), body.places()["UpperArm.R"]
    choices, costs = [], []
    shifts = options(0.08, 0.24)
    size = np.linalg.norm(shifts, axis=-1)
    moved = grip[keys] + shifts[:, None]
    far = np.linalg.norm(moved - shoulder, axis=-1) - ARM_LENGTH - 0.03
    for yaw in (-36, -18, 0, 18, 36):
        for lift in (-24, -12, 0, 12, 24):
            line = tilt(along[keys], yaw, lift)[1]
            deep = np.max([test(moved + line * at) for at in spots], axis=0)
            turned = 0.004 * np.hypot(yaw, lift)
            cost = 60 * np.maximum(around(deep) - 0.002, 0) + 30 * np.maximum(far, 0) + size[:, None] + turned
            cost[:, [0, -1]] += 100 * (size[:, None] + turned)
            choices.append(np.column_stack((shifts, np.full((len(shifts), 2), (yaw, lift)))))
            costs.append(cost)
    choices, costs = np.concatenate(choices), np.concatenate(costs).astype(np.float32)
    # The path uses choices that are good somewhere; the rest only cost time.
    keep = np.argsort((costs - costs.min(0)).min(-1) + 0.2 * (costs - costs.min(0)).mean(-1))[:1200]
    choices, costs = choices[keep], costs[keep]
    chosen = choices[best_path(costs, apart(choices * (4, 4, 4, 0.016, 0.016)))]
    smooth = soften(np.stack([np.interp(np.arange(n), keys, chosen[:, i]) for i in range(5)], -1), 2)
    turned = tilt(along, smooth[:, 3], smooth[:, 4])[0]
    moved = np.linalg.norm(smooth[:, :3], axis=-1) + 0.004 * np.linalg.norm(smooth[:, 3:], axis=-1)
    return grip + smooth[:, :3], mul(turned, q), moved


def tilt(along, yaw, lift):
    """A turn of a line around the vertical and then up; returns the rotation and the new line."""
    yaw, lift = (np.broadcast_to(np.asarray(v, float), len(along)) for v in (yaw, lift))
    level = np.cross(along, Y)
    level = level / np.maximum(np.linalg.norm(level, axis=-1), 0.2)[:, None]
    half = np.radians(lift) / 2
    up = unit(np.concatenate((np.cos(half)[:, None], np.sin(half)[:, None] * level), -1))
    change = mul(turn(Y, yaw), up)
    return change, rotate(change, along)


def morph(a, b, amount):
    """From one track of rotations to another, turning the same way round during each fade.

    A plain slerp takes the shorter way in every frame. When the two poses are about half a turn
    apart, the shorter way changes sides in the middle of a fade, and the bone flips.
    """
    amount = np.broadcast_to(np.asarray(amount, float), len(a))
    gap = steady(mul(inv(a), b))
    fading = (amount > 1e-4) & (amount < 1 - 1e-4)
    edges = np.flatnonzero(np.diff(np.concatenate(([0], fading, [0]))))
    for start, stop in edges.reshape(-1, 2):
        middle = start + np.argmin(np.abs(amount[start:stop] - 0.5))
        if gap[middle, 0] < 0:
            gap[start:stop] *= -1
    size = np.linalg.norm(gap[:, 1:], axis=-1)
    half = np.arctan2(size, gap[:, 0]) * amount
    return mul(a, np.concatenate((np.cos(half)[:, None], np.sin(half)[:, None] * gap[:, 1:] / np.maximum(size, 1e-6)[:, None]), -1))


def keep_out(m, side, handle=None):
    """Moves a free hand and its forearm out of the trunk and the legs.

    handle: (rotation, grip) of a weapon; while the hand is on it, the hand stays there.
    """
    names = ["%s.%s" % (n, side) for n in ("UpperArm", "LowerArm", "Hand")]
    places, n = m.places(), len(m)
    wrist, elbow = places[names[2]], places[names[1]]
    palm = rotate(m.rot[names[2]], X if side == "L" else -X)
    spots = [(palm * 0.1, 0.012), (palm * 0.05, 0.02), (palm * 0.0, 0.028), ((elbow - wrist) * 0.4, 0.03)]
    if max(solid(m, margin)(wrist + spot).max() for spot, margin in spots) < 0.008:
        return m
    keys = np.unique(np.append(np.arange(0, n, 3), n - 1))
    body, shifts = m.at(keys.astype(float)), options(0.04, 0.2)
    moved = wrist[keys] + shifts[:, None]
    deep = np.max([solid(body, margin)(moved + spot[keys]) for spot, margin in spots], axis=0)
    far = np.linalg.norm(moved - places[names[0]][keys], axis=-1) - ARM_LENGTH
    cost = 60 * np.maximum(around(deep) - 0.002, 0) + 30 * np.maximum(far, 0) + np.linalg.norm(shifts, axis=-1)[:, None]
    if handle:
        q, grip = handle
        gap = wrist + rotate(m.rot[names[2]], np.array((rig.PALM if side == "L" else -rig.PALM, -rig.PALM_DEPTH, 0.0))) - grip
        along = rotate(q, Y)
        holds = np.linalg.norm(gap - along * (gap * along).sum(-1, keepdims=True), axis=-1) < 0.02
        wide = np.convolve(np.pad(holds, 4, mode="edge"), np.ones(9), mode="valid") > 0
        cost[:, wide[keys]] += 100 * np.linalg.norm(shifts, axis=-1)[:, None]
    chosen = shifts[best_path(cost, 4 * apart(shifts))]
    shift = soften(np.stack([np.interp(np.arange(n), keys, chosen[:, i]) for i in range(3)], -1), 2)
    kept = {b: m.rot[b] for b in below(names[2])}
    m = m.copy()
    limb(m, places, *names, wrist + shift)
    m.rot.update(kept)
    return m


def wield(m, weapon, grip, along, other, left=1.0, poles=(None, None), slide=True):
    """Sets the weapon where we want it and brings both hands to it."""
    gun = weapon in rig.GUNS
    across = np.cross(along, other)
    spear = weapon == "spear"
    turned = mul(frames(along, other), inv(frames(Y[None], Z[None])))
    # A sword stays as it lies in the fist; a shaft may slide and turn a little.
    closed = mul(turned, np.broadcast_to(inv(fist()), turned.shape)) if weapon == "greatsword" else None
    m = reach(m, "R", grip, along, other, 1.0, gun, poles[1], shape=closed, inward=palms_up(m, "R") if spear else None)
    second = np.array(rig.SECOND_GRIP[weapon])
    target = grip + across * second[0] + along * second[1] + other * second[2]
    if weapon == "rifle":
        m = support(m, weapon, along, other, target, left, poles[0])
    elif spear:
        places = m.places()
        offset = front_hand(places["UpperArm.L"], grip, along)
        # In a guard the hands stay where they hold; only a thrust lets the shaft slide.
        offset = offset if slide else np.full(len(m), np.median(offset))
        m = reach(m, "L", grip + along * offset[:, None], along, other, left, False, poles[0], inward=palms_up(m, "L"))
    else:
        m = reach(m, "L", target, along, other, left, gun, poles[0])
    if not gun:
        m = hands.close(m, "L", weapon, along, left)
    return m, turned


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


def firm(name, m, weapon, turned):
    """Stops the build if a fist turns round what it holds: the hand would move and the weapon not."""
    held_so = steady(mul(inv(m.rot["Hand.R"]), np.broadcast_to(turned, (len(m), 4))))
    step = np.degrees(2 * np.arccos(np.clip(np.abs((held_so[1:] * held_so[:-1]).sum(-1)), 0, 1)))
    most = 12.0 if weapon == "spear" else 4.0
    if step.max() > most:
        raise SystemExit("%s: the %s turns %.0f degrees in the fist at frame %d" % (name, weapon, step.max(), step.argmax()))


def edge_first(name, m, weapon, turned, hits):
    """Stops the build when a blade meets its target with its back or its flat instead of its edge."""
    tip = held(m, weapon)[1] + rotate(turned, Y) * TIP[weapon]
    going = unit(np.gradient(tip, axis=0))
    lead = (going * rotate(turned, Z)).sum(-1)
    for hit in hits:
        if lead[hit] < 0.5:
            raise ValueError("%s: the edge does not lead the strike at frame %d (%.2f)" % (name, hit, lead[hit]))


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
