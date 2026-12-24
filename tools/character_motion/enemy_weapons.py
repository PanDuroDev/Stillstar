"""The enemies' weapons, on the same grips as the player's, so the same clips hold them.

Usage: blender --background --factory-startup --python tools/character_motion/enemy_weapons.py

Writes assets/weapons/enemies/*.glb. Design does the drawing; see weapon_designs.py for its rules.

The player carries straight, white machines with lettering and lime light. Everything here follows
other rules, so that a glance tells whose weapon it is:
- it grows: horns, wings, hooks, and shells, never rails, boxes, stripes, or letters;
- the weight is far from the hand, and there is a hole or a gap in it that shows the sky;
- it looks back: every weapon has a slit eye in its owner's light, near the hand or the head;
- the body is dark, the rim is pale, and one light belongs to the owner.
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import bmesh
import bpy
from mathutils import Matrix, Vector

import weapon_designs as designs
from weapon_designs import Design, circle, crescent, grip, mirror, smooth, sweep, trigger

OUTPUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "weapons", "enemies")
designs.COLORS.update({
    "soot": "191820", "slate": "33323f", "iron": "565a68", "bone": "e6dcc6", "stripe": "c41f2c", "visor": "ff3524",
    "marble": "e8ebf4", "crown": "dda127", "wine": "6d1220", "ruby": "ff3340",
    "blood": "b81c2e", "scarlet": "ff2f3f",
    "dusk": "2a2c52", "mauve": "a99ade", "ultra": "8f4bff",
    "blued": "47648c", "rivet": "223047", "furnace": "ff8420",
    "moss": "1f5232", "pine": "10271a", "straw": "d9c98f", "sulphur": "f2dc2c",
    "umber": "4b2a1d", "sand": "d6a873", "blaze": "ff5a1a", "coal": "ffb52e",
    "jet": "13151c", "pearl": "eef3f8", "azure": "1b5f9e", "cyan": "2fd2ff",
    "fuchsia": "c81f78", "petal": "f6e9f4", "plumb": "3b1338", "rose": "ff62b4",
})
designs.GLOW.update(("visor", "ruby", "scarlet", "ultra", "furnace", "sulphur", "blaze", "coal", "cyan", "rose"))
designs.METAL.update(("iron", "crown", "blued", "rivet"))

SWORD, GREAT, POLE, GUN = -0.012, -0.015, 0.42, 0.008


class Arms(Design):
    def turned(self, draw, angle=90.0, z=0.0):
        """Turns what draw() adds around the weapon's axis at a height, so a plate can lie across it."""
        old = set(self.mesh.verts)
        draw()
        new = [v for v in self.mesh.verts if v not in old]
        bmesh.ops.rotate(self.mesh, verts=new, cent=(0, -z, 0), matrix=Matrix.Rotation(math.radians(angle), 3, "Z"))

    def eye(self, y, z, size, half, lid, light, lean=0.0):
        """The slit eye that every enemy weapon has: an almond in a lid, along the weapon."""
        def almond(scale, thin=1.0):
            side = [(-1.0, 0.0), (-0.45, 0.42), (0.1, 0.5), (0.6, 0.3), (1.0, 0.0), (0.45, -0.28), (-0.2, -0.36)]
            c, s = math.cos(math.radians(lean)), math.sin(math.radians(lean))
            return [(y + (a * c - b * thin * s) * size * scale, z + (a * s + b * thin * c) * size * scale) for a, b in side]
        self.plate(almond(1.45, 1.35), half, lid, size * 0.16)
        self.plate(almond(1.0), half + 0.0015, light, size * 0.12)

    def shell(self, width, low, high, z, bow, thick, paint, columns=10):
        """A bowed plate across the weapon, for a shield. low and high: heights as functions of -1..1."""
        rings = []
        for i in range(columns + 1):
            t = -1 + 2 * i / columns
            x, back = t * width, z - bow * t * t
            a, b, c = low(t), high(t), min(thick * 0.45, 0.008)
            rings.append([(x, a, back + c), (x, a + c, back), (x, b - c, back), (x, b, back + c),
                          (x, b, back + thick - c), (x, b - c, back + thick), (x, a + c, back + thick), (x, a, back + thick - c)])
        self.loft(rings, paint)


def part(b, gun, forward, pivot=(0.0, 0.0)):
    """A part of its own under the weapon, turning around pivot (y, z)."""
    made = b.finish(forward)
    place = Vector((0, -pivot[1], pivot[0] + forward))
    made.data.transform(Matrix.Translation(-place))
    made.parent = gun
    made.location = place
    return gun


def rifle_frame(b, dark, rim, inlay, line):
    """The rifle's grip, trigger, and rest for the left hand, in an enemy's colors."""
    grip(b, -0.03, 0.022, -0.08, 0.034, -0.25, 0.015, dark, rim, inlay, line)
    trigger(b, 0.062, 0.0, 0.034, rim, 0.0045)
    b.box((-0.021, 0.021), (0.17, 0.36), (0.034, 0.06), dark)


def sovra_greatblade():
    """Verdict: a sceptre grown into a sword. A crown for a guard, a split head, a stone between the points."""
    b = Arms("sovra_greatblade")
    b.wrap(-0.23, 0.078, 0.0152, "wine", "crown", 8, "crown")
    b.tube([(-0.262, 0.012), (-0.252, 0.024), (-0.236, 0.024), (-0.228, 0.0155)], "crown")
    for angle in (150, 180, 210):
        b.plate(sweep((-0.25, 0.012 * (180 - angle) / 30), angle, 0.055, 0.008, 0, leaf=False), 0.007, "crown", 0.002)
    # The blade: narrow over the shoulder, then opening like a tuning fork.
    side = [(0.1, 0.036)] + smooth([(0.2, 0.052), (0.4, 0.052), (0.56, 0.062), (0.76, 0.106), (0.95, 0.166), (1.1, 0.184), (1.22, 0.152), (1.315, 0.078)], 4) \
        + smooth([(1.21, 0.088), (1.12, 0.084), (1.04, 0.06), (0.985, 0.0)], 4)
    hole = mirror(smooth([(0.66, 0.0), (0.72, 0.024), (0.8, 0.044), (0.88, 0.04), (0.925, 0.0)], 3))
    b.plate(mirror(side), 0.0125, ("marble", "marble", 0, 1), 0.022, "crown", rim=0.001, holes=[hole])
    b.plate(mirror([(0.12, 0.016), (0.56, 0.018), (0.64, 0.0)]), 0.0142, "wine", 0.003, "crown")
    for y in (0.25, 0.36, 0.47):
        b.plate([(y, 0.0), (y + 0.03, 0.009), (y + 0.06, 0.0), (y + 0.03, -0.009)], 0.0152, "ruby", 0.003)
    # Red inlays follow both horns.
    b.pair(smooth([(0.78, 0.066), (0.94, 0.128), (1.08, 0.148), (1.2, 0.126)], 4) + smooth([(1.1, 0.116), (0.96, 0.088), (0.82, 0.06)], 4), 0.0142, "wine", 0.002, "crown")
    # The stone hangs in the gap, in a thin crown of its own.
    b.gem(1.085, 0, 0.03, 0.017, "ruby", "crown", sides=4, stretch=1.7)
    # The guard: two tines a side, the outer ones longest, on a heavy band with the eye in it.
    for z, long in ((0.08, 0.1), (0.135, 0.15)):
        b.pair([(0.095, z - 0.024), (0.1 + long * 0.55, z - 0.011), (0.1 + long, z + 0.014), (0.1 + long * 0.5, z + 0.018), (0.09, z + 0.022)], 0.0155, "crown", 0.0055)
        b.pair(circle(0.1 + long + 0.004, z + 0.013, 0.013, 10), 0.012, "crown", 0.004)
    b.plate(mirror(smooth([(0.07, 0.03), (0.074, 0.09), (0.055, 0.15)], 4) + smooth([(0.075, 0.162), (0.112, 0.142), (0.116, 0.08), (0.128, 0.0)], 4)), 0.021, "crown", 0.0065)
    b.plate(mirror([(0.074, 0.03), (0.082, 0.122), (0.098, 0.122), (0.104, 0.03)]), 0.0225, "wine", 0.002)
    b.turned(lambda: b.plate(mirror([(0.07, 0.026), (0.09, 0.034), (0.14, 0.012), (0.16, 0.0)]), 0.024, "crown", 0.007))
    b.eye(0.1, 0, 0.025, 0.028, "wine", "ruby")
    return b.finish(GREAT)


def vesk_scythe():
    """Marrow Hook: a horn on a spine. The point leads each sweep, and the hook drags what it meets."""
    b = Arms("vesk_scythe")
    b.wrap(-0.23, 0.07, 0.0152, "soot", "blood", 7)
    b.plate(sweep((-0.226, 0.0), 178, 0.09, 0.02, 40, leaf=False), 0.012, "bone", 0.005)
    b.tube([(-0.236, 0.02), (-0.216, 0.02)], "blood", sides=8, flat=True)
    # The shaft is a row of vertebrae, thin enough to rest on a shoulder.
    b.tube([(0.07, 0.0145), (0.3, 0.0125), (1.06, 0.0125)], "soot", sides=8, flat=True)
    for i in range(11):
        y = 0.1 + i * 0.082
        b.plate([(y, 0.017), (y + 0.05, 0.02), (y + 0.062, 0.012), (y + 0.06, -0.016), (y + 0.078, -0.034 - 0.0012 * i), (y + 0.034, -0.026), (y, -0.016)], 0.0165, "slate" if i % 2 else "soot", 0.005, "iron")
    for y in (0.2, 0.62):
        b.tube([(y, 0.0205), (y + 0.02, 0.0215), (y + 0.034, 0.0205)], "blood", sides=8, flat=True)
    # The blade: a great horn that bends back towards the hand, thin along its inner side.
    path = smooth([(1.1, -0.02), (1.165, 0.14), (1.165, 0.3), (1.1, 0.45), (0.98, 0.56), (0.84, 0.62)], 4)
    def horn(low, high, start=0, stop=None):
        """A band along the horn, between two shares of its half width; the inner side is negative."""
        outer, inner, last = [], [], len(path) - 1
        for i in range(start, (stop or last) + 1):
            t, (y, z) = i / last, path[i]
            (ay, az), (by, bz) = path[max(i - 1, 0)], path[min(i + 1, last)]
            size = math.hypot(by - ay, bz - az)
            out, half = ((bz - az) / size, -(by - ay) / size), 0.082 * (1 - t) ** 0.62
            outer.append((y + out[0] * half * high, z + out[1] * half * high))
            if i < last:
                inner.append((y + out[0] * half * low, z + out[1] * half * low))
        return outer + inner[::-1]
    b.plate(horn(-1, 1), 0.0115, "bone", 0.022, "marble", rim=0.0009)
    b.plate(horn(0.12, 0.92, 2, 17), 0.0145, "soot", 0.005, "blood")
    b.plate(horn(-0.42, -0.26, 2, 17), 0.0128, "scarlet", 0.0012)
    # Teeth on the back of the horn.
    for i, long in ((5, 0.085), (9, 0.075), (13, 0.055)):
        (ay, az), (by, bz) = path[i], path[i + 1]
        way, half = math.atan2(bz - az, by - ay), 0.07 * (1 - i / 20) ** 0.62
        b.plate(sweep((ay + math.sin(way) * half, az - math.cos(way) * half), math.degrees(way) - 60, long, 0.026, 50, leaf=False), 0.0095, "bone", 0.004)
    # A jaw closes the joint; behind it two short horns.
    b.plate([(1.0, -0.028), (1.0, 0.03), (1.05, 0.06), (1.13, 0.085), (1.2, 0.06), (1.22, 0.0), (1.19, -0.06), (1.1, -0.066)], 0.027, "soot", 0.009, "blood")
    b.plate(sweep((1.15, -0.05), -78, 0.2, 0.034, 70, leaf=False), 0.016, "bone", 0.006)
    b.plate(sweep((1.07, -0.045), -112, 0.11, 0.022, 70, leaf=False), 0.013, "bone", 0.005)
    b.eye(1.115, 0.012, 0.04, 0.0305, "bone", "scarlet", 24)
    return b.finish(GREAT)


def noct_blades():
    """Hush: one of a pair. A talon that breathes through three slots."""
    b = Arms("noct_blades")
    b.wrap(-0.06, 0.06, 0.0142, "dusk", "soot", 7)
    b.plate(circle(-0.09, 0.004, 0.031, 18), 0.0075, "iron", 0.003, "mauve", holes=[circle(-0.09, 0.004, 0.019, 18)])
    # A narrow blade leans forward and curls back at the end into a talon, with holes right through it.
    edge = smooth([(0.07, 0.026), (0.18, 0.05), (0.3, 0.092), (0.41, 0.118), (0.5, 0.11), (0.565, 0.062), (0.575, -0.006), (0.545, -0.06)], 5)
    spine = smooth([(0.52, -0.012), (0.49, 0.034), (0.435, 0.05), (0.34, 0.03), (0.22, -0.012), (0.07, -0.026)], 5)
    slots = [[(y, z), (y + 0.05, z + 0.024), (y + 0.063, z + 0.006), (y + 0.013, z - 0.018)] for y, z in ((0.19, 0.022), (0.265, 0.049), (0.34, 0.075))]
    b.plate(edge + spine, 0.0075, ("dusk", "slate", 0.1, 0.5), 0.012, "mauve", rim=0.0007, holes=slots)
    for y, z in ((0.19, 0.022), (0.265, 0.049), (0.34, 0.075)):
        b.plate([(y - 0.008, z + 0.001), (y + 0.052, z + 0.031), (y + 0.071, z + 0.005), (y + 0.011, z - 0.025)], 0.0088, "ultra", 0.0022,
                holes=[[(y + 0.003, z - 0.002), (y + 0.048, z + 0.02), (y + 0.059, z + 0.006), (y + 0.014, z - 0.0145)]])
    for y, z, long in ((0.3, 0.012, 0.075), (0.225, -0.012, 0.062), (0.15, -0.022, 0.05)):
        b.plate(sweep((y, z), 222, long, 0.018, -34, leaf=False), 0.0055, "iron", 0.003, "mauve")
    # The guard is a filter: a round can on each side with a lit rim.
    b.plate([(0.05, -0.03), (0.054, 0.03), (0.075, 0.048), (0.115, 0.036), (0.13, 0.0), (0.115, -0.04), (0.075, -0.044)], 0.0135, "soot", 0.005, "iron")
    b.plate(sweep((0.062, 0.03), 78, 0.12, 0.018, 112, leaf=False), 0.01, "iron", 0.004, "mauve")
    b.turned(lambda: b.tube([(0.066, 0.012), (0.075, 0.02), (0.105, 0.02), (0.112, 0.013)], "iron", x=0.0, sides=10, flat=True), 0)
    b.eye(0.092, 0.0, 0.021, 0.0225, "iron", "ultra", 10)
    return b.finish(SWORD)


def rook_mace():
    """Knell: a gate key turned into a mace; four wings of steel round a furnace."""
    b = Arms("rook_mace")
    b.wrap(-0.06, 0.06, 0.0142, "rivet", "iron", 6)
    b.tube([(-0.104, 0.012), (-0.092, 0.024), (-0.074, 0.024), (-0.06, 0.0145)], "blued", sides=8, flat=True)
    b.tube([(0.058, 0.022), (0.074, 0.03), (0.09, 0.022)], "blued", sides=8, flat=True)
    b.tube([(0.085, 0.0145), (0.36, 0.0165)], "rivet", sides=8, flat=True)
    for y in (0.16, 0.25):
        b.tube([(y, 0.0185), (y + 0.008, 0.021), (y + 0.02, 0.0185)], "iron", sides=8, flat=True)
    b.tube([(0.33, 0.02), (0.36, 0.036), (0.38, 0.03), (0.6, 0.03), (0.62, 0.036), (0.645, 0.02)], "rivet", sides=8, flat=True)
    b.tube([(0.4, 0.034), (0.58, 0.034)], "furnace", sides=8, flat=True)
    flange = [(0.35, 0.028), (0.36, 0.1), (0.425, 0.15), (0.5, 0.142), (0.565, 0.164), (0.61, 0.11), (0.625, 0.03), (0.585, 0.03), (0.565, 0.082), (0.5, 0.082), (0.43, 0.078), (0.4, 0.03)]
    for angle in (0, 90, 180, 270):
        b.turned(lambda: b.plate(flange, 0.013, "blued", 0.0055, "iron"), angle)
        b.turned(lambda: b.plate([(0.41, 0.108), (0.5, 0.126), (0.57, 0.116), (0.5, 0.1)], 0.0142, "furnace", 0.0012), angle)
    b.tube([(0.63, 0.03), (0.66, 0.026), (0.72, 0.0015)], "blued", sides=4, flat=True)
    b.eye(0.105, 0.0, 0.024, 0.0205, "iron", "furnace")
    return b.finish(SWORD)


def rook_shield():
    """Bulwark: a gate for the left fist, with the same lit slit as the helm, horned above and pointed below."""
    b = Arms("rook_shield")
    b.tube([(-0.06, 0.0142), (0.06, 0.0142)], "rivet")
    for y in (-0.085, 0.085):
        b.plate([(y - 0.012, -0.012), (y + 0.012, -0.012), (y + 0.016, 0.082), (y - 0.016, 0.082)], 0.016, "iron", 0.004)
    # Two bowed plates leave the slit open; the light sits behind it.
    foot = lambda t: -0.55 + 0.24 * abs(t) ** 1.5
    brow = lambda t: 0.42 + 0.11 * t * t
    b.shell(0.3, foot, lambda t: 0.2 + 0.03 * t * t, 0.076, 0.07, 0.024, "blued")
    b.shell(0.3, lambda t: 0.262 + 0.03 * t * t, brow, 0.076, 0.07, 0.024, "blued")
    b.shell(0.28, lambda t: 0.19 + 0.03 * t * t, lambda t: 0.272 + 0.03 * t * t, 0.072, 0.061, 0.012, "furnace")
    # A dark band under the slit and at both ends, as on the helm.
    b.shell(0.318, lambda t: foot(t) - 0.018, lambda t: foot(t) + 0.05, 0.07, 0.074, 0.04, "rivet")
    b.shell(0.318, lambda t: brow(t) - 0.05, lambda t: brow(t) + 0.018, 0.07, 0.074, 0.04, "rivet")
    b.shell(0.3, lambda t: -0.03 - 0.1 * (1 - abs(t)), lambda t: 0.12 - 0.1 * (1 - abs(t)), 0.079, 0.07, 0.028, "rivet")
    b.shell(0.27, lambda t: 0.03 - 0.1 * (1 - abs(t)), lambda t: 0.055 - 0.1 * (1 - abs(t)), 0.082, 0.062, 0.028, "furnace")
    for side in (1, -1):
        for low, high in ((-0.33, 0.215), (0.292, 0.51)):
            b.box((side * 0.3 - 0.02, side * 0.3 + 0.02), (low, high), (0.0, 0.046), "rivet", cut=0.007)
        for y in (-0.24, 0.37):
            b.box((side * 0.2 - 0.02, side * 0.2 + 0.02), (y - 0.02, y + 0.02), (0.06, 0.081), "iron", cut=0.006)
        # Horns above the corners.
        b.turned(lambda: b.plate([(p, 0.03 + side * q) for p, q in sweep((0.49, 0.285), 28, 0.2, 0.034, -58, leaf=False)], 0.013, "iron", 0.006), 90, 0.03)
    b.plate([(-0.5, 0.09), (0.196, 0.09), (0.19, 0.122), (0.0, 0.142), (-0.3, 0.132), (-0.52, 0.108)], 0.024, "iron", 0.008)
    b.plate([(0.264, 0.09), (0.47, 0.09), (0.455, 0.115), (0.36, 0.13), (0.264, 0.122)], 0.024, "iron", 0.008)
    # A spike at the foot, so that the gate can be planted.
    b.turned(lambda: b.plate([(p, 0.08 + q) for p, q in mirror([(-0.68, 0.0), (-0.54, 0.05), (-0.42, 0.036), (-0.36, 0.0)])], 0.014, "iron", 0.006), 90, 0.08)
    return b.finish(SWORD)


def thorn_crossbow():
    """Quillwing: a crossbow whose bow is a pair of wings, wide where every other gun is long."""
    b = Arms("thorn_crossbow")
    rifle_frame(b, "pine", "moss", "soot", "straw")
    z = 0.075
    # The stock is a bird's body: beak ahead, tail to the shoulder.
    b.plate(smooth([(-0.1, 0.036), (0.0, 0.031), (0.16, 0.033), (0.34, 0.042), (0.46, 0.052), (0.56, 0.04)], 4)
            + [(0.6, 0.062)] + smooth([(0.52, 0.082), (0.4, 0.083), (0.2, 0.082), (0.02, 0.092), (-0.11, 0.088)], 4), 0.0215, "pine", 0.007, "moss")
    b.plate([(-0.09, 0.05)] + smooth([(-0.16, 0.048), (-0.22, 0.02), (-0.262, -0.022)], 4) + smooth([(-0.286, -0.024), (-0.274, 0.036), (-0.286, 0.096)], 4) + smooth([(-0.22, 0.1), (-0.15, 0.09), (-0.09, 0.088)], 4), 0.0165, "moss", 0.0055, "straw")
    for y, long in ((-0.13, 0.12), (-0.17, 0.095), (-0.205, 0.07)):
        b.plate(sweep((y, 0.05), 214, long, 0.014, 22), 0.0125 - (y + 0.13) * -0.03, "pine", 0.003, "straw")
    # Wings: four feathers a side that fan back from a bent arm.
    for side in (1, -1):
        def limb():
            b.plate([(p, q * side) for p, q in smooth([(0.44, 0.0), (0.5, 0.12), (0.505, 0.26), (0.45, 0.4)], 5) + smooth([(0.44, 0.27), (0.44, 0.13), (0.38, 0.0)], 5)], 0.013, "moss", 0.005, "straw")
            for start, out, angle, long, wide in ((0.45, 0.375, 118, 0.2, 0.021), (0.455, 0.3, 134, 0.215, 0.022), (0.45, 0.22, 148, 0.2, 0.021), (0.435, 0.145, 160, 0.165, 0.018)):
                shape = sweep((start, out), angle, long, wide, 26)
                b.plate([(p, q * side) for p, q in shape], 0.006, "moss", 0.0028, "straw")
                heading = math.radians(angle + 14)
                tip = sweep((start + math.cos(heading) * long * 0.5, out + math.sin(heading) * long * 0.5), angle + 13, long * 0.42, wide * 0.55, 13)
                b.plate([(p, q * side) for p, q in tip], 0.0068, "sulphur", 0.0015)
        # Raised like wings with hanging feathers, so that they still show when the bow points at you.
        def drooped():
            old = set(b.mesh.verts)
            limb()
            bmesh.ops.rotate(b.mesh, verts=[v for v in b.mesh.verts if v not in old], cent=(0, 0, 0.45), matrix=Matrix.Rotation(math.radians(-34), 3, "Y"))
        b.turned(drooped, 90 - 24 * side, z)
    b.plate([(0.37, 0.05), (0.37, 0.1), (0.44, 0.112), (0.51, 0.094), (0.52, 0.056)], 0.028, "pine", 0.008, "straw")
    b.eye(0.445, 0.081, 0.026, 0.0305, "straw", "sulphur", 4)
    # The string, drawn back to the lock.
    for side in (1, -1):
        b.turned(lambda: b.plate([(0.452, side * 0.396), (0.446, side * 0.398), (0.108, side * 0.006), (0.114, side * 0.004)], 0.0016, "straw", 0.0004), 90 - 24 * side, z)
    b.plate([(0.08, 0.086), (0.08, 0.112), (0.1, 0.118), (0.125, 0.1), (0.128, 0.086)], 0.0125, "iron", 0.004)
    # A crest on the back of the neck serves as the sight.
    for y, long in ((0.05, 0.075), (0.02, 0.065), (-0.01, 0.055)):
        b.plate(sweep((y, 0.086), 122, long, 0.01, 30), 0.006, "moss", 0.0022, "straw")
    gun = b.finish(GUN)
    b = Arms("magazine_thorn_crossbow")
    b.box(*designs.RIFLE_MAG[:3], "pine", slant=0.18)
    b.box(*designs.RIFLE_FLOOR, "straw", cut=0.002)
    b.box(*designs.RIFLE_SLOT, "sulphur", slant=0.18, cut=0.0005)
    part(b, gun, GUN)
    b = Arms("bolt_thorn_crossbow")
    b.tube([(0.115, 0.0045), (0.58, 0.0045)], "bone", z=0.095, sides=6, flat=True)
    b.plate([(0.56, 0.095), (0.585, 0.112), (0.6, 0.105), (0.67, 0.095), (0.6, 0.085), (0.585, 0.078)], 0.005, "sulphur", 0.003)
    for angle in (45, 135, 225, 315):
        b.turned(lambda: b.plate([(0.13, 0.099), (0.12, 0.113), (0.17, 0.113), (0.2, 0.099)], 0.0012, "sulphur", 0.0004), angle, 0.095)
    return part(b, gun, GUN)


def cinder_launcher():
    """Kiln: a short fat pot with a jaw, a turning drum of lit charges, and a fuel flask."""
    b = Arms("cinder_launcher")
    rifle_frame(b, "soot", "iron", "umber", "coal")
    z = 0.094
    b.plate([(-0.11, 0.036), (0.17, 0.031), (0.19, 0.05), (0.17, 0.066), (-0.11, 0.074)], 0.0225, "umber", 0.006, "iron")
    b.tube([(-0.1, 0.03), (-0.085, 0.05), (0.03, 0.05), (0.04, 0.03)], "umber", z=z, sides=12, flat=True)
    # The barrel swells, narrows, and opens into a bell.
    b.tube([(0.15, 0.03), (0.165, 0.052), (0.24, 0.056), (0.34, 0.05), (0.4, 0.046), (0.45, 0.054), (0.52, 0.08), (0.535, 0.082), (0.53, 0.066), (0.5, 0.05)], "umber", z=z, sides=14, flat=True)
    for y, r in ((0.2, 0.0565), (0.27, 0.0565), (0.37, 0.0505)):
        b.tube([(y, r), (y + 0.006, r + 0.006), (y + 0.018, r + 0.006), (y + 0.024, r)], "iron", z=z, sides=14, flat=True)
    b.tube([(0.5, 0.049), (0.522, 0.062)], "blaze", z=z, sides=14, flat=True)
    b.tube([(0.521, 0.034), (0.525, 0.032)], "coal", z=z, sides=12, flat=True)
    # Six teeth round the mouth, bent outwards like a flame.
    for i in range(6):
        def tooth():
            b.plate(sweep((0.5, z + 0.066), 38, 0.13 if i % 2 == 0 else 0.1, 0.021, -34, leaf=False), 0.011, "sand" if i % 2 == 0 else "iron", 0.005)
        b.turned(tooth, i * 60, z)
    # Slots that glow along the swell.
    for i in range(6):
        b.turned(lambda: b.plate([(0.236, z + 0.05), (0.262, z + 0.05), (0.258, z + 0.0585), (0.24, z + 0.0585)], 0.012, "blaze", 0.0012), i * 60 + 30, z)
    # A cage holds the drum from above.
    b.plate([(-0.02, 0.136), (0.02, 0.165), (0.17, 0.165), (0.21, 0.142), (0.17, 0.152), (0.03, 0.152)], 0.012, "iron", 0.004)
    b.plate(sweep((0.06, 0.158), 158, 0.11, 0.013, 24, leaf=False), 0.009, "sand", 0.0035)
    b.eye(-0.035, 0.098, 0.026, 0.052, "sand", "coal", 8)
    # The stock is a fuel tank behind a pad.
    b.tube([(-0.255, 0.02), (-0.245, 0.04), (-0.135, 0.04), (-0.12, 0.022), (-0.095, 0.022)], "sand", z=0.062, sides=12, flat=True)
    for y in (-0.225, -0.165):
        b.tube([(y, 0.0405), (y + 0.004, 0.043), (y + 0.014, 0.043), (y + 0.018, 0.0405)], "blaze" if y > -0.2 else "iron", z=0.062, sides=12, flat=True)
    b.plate([(-0.252, 0.104), (-0.284, 0.098), (-0.272, 0.036), (-0.286, -0.024), (-0.262, -0.026), (-0.246, 0.03)], 0.0185, "umber", 0.006, "iron")
    gun = b.finish(GUN)
    b = Arms("magazine_cinder_launcher")
    b.box(*designs.RIFLE_MAG[:3], "umber", slant=0.18)
    b.box(*designs.RIFLE_FLOOR, "iron", cut=0.002)
    b.box(*designs.RIFLE_SLOT, "coal", slant=0.18, cut=0.0005)
    part(b, gun, GUN)
    b = Arms("drum_cinder_launcher")
    b.tube([(0.042, 0.05), (0.05, 0.06), (0.14, 0.06), (0.148, 0.05)], "iron", z=z, sides=12, flat=True)
    for i in range(6):
        b.turned(lambda: b.tube([(0.056, 0.0165), (0.062, 0.02), (0.128, 0.02), (0.134, 0.0165)], "umber", z=z + 0.0475, sides=8, flat=True), i * 60, z)
        b.turned(lambda: b.plate([(0.078, z + 0.056), (0.112, z + 0.056), (0.108, z + 0.0695), (0.082, z + 0.0695)], 0.008, "coal", 0.002), i * 60, z)
    return part(b, gun, GUN, (0.095, z))


def mirage_ring():
    """Half Moon: a broken ring, one half black and one half white, slipped along the crack. Cuts and flies."""
    b = Arms("mirage_ring")
    R = 0.25
    b.wrap(-0.06, 0.06, 0.0142, "azure", "jet", 5)
    for y, paint in ((0.066, "pearl"), (-0.066, "jet")):
        b.tube([(y - 0.01, 0.0142), (y - 0.004, 0.019), (y + 0.004, 0.019), (y + 0.01, 0.0142)], "cyan" if y > 0 else "azure", sides=8, flat=True)
    # Each half is a ring segment that thins to a point past the crack.
    def half(sign, slip, body, rim, line):
        outer, inner = [], []
        for i in range(21):
            t = i / 20
            a = math.radians(180 - sign * (15 + 195 * t))
            wide = 0.026 + 0.068 * math.sin(math.pi * min(1.0, t * 0.92 + 0.08)) ** 0.8
            wide = wide * (1 if t < 0.72 else max(0.0, (1 - t) / 0.28) ** 0.75)
            mid = R + slip * t
            outer.append((math.sin(a) * (mid + wide * 0.62), mid + math.cos(a) * (mid + wide * 0.62) - (mid - R)))
            if i < 20:
                inner.append((math.sin(a) * (mid - wide * 0.38), mid + math.cos(a) * (mid - wide * 0.38) - (mid - R)))
        b.plate(outer + inner[::-1], 0.0085, body, 0.013, rim, rim=0.0007)
        track = []
        for i in range(2, 15):
            a = math.radians(180 - sign * (15 + 195 * i / 20))
            track.append((math.sin(a), math.cos(a)))
        b.plate([(p * (R + 0.002), R + q * (R + 0.002)) for p, q in track] + [(p * (R - 0.0045), R + q * (R - 0.0045)) for p, q in reversed(track)], 0.0098, line, 0.001)
    half(1, 0.026, "pearl", "azure", "cyan")
    half(-1, -0.026, "jet", "pearl", "cyan")
    # Two barbs on each half, all pointing the way it turns.
    for angle, paint, edge in ((62, "pearl", "azure"), (118, "pearl", "azure"), (242, "jet", "pearl"), (298, "jet", "pearl")):
        a = math.radians(180 - angle)
        at = (math.sin(a) * (R + 0.03), R + math.cos(a) * (R + 0.03))
        b.plate(sweep(at, math.degrees(math.atan2(math.cos(a), math.sin(a))) - 42, 0.1, 0.03, -38, leaf=False), 0.006, paint, 0.0035, edge)
    b.eye(0.155, 0.062, 0.022, 0.0125, "jet", "cyan", 52)
    b.eye(-0.155, 0.062, 0.022, 0.0125, "pearl", "cyan", -52)
    return b.finish(SWORD)


def wisp_fan():
    """Ninetail: one of a pair. Nine blades that spread like tails from the hand."""
    b = Arms("wisp_fan")
    b.wrap(-0.06, 0.06, 0.0142, "plumb", "fuchsia", 5, "petal")
    b.plate(circle(-0.078, 0, 0.018, 12), 0.009, "petal", 0.004, "fuchsia")
    b.pair(sweep((-0.086, 0.004), 150, 0.05, 0.009, 50), 0.004, "rose", 0.0015)
    for i in range(9):
        t = (i - 4) / 4
        angle = t * 64 + 6
        long = 0.37 + 0.055 * math.cos(math.radians(t * 90)) + (0.03 if i % 2 == 0 else 0.0)
        way = math.radians(angle)
        base = (0.074 + math.cos(way) * 0.05, math.sin(way) * 0.05)
        x = 0.003 * (1 if i % 2 else -1)
        bend = 14 * (1 if t >= 0 else -1)
        b.plate(sweep(base, angle - bend * 0.4, long, 0.052, bend), 0.0042, "petal" if i % 2 == 0 else "fuchsia", 0.004, "fuchsia" if i % 2 == 0 else "petal", rim=0.0007, x=x)
        out = (base[0] + math.cos(way) * long * 0.62, base[1] + math.sin(way) * long * 0.62)
        b.plate(sweep(out, angle, long * 0.3, 0.021, bend * 0.5), 0.0052, "rose" if i % 2 == 0 else "plumb", 0.002, x=x)
    # A brow over the hand: a fox's face with two ears.
    b.plate(crescent(0.074, 0, 0.115, 0.03, -86, 188), 0.0085, "plumb", 0.0035, "fuchsia")
    b.plate(smooth([(0.056, -0.05), (0.05, 0.0), (0.056, 0.05)], 4) + [(0.12, 0.062), (0.1, 0.022), (0.128, 0.0), (0.1, -0.022), (0.12, -0.062)], 0.0125, "petal", 0.005, "fuchsia")
    for side in (1, -1):
        b.eye(0.083, 0.024 * side, 0.0125, 0.0135, "plumb", "rose", 58 * side)
    return b.finish(SWORD)


# The troopers' arms: white shells over a dark body, with the red slit of their visor. Twenty may
# be on screen at once, so each stays under 1,500 triangles.
def trooper_blade():
    """Fang: a broad dark blade with a bite taken out of it, under a white shell."""
    b = Arms("trooper_blade")
    b.tube([(-0.06, 0.0142), (0.06, 0.0142)], "soot", sides=10)
    b.plate(sweep((-0.058, 0.0), 168, 0.07, 0.019, 60, leaf=False, steps=5), 0.012, "shell", 0.005)
    edge = smooth([(0.08, 0.024), (0.2, 0.034), (0.36, 0.07), (0.54, 0.1), (0.66, 0.094), (0.8, 0.03)], 3)
    b.plate(edge + [(0.7, -0.012), (0.64, -0.03), (0.6, 0.012), (0.52, 0.004), (0.5, -0.034), (0.08, -0.024)], 0.0085, "slate", 0.018, "shell", rim=0.0008)
    b.plate([(0.1, -0.034), (0.1, 0.002), (0.3, 0.008), (0.46, -0.002), (0.5, -0.04), (0.3, -0.03)], 0.0125, "shell", 0.004)
    b.plate([(0.16, -0.02), (0.18, -0.008), (0.42, -0.008), (0.45, -0.022)], 0.0135, "visor", 0.001)
    b.plate(sweep((0.075, 0.018), 74, 0.12, 0.022, 74, leaf=False, steps=6), 0.0125, "stripe", 0.005)
    b.plate([(0.052, -0.03), (0.052, 0.032), (0.09, 0.042), (0.13, 0.02), (0.14, -0.022), (0.09, -0.04)], 0.0165, "soot", 0.005, "iron")
    b.eye(0.09, 0.0, 0.022, 0.0175, "shell", "visor", 6)
    return b.finish(SWORD)


def trooper_glaive():
    """Bill: a hooked blade on a long shaft, for the trooper who holds the line."""
    b = Arms("trooper_glaive")
    b.tube([(-0.6, 0.0135), (0.92, 0.0135)], "soot", sides=10)
    b.tube([(-0.7, 0.002), (-0.64, 0.02), (-0.59, 0.0165)], "shell", sides=6, flat=True)
    for y in (-0.5, 0.78):
        b.tube([(y, 0.0138), (y + 0.006, 0.018), (y + 0.022, 0.018), (y + 0.028, 0.0138)], "stripe", sides=8, flat=True)
    b.tube([(0.64, 0.0165), (0.77, 0.0165)], "shell", sides=8, flat=True)
    edge = smooth([(0.98, 0.022), (1.04, 0.07), (1.16, 0.115), (1.29, 0.088), (1.4, 0.0)], 4)
    b.plate(edge + smooth([(1.29, -0.002), (1.2, -0.016)], 3) + [(1.17, -0.056), (1.12, -0.018), (0.98, -0.022)], 0.009, "slate", 0.017, "shell", rim=0.0008)
    b.plate([(1.06, 0.014), (1.1, 0.042), (1.2, 0.052), (1.28, 0.034), (1.2, 0.03), (1.1, 0.014)], 0.0102, "visor", 0.0012)
    b.plate(sweep((1.03, -0.012), -58, 0.27, 0.042, -88, leaf=False, steps=7), 0.0095, "shell", 0.006, "iron")
    b.plate(sweep((0.95, 0.014), 60, 0.13, 0.022, 70, leaf=False, steps=6), 0.0105, "stripe", 0.004)
    b.plate([(0.88, -0.02), (0.88, 0.02), (0.96, 0.036), (1.04, 0.022), (1.08, 0.0), (1.04, -0.026), (0.96, -0.034)], 0.0195, "soot", 0.006, "iron")
    b.eye(0.975, 0.0, 0.026, 0.0205, "shell", "visor", 0)
    return b.finish(POLE)


def trooper_rifle():
    """Rasp: a gun like a wasp, a humped shell on a dark belly and two mandibles at the mouth."""
    b = Arms("trooper_rifle")
    # The rifle's grip and rest at their exact sizes, without the player's inlays.
    def at(y, z):
        return (y - 0.25 * (0.034 - z), z)
    b.plate([at(0.022, 0.034), at(-0.03, 0.034), at(-0.03, -0.08), at(0.022, -0.08)], 0.015, "soot", 0.0035, "iron")
    b.plate([(0.022, 0.034), (0.0225, 0.0), (0.054, 0.002), (0.066, 0.034)], 0.0045, "iron", 0.0012, holes=[[(0.0265, 0.032), (0.027, 0.0045), (0.052, 0.006), (0.061, 0.032)]])
    b.box((-0.021, 0.021), (0.17, 0.36), (0.034, 0.06), "soot")
    b.plate(smooth([(-0.1, 0.04), (0.02, 0.031), (0.16, 0.032), (0.3, 0.036), (0.42, 0.054)], 2) + [(0.43, 0.086), (0.2, 0.1), (-0.11, 0.092)], 0.0205, "soot", 0.006, "iron")
    b.plate([(-0.115, 0.066), (0.0, 0.056), (0.1, 0.064), (0.3, 0.062), (0.4, 0.074)] + smooth([(0.37, 0.1), (0.24, 0.124), (0.1, 0.148), (-0.02, 0.136), (-0.115, 0.096)], 3), 0.0235, "shell", 0.008)
    b.plate([(0.08, 0.079), (0.1, 0.092), (0.29, 0.084), (0.31, 0.076), (0.28, 0.072), (0.1, 0.072)], 0.0246, "visor", 0.0015)
    b.eye(0.02, 0.088, 0.03, 0.0255, "soot", "visor", 6)
    for i in range(3):
        b.plate(sweep((0.16 - i * 0.07, 0.126 + min(i, 1) * 0.008), 138, 0.09 - i * 0.014, 0.022, 26, leaf=False, steps=5), 0.0135, "stripe" if i == 0 else "soot", 0.005)
    b.tube([(0.38, 0.0165), (0.4, 0.02), (0.56, 0.0145), (0.6, 0.0145)], "soot", z=0.073, sides=8, flat=True)
    b.tube([(0.45, 0.0185), (0.456, 0.0235), (0.476, 0.0235), (0.482, 0.0185)], "stripe", z=0.073, sides=8, flat=True)
    for side in (1, -1):
        b.plate([(p, 0.073 + side * q) for p, q in sweep((0.52, 0.012), 52, 0.17, 0.023, -84, leaf=False, steps=7)], 0.0105, "shell", 0.0045)
    b.tube([(0.599, 0.009), (0.603, 0.009)], "visor", z=0.073, sides=6, flat=True)
    # The stock is a curved tail with an open middle.
    b.plate([(-0.09, 0.044)] + smooth([(-0.16, 0.034), (-0.215, 0.0), (-0.25, -0.05)], 2) + smooth([(-0.284, -0.034), (-0.274, 0.03), (-0.284, 0.09)], 2) + [(-0.2, 0.104), (-0.09, 0.094)], 0.0165, "shell", 0.006,
            holes=[[(-0.155, 0.07), (-0.24, 0.074), (-0.242, 0.016), (-0.2, 0.046)]])
    gun = b.finish(GUN)
    b = Arms("magazine_trooper_rifle")
    b.box(*designs.RIFLE_MAG[:3], "soot", slant=0.18)
    b.box(*designs.RIFLE_FLOOR, "stripe", cut=0.002)
    return part(b, gun, GUN)


ALL = (sovra_greatblade, vesk_scythe, noct_blades, rook_mace, rook_shield, thorn_crossbow, cinder_launcher,
       mirage_ring, wisp_fan, trooper_rifle, trooper_blade, trooper_glaive)


def main():
    os.makedirs(OUTPUT, exist_ok=True)
    wanted = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for make in ALL:
        if wanted and make.__name__ not in wanted:
            continue
        made = make()
        parts = (made, *made.children)
        bpy.ops.object.select_all(action="DESELECT")
        for piece in parts:
            piece.select_set(True)
        bpy.ops.export_scene.gltf(filepath=os.path.join(OUTPUT, made.name + ".glb"), use_selection=True, export_animations=False)
        print("Enemy weapon %s: %d triangles" % (made.name, sum(len(f.vertices) - 2 for p in parts for f in p.data.polygons)))
        for piece in reversed(parts):
            bpy.data.objects.remove(piece)


if __name__ == "__main__":
    main()
