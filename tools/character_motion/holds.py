"""What hands do with a weapon besides striking: they draw it, put it away, and guard with it.

A draw moves only the arms in the game, so that she can walk meanwhile. It is planned on the standing
body, begins with empty hands, and ends in the weapon's own stance. Where each weapon hangs is where
people carry them: a sword at the left hip, a long blade and a rifle on the back, a pistol at the
right hip. No frame counts of other games were found; the times are set by eye.
"""

import numpy as np

import hands
import joints
import moves as mv
import rig
from library import inv, mul, rotate, unit
from moves import X, Y, Z
from travel import bump


def line(n, keys):
    """A direction that turns from key to key: (frame, (x, y, z))."""
    return unit(np.stack([bump(n, *[(f, float(v[i])) for f, v in keys]) for i in range(3)], -1))


def lead(m, weapon, keys):
    """The right hand moves a weapon that lies fixed in the fist.

    keys: (frame, grip from the chest, where the weapon points, where its edge or its sights look)."""
    n = len(m)
    grip = m.places()["UpperChest"] + np.stack([bump(n, *[(k[0], float(k[1][i])) for k in keys]) for i in range(3)], -1)
    along = line(n, [(k[0], k[2]) for k in keys])
    edge = line(n, [(k[0], k[3]) for k in keys])
    edge = unit(edge - along * (edge * along).sum(-1, keepdims=True))
    first, second = mv.HOLD["gun" if weapon in rig.GUNS else "blade"]
    base = mul(mv.frames(first[None], second[None]), inv(mv.frames(Y[None], Z[None])))[0]
    shape = mul(joints.blade_of(along, edge), np.broadcast_to(inv(base), (n, 4)))
    m = joints.collar(m, "R", grip)
    out = m.copy()
    pole = np.broadcast_to(np.array((-0.8, -0.7, -0.45)), (n, 3))
    wrist = grip - rotate(shape, mv.GRIP)
    mv.limb(out, out.places(), "UpperArm.R", "LowerArm.R", "Hand.R", wrist, pole)
    out.rot["Hand.R"] = shape
    for bone in mv.below("Hand.R"):
        if bone != "Hand.R":
            out.rot[bone] = mul(shape, mul(inv(m.rot["Hand.R"]), m.rot[bone]))
    return out


# Frame, grip, direction, edge. The grip counts from the chest: left of her is +x.
HIP = [(0, (0.12, -0.32, 0.15), (-0.30, -0.30, -0.90), (0, -1, 0.3)), (11, (0.12, -0.31, 0.15), (-0.30, -0.30, -0.90), (0, -1, 0.3)),
       (17, (0.00, -0.16, 0.36), (0.75, -0.10, -0.55), (0.2, -0.9, 0.3)), (22, (-0.20, 0.02, 0.44), (0.55, 0.55, 0.62), (0.5, -0.2, 0.8)),
       (28, (-0.36, -0.04, 0.30), (-0.45, 0.35, 0.82), (-0.6, -0.5, 0.3)), (42, (-0.30, -0.20, 0.22), (-0.2, 0.0, 1.0), (-0.3, -1, 0))]
BACK = [(0, (-0.17, 0.17, 0.00), (0.40, -0.80, -0.44), (0, -0.4, -1)), (13, (-0.17, 0.18, 0.00), (0.40, -0.80, -0.44), (0, -0.4, -1)),
        (20, (-0.20, 0.36, 0.10), (0.30, -0.35, -0.89), (0, 0.6, -1)), (27, (-0.16, 0.30, 0.30), (0.05, 0.80, -0.55), (0, 0.6, 1)),
        (36, (-0.08, 0.02, 0.42), (0.05, 0.80, 0.55), (0, -0.4, 1)), (52, (-0.05, -0.08, 0.42), (0.1, 0.7, 0.7), (0, -0.5, 1))]
HOLSTER = [(0, (-0.20, -0.38, -0.02), (0, -1, 0.05), (0, 0, 1)), (9, (-0.20, -0.37, -0.03), (0, -1, 0.05), (0, 0, 1)),
           (15, (-0.20, -0.22, 0.02), (0, -0.6, 0.8), (0, 0.8, 0.6)), (22, (-0.10, -0.02, 0.32), (0, 0.05, 1), (0, 1, 0)), (32, (-0.06, 0.05, 0.40), (0, 0, 1), (0, 1, 0))]
SLING = [(0, (-0.17, 0.12, -0.04), (0.35, -0.85, -0.40), (0, 0, -1)), (10, (-0.17, 0.13, -0.04), (0.35, -0.85, -0.40), (0, 0, -1)),
         (17, (-0.24, 0.26, 0.10), (0.30, 0.20, -0.93), (0, 1, 0)), (24, (-0.20, 0.10, 0.24), (0.20, 0.75, 0.62), (0, 0.6, -0.8)), (40, (-0.15, -0.05, 0.20), (0.4, -0.4, 0.8), (0, 1, 0))]


def draw(idle, stance, held, weapon, keys):
    """Empty hands, a hand on the handle, the weapon out in one sweep, and the stance.

    Returns the clip and the weapon's rotations."""
    n = keys[-1][0] + 1
    calm, ready = mv.hold(idle, 0, n), mv.hold(stance, 0, n)
    taken = keys[1][0]
    reached = lead(calm, weapon, keys)
    t = np.arange(n, dtype=float)
    arm = mv.mix(calm, reached, mv.ARM["R"], mv.ease(t / (taken - 1)))
    done = mv.ease((t - keys[-2][0] + 5) / (n - 1 - keys[-2][0] + 5))
    m = mv.mix(arm, ready, mv.ARM["R"], done, one_way=True)
    m = mv.mix(m, ready, mv.ARM["L"], mv.ease((t - keys[-2][0] + 9) / (n - 6 - keys[-2][0] + 9)))
    # The free hand steadies the scabbard, or balances the pull, before it comes to the weapon.
    m = mv.lean(m, "UpperArm.L", X, bump(n, (0, 0), (taken, 14), (taken + 8, 22), (n - 1, 0)))
    turned, _ = mv.held(m, weapon)
    if held is not None:
        # A weapon that two hands hold may lie a little differently in the stance.
        turned = mv.slerp(turned, mul(np.broadcast_to(mul(held[:1], inv(ready.rot["Hand.R"][:1])), turned.shape), m.rot["Hand.R"]), done)
    axis = Z if weapon in rig.GUNS else Y
    m = hands.close(m, "R", weapon, rotate(turned, axis))
    return m, turned


def guard(lib, stance, held, weapon):
    """Knees bent, the blade across the way of the blow; then the same pose struck, and pushed back."""
    low = mv.gaze(lib["Sword_Block"], 8)
    n = 61
    m = mv.overlay(mv.hold(low, 24, n), lib["Idle"], mv.UPPER, 0.8).at(np.arange(n) * 1.0)
    # The breath of the idle does not close its circle in sixty frames.
    m = mv.between(m, mv.hold(low, 24, n), 1 - np.sin(np.pi * np.arange(n) / (n - 1)))
    if weapon == "greatsword":
        keys = [(-0.17, -0.10, 0.36), (0.72, 0.68, 0.12), (0.1, -0.1, 1)]
    elif weapon == "spear":
        keys = [(-0.24, -0.14, 0.30), (0.80, 0.58, 0.14), (0.1, -0.1, 1)]
    else:
        keys = [(-0.24, -0.04, 0.36), (0.72, 0.68, 0.10), (0.1, -0.1, 1)]

    def across(m, keys_of):
        k = len(m)
        grip = m.places()["UpperChest"] + keys_of
        along, edge = (np.broadcast_to(unit(np.array(v, float)), (k, 3)) for v in keys[1:])
        edge = unit(edge - along * (edge * along).sum(-1, keepdims=True))
        if weapon == "sword":
            m = joints.hold(joints.collar(m, "R", grip), "R", grip, along)
            turned = mv.held(m, weapon)[0]
            return m, turned
        return joints.both(m, weapon, grip, along, edge, -0.17 if weapon == "greatsword" else 0.62)

    hold, first = across(m, np.array(keys[0])[None])
    k = 27
    after = np.arange(k, dtype=float)
    push = np.minimum(after / 2.0, 1) * np.exp(-np.maximum(after - 2, 0) / 6.0) * (1 - mv.ease((after - 14) / 12))
    hit = mv.hold(hold, 0, k)
    hit = mv.twist(hit, X, -9 * push)
    hit = mv.lean(hit, "Head", X, 7 * push)
    hit.hips = hit.hips - Z * (0.07 * push)[:, None] - Y * (0.03 * push)[:, None]
    # The arms give first, then the back.
    late = np.concatenate(((0.0,), push[:-1]))
    hit, second = across(hit, np.array(keys[0])[None] + np.stack((0 * push, 0.02 * push, -0.09 * push - 0.02 * late), -1))
    return (hold, first), (hit, second)


def build(lib, made):
    """The draws and the guards of the weapons that clips.py has built."""
    clip = {c["name"]: c for c in made}
    idle = clip["Idle"]["motion"]
    out = []

    def add(name, m, turned, weapon, loop, note):
        out.append(dict(name=name, motion=mv.plant(m), weapon=weapon, loop=loop, note=note, hits=[], held=turned))

    for name, weapon, keys in (("Sword", "sword", HIP), ("Great", "greatsword", BACK), ("Spear", "spear", BACK), ("Pistol", "pistol", HOLSTER), ("Rifle", "rifle", SLING)):
        stance = clip[name + "_Idle"]
        m, turned = draw(idle, stance["motion"], stance.get("held"), weapon, keys)
        add(name + "_Draw", m, turned, weapon, False, "Takes the weapon from where it hangs")
        n = len(m)
        back = mv.retime(m, (0, n - 1), (int(n * 0.7), 0))
        held = mv.unit(mv.resample(mv.steady(turned), mv.curve(int(n * 0.7) + 1, (0, n - 1), (int(n * 0.7), 0))))
        add(name + "_Stow", back, held, weapon, False, "Puts it back")
    for name, weapon in (("Sword", "sword"), ("Great", "greatsword"), ("Spear", "spear")):
        stance = clip[name + "_Idle"]
        (hold, first), (hit, second) = guard(lib, stance["motion"], stance.get("held"), weapon)
        add(name + "_Guard", hold, first, weapon, True, "The blade across the way of a blow")
        add(name + "_Guard_Hit", hit, second, weapon, False, "A blow on the guard")
    return out
