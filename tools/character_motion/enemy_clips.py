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

import body
import build_motion
import clips
import gait
import hands
import holds
import joints
import library
import moves as mv
import rig
import stage
import states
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
    walk = clips.armed_run(lib, "Sword_Idle", 0, mv.ARM["R"], 8, "Walk")
    walk = both(walk, walk, 0.85)
    walk = mv.lean(mv.lean(walk, "UpperArm.L", Z, 14.0), "UpperArm.R", Z, -10.0)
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
        finish("Twin_Walk", walk, True, "Walks with both blades low", speed=clips.SPEEDS["Walk"]),
        finish("Twin_Combo", whole, note="Right cut, left cut, leaping turn", right=[hits[0], hits[2]], left=[hits[1]]),
        finish("Twin_Combo_Rest1", stage.settle(mv.cut(whole, 64, 64), guard, 36), note="Back to the guard"),
        finish("Twin_Combo_Rest2", stage.settle(mv.cut(whole, 140, 140), guard, 34), note="Back to the guard"),
        finish("Twin_Dash_Rest1", stage.settle(mv.cut(dash, 70, 70), guard, 34), note="Back to the guard"),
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


def shaken(stand):
    """A blow on the shield: the arm gives, then the back, and the knees take the rest."""
    n = 31
    t = np.arange(n, dtype=float)
    push = np.minimum(t / 2, 1) * np.exp(-np.maximum(t - 2, 0) / 7) * (1 - mv.ease((t - 16) / 14))
    m = mv.hold(stand, 0, n)
    m = mv.lean(mv.twist(m, X, -8 * push), "Head", X, 6 * push)
    m = mv.lean(m, "UpperArm.R", X, 14 * push)
    m.hips = m.hips - Z * (0.08 * push)[:, None] - Y * (0.045 * push)[:, None]
    x, y, z, yaw, pitch = WALL
    return behind_shield(m, [(f, x, y + 0.03 * push[f], z - 0.10 * push[f], yaw, pitch + 9 * push[f]) for f in range(n)])


def shield(lib):
    stand = mv.gaze(lib["Sword_Idle"], 12)
    run = clips.armed_run(lib, "Sword_Idle", 0, mv.ARM["R"], 18)
    walk = clips.armed_run(lib, "Sword_Idle", 0, mv.ARM["R"], 8, "Walk")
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
        finish("Shield_Walk", behind_shield(walk, [(0,) + WALL]), True, "Walks with the shield ahead", speed=clips.SPEEDS["Walk"]),
        finish("Shield_Block", shaken(stand), note="A blow on the shield"),
        finish("Shield_Swing", swing, note="The shield opens, the mace comes round", right=[fastest(swing, 12, 40)]),
        dict(finish("Shield_Bash", bash, note="Runs the shield into the target"), hits=[14]),
    ]


# --- One of a kind ---------------------------------------------------------------


def throw(lib):
    stand = mv.gaze(lib["Sword_Idle"], 12)
    m = mv.join(mv.hold(stand, 0, 4), mv.gaze(lib["OverhandThrow"], 6), 14)
    m = mv.join(mv.cut(m, 0, len(m) - 14), mv.hold(stand, 0, 30), 26)
    return [dict(finish("Ring_Throw", m, note="One arm, over the shoulder; the hand opens at the hit"), hits=[25]),
            dict(finish("Ring_Catch", caught(stand), note="The hand meets the ring and gives way with it"), hits=[CATCH])]


CATCH = 16


def caught(stand):
    """The hand is out early, and closes from six frames before the touch to eight after it, as people
    do. The arm then swings down with what it caught, and the shoulders follow."""
    n = 48
    still = mv.hold(stand, 0, n)
    out = holds.lead(still, "sword", [
        (0, (-0.28, -0.20, 0.20), (0.1, 0.4, 1), (0, -1, 0.4)), (CATCH - 4, (-0.24, 0.20, 0.42), (0.35, 0.85, 0.35), (0.1, -0.3, 1)),
        (CATCH, (-0.25, 0.21, 0.40), (0.35, 0.85, 0.35), (0.1, -0.3, 1)), (CATCH + 9, (-0.42, -0.08, 0.06), (-0.35, 0.05, 0.95), (-0.5, -0.8, 0)),
        (n - 1, (-0.30, -0.20, 0.20), (0.0, 0.2, 1), (0, -1, 0.2))])
    m = mv.mix(still, out, mv.ARM["R"], mv.curve(n, (0, 0), (CATCH - 5, 1), (CATCH + 12, 1), (n - 1, 0)))
    m = mv.twist(m, Y, mv.curve(n, (0, 0), (CATCH - 3, 12), (CATCH + 9, -20), (n - 6, 0), (n - 1, 0)))
    m = mv.lean(m, "Head", Y, mv.curve(n, (0, 0), (CATCH - 3, -8), (CATCH + 9, 16), (n - 6, 0), (n - 1, 0)))
    m = mv.lean(m, "Head", X, mv.curve(n, (0, 0), (CATCH - 5, -10), (CATCH + 6, 4), (n - 1, 0)))
    m.hips = m.hips - Y * mv.curve(n, (0, 0), (CATCH, 0), (CATCH + 9, 0.05), (n - 1, 0))[:, None]
    return m


def command(lib):
    """The free arm goes up beside the head and falls forward: there. The arm is out after fifty frames
    as measured for people who point. The game holds that pose until the order is given. The blade stays
    low in the other hand."""
    n = 104
    stand = mv.gaze(lib["Sword_Idle"], 12)
    m = mv.overlay(mv.hold(stand, 0, n), lib["Idle"].at(np.arange(n) % 150), mv.UPPER, 1.0)
    up = mv.curve(n, (0, 0), (20, 1), (76, 1), (n - 1, 0))
    m = mv.twist(m, Y, mv.curve(n, (0, 0), (24, 16), (48, -20), (72, -17), (n - 1, 0)))
    m = mv.twist(m, X, mv.curve(n, (0, 0), (24, -6), (48, 5), (72, 4), (n - 1, 0)))
    m = mv.lean(m, "Head", Y, mv.curve(n, (0, 0), (24, -14), (48, 17), (72, 15), (n - 1, 0)))
    places = m.places()
    chest = places["UpperChest"]
    spot = chest + np.stack([mv.curve(n, *keys) for keys in (
        ((0, 0.22), (26, 0.28), (50, 0.12), (72, 0.12), (n - 1, 0.22)), ((0, -0.2), (26, 0.30), (50, 0.10), (72, 0.085), (n - 1, -0.24)), ((0, 0.16), (26, -0.02), (50, 0.52), (72, 0.51), (n - 1, 0.14)))], -1)
    posed = m.copy()
    mv.limb(posed, places, "UpperArm.L", "LowerArm.L", "Hand.L", spot, np.broadcast_to(np.array((0.8, -0.8, -0.3)), (n, 3)))
    # An open hand, palm down once the arm is out.
    fingers = unit(np.stack([mv.curve(n, *keys) for keys in (((0, 0), (26, -0.1), (50, -0.05), (n - 1, 0)), ((0, 0.1), (26, 1), (50, 0.02), (n - 1, 0)), ((0, 1), (26, -0.1), (50, 1), (n - 1, 1)))], -1))
    palm = np.stack([mv.curve(n, *keys) for keys in (((0, -0.8), (26, -0.4), (50, -0.25), (n - 1, -0.8)), ((0, -0.2), (26, 0.05), (50, -1), (n - 1, -0.2)), ((0, 0), (26, 1), (50, 0.1), (n - 1, 0)))], -1)
    hand = mul(mv.frames(fingers, palm), inv(mv.frames(X[None], -Y[None])))
    for bone in mv.below("Hand.L"):
        joint = int(bone[-3]) if bone[-3].isdigit() else 0
        posed.rot[bone] = mul(hand, turn(Z, np.full(n, -5.0 * joint)))
    m = mv.mix(m, posed, mv.ARM["L"], up)
    made = clips.clip("Order", m, "sword", note="Raises an arm and sends the others")
    return [dict(made, hits=[50])]


def daze(lib):
    """Out on her feet: the trunk circles over the hips, once in two and a half seconds, and the head and
    the arms hang after it. People who lose their balance sway once in two to ten seconds."""
    n = 151
    at = 2 * np.pi * np.arange(n) / (n - 1)
    slump = mv.hold(mv.gaze(lib["Zombie_Idle"], 4), 40, n)
    m = mv.between(mv.hold(lib["Idle"], 0, n), slump, 0.62)
    m.hips = m.hips + np.stack((0.045 * np.sin(at), -0.012 - 0.012 * np.cos(2 * at), 0.03 * np.cos(at)), -1)
    m = mv.lean(m, "Hips", Z, -3.5 * np.sin(at))
    m = mv.twist(mv.twist(m, Z, -7 * np.sin(at - 0.5)), X, 5 * np.cos(at - 0.5))
    m = mv.lean(mv.lean(m, "Head", Z, -13 * np.sin(at - 1.3)), "Head", X, 6 + 10 * np.cos(at - 1.3))
    for side, late in (("L", 0.9), ("R", 1.2)):
        m = mv.lean(m, "UpperArm." + side, Z, -8 * np.sin(at - late))
        m = mv.lean(m, "UpperArm." + side, X, 9 * np.cos(at - late))
        m = mv.lean(m, "LowerArm." + side, X, -8 - 6 * np.cos(at - late - 0.5))
    # An arm that hangs would turn the shield flat into the waist. Its weight pulls it down upright instead.
    drag = [(f, 0.17 + 0.012 * np.sin(at[f] - 0.9), -0.19 + 0.012 * np.cos(at[f] - 0.9), 0.24, 12, -6 + 5 * np.sin(at[f] - 1.1)) for f in range(n)]
    return [dict(clips.clip("Dazed", m, loop=True, note="Sways on both feet"), hits=[]),
        dict(finish("Shield_Dazed", behind_shield(m, drag), True, "Sways, and the shield sinks"), hits=[])]


def launcher(lib):
    """A tube that kicks far more than a rifle. She carries it low under the arm, drops her weight behind
    it, and the shot drives gun, shoulders, and hips back, in this order; the feet stay.

    Measured with a rifle: the gun goes back 10 cm, the body's middle 7.6 cm, the shoulders turn 5
    degrees, and the barrel rises 4. Here the barrel rises more, for the eye."""
    stance = mv.gaze(lib["Pistol_Idle"], 5)
    relaxed = mv.overlay(mv.hold(lib["Punch_Jab"], 0, 151), lib["Idle"], mv.UPPER, 1.3)
    carried = (-0.16, -0.12, 0.15, 20, -22, 0)
    ready = (-0.17, -0.09, 0.19, 0, 1, 0)
    n, shot = 98, 30
    t = np.arange(n, dtype=float)
    after = np.maximum(t - shot, 0)
    kick = np.minimum(after / 2, 1) * np.exp(-np.maximum(after - 2, 0) / 8)
    body = np.minimum(after / 5, 1) * np.exp(-np.maximum(after - 5, 0) / 13)
    base = mv.join(mv.hold(relaxed, 0, 3), mv.overlay(mv.hold(stance, 0, n - 2), stance, mv.UPPER, 0.8), 18)
    base = mv.between(base, mv.hold(relaxed, 0, n), mv.ease((t - 72) / 24))
    down = mv.curve(n, (0, 0), (24, 1), (shot, 1), (shot + 26, 0.6), (n - 1, 0))
    base.hips = base.hips + np.stack((0 * t, -0.07 * down - 0.03 * body, 0.03 * down - 0.10 * body), -1)
    base = mv.twist(base, X, 9 * down - 13 * body)
    base = mv.twist(base, Y, -11 * body)
    base = mv.lean(mv.lean(base, "Head", X, -5 * down + 9 * body), "Head", Y, 8 * body)
    keys = [(f, *(mv.curve(n, (0, carried[i]), (22, ready[i]), (70, ready[i]), (n - 1, carried[i]))[f] for i in range(6))) for f in range(n)]
    keys = [(k[0], k[1], k[2] + 0.03 * kick[k[0]], k[3] - 0.10 * kick[k[0]], k[4], k[5] + 15 * kick[k[0]] + 5 * body[k[0]], k[6]) for k in keys]
    m, held = clips.rifle_hold(base, keys)
    fired = clips.clip("Launcher_Fire", m, "rifle", note="Braces low, one great kick", hits=[shot], held=held)
    m, held = clips.rifle_hold(mv.gaze(relaxed, 14), [(0,) + carried])
    still = clips.clip("Launcher_Idle", m, "rifle", True, "The tube under the arm", held=held)
    return [fired, still]


def walks(lib):
    """The walks of those who hold the player's kinds of weapons."""
    pace = clips.SPEEDS["Walk"]
    great, great_held = clips.shoulder_carry(lib, "Walk")
    gun = mv.gaze(lib["Walk"], 9, 0.5)
    rifle, rifle_held = clips.rifle_hold(gun, [(0, -0.13, -0.06, 0.18, 30, -24, 0)])
    pole = clips.clip("Pole_Walk", clips.armed_run(lib, "Sword_Idle", 0, mv.ARM["R"], 8, "Walk"), "spear", True, "Carried at the hip", speed=pace)
    # The player's spear lies in the hand as in her run, and theirs with the bill edge up.
    spear = {**pole, "name": "Spear_Walk"}
    pole["held"] = mul(mv.held(pole["motion"], "spear")[0], turn(Y, 180))
    return [
        clips.clip("Sword_Walk", clips.armed_run(lib, "Sword_Idle", 0, mv.ARM["R"], 8, "Walk"), "sword", True, "Blade held low", speed=pace),
        clips.clip("Great_Walk", great, "greatsword", True, "Blade over the shoulder", held=great_held, speed=pace),
        clips.clip("Rifle_Walk", rifle, "rifle", True, "Low ready", held=rifle_held, speed=pace), spear, pole]


def pole(lib):
    """The spear of clips.py in enemies' hands."""
    made = clips.spear(lib)
    for clip in made:
        clip["name"] = clip["name"].replace("Spear_", "Pole_")
        if clip["name"] == "Pole_Run":
            # The bare hand would carry the bill edge down; the idle and the blows hold it edge up.
            clip["held"] = mul(mv.held(clip["motion"], "spear")[0], turn(Y, 180))
    return [clip for clip in made if clip["name"] not in ("Pole_Finisher", "Pole_Ultimate")]


def manners(lib):
    """What they do beside the fight. The weapon hangs in the right hand, and the left one speaks."""
    idle = clips.clips_idle(lib, 151)
    return [dict(clips.clip(name, make(lib, idle), note=note), hits=[]) for name, make, note in (
        ("Stretch", states.loosen, "Rolls the head and a shoulder"),
        ("Chat", states.chat, "Speaks with the free hand"),
        ("Call", states.call, "Waves the others on"),
        ("Shrink", states.shrink, "A shot goes past"),
        ("Taunt", states.beckon, "Come on, then"),
        ("Taunt_Laugh", states.laugh, "Laughs behind the hand"),
        ("Taunt_Dismiss", states.wave_off, "Not worth the trouble"),
    )]


def build(lib):
    lib = {**lib, **{name: gait.build(name, lib[name]) for name in gait.GAITS}}
    return body.free_all(twin(lib) + shield(lib) + pole(lib) + throw(lib) + launcher(lib) + walks(lib) + command(lib) + daze(lib) + manners(lib))


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    build_motion.OUTPUT = os.path.join(library.CACHE, "enemy")
    os.makedirs(build_motion.OUTPUT, exist_ok=True)
    build_motion.export(build(library.load()))


if __name__ == "__main__":
    main()
