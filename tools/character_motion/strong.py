"""The strongest blows of the sword and the greatsword.

An ordinary cut is over before it is seen. A strong one is mostly not a cut at all:

- the body sinks into the opposite of the pose it will end in, and stays there, still sinking a little;
- the blow itself crosses more than half a circle in three or four frames, with the feet landing first;
- small cuts wind up the great one, and a moment of near stillness hangs before it;
- the last pose goes a little too far, comes back, and is held.

The plans are read by stage.py. body: (frame, x, y, z, hips, chest, lean); blade: (frame, x, y, z,
way, rise, roll), as the chest sees it; left, right: steps (first, last, x, z, turn).
"""

import moves as mv
import joints
import stage

SPIN = 360

# Sinks with the blade behind the left hip, and is through the target before the coat has moved.
SWORD_BURST = dict(
    n=79, still=(16, 22), rush=[(22, 30)],
    body=[(9, 0.0, -0.11, -0.05, 24, 40, 5), (16, 0.02, -0.24, -0.12, 36, 66, 25), (22, 0.02, -0.265, -0.15, 39, 72, 29), (25, 0.0, -0.24, 0.62, 14, 34, 27),
          (28, -0.01, -0.27, 1.22, -26, -36, 8), (32, -0.02, -0.31, 1.5, -44, -72, 3), (38, -0.02, -0.285, 1.56, -40, -64, 5), (50, -0.02, -0.265, 1.58, -39, -62, 6), (64, -0.01, -0.08, 1.60, None, None, 2)],
    right=[(19, 27, -0.13, 1.98, -8), (52, 64, None, 1.60, 0)], left=[(23, 31, 0.13, 0.98, 34), (62, 74, None, 1.60, 0)],
    blade=[(9, 0.02, -0.14, 0.31, 66, 14, 90), (16, 0.12, -0.25, 0.20, 118, -4, 90), (22, 0.13, -0.26, 0.18, 126, -8, 90), (25, 0.08, -0.17, 0.33, 74, -2, 90),
           (28, -0.12, -0.08, 0.42, -18, 3, 90), (32, -0.36, -0.05, 0.16, -78, 10, 90), (38, -0.35, -0.06, 0.17, -72, 7, 90), (50, -0.35, -0.07, 0.17, -71, 5, 90)],
    off=[(9, 0.14, -0.26, 0.20, 0.6), (16, 0.16, -0.33, 0.12, 1), (22, 0.17, -0.34, 0.10, 1), (29, 0.36, -0.28, -0.04, 1), (36, 0.36, -0.02, -0.25, 1), (50, 0.33, -0.02, -0.25, 1), (68, 0.26, -0.30, 0.02, 0)])

# A salute, a long breath behind the hilt, three cuts that lift her off the ground, and one from the sky.
SWORD_ULTIMATE = dict(
    n=206, still=(44, 55), rush=[(55, 65)],
    body=[(24, 0, 0.0, 0.02, 0, 0, -4), (30, 0, 0.0, 0.02, 0, 0, -4), (44, 0.02, -0.29, -0.10, 38, 70, 18), (55, 0.02, -0.325, -0.13, 41, 78, 21), (58, 0, -0.27, 1.2, 14, 36, 17), (61, -0.01, -0.28, 2.1, -26, -38, 8), (65, -0.02, -0.29, 2.42, -40, -64, 3),
          (70, 0, -0.22, 2.60, 12, 14, 2), (74, 0.01, -0.19, 2.72, 40, 62, -4), (80, 0.01, -0.2, 2.80, 24, 30, 2), (84, 0, -0.17, 2.86, -60, -84, 4), (92, 0, -0.26, 2.96, -330, -338, 6), (96, 0, -0.30, 3.0, -SPIN, -SPIN - 12, 12),
          (103, 0, 0.25, 3.12, -SPIN, -SPIN - 14, -14), (112, 0, 0.72, 3.3, -SPIN, -SPIN - 16, -26), (119, 0, 0.62, 3.46, -SPIN, -SPIN - 14, -24), (124, 0, -0.10, 3.66, -SPIN + 6, -SPIN + 8, 22), (128, 0, -0.38, 3.74, -SPIN + 14, -SPIN + 18, 46),
          (134, 0, -0.34, 3.76, -SPIN + 12, -SPIN + 15, 40), (164, 0, -0.32, 3.77, -SPIN + 12, -SPIN + 14, 38), (184, 0, -0.10, 3.80, None, None, 6)], turn=-SPIN,
    right=[(20, 34, -0.16, -0.42, -20), (53, 60, -0.13, 2.86, -8), (76, 86, -0.15, 2.62, -180), (88, 96, -0.13, 2.72, -SPIN - 14), (112, 125, -0.15, 3.42, -SPIN - 18), (168, 180, None, 3.80, -SPIN)],
    left=[(56, 64, 0.13, 1.92, 34), (68, 76, 0.14, 3.1, 10), (84, 92, 0.12, 3.16, -SPIN), (110, 124, 0.16, 4.12, -SPIN + 6), (178, 192, None, 3.80, -SPIN)],
    air=[(0, 0), (97, 0), (103, 1), (118, 1), (124, 0), (205, 0)], hang=dict(L=(0.13, -0.50, 0.26), R=(-0.12, -0.62, -0.24)),
    blade=[(14, -0.10, -0.06, 0.34, 0, 60, 90), (24, -0.03, 0.0, 0.33, 0, 88, 90), (30, -0.03, 0.0, 0.33, 0, 88, 90), (44, 0.12, -0.25, 0.20, 118, -4, 90), (55, 0.13, -0.27, 0.18, 128, -9, 90), (58, 0.08, -0.17, 0.33, 74, -2, 90),
           (61, -0.12, -0.08, 0.42, -18, 3, 90), (65, -0.35, -0.08, 0.18, -78, -6, 90), (67, -0.30, -0.16, 0.24, -70, -22, -60), (70, -0.10, -0.08, 0.42, -4, 4, -60), (74, 0.16, 0.08, 0.32, 70, 34, -60), (80, 0.14, 0.02, 0.28, 92, 20, 60), (84, -0.10, -0.06, 0.42, -4, 2, 90),
           (92, -0.32, -0.08, 0.24, -62, -4, 90), (98, -0.22, 0.0, 0.32, -30, 40, 150), (105, -0.12, 0.30, 0.16, 0, 116, 180), (112, -0.09, 0.36, 0.02, 0, 146, 180), (119, -0.08, 0.36, 0.05, 0, 142, 180), (123, -0.09, 0.22, 0.34, 0, 70, 180), (128, -0.12, -0.20, 0.38, -4, -22, 180), (164, -0.12, -0.20, 0.38, -4, -20, 180)],
    off=[(14, 0.05, 0.02, 0.32, 0.7), (24, 0.03, 0.12, 0.31, 1), (30, 0.03, 0.12, 0.31, 1), (44, 0.16, -0.33, 0.12, 1), (55, 0.17, -0.34, 0.10, 1), (61, 0.36, -0.26, -0.04, 1), (67, 0.36, -0.02, -0.23, 1), (74, 0.28, -0.12, -0.18, 1), (84, 0.34, 0.0, 0.06, 1), (92, 0.36, 0.05, -0.1, 1),
         (105, 0.24, 0.26, 0.26, 1), (119, 0.20, 0.28, 0.30, 1), (128, 0.36, 0.06, -0.24, 1), (164, 0.35, 0.02, -0.23, 1), (188, 0.26, -0.30, 0.02, 0)])

# The sweep only winds her up: the blade drags her round and over, and comes down with everything.
GREAT_SMASH = dict(
    n=132, still=(18, 26), turn=SPIN, rush=[(26, 38)],
    body=[(10, -0.03, -0.09, 0.02, -36, -44, -8), (18, -0.05, -0.20, -0.06, -50, -78, -8), (26, -0.05, -0.225, -0.09, -53, -84, -9), (30, 0, -0.19, 0.42, 0, -20, 4), (34, 0.02, -0.19, 0.82, 52, 58, 6),
          (40, 0.01, -0.10, 1.1, 170, 176, 0), (47, 0, 0.26, 1.42, 318, 312, -12), (53, 0, 0.36, 1.66, SPIN - 6, SPIN - 14, -24), (57, 0, 0.26, 1.82, SPIN - 2, SPIN - 10, -20), (61, 0, -0.17, 2.02, SPIN + 8, SPIN + 10, 26), (65, 0, -0.36, 2.10, SPIN + 14, SPIN + 16, 46),
          (71, 0, -0.32, 2.12, SPIN + 12, SPIN + 14, 40), (86, 0, -0.305, 2.13, SPIN + 12, SPIN + 14, 38), (108, 0, -0.09, 2.16, None, None, 6)],
    left=[(4, 14, 0.15, 0.10, 0), (25, 32, 0.17, 1.18, 14), (50, 61, 0.17, 2.52, SPIN + 6), (104, 118, None, 2.16, SPIN)],
    right=[(6, 17, -0.17, -0.52, -28), (31, 41, -0.12, 1.24, 180), (49, 62, -0.18, 1.72, SPIN - 12), (94, 107, None, 2.16, SPIN)],
    air=[(0, 0), (40, 0), (46, 1), (56, 1), (61, 0), (131, 0)], hang=dict(L=(0.15, -0.56, 0.24), R=(-0.13, -0.60, -0.26)),
    blade=[(10, -0.15, 0.0, 0.30, -66, 34, -80), (18, -0.20, -0.06, 0.24, -88, 10, -90), (26, -0.20, -0.08, 0.22, -92, 4, -90), (30, -0.04, -0.10, 0.42, -30, -2, -90), (34, 0.10, -0.11, 0.37, 44, -2, -90), (40, 0.12, -0.05, 0.34, 58, 14, -110), (47, 0.0, 0.24, 0.28, 10, 92, -176),
           (53, -0.03, 0.37, 0.06, 0, 142, -180), (57, -0.03, 0.37, 0.07, 0, 140, -180), (61, -0.05, 0.16, 0.39, 0, 54, -180), (65, -0.09, -0.19, 0.38, -4, -23, -180), (71, -0.09, -0.18, 0.38, -4, -21, -180), (86, -0.09, -0.18, 0.38, -4, -21, -180)])

# The blade is raised to the sky, sinks behind her, sweeps twice on one breath, and falls from the height of a house door.
GREAT_ULTIMATE = dict(
    n=236, still=(50, 61), turn=2 * SPIN, rush=[(61, 74)],
    body=[(14, -0.02, -0.07, 0.0, -20, -16, 2), (30, 0, 0.0, 0.02, -8, -4, -14), (36, 0, 0.0, 0.02, -8, -4, -15), (50, -0.05, -0.24, -0.10, -52, -82, -8), (61, -0.05, -0.27, -0.13, -56, -90, -10), (65, 0, -0.22, 1.2, 0, -22, 6), (69, 0.02, -0.21, 2.05, 54, 60, 6),
          (77, 0.01, -0.16, 2.42, 200, 190, 0), (84, 0, -0.18, 2.66, 326, 306, 0), (89, 0.02, -0.21, 2.95, SPIN + 34, SPIN + 38, 6), (95, 0.02, -0.20, 3.12, SPIN + 90, SPIN + 96, 6), (103, 0, -0.27, 3.3, 2 * SPIN - 20, 2 * SPIN - 26, 14),
          (111, 0, 0.42, 3.55, 2 * SPIN - 4, 2 * SPIN - 12, -16), (120, 0, 0.98, 3.85, 2 * SPIN, 2 * SPIN - 10, -30), (128, 0, 0.90, 4.05, 2 * SPIN, 2 * SPIN - 8, -29), (133, 0, 0.12, 4.32, 2 * SPIN + 6, 2 * SPIN + 8, 20), (138, 0, -0.38, 4.42, 2 * SPIN + 14, 2 * SPIN + 16, 46),
          (144, 0, -0.36, 4.44, 2 * SPIN + 12, 2 * SPIN + 14, 40), (178, 0, -0.34, 4.45, 2 * SPIN + 12, 2 * SPIN + 14, 38), (206, 0, -0.10, 4.48, None, None, 6)],
    left=[(38, 48, 0.15, 0.08, 0), (59, 67, 0.17, 2.48, 14), (78, 87, 0.17, 3.34, SPIN + 6), (96, 103, 0.15, 3.52, 2 * SPIN), (122, 133, 0.17, 4.84, 2 * SPIN + 6), (204, 219, None, 4.48, 2 * SPIN)],
    right=[(36, 49, -0.17, -0.56, -28), (67, 77, -0.12, 2.36, 180), (88, 97, -0.14, 3.06, SPIN + 180), (98, 104, -0.15, 2.98, 2 * SPIN - 16), (121, 134, -0.18, 4.04, 2 * SPIN - 12), (192, 206, None, 4.48, 2 * SPIN)],
    air=[(0, 0), (103, 0), (110, 1), (127, 1), (133, 0), (235, 0)], hang=dict(L=(0.15, -0.50, 0.28), R=(-0.13, -0.62, -0.26)),
    blade=[(14, -0.10, -0.06, 0.36, -10, 40, -180), (30, -0.03, 0.30, 0.24, 0, 92, -180), (36, -0.03, 0.31, 0.23, 0, 94, -180), (50, -0.20, -0.06, 0.24, -88, 10, -90), (61, -0.20, -0.09, 0.21, -94, 2, -90), (65, -0.04, -0.10, 0.42, -30, -2, -90), (69, 0.10, -0.11, 0.37, 44, -2, -90), (77, 0.02, -0.10, 0.38, 14, 2, -90),
           (84, -0.10, -0.10, 0.38, -42, 2, -90), (89, 0.06, -0.10, 0.40, 24, 0, -90), (95, 0.11, -0.10, 0.35, 56, -4, -90), (103, 0.06, -0.10, 0.36, 30, 24, -150), (111, -0.02, 0.30, 0.22, 0, 108, -180), (120, -0.03, 0.38, 0.03, 0, 152, -180), (128, -0.03, 0.38, 0.04, 0, 149, -180), (133, -0.05, 0.18, 0.38, 0, 62, -180),
           (138, -0.09, -0.18, 0.38, -4, -19, -180), (145, -0.09, -0.17, 0.38, -4, -17, -180), (178, -0.09, -0.17, 0.38, -4, -17, -180)])

PLANS = {"Sword_Burst": ("sword", SWORD_BURST), "Sword_Ultimate": ("sword", SWORD_ULTIMATE),
         "Great_Smash": ("greatsword", GREAT_SMASH), "Great_Ultimate": ("greatsword", GREAT_ULTIMATE)}
NOTES = {"Sword_Burst": "One cut through the target from behind the left hip", "Sword_Ultimate": "Salute, three cuts, and one from the sky",
         "Great_Smash": "A sweep that winds up a leaping smash", "Great_Ultimate": "Two sweeps on one breath, and a fall from high up"}


def perform(name, guard):
    """Returns the motion and the weapon's rotations of a strong blow that starts and ends in the guard."""
    from library import rotate
    from moves import Y, Z

    weapon, plan = PLANS[name]
    n, spin = plan["n"], plan.get("turn", 0)
    hips, chest = (float(mv.heading(rotate(guard.rot[b], Z))[0]) for b in ("Hips", "UpperChest"))
    fill = lambda k: k[:4] + (k[4] if k[4] is not None else hips + spin, k[5] if k[5] is not None else chest + spin, k[6])
    end = plan["body"][-1]
    m = stage.body(guard, n, [(0, 0, 0, 0, hips, chest, 0), *map(fill, plan["body"]), (n - 1, 0, 0, end[3], hips + spin, chest + spin, 0)])
    for side, key in (("L", "left"), ("R", "right")):
        home = guard.feet[side][0]
        m = stage.steps(m, side, [(a, b, home[0] if x is None else x, home[2] + z if x is None else z, yaw) for a, b, x, z, yaw in plan[key]])
    m = stage.rushed(m, plan.get("rush", ()))
    if "air" in plan:
        m = stage.airborne(m, plan["air"], plan["hang"])
    m = mv.plant(stage.heels(m))
    q, grip = mv.held(guard, weapon)
    home = stage.key_of(guard, q, grip)
    near = lambda key, other: key[:3] + tuple(v + 360 * round((o - v) / 360) for v, o in ((key[3], other[4]),)) + (key[4], key[5] + 360 * round((other[6] - key[5]) / 360))
    blade = plan["blade"]
    last = (max(blade[-1][0] + 16, end[0]),) + near(home, blade[-1])
    track = [(0,) + near(home, blade[0]), *blade, last, (n - 1,) + last[1:]]
    grip, along, edge, _ = stage.weapon_track(m, track)
    if weapon == "greatsword":
        return joints.both(m, weapon, grip, along, edge, mv.SECOND[weapon])
    m = joints.hold(joints.collar(m, "R", grip), "R", grip, along)
    off = plan["off"]
    m = stage.offhand(m, [(0, *off[0][1:4], 0), *off, (n - 1, *off[-1][1:4], 0)])
    return m, joints.blade_of(along, edge)
