"""Clips that only enemies need: a blade in each hand, a mace behind a shield, a polearm, a throw.

Usage: blender --background --factory-startup --python tools/character_motion/enemy_clips.py
Then:  godot --headless --path . --script res://tools/fit_enemy_motion.gd

Reads the same two libraries as build_motion.py and writes .asset_cache/character/enemy/. The
player's clips are neither read nor changed. Everything else an enemy does with a weapon comes
from the player's clips.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import bpy
import numpy as np

import build_motion
import clips
import gait
import hands
import joints
import library
import moves as mv
import rig
import stage
from library import Motion, inv, mul, rotate, turn, unit
from moves import X, Y, Z

FLIP = np.array((1.0, 1.0, -1.0, -1.0))
SIDES = np.array((-1.0, 1.0, 1.0))
other_side = lambda name: name[:-1] + {"L": "R", "R": "L"}[name[-1]] if name[-2:] in (".L", ".R") else name


def mirrored(m):
    """The same motion, left for right."""
    return Motion({b: m.rot[other_side(b)] * FLIP for b in m.rot}, m.hips * SIDES,
                  {side: m.feet[other_side("." + side)[-1]] * SIDES for side in "LR"})


def left_base():
    """How a weapon lies in the left hand: the right hand's hold, mirrored."""
    along, edge = (v * SIDES for v in mv.HOLD["blade"])
    return mul(mv.frames(along[None], edge[None]), inv(mv.frames(Y[None], Z[None])))[0]


def left_along(m):
    hand = m.rot["Hand.L"]
    return rotate(mul(hand, np.broadcast_to(left_base(), hand.shape)), Y)


def finish(name, m, loop=False, note="", right=(), left=(), **extra):
    """Closes both hands; right and left: the frames where the weapon of that hand strikes."""
    made = clips.clip(name, m, "sword", loop, note, **extra)
    m = hands.close(made["motion"], "L", "sword", left_along(made["motion"]))
    for side, hits in ((m, right), (mirrored(m), left)):
        mv.edge_first(name, side, "sword", mv.held(side, "sword")[0], hits)
    made.update(motion=m, hits=sorted([*right, *left]))
    return made


def fastest(m, low, high):
    """The frame in a range where the right hand's weapon moves fastest."""
    return low + max(mv.strikes(mv.cut(m, low, high), "sword", 1))


# --- A blade in each hand -------------------------------------------------------


def both(m, source, weight=1.0):
    """The left arm does what the right arm of a clip does."""
    return mv.mix(m, mirrored(source), mv.ARM["L"], weight)


def twin(lib):
    stand = mv.gaze(lib["Sword_Idle"], 12)
    # Elbows out, so that both blades stay off the thighs.
    guard = both(stand, stand)
    guard = mv.lean(mv.lean(guard, "UpperArm.L", Z, 14.0), "UpperArm.R", Z, -10.0)
    run = clips.armed_run(lib, "Sword_Idle", 0, mv.ARM["R"], 18)
    run = both(run, run, 0.85)
    run = mv.lean(mv.lean(run, "UpperArm.L", Z, 16.0), "UpperArm.R", Z, -12.0)
    # A cut with the right, the same cut with the left, then both arms through the leaping turn.
    source = mv.gaze(lib["Sword_Regular_Combo"], 6)
    first = mv.cut(source, 2, 34)
    second = mirrored(first)
    turned = mv.cut(source, 62, 150)
    whole = mv.join(mv.join(first, second, 12), turned, 14)
    n = len(whole)
    calm = mv.hold(guard, 0, n)
    a, b = len(first) - 1, len(first) + len(second) - 2
    # Each arm is taken from the clip it belongs to, as it lies on the chest. The seams above blend it
    # in the world instead, and there the chest turns so fast that the short way for the right blade
    # led down and round behind the back.
    alone = lambda m, start: m.at(np.clip(np.arange(n) - start, 0, len(m) - 1).astype(float))
    right, left = alone(first, 0), alone(second, a)
    step = lambda start, end: mv.curve(n, (0, 0), (start, 0), (end, 1), (n - 1, 1))
    # After the turn the elbow bends first, or the blade would pass through her front shin.
    bent = mv.lean(calm, "LowerArm.R", X, -70.0)
    # Cut, across the front to the guard, and across the front again for the turn.
    right = mv.mix(calm, right, mv.ARM["R"], mv.curve(n, (0, 0), (6, 1), (n - 1, 1)))
    right = mv.mix(right, calm, mv.ARM["R"], step(a - 2, a + 15))
    right = mv.mix(right, alone(turned, b), mv.ARM["R"], step(b - 8, b + 6))
    right = mv.mix(right, bent, mv.ARM["R"], step(b + 46, b + 60))
    right = mv.mix(right, calm, mv.ARM["R"], step(b + 56, b + 76))
    left = mv.mix(calm, left, mv.ARM["L"], step(a - 6, a + 4))
    left = mv.mix(left, calm, mv.ARM["L"], step(b, b + 14))
    whole = mv.mix(mv.mix(whole, right, mv.ARM["R"]), left, mv.ARM["L"])
    # Through the turn the waiting blade is held away from the hips.
    whole = mv.lean(whole, "UpperArm.L", Z, mv.curve(n, (0, 0), (b, 0), (b + 12, 34), (b + 48, 34), (b + 66, 0), (n - 1, 0)))
    hits = [fastest(whole, 4, a - 4), fastest(mirrored(whole), a + 4, b - 4), fastest(whole, b + 12, n - 40)]
    # A rush that ends with both blades crossing in front.
    dash = mv.gaze(lib["Sword_Dash"], 6)
    dash = mv.mix(dash, mv.hold(guard, 0, len(dash)), mv.ARM["L"], 1.0)
    dash = mv.lean(dash, "UpperArm.L", Z, mv.curve(len(dash), (0, 0), (10, 30), (36, 30), (56, 0), (len(dash) - 1, 0)))
    return [
        finish("Twin_Idle", guard, True, "Low guard with a blade in each hand"),
        finish("Twin_Run", run, True, "Both blades low, elbows out", speed=clips.SPEEDS["Jog_Fwd"]),
        finish("Twin_Combo", whole, note="Right cut, left cut, leaping turn", right=[hits[0], hits[2]], left=[hits[1]]),
        finish("Twin_Combo_Rest1", stage.settle(mv.cut(whole, 64, 64), guard, 36), note="Back to the guard"),
        finish("Twin_Dash", dash, note="Rushing cut, the left blade held back", right=[fastest(dash, 6, 40)]),
    ]


# --- A shield on the left --------------------------------------------------------


def behind_shield(m, keys, weight=1.0):
    """Puts the left fist behind an upright shield. keys: (frame, x, y, z from the chest, yaw, pitch)."""
    n = len(m)
    track = [mv.curve(n, *[(k[0], k[i]) for k in keys]) for i in range(1, 6)]
    chest = m.places()["UpperChest"]
    sway = turn(Y, np.degrees(np.unwrap(np.radians(mv.heading(rotate(m.rot["UpperChest"], Z))))))
    aim = mul(mul(sway, turn(Y, track[3])), turn(X, -track[4]))
    grip = chest + rotate(sway, np.stack(track[:3], -1))
    shape = mul(aim, np.broadcast_to(inv(left_base()), aim.shape))
    return joints.hold(joints.collar(m, "L", grip), "L", grip, rotate(aim, Y), weight, fixed=shape)


# Fist from the chest, and where the shield looks. Found by trying places: here the wrist stays straight.
WALL = (0.11, -0.08, 0.31, 0, 0)


def shield(lib):
    stand = mv.gaze(lib["Sword_Idle"], 12)
    run = clips.armed_run(lib, "Sword_Idle", 0, mv.ARM["R"], 18)
    swing = mv.gaze(lib["Sword_Attack_RM"], 8)
    n = len(swing)
    # The shield opens for the blow and shuts again after it.
    swing = behind_shield(swing, [(0,) + WALL, (14, 0.14, -0.08, 0.31, 4, 0), (26, 0.21, -0.10, 0.27, 14, 0), (56, 0.21, -0.10, 0.27, 14, 0), (74,) + WALL, (n - 1,) + WALL])
    dash = lib["Shield_Dash"]
    dash = mv.join(mv.hold(stand, 0, 4), mv.join(mv.hold(dash, 0, 3), dash, 1), 12)
    bash = mv.gaze(dash, 6)
    k = len(bash)
    bash = mv.mix(bash, mv.hold(stand, 0, k), mv.ARM["R"], 1.0)
    bash = behind_shield(bash, [(0,) + WALL, (7, 0.13, -0.09, 0.22, 0, 2), (14, 0.09, -0.06, 0.42, -4, 2), (34, 0.09, -0.06, 0.41, -4, 2), (k - 8,) + WALL, (k - 1,) + WALL])
    return [
        finish("Shield_Idle", behind_shield(stand, [(0,) + WALL]), True, "Mace low, shield ahead"),
        finish("Shield_Run", behind_shield(run, [(0, 0.13, -0.09, 0.30, 2, 0)]), True, "Runs behind the shield", speed=clips.SPEEDS["Jog_Fwd"]),
        finish("Shield_Swing", swing, note="The shield opens, the mace comes round", right=[fastest(swing, 12, 40)]),
        dict(finish("Shield_Bash", bash, note="Runs the shield into the target"), hits=[14]),
    ]


# --- One of a kind ---------------------------------------------------------------


def throw(lib):
    stand = mv.gaze(lib["Sword_Idle"], 12)
    m = mv.join(mv.hold(stand, 0, 4), mv.gaze(lib["OverhandThrow"], 6), 14)
    m = mv.join(mv.cut(m, 0, len(m) - 14), mv.hold(stand, 0, 30), 26)
    return [dict(finish("Ring_Throw", m, note="One arm, over the shoulder; the hand opens at the hit"), hits=[25])]


def pole(lib):
    """The spear recipes in clips.py, which the player does not use."""
    made = clips.spear(lib)
    for clip in made:
        clip["name"] = clip["name"].replace("Spear_", "Pole_")
        if clip["name"] == "Pole_Run":
            # The bare hand would carry the bill edge down; the idle and the blows hold it edge up.
            clip["held"] = mul(mv.held(clip["motion"], "spear")[0], turn(Y, 180))
    return [clip for clip in made if clip["name"] != "Pole_Finisher"]


def build(lib):
    lib = {**lib, **{name: gait.build(name, lib[name]) for name in gait.GAITS}}
    # The player's one heavy shot, so that the enemies' scenes need no newer copy of the player's.
    shot = next(clip for clip in clips.rifle(lib) if clip["name"] == "Sniper_Fire")
    return twin(lib) + shield(lib) + pole(lib) + throw(lib) + [dict(shot, name="Launcher_Fire")]


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    build_motion.OUTPUT = os.path.join(library.CACHE, "enemy")
    os.makedirs(build_motion.OUTPUT, exist_ok=True)
    build_motion.export(build(library.load()))


if __name__ == "__main__":
    main()
