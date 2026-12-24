"""The masked enemies: a commander and her seven best, on the body of the player character.
Their common soldier is in restyle_trooper.py.

Usage: blender --background --factory-startup --python tools/characters/restyle_enemies.py [-- name ...]
Then run tools/characters/restyle.py and tools/build_restyle.gd with the name of each.

Sovra commands them: a gilded mask, a crown, armor on both shoulders, and the longest coat.
Vesk fights up close: a bone mask with burning slits and horns, one armored shoulder, a torn coat.
Noct shoots from afar: a respirator below bare, angry eyes, a long closed coat, a high collar.
Rook holds the line: a steel visor with one level slit, and plates on shoulders, arms, and knees.
Thorn scouts: a long beak, round lenses, and a coat cut like feathers.
Cinder throws fire: goggles over a respirator, a roomy jacket, and a pushed-up sleeve.
Mirage strikes unseen: a mask half black and half white with a single eye, and a slanted wrap.
Wisp misleads: a fox mask that leaves her smile bare, and a coat in two tails.
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import restyle_outfit as r  # noqa: E402
from mathutils import Vector  # noqa: E402

o = r.o
HEAD = {"J_Bip_C_Head": 1.0}



def palette(cloth, dark, soft, accent, second, lining, mask, glow):
    """Each a pair of tones, upper and lower. The sewing functions know them by these names."""
    return {"white": cloth, "black": dark, "coal": soft, "lime": accent, "coral": second, "lining": lining,
            "metal": ("d5d7e0", "8d90a4"), "bone": mask, "glow": glow}


# --- Masks ------------------------------------------------------------------------------------


class Shell:
    """A smooth surface just outside the face: radius for any angle and height."""

    def __init__(self, face, gap, low=1.335):
        self.angles = list(range(-96, 97, 4))
        self.heights = [low + 0.006 * k for k in range(31)]
        raw = [[face.radius(self.center(z), o.around(a), 0.25) or 0.0 for a in self.angles] for z in self.heights]
        rows, wide = len(raw), len(self.angles)

        def near(grid, i, j, reach):
            return [grid[y][x] for y in range(max(i - reach, 0), min(i + reach + 1, rows))
                    for x in range(max(j - reach, 0), min(j + reach + 1, wide))]

        # The eyes are holes in the skin: the largest radius near by closes them.
        full = [[max(near(raw, i, j, 2)) for j in range(wide)] for i in range(rows)]
        for _pass in range(5):
            full = [[sum(near(full, i, j, 1)) / len(near(full, i, j, 1)) for j in range(wide)] for i in range(rows)]
        self.radii = [[max(full[i][j], raw[i][j]) + gap for j in range(wide)] for i in range(rows)]

    @staticmethod
    def center(z):
        return Vector((0, 0.005, z))

    def at(self, angle, z, out=0.0):
        x = min(max((angle - self.angles[0]) / 4, 0), len(self.angles) - 1.001)
        y = min(max((z - self.heights[0]) / 0.006, 0), len(self.heights) - 1.001)
        i, j = int(y), int(x)
        low = o.mix(self.radii[i][j], self.radii[i][j + 1], x - j)
        high = o.mix(self.radii[i + 1][j], self.radii[i + 1][j + 1], x - j)
        return self.center(z) + o.around(angle) * (o.mix(low, high, y - i) + out)

    def sheet(self, name, rows, paint, out=0.0, columns=33, **cloth):
        """rows: height at the middle, half angle, and how much the ends rise."""
        points = [[self.at(a * (2 * c / (columns - 1) - 1), z + rise * (2 * c / (columns - 1) - 1) ** 2, out) for c in range(columns)]
                  for z, a, rise in rows]
        points, faces, paints = o.grid(points, False, paint)
        o.add_piece(name, points, o.outwards(points, faces, self.center_of), paints, HEAD, **cloth)

    def center_of(self, p):
        return self.center(p.z)

    def stroke(self, name, line, color, out):
        """A pointed stroke on the mask. line: rows of angle, height, half height."""
        points = [[self.at(a, z - h, out) for a, z, h in line], [self.at(a, z + h, out) for a, z, h in line]]
        points, faces, paints = o.grid(points, False, color)
        o.add_piece(name, points, o.outwards(points, faces, self.center_of), paints, HEAD, thickness=0.0015, rim=color)


def spike(name, path, paint, flat=0.7):
    """A horn: rings of falling radius along a path of (point, radius)."""
    rings = []
    whole = (path[-1][0] - path[0][0]).normalized()
    beside = Vector((0, 0, 1) if abs(whole.y) > 0.75 else (0, 1, 0))
    for k, (place, radius) in enumerate(path):
        way = (path[min(k + 1, len(path) - 1)][0] - path[max(k - 1, 0)][0]).normalized()
        side = way.cross(beside).normalized()
        up = way.cross(side)
        rings.append([place + (side * math.cos(t) + up * math.sin(t) * flat) * radius for t in (math.tau * c / 8 for c in range(8))])
    points, faces, paints = o.grid(rings, True, paint)
    o.add_piece(name, points, o.outwards(points, faces, lambda p: min((q for q, _r in path), key=lambda q: (q - p).length)), paints, HEAD, sharp=60)


def build_bone_mask(parts):
    """Vesk: a skull with horns."""
    shell = Shell(parts["Face"], 0.007)
    def paint(row, column):
        if row == 4:
            return "black"
        if column in (15, 16) and row > 6:
            return "lime"
        return "bone"

    shell.sheet("Mask", FULL, paint, thickness=0.004, lining="black", rim="black")
    slits(shell, 11, 50, 1.432, 0.026, 0.0150)
    for side in (-1, 1):
        # Three cuts on the jaw, like teeth.
        for k in range(3):
            shell.stroke("Cut", [(side * (5 + 9 * k + d), 1.3795 + 0.0012 * k, 0.0105 - abs(d) * 0.0068) for d in (-1.4, 0, 1.4)], "black", ON_MASK)
        # A red mark under each eye, as if it had wept.
        shell.stroke("Tear", [(side * (27 + d), 1.413 - abs(d) * 0.0015, 0.013 - abs(d) * 0.0058) for d in (-2.0, 0, 2.0)], "lime", ON_MASK)
        base = Vector((side * 0.072, -0.040, 1.494))
        path = [(base, 0.016), (base + Vector((side * 0.024, -0.008, 0.024)), 0.0135), (base + Vector((side * 0.038, 0.0, 0.050)), 0.0100),
                (base + Vector((side * 0.042, 0.020, 0.080)), 0.0062), (base + Vector((side * 0.036, 0.046, 0.108)), 0.0008)]
        spike("Horn", path, lambda ring, _c: "bone" if ring < 2 else "lime")


def build_respirator(face):
    shell = Shell(face, 0.006)
    rows = [(1.344, 14, 0.006), (1.351, 32, 0.012), (1.364, 48, 0.016), (1.380, 62, 0.018), (1.396, 72, 0.018), (1.404, 74, 0.016), (1.415, 62, 0.014),
            (1.424, 24, 0.0)]
    shell.sheet("Mask", rows, lambda row, _c: "lime" if row == 4 else "bone", thickness=0.005, lining="black", rim="black")
    shell.sheet("Vent", [(1.360, 11, 0.0), (1.374, 14, 0.0), (1.392, 13, 0.0), (1.400, 9, 0.0)], "coal", out=0.0055, columns=9, thickness=0.004, rim="black")
    for k in range(3):
        shell.stroke("Gill", [(a, 1.369 + 0.0095 * k, 0.0021) for a in (-8, -4, 0, 4, 8)], "glow", 0.0100)
    for side in (-1, 1):
        lens("Filter", shell, side * 40, 1.374, 0.0185, -0.25)


def lens(name, shell, angle, z, radius, tilt=0.0, depth=0.025, core=0.5):
    """A short tube on the mask with a rim of metal and light inside. core: share of the radius that shines."""
    out = (o.around(angle) + Vector((0, 0, tilt))).normalized()
    place = shell.at(angle, z, -0.002)
    across = o.UP.cross(out).normalized()
    up = out.cross(across)
    profile = ((0.0, 0.9), (depth * 0.5, 0.9), (depth * 0.56, 1.0), (depth * 0.9, 1.0), (depth, 0.86), (depth, core + 0.02), (depth * 0.92, core), (depth * 0.92, 0.02))
    rings = [[place + out * far + (across * math.cos(t) + up * math.sin(t)) * radius * wide for t in (math.tau * c / 16 for c in range(16))]
             for far, wide in profile]
    points, faces, paints = o.grid(rings, True, lambda ring, _c: "glow" if ring >= 6 else "metal" if ring in (2, 3) else "black")
    o.add_piece(name, points, o.outwards(points, faces, lambda p: place), paints, HEAD, sharp=35)


FULL = [(1.346, 16, 0.006), (1.352, 30, 0.012), (1.364, 44, 0.014), (1.378, 56, 0.012), (1.394, 66, 0.008), (1.398, 67, 0.008),
        (1.414, 72, 0.004), (1.432, 74, 0.0), (1.450, 74, 0.0), (1.468, 72, 0.0), (1.484, 68, -0.004), (1.496, 60, -0.010)]
ON_MASK = 0.0046


def slits(shell, inner, outer, low, rise, half, share=0.5):
    """Two pointed eyes that burn in black sockets."""
    for side in (-1, 1):
        for name, color, grow, out in (("Socket", "black", 1.0, ON_MASK), ("Slit", "glow", share, ON_MASK + 0.0018)):
            line = []
            for k in range(13):
                u = k / 12
                shape = math.sin(math.pi * min(u * 0.9 + 0.06, 1.0)) ** 0.7
                line.append((side * o.mix(inner + (1 - grow) * 5, outer - (1 - grow) * 6, u), low + rise * u, (half * shape + 0.0006) * grow))
            shell.stroke(name, line, color, out)


def build_gilded_mask(parts):
    """Sovra: a calm golden face, narrow eyes, a dark line from brow to chin, and a crown."""
    shell = Shell(parts["Face"], 0.007)
    shell.sheet("Mask", FULL, lambda row, c: "black" if c in (15, 16) and row < 7 else "bone", thickness=0.004, lining="black", rim="black")
    slits(shell, 11, 53, 1.439, 0.014, 0.0120, 0.5)
    for side in (-1, 1):
        for k in range(3):
            shell.stroke("Ray", [(side * (20 + 13 * k + d), 1.405 + 0.002 * k, 0.016 - 0.003 * k - abs(d) * 0.0075) for d in (-1.7, 0, 1.7)], "lime", ON_MASK)
    # The crown rests on the hair.
    top = Shell(parts["Hair"], 0.004, 1.42)
    top.sheet("Circlet", [(1.500, 88, 0.0), (1.506, 88, 0.0), (1.514, 88, 0.0), (1.520, 88, 0.0)], lambda row, _c: "lime" if row == 1 else "bone",
              columns=45, thickness=0.004, lining="black", rim="bone")
    for angle, height in ((0, 0.092), (-24, 0.068), (24, 0.068), (-48, 0.056), (48, 0.056), (-72, 0.044), (72, 0.044)):
        base = top.at(angle, 1.514, 0.002)
        lean = o.around(angle)
        spike("Crown", [(base, 0.0105), (base + lean * 0.006 + o.UP * height * 0.35, 0.0085), (base + lean * 0.007 + o.UP * height * 0.7, 0.0048),
                        (base + lean * 0.002 + o.UP * height, 0.0006)], lambda _r, _c: "bone")
    out = o.around(0)
    o.box("Jewel", top.at(0, 1.510, 0.008), out, (0.013, 0.020, 0.006), "glow", HEAD, taper=0.5)


def build_visor(parts):
    """Rook: a riveted plate with one level slit."""
    shell = Shell(parts["Face"], 0.009)
    shell.sheet("Mask", FULL, lambda row, _c: "coal" if row <= 3 else "black" if row == 4 else "bone", thickness=0.005, lining="black", rim="black")
    level = lambda half, wide: [(a * wide / 60, 1.446, half * (1 - 0.35 * abs(a) / 60)) for a in range(-60, 61, 10)]
    shell.stroke("Slot", level(0.0130, 64), "black", ON_MASK + 0.001)
    shell.stroke("Light", level(0.0045, 58), "glow", ON_MASK + 0.0042)
    shell.sheet("Ridge", [(1.350, 7, 0.0), (1.380, 9, 0.0), (1.410, 8, 0.0), (1.428, 5, 0.0)], "metal", out=ON_MASK, columns=5, thickness=0.005, rim="black")
    shell.sheet("Brow", [(1.466, 62, 0.0), (1.474, 64, 0.0), (1.482, 62, 0.0)], "lime", out=ON_MASK, thickness=0.004, rim="black")
    for side in (-1, 1):
        for k in range(3):
            shell.stroke("Slat", [(side * a, 1.366 + 0.010 * k, 0.0022) for a in (16, 22, 28, 34)], "black", ON_MASK + 0.001)


def build_beak(parts):
    """Thorn: a bird's mask."""
    shell = Shell(parts["Face"], 0.007)
    shell.sheet("Mask", FULL[2:], lambda row, _c: "lime" if row == 2 else "bone", thickness=0.004, lining="black", rim="black")
    root = shell.at(0, 1.408, -0.012)
    path = [(root, 0.031), (root + Vector((0, -0.030, 0.0)), 0.0255), (root + Vector((0, -0.062, -0.010)), 0.0175), (root + Vector((0, -0.090, -0.028)), 0.0095),
            (root + Vector((0, -0.106, -0.050)), 0.0008)]
    spike("Beak", path, lambda ring, _c: "bone" if ring < 2 else "black", flat=0.85)
    for side in (-1, 1):
        lens("Eye", shell, side * 31, 1.446, 0.0205, 0.05, depth=0.018, core=0.66)
        # Three feathers behind each temple.
        for k in range(3):
            base = Vector((side * (0.092 + 0.003 * k), -0.030 + 0.012 * k, 1.500 - 0.014 * k))
            spike("Feather", [(base, 0.008), (base + Vector((side * 0.020, 0.018, 0.022 - 0.008 * k)), 0.0115),
                              (base + Vector((side * 0.034, 0.048, 0.044 - 0.016 * k)), 0.0085), (base + Vector((side * 0.040, 0.082, 0.060 - 0.026 * k)), 0.0006)],
                  lambda ring, _c: "lime" if ring == 2 else "coal", flat=0.3)


def build_goggles(parts):
    """Cinder: wide lenses over the respirator."""
    build_respirator(parts["Face"])
    shell = Shell(parts["Face"], 0.007)
    shell.sheet("Strap", [(1.438, 86, 0.0), (1.447, 86, 0.0), (1.456, 86, 0.0)], "black", thickness=0.004, rim="black")
    for side in (-1, 1):
        lens("Eye", shell, side * 31, 1.449, 0.0245, 0.04, depth=0.022, core=0.72)
    o.box("Bridge", shell.at(0, 1.449, 0.002), o.around(0), (0.030, 0.010, 0.008), "metal", HEAD)


def build_half_mask(parts):
    """Mirage: black and white meet in the middle, below one eye."""
    shell = Shell(parts["Face"], 0.007)
    shell.sheet("Mask", FULL, lambda _r, c: "bone" if c >= 16 else "coal", thickness=0.004, lining="black", rim="black")
    lens("Eye", shell, 0, 1.446, 0.0225, 0.0, depth=0.014, core=0.52)
    for side in (-1, 1):
        ink = "coal" if side > 0 else "bone"
        shell.stroke("Closed", [(side * a, 1.437 + 0.004 * ((a - 38) / 14) ** 2, 0.0022 * (1.15 - abs(a - 38) / 14)) for a in range(24, 53, 4)], ink, ON_MASK)
        shell.stroke("Line", [(side * (34 + d), 1.402, 0.024 - abs(d) * 0.012) for d in (-1.8, 0, 1.8)], ink, ON_MASK)


def build_fox_mask(parts):
    """Wisp: the upper half of a fox's face."""
    shell = Shell(parts["Face"], 0.007)
    rows = [(1.404, 20, 0.004), (1.408, 40, 0.002), (1.414, 60, 0.004), (1.424, 70, 0.004), (1.436, 74, 0.0), (1.450, 74, 0.0), (1.468, 72, 0.0),
            (1.484, 68, -0.004), (1.496, 60, -0.010)]
    shell.sheet("Mask", rows, lambda row, c: "lime" if c in (15, 16) and row > 4 else "bone", thickness=0.004, lining="black", rim="black")
    slits(shell, 13, 52, 1.434, 0.024, 0.0105, 0.5)
    root = shell.at(0, 1.414, -0.006)
    spike("Nose", [(root, 0.0165), (root + Vector((0, -0.014, -0.001)), 0.0125), (root + Vector((0, -0.024, -0.004)), 0.0065), (root + Vector((0, -0.028, -0.005)), 0.0005)],
          lambda ring, _c: "bone" if ring < 1 else "black")
    for side in (-1, 1):
        for k in range(2):
            shell.stroke("Whisker", [(side * a, 1.414 + 0.008 * k + 0.0004 * (a - 34), 0.0024 * (1.1 - abs(a - 46) / 13)) for a in (34, 40, 46, 52, 58)], "lime", ON_MASK)
        base = Vector((side * 0.060, -0.030, 1.560))
        for name, color, grow, push in (("Ear", "bone", 1.0, 0.0), ("Inner", "lime", 0.62, -0.012)):
            at = base + Vector((0, push, 0.004 if push else 0.0))
            spike(name, [(at, 0.026 * grow), (at + Vector((side * 0.008, 0, 0.026 * grow)), 0.023 * grow), (at + Vector((side * 0.017, 0.002, 0.056 * grow)), 0.012 * grow),
                         (at + Vector((side * 0.022, 0.004, 0.080 * grow)), 0.0006)], lambda _r, _c, color=color: color, flat=0.5)


# --- Clothes ----------------------------------------------------------------------------------


def shoulder_plate(side, skin, sizes, colors):
    """Curved plates that lie over the shoulder like roof tiles."""
    letter = "L" if side > 0 else "R"
    weights = {"J_Bip_%s_Shoulder" % letter: 0.35, "J_Aim_%s_TopsUpperArm" % letter: 0.65}
    for k, (inner, outer, radius) in enumerate(sizes):
        rows = []
        for u in (0.0, 0.35, 0.8, 1.0):
            x = o.mix(inner, outer, u)
            reach = radius + 0.006 * math.sin(u * math.pi) + 0.006 * u
            rows.append([Vector((side * x, 0.025 + math.cos(math.radians(t)) * reach, 1.266 + math.sin(math.radians(t)) * reach)) for t in range(-10, 191, 20)])
        points, faces, paints = o.grid(rows, False, lambda row, _c: colors[1] if row == 2 else colors[0])
        o.add_piece("Plate%d" % k, points, o.outwards(points, faces, lambda p: Vector((p.x, 0.025, 1.266))), paints, weights,
                    thickness=0.005, lining="black", rim="black", smooth=1)


def sleeves(skin, color, line):
    for side, letter in ((1, "L"), (-1, "R")):
        o.build_sleeve("Sleeve" + letter, side, skin, [
            (0.135, 0.066, 0.012), (0.165, 0.071, 0.014), (0.21, 0.062, 0.010), (0.25, 0.055, 0.008), (0.29, 0.053, 0.006),
            (0.325, 0.050, 0.004), (0.345, 0.049, 0.003), (0.353, 0.049, 0.003), (0.395, 0.053, 0.006), (0.43, 0.051, 0.006),
            (0.452, 0.043, 0.003), (0.475, 0.041, 0.001), (0.497, 0.041, 0.0),
        ], lambda row, _c: line if row == 6 else "black" if row >= 9 else color, thickness=0.004, lining="lining", rim="black")


def guard(name, skin, bone, place, out, size, color):
    """A plate on a limb, with a lighter one on top."""
    fixed = {bone: 1.0}
    o.box(name, place, out, size, color, fixed, taper=0.7)
    o.box(name + "Top", place + out.normalized() * size[2] * 0.8, out, (size[0] * 0.5, size[1] * 0.62, size[2] * 0.5), "lime", fixed, taper=0.7)


def one_leg(skin):
    """Finds the surface of the leg around a point inside it, and never the other leg."""
    class Leg:
        @staticmethod
        def radius(center, direction):
            hit = skin.tree.ray_cast(center, direction, 0.12)
            return hit[3] if hit[0] else None
    return Leg


THREE = ((0.095, 0.190, 0.082), (0.165, 0.245, 0.074), (0.222, 0.292, 0.066))
TWO = ((0.095, 0.200, 0.083), (0.170, 0.255, 0.074))
ONE = ((0.100, 0.200, 0.080),)
SHORT_BOOTS = {"heights": (0.07, 0.10, 0.125, 0.15, 0.172, 0.180, 0.196), "gaps": (0.012, 0.012, 0.009, 0.010, 0.012, 0.013, 0.015), "line_row": 4}


def teeth(count, low, deep):
    """A torn hem with this many points."""
    return lambda t: low + deep * abs(((t * count + 0.5) % 1.0) * 2 - 1) + 0.05 * abs(2 * t - 1) ** 2


def dress(mask, hem, tail=("white", "lime", "black"), roomy=False, shorts=False, left=(), right=(), plate="coal", knees=None, arms=None,
          straps=(), boots=None, sole="black", room=0.022):
    """One enemy's clothes. left and right: shoulder plates; knees and arms: the color of the guards there."""
    def build(parts):
        skin, tops, bottoms = parts["Body"], parts["Tops"], parts["Bottoms"]
        o.build_top(tops, skin)
        if roomy:
            r.build_jacket(tops)
            r.build_sleeves(skin)
        else:
            o.build_jacket(tops)
            sleeves(skin, "white", "lime")
        (r.build_shorts if shorts else o.build_shorts)(bottoms)
        o.build_belt(bottoms, o.build_tail(bottoms, hem, tail, room, 0.075))
        for side, plates in ((1, left), (-1, right)):
            if plates:
                shoulder_plate(side, skin, plates, (plate, "lime"))
        reach = one_leg(skin)
        for side, letter in ((1, "L"), (-1, "R")):
            for k, z in enumerate(straps):
                o.band("Strap%d" % k, reach, r.leg(side), (z - 0.009, z, z + 0.009), 0.006, "lime" if k else "black", skin,
                       columns=28, ironing=2, thickness=0.003)
            if knees:
                middle = r.leg(side)(0.452)
                place = middle + o.around(0) * ((reach.radius(middle, o.around(0)) or 0.05) + 0.001)
                guard("Knee" + letter, skin, "J_Bip_%s_LowerLeg" % letter, place, Vector((0, -1, 0.05)), (0.070, 0.088, 0.018), knees)
            if arms:
                place = Vector((side * 0.405, 0.025, 1.274 + 0.050))
                fixed = {"J_Bip_%s_LowerArm" % letter: 1.0}
                forward = Vector((side, 0, 0))
                o.box("Arm" + letter, place, o.UP, (0.066, 0.115, 0.018), arms, fixed, up=forward, taper=0.7)
                o.box("ArmTop" + letter, place + o.UP * 0.014, o.UP, (0.026, 0.075, 0.010), "lime", fixed, up=forward, taper=0.7)
        o.build_boots(parts["Shoes"], skin, sole=sole, **(boots or {}))
        mask(parts)
    return build


# Name -> colors, build function, and where the coat begins and ends around the hips.
ENEMIES = {
    "sovra": (palette(("f3efe8", "cfc8d2"), ("2b2734", "17151f"), ("3d3849", "26222f"), ("e2b04a", "b07f22"), ("a8203a", "74142a"), ("a8203a", "6b1026"),
                      ("f2cd72", "bd8a30"), ("fff0b0", "ffd45a")),
              dress(build_gilded_mask, lambda t: 0.40 + 0.16 * abs(2 * t - 1) ** 3, ("white", "lime", "coral"), left=THREE, right=THREE, plate="bone",
                    knees="bone", arms="bone", sole="lime", room=0.030), (58.0, 302.0)),
    "vesk": (palette(("3f3b48", "26232d"), ("2c2a34", "18171e"), ("45414f", "2b2833"), ("d8243c", "a5122b"), ("8a1a2c", "5c0f1f"), ("a3162f", "6c0f24"),
                     ("f6efe2", "d3c7b8"), ("ff4a3a", "ff2a2a")),
             dress(build_bone_mask, teeth(6, 0.565, 0.085), ("white", "white", "lime"), left=THREE, plate="bone", knees="bone", sole="lime"), (62.0, 298.0)),
    "noct": (palette(("6d7390", "4a4f6b"), ("2a2b3a", "191a26"), ("434761", "2c2f45"), ("9d5cff", "7a35e8"), ("4a2f78", "33205a"), ("4a2f78", "33205a"),
                     ("3a3d50", "232534"), ("c08bff", "a45cff")),
             dress(lambda parts: build_respirator(parts["Face"]), lambda t: 0.50 + 0.10 * abs(2 * t - 1) ** 4, right=ONE, straps=(0.555, 0.605), sole="coal",
                   room=0.034), (54.0, 306.0)),
    "rook": (palette(("56657a", "37424f"), ("2a2f38", "171b21"), ("3f4956", "272e37"), ("ff9a2e", "e07512"), ("7b5a34", "543c22"), ("8a4a1a", "5c3010"),
                     ("a9b6c6", "6f7c8e"), ("ffc04a", "ff9420")),
             dress(build_visor, lambda t: 0.72 + 0.02 * abs(2 * t - 1), left=THREE, right=THREE, plate="bone", knees="bone", arms="bone", sole="coal"), (40.0, 320.0)),
    "thorn": (palette(("4f6a4a", "31452f"), ("25302a", "141b17"), ("3b4d3a", "243126"), ("e6c83c", "bb9a1c"), ("6d5a30", "48391c"), ("7a641e", "514110"),
                      ("e9dfc4", "b9a987"), ("fff06a", "ffdc2e")),
              dress(build_beak, teeth(9, 0.60, 0.07), ("white", "coal", "black"), shorts=True, right=ONE, straps=(0.60,), sole="coal"), (70.0, 290.0)),
    "cinder": (palette(("e9c9a0", "c79c70"), ("3a2a28", "211716"), ("5a4038", "3b2925"), ("ff7a1e", "e0560a"), ("c2461c", "8f2f10"), ("7a2a12", "52190a"),
                       ("4a3a38", "2c2120"), ("ffb03a", "ff8a14")),
               dress(build_goggles, lambda t: 0.70 + 0.03 * abs(2 * t - 1), ("coral", "white", "black"), roomy=True, shorts=True, straps=(0.555, 0.605),
                     boots=SHORT_BOOTS, sole="lime"), (75.0, 285.0)),
    "mirage": (palette(("dfeaf2", "b4c4d4"), ("1f2630", "10151c"), ("2f3a48", "1c2430"), ("3cc8f0", "1a9cc8"), ("24506a", "163648"), ("1a6a86", "104558"),
                       ("f4f8fb", "ccd8e2"), ("7ae8ff", "3cd2ff")),
               dress(build_half_mask, lambda t: o.mix(0.80, 0.50, o.ease(0.0, 1.0, t)), ("coal", "lime", "black"), left=ONE, plate="bone", arms="coal", sole="white"),
               (100.0, 304.0)),
    "wisp": (palette(("f2dbe6", "d3adc2"), ("3a2238", "221322"), ("573654", "382138"), ("ee3f86", "c01f62"), ("8e2f6a", "621d49"), ("a02a66", "6d1a45"),
                     ("fff6f2", "e2cfd2"), ("ff7ab8", "ff4a9c")),
             dress(build_fox_mask, lambda t: 0.52 + 0.20 * math.exp(-((t - 0.5) / 0.10) ** 2) + 0.05 * abs(2 * t - 1) ** 2, ("white", "lime", "coal"), roomy=True,
                   straps=(0.60,), boots=SHORT_BOOTS, sole="lime"), (64.0, 296.0)),
}

if __name__ == "__main__":
    wanted = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else list(ENEMIES)
    for enemy in wanted:
        r.sew(enemy, *ENEMIES[enemy])
