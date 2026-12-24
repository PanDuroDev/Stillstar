"""The trooper: the common soldier of the enemies, made to stand in the scene many times.

Usage: blender --background --factory-startup --python tools/characters/restyle_trooper.py
Then run tools/build_trooper.gd.

White plates over a dark pressure suit, a closed helmet with one burning slit, a thruster pack.
Nobody can be seen inside, so there is no face and no hair, and nothing swings: two surfaces,
no springs, no cloth.
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import restyle_enemies as e  # noqa: E402
from mathutils import Vector  # noqa: E402

r, o = e.r, e.o
CHEST = {"J_Bip_C_UpperChest": 1.0}
COLORS = e.palette(("f1f2f6", "bfc4d0"), ("2b2d38", "181a22"), ("4a4e5e", "2f323f"), ("d8243c", "a5122b"), ("d8243c", "a5122b"), ("33353f", "22242c"),
                   ("f1f2f6", "bfc4d0"), ("ff4a3a", "ff2a2a"))


class Dome:
    """The helmet: an egg around the head."""

    middle = Vector((0, 0.012, 1.468))

    def __init__(self, points):
        sizes = Vector((0.108, 0.122, 0.126))
        reach = [Vector(((p.x - self.middle.x) / sizes.x, (p.y - self.middle.y) / sizes.y, (p.z - self.middle.z) / sizes.z)).length
                 for p in points if p.z > 1.40]
        self.sizes = sizes * (max(reach) * 1.02)
        print("HELMET", [round(s, 3) for s in self.sizes])

    def on(self, angle, lift, out=0.0):
        """angle around from the front, lift above the level of the middle, both in degrees."""
        level, way = math.cos(math.radians(lift)), o.around(angle)
        up = math.sin(math.radians(lift))
        # The jaw stays wide, and comes forward a little at the front.
        full = 1.0 + (0.16 * o.ease(0.0, -45.0, lift) if lift < 0 else 0.0)
        jaw = 0.012 * o.ease(-5.0, -35.0, lift) * max(math.cos(math.radians(angle)), 0.0) ** 4 if lift < -5 else 0.0
        spot = Vector((way.x * level * full * self.sizes.x, way.y * level * full * self.sizes.y, up * self.sizes.z))
        return self.middle + spot + spot.normalized() * out + way * jaw

    def at(self, angle, z, out=0.0):
        return self.on(angle, math.degrees(math.asin(max(min((z - self.middle.z) / self.sizes.z, 1.0), -1.0))), out)

    def patch(self, name, half, lifts, paint, out, columns=17, **cloth):
        rows = [[self.on(o.mix(-w, w, c / (columns - 1)), lift, out) for c in range(columns)] for lift, w in zip(lifts, half)]
        points, faces, paints = o.grid(rows, False, paint)
        o.add_piece(name, points, o.outwards(points, faces, lambda p: self.middle), paints, e.HEAD, **cloth)


def build_helmet(points):
    dome = Dome(points)
    lifts = [-52, -47, -34, -20, -6, 8, 22, 36, 50, 64, 78, 89]
    rows = [[dome.on(c * 10, lift) for c in range(36)] for lift in lifts]

    def paint(row, column):
        if row == 0:
            return "black"
        return "lime" if row >= 6 and column in (0, 35) else "bone"

    points, faces, paints = o.grid(rows, True, paint)
    o.add_piece("Helmet", points, o.outwards(points, faces, lambda p: dome.middle), paints, e.HEAD, sharp=60)
    # A dark visor, narrow at the jaw, and the slit in it.
    dome.patch("Visor", (18, 26, 40, 58, 66, 62), (-44, -32, -18, -8, 6, 17), "black", 0.005, thickness=0.004, rim="coal")
    dome.patch("Brow", (64, 68, 62), (17, 21, 26), "bone", 0.012, thickness=0.006, rim="coal")
    dome.patch("Slit", (52, 56, 52), (0.5, 3.5, 6.5), "glow", 0.0115)
    for k in range(3):
        dome.patch("Vent", (11 - 2 * k,) * 2, (-20 - 7 * k, -17.5 - 7 * k), "lime" if k == 0 else "coal", 0.0115, columns=5)
    for side in (-1, 1):
        for k, (radius, depth, color) in enumerate(((0.030, 0.016, "coal"), (0.019, 0.022, "lime"))):
            place = dome.at(side * 88, 1.458, -0.004)
            rings = [[place + Vector((side * far, math.cos(t) * wide, math.sin(t) * wide)) for t in (math.tau * c / 10 for c in range(10))]
                     for far, wide in ((0.0, radius), (depth, radius), (depth, 0.001))]
            points, faces, paints = o.grid(rings, True, color)
            o.add_piece("Ear%d" % k, points, o.outwards(points, faces, lambda p: place), paints, e.HEAD, sharp=40)
    base = dome.at(100, 1.480, 0.004)
    e.spike("Antenna", [(base, 0.006), (base + Vector((0.006, 0.014, 0.060)), 0.004), (base + Vector((0.008, 0.022, 0.110)), 0.0012)], lambda _r, _c: "coal", flat=1.0)


def build_ring(tops):
    """The collar that the helmet locks into."""
    rows = [[Vector((o.around(a).x * wide, 0.020 + o.around(a).y * deep, z)) for a in range(0, 360, 15)]
            for z, wide, deep in ((1.284, 0.112, 0.100), (1.306, 0.108, 0.098), (1.312, 0.100, 0.092), (1.330, 0.098, 0.090), (1.362, 0.080, 0.076), (1.364, 0.040, 0.040))]
    points, faces, paints = o.grid(rows, True, lambda row, _c: "lime" if row == 1 else "coal" if row >= 2 else "bone")
    o.add_piece("Ring", points, o.outwards(points, faces, lambda p: Vector((0, 0.020, p.z))), paints,
                [o.mixed(tops.weights_at(p), CHEST, 0.7) for p in points], sharp=40)


def build_breastplate(tops):
    low, line, belly, end = 1.075, 1.125, 0.955, 0.158
    planes = [(Vector((0, 0, z)), o.UP, None) for z in (belly, 1.010, 1.016, 1.040, 1.046, low, low + 0.007, line, line + 0.006)]
    planes += [(Vector((x, 0, 0)), Vector((1, 0, 0)), None) for x in (-end, -0.034, -0.028, 0.028, 0.034, end)]

    def paint(p):
        if p.z < low:
            return "black" if 1.010 < p.z < 1.016 or 1.040 < p.z < 1.046 else "coal"
        if p.z < low + 0.007:
            return "black"
        if p.y < 0 and p.z > line and abs(p.x) < 0.034:
            return "coal" if abs(p.x) < 0.028 else "black"
        return "lime" if line < p.z < line + 0.006 else "bone"

    def change(p, n):
        middle = o.torso(p.z)
        tight = o.table([(belly, 0.90), (1.04, 0.86), (low, 0.94), (line, 1.0)], p.z)
        q = Vector((p.x * tight, middle.y + (p.y - middle.y) * tight, p.z))
        return q + Vector((n.x, n.y, n.z * 0.3)) * (0.018 if p.z > low + 0.002 else 0.004)

    points, faces, paints, weights = o.cut(tops, change, planes, paint, lambda p: belly < p.z < 1.300 and abs(p.x) < end)
    # Plates bend less than cloth.
    weights = [o.mixed(w, CHEST, 0.6 * o.ease(1.08, 1.14, p.z)) for w, p in zip(weights, points)]
    o.add_piece("Breastplate", points, faces, paints, weights, sharp=50)


def build_pack():
    back = o.around(180)
    o.box("Pack", Vector((0, 0.080, 1.165)), back, (0.180, 0.205, 0.068), "bone", CHEST, taper=0.8)
    o.box("PackPanel", Vector((0, 0.144, 1.180)), back, (0.078, 0.095, 0.012), "coal", CHEST, taper=0.9)
    o.box("PackLight", Vector((0, 0.155, 1.180)), back, (0.050, 0.012, 0.005), "glow", CHEST)
    for side in (-1, 1):
        middle = Vector((side * 0.108, 0.116, 0))
        rings = [[middle + Vector((math.cos(t) * radius, math.sin(t) * radius, z)) for t in (math.tau * c / 10 for c in range(10))]
                 for z, radius in ((1.266, 0.001), (1.262, 0.018), (1.248, 0.028), (1.108, 0.028), (1.098, 0.020), (1.058, 0.031), (1.072, 0.018), (1.072, 0.001))]
        points, faces, paints = o.grid(rings, True, lambda ring, _c: "lime" if ring == 1 else "coal" if ring in (3, 4, 5) else "glow" if ring == 6 else "bone")
        o.add_piece("Tank", points, o.outwards(points, faces, lambda p, m=middle: Vector((m.x, m.y, p.z))), paints, CHEST, sharp=40)


def build_trousers(bottoms, reach):
    """The shorts, drawn in to the legs, and cloth from there to the boots."""
    def change(p, n):
        middle = r.leg(math.copysign(1, p.x))(p.z)
        out = Vector((p.x - middle.x, p.y - middle.y, 0))
        near = reach.radius(middle, out.normalized()) if p.z < 0.82 and out.length > 0.01 else None
        loose = p + n * (0.003 if p.z < 0.9 else -0.002)
        if not near:
            return loose
        return loose.lerp(middle + out.normalized() * min(near + 0.007, out.length), o.ease(0.82, 0.75, p.z))

    points, faces, paints, weights = o.cut(bottoms, change, [], lambda p: "coal", lambda p: True)
    weights = [o.mixed(w, {"J_Bip_C_Hips": 1.0}, o.ease(0.88, 0.93, p.z)) for w, p in zip(weights, points)]
    o.add_piece("Trousers", points, faces, paints, weights)


def build_limbs(parts):
    skin, bottoms = parts["Body"], parts["Bottoms"]
    reach = e.one_leg(skin)
    build_trousers(bottoms, reach)
    for side, letter in ((1, "L"), (-1, "R")):
        # Rings of pressure cloth at the elbow, then a hard cuff.
        o.build_sleeve("Sleeve" + letter, side, skin, [
            (0.135, 0.062, 0.010), (0.200, 0.058, 0.008), (0.250, 0.047, 0.004), (0.272, 0.051, 0.004), (0.294, 0.046, 0.003), (0.316, 0.051, 0.004),
            (0.338, 0.046, 0.003), (0.352, 0.051, 0.003), (0.462, 0.047, 0.002), (0.472, 0.048, 0.002), (0.497, 0.046, 0.001),
        ], lambda row, _c: "lime" if row == 8 else "bone" if row >= 7 else "coal")
        e.shoulder_plate(side, skin, e.TWO, ("bone", "lime"))
        fixed = {"J_Bip_%s_LowerArm" % letter: 1.0}
        o.box("Arm" + letter, Vector((side * 0.405, 0.025, 1.317)), o.UP, (0.056, 0.080, 0.016), "coal", fixed, up=Vector((side, 0, 0)), taper=0.8)
        o.band("Leg" + letter, reach, r.leg(side), (0.640, 0.662, 0.690, 0.725, 0.745), lambda i: (0.002, 0.008, 0.012, 0.011, 0.004)[i],
               "coal", skin, columns=20, ironing=1)
        o.band("Thigh", reach, r.leg(side), (0.525, 0.535, 0.590, 0.597, 0.655, 0.665), lambda i: (0.008, 0.017, 0.019, 0.019, 0.018, 0.008)[i],
               lambda row, _c: "lime" if row == 2 else "bone", skin, columns=20, ironing=2, thickness=0.004, rim="black")
        middle = r.leg(side)(0.452)
        place = middle + o.around(0) * ((reach.radius(middle, o.around(0)) or 0.05) + 0.001)
        e.guard("Knee" + letter, skin, "J_Bip_%s_LowerLeg" % letter, place, Vector((0, -1, 0.05)), (0.076, 0.086, 0.020), "bone")
        # A plate on the hip that follows the thigh halfway.
        out = o.around(side * 88)
        place = o.torso(0.86) + out * ((bottoms.radius(o.torso(0.86), out) or 0.15) + 0.004)
        o.box("Hip" + letter, place, out, (0.098, 0.118, 0.020), "bone", {"J_Bip_C_Hips": 0.5, "J_Bip_%s_UpperLeg" % letter: 0.5}, taper=0.85)
    o.build_boots(parts["Shoes"], skin, gaps=tuple(g + 0.006 for g in o.BOOT_GAPS), sole="coal", upper="white")


def exact(source):
    """Blender cuts every weight at 1, so the shares must add up to 1 before it sees them."""
    find = source.weights_at

    def weights_at(point):
        found = find(point)
        total = sum(found.values())
        return {name: weight / total for name, weight in found.items()}

    source.weights_at = weights_at


def build_trooper(parts):
    for part in parts.values():
        exact(part)
    tops, bottoms = parts["Tops"], parts["Bottoms"]
    build_breastplate(tops)
    build_ring(tops)
    o.band("Belt", bottoms, o.torso, (0.930, 0.955, 0.978), 0.014, "black", {"J_Bip_C_Hips": 1.0}, columns=32, ironing=4)
    front = o.torso(0.955) + o.around(0) * ((bottoms.radius(o.torso(0.955), o.around(0)) or 0.11) + 0.014)
    o.box("Buckle", front, o.around(0), (0.050, 0.040, 0.010), "metal", {"J_Bip_C_Hips": 1.0})
    chest = (tops.radius(o.torso(1.20), o.around(0)) or 0.12) + 0.016
    unit = o.torso(1.20) + o.around(0) * chest
    o.box("Unit", unit, o.around(0), (0.054, 0.042, 0.014), "coal", CHEST, taper=0.85)
    o.box("UnitLight", unit + Vector((0, -0.013, 0.004)), o.around(0), (0.030, 0.012, 0.004), "glow", CHEST)
    build_limbs(parts)
    build_pack()
    build_helmet(parts["HairBack"].points + parts["Face"].points)


r.sew("trooper", COLORS, build_trooper, (62.0, 298.0), full_gloves=True)
