"""Moves built from a plan instead of an animator's clip: where the body goes and turns, where each
foot steps, and where a weapon in both hands points. The first pose always comes from a real clip.

The order that gives a blow its weight is in the keys: the foot lands, the hips turn, the chest
follows a few frames later, and the weapon comes last.
"""

import numpy as np

import moves as mv
import rig
from library import ORDER, PARENT, REST, inv, mul, rotate, slerp, turn, unit
from moves import X, Y, Z

LEG = np.linalg.norm(REST["LowerLeg.L"] - REST["UpperLeg.L"]) + np.linalg.norm(REST["Foot.L"] - REST["LowerLeg.L"])
BALL = REST["ToeBase.L"] - REST["Foot.L"]


def tracks(length, keys):
    """One smooth curve for each column after the frame number."""
    return [mv.curve(length, *[(k[0], k[i]) for k in keys]) for i in range(1, len(keys[0]))]


def limited(angle, most):
    """Goes along at first and eases into the limit."""
    free = most * 0.6
    size = np.abs(angle)
    return np.sign(angle) * np.where(size <= free, size, free + (most - free) * (1 - np.exp(-np.maximum(size - free, 0) / (most - free))))


def body(pose, length, keys):
    """keys: (frame, hips' shift x, y, z, way the hips face, way the chest faces, lean added)."""
    m = mv.hold(pose, 0, length)
    x, y, z, hips, chest, lean = tracks(length, keys)
    head = {b: m.rot[b][:1].copy() for b in ("Neck", "Head")}
    faced = mv.heading(rotate(m.rot["UpperChest"][:1], Z))[0]
    m.hips = m.hips + np.stack((x, y, z), -1)
    turned = hips - mv.heading(rotate(m.rot["Hips"], Z))
    m = mv.lean(m, "Hips", Y, turned)
    # The shorter way round, or a chest a little behind the hips would be a whole turn ahead of them.
    m = mv.twist(m, Y, (chest - mv.heading(rotate(m.rot["UpperChest"], Z)) + 180) % 360 - 180)
    along = rotate(turn(Y, chest), X)
    for bone, share in (("Spine", 0.3), ("Chest", 0.35), ("UpperChest", 0.35)):
        half = np.radians(lean * share) / 2
        bent = np.concatenate((np.cos(half)[:, None], np.sin(half)[:, None] * along), -1)
        for name in mv.below(bone):
            m.rot[name] = mul(bent, m.rot[name])
    # The eyes stay on the target for as long as a neck can, and find it again after a turn.
    behind = (faced - chest + 180) % 360 - 180
    seen = limited(behind, 75.0) * (1 - mv.ease((np.abs(behind) - 100) / 65))
    for bone, share in (("Neck", 0.5), ("Head", 0.88)):
        goal = mul(turn(Y, chest + seen - faced), np.broadcast_to(head[bone], (length, 4)))
        fixed = slerp(m.rot[bone], goal, np.full(length, share))
        change = mul(fixed, inv(m.rot[bone]))
        for name in [bone] if bone == "Neck" else mv.below(bone):
            m.rot[name] = mul(change, m.rot[name])
    return m


def steps(m, side, plan, lift=0.09):
    """plan: (first frame, last frame, x, z, turn from the first pose). Between steps the foot stays."""
    m, n = m.copy(), len(m)
    # Its direction in the first pose; the body has turned the foot along with it since then.
    foot, base = m.feet[side], np.repeat(m.rot["Foot." + side][:1], n, axis=0)
    toes = mul(inv(base), np.repeat(m.rot["ToeBase." + side][:1], n, axis=0))
    x, z, yaw = (np.full(n, v) for v in (foot[0, 0], foot[0, 2], 0.0))
    up, tip = np.zeros(n), np.zeros(n)
    way = np.degrees(np.unwrap(np.radians(mv.heading(rotate(m.rot["Hips"], Z)))))
    way = way - way[0]
    for start, end, to_x, to_z, to_yaw in plan:
        u = np.clip((np.arange(n) - start) / (end - start), 0, 1)
        go = mv.ease(u)
        far = np.hypot(to_x - x[-1], to_z - z[-1])
        # In the air a foot turns with the body.
        beside = (yaw[-1] - way[start]) * (1 - go) + (to_yaw - way[end]) * go
        yaw = np.where(np.arange(n) <= start, yaw, np.where(np.arange(n) >= end, to_yaw, way + beside))
        x, z = x + (to_x - x[-1]) * go, z + (to_z - z[-1]) * go
        up += lift * min(1.0, 0.4 + far) * np.sin(np.pi * go) ** 1.2
        # The heel leaves first and lands first.
        tip += np.where(u < 1, 34 * np.sin(np.pi * np.clip(u / 0.62, 0, 1)) - 9 * np.sin(np.pi * np.clip((u - 0.62) / 0.38, 0, 1)), 0) * min(1.0, 0.4 + far)
    # An ankle and a hip turn only so far; beyond that the foot pivots under the body.
    yaw = way + limited(yaw - way, 62.0)
    m.feet[side] = np.stack((x, foot[:, 1] + up, z), -1)
    ahead = mul(turn(Y, yaw), base)
    level = rotate(ahead, X)
    half = np.radians(tip) / 2
    m.rot["Foot." + side] = mul(np.concatenate((np.cos(half)[:, None], np.sin(half)[:, None] * level), -1), ahead)
    m.rot["ToeBase." + side] = mul(m.rot["Foot." + side], toes)
    return m


def airborne(m, keys, hang):
    """Takes the feet off the ground. keys: (frame, share); hang: each foot from the hips, as she faces."""
    m, n = m.copy(), len(m)
    share = mv.curve(n, *keys)
    way = mv.heading(rotate(m.rot["Hips"], Z))
    way = np.degrees(np.unwrap(np.radians(way)))
    for side in "LR":
        spot = m.hips + rotate(turn(Y, way), np.array(hang[side], float))
        m.feet[side] = m.feet[side] + (spot - m.feet[side]) * share[:, None]
        # Toes hang, and point where they do in the first pose, or the shorter way there changes sides.
        own = mv.heading(rotate(m.rot["Foot." + side][:1], Z))[0]
        point = mul(turn(Y, way - way[0] + own), turn(X, np.full(n, 45.0)))
        toes = mul(inv(m.rot["Foot." + side]), m.rot["ToeBase." + side])
        m.rot["Foot." + side] = slerp(m.rot["Foot." + side], point, share * 0.7)
        m.rot["ToeBase." + side] = mul(m.rot["Foot." + side], toes)
    return m


def rushed(m, spans):
    """In a dash the legs swing under the hips instead of being torn from one step to the next."""
    m, n = m.copy(), len(m)
    for first, last in spans:
        share = mv.curve(n, (0, 0), (first - 5, 0), (first, 1), (last, 1), (last + 5, 0), (n - 1, 0))[:, None]
        for side in "LR":
            m.feet[side] = m.feet[side] + (m.hips + mv.soften(m.feet[side] - m.hips, 3) - m.feet[side]) * share
    return m


def offhand(m, keys, side="L"):
    """The hand without a weapon. keys: (frame, x, y, z from the chest, share). The hand goes on along
    the forearm, a little behind it, as an empty hand does."""
    import joints

    n = len(m)
    x, y, z, share = tracks(n, keys)
    sway = turn(Y, np.degrees(np.unwrap(np.radians(mv.heading(rotate(m.rot["UpperChest"], Z))))))
    goal = m.places()["UpperChest"] + rotate(sway, np.stack((x, y, z), -1))
    m = joints.collar(m, side, goal)
    start, sign = m.places()["UpperArm." + side], 1.0 if side == "L" else -1.0
    # The elbow of a hanging arm points back, and that of a reaching one hangs.
    hang = mv.ease(-unit(goal - start)[:, 1:2])
    wish = np.array((sign * 0.5, 0.0, -1.0)) * hang + np.array((sign * 0.6, -1.0, -0.2)) * (1 - hang)
    line = rotate(inv(sway), unit(goal - start))
    # It drifts to where it belongs; near the line of the arm that place could change sides at once.
    out, down = None, np.zeros((n, 3))
    for k in range(n):
        want = wish[k] - line[k] * (wish[k] @ line[k])
        out = want if out is None else out - line[k] * (out @ line[k])
        out = unit(unit(out) + 0.14 * want)
        down[k] = out
    down = rotate(sway, down)
    elbow, tip = joints.arm(start, goal, np.zeros(n), np.broadcast_to(down, (n, 3)))
    upper, lower = joints.bones(side, start, elbow, tip)
    speed = np.gradient(tip, axis=0) * 60
    lag = np.clip(mv.soften((speed * rotate(lower, Y)).sum(-1), 2) * -7.0, -28, 28)
    # The thumb comes up half way, where a forearm rests.
    hand = mul(lower, mul(turn(X, np.full(n, -40.0)), turn(Z, sign * (lag + 10.0))))
    out, before = m.copy(), m.rot["Hand." + side]
    for name, q in (("UpperArm.", upper), ("LowerArm.", lower), ("Hand.", hand)):
        out.rot[name + side] = mv.morph(m.rot[name + side], q, share)
    for finger in rig.FINGERS:
        for joint in (1, 2, 3):
            name = "%s%d.%s" % (finger, joint, side)
            out.rot[name] = mul(out.rot["Hand." + side], mul(inv(before), m.rot[name]))
    return out


def heels(m):
    """Where a leg is too short for a foot that stands flat, the heel comes up over the ball."""
    m, n = m.copy(), len(m)
    places = m.places()
    for side in "LR":
        flat, foot = m.rot["Foot." + side], m.feet[side]
        ball = foot + rotate(flat, BALL * (1 if side == "L" else -1, 1, 1))
        level, best = unit(rotate(flat, X) * (1, 0, 1)), np.full(n, 60.0)
        for degrees in np.arange(58.0, -1, -2):
            q = mul(np.concatenate((np.full((n, 1), np.cos(np.radians(degrees / 2))), np.sin(np.radians(degrees / 2)) * level), -1), flat)
            ankle = ball - rotate(q, BALL * (1 if side == "L" else -1, 1, 1))
            best = np.where(np.linalg.norm(places["UpperLeg." + side] - ankle, axis=-1) < LEG * 0.985, degrees, best)
        half = np.radians(mv.soften(best, 2)) / 2
        q = mul(np.concatenate((np.cos(half)[:, None], np.sin(half)[:, None] * level), -1), flat)
        # The toes stay on the ground.
        m.rot["Foot." + side] = q
        m.feet[side] = ball - rotate(q, BALL * (1 if side == "L" else -1, 1, 1))
        m.feet[side][:, 1] += mv.soften(np.maximum(0, -sole(m, side)), 1)
    return m


def sole(m, side):
    """Height of the lowest point under a foot whose ankle is where it belongs."""
    foot, toes, ankle = m.rot["Foot." + side], m.rot["ToeBase." + side], m.feet[side]
    ball = ankle + rotate(foot, BALL * (1 if side == "L" else -1, 1, 1))
    flat, low = REST["ToeBase.L"][1], REST["Foot.L"][1]
    return np.min([(ankle + rotate(foot, np.array((0, -low, -0.05))))[:, 1], (ball + rotate(toes, np.array((0, -flat, 0.0))))[:, 1],
                   (ball + rotate(toes, np.array((0, -flat, 0.06))))[:, 1]], axis=0)


def weapon_track(m, keys):
    """keys: (frame, x, y, z of the right hand from the chest, way, rise, and roll of the weapon).

    All as the chest sees it. Roll 0 has the edge up, -90 to the left, 180 down, 90 to the right.
    """
    sway = turn(Y, np.degrees(np.unwrap(np.radians(mv.heading(rotate(m.rot["UpperChest"], Z))))))
    x, y, z, yaw, pitch, roll = tracks(len(m), keys)
    aim = mul(mul(sway, turn(Y, yaw)), mul(turn(X, -pitch), turn(Z, roll)))
    grip = m.places()["UpperChest"] + rotate(sway, np.stack((x, y, z), -1))
    poles = tuple(rotate(sway, np.array(p, float)) for p in ((0.6, -1, -0.1), (-1.0, -0.45, 0.0)))
    return grip, rotate(aim, Z), rotate(aim, Y), poles


def key_of(m, q, grip, frame=0):
    """What weapon_track would need for the weapon as it is held in a frame."""
    chest = mv.heading(rotate(m.rot["UpperChest"][frame:frame + 1], Z))
    back = turn(Y, -chest)
    spot = rotate(back, grip[frame] - m.places()["UpperChest"][frame])[0]
    along, edge = rotate(back, rotate(q[frame:frame + 1], Y)), rotate(back, rotate(q[frame:frame + 1], Z))
    yaw, pitch = mv.heading(along)[0], np.degrees(np.arcsin(along[0, 1]))
    flat = rotate(inv(mul(turn(Y, yaw), turn(X, -pitch))), edge[0])
    return (*spot, yaw, pitch, np.degrees(np.arctan2(-flat[0], flat[1])))


def settle(last, stance, length, first=None, still=None):
    """From the pose in which a blow ends back to the stance, on the spot, one foot after the other.

    The body follows the blow through for a moment, then the hips lead the way back.
    """
    first = first or ("L" if np.linalg.norm(last.feet["L"][0] - last.hips[0] - stance.feet["L"][0] + stance.hips[0])
                      > np.linalg.norm(last.feet["R"][0] - last.hips[0] - stance.feet["R"][0] + stance.hips[0]) else "R")
    away = last.hips[0] * (1, 0, 1) - stance.hips[0] * (1, 0, 1)
    a = mv.hold(mv.move(last, -away), 0, length)
    b = mv.hold(stance, 0, length)
    lower = mv.curve(length, (0, 0), (int(length * 0.75), 1), (length - 1, 1))
    m = mv.between(a, b, lower)
    late = mv.between(a, b, mv.curve(length, (0, 0), (4, 0), (length - 1, 1)))
    m = mv.mix(m, late, mv.UPPER)
    # Lowest while one foot is in the air.
    m.hips[:, 1] -= 0.025 * np.sin(np.pi * np.linspace(0, 1, length)) ** 2
    half = length // 2
    for side, start, end in ((first, 2, half + 1), ("LR"[first == "L"], half - 2, length - 4)):
        far = np.linalg.norm((b.feet[side] - a.feet[side])[0])
        go = mv.curve(length, (0, 0), (start, 0), (end, 1), (length - 1, 1))
        m.feet[side] = a.feet[side] + (b.feet[side] - a.feet[side]) * go[:, None]
        m.feet[side][:, 1] += min(0.08, 0.02 + far * 0.12) * np.sin(np.pi * go) if far > 0.02 else 0
        for bone in ("Foot.", "ToeBase."):
            m.rot[bone + side] = mv.morph(a.rot[bone + side], b.rot[bone + side], go)
        m.rot["Foot." + side] = mul(m.rot["Foot." + side], turn(X, 16 * np.sin(np.pi * go) * min(1, far * 3)))
    return m
