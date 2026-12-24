"""Maren's clothes for the body of the player character, sewn with tools/character_motion/outfit.py.

Usage: blender --background --factory-startup --python tools/characters/restyle_outfit.py
Then run tools/characters/restyle.py maren and tools/build_restyle.gd.

A salvage diver between two jobs: a roomy two-tone jacket with one sleeve pushed up, cargo shorts,
a wrap tied round the hips that is long on one side, one tall sock, and short laced boots.
"""

import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "character_motion"))

import outfit as o  # noqa: E402
from mathutils import Vector  # noqa: E402

# The sewing functions name colors by their part in the outfit; these are Maren's.
COLORS = {
    "white": ("fff4e2", "eaddca"), "black": ("383f5a", "22273d"), "coal": ("4c5674", "343c57"),
    "lime": ("ff7d4f", "f2603c"), "lining": ("2f8791", "215f70"), "metal": ("e3e6ee", "9aa0b6"),
    "coral": ("ff7d52", "e4513a"), "mark": ("c8ff2e", "a4ec10"),
}
HEM, RIB, END = 1.005, 1.04, 0.165


def opening(z):
    """Half the width of the open front."""
    return 0.040 + (z - HEM) * 0.10


def build_jacket(tops):
    front = lambda p: p.y < 0.0 and abs(p.x) < 0.13
    planes = [(Vector((0, 0, z)), o.UP, None) for z in (HEM, RIB, 1.175, 1.183)]
    for side in (1, -1):
        planes.append((Vector((side * END, 0, 0)), Vector((1, 0, 0)), None))
        slope = Vector((side * 1.0, 0, -0.10)).normalized()
        for extra in (0.0, 0.010):
            planes.append((Vector((side * (0.040 + extra), 0, HEM)), slope, front))

    def paint(p):
        if front(p) and abs(p.x) - opening(p.z) < 0.010 and p.z > RIB:
            return "black"
        if p.z < RIB:
            return "black"
        return "coral" if p.z < 1.175 else "black" if p.z < 1.183 else "white"

    # The cloth blouses over the ribbed hem.
    puff = [(HEM, 0.004), (RIB - 0.004, 0.006), (RIB + 0.004, 0.012), (1.075, 0.026), (1.12, 0.022), (1.18, 0.012), (1.25, 0.009)]
    waist = [(HEM, 0.88), (RIB, 0.89), (1.075, 0.96), (1.12, 1.0)]

    def change(p, n):
        tight = o.table(waist, p.z)
        loose = o.table(puff, p.z)
        if front(p):
            loose += 0.010 * (1 - o.ease(0.0, 0.05, abs(p.x) - opening(p.z)))
        middle = o.torso(p.z)
        q = Vector((p.x * tight, middle.y + (p.y - middle.y) * tight, p.z))
        return q + Vector((n.x, n.y, n.z * 0.4)) * loose

    points, faces, paints, weights = o.cut(
        tops, change, planes, paint,
        lambda p: p.z > HEM and abs(p.x) < END and not (front(p) and abs(p.x) < opening(p.z)))
    o.add_piece("Jacket", points, faces, paints, weights, thickness=0.005, lining="lining", rim="black", sharp=60)

    # A low collar that stands open, with a coral edge.
    rows = []
    for z, wide, deep in ((1.288, 0.087, 0.071), (1.312, 0.079, 0.066), (1.330, 0.081, 0.069), (1.340, 0.084, 0.073), (1.350, 0.088, 0.077)):
        rows.append([o.neck(z - 0.016 * abs(o.math.cos(o.math.radians(a / 2))) * (z > 1.3))
                     + Vector((o.around(a).x * wide, o.around(a).y * deep, 0)) for a in range(48, 313, 12)])
    points, faces, paints = o.grid(rows, False, lambda r, c: "coral" if r == 3 else "white")
    o.add_piece("Collar", points, o.outwards(points, faces, lambda p: o.neck(p.z)), paints,
                [o.mixed(tops.weights_at(p), {"J_Bip_C_Neck": 1.0}, o.ease(1.31, 1.38, p.z) * 0.35) for p in points],
                thickness=0.005, lining="lining", rim="coral", smooth=1)


def build_sleeves(skin):
    o.build_sleeve("SleeveL", 1, skin, [
        (0.135, 0.070, 0.012), (0.165, 0.077, 0.015), (0.205, 0.070, 0.013), (0.24, 0.063, 0.010),
        (0.262, 0.062, 0.009), (0.274, 0.062, 0.009), (0.30, 0.060, 0.007), (0.33, 0.057, 0.005),
        (0.365, 0.061, 0.008), (0.40, 0.066, 0.013), (0.43, 0.062, 0.013), (0.452, 0.046, 0.004),
        (0.460, 0.040, 0.001), (0.478, 0.039, 0.0), (0.497, 0.040, 0.0),
    ], lambda r, c: "coral" if r in (4, 5) else "black" if r >= 11 else "white", thickness=0.004, lining="lining", rim="black")
    # Pushed up over the elbow, so the cloth piles up above the band.
    o.build_sleeve("SleeveR", -1, skin, [
        (0.135, 0.070, 0.012), (0.165, 0.077, 0.015), (0.20, 0.071, 0.013), (0.225, 0.067, 0.010), (0.245, 0.071, 0.013),
        (0.27, 0.066, 0.009), (0.292, 0.071, 0.013), (0.312, 0.064, 0.009), (0.328, 0.052, 0.004), (0.338, 0.048, 0.002),
        (0.356, 0.047, 0.001),
    ], lambda r, c: "black" if r >= 8 else "coral", thickness=0.004, lining="lining", rim="black")


def build_shorts(bottoms):
    stripe = 0.014
    planes = [(Vector((0, y, 0)), Vector((0, 1, 0)), None) for y in (-stripe, stripe)]
    planes += [(Vector((0, 0, z)), o.UP, None) for z in (0.722, 0.730)]

    def paint(p):
        if abs(p.y) < stripe and abs(p.x) > 0.10 and p.z < 0.93:
            return "coral"
        return "white" if 0.722 < p.z < 0.730 else "coal"

    points, faces, paints, weights = o.cut(
        bottoms, lambda p, n: p + Vector((n.x, n.y, 0)) * o.table([(0.70, 0.013), (0.80, 0.008), (0.90, 0.003), (0.93, -0.002)], p.z),
        planes, paint, lambda p: True)
    weights = [o.mixed(w, {"J_Bip_C_Hips": 1.0}, o.ease(0.88, 0.93, p.z)) for w, p in zip(weights, points)]
    o.add_piece("Shorts", points, faces, paints, weights, thickness=0.004, lining="black", rim="black")


def leg(side):
    """The axis of one leg, and a ray that finds only this leg."""
    def center(z):
        return Vector((side * 0.08, o.table([(0.06, 0.034), (0.2, 0.038), (0.36, 0.045), (0.5, 0.022), (0.65, 0.004)], z), z))
    return center


def build_legs(skin, bottoms):
    class Leg:
        @staticmethod
        def radius(center, direction):
            hit = skin.tree.ray_cast(center, direction, 0.12)
            return hit[3] if hit[0] else None

    # The sock is the skin of the leg itself, a little larger, so it bends exactly as the leg does.
    top, lines = 0.585, (0.540, 0.549, 0.560, 0.569)
    planes = [(Vector((0, 0, z)), o.UP, None) for z in (0.15, top, *lines)]
    axis = leg(1)

    def larger(p, n):
        # The skin is an open sheet, so its normals may point either way.
        n = n if n.dot(p - axis(p.z)) > 0 else -n
        return p + n * (0.0035 + 0.0025 * o.ease(top - 0.02, top, p.z))

    points, faces, paints, weights = o.cut(
        skin, larger, planes,
        lambda p: "coral" if lines[0] < p.z < lines[1] or lines[2] < p.z < lines[3] else "white",
        lambda p: p.x > 0 and 0.15 < p.z < top and abs(p.x) < 0.25)
    o.add_piece("Sock", points, o.outwards(points, faces, lambda p: axis(p.z)), paints, weights)
    # A strap and a pouch on the other thigh.
    o.band("Strap", Leg, leg(-1), (0.612, 0.624, 0.636), 0.006, "black", skin, columns=28, ironing=2, thickness=0.003)
    out = o.around(-90)
    reach = Leg.radius(leg(-1)(0.60), out) or 0.07
    place = leg(-1)(0.60) + out * (reach + 0.004)
    o.box("Pouch", place, out, (0.075, 0.088, 0.030), "white", skin)
    o.box("Flap", place + o.UP * 0.028 + out * 0.004, out, (0.079, 0.036, 0.031), "coral", skin)
    o.box("Tag", place + o.UP * 0.014 + out * 0.034, out, (0.016, 0.014, 0.004), "mark", skin)


def sew(name, colors, build, coat_angles, full_gloves=False):
    """Reads the body, lets build(parts) make the clothes, and writes them for tools/build_restyle.gd."""
    o.COLORS.clear()
    o.COLORS.update(colors)
    o.NAMES[:] = list(colors)
    o.COAT_FIRST, o.COAT_LAST = coat_angles
    o.surfaces.clear()
    o.bpy.ops.wm.read_factory_settings(use_empty=True)
    copy = os.path.join(o.CACHE, name + "_source.glb")
    with open(o.SOURCE, "rb") as source, open(copy, "wb") as target:
        target.write(source.read())
    o.bpy.ops.import_scene.gltf(filepath=copy)
    os.remove(copy)
    body, face, hair = (o.bpy.data.objects[part] for part in ("Body", "Face", "Hair"))
    parts = {m.name.split("_")[0]: o.Source(body, i) for i, m in enumerate(body.data.materials)}
    parts["Face"] = o.Source(face, next(i for i, m in enumerate(face.data.materials) if m.name.startswith("Face_00_SKIN")))
    parts["Hair"] = o.Source(hair, 0)
    build(parts)
    o.measure_legs((parts["Body"], parts["Bottoms"]))
    o.keep_skin(parts["Body"])
    o.keep_whole(parts["HairBack"], "HairBack_00_HAIR")
    if full_gloves:
        cover_fingers()
    split_glow()
    with open(os.path.join(o.CACHE, name + "_outfit.json"), "w", encoding="utf-8") as file:
        json.dump({"colors": list(o.COLORS.values()), "coat": o.coat, "surfaces": o.surfaces}, file)
    print("OUTFIT", name, {n: len(s["weights"]) // 3 for n, s in o.surfaces.items()}, "triangles")


def cover_fingers():
    """Hands that keep_skin left bare become part of the gloves."""
    skin, cloth = o.surfaces["Body_00_SKIN"], o.surfaces["Outfit"]
    black = (o.NAMES.index("black") + 0.5) / len(o.NAMES)
    kept = {key: [] for key in skin}
    for corner in range(0, len(skin["weights"]), 3):
        covered = abs(skin["points"][corner * 3]) > 0.3
        for key, size in (("points", 3), ("normals", 3), ("hulls", 3), ("weights", 1)):
            (cloth if covered else kept)[key].extend(skin[key][corner * size:(corner + 3) * size])
        if covered:
            cloth["uvs"] += [black, 0.55] * 3
        else:
            kept["uvs"] += skin["uvs"][corner * 2:(corner + 3) * 2]
    o.surfaces["Body_00_SKIN"] = kept


def split_glow():
    """Triangles painted "glow" become a surface of their own, which shines."""
    if "glow" not in o.NAMES:
        return
    old = o.surfaces["Outfit"]
    cell = (o.NAMES.index("glow") + 0.5) / len(o.NAMES)
    sizes = {"points": 3, "normals": 3, "hulls": 3, "uvs": 2, "weights": 1}
    parts = {False: {k: [] for k in sizes}, True: {k: [] for k in sizes}}
    for corner in range(0, len(old["weights"]), 3):
        part = parts[abs(old["uvs"][corner * 2] - cell) < 0.001]
        for key, size in sizes.items():
            part[key] += old[key][corner * size:(corner + 3) * size]
    o.surfaces["Outfit"], o.surfaces["Glow"] = parts[False], parts[True]


def build_maren(parts):
    skin, tops, bottoms = parts["Body"], parts["Tops"], parts["Bottoms"]
    o.build_top(tops, skin)
    build_jacket(tops)
    build_sleeves(skin)
    build_shorts(bottoms)
    wrap = o.build_tail(bottoms, lambda t: o.mix(0.625, 0.80, o.ease(0.05, 1.0, t)), ("coral", "white", "coral"))
    o.build_belt(bottoms, wrap)
    build_legs(skin, bottoms)
    o.build_boots(parts["Shoes"], skin, (0.07, 0.10, 0.125, 0.15, 0.172, 0.180, 0.196), (0.012, 0.012, 0.009, 0.010, 0.012, 0.013, 0.015),
                  sole="white", line_row=4)


if __name__ == "__main__":
    sew("maren", COLORS, build_maren, (58.0, 262.0))
