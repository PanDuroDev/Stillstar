"""Gestures for conversations: talking hands, a nod, a shrug, a pointing arm, folded arms.

Usage: blender --background --factory-startup --python tools/character_motion/talk_clips.py
Then:  godot --headless --path . --script res://tools/fit_enemy_motion.gd -- talk

Reads the same two libraries as build_motion.py and writes .asset_cache/character/talk/. Every
gesture stands on the feet of "Idle" and begins and ends in it, so any of them can follow any
other. Gestures leave the head nearly alone: the game turns it to whoever listens.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import bpy
import numpy as np

import build_motion
import clips
import library
import moves as mv
from library import frames, inv, mul, rotate, turn
from moves import X, Y, Z

FINGERS = ("Index", "Middle", "Ring", "Little")
BENT = (0.9, 2.1, 2.75)  # Joint after joint, all bends of a finger added up; the last one is the least.
LIFT = 9  # The same lift of the face as in "Idle".


def calm(lib, frames_long):
    """The game's own idle, as long as needed."""
    idle = mv.drag(mv.gaze(lib["Idle"], LIFT), clips.LOOSE, True)
    return idle.at(np.arange(frames_long) % (len(idle) - 1))


def swell(length, rise, fall):
    """0 at both ends and 1 between two frames."""
    return mv.curve(length, (0, 0), (rise, 1), (fall, 1), (length - 1, 0))


def arm(m, side, keys, fingers, palm, weight, pole=(-0.6, -1.0, -0.3), curl=(16, 20, 26, 32), thumb=0):
    """Brings a hand to places near the chest. Everything is given for the right side.

    keys: (frame, x, y, z from the upper chest); fingers, palm: where they point; curl: degrees
    for each joint of each finger.
    """
    n = len(m)
    flip = np.array((1.0 if side == "R" else -1.0, 1.0, 1.0))
    chest = turn(Y, mv.heading(rotate(m.rot["UpperChest"], Z)))
    track = np.stack([mv.curve(n, *[(k[0], k[i]) for k in keys]) for i in (1, 2, 3)], -1)
    names = ["%s.%s" % (bone, side) for bone in ("UpperArm", "LowerArm", "Hand")]
    posed = m.copy()
    places = m.places()
    wide = lambda v: rotate(chest, np.broadcast_to(np.asarray(v, float) * flip, (n, 3)))
    mv.limb(posed, places, *names, places["UpperChest"] + rotate(chest, track * flip), wide(pole))
    rest = frames((-X * flip)[None], -Y[None])
    posed.rot[names[2]] = mul(frames(wide(fingers), wide(palm)), inv(rest))
    bend = Z * flip[0]
    for finger, amount in zip(FINGERS, curl):
        for joint in (1, 2, 3):
            posed.rot["%s%d.%s" % (finger, joint, side)] = mul(posed.rot[names[2]], turn(bend, np.full(n, float(amount * BENT[joint - 1]))))
    for joint in (1, 2, 3):
        posed.rot["Thumb%d.%s" % (joint, side)] = mul(posed.rot[names[2]], turn(Y * -flip[0], np.full(n, float(thumb + 8 * joint))))
    return mv.mix(m, posed, mv.ARM[side], weight)


def both(m, *arguments, **named):
    return arm(arm(m, "R", *arguments, **named), "L", *arguments, **named)


def head(m, axis, degrees):
    return mv.lean(mv.lean(m, "Neck", axis, np.asarray(degrees) * 0.4), "Head", axis, np.asarray(degrees) * 0.6)


def shoulders(m, degrees):
    return mv.lean(mv.lean(m, "Shoulder.R", Z, -np.asarray(degrees)), "Shoulder.L", Z, np.asarray(degrees))


def speaking(lib, name, first, last, strength=1.0):
    """A part of the animator's talking hands, laid on the idle's feet."""
    n = last - first + 60
    source = lib["Idle_Talking"]
    talk = mv.gaze(source.at((np.arange(n) - 30 + first) % (len(source) - 1)), LIFT)
    m = mv.mix(calm(lib, n), talk, mv.ARM["L"] + mv.ARM["R"], swell(n, 28, n - 34) * strength)
    m = mv.mix(m, talk, ["Spine", "Chest", "UpperChest"], swell(n, 28, n - 34) * 0.6)
    return clips.clip(name, m, note="Talking hands")


def loops(lib):
    """Ways to stand while somebody else speaks."""
    n = 301
    idle = calm(lib, n)
    folded = mv.mix(idle, mv.gaze(lib["Idle_FoldArms"], LIFT).at(np.arange(n) % 150), mv.UPPER)
    hip = arm(idle, "R", [(0, -0.155, -0.235, 0.035)], (0.75, -0.62, 0.35), (0.35, -0.1, -0.9), 1.0, pole=(-1.0, -0.05, -0.55), curl=(18, 22, 26, 30))
    return [
        clips.clip("Stand_Folded", folded, loop=True, note="Arms folded"),
        clips.clip("Stand_Hip", mv.twist(hip, Z, 2.0), loop=True, note="A hand on the hip"),
    ]


def gestures(lib):
    made = [speaking(lib, "Talk_One", 0, 88), speaking(lib, "Talk_Two", 84, 175), speaking(lib, "Talk_Long", 0, 175)]

    def add(name, m, note):
        # Nobody speaks from the shoulders alone: the weight goes over one leg and comes back.
        k = len(m)
        over = swell(k, int(k * 0.32), int(k * 0.6)) * (1 if len(made) % 2 else -1)
        m.hips = m.hips + np.stack((0.024 * over, -0.007 * np.abs(over), 0.006 * over), -1)
        m = mv.lean(mv.lean(m, "Hips", Z, -2.2 * over), "Spine", Z, 2.6 * over)
        made.append(clips.clip(name, m, note=note))

    n = 78
    beat = mv.curve(n, (0, 0), (12, -3), (26, 13), (40, 1), (53, 8), (68, 0), (n - 1, 0))
    add("Nod", head(calm(lib, n), X, beat), "Yes")
    n = 96
    beat = mv.curve(n, (0, 0), (18, 15), (38, -15), (57, 10), (74, -4), (n - 1, 0))
    add("Shake", head(calm(lib, n), Y, beat), "No")
    n = 100
    add("Tilt", head(calm(lib, n), Z, swell(n, 24, 70) * 11), "A question")

    n = 104
    up = swell(n, 24, 56)
    m = mv.twist(shoulders(calm(lib, n), up * 17), X, up * -3)
    m = both(m, [(0, -0.24, -0.20, 0.16), (24, -0.30, -0.13, 0.17), (56, -0.30, -0.14, 0.17), (n - 1, -0.24, -0.24, 0.12)],
             (-0.55, 0.05, 0.85), (-0.25, 0.95, 0.15), up, curl=(8, 12, 16, 20))
    add("Shrug", head(m, Z, up * 6), "Who knows")

    n = 120
    up = swell(n, 26, 78)
    m = both(calm(lib, n), [(0, -0.12, -0.22, 0.20), (26, -0.21, -0.10, 0.27), (78, -0.23, -0.12, 0.26), (n - 1, -0.16, -0.24, 0.16)],
             (-0.25, 0.25, 0.95), (0.35, 0.85, -0.2), up, curl=(8, 11, 14, 18))
    add("Open", mv.twist(m, X, up * -3), "Both hands offer something")

    n = 126
    up = swell(n, 26, 84)
    m = mv.twist(calm(lib, n), Y, up * -10)
    m = arm(m, "R", [(0, -0.20, -0.16, 0.22), (28, -0.31, 0.06, 0.37), (84, -0.31, 0.055, 0.365), (n - 1, -0.2, -0.16, 0.16)],
            (-0.62, 0.10, 0.78), (0.35, -0.75, 0.35), up, pole=(-0.7, -1.0, 0.0), curl=(3, 62, 68, 72), thumb=26)
    add("Point", m, "Over there")

    n = 132
    up = swell(n, 26, 92)
    m = arm(calm(lib, n), "R", [(0, -0.10, -0.12, 0.16), (26, -0.005, 0.005, 0.135), (92, -0.005, 0.0, 0.135), (n - 1, -0.12, -0.14, 0.14)],
            (0.86, 0.45, -0.12), (0.05, -0.12, -1.0), up, pole=(-0.8, -1.0, 0.1), curl=(8, 10, 12, 15))
    add("Heart", mv.twist(m, X, up * 3), "A hand on the chest")

    n = 156
    up = swell(n, 30, 116)
    m = arm(calm(lib, n), "L", [(0, -0.02, -0.20, 0.18), (n - 1, -0.02, -0.20, 0.18)], (0.95, 0.1, 0.25), (0.1, 0.75, -0.6), up, pole=(-0.7, -1.0, 0.0))
    m = arm(m, "R", [(0, -0.05, -0.05, 0.20), (30, -0.03, 0.105, 0.150), (116, -0.03, 0.105, 0.150), (n - 1, -0.08, -0.06, 0.18)],
            (0.30, 0.92, -0.25), (0.45, -0.1, -0.88), up, pole=(-0.35, -1.0, 0.15), curl=(14, 52, 58, 62), thumb=10)
    add("Think", head(m, X, up * 3), "A hand at the chin")

    n = 126
    up = swell(n, 24, 90)
    swing = mv.curve(n, (0, 0), (24, 0), (36, 0.055), (50, -0.045), (64, 0.05), (78, -0.03), (90, 0), (n - 1, 0))
    m = arm(calm(lib, n), "R", [(0, -0.24, 0.0, 0.18), (24, -0.27, 0.19, 0.17), (90, -0.27, 0.19, 0.17), (n - 1, -0.24, -0.05, 0.16)],
            (-0.08, 1.0, 0.05), (0.1, 0.0, 1.0), up, pole=(-0.8, -1.0, -0.1), curl=(4, 5, 7, 10))
    m = mv.lean(m, "LowerArm.R", Z, -swing * 260 * up)
    add("Wave", m, "Hello")

    n = 132
    up = swell(n, 24, 92)
    bounce = up * mv.curve(n, (0, 0), (24, 0), (32, 1), (40, 0), (48, 1), (56, 0), (64, 0.8), (72, 0), (80, 0.5), (90, 0), (n - 1, 0))
    m = shoulders(mv.twist(calm(lib, n), X, up * 5 - bounce * 2.5), up * 3 + bounce * 4)
    m = arm(m, "R", [(0, -0.08, -0.05, 0.18), (26, -0.045, 0.125, 0.165), (92, -0.045, 0.12, 0.165), (n - 1, -0.12, -0.05, 0.16)],
            (0.62, 0.72, -0.15), (0.12, -0.2, -0.95), up, pole=(-0.5, -1.0, 0.1), curl=(12, 18, 24, 30))
    add("Laugh", head(m, X, up * 4 + bounce * 3), "A hand before the mouth")

    n = 138
    up = swell(n, 28, 96)
    m = arm(calm(lib, n), "R", [(0, -0.18, -0.12, 0.22), (28, -0.20, 0.03, 0.30), (96, -0.20, 0.02, 0.30), (n - 1, -0.18, -0.18, 0.16)],
            (-0.15, 0.15, 1.0), (0.1, 1.0, -0.1), up, curl=(9, 12, 15, 18))
    add("Palm_Up", head(mv.twist(m, X, up * -4), X, up * -14), "Rain or snow on the hand; she looks up")

    n = 120
    up = swell(n, 22, 74)
    sweep = [(0, 0.06, -0.10, 0.22), (22, 0.09, 0.03, 0.27), (42, -0.36, 0.06, 0.20), (74, -0.37, 0.04, 0.19), (n - 1, -0.24, -0.18, 0.12)]
    m = arm(mv.twist(calm(lib, n), Y, mv.curve(n, (0, 0), (22, 9), (44, -10), (74, -9), (n - 1, 0))), "R", sweep,
            (-0.45, 0.1, 0.88), (0.45, -0.85, 0.2), up, pole=(-0.8, -1.0, -0.1), curl=(5, 7, 9, 12))
    add("Sweep", m, "An order that allows no answer")

    n = 126
    up = swell(n, 26, 86)
    m = arm(calm(lib, n), "R", [(0, -0.2, -0.12, 0.2), (26, -0.13, 0.03, 0.27), (86, -0.13, 0.03, 0.27), (n - 1, -0.2, -0.16, 0.16)],
            (0.1, 0.75, 0.65), (0.75, -0.1, -0.6), up, curl=(74, 78, 80, 82), thumb=34)
    add("Fist", mv.twist(m, X, up * 2), "Settled")
    return made


def build(lib):
    return loops(lib) + gestures(lib)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    build_motion.OUTPUT = os.path.join(library.CACHE, "talk")
    os.makedirs(build_motion.OUTPUT, exist_ok=True)
    build_motion.export(build(library.load()))


if __name__ == "__main__":
    main()
