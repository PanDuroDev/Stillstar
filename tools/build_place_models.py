"""Models the camps of the Masked, the player's house, and the landmarks of the world in Blender.

Run: blender --background --factory-startup --python tools/build_place_models.py [-- name ...]
Then import the project and run tools/build_place_assets.gd, which adds materials and collision.

It uses the solids, the soft occlusion, and the vertex data of build_ruins.py. The front of
every model looks to -Y, which is +Z in Godot. Doors are at least 1.5 m wide and 2.4 m high, and steps
at most 0.3 m, so that the player and the camera fit.
"""

import json
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector, noise

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_ruins as br  # noqa: E402
from build_ruins import UP, Part, block, box, box_cutter, chunk, cut, outline, plate, shell, tube  # noqa: E402

MODELS = Path(__file__).resolve().parents[1] / "assets" / "models" / "places"
SKY_LANDS = Path(__file__).resolve().parents[1] / "resources" / "world" / "sky_lands.json"
WORLD_TREE = SKY_LANDS.with_name("world_tree.json")

br.KINDS.update({"wood": 8, "cloth": 9, "tile": 10, "leaf": 11, "rock": 12, "crystal": 13})
br.PAINTS.update({
    # The Masked: white armour, red stripes, dark parts, and gold for their leader.
    "armor": ("eef0f5", "plain"), "stripe": ("d5333c", "plain"), "night": ("2b2d3d", "plain"), "gold": ("e9b44a", "metal"),
    "wine": ("7d1f33", "cloth"), "flag": ("d5333c", "cloth"), "canvas": ("ece7dc", "cloth"), "canvas_dark": ("4a4c62", "cloth"),
    "log": ("8a5f42", "wood"), "plank": ("b98a5c", "wood"), "plank_light": ("dcb987", "wood"), "plank_dark": ("5a3d33", "wood"),
    "bark": ("7a5a48", "wood"), "pale_bark": ("a98f83", "wood"),
    "roof_red": ("c9503f", "tile"), "roof_blue": ("3f6ea8", "tile"), "roof_night": ("3a3d52", "tile"), "roof_teal": ("3c8f8a", "tile"),
    "vermilion": ("e2452f", "plain"), "plaster": ("f6efdf", "plain"), "rock": ("9aa0b2", "rock"), "rock_dark": ("6f768e", "rock"),
    "rock_red": ("b96a52", "rock"), "rock_ice": ("bfe3f5", "crystal"), "marble": ("e4e2ea", "rock"),
    "crystal_a": ("7fd8ff", "crystal"), "crystal_b": ("c79bff", "crystal"), "crystal_c": ("ff9fd0", "crystal"),
    "leaf_green": ("63b04a", "leaf"), "leaf_dark": ("3f8a4a", "leaf"), "leaf_pink": ("f5a8cc", "leaf"), "grass": ("7cc04a", "leaf"),
    "petal_a": ("ff8fb0", "leaf"), "petal_b": ("ffd65c", "leaf"), "petal_c": ("9fa8ff", "leaf"), "petal_d": ("ffffff", "leaf"),
    "cap": ("4fd0c8", "leaf"), "cap_pink": ("e58ad8", "leaf"), "stem": ("efe6d8", "plain"), "glow_blue": ("6fd4ff", "glow"),
    "sheet": ("7fb2e6", "cloth"), "pillow": ("ffffff", "cloth"), "rug": ("e0785f", "cloth"), "koi_red": ("f0564a", "cloth"),
    "koi_blue": ("4a86e0", "cloth"), "koi_dark": ("3a3d5c", "cloth"), "soil": ("7b5540", "plain"), "steel_blade": ("c3cfe6", "metal"),
    "clay": ("d99b6a", "plain"), "clay_dark": ("a9674a", "rock"), "drift": ("b9ab98", "wood"), "roof_snow": ("f4f9ff", "plain"), "roof_teal_plain": ("3c8f8a", "wood"),
    "turf": ("7cc04a", "plain"), "turf_dark": ("4f9a48", "plain"), "sand": ("e6d3a4", "plain"), "cliff": ("d2b795", "rock"),
})
br.PAINT_NAMES[:] = list(br.PAINTS)

DOOR, HEAD = 1.7, 2.5  # Width and height of a doorway.


# --- Shapes -----------------------------------------------------------------


def ring(radius, count, height, turn=0.0, squash=1.0):
    return [Vector((math.cos(math.tau * i / count + turn) * radius, math.sin(math.tau * i / count + turn) * radius * squash, height)) for i in range(count)]


def lathe(profile, paint, count=16, center=(0, 0), turn=0.0):
    """A solid turned from (radius, height) pairs, from its foot to its top."""
    points, faces = [], []
    for radius, height in profile:
        points += [p + Vector((*center, 0)) for p in ring(max(radius, 0.001), count, height, turn)]
    for row in range(len(profile) - 1):
        for i in range(count):
            a, b = row * count + i, row * count + (i + 1) % count
            faces.append((a, b, b + count, a + count))
    last = (len(profile) - 1) * count
    faces += [tuple(reversed(range(count))), tuple(range(last, last + count))]
    return Part(points, faces, paint, True)


def sheet(rows, thickness, paint):
    """A thin solid under a grid of points, all rows equally long."""
    count, points, faces = len(rows[0]), [], []
    for row in rows:
        points += [Vector(p) for p in row]
    size = len(points)
    points += [p - UP * thickness for p in points[:size]]
    for r in range(len(rows) - 1):
        for c in range(count - 1):
            a = r * count + c
            faces += [(a, a + 1, a + 1 + count, a + count), (a + size, a + count + size, a + 1 + count + size, a + 1 + size)]
    edge = [c for c in range(count)] + [r * count + count - 1 for r in range(1, len(rows))]
    edge += [(len(rows) - 1) * count + c for c in range(count - 2, -1, -1)] + [r * count for r in range(len(rows) - 2, 0, -1)]
    for a, b in zip(edge, edge[1:] + edge[:1]):
        faces.append((b, a, a + size, b + size))
    return Part(points, faces, paint, True)


def gable(width, depth, base, rise, over, paint, lift=0.35, thick=0.16):
    """A curved gable roof with its ridge along X and raised corners. Returns its parts."""
    parts = []
    half, out = width / 2 + over, depth / 2 + over
    for side in (-1, 1):
        rows = []
        for v in (0, 0.2, 0.4, 0.6, 0.8, 1.0):
            row = []
            for step in range(9):
                u = step / 4 - 1
                high = base + rise * (1 - v) ** 1.45 + lift * abs(u) ** 3 * (0.25 + v) - 0.1 * v
                row.append((u * half, side * out * v * -1, high))
            rows.append(row if side > 0 else row[::-1])
        parts.append(sheet(rows, thick, paint))
    crest = [(u / 4 * half - half, 0, base + rise + lift * abs(u / 4 - 1) ** 3 * 0.25 + 0.06) for u in range(9)]
    parts.append(tube(crest, 0.16, "plank_dark" if paint != "roof_night" else "night", 6))
    return parts


def gable_ends(width, depth, base, rise, paint, lift=0.0):
    """The walls under a gable roof. `lift` is how far its corners rise, so that no gap is left."""
    curve = [(depth / 2 * v, base + rise * (1 - v) ** 1.45 - 0.2 + lift * 0.58 * (0.25 + v)) for v in (1.0, 0.75, 0.5, 0.25, 0)]
    shape = [(-a, z) for a, z in curve] + [(a, z) for a, z in reversed(curve[:-1])]
    shape[0], shape[-1] = (-depth / 2, base - 0.12), (depth / 2, base - 0.12)
    return [br.prism(shape[::-1], side * width / 2 - 0.1, side * width / 2 + 0.1, paint, "x") for side in (-1, 1)]


def pagoda(size, base, rise, over, paint, lift=0.45, top=0.12):
    """A curved square roof with raised corners."""
    count, rows = 24, []
    for v in (1.0, 0.8, 0.6, 0.4, 0.2, 0.0):
        row = []
        for i in range(count):
            angle = math.tau * i / count + math.pi / 4
            c, s = math.cos(angle), math.sin(angle)
            square = 1 / max(abs(c), abs(s))
            reach = (size / 2 + over) * (top + (1 - top) * v)
            corner = ((square - 1) / (math.sqrt(2) - 1)) ** 3
            row.append(Vector((c * square * reach, s * square * reach, base + rise * (1 - v) ** 1.5 + lift * corner * v ** 2)))
        rows.append(row)
    under = [p - UP * 0.18 for p in rows[0]]
    inner = [Vector((p.x * 0.55, p.y * 0.55, base + 0.05)) for p in rows[0]]
    return br.loft([list(reversed(r)) for r in [inner, under] + rows], paint, True)


def room(width, depth, height, paint, doors=(), windows=(), wall=0.2, floor="plank", base=0.12):
    """Four walls and a floor. Openings are (side, along, width, foot, head); sides: front, back, left, right."""
    parts = [box((-width / 2 - 0.1, -depth / 2 - 0.1, -0.5), (width / 2 + 0.1, depth / 2 + 0.1, base), floor)]
    lines = {
        "front": ((-width / 2, -depth / 2), (width / 2, -depth / 2 + wall)), "back": ((-width / 2, depth / 2 - wall), (width / 2, depth / 2)),
        "left": ((-width / 2, -depth / 2), (-width / 2 + wall, depth / 2)), "right": ((width / 2 - wall, -depth / 2), (width / 2, depth / 2)),
    }
    for side, (low, high) in lines.items():
        holes = []
        for place, along, wide, foot, head in tuple(doors) + tuple(windows):
            if place != side:
                continue
            if side in ("front", "back"):
                holes.append(((along - wide / 2, low[1] - 1, foot), (along + wide / 2, high[1] + 1, head)))
            else:
                holes.append(((low[0] - 1, along - wide / 2, foot), (high[0] + 1, along + wide / 2, head)))
        part = box((*low, 0), (*high, height), paint)
        if holes:
            cutter = box_cutter(holes, "plank_dark")
            part = cut(part, [cutter])
            bpy.data.objects.remove(cutter)
        parts.append(part)
    return parts


def frame(center, wide, foot, head, paint="plank_dark", axis="x", thick=0.12, deep=0.3):
    """The frame of an opening whose middle is at center (x, y)."""
    x, y = center
    size = (lambda a, b, c: (a, b, c)) if axis == "x" else (lambda a, b, c: (b, a, c))
    off = (lambda a: (x + a, y)) if axis == "x" else (lambda a: (x, y + a))
    parts = [block((*off(side * wide / 2), (foot + head) / 2), size(thick, deep, head - foot + thick), paint, loose=True) for side in (-1, 1)]
    parts.append(block((x, y, head), size(wide + thick, deep, thick), paint, loose=True))
    if foot > 0.3:
        parts += [block((x, y, foot), size(wide + 0.3, deep + 0.1, thick), paint, loose=True), block((x, y, (foot + head) / 2), size(0.06, 0.06, head - foot), paint, loose=True),
                  block((x, y, (foot + head) / 2), size(wide, 0.06, 0.06), paint, loose=True)]
    return parts


def stairs(center, width, rise, run, height, paint, turn=0.0, steps=None):
    """Steps that climb towards +Y from center, then turned about it."""
    count = steps or math.ceil(height / rise)
    parts = [box((-width / 2, i * run, -0.4 if i < 3 else (i - 3) * height / count), (width / 2, (i + 1) * run + 0.02, (i + 1) * height / count), paint, True) for i in range(count)]
    matrix = Matrix.Translation(center) @ Matrix.Rotation(turn, 4, "Z")
    return [p.moved(matrix) for p in parts]


def place(parts, at=(0, 0, 0), turn=0.0, scale=1.0, lean=(0, 0)):
    matrix = Matrix.Translation(at) @ Matrix.Rotation(turn, 4, "Z") @ Matrix.Rotation(lean[0], 4, "X") @ Matrix.Rotation(lean[1], 4, "Y") @ Matrix.Scale(scale, 4)
    return [p.moved(matrix) for p in parts]


def lump(center, radius, paint, seed, rough=0.25, squash=(1, 1, 1), detail=3):
    """A rough ball: rock, crown, or cloud, depending on its paint."""
    import bmesh
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=detail, radius=1.0)
    offset = Vector((seed * 5.7, seed * 1.3, seed * 0.7))
    points = []
    for vertex in bm.verts:
        p = vertex.co.copy()
        p *= radius * (1 + rough * (noise.noise(p * 1.3 + offset) + 0.5 * noise.noise(p * 3.1 + offset)))
        points.append(Vector(center) + Vector((p.x * squash[0], p.y * squash[1], p.z * squash[2])))
    part = Part(points, [tuple(v.index for v in f.verts) for f in bm.faces], paint, True)
    bm.free()
    return part


def spire(rng, center, radius, height, paint, sides=6, lean=0.12, tip=0.12):
    """A faceted column: crystal, obelisk, or stone pillar."""
    turn = rng.random() * math.tau
    off = Vector((rng.uniform(-lean, lean), rng.uniform(-lean, lean), 0)) * height
    rows = []
    for t, wide in ((-0.06, 1.0), (0.35, 1.08), (0.78, 0.8), (1.0, tip)):
        rows.append([Vector(center) + off * max(t, 0) + p * rng.uniform(0.9, 1.1) * 1.0 + UP * height * t for p in ring(radius * wide, sides, 0, turn)])
    return br.loft([list(reversed(r)) for r in rows], paint, True)


def cloth(width, height, top, paint, y=0.0, x=0.0, tail=0.35, sway=0.12, columns=5):
    """A hanging banner with a forked tail, facing -Y."""
    rows = []
    for r in range(7):
        t = r / 6
        row = []
        for c in range(columns):
            u = c / (columns - 1) * 2 - 1
            drop = height * t + (tail * (1 - abs(u)) * -t if tail else 0)
            row.append((x + u * width / 2, y + math.sin(t * 5 + u * 1.5) * sway * t, top - drop))
        rows.append(row)
    front, back = [p for r in rows for p in r], [(p[0], p[1] + 0.05, p[2]) for r in rows for p in r]
    size, faces = len(front), []
    for r in range(6):
        for c in range(columns - 1):
            a = r * columns + c
            faces += [(a, a + columns, a + columns + 1, a + 1), (a + size, a + 1 + size, a + columns + 1 + size, a + columns + size)]
    return Part(front + back, faces, paint, True)


def mask(center, size, face="armor", trim="stripe"):
    """The sign of the Masked: a pale mask with two slanted eyes and a stripe, facing -Y."""
    x, y, z = center
    rim = [(math.cos(math.tau * i / 14) * 0.40, math.sin(math.tau * i / 14) * (0.5 if i < 8 else 0.62)) for i in range(14)]
    parts = [br.prism([(a * size, b * size) for a, b in rim], -0.04 * size, 0.04 * size, face)]
    for side in (-1, 1):
        eye = [(side * 0.07, -0.02), (side * 0.30, 0.10), (side * 0.27, -0.01), (side * 0.12, -0.08)]
        parts.append(br.prism([(a * size, b * size) for a, b in (eye if side < 0 else eye[::-1])], -0.07 * size, -0.03 * size, "night"))
    parts.append(block((0, -0.045 * size, 0.27 * size), (0.09 * size, 0.05 * size, 0.42 * size), trim))
    for part in parts:
        part.loose = True
        part.moved(Matrix.Translation((x, y, z)))
    return parts


def fire(center, size):
    """The embers. build_place_assets.gd puts the flames over them, which move."""
    rng = random.Random(6)
    return [lump((center[0] + math.cos(i * 2.4) * 0.17 * size * (i > 0), center[1] + math.sin(i * 2.4) * 0.17 * size * (i > 0), center[2] + 0.08 * size), 0.15 * size * rng.uniform(0.8, 1.1),
                 "glow_warm" if i % 2 else "night", i, detail=1) for i in range(5)]


# --- Camps ------------------------------------------------------------------


def camp_hut(seed):
    """A round hut of canvas and wood with a wide doorway, a bed, and a chest."""
    rng = random.Random(seed)
    radius, high, sides = 3.6, 2.9, 18
    wall = shell([(p.x, p.y) for p in ring(radius, sides, 0, math.pi / sides)], 0, high, 0.16, "canvas")
    door = box_cutter([((-DOOR / 2, -radius - 1, 0.1), (DOOR / 2, -radius + 1.4, HEAD))], "plank_dark")
    band = shell([(p.x, p.y) for p in ring(radius + 0.05, sides, 0, math.pi / sides)], 1.9, 2.25, 0.1, "stripe")
    parts = [cut(wall, [door]), cut(band, [door]), plate([(p.x, p.y) for p in ring(radius + 0.1, sides, 0)], -0.5, 0.1, "plank")]
    rows = [ring(r, sides, z, math.pi / sides) for r, z in ((radius * 0.9, high - 0.25), (radius + 0.6, high - 0.2), (radius + 0.6, high - 0.06), (radius * 0.62, high + 1.05), (0.55, high + 1.95), (0.5, high + 2.0))]
    parts.append(br.loft([list(reversed(r)) for r in rows], "roof_night" if seed % 2 else "canvas_dark", True))
    parts += frame((0, -radius + 0.12), DOOR, 0.1, HEAD, "log", thick=0.18, deep=0.4) + mask((0, -radius - 0.72, HEAD + 0.5), 0.8)
    for i in range(6):
        angle = math.tau * (i + 0.5) / 6 - math.pi / 2
        parts.append(tube([(math.cos(angle) * (radius + 0.12), math.sin(angle) * (radius + 0.12), -0.3), (math.cos(angle) * (radius + 0.1), math.sin(angle) * (radius + 0.1), high)], 0.1, "log", 6))
    parts += bed((-1.7, 1.3), 0.5, "flag") + [block((1.9, 1.5, 0.4), (1.1, 0.7, 0.62), "plank_dark", loose=True), block((1.9, 1.5, 0.74), (1.16, 0.76, 0.1), "gold", loose=True)]
    parts += [lathe([(0.03, 2.35), (0.16, 2.4), (0.16, 2.7), (0.03, 2.75)], "glow_warm", 8), tube([(0, 0, 2.7), (0, 0, high + 1.8)], 0.02, "night", 4)]
    return parts


def bed(at, turn, cover, long=2.1):
    parts = [box((-0.55, -long / 2, 0.1), (0.55, long / 2, 0.38), "plank_dark", True), box((-0.52, -long / 2 + 0.03, 0.38), (0.52, long / 2 - 0.03, 0.54), "pillow", True),
             box((-0.55, -long / 2, 0.42), (0.55, long / 2 - 0.65, 0.6), cover, True), box((-0.36, long / 2 - 0.55, 0.52), (0.36, long / 2 - 0.12, 0.66), "pillow", True)]
    return place(parts, (*at, 0), turn)


def barracks(seed):
    """A long hall with bunks, a table, doors at both ends, and a red stripe on its roof."""
    w, d, h = 11.0, 6.4, 3.0
    parts = room(w, d, h, "armor", [("front", 0, 2.0, 0.12, HEAD + 0.1), ("left", 0, DOOR, 0.12, HEAD)], [("front", -3.6, 1.5, 1.1, 2.1), ("front", 3.6, 1.5, 1.1, 2.1), ("back", -2.6, 1.5, 1.1, 2.1), ("back", 2.6, 1.5, 1.1, 2.1)])
    parts += gable(w, d, h, 2.3, 0.9, "roof_night", 0.3) + gable_ends(w, d, h, 2.3, "armor")
    for x in (-3.0, 3.0):
        parts += [p.moved(Matrix.Translation((x, 0, 0.09))) for p in gable(0.5, d, h, 2.3, 0.92, "stripe", 0, 0.1)[:2]]
    for x in (-w / 2, -w / 6, w / 6, w / 2):
        for y in (-d / 2, d / 2):
            parts.append(block((x, y, h / 2), (0.24, 0.3, h + 0.2), "night", loose=True))
    parts += frame((0, -d / 2 + 0.1), 2.0, 0.12, HEAD + 0.1, "night", thick=0.2, deep=0.5) + mask((0, -d / 2 - 0.32, h + 0.55), 1.1)
    parts += [block((x, -d / 2 - 0.02, 0.5), (3.2, 0.06, 0.3), "stripe", loose=True) for x in (-3.6, 3.6)]
    for index, x in enumerate((-4.2, -2.4, 2.4, 4.2)):
        parts += bed((x, d / 2 - 1.35), 0, "flag" if index % 2 else "canvas_dark")
    parts += table((3.0, -1.2), 1.9, 0.9) + [lathe([(0.03, 2.55), (0.17, 2.6), (0.17, 2.9), (0.03, 2.95)], "glow_warm", 8, (x, 0)) for x in (-2.6, 2.6)]
    return parts


def table(at, long, wide, paint="plank", height=0.78, seats=True):
    x, y = at
    parts = [block((x, y, height), (long, wide, 0.08), paint, loose=True)]
    parts += [block((x + sx * (long / 2 - 0.12), y + sy * (wide / 2 - 0.12), height / 2), (0.09, 0.09, height), "plank_dark", loose=True) for sx in (-1, 1) for sy in (-1, 1)]
    if seats:
        parts += [box((x - long / 2 + 0.1, y + s * (wide / 2 + 0.35) - 0.16, 0.38), (x + long / 2 - 0.1, y + s * (wide / 2 + 0.35) + 0.16, 0.46), paint, True) for s in (-1, 1)]
        parts += [box((x + e * (long / 2 - 0.3) - 0.05, y + s * (wide / 2 + 0.35) - 0.12, 0), (x + e * (long / 2 - 0.3) + 0.05, y + s * (wide / 2 + 0.35) + 0.12, 0.4), "plank_dark", True) for s in (-1, 1) for e in (-1, 1)]
    return parts


def tent(seed):
    """An open ridge tent."""
    paint, long, high, wide = ("canvas", "canvas_dark", "wine")[seed % 3], 4.2, 2.7, 3.6
    parts = []
    for side in (-1, 1):
        rows = []
        for v in range(6):
            t = v / 5
            sag = 0.22 * math.sin(math.pi * t)
            row = [(side * wide / 2 * t, y * long / 2, high * (1 - t) - sag + 0.02) for y in (-1, -0.5, 0, 0.5, 1)]
            rows.append(row if side < 0 else row[::-1])
        parts.append(sheet(rows, 0.07, paint))
        parts.append(tube([(side * (wide / 2 + 0.9), -long / 2 - 0.3, 0), (side * 0.9, -long / 2, high * 0.5)], 0.02, "plank_light", 4))
        rows = [[(side * wide / 2 * t, y * long / 2, high * (1 - t) - 0.22 * math.sin(math.pi * t) + 0.05) for y in ((-1.02, -0.86) if side < 0 else (-0.86, -1.02))] for t in (0, 0.2, 0.4, 0.6, 0.8, 1)]
        parts.append(sheet(rows, 0.04, "stripe"))
    parts += [tube([(0, y, -0.3), (0, y, high + 0.35)], 0.07, "log", 6) for y in (-long / 2 + 0.05, long / 2 - 0.05)]
    parts.append(tube([(0, -long / 2 - 0.3, high - 0.02), (0, long / 2 + 0.3, high - 0.02)], 0.05, "log", 6))
    parts += [box((-0.95, -1.0, 0.02), (-0.25, 1.4, 0.16), "flag", True), box((0.3, -1.0, 0.02), (1.0, 1.4, 0.16), "sheet", True), box((-0.9, 1.0, 0.16), (-0.3, 1.36, 0.3), "pillow", True)]
    return parts


def watchtower(seed):
    """A tower with a roofed deck 5 m up; stairs lead there along its sides."""
    deck, half = 5.0, 1.7
    parts = []
    for x in (-1, 1):
        for y in (-1, 1):
            parts.append(tube([(x * (half + 0.35), y * (half + 0.35), -0.6), (x * half, y * half, deck), (x * half, y * half, deck + 2.9)], 0.15, "log", 6))
    for z0, z1 in ((0.3, 2.4), (2.4, 4.6)):
        for x in (-1, 1):
            parts.append(tube([(x * half * 1.1, -half * 1.1, z0), (x * half * 1.05, half * 1.05, z1)], 0.08, "log", 5))
        parts.append(tube([(-half * 1.1, half * 1.1, z0), (half * 1.05, half * 1.05, z1)], 0.08, "log", 5))
    # The stairs climb outside the frame to an opening in the rail of the deck.
    parts += stairs((0.0 - 0.15, -half - 7.0, 0), 1.3, 0.27, 0.36, deck, "plank")
    parts += [tube([(side * 0.72 - 0.15, -half - 7.0, 0.9), (side * 0.72 - 0.15, -half - 0.1, deck + 0.95)], 0.05, "log", 5) for side in (-1, 1)]
    parts += [tube([(side * 0.72 - 0.15, -half - 7.0 + t * 6.8, -0.4 + 0.0), (side * 0.72 - 0.15, -half - 7.0 + t * 6.8, 0.95 + t * deck)], 0.06, "log", 5) for side in (-1, 1) for t in (0.02, 0.34, 0.67)]
    parts.append(box((-half - 0.5, -half - 0.5, deck - 0.16), (half + 0.5, half + 0.5, deck), "plank", True))
    low, top = deck + 0.02, deck + 1.05
    e = half + 0.45
    parts += [box((-e, e - 0.08, low), (e, e, top), "armor", True), box((-e, -e, low), (-e + 0.08, e, top), "armor", True), box((e - 0.08, -e, low), (e, e, top), "armor", True),
              box((-e, -e, low), (-0.95, -e + 0.08, top), "armor", True), box((0.65, -e, low), (e, -e + 0.08, top), "armor", True)]
    parts += [box((-e - 0.03, e - 0.02, top - 0.4), (e + 0.03, e + 0.03, top - 0.18), "stripe", True), box((-e - 0.03, -e, top - 0.4), (-e + 0.02, e, top - 0.18), "stripe", True), box((e - 0.02, -e, top - 0.4), (e + 0.03, e, top - 0.18), "stripe", True)]
    parts.append(pagoda(half * 2, deck + 2.75, 1.7, 0.95, "roof_night", 0.35))
    parts += [tube([(0, 0, deck + 4.2), (0, 0, deck + 6.4)], 0.05, "night", 5), cloth(0.9, 1.5, deck + 6.3, "flag", x=0.47, tail=0.0)]
    parts += [lathe([(0.03, deck + 2.1), (0.2, deck + 2.15), (0.2, deck + 2.5), (0.03, deck + 2.55)], "glow_warm", 8)]
    return parts


def palisade(seed, length=4.0):
    """Sharpened logs with a red band; pieces stand end to end."""
    rng, parts, count = random.Random(seed), [], int(length / 0.4)
    for i in range(count):
        x = -length / 2 + (i + 0.5) * length / count
        high, thick = rng.uniform(2.9, 3.5), rng.uniform(0.2, 0.24)
        parts.append(tube([(x, rng.uniform(-0.04, 0.04), -0.9), (x + rng.uniform(-0.04, 0.04), 0, high - 0.45), (x, 0, high)], thick, "log" if i % 3 else "plank_dark", 7, end_radius=0.02))
        parts[-1].points = [p if p.z < high - 0.5 or p.z > high - 0.1 else Vector((x + (p.x - x) * 1.9, p.y * 1.9, p.z)) for p in parts[-1].points]
    parts += [block((0, 0.2, z), (length, 0.12, 0.2), "plank_dark", loose=True) for z in (0.9, 2.1)] + [block((0, -0.25, 1.95), (length, 0.06, 0.34), "stripe", loose=True)]
    return parts


GATE_HALF = 2.5  # Half the clear width of a camp's gate.


def camp_gate(kind="wood"):
    """Two posts, a beam, and the sign of the Masked. 5 m wide."""
    body, foot = {"wood": ("armor", "night"), "clay": ("clay", "clay_dark"), "ice": ("armor", "rock_ice"), "drift": ("drift", "plank_dark")}[kind]
    parts = []
    for side in (-1, 1):
        x = side * 3.0
        if kind == "clay":
            rows = [[(x + a * r, c * r, z) for a, c in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for r, z in ((0.62, -0.8), (0.5, 2.6), (0.42, 5.0))]
            parts += [br.loft([[Vector(p) for p in row] for row in rows], body), box((x - 0.52, -0.52, 5.0), (x + 0.52, 0.52, 5.25), foot)]
            parts += [block((x, y, z), (0.9 if y == 0 else 0.14, 0.14 if y == 0 else 0.9, 0.14), "log", loose=True) for z in (2.9, 4.5) for y in (0,)]
        elif kind == "drift":
            parts += [tube([(x, 0, -0.8), (x + side * 0.12, 0.05, 2.4), (x - side * 0.05, 0, 5.4)], 0.36, "drift", 9), lathe([(0.42, 1.4), (0.44, 1.5), (0.42, 1.95), (0.4, 2.0)], "canvas", 9, (x + side * 0.08, 0)), lathe([(0.42, -0.2), (0.62, 0.0), (0.6, 0.35), (0.4, 0.6)], "rock", 9, (x, 0))]
        else:
            parts += [box((x - 0.4, -0.4, -0.8), (x + 0.4, 0.4, 5.2), body, True), box((x - 0.46, -0.46, 0), (x + 0.46, 0.46, 0.9), foot, True)]
            parts += place([pagoda(0.9, 0, 0.7, 0.25, "roof_snow" if kind == "ice" else "roof_night", 0.12)], (x, 0, 5.2))
        parts += [box((x - 0.44, -0.44, 3.5), (x + 0.44, 0.44, 4.0), "stripe", True), cloth(0.75, 2.6, 4.8, "flag", y=-0.6, x=x, sway=0.06)]
        parts += [lathe([(0.1, -0.2), (0.07, 0.9), (0.4, 1.2), (0.36, 1.2), (0.05, 1.0)], "night", 8, (side * 3.9, -0.7))] + place(fire((0, 0, 0), 0.8), (side * 3.9, -0.7, 1.1))
    parts += [box((-3.6, -0.22, 4.3), (3.6, 0.22, 4.75), "drift" if kind == "drift" else "night", True), box((-3.2, -0.16, 3.75), (3.2, 0.16, 3.95), "plank_dark", True)]
    if kind == "ice":
        parts += [box((-3.65, -0.27, 4.75), (3.65, 0.27, 4.9), "roof_snow", True)] + [lathe([(0.02, 3.35 - 0.1 * (i % 3)), (0.07, 3.76)], "rock_ice", 5, (-2.2 + i * 0.55, -0.1)) for i in range(9)]
    return parts + mask((0, -0.32, 4.55), 1.7)


def leaf(wide, high, kind):
    """One leaf of a door, with its hinge at the origin. Both of its faces look alike."""
    if kind == "home":
        parts = [box((0.02, -0.045, 0.02), (wide - 0.01, 0.045, high), "roof_teal_plain")]
        for y in (-0.05, 0.05):
            parts += [block((wide / 2, y, z), (wide - 0.06, 0.05, 0.16), "plank", loose=True) for z in (0.12, high * 0.52, high - 0.1)]
            parts += [block((x, y, high / 2), (0.13, 0.05, high - 0.04), "plank", loose=True) for x in (0.09, wide - 0.09)]
            # A round window of warm light, with a cross in it.
            parts += [lathe([(0.3, -0.012), (0.3, 0.012)], "plank_dark", 16).moved(Matrix.Translation((wide / 2, y * 1.02, high * 0.76)) @ Matrix.Rotation(math.pi / 2, 4, "X")),
                      lathe([(0.24, -0.02), (0.24, 0.02)], "glow_warm", 16).moved(Matrix.Translation((wide / 2, y * 1.06, high * 0.76)) @ Matrix.Rotation(math.pi / 2, 4, "X")),
                      block((wide / 2, y * 1.5, high * 0.76), (0.5, 0.03, 0.04), "plank_dark", loose=True), block((wide / 2, y * 1.5, high * 0.76), (0.04, 0.03, 0.5), "plank_dark", loose=True),
                      block((wide - 0.2, y * 1.9, 1.02), (0.05, 0.06, 0.26), "gold", loose=True)]
        return parts
    rng, parts = random.Random(int(wide * 10)), []
    count = round(wide / 0.42)
    for i in range(count):
        x = (i + 0.5) * wide / count
        top = high + (0.0 if kind == "fort" else rng.uniform(-0.12, 0.12))
        parts.append(block((x, 0, top / 2 + 0.05), (wide / count - 0.02, 0.1, top - 0.1), ("night", "canvas_dark")[i % 2] if kind == "fort" else ("log", "plank_dark")[i % 3 == 0], loose=True))
    metal = "gold" if kind == "fort" else "night"
    for y in (-0.085, 0.085):
        parts += [block((wide / 2, y, z * high), (wide - 0.04, 0.07, 0.2), metal, loose=True) for z in (0.16, 0.84)]
        slope = math.atan2(high * 0.62, wide - 0.2)
        parts.append(block((wide / 2, y, high / 2), (math.hypot(wide - 0.2, high * 0.62), 0.05, 0.16), "plank_dark" if kind != "fort" else metal, Matrix.Rotation(-slope if y < 0 else -slope, 3, "Y"), True))
        parts += [block((wide / 2, y * 0.95, high * 0.5), (wide - 0.03, 0.045, 0.42), "stripe", loose=True), block((wide - 0.16, y * 1.6, 1.15), (0.08, 0.09, 0.4), metal, loose=True)]
    return parts


def gate_wreck():
    """What is left of a gate that was broken through: one leaf flat beside the way, one leaning."""
    parts = place(leaf(2.4, 3.1, "camp"), (2.75, -1.0, 0.1), 0.35, 1.0, (math.pi / 2, 0)) + place(leaf(2.4, 3.1, "camp"), (-3.0, 0.75, 0.0), math.pi * 0.93, 1.0, (0.24, 0))
    rng = random.Random(9)
    return parts + [block((side * rng.uniform(2.8, 4.4), rng.uniform(-2.6, 2.4), 0.08), (rng.uniform(0.7, 1.3), 0.16, 0.1), "plank_dark", Matrix.Rotation(rng.uniform(0, 3), 3, "Z"), True) for side in (-1, 1) for _ in range(4)]


def camp_wall(kind, seed, length=4.0):
    """A piece of wall for where logs would not grow: clay, packed snow over stakes, or driftwood."""
    rng, half = random.Random(seed), length / 2
    if kind == "clay":
        parts = [box((-half, -0.42, -0.9), (half, 0.42, 0.7), "clay_dark"), box((-half, -0.32, 0.6), (half, 0.32, 2.7), "clay"), box((-half, -0.36, 1.75), (half, -0.3, 2.1), "stripe", True)]
        parts += [box((-half + i * length / 4 + 0.12, -0.32, 2.7), (-half + (i + 1) * length / 4 - 0.12, 0.32, rng.uniform(3.05, 3.4)), "clay") for i in range(4)]
        return parts + [tube([(x, -0.75, 2.4), (x, 0.7, 2.4)], 0.07, "log", 6) for x in (-1.3, 0.1, 1.4)]
    if kind == "ice":
        parts = [box((-half, -0.45, -0.9), (half, 0.45, 0.9), "rock_ice")]
        for i in range(6):
            x, high = -half + (i + 0.5) * length / 6, rng.uniform(2.8, 3.3)
            parts += [block((x, 0, high / 2), (length / 6 - 0.03, 0.42, high), "armor" if i % 2 else "rock_ice", loose=True), block((x, 0, high + 0.05), (length / 6 + 0.04, 0.6, 0.2), "roof_snow", loose=True)]
        return parts + [box((-half, -0.27, 1.75), (half, -0.21, 2.1), "stripe", True), lump((rng.uniform(-1, 1), -0.45, 0.1), 0.75, "roof_snow", seed, squash=(1.6, 0.6, 0.55), detail=2)]
    parts = [tube([(x, 0.1, -0.9), (x + rng.uniform(-0.1, 0.1), 0.1, 3.3)], 0.13, "log", 6) for x in (-half + 0.1, 0.0, half - 0.1)]
    for row in range(7):
        z = 0.25 + row * 0.42
        parts.append(block((rng.uniform(-0.05, 0.05), -0.04, z), (length + rng.uniform(-0.1, 0.12), 0.12, 0.37), ("drift", "plank_light", "drift", "canvas_dark")[rng.randrange(4)], Matrix.Rotation(rng.uniform(-0.03, 0.03), 3, "Y"), True))
    parts += [block((0, -0.13, 1.95), (length, 0.05, 0.3), "stripe", loose=True)]
    return parts + ([lathe([(0.42, -0.06), (0.5, 0), (0.42, 0.06)], "canvas", 14).moved(Matrix.Translation((0.7, -0.2, 1.2)) @ Matrix.Rotation(math.pi / 2, 4, "X"))] if seed % 2 else [])


def cover_wall():
    """A shield wall on two feet: hides who crouches, and may be shot over."""
    parts = [box((-1.3, -0.1, 0.08), (1.3, 0.05, 1.28), "armor"), box((-1.36, -0.13, 1.18), (1.36, 0.08, 1.32), "night", True), box((-1.36, -0.13, 0.05), (1.36, 0.08, 0.2), "night", True), box((-1.31, -0.13, 0.62), (1.31, -0.08, 0.9), "stripe", True)]
    for x in (-0.95, 0.95):
        parts += [block((x, 0.38, 0.55), (0.1, 0.1, 1.25), "plank_dark", Matrix.Rotation(0.62, 3, "X"), True), block((x, 0.3, 0.05), (0.14, 1.1, 0.1), "plank_dark", loose=True)]
    return parts + mask((0, -0.17, 0.72), 0.62, "armor", "night")


def cover_bags(paint):
    """Bags or blocks in three rows."""
    rng, parts = random.Random(5), []
    for row, count in enumerate((6, 5, 4)):
        for i in range(count):
            x = (i - (count - 1) / 2) * 0.5
            parts.append(lump((x, abs(x) * 0.1, 0.17 + row * 0.32), 0.3, paint, row * 7 + i, 0.12, (1.05, 0.8, 0.68), 2))
    return parts + [block((0, -0.03, 0.03), (3.1, 0.6, 0.08), "plank_dark", loose=True)]


def log_pile():
    parts = [tube([(-1.5, y, z), (1.5, y, z)], 0.24, "log" if i % 2 else "bark", 9) for i, (y, z) in enumerate(((-0.48, 0.24), (0, 0.24), (0.48, 0.24), (-0.24, 0.64), (0.24, 0.64), (0, 1.04)))]
    return parts + [block((x, s * 0.72, 0.5), (0.1, 0.1, 1.2), "plank_dark", loose=True) for x in (-1.1, 1.1) for s in (-1, 1)]


def guard_post():
    """A roofed stand with a lamp, open to three sides, for whoever watches the gate."""
    parts = [box((-1.05, -1.05, -0.4), (1.05, 1.05, 0.14), "plank"), box((-1.0, 0.86, 0.14), (1.0, 0.98, 2.3), "armor", True), box((-1.02, 0.8, 1.3), (1.02, 0.86, 1.6), "stripe", True)]
    parts += [block((x, y, 1.2), (0.13, 0.13, 2.5), "night", loose=True) for x in (-0.95, 0.95) for y in (-0.95, 0.92)]
    return parts + [pagoda(2.0, 2.45, 0.95, 0.4, "roof_night", 0.2), lathe([(0.03, 1.95), (0.14, 2.0), (0.14, 2.25), (0.03, 2.3)], "glow_warm", 8), tube([(0, 0, 2.3), (0, 0, 2.6)], 0.02, "night", 4)]


def supply_cart():
    """A two-wheeled cart under a cloth."""
    parts = [box((-0.85, -1.4, 0.75), (0.85, 1.4, 0.87), "plank", True)] + [box((s * 0.85 - 0.04, -1.4, 0.8), (s * 0.85 + 0.04, 1.4, 1.25), "plank_dark", True) for s in (-1, 1)] + [box((-0.85, y - 0.04, 0.8), (0.85, y + 0.04, 1.25), "plank_dark", True) for y in (-1.36, 1.36)]
    for side in (-1, 1):
        turn = Matrix.Translation((side * 1.0, 0.1, 0.62)) @ Matrix.Rotation(math.pi / 2, 4, "Y")
        parts += [lathe([(0.62, -0.05), (0.62, 0.05)], "plank_dark", 16).moved(turn), lathe([(0.5, -0.06), (0.5, 0.06)], "plank_light", 16).moved(turn), lathe([(0.13, -0.12), (0.13, 0.12)], "night", 8).moved(turn)]
        parts.append(tube([(side * 0.7, -1.3, 0.8), (side * 0.5, -2.7, 0.5)], 0.06, "log", 6))
    return parts + [lump((0, 0.1, 1.2), 0.85, "canvas", 4, 0.16, (0.92, 1.45, 0.75), 2), box((-0.86, -0.25, 1.24), (0.86, 0.35, 1.3), "stripe", True)]


def barricade(seed):
    """Crossed stakes to hide behind and to walk around."""
    parts = [tube([(-1.5, 0, 0.75), (1.5, 0, 0.75)], 0.12, "log", 6)]
    for i in range(5):
        x = -1.2 + i * 0.6
        for side in (-1, 1):
            parts.append(tube([(x, -side * 0.7, -0.1), (x, side * 0.35, 1.1), (x, side * 0.55, 1.35)], 0.075, "plank_dark" if i % 2 else "log", 5, end_radius=0.02))
    return parts + [block((0, -0.62, 0.45), (2.6, 0.08, 0.75), "armor", Matrix.Rotation(-0.42, 3, "X"), True), block((0, -0.68, 0.5), (2.62, 0.06, 0.2), "stripe", Matrix.Rotation(-0.42, 3, "X"), True)]


def crates(seed):
    rng, parts = random.Random(seed), []
    spots = [((-0.62, 0), 0, 1.15), ((0.62, 0.1), 0, 1.05), ((-0.05, 0.05), 1.15, 0.9)] if seed % 2 else [((0, 0), 0, 1.2), ((1.15, 0.25), 0, 0.85), ((-1.1, 0.2), 0, 0.8)]
    for (x, y), z, size in spots:
        turn = Matrix.Rotation(rng.uniform(-0.25, 0.25), 3, "Z")
        color = rng.choice(("plank", "armor", "canvas_dark"))
        parts += [block((x, y, z + size / 2), (size, size, size), color, turn, True)]
        for edge in (0.06, size - 0.06):
            parts.append(block((x, y, z + edge), (size + 0.06, size + 0.06, 0.12), "plank_dark" if color == "plank" else "night", turn, True))
        parts.append(block((x, y, z + size / 2), (0.16, size + 0.05, size * 0.98), "stripe" if color != "plank" else "plank_dark", turn, True))
    if seed % 2 == 0:
        parts += [lathe([(0.36, z), (0.44, z + 0.5), (0.36, z + 1.0)], "log", 12, (0.3, 1.1)) for z in (0,)] + [lathe([(0.45, 0.3), (0.45, 0.42)], "night", 12, (0.3, 1.1))]
    return parts


def camp_banner(leader=False):
    parts = [tube([(0, 0, -0.6), (0, 0, 6.6)], 0.09, "night", 6), tube([(-0.85, 0, 5.9), (0.85, 0, 5.9)], 0.05, "gold" if leader else "night", 6), lathe([(0.02, 6.5), (0.16, 6.75), (0.02, 7.2)], "gold" if leader else "stripe", 6)]
    return parts + [cloth(1.5, 3.9, 5.9, "wine" if leader else "flag", y=-0.1, sway=0.16)] + mask((0, -0.17, 4.75), 0.95, "gold" if leader else "armor", "armor" if leader else "night")


def camp_fire():
    rng = random.Random(3)
    parts = [chunk(rng, (math.cos(i * 0.785) * 0.95, math.sin(i * 0.785) * 0.95, 0.12), (0.46, 0.4, 0.4), "rock_dark") for i in range(8)]
    parts += [tube([(math.cos(a) * 0.6, math.sin(a) * 0.6, 0.1), (math.cos(a) * -0.05, math.sin(a) * -0.05, 0.62)], 0.09, "bark", 6) for a in (0.2, 1.5, 2.8, 4.0, 5.2)]
    for a in (0.9, 3.0, 5.1):
        x, y = math.cos(a) * 2.5, math.sin(a) * 2.5
        parts.append(tube([(x - math.sin(a) * 0.9, y + math.cos(a) * 0.9, 0.22), (x + math.sin(a) * 0.9, y - math.cos(a) * 0.9, 0.22)], 0.24, "log", 8))
    return parts + fire((0, 0, 0.12), 1.25)


def brazier():
    parts = [tube([(math.cos(a) * 0.5, math.sin(a) * 0.5, -0.1), (math.cos(a) * 0.2, math.sin(a) * 0.2, 1.1)], 0.05, "night", 5) for a in (0.5, 2.6, 4.7)]
    return parts + [lathe([(0.12, 0.95), (0.42, 1.1), (0.55, 1.35), (0.46, 1.35), (0.1, 1.15)], "night", 10)] + fire((0, 0, 1.15), 1.0)


def weapon_rack():
    parts = [block((x, 0, 0.75), (0.12, 0.12, 1.6), "plank_dark", loose=True) for x in (-1.1, 1.1)] + [block((x, 0, 0.05), (0.12, 0.9, 0.12), "plank_dark", loose=True) for x in (-1.1, 1.1)]
    parts += [block((0, 0, z), (2.3, 0.1, 0.12), "plank", loose=True) for z in (0.5, 1.3)]
    for i in range(5):
        x = -0.85 + i * 0.42
        parts += [tube([(x, -0.22, 0.02), (x, -0.06, 1.9)], 0.03, "night", 5), block((x, -0.04, 2.1), (0.2, 0.04, 0.55), "steel_blade" if i % 2 else "armor", loose=True), block((x, -0.07, 1.75), (0.14, 0.09, 0.1), "stripe", loose=True)]
    return parts


def dummy():
    parts = [tube([(0, 0, -0.3), (0, 0, 1.9)], 0.08, "log", 6), tube([(-0.7, 0, 1.35), (0.7, 0, 1.35)], 0.07, "log", 6), lathe([(0.2, 0.75), (0.32, 1.0), (0.34, 1.35), (0.2, 1.55)], "canvas", 10), lathe([(0.35, 1.1), (0.36, 1.22)], "stripe", 10)]
    return parts + mask((0, -0.14, 1.85), 0.5)


def fort_wall(length=8.0):
    """The stronghold's wall, with a walk behind its battlements."""
    parts = [box((-length / 2, -0.9, -1.5), (length / 2, 0.9, 5.4), "armor"), box((-length / 2, -1.1, -1.5), (length / 2, 1.1, 0.9), "night"), box((-length / 2, -0.96, 3.9), (length / 2, -0.86, 4.5), "stripe"), box((-length / 2, -1.25, 5.4), (length / 2, 1.5, 5.7), "night")]
    parts += [box((-length / 2 + i * 2 + 0.3, -1.25, 5.7), (-length / 2 + i * 2 + 1.7, -0.9, 6.7), "armor") for i in range(int(length / 2))]
    parts += [box((-length / 2 + i * 4 + 1.7, -1.2, 0.9), (-length / 2 + i * 4 + 2.3, -0.88, 5.4), "night") for i in range(int(length / 4))]
    return parts


def fort_stairs():
    """Leads from the yard up to the walk of the wall."""
    return stairs((0, 0, 0), 2.0, 0.3, 0.4, 5.7, "night") + [box((-1.0, 7.6, 5.4), (1.0, 9.4, 5.7), "night", True)]


def fort_gate():
    parts = []
    for side in (-1, 1):
        x = side * 5.0
        parts += [box((x - 2.0, -2.2, -1.5), (x + 2.0, 2.2, 9.0), "armor"), box((x - 2.15, -2.35, -1.5), (x + 2.15, 2.35, 1.2), "night"), box((x - 2.08, -2.28, 6.6), (x + 2.08, 2.28, 7.3), "stripe"), box((x - 2.3, -2.5, 9.0), (x + 2.3, 2.5, 9.3), "gold")]
        parts += place([pagoda(4.2, 0, 2.6, 0.8, "roof_night", 0.5)], (x, 0, 9.3)) + [cloth(1.9, 5.2, 8.4, "wine", y=-2.45, x=x, sway=0.08)] + mask((x, -2.55, 6.9), 1.3, "gold", "armor")
    parts += [box((-3.1, -1.4, 5.6), (3.1, 1.4, 8.0), "armor"), box((-3.1, -1.5, 5.4), (3.1, 1.5, 5.7), "gold"), box((-3.1, -1.5, 7.9), (3.1, 1.5, 8.3), "night")]
    return parts + mask((0, -1.62, 6.9), 2.3, "gold", "stripe")


def fort_tower():
    parts = [box((-2.6, -2.6, -1.5), (2.6, 2.6, 9.0), "armor"), box((-2.8, -2.8, -1.5), (2.8, 2.8, 1.4), "night"), box((-2.68, -2.68, 6.4), (2.68, 2.68, 7.1), "stripe"), box((-3.0, -3.0, 9.0), (3.0, 3.0, 9.4), "night")]
    parts += [block((x, y, 10.6), (0.4, 0.4, 2.6), "night") for x in (-2.4, 2.4) for y in (-2.4, 2.4)]
    parts += [pagoda(5.4, 11.8, 3.2, 1.1, "roof_night", 0.6), lathe([(0.12, 14.8), (0.2, 15.4), (0.02, 17.0)], "gold", 8)] + fire((0, 0, 9.5), 1.8)
    return parts + [box((-0.35, -2.75, z), (0.35, -2.55, z + 1.5), "glow_warm") for z in (3.0, 7.4)]


def fort_hall():
    """Sovra's hall: columns, a red carpet, and a golden throne under a two-storey roof."""
    w, d, h = 22.0, 28.0, 8.0
    parts = room(w, d, h, "armor", [("front", 0, 5.0, 0.3, 5.2)], [(s, y, 1.4, 2.4, 6.0) for s in ("left", "right") for y in (-9, -3, 3, 9)], 0.5, "night", 0.3)
    parts += [box((-w / 2 - 1.2, -d / 2 - 3.0, -0.8), (w / 2 + 1.2, d / 2 + 1.2, 0.15), "rock_dark")] + stairs((0, -d / 2 - 3.8, -0.15), 8.0, 0.16, 0.5, 0.45, "marble")
    for x in (-w / 2, w / 2):
        parts += [box((x - 0.35, y - 0.35, 0), (x + 0.35, y + 0.35, h + 0.1), "night") for y in (-14, -6, 0, 6, 14)]
        parts.append(box((x - 0.3, -d / 2, 6.6), (x + 0.3, d / 2, 7.1), "stripe"))
    for x in (-5.0, 5.0):
        for y in (-10, -5, 0, 5, 10):
            parts += [lathe([(0.75, 0.3), (0.75, 0.8), (0.48, 1.0), (0.44, 7.6), (0.7, 8.0)], "marble", 14, (x, y)), lathe([(0.5, 6.2), (0.5, 6.7)], "gold", 14, (x, y)), cloth(1.1, 4.0, 6.0, "wine", y=y - 0.55, x=x, sway=0.05)]
    under = [pagoda(w, h, 3.6, 2.4, "roof_night", 1.1, 0.5), box((-6.5, -6.5, 10.6), (6.5, 6.5, 13.4), "armor"), box((-6.6, -6.6, 12.0), (6.6, 6.6, 12.5), "stripe"), pagoda(13.0, 13.3, 4.6, 1.8, "roof_night", 1.0), lathe([(0.3, 17.6), (0.55, 18.4), (0.05, 21.0)], "gold", 8)]
    for part in under[:1]:
        part.moved(Matrix.Diagonal((1, d / w, 1, 1)))
    parts += under + [box((-1.6, -d / 2 - 1, 0.3), (1.6, 8.0, 0.33), "wine")]
    parts += stairs((0, 6.4, 0.3), 9.0, 0.25, 0.55, 1.0, "marble") + [box((-4.5, 8.55, 0.3), (4.5, 13.2, 1.3), "marble")]
    parts += [box((-1.3, 10.6, 1.3), (1.3, 12.4, 2.0), "gold"), box((-1.0, 10.5, 2.0), (1.0, 11.9, 2.15), "wine"), box((-1.35, 11.9, 1.3), (1.35, 12.4, 5.2), "gold"), box((-1.0, 11.82, 2.3), (1.0, 11.92, 4.6), "wine")]
    parts += [box((s * 1.5 - 0.2, 10.6, 1.9), (s * 1.5 + 0.2, 12.3, 2.7), "gold") for s in (-1, 1)] + [br.prism([(-0.3 + s * 1.0, 5.1), (0.3 + s * 1.0, 5.1), (s * 1.25, 6.6 + (s == 0) * 0.9)], 11.95, 12.35, "gold") for s in (-1, 0, 1)]
    for x in (-3.6, 3.6):
        parts += place(brazier(), (x, 9.3, 1.3), 0, 1.2)
    parts += frame((0, -d / 2 + 0.25), 5.0, 0.3, 5.2, "gold", thick=0.4, deep=1.0) + mask((0, -d / 2 - 0.55, 6.5), 2.6, "gold", "stripe")
    return parts


# --- The player's house -----------------------------------------------------


def home():
    """One wide room under an open roof, a sleeping corner on a low step, and a terrace."""
    w, d, h = 11.0, 8.4, 3.3
    parts = room(w, d, h, "plaster", [("front", -1.6, DOOR + 0.2, 0.3, HEAD + 0.3), ("right", -1.6, DOOR + 0.2, 0.3, HEAD + 0.3)],
                 [("front", 2.9, 2.6, 1.1, 2.6), ("left", 0.8, 2.6, 1.1, 2.6), ("back", -2.6, 2.2, 1.3, 2.6), ("back", 2.8, 2.2, 1.3, 2.6), ("right", 2.0, 1.8, 1.1, 2.6)], 0.22, "plank_light", 0.3)
    parts += gable(w, d, h, 3.0, 1.1, "roof_teal", 0.55, 0.2) + gable_ends(w, d, h, 3.0, "plaster", 0.55)
    parts += [box((-w / 2 - 0.15, -d / 2 - 0.15, -0.6), (w / 2 + 0.15, d / 2 + 0.15, 0.24), "rock")]
    for x in (-w / 2, w / 2):
        for y in (-d / 2, d / 2):
            parts.append(block((x, y, h / 2), (0.3, 0.3, h + 0.1), "plank_dark", loose=True))
        parts.append(block((x, 0, h - 0.06), (0.3, d + 0.2, 0.24), "plank_dark", loose=True))
    parts += [block((0, y, h - 0.06), (w + 0.2, 0.3, 0.24), "plank_dark", loose=True) for y in (-d / 2, d / 2)]
    parts += [block((x, 0, h + 0.05), (0.2, d, 0.24), "plank", loose=True) for x in (-2.6, 1.6)] + [block((x, 0, h + 1.5), (0.18, 0.18, 2.8), "plank", loose=True) for x in (-2.6, 1.6)]
    for x, y, wide, foot, head, axis in ((-1.6, -d / 2 + 0.11, DOOR + 0.2, 0.3, HEAD + 0.3, "x"), (w / 2 - 0.11, -1.6, DOOR + 0.2, 0.3, HEAD + 0.3, "y"), (2.9, -d / 2 + 0.11, 2.6, 1.1, 2.6, "x"),
                                         (-w / 2 + 0.11, 0.8, 2.6, 1.1, 2.6, "y"), (-2.6, d / 2 - 0.11, 2.2, 1.3, 2.6, "x"), (2.8, d / 2 - 0.11, 2.2, 1.3, 2.6, "x"), (w / 2 - 0.11, 2.0, 1.8, 1.1, 2.6, "y")):
        parts += frame((x, y), wide, foot, head, "plank", axis)
    # Front steps under a small roof, and the terrace on the sunny side. The steps are so low
    # that one walks up them from a standstill too.
    parts += stairs((-1.6, -d / 2 - 1.8, 0), 2.6, 0.075, 0.28, 0.3, "rock")
    parts += [box((-2.9, -d / 2 - 0.98, -0.4), (-0.3, -d / 2, 0.3), "rock", True)]
    parts += [p.moved(Matrix.Translation((-1.6, -d / 2 - 0.93, 0))) for p in gable(2.4, 1.3, 2.95, 0.7, 0.3, "roof_teal", 0.2, 0.12)]
    parts += [tube([(-1.6 + s * 1.25, -d / 2 - 1.35, 0), (-1.6 + s * 1.25, -d / 2 - 1.35, 3.0)], 0.09, "plank_dark", 7) for s in (-1, 1)]
    e = w / 2
    parts += [box((e, -4.2, -0.4), (e + 4.6, 2.6, 0.26), "plank")] + [box((e + 1.2, -4.8, -0.4), (e + 3.4, -4.2, 0.13), "plank", True)]
    parts += [block((e + 4.5, y, 0.75), (0.1, 0.1, 1.0), "plank_dark", loose=True) for y in (-4.1, -1.9, 0.3, 2.5)] + [block((e + 4.5, -0.8, 1.22), (0.14, 6.8, 0.1), "plank_dark", loose=True), block((e + 2.3, 2.5, 1.22), (4.5, 0.14, 0.1), "plank_dark", loose=True)]
    parts += [block((e + x, 2.5, 0.75), (0.1, 0.1, 1.0), "plank_dark", loose=True) for x in (0.2, 2.3)]
    parts += [tube([(e + x, y, 0.2), (e + x, y, 3.0)], 0.09, "plank_dark", 7) for x in (4.4,) for y in (-4.0, 2.4)] + [block((e + 2.2, y, 3.0), (4.9, 0.14, 0.16), "plank_dark", loose=True) for y in (-4.0, -2.4, -0.8, 0.8, 2.4)]
    parts += place(table((0, 0), 1.3, 1.3, "plank_light", 0.74, False), (e + 2.4, 0.2, 0.26)) + [p.moved(Matrix.Translation((0, 0, 0.26))) for x, y in ((e + 1.2, 0.2), (e + 3.5, 0.2)) for p in chair((x, y), 0 if x > e + 2 else math.pi)]
    # Inside: kitchen, table, shelves, stove, and the bed on its step behind the beam.
    parts += [box((-4.9, 3.0, 0.3), (-0.9, 3.95, 1.2), "plank"), box((-4.95, 2.95, 1.2), (-0.85, 3.97, 1.28), "marble"), box((-5.25, -0.9, 0.3), (-4.5, 3.95, 1.2), "plank"), box((-5.27, -0.9, 1.2), (-4.45, 3.97, 1.28), "marble")]
    parts += [block((-1.6, 3.8, 2.95), (1.3, 0.35, 0.08), "plank_dark", loose=True), lathe([(0.16, 1.28), (0.22, 1.42), (0.12, 1.6)], "roof_red", 10, (-1.4, 3.4)), lathe([(0.24, 1.28), (0.28, 1.5), (0.26, 1.52)], "steel", 12, (-3.6, 3.45)), lathe([(0.12, 1.28), (0.16, 1.5), (0.07, 1.72)], "koi_blue", 10, (-4.9, 0.0))]
    parts += [lathe([(0.12, 1.28), (0.14, 1.45)], "vermilion", 8, (-4.85, -0.5)), lump((-4.85, -0.5, 1.62), 0.2, "leaf_green", 5, detail=2)]
    parts += [p.moved(Matrix.Translation((0, 0, 0.3))) for p in table((-2.2, 0.5), 1.7, 1.0, "plank_light", 0.76, False)] + [p.moved(Matrix.Translation((0, 0, 0.3))) for x, y, t in ((-2.7, 1.35, math.pi / 2), (-1.7, 1.35, math.pi / 2), (-2.7, -0.35, -math.pi / 2), (-1.7, -0.35, -math.pi / 2)) for p in chair((x, y), t)]
    parts += [lathe([(0.1, 1.1), (0.15, 1.2), (0.12, 1.38)], "sky", 10, (-2.2, 0.5)), lump((-2.2, 0.5, 1.52), 0.18, "petal_a", 8, detail=2)]
    parts += [box((2.0, 1.2, 0.3), (5.28, 3.98, 0.5), "plank"), box((2.0, 0.85, 0.3), (5.28, 1.2, 0.4), "plank")] + [p.moved(Matrix.Translation((0, 0, 0.42))) for p in bed((3.55, 2.75), -math.pi / 2, "sheet", 2.3)]
    parts += [box((4.75, 1.3, 0.5), (5.2, 1.8, 1.0), "plank_dark", True), lathe([(0.12, 1.0), (0.05, 1.05), (0.04, 1.25)], "gold", 8, (4.98, 1.55)), lathe([(0.17, 1.22), (0.1, 1.46)], "glow_warm", 10, (4.98, 1.55))]
    parts += [plate(outline(2.6, 1.9, 2, 20), 0.3, 0.325, "rug", None)]
    parts += [p.moved(Matrix.Translation((3.2, -1.3, 0))) for p in [plate(outline(2.4, 2.4, 2, 22), 0.3, 0.33, "rug"), plate(outline(1.7, 1.7, 2, 22), 0.33, 0.35, "pillow")]]
    parts += [box((1.7, -3.95, 0.3), (4.2, -3.1, 0.72), "wine", True), box((1.7, -4.0, 0.3), (4.2, -3.75, 1.05), "wine", True), box((2.2, -3.7, 0.72), (2.75, -3.3, 0.95), "petal_b", True)]
    parts += shelf((-4.9, -2.7), 2.2) + stove((0.4, 3.35))
    parts += [lathe([(0.03, 2.72), (0.28, 2.78), (0.2, 3.1), (0.03, 3.14)], "glow_warm", 10, (x, y)) for x, y in ((-2.6, 0.5), (1.6, -1.2))]
    parts += [lathe([(0.1, 2.3), (0.13, 2.36), (0.1, 2.62)], "glow_warm", 8, (-3.2, -d / 2 - 0.35)), block((-3.2, -d / 2 - 0.18, 2.66), (0.08, 0.4, 0.06), "night", loose=True)]
    # The outside: beams on the plaster, brackets under the eaves, shutters, a sill of stone, and a lamp at the door.
    for x in (-4.2, 0.35):
        parts.append(block((x, -d / 2 - 0.03, 1.75), (0.16, 0.12, 3.0), "plank_dark", loose=True))
    for x in (-3.9, -1.3, 1.3, 3.9):
        parts.append(block((x, d / 2 + 0.03, 1.75), (0.16, 0.12, 3.0), "plank_dark", loose=True))
    for side in (-1, 1):
        parts += [block((x, side * (d / 2 + 0.3), 2.95), (0.12, 0.75, 0.12), "plank", Matrix.Rotation(side * 0.5, 3, "X"), True) for x in (-5.3, -3.9, 0.35, 5.3)]
        parts += [box((2.9 + side * 1.66 - 0.3, -d / 2 - 0.1, 1.06), (2.9 + side * 1.66 + 0.3, -d / 2 - 0.02, 2.64), "roof_teal_plain", True)]
        parts += [block((2.9 + side * 1.66, -d / 2 - 0.12, z), (0.52, 0.04, 0.07), "plank_light", loose=True) for z in (1.2, 1.5, 1.8, 2.1, 2.4)]
        parts += [box((-w / 2 - 0.1, 0.8 + side * 1.66 - 0.3, 1.06), (-w / 2 - 0.02, 0.8 + side * 1.66 + 0.3, 2.64), "roof_teal_plain", True)]
    parts += [box((-w / 2 - 0.02, -d / 2 - 0.06, 0.3), (-2.66, -d / 2, 0.95), "plank", True), box((-0.54, -d / 2 - 0.06, 0.3), (w / 2, -d / 2, 0.95), "plank", True)]
    parts += [box((-2.3, -d / 2 - 0.9, 0.3), (-0.9, -d / 2 - 0.3, 0.32), "rug", True), lathe([(0.17, 0.28), (0.24, 0.62), (0.2, 0.64)], "clay", 10, (-0.35, -d / 2 - 0.4)), lump((-0.35, -d / 2 - 0.4, 0.86), 0.3, "leaf_green", 7, detail=2), lump((-0.28, -d / 2 - 0.52, 1.06), 0.12, "petal_d", 3, detail=1)]
    parts += [box((3.0, d / 2 + 0.1, 0.0), (4.6, d / 2 + 0.75, 0.12), "rock", True)] + [tube([(3.1 + (i % 6) * 0.27 + (i // 6) * 0.13, d / 2 + 0.1, 0.26 + (i // 6) * 0.23), (3.1 + (i % 6) * 0.27 + (i // 6) * 0.13, d / 2 + 0.7, 0.26 + (i // 6) * 0.23)], 0.12, "log" if i % 3 else "pale_bark", 7) for i in range(16)]
    # Inside, along the walls: panels, curtains, pictures, herbs to dry, hooks with a hat, and a basket.
    inner_x, inner_y = w / 2 - 0.22, d / 2 - 0.22
    for low, high in ((-inner_x, -2.66), (-0.54, inner_x)):
        parts += [box((low, -inner_y, 0.3), (high, -inner_y + 0.04, 1.02), "plank_light", True), box((low, -inner_y, 1.0), (high, -inner_y + 0.08, 1.08), "plank", True)]
    parts += [box((inner_x - 0.04, -0.54, 0.3), (inner_x, 0.85, 1.02), "plank_light", True), box((inner_x - 0.08, -0.54, 1.0), (inner_x, 0.85, 1.08), "plank", True)]
    for x, y, along, wide in ((2.9, -inner_y + 0.1, "x", 1.5), (inner_x - 0.1, 2.0, "y", 1.1), (2.8, inner_y - 0.1, "x", 1.3)):
        at = (lambda a: (x + a, y)) if along == "x" else (lambda a: (x, y + a))
        parts.append(tube([(*at(-wide - 0.12), 2.78), (*at(wide + 0.12), 2.78)], 0.025, "plank_dark", 6))
        for side in (-1, 1):
            size = (0.34, 0.07, 1.6) if along == "x" else (0.07, 0.34, 1.6)
            parts.append(block((*at(side * wide), 1.98), size, "sheet", loose=True))
    parts += [block((0.35, -inner_y + 0.03, 1.95), (0.72, 0.05, 0.54), "plank_dark", loose=True), block((0.35, -inner_y + 0.06, 1.95), (0.6, 0.03, 0.42), "sky", loose=True), block((0.35, -inner_y + 0.08, 1.83), (0.6, 0.02, 0.17), "leaf_green", loose=True),
              block((1.2, -inner_y + 0.03, 2.15), (0.4, 0.05, 0.5), "plank_dark", loose=True), block((1.2, -inner_y + 0.06, 2.15), (0.3, 0.03, 0.4), "petal_a", loose=True)]
    parts += [tube([(-4.3, 2.9, 2.6), (-1.9, 2.9, 2.6)], 0.025, "plank_dark", 6)] + [lump((-4.1 + i * 0.42, 2.9, 2.38), 0.13, ("leaf_green", "petal_c", "leaf_dark", "petal_b")[i % 4], i, 0.3, (0.8, 0.8, 1.7), 1) for i in range(6)]
    parts += [block((inner_x - 0.03, 0.15, 1.85), (0.05, 1.1, 0.12), "plank_dark", loose=True), lathe([(0.02, 1.62), (0.13, 1.6), (0.24, 1.55), (0.25, 1.53)], "petal_b", 12, (inner_x - 0.2, -0.1)), block((inner_x - 0.1, 0.5, 1.5), (0.1, 0.36, 0.62), "wine", loose=True)]
    parts += [lathe([(0.22, 0.3), (0.3, 0.62), (0.27, 0.62), (0.2, 0.36)], "plank_light", 12, (1.45, 3.5))] + [tube([(1.3 + i * 0.1, 3.4, 0.36), (1.36 + i * 0.08, 3.6, 0.78)], 0.06, "log", 6) for i in range(3)]
    parts += [lathe([(0.2, 0.3), (0.28, 0.68), (0.25, 0.7)], "roof_red", 10, (4.75, -3.55)), lump((4.75, -3.55, 1.15), 0.45, "leaf_dark", 9, 0.35, (0.8, 0.8, 1.2), 2)]
    parts += [box((-4.2, -3.7, 0.3), (-3.95, -3.3, 0.36), "plank_dark", True), box((-3.8, -3.75, 0.3), (-3.65, -3.4, 0.52), "wine", True), box((-3.58, -3.75, 0.3), (-3.43, -3.4, 0.52), "wine", True)]
    # Flower boxes below the windows.
    rng = random.Random(4)
    parts += [box((1.5, -d / 2 - 0.5, 0.7), (4.3, -d / 2 - 0.06, 1.0), "plank_dark", True)] + [lump((1.7 + i * 0.3, -d / 2 - 0.28, 1.1 + rng.uniform(0, 0.08)), 0.2, rng.choice(("petal_a", "petal_b", "petal_d", "leaf_green")), i, detail=2) for i in range(9)]
    return parts


def chair(at, turn):
    parts = [box((-0.24, -0.24, 0.42), (0.24, 0.24, 0.48), "plank", True), box((0.19, -0.24, 0.48), (0.24, 0.24, 1.0), "plank", True)]
    return place(parts + [box((x - 0.03, y - 0.03, 0), (x + 0.03, y + 0.03, 0.42), "plank_dark", True) for x in (-0.2, 0.2) for y in (-0.2, 0.2)], (*at, 0), turn)


def shelf(at, height):
    x, y = at
    rng = random.Random(12)
    parts = [box((x - 0.3, y - 0.9, 0.3), (x - 0.25, y + 0.9, height + 0.3), "plank_dark", True)] + [box((x - 0.3, y + s * 0.9 - 0.04, 0.3), (x + 0.12, y + s * 0.9 + 0.04, height + 0.3), "plank_dark", True) for s in (-1, 1)]
    for level in range(4):
        z = 0.42 + level * 0.52
        parts.append(box((x - 0.28, y - 0.88, z), (x + 0.1, y + 0.88, z + 0.05), "plank", True))
        along = y - 0.8
        while along < y + 0.6 and level > 0:
            thick = rng.uniform(0.05, 0.1)
            parts.append(box((x - 0.22, along, z + 0.05), (x + 0.02, along + thick, z + rng.uniform(0.26, 0.38)), rng.choice(("stripe", "koi_blue", "petal_b", "roof_teal", "plaster", "wine")), True))
            along += thick + (0.25 if rng.random() < 0.12 else 0.008)
    return parts


def stove(at):
    x, y = at
    return [box((x - 0.55, y - 0.4, 0.3), (x + 0.55, y + 0.5, 1.25), "night", True), box((x - 0.62, y - 0.46, 1.25), (x + 0.62, y + 0.55, 1.33), "rock", True), box((x - 0.3, y - 0.42, 0.6), (x + 0.3, y - 0.36, 1.05), "glow_warm", True),
            tube([(x, y + 0.1, 1.3), (x, y + 0.1, 3.3)], 0.17, "night", 10), box((x - 0.42, y - 0.3, 3.2), (x + 0.42, y + 0.5, 7.0), "rock", True), lathe([(0.2, 7.15), (0.16, 7.6), (0.24, 7.66)], "clay_dark", 8, (x, y + 0.1)), box((x - 0.5, y - 0.38, 7.0), (x + 0.5, y + 0.58, 7.15), "rock_dark", True)]


def fence():
    parts = [block((x, 0, 0.45), (0.12, 0.12, 1.1), "plank_dark", loose=True) for x in (-1.45, 0, 1.45)]
    return parts + [block((0, -0.05, z), (3.0, 0.06, 0.14), "plaster", loose=True) for z in (0.42, 0.8)]


def flower_bed(seed):
    rng = random.Random(seed)
    parts = [plate(outline(3.4, 1.3, 2.6, 20), -0.2, 0.18, "rock"), plate(outline(3.1, 1.0, 2.6, 20), 0.1, 0.22, "soil")]
    for i in range(26):
        x, y = rng.uniform(-1.4, 1.4), rng.uniform(-0.38, 0.38)
        high = rng.uniform(0.3, 0.62)
        parts += [lump((x, y, 0.2 + high * 0.35), 0.17, "leaf_green", i, detail=1), lump((x, y, 0.2 + high), rng.uniform(0.1, 0.16), rng.choice(("petal_a", "petal_b", "petal_c", "petal_d")), i + 40, squash=(1, 1, 0.7), detail=1)]
    return parts


def vegetables():
    parts = [box((-2.0, -1.5, -0.2), (2.0, 1.5, 0.16), "plank_dark"), box((-1.9, -1.4, 0.1), (1.9, 1.4, 0.2), "soil")]
    for row in range(4):
        for i in range(6):
            x, y = -1.5 + i * 0.6, -1.05 + row * 0.7
            parts.append(lump((x, y, 0.32), 0.2 if row % 2 else 0.24, "leaf_green" if row % 2 else "leaf_dark", row * 7 + i, squash=(1, 1, 0.8), detail=1))
            if row % 2:
                parts.append(lump((x + 0.08, y - 0.12, 0.36), 0.09, "stripe" if row == 1 else "petal_b", i, 0.05, detail=1))
    return parts


def garden_bench():
    return [block((0, 0, 0.45), (1.8, 0.45, 0.08), "plank", loose=True), block((0, 0.24, 0.85), (1.8, 0.07, 0.4), "plank", loose=True)] + [block((s * 0.75, 0.05, 0.25), (0.1, 0.5, 0.55), "plank_dark", loose=True) for s in (-1, 1)]


def stone_lantern():
    return [lathe([(0.5, -0.2), (0.5, 0.15), (0.2, 0.25), (0.17, 1.05), (0.42, 1.15), (0.42, 1.25)], "rock", 8), lathe([(0.24, 1.25), (0.24, 1.65)], "glow_warm", 8)] + [block((math.cos(a) * 0.27, math.sin(a) * 0.27, 1.45), (0.08, 0.08, 0.42), "rock", loose=True) for a in (0.785, 2.356, 3.927, 5.498)] + [lathe([(0.62, 1.62), (0.66, 1.7), (0.3, 1.95), (0.12, 2.05), (0.02, 2.25)], "rock_dark", 8)]


def mailbox():
    return [tube([(0, 0, -0.3), (0, 0, 1.0)], 0.06, "plank_dark", 6), box((-0.18, -0.32, 1.0), (0.18, 0.28, 1.32), "stripe", True), lathe([(0.02, 1.3), (0.02, 1.62)], "night", 5, (0.2, 0.1)), box((0.19, -0.02, 1.48), (0.22, 0.22, 1.64), "petal_b", True)]


def blue_door():
    """What is left of the house in Sector 07 that Elin and her sister left: a front with a blue
    door, and behind it a wall with two coat hooks, one high and one at the height of a knee."""
    rng = random.Random(7)
    cutters = [box_cutter([((-0.62, -1, 0.15), (0.62, 1, 2.35)), ((1.3, -1, 1.0), (2.3, 1, 2.0))], "plank_dark")]
    # Broken off: a corner of the front, and most of the side.
    cutters.append(br.prism([(-3.2, 2.0), (-1.3, 3.4), (-3.2, 3.6)], -1, 1, "broken"))
    front = cut(box((-2.9, 0.0, -0.4), (2.9, 0.22, 3.0), "plaster"), [as_cutter(c) if isinstance(c, Part) else c for c in cutters])
    parts = [front, box((-3.0, -0.1, -0.5), (3.0, 3.2, 0.12), "plank"), box((-0.85, -0.7, -0.4), (0.85, 0.0, 0.1), "rock", True)]
    parts += frame((0, 0.08), 1.24, 0.15, 2.35, "pillow") + frame((1.8, 0.08), 1.0, 1.0, 2.0, "pillow")
    # The door stands ajar and swings inwards about its left side.
    turn = Matrix.Rotation(math.radians(48), 3, "Z")
    hinge = Vector((-0.6, 0.12, 1.22))
    leaf = [((0.6, 0, 0), (1.18, 0.08, 2.14), "blue"), ((0.6, -0.05, 0.5), (0.8, 0.05, 0.75), "sky"), ((0.6, -0.05, -0.55), (0.8, 0.05, 0.75), "sky"), ((1.06, -0.09, 0), (0.07, 0.12, 0.2), "gold")]
    parts += [block(hinge + turn @ Vector(at), size, paint, turn, True) for at, size, paint in leaf]
    parts += [box((-0.9, 2.9, 0.0), (2.9, 3.1, 2.5), "plaster", True), box((2.7, 0.2, 0.0), (2.9, 3.0, 1.3), "plaster", True)]
    for height in (1.75, 0.62):
        parts += [block((0.42, 2.87, height), (0.34, 0.06, 0.12), "plank_dark", loose=True), tube([(0.42, 2.85, height), (0.42, 2.7, height - 0.03), (0.42, 2.68, height + 0.07)], 0.028, "gold", 6)]
    parts += [chunk(rng, (rng.uniform(-3.4, -1.6), rng.uniform(0.6, 2.6), 0.2), [rng.uniform(0.2, 0.45)] * 3, "plaster") for _ in range(6)]
    parts += [block((-2.3, 1.7, 0.75), (2.2, 0.14, 0.2), "plank_dark", Matrix.Rotation(0.5, 3, "Y"), True)]
    return parts


def as_cutter(part):
    """A solid that cut() can take away from another."""
    mesh = bpy.data.meshes.new("Cutter")
    mesh.from_pydata(part.points, [], part.faces)
    br.add_slots(mesh)
    obj = bpy.data.objects.new("Cutter", mesh)
    bpy.context.collection.objects.link(obj)
    return obj


# --- Landmarks --------------------------------------------------------------


def obelisk(seed):
    rng, tall = random.Random(seed), (20, 15, 24)[seed % 3]
    parts = [lathe([(5.2, -1.2), (5.2, 0.25), (4.4, 0.25), (4.4, 0.5), (3.4, 0.5), (3.4, 0.75)], "marble", 8 if seed % 2 else 6)]
    if seed % 3 == 1:  # Three leaning shards around a floating one.
        for a in (0.4, 2.5, 4.6):
            parts.append(spire(rng, (math.cos(a) * 2.3, math.sin(a) * 2.3, 0.6), 0.9, tall * 0.62, "rock_dark", 4, 0.1, 0.05))
        parts.append(Part(ring(0.05, 6, 5.2) + ring(1.3, 6, 8.6) + ring(0.05, 6, 14.5), [(i, (i + 1) % 6, (i + 1) % 6 + 6, i + 6) for i in range(6)] + [(i + 6, (i + 1) % 6 + 6, (i + 1) % 6 + 12, i + 12) for i in range(6)], "crystal_a", True))
        return parts
    base = [(-1.5, -1.5), (1.5, -1.5), (1.5, 1.5), (-1.5, 1.5)]
    parts += [plate(base, 0.5, tall * 0.86, "rock_dark", [(x * 0.62, y * 0.62) for x, y in base]), plate([(x * 0.62, y * 0.62) for x, y in base], tall * 0.86, tall, "gold", [(x * 0.02, y * 0.02) for x, y in base])]
    for i in range(7):
        z = 2.2 + i * tall * 0.105
        wide = 1.5 - 0.57 * z / (tall * 0.86)
        for a in range(4):
            mark = [(-0.5, 0), (0.5, 0), (0, 0.55)] if i % 2 else [(-0.35, 0), (0.35, 0), (0.35, 0.3), (-0.35, 0.3)]
            parts += [br.prism([(x * wide, z + y) for x, y in mark], -wide - 0.08, -wide + 0.1, "glow_blue").moved(Matrix.Rotation(a * math.pi / 2, 4, "Z"))]
    return parts


def giant_sword(seed):
    rng, tall = random.Random(seed), 34 if seed % 2 else 26
    blade = [(-1.9, -4), (1.9, -4), (2.1, tall * 0.6), (-2.1, tall * 0.6)]
    parts = [br.prism(blade, -0.32, 0.32, "steel_blade"), br.prism([(-0.55, -4), (0.55, -4), (0.6, tall * 0.56), (0, tall * 0.6), (-0.6, tall * 0.56)], -0.42, 0.42, "glow_blue" if seed % 2 else "glow_pink")]
    parts += [br.prism([(-5, tall * 0.62), (-4.2, tall * 0.57), (4.2, tall * 0.57), (5, tall * 0.62), (4.0, tall * 0.65), (-4.0, tall * 0.65)], -0.7, 0.7, "gold"), tube([(0, 0, tall * 0.64), (0, 0, tall * 0.92)], 0.55, "wine", 10), lathe([(0.3, tall * 0.9), (1.1, tall * 0.94), (1.0, tall * 0.98), (0.1, tall)], "gold", 8)]
    parts = place(parts, (0, 0, 0), 0.4, 1, (0.2 if seed % 2 else -0.12, 0.1))
    for i in range(16):
        a, out = i * 2.4, rng.uniform(2.2, 7.0)
        size = rng.uniform(0.9, 3.0) * (1.2 - out / 10)
        parts.append(chunk(rng, (math.cos(a) * out, math.sin(a) * out, size * 0.12), (size, size * 0.8, size), "rock_dark"))
    return parts


def bell_tower(seed):
    storeys = 3 if seed % 2 else 2
    parts = [box((-4.2, -4.2, -1), (4.2, 4.2, 0.6), "rock")] + stairs((0, -5.6, 0), 2.4, 0.2, 0.47, 0.6, "rock")
    z, size = 0.6, 5.6
    for level in range(storeys):
        half, high = size / 2, 4.2 if level == 0 else 3.3
        parts += [block((x * half, y * half, z + high / 2), (0.36, 0.36, high), "vermilion", loose=True) for x in (-1, 1) for y in (-1, 1)]
        parts += [block((0, y * half, z + high - 0.4), (size + 0.8, 0.25, 0.35), "vermilion", loose=True) for y in (-1, 1)] + [block((x * half, 0, z + high - 0.4), (0.25, size + 0.8, 0.35), "vermilion", loose=True) for x in (-1, 1)]
        if level:
            parts += [block((0, y * half, z + 0.7), (size, 0.08, 0.1), "vermilion", loose=True) for y in (-1, 1)] + [block((x * half, 0, z + 0.7), (0.08, size, 0.1), "vermilion", loose=True) for x in (-1, 1)] + [box((-half, -half, z - 0.1), (half, half, z + 0.05), "plank", True)]
        parts.append(pagoda(size, z + high, 1.6 if level < storeys - 1 else 3.0, 1.5, "roof_blue" if seed % 3 else "roof_red", 0.65, 0.55 if level < storeys - 1 else 0.05))
        z, size = z + high + 1.4, size * 0.82
    parts += [lathe([(1.15, 1.9), (1.2, 2.1), (0.95, 2.6), (0.85, 3.5), (0.5, 3.9), (0.1, 4.0)], "gold", 16), tube([(0, 0, 3.9), (0, 0, 4.7)], 0.08, "night", 6), tube([(-2.6, 0, 2.6), (-1.35, 0, 2.6)], 0.16, "log", 8)]
    return parts + [lathe([(0.12, z + 1.3), (0.3, z + 1.9), (0.02, z + 3.4)], "gold", 8)]


def moon_gate(seed):
    radius, wide = (4.6, 3.8, 5.4)[seed % 3], (1.0, 0.8)[seed % 2]
    paint = ("marble", "rock_dark", "marble")[seed % 3]
    points, faces, count = [], [], 40
    for i in range(count):
        a = math.tau * i / count
        rough = 1 + (0.03 * noise.noise(Vector((i, seed, 0)) * 0.9) if seed % 2 else 0)
        for r, y in ((radius, -wide), (radius + 1.3 * rough, -wide * 0.8), (radius + 1.3 * rough, wide * 0.8), (radius, wide)):
            points.append(Vector((math.cos(a) * r, y, math.sin(a) * r + radius - 0.35)))
    for i in range(count):
        for k in range(4):
            a, b = i * 4 + k, i * 4 + (k + 1) % 4
            c, d = (i + 1) % count * 4 + (k + 1) % 4, (i + 1) % count * 4 + k
            faces.append((a, d, c, b))
    parts = [Part(points, faces, paint, True)]
    for i in range(12):
        a = math.tau * (i + 0.5) / 12
        parts.append(block((math.cos(a) * (radius + 0.65), -wide * 0.95, math.sin(a) * (radius + 0.65) + radius - 0.35), (0.5, 0.12, 0.5), "glow_blue", Matrix.Rotation(-a, 3, "Y"), True))
    parts += [box((-radius - 1.8, -2.4, -1), (radius + 1.8, 2.4, 0.14), "rock")]
    if seed % 3 == 2:
        parts += [lump((s * (radius + 1.2), 0, 1.0), 1.6, "leaf_pink", 7 + s, 0.2, (1, 0.9, 0.8)) for s in (-1, 1)]
    return parts


def windmill(seed):
    parts = [lathe([(4.2, -1), (4.2, 0.4), (3.6, 0.5), (2.9, 7), (2.4, 11)], "plaster" if seed % 2 else "rock", 14), lathe([(3.0, 10.7), (3.1, 11.1), (1.8, 13.0), (0.1, 14.2)], ("roof_red", "roof_blue")[seed % 2], 14)]
    parts += [lathe([(3.55, 6.0), (3.55, 6.25), (2.9, 6.25)], "plank", 14), box((-0.85, -3.75, 0.4), (0.85, -3.2, 2.7), "plank_dark", True)] + [box((-0.4, -3.0 - (9 - z) * 0.07, z), (0.4, -2.5, z + 1.0), "glow_warm", True) for z in (4.2, 8.2)]
    parts += [tube([(0, -2.0, 10.6), (0, -4.2, 10.6)], 0.22, "plank_dark", 8)]
    for i in range(4 if seed % 2 else 5):
        angle = math.tau * i / (4 if seed % 2 else 5) + 0.35
        sail = [block((0, -4.1, 3.9), (0.18, 0.18, 7.4), "plank_dark", loose=True), block((0.75, -4.1, 4.3), (1.4, 0.05, 6.2), "canvas", loose=True)] + [block((0.7, -4.16, 1.4 + k * 1.15), (1.5, 0.06, 0.08), "plank_dark", loose=True) for k in range(6)]
        parts += [p.moved(Matrix.Translation((0, 0, 10.6)) @ Matrix.Rotation(angle, 4, "Y")) for p in sail]
    return parts


def torii(scale=1.0, paint="vermilion"):
    parts = []
    for s in (-1, 1):
        parts += [tube([(s * 2.75, 0, -0.8), (s * 2.35, 0, 5.4)], 0.3, paint, 12), lathe([(0.48, -0.4), (0.48, 0.55)], "night", 12, (s * 2.72, 0))]
    top = [(x / 6 * 4.1, 0, 5.75 + 0.55 * abs(x / 6) ** 2.4) for x in range(-6, 7)]
    parts += [sheet([[(p[0], y, p[2] + 0.3 + (0.12 if y == 0 else 0)) for p in (top if True else [])] for y in (0.42, 0, -0.42)], 0.5, "night"), sheet([[(p[0] * 0.95, y, p[2] - 0.15) for p in top] for y in (0.3, -0.3)], 0.36, paint)]
    parts += [block((0, 0, 4.4), (5.6, 0.3, 0.42), paint, loose=True), block((0, -0.02, 5.0), (0.75, 0.36, 0.85), "gold", loose=True)]
    return place(parts, scale=scale)


def gate_row(seed):
    rng, parts = random.Random(seed), []
    count = (6, 9, 4)[seed % 3]
    for i in range(count):
        t = i - (count - 1) / 2
        bend = 0.10 * t * (1 if seed % 2 else -1)
        parts += place(torii((1.0, 0.72, 1.35)[seed % 3]), (math.sin(bend) * t * 1.2, t * (3.0, 2.2, 5.0)[seed % 3], 0), bend)
    return parts + [p.moved(Matrix.Translation((s * (4.4, 3.4, 5.8)[seed % 3], -count * 1.6, 0))) for s in (-1, 1) for p in stone_lantern()]


def tea_house(seed):
    w, h = 6.2, 2.9
    parts = [box((-4.6, -4.6, -0.8), (4.6, 4.6, 0.5), "plank")] + [box((-4.8, -4.8, -0.9), (4.8, 4.8, 0.2), "rock")] + stairs((0, -5.7, 0), 2.6, 0.25, 0.5, 0.5, "rock")
    parts += [block((x * w / 2, y * w / 2, 0.5 + h / 2), (0.26, 0.26, h), "vermilion" if seed % 2 else "plank_dark", loose=True) for x in (-1, 1) for y in (-1, 1)]
    parts += [box((-w / 2, w / 2 - 0.12, 0.5), (w / 2, w / 2, 0.5 + h), "plaster", True)] + [box((s * w / 2 - 0.06, 0.6, 0.5), (s * w / 2 + 0.06, w / 2, 0.5 + h), "plaster", True) for s in (-1, 1)] + [br.plate(outline(1.9, 1.9, 2, 24), 0, 0.06, "glow_warm").moved(Matrix.Translation((0, w / 2 - 0.14, 2.1)) @ Matrix.Rotation(math.pi / 2, 4, "X"))]
    parts += [pagoda(w, 0.5 + h, 2.6, 1.8, ("roof_teal", "roof_red", "roof_blue")[seed % 3], 0.8)]
    if seed % 2 == 0:
        parts += [box((-1.8, -1.8, 5.2), (1.8, 1.8, 6.9), "plaster", True), pagoda(3.6, 6.8, 2.0, 1.1, ("roof_teal", "roof_red", "roof_blue")[seed % 3], 0.6)]
    parts += place(table((0, 0), 1.8, 1.0, "plank_light", 0.42, False), (0, 0.7, 0.5)) + [plate(outline(0.7, 0.7, 2, 14), 0.5, 0.62, "wine").moved(Matrix.Translation((x, y, 0))) for x, y in ((-0.6, -0.3), (0.6, -0.3), (-0.6, 1.7), (0.6, 1.7))]
    return parts + [lathe([(0.03, 2.5), (0.24, 2.6), (0.24, 2.95), (0.03, 3.05)], "stripe" if seed % 2 else "glow_warm", 10, (x, -w / 2 - 1.0)) for x in (-2.8, 2.8)]


def koi_banners(seed):
    rng, parts = random.Random(seed), []
    for i in range((7, 5)[seed % 2]):
        a = i * 2.4
        x, y, tall = math.cos(a) * (2 + i * 1.5), math.sin(a) * (2 + i * 1.5), rng.uniform(7, 11)
        parts += [tube([(x, y, -0.6), (x, y, tall)], 0.1, "plank_light", 7), lathe([(0.02, tall - 0.1), (0.3, tall + 0.15), (0.02, tall + 0.4)], "gold", 8, (x, y))]
        for k, paint in enumerate(rng.sample(("koi_red", "koi_blue", "koi_dark", "canvas"), 3)):
            z, long = tall - 0.8 - k * 1.5, 3.6 - k * 0.6
            rows = [[Vector((x + 0.15 + long * t, y + 0.35 * math.sin(t * 5 + k) * t, z - 0.25 * t)) + Vector((0, math.cos(math.tau * j / 10) * r, math.sin(math.tau * j / 10) * r)) for j in range(10)] for t, r in ((0, 0.4), (0.25, 0.46), (0.6, 0.32), (0.85, 0.16), (1.0, 0.4))]
            parts += [br.loft(rows, paint, True), lump((x + 0.55, y - 0.42, z + 0.12), 0.11, "armor", k, 0, detail=1), lump((x + 0.55, y + 0.46, z + 0.12), 0.11, "armor", k, 0, detail=1)]
    return parts


def lantern_shrine(seed):
    parts = [box((-3.6, -1.6, -0.8), (3.6, 4.4, 0.45), "rock")] + stairs((0, -2.6, 0), 2.4, 0.15, 0.36, 0.45, "rock")
    parts += [block((x, y, 2.2), (0.3, 0.3, 3.6), "vermilion", loose=True) for x in (-2.0, 2.0) for y in (-0.4, 3.2)] + [box((-1.5, 1.6, 0.45), (1.5, 3.1, 3.4), "plaster", True), box((-0.9, 1.5, 0.8), (0.9, 1.7, 2.6), "plank_dark", True), lump((0, 1.4, 1.5), 0.42, "glow_blue", seed, 0)]
    parts += [p.moved(Matrix.Translation((0, 1.4, 0))) for p in gable(4.6, 4.2, 4.0, 2.0, 0.9, ("roof_teal", "roof_night")[seed % 2], 0.7)]
    for i in range(8 if seed % 2 else 12):
        a = math.pi * (0.62 + 0.76 * 2 * i / (7 if seed % 2 else 11)) + math.pi * 0.12
        parts += place(stone_lantern(), (math.cos(a) * 8, math.sin(a) * 8 + 1, 0), 0, 1.0 + 0.35 * (i % 2))
    return parts + place(torii(0.8), (0, -7.0, 0))


def glow_caps(seed):
    rng, parts = random.Random(seed), []
    for i in range(13):
        a, out = i * 2.4, 1.5 + i * 0.95
        tall = rng.uniform(1.6, 4.0) if i else 8.0
        wide, x, y = tall * rng.uniform(0.42, 0.6), math.cos(a) * out, math.sin(a) * out
        lean = Vector((rng.uniform(-0.12, 0.12), rng.uniform(-0.12, 0.12), 1)) * tall
        paint = ("cap", "cap_pink")[(seed + i) % 2]
        parts += [tube([(x, y, -0.4), (x + lean.x * 0.3, y + lean.y * 0.3, tall * 0.5), (x + lean.x, y + lean.y, tall)], tall * 0.09, "stem", 9, end_radius=tall * 0.055)]
        parts += [lathe([(wide * 0.25, tall - 0.1), (wide, tall - wide * 0.18), (wide * 0.98, tall), (wide * 0.7, tall + wide * 0.38), (wide * 0.25, tall + wide * 0.55), (0.02, tall + wide * 0.58)], paint, 16, (x + lean.x, y + lean.y)), lathe([(wide * 0.2, tall - 0.12), (wide * 0.92, tall - wide * 0.2), (wide * 0.92, tall - wide * 0.17)], "glow_cyan" if paint == "cap" else "glow_pink", 16, (x + lean.x, y + lean.y))]
        for k in range(5):
            b = k * 1.26 + i
            parts.append(lump((x + lean.x + math.cos(b) * wide * 0.6, y + lean.y + math.sin(b) * wide * 0.6, tall + wide * 0.4), wide * 0.1, "stem", k, 0, (1, 1, 0.5), 1))
    return parts


def rock_column(rng, center, radius, height, paint, bands=9):
    """A natural pillar with ledges and a wider top."""
    count, rows, seed = 14, [], rng.random() * 40
    for i in range(bands + 1):
        t = i / bands
        wide = radius * (1.25 - 0.75 * math.sin(math.pi * min(t * 1.15, 1)) * 0.6 + 0.1 * (i % 2))
        rows.append([Vector((center[0] + p.x * (1 + 0.28 * noise.noise(Vector((p.x, p.y, t * 5 + seed)) * 0.6)), center[1] + p.y * (1 + 0.28 * noise.noise(Vector((p.y, p.x, t * 5 + seed)) * 0.6)), (t * 1.06 - 0.06) * height)) for p in ring(wide, count, 0)])
    return br.loft([list(reversed(r)) for r in rows], paint, True)


def pillars(seed):
    rng, parts = random.Random(seed), []
    paint = ("rock", "rock_red", "rock_dark")[seed % 3]
    for i in range((5, 7, 4)[seed % 3]):
        a, out = i * 2.4, i * 3.4
        tall, wide = (38, 26, 46)[seed % 3] * (1 - i * 0.12), rng.uniform(2.6, 4.2)
        x, y = math.cos(a) * out, math.sin(a) * out
        parts += [rock_column(rng, (x, y), wide, tall, paint), lump((x, y, tall - 0.2), wide * 1.15, "grass", i, 0.2, (1, 1, 0.28))]
        if i % 2 == 0:
            parts += [tube([(x, y, tall), (x + 0.6, y, tall + 2.4)], 0.22, "bark", 6), lump((x + 0.8, y, tall + 3.2), 1.7, "leaf_dark" if seed % 2 else "leaf_pink", i + 9, 0.3, (1.2, 1.2, 0.7))]
    return parts


def stone_faces(seed):
    rng, parts = random.Random(seed), []
    for i in range((5, 3)[seed % 2]):
        tall = (rng.uniform(4.5, 7), rng.uniform(8, 11))[seed % 2]
        rows = []
        for t, wide, deep, fore in ((-0.2, 0.30, 0.30, 0), (0.02, 0.31, 0.30, 0), (0.12, 0.24, 0.3, 0.05), (0.26, 0.29, 0.3, 0.02), (0.36, 0.30, 0.36, 0.09), (0.46, 0.27, 0.26, 0), (0.6, 0.30, 0.38, 0.12), (0.7, 0.3, 0.27, 0.0), (0.76, 0.32, 0.36, 0.08), (0.95, 0.29, 0.3, 0), (1.0, 0.2, 0.2, -0.02)):
            rows.append([Vector((x * wide * tall, (y * deep - (fore if y < -0.2 else 0) * (1.3 - abs(x) * 1.6 if t in (0.6, 0.36) else 1)) * tall * 0.75, t * tall)) for x, y in outline(1, 1, 3.4, 16)])
        head = [br.loft([list(reversed(r)) for r in rows], ("rock", "rock_dark")[seed % 2], True)]
        head += [block((s * 0.12 * tall, -0.115 * tall, 0.66 * tall), (0.11 * tall, 0.06 * tall, 0.04 * tall), "night", loose=True) for s in (-1, 1)]
        a = -math.pi / 2 + (i - 1.5) * 0.55
        parts += place(head, (math.cos(a) * -9 + 0, math.sin(a) * -9 - 9, 0), a + math.pi / 2 + rng.uniform(-0.2, 0.2), 1, (rng.uniform(-0.14, 0.1), rng.uniform(-0.12, 0.12)))
    return parts


def lighthouse(seed):
    paint = ("stripe", "koi_blue", "roof_teal")[seed % 3]
    parts = [lathe([(5.0, -2), (5.0, 0.5), (3.3, 0.7), (2.1, 19)], "plaster", 18)] + [lathe([(3.32 - (z - 0.7) * 0.0656 + 0.05, z), (3.32 - (z + 1.9) * 0.0656 + 0.05, z + 2.6)], paint, 18) for z in (3.5, 9.0, 14.5)]
    parts += [lathe([(2.2, 18.8), (3.1, 19.2), (3.1, 19.5), (1.5, 19.5)], "night", 18), lathe([(1.35, 19.5), (1.35, 22.2)], "glow_warm", 12), lathe([(1.9, 22.1), (2.0, 22.4), (0.6, 24.0), (0.1, 25.6)], paint, 18), box((-0.8, -4.2, 0.4), (0.8, -3.0, 2.8), "plank_dark", True)]
    parts += [tube([(math.cos(a) * 2.95, math.sin(a) * 2.95, 19.5), (math.cos(a) * 2.95, math.sin(a) * 2.95, 20.5)], 0.05, "night", 4) for a in (i * math.tau / 12 for i in range(12))] + [shell([(p.x, p.y) for p in ring(3.0, 18, 0)], 20.45, 20.55, 0.1, "night")]
    return parts


def stone_ring(seed):
    rng, parts = random.Random(seed), []
    count = (9, 12, 7)[seed % 3]
    radius = (11, 14, 8)[seed % 3]
    for i in range(count):
        a, tall = math.tau * i / count, rng.uniform(4.2, 7)
        stone = [block((0, 0, tall / 2 - 0.6), (1.8, 1.0, tall + 1.2), "rock", loose=True), block((0, -0.53, tall * 0.62), (0.7, 0.06, 0.7), "glow_blue", Matrix.Rotation(0.785, 3, "Y"), True)]
        parts += place(stone, (math.cos(a) * radius, math.sin(a) * radius, 0), a - math.pi / 2, 1, (rng.uniform(-0.1, 0.1), rng.uniform(-0.08, 0.08)))
        if seed % 3 == 0 and i % 2 == 0:
            b = a + math.pi / count
            parts += place([block((0, 0, 0), (radius * 0.74, 1.1, 0.8), "rock", loose=True)], (math.cos(b) * radius * 0.95, math.sin(b) * radius * 0.95, 5.6), b + math.pi / 2)
    return parts + [plate(outline(5, 5, 2, 10), -0.6, 0.5, "marble"), lathe([(1.6, 0.5), (1.6, 0.56)], "glow_blue", 20)]


def ship_wreck(seed):
    """The bow and ribs of a wooden ship that lies on its side."""
    parts, long = [], (24, 18)[seed % 2]
    for i in range(9):
        t = i / 8
        wide = 3.6 * (1 - (t * 2 - 0.9) ** 2 * 0.62)
        x = (t - 0.5) * long
        parts.append(tube([(x, math.sin(a) * wide, 3.2 - math.cos(a) * 3.8 * (0.8 + 0.2 * t)) for a in (-1.75, -1.2, -0.7, 0, 0.7, 1.2, 1.75)], 0.17, "plank_dark", 6))
    for side in (-1, 1):
        for k, a in enumerate((0.35, 0.62, 0.89, 1.16, 1.43, 1.7)):
            first, last = (0, 8) if side > 0 or k < 2 else (3 + k % 2, 8)
            line = []
            for i in range(first, last + 1):
                t = i / 8
                wide = 3.6 * (1 - (t * 2 - 0.9) ** 2 * 0.62) + 0.12
                line.append((Vector(((t - 0.5) * long, side * math.sin(a) * wide, 3.2 - math.cos(a) * 3.9 * (0.8 + 0.2 * t))), 0.5))
            points = [p + UP * e for p, h in line for e in (-h, h)]
            count = len(line)
            points += [p + Vector((0, -side * 0.14, 0)) for p in points]
            faces = []
            for i in range(count - 1):
                a0, b0, off = i * 2, i * 2 + 2, count * 2
                faces += [(a0, b0, b0 + 1, a0 + 1), (a0 + off, a0 + 1 + off, b0 + 1 + off, b0 + off), (a0 + 1, b0 + 1, b0 + 1 + off, a0 + 1 + off), (a0, a0 + off, b0 + off, b0)]
            parts.append(Part(points, faces, "plank" if k % 2 else "log", True))
    parts += [tube([(-1, 0, 0.5), (-1, 0, 13)], 0.3, "log", 8, end_radius=0.16), tube([(-1, -4, 9.4), (-1, 4, 9.4)], 0.14, "log", 6), cloth(6.0, 5.0, 9.3, "canvas" if seed % 2 else "wine", 0, 0, 1.2, 0.5).moved(Matrix.Translation((-1.2, 0, 0)) @ Matrix.Rotation(math.pi / 2, 4, "Z")), tube([(long / 2 - 1, 0, 6.5), (long / 2 + 4, 0, 8.6)], 0.2, "log", 7)]
    return place(parts, (0, 0, -1.2), 0.3, 1, (0.32 if seed % 2 else -0.24, 0.08))


def arch(seed, paint, span, high):
    """A natural arch: thick feet, a worn middle, ledges, and broken faces."""
    rng, count, steps, rows = random.Random(seed), 14, 30, []
    for i in range(steps + 1):
        t = i / steps
        a = math.pi * t
        thick = (3.3 - 1.8 * math.sin(a) ** 0.8 + 0.9 * noise.noise(Vector((t * 6, seed, 0)))) * span / 20
        middle = Vector((-math.cos(a) * span / 2 * (1 + 0.12 * math.sin(a * 3 + seed)), 1.6 * math.sin(a * 2 + seed), math.sin(a) ** 0.8 * high * (1 + 0.06 * noise.noise(Vector((t * 9, seed, 4)))) - (2.5 if i in (0, steps) else 0)))
        along = Vector((math.sin(a) * span / 2, 0, math.cos(a) * high)).normalized()
        u, v = Vector((0, 1, 0)), along.cross(Vector((0, 1, 0)))
        row = []
        for b in (math.tau * k / count for k in range(count)):
            side = Vector((math.cos(b), math.sin(b), 0))
            p = middle + (u * math.cos(b) * 1.15 + v * math.sin(b)) * thick * (1 + 0.55 * noise.noise(side * 1.4 + UP * (t * 13 + seed)) + 0.3 * noise.noise(side * 3.1 + UP * (t * 31 + seed)))
            # Hard layers stand out from soft ones, at the same height on both legs.
            layer = 0.45 if math.sin(p.z * 2.1) > 0.2 else -0.25
            row.append(p + (p - middle).normalized() * layer * span / 26)
        rows.append(row)
    parts = [br.loft(rows, paint, True)]
    for side in (-1, 1):
        parts += [lump((side * span / 2 + rng.uniform(-1.5, 1.5), rng.uniform(-2.5, 2.5), 0.3), rng.uniform(2.0, 3.4) * span / 20, paint, seed + k + side, 0.5, (1.1, 1, 0.75), 2) for k in range(3)]
    return parts + [chunk(rng, (rng.uniform(-span * 0.6, span * 0.6), rng.uniform(-6, 6), 0.2), (s, s * 0.8, s * 0.7), paint) for s in (rng.uniform(0.8, 2.6) for _ in range(12))]


def rock_arch(seed):
    return arch(seed, ("rock_red", "rock", "rock_dark")[seed % 3], (20, 26, 15)[seed % 3], (16, 13, 19)[seed % 3])


def ice_arch(seed):
    rng = random.Random(seed)
    parts = arch(seed + 9, "rock_ice", (16, 21)[seed % 2], (13, 10)[seed % 2])
    return parts + [spire(rng, (math.cos(a) * 10, math.sin(a) * 7, 0), rng.uniform(0.5, 1.1), rng.uniform(2.5, 6), "rock_ice", 5, 0.2) for a in (i * 1.05 for i in range(6))]


def crystals(seed):
    rng, parts = random.Random(seed), []
    paints = (("crystal_a", "crystal_b"), ("crystal_c", "crystal_b"), ("crystal_a", "crystal_c"))[seed % 3]
    for i in range(20):
        a, out = i * 2.4, 0.6 + i ** 1.15 * 0.5
        tall = (16 if i == 0 else rng.uniform(3, 11) * (1.15 - out / 20)) * (1, 0.75, 1.15)[seed % 3]
        parts.append(spire(rng, (math.cos(a) * out, math.sin(a) * out, 0), tall * 0.11 + 0.15, tall, paints[i % 2], 6, 0.24, 0.1))
    return parts + [chunk(rng, (math.cos(i) * 8, math.sin(i) * 7, 0), (2, 1.6, 1.2), "rock_dark") for i in range(8)]


def colossus(seed):
    """An old machine giant that sat down long ago; moss grows on it."""
    parts = [lathe([(3.0, 0.5), (4.4, 3.0), (4.8, 7.0), (3.4, 9.6), (1.4, 10.4)], "rock", 12), lathe([(4.86, 6.0), (4.9, 6.6)], "gold", 12), lump((0, -4.4, 6.6), 1.0, "glow_cyan", 3, 0, (1, 0.4, 1))]
    parts += [lathe([(1.5, 10.2), (2.6, 11.0), (2.9, 13.0), (2.2, 14.8), (0.6, 15.6)], "rock", 12), box((-1.9, -2.95, 12.2), (1.9, -2.2, 13.0), "night", True), lump((-0.9, -2.9, 12.6), 0.32, "glow_cyan", 2, 0), lump((0.9, -2.9, 12.6), 0.32, "glow_cyan" if seed % 2 else "night", 2, 0)]
    parts += [tube([(s * 2.0, 0, 14.6), (s * 4.0, 0.4, 17.6)], 0.5, "gold", 8, end_radius=0.08) for s in (-1, 1)]
    for s in (-1, 1):
        parts += [lump((s * 5.6, 0, 8.2), 2.0, "rock_dark", s + 4, 0.08), tube([(s * 5.8, 0, 7.6), (s * 7.4, -2.6, 4.0), (s * 5.2, -7.4, 1.6)], 1.25, "rock", 10, end_radius=1.0), lump((s * 5.0, -8.0, 1.2), 1.6, "rock_dark", s + 7, 0.15), tube([(s * 2.4, -1, 2.0), (s * 4.2, -7.4, 4.8), (s * 3.6, -11.5, 0.8)], 1.6, "rock", 10, end_radius=1.3), lump((s * 3.6, -13, 0.7), 1.9, "rock_dark", s + 11, 0.1, (1, 1.4, 0.8))]
    parts += [lump((x, y, z), r, "grass", i, 0.3, (1, 1, 0.35)) for i, (x, y, z, r) in enumerate(((0.4, 0.3, 15.6, 2.0), (-5.6, 0, 10.1, 1.7), (5.7, 0.2, 10.0, 1.8), (4.0, -6.9, 6.3, 1.4)))] + [tube([(-0.5, 0.4, 15.8), (-0.9, 0.5, 18.6)], 0.22, "bark", 6), lump((-1.0, 0.5, 19.6), 2.0, "leaf_pink" if seed % 2 else "leaf_green", 21, 0.3)]
    return place(parts, (0, 3, 0), 0, 1, (0.06, 0.07 if seed % 2 else -0.05))


def sky_wreck(seed):
    """The hull of a flying ship, broken in two."""
    rng, parts = random.Random(seed), []
    for piece, (first, last) in enumerate(((0, 6), (7, 12))):
        rows = []
        for i in range(first, last + 1):
            t = i / 12
            wide = 6.2 * math.sin(math.pi * min(t * 0.92 + 0.06, 1)) ** 0.7
            rows.append([Vector(((t - 0.5) * 46, math.cos(a) * wide, math.sin(a) * wide * 0.72 + 3.0)) for a in (math.tau * k / 16 for k in range(16))])
        half = [br.loft(rows, "armor" if seed % 2 else "sky", True)]
        half += [br.loft([[Vector((p.x, p.y * 1.03, (p.z - 3) * 1.03 + 3)) for p in rows[k]], [Vector((p.x + 1.4, p.y * 1.03, (p.z - 3) * 1.03 + 3)) for p in rows[k]]], "gold", True) for k in (2, 4)]
        half += [box(((first + 2.5) / 12 * 46 - 23, -2.0, 7.0), ((last - 1) / 12 * 46 - 23, 2.0, 8.6), "plank", True)]
        parts += place(half, (0, 0, -1.4 if piece == 0 else -2.6), 0 if piece == 0 else 0.35, 1, (0.2 * (1 if seed % 2 else -1), 0.07 if piece == 0 else -0.12))
    parts += place([Part([(-6, 0, 0), (6, 0, 0), (2.5, 15, 1.0), (-1.5, 15, 1.0), (-6, 0, 0.5), (6, 0, 0.5), (2.5, 15, 1.3), (-1.5, 15, 1.3)], [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], "canvas", True)], (-4, 3, 6), 0, 1, (0.55, 0))
    return parts + [chunk(rng, (rng.uniform(-24, 24), rng.uniform(-10, 10), 0.2), (s, s, s * 0.6), rng.choice(("hull", "plank", "gold"))) for s in (rng.uniform(0.6, 2) for _ in range(16))]


def sea_gate(seed):
    parts = place(torii(2.3), (0, 0, -2.0))
    return parts + [lump((s * 6.3, 0, -0.6), 2.4, "rock_dark", seed + s, 0.3, (1, 1, 0.5)) for s in (-1, 1)]


def trunk(seed, tall, radius, paint="bark", limbs=6, roots=7):
    """A great trunk with roots to walk between; Godot hangs the crowns on its limbs."""
    rng, parts, count = random.Random(seed), [], 16
    rows = []
    for i in range(11):
        t = i / 10
        wide = radius * (1 + 0.9 * (1 - t) ** 6) * (1 - 0.55 * t)
        off = Vector((math.sin(t * 3 + seed), math.cos(t * 2.4 + seed), 0)) * radius * 0.5 * t
        rows.append([off + p * (1 + 0.2 * noise.noise(Vector((p.x, p.y, 0)).normalized() * 1.9 + Vector((0, 0, t * 2 + seed)))) + UP * (t * tall * 0.62 - 0.04 * tall) for p in ring(wide, count, 0, t * 0.9)])
    parts.append(br.loft([list(reversed(r)) for r in rows], paint, True))
    top = sum(rows[-1], Vector()) / count
    for i in range(limbs):
        a = math.tau * i / limbs + rng.uniform(-0.3, 0.3)
        start = rows[6 + i % 4]
        start = sum(start, Vector()) / count
        out = Vector((math.cos(a), math.sin(a), 0)) * tall * rng.uniform(0.2, 0.32)
        parts.append(tube([start, start + out * 0.45 + UP * tall * 0.06, start + out + UP * tall * rng.uniform(0.14, 0.24)], radius * 0.36, paint, 8, end_radius=radius * 0.1))
    parts.append(tube([top, top + UP * tall * 0.2], radius * 0.4, paint, 8, end_radius=radius * 0.12))
    for i in range(roots):
        a = math.tau * i / roots + rng.uniform(-0.2, 0.2)
        d, s = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
        reach = radius * rng.uniform(2.6, 4.0)
        parts.append(tube([d * radius * 0.8 + UP * radius * 1.5, d * radius * 1.7 + UP * radius * 0.7, d * reach * 0.75 + s * radius * 0.5 + UP * radius * 0.22, d * reach + s * radius - UP * radius * 0.3], radius * 0.42, paint, 8, end_radius=radius * 0.12))
    return parts


def limb(points, widths, paint, seed=0, sides=10, rough=0.16, fine=4):
    """A grown stem along a smooth curve through the points, as wide at each as widths says."""
    points, line, wide = [Vector(p) for p in points], [], []
    for i in range(len(points) - 1):
        a, b, c, d = points[max(i - 1, 0)], points[i], points[i + 1], points[min(i + 2, len(points) - 1)]
        for step in range(fine + (i == len(points) - 2)):
            t = step / fine
            line.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
            wide.append(widths[i] + (widths[i + 1] - widths[i]) * t)
    # The frame is carried along the curve, so that the bark does not twist.
    across, rows = None, []
    for i, at in enumerate(line):
        along = (line[min(i + 1, len(line) - 1)] - line[max(i - 1, 0)]).normalized()
        across = (across if across else Vector((0.31, 0.95, 0.07)))
        across = (across - along * across.dot(along)).normalized()
        other, row = along.cross(across), []
        for s in range(sides):
            a = math.tau * s / sides
            swollen = 1 + rough * (math.cos(a * 3 + seed + i * 0.12) * 0.6 + noise.noise(Vector((math.cos(a) * 1.4, math.sin(a) * 1.4, i * 0.35 + seed * 5.1))))
            row.append(at + (across * math.cos(a) + other * math.sin(a)) * wide[i] * swollen)
        rows.append(row)
    return br.loft(rows, paint, True)


def world_tree():
    """The tree that lifted people off the roads; see docs/world_places.md.

    Seven stems wind around each other and stand apart at the foot, so that one can walk in between
    them. Its boughs carry crowns in tiers, whose places go to resources/world/world_tree.json.
    """
    rng, parts, crowns, stems = random.Random(12), [], [], 7
    for i in range(stems):
        # The widest gap looks to the front, -Y.
        a = -math.pi / 2 + (i + 0.5) * math.tau / stems + (0.34, 0.2, 0.07, 0, -0.07, -0.2, -0.34)[i]
        way = []
        for t in (0, 0.07, 0.16, 0.3, 0.45, 0.6, 0.75, 0.88, 1.0):
            out = 7.0 * (1 - 0.45 * t) + 8.5 * (1 - t) ** 7
            turn = a + 2.0 * t ** 1.3
            way.append(Vector((math.cos(turn) * out + 4 * math.sin(t * 3.0), math.sin(turn) * out + 2.5 * math.sin(t * 4.4), -2.0 + 74 * t)))
        aim, far, high = a + 2.0 + rng.uniform(-0.12, 0.12), rng.uniform(40, 54), 86 + 10 * (i % 3) + rng.uniform(-3, 3)
        fork = way[-1]
        way += [fork + Vector((math.cos(aim) * far * 0.35, math.sin(aim) * far * 0.35, (high - 72) * 0.6)), Vector((math.cos(aim + 0.15) * far * 0.75, math.sin(aim + 0.15) * far * 0.75, high - 2)), Vector((math.cos(aim) * far, math.sin(aim) * far, high + 5))]
        parts.append(limb(way, [4.6, 4.2, 4.0, 3.9, 3.7, 3.4, 3.1, 2.9, 2.6, 2.0, 1.3, 0.5], "pale_bark", i, 12))
        crowns.append((way[-1] + UP * 3, rng.uniform(18, 23), 19))
        # Sap that shines at night runs up the outside.
        if i % 2 == 0:
            parts.append(limb([p + Vector((p.x, p.y, 0)).normalized() * w * 0.98 for p, w in zip(way[1:8], [4.2, 4.0, 3.9, 3.7, 3.4, 3.1, 2.9])], [0.1, 0.34, 0.28, 0.32, 0.24, 0.16, 0.04], "crystal_a", i, 6))
        # Two lesser boughs leave each stem.
        for k, at in enumerate((way[6], way[9])):
            b, long = aim + (0.75 if k else -0.55) + rng.uniform(-0.2, 0.2), rng.uniform(20, 28) if k else rng.uniform(28, 38)
            tip = at + Vector((math.cos(b) * long, math.sin(b) * long, long * (0.5 if k else 0.36)))
            parts.append(limb([at, at.lerp(tip, 0.5) - UP * long * 0.07, tip], [1.7, 1.1, 0.35], "pale_bark", i * 3 + k, 8))
            crowns.append((tip + UP * 1.5, rng.uniform(12, 15.5), 10))
        # Each stem runs out into roots; every other one springs clear of the ground on its way.
        d, s = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
        reach, bow, sway = rng.uniform(33, 44), 7.5 if i in (2, 5) else 1.6, rng.uniform(-6, 6)
        if i in (0, stems - 1):
            reach, sway = 27, 7 if i == 0 else -7
        parts.append(limb([d * 13 + UP * 9, d * 18 + UP * (bow + 3.0), d * reach * 0.62 + s * sway * 0.5 + UP * bow, d * reach * 0.82 + s * sway + UP * 0.3, d * reach + s * sway * 1.8 - UP * 1.8], [3.0, 2.8, 1.9, 1.4, 0.5], "pale_bark", i + 20, 9))
        b = a + rng.choice((-1, 1)) * rng.uniform(0.28, 0.4)
        if i not in (0, stems - 1):
            d = Vector((math.cos(b), math.sin(b), 0))
            parts.append(limb([d * 14 + UP * 5, d * 20 + UP * 1.8, d * 26 + UP * 0.7, d * rng.uniform(30, 36) - UP * 1.4], [2.2, 1.6, 1.1, 0.4], "pale_bark", i + 40, 8))
    # The heart closes the hollow above; what it took up still shines in it.
    parts.append(limb([(0, 0, 13), (0.5, 0, 24), (2, 1, 45), (4, 1.5, 70), (2, 0, 96), (0, 1, 112)], [6.8, 6.6, 4.8, 3.2, 2.0, 0.6], "bark", 60, 14))
    crowns += [(Vector((0, 0, 118)), 27, 30), (Vector((6, -4, 101)), 22, 16)]
    for i in range(9):
        a = i * math.tau / 9
        parts.append(limb([(math.cos(a) * 3, math.sin(a) * 3, 14), (math.cos(a + 0.4) * 2.4, math.sin(a + 0.4) * 2.4, 11.0), (math.cos(a + 0.6) * 2.7, math.sin(a + 0.6) * 2.7, 9 - i % 3 * 1.5)], [0.4, 0.22, 0.05], "crystal_a" if i % 3 == 0 else "pale_bark", i, 6))
    # A rope of those who come to ask for the missing, with paper on it.
    rope = [Vector((math.cos(math.tau * i / 28) * 13.3, math.sin(math.tau * i / 28) * 13.3, 11.6 + 0.5 * math.sin(i * math.pi / 2))) for i in range(29)]
    parts.append(limb(rope, [0.62 + 0.24 * (i % 2) for i in range(29)], "canvas", 3, 8, 0.1, 3))
    for i in range(0, 28, 2):
        turn = math.tau * i / 28 + math.pi / 2
        parts += place([sheet([[(u * 0.4 + 0.28 * (v % 2), 0, -v * 0.75) for u in (-1, 0, 1)] for v in range(4)], 0.05, "pillow")], rope[i] * 1.05 - UP * 1.1, turn)
    # The way in, and what the roots took off the roads.
    parts += place(torii(2.0), (0, -31, 0.2)) + [plate([(p[0] + 0.5 * math.sin(i * 2.1), p[1] - 36 + i * 3.1) for p in outline(4.6, 2.3, 3, 14, i * 0.4)], -1.0, 0.16, "marble") for i in range(9)]
    parts.append(plate(outline(17, 17, 2.4, 28), -1.0, 0.2, "marble"))
    parts.append(lathe([(1.7, 0.1), (1.5, 0.7), (0.5, 0.9), (0.4, 1.6), (0.9, 1.9), (0.02, 2.0)], "rock", 12))
    parts.append(lathe([(0.02, 2.05), (0.42, 2.5), (0.3, 3.0), (0.02, 3.6)], "crystal_a", 8))
    note_crowns(crowns)
    return parts + place(br.road_sign(), (24.5, 17.5, 1.6), 0.7, 1.0, (0.5, 0.3))


def note_crowns(crowns):
    """Writes where the World Tree's leaves grow; each is a middle, a reach, and a number of tufts."""
    grown = [[round(v, 2) for v in (at.x, at.z, -at.y, reach)] + [count] for at, reach, count in crowns]
    WORLD_TREE.write_text(json.dumps(dict(crowns=grown), indent="\t") + "\n", encoding="utf8", newline="\n")


def swell(x, y, seed, size):
    return noise.noise(Vector((x / size, y / size, seed * 3.7)))


def cabin(seed, door="plank"):
    """A small home of those who were lifted: walls of what came along, under a patched roof."""
    w, d, h = (4.6, 5.4, 4.2)[seed % 3], 3.8, 2.5
    wall, roof = (("plaster", "roof_red"), ("plank_light", "roof_teal"), ("white", "roof_blue"))[seed % 3]
    parts = [box((-w / 2 - 0.3, -d / 2 - 0.3, -2.0), (w / 2 + 0.3, d / 2 + 0.3, 0.25), "rock"), box((-w / 2, -d / 2, 0.2), (w / 2, d / 2, h), wall, True)]
    parts += gable(w, d, h, 1.7, 0.5, roof, 0.2) + gable_ends(w, d, h, 1.7, wall)
    parts += [block((-w * 0.2, -d / 2 - 0.04, 1.25), (1.2, 0.16, 2.1), door, loose=True), block((-w * 0.2, -d / 2 - 0.02, 1.3), (1.45, 0.1, 2.3), "plank_dark", loose=True)]
    parts += [block((w * 0.26, -d / 2 - 0.03, 1.5), (1.1, 0.12, 0.9), "night", loose=True), block((w * 0.26, -d / 2 - 0.12, 1.0), (1.3, 0.3, 0.14), "plank", loose=True)]
    # A panel of a city wall mends one side, and a chimney stands at the back.
    parts += [block((w / 2 + 0.04, 0.3, 1.3), (0.14, 1.9, 1.5), ("coral", "sky", "mustard")[seed % 3], Matrix.Rotation(0.06, 3, "X"), loose=True)]
    return parts + [box((-w * 0.38, d * 0.12, h), (-w * 0.38 + 0.6, d * 0.12 + 0.6, h + 2.1), "rock", True)]


def washing(length=4.6):
    """Washing on a line."""
    parts = [tube([(s * length / 2, 0, -0.5), (s * length / 2, 0, 2.1)], 0.07, "plank_dark", 6) for s in (-1, 1)]
    parts.append(tube([(-length / 2, 0, 2.05), (0, 0, 1.9), (length / 2, 0, 2.05)], 0.025, "night", 4))
    return parts + [sheet([[(x + u * 0.42, 0.04 * math.sin(u * 3 + x), 1.95 - v) for u in (-1, 0, 1)] for v in (0, 0.5, 1.0)], 0.03, paint) for x, paint in ((-1.5, "sheet"), (-0.45, "petal_b"), (0.55, "pillow"), (1.55, "rug"))]


def sky_rock(seed):
    """A lesser floating land beside an island: ground, roots, and trees."""
    return sky_land("sky_rock_" + "ab"[seed], seed + 11, (13, 10)[seed], (1.0, 1.35)[seed], "bare")


def sky_island(seed):
    """Where the World Tree carries those it took from the roads; see docs/world_places.md.

    The last one is the island on which a lamp is lit every night, seen from the player's house.
    """
    return sky_land("sky_island_" + "abcd"[seed], seed, (26, 22, 30, 26)[seed], (1.0, 1.25, 0.9, 1.05)[seed], "lamp" if seed == 3 else "village")


def sky_land(name, seed, radius, deep, use):
    """Floating land: hills around a pond whose stream runs over the rim, held from below by roots.

    The water, its fall, and the trees are living things of the game; where they belong goes to
    resources/world/sky_lands.json, which scripts/world/sky_land.gd reads. The stream leaves along +X,
    and the island's front is -Y.
    """
    rng, count = random.Random(seed * 17 + 5), 80
    angles = [math.tau * i / count for i in range(count)]
    # The rim has bays and headlands, except where the stream leaves.
    calm = [min(1, abs(math.remainder(a, math.tau)) / 0.5) for a in angles]
    edge = [radius * (1 + c * (0.34 * noise.noise(Vector((math.cos(a) * 1.3, math.sin(a) * 1.3, seed * 9.1))) + 0.13 * noise.noise(Vector((math.cos(a) * 4, math.sin(a) * 4, seed + 0.5))))) for a, c in zip(angles, calm)]
    pond, wide, stream = Vector((radius * 0.18, 0, 0)), radius * 0.2, 1.7
    hills = [(Vector((-radius * 0.38, radius * 0.3, 0)), radius * 0.4, radius * 0.2), (Vector((-radius * 0.3, -radius * 0.42, 0)), radius * 0.3, radius * 0.06)]

    def bend(x):
        """The middle of the stream at x."""
        out = max(0, min(1, (x - pond.x) / (edge[0] - pond.x)))
        return math.sin(out * math.pi * 2) * radius * 0.05

    def ground(x, y):
        high = 0.75 + 0.5 * swell(x, y, seed, 6)
        for middle, reach, rise in hills:
            high += rise * math.exp(-((x - middle.x) ** 2 + (y - middle.y) ** 2) / (reach * reach * 0.5))
        shore = math.hypot(x - pond.x, (y - pond.y) * 1.15) / (wide * (1 + 0.35 * swell(x, y, seed + 4, 7)))
        bed = -1.3 + 1.6 * min(shore, 1.4) ** 2
        if x > pond.x:
            bed = min(bed, -0.7 + 0.75 * (abs(y - bend(x)) / stream) ** 2)
        return min(high, bed)

    # Below hang one great root of rock and lesser ones around it.
    roots = [(Vector((-radius * 0.08, radius * 0.05, 0)), radius * 0.85, radius * deep)]
    for i in range(6):
        a, out = i * math.tau / 6 + rng.uniform(-0.35, 0.35) + 0.5, radius * rng.uniform(0.42, 0.68)
        roots.append((Vector((math.cos(a) * out, math.sin(a) * out, 0)), radius * rng.uniform(0.26, 0.42), radius * deep * rng.uniform(0.35, 0.72)))

    def below(x, y, t):
        down = radius * 0.2 * (1 - t ** 3)
        for middle, reach, drop in roots:
            near = 1 - math.hypot(x - middle.x, y - middle.y) / (reach * (1 + 0.35 * swell(x, y, seed + 7, 5)))
            if near > 0:
                down = max(down, radius * 0.1 + drop * near ** 1.25)
        down *= 1 + 0.22 * swell(x, y, seed + 2, 4.5)
        # Ledges, as in layered stone.
        step = 2.6
        whole = math.floor(down / step)
        part = down / step - whole
        return -(down * 0.35 + 0.65 * step * (whole + max(0, min(1, (part - 0.3) / 0.45)))) - 0.8

    rows, kinds = [], []
    for t in (0.04, 0.1, 0.17, 0.24, 0.31, 0.38, 0.45, 0.52, 0.59, 0.66, 0.73, 0.8, 0.87, 0.93, 0.97, 1.0):
        row = []
        for a, e in zip(angles, edge):
            x, y = math.cos(a) * e * t, math.sin(a) * e * t
            row.append(Vector((x, y, ground(x, y) - 0.35 * max(0, (t - 0.93) / 0.07) ** 2)))
        rows.append(row)
        kinds.append("turf")
    # Turf hangs over the rim in ragged tongues, with earth behind it.
    hang = [(0.5 + c * 2.4 * max(0, 0.45 + noise.noise(Vector((math.cos(a) * radius / 1.6, math.sin(a) * radius / 1.6, seed))))) for a, c in zip(angles, calm)]
    for out, share, kind in ((0.45, 0.35, "turf"), (0.4, 1.0, "turf_dark"), (-0.35, 0.96, "turf_dark"), (-0.5, 1.15, "soil")):
        rows.append([Vector((math.cos(a) * (e + out), math.sin(a) * (e + out), ground(math.cos(a) * e, math.sin(a) * e) - 0.35 - h * share - (0.5 if kind == "soil" else 0))) for a, e, h in zip(angles, edge, hang)])
        kinds.append(kind)
    for t in (0.99, 0.96, 0.92, 0.87, 0.81, 0.75, 0.69, 0.63, 0.57, 0.51, 0.45, 0.39, 0.33, 0.27, 0.21, 0.15, 0.09, 0.03):
        rows.append([Vector((math.cos(a) * e * t, math.sin(a) * e * t, min(below(math.cos(a) * e * t, math.sin(a) * e * t, t), -1.5 - h))) for a, e, h in zip(angles, edge, hang)])
        kinds.append("rock" if t > 0.93 else "cliff")
    land = br.loft(rows, "turf", True)
    names = br.PAINT_NAMES.index
    for row in range(len(rows) - 1):
        for i in range(count):
            corners = [rows[row][i], rows[row + 1][(i + 1) % count]]
            kind = kinds[row + 1]
            if kind == "turf" and min(c.z for c in corners) < 0.12 and row < 15:
                kind = "sand"
            land.paints[row * count + i] = names(kind)
    land.paints[-1] = names("cliff")
    parts = [land]

    def on(x, y, sink=0.15):
        return Vector((x, y, ground(x, y) - sink))

    def free(x, y, gap):
        near_edge = edge[int(math.atan2(y, x) % math.tau / math.tau * count) % count] - math.hypot(x, y)
        return near_edge > gap and ground(x, y) > 0.45 and all(math.hypot(x - q[0], y - q[1]) > gap + q[2] for q in taken)

    taken, dwells = [], use != "bare"
    # The Tree's roots hold the land: they grow out of its depth, over the rim, and up to a young tree.
    top = on(hills[0][0].x, hills[0][0].y, 0)
    for i in range(9 if dwells else 5):
        a = 0.6 + i * (math.tau - 1.2) / (8 if dwells else 4) + rng.uniform(-0.15, 0.15)
        k = int(a % math.tau / math.tau * count) % count
        rim, thick = edge[k], radius * rng.uniform(0.03, 0.05)
        way = [Vector((math.cos(a + (1 - t) * 0.5) * rim * t, math.sin(a + (1 - t) * 0.5) * rim * t, below(math.cos(a + (1 - t) * 0.5) * rim * t, math.sin(a + (1 - t) * 0.5) * rim * t, t) - thick * 0.35)) for t in (0.12, 0.3, 0.45, 0.6, 0.75, 0.88, 0.97)]
        lip = Vector((math.cos(a) * (rim + thick * 0.9), math.sin(a) * (rim + thick * 0.9), -0.9))
        parts.append(tube(way + [lip], thick * 0.6, "pale_bark", 8, end_radius=thick))
        inner = [lip]
        for t in (0.96, 0.85, 0.7, 0.5, 0.28, 0.08) if dwells and i % 3 == 0 else (0.96, 0.85, 0.74):
            x, y = math.cos(a) * rim * t, math.sin(a) * rim * t
            if dwells and i % 3 == 0:
                x, y = top.x + (x - top.x) * t, top.y + (y - top.y) * t
            inner.append(Vector((x, y, ground(x, y) + thick * 0.15)))
        if min(p.z for p in inner[1:]) > 0.2:
            parts.append(tube(inner, thick, "pale_bark", 8, end_radius=thick * 0.35))
        # Their ends still reach for the ground.
        long, start = radius * rng.uniform(0.35, 0.95), way[1 + i % 3]
        parts.append(tube([start + UP * 1.5] + [start + Vector((math.sin(i * 1.3 + s * 4) * s * 1.6, math.cos(i * 2.1 + s * 3) * s * 1.6, -long * s)) for s in (0.15, 0.4, 0.7, 1.0)], thick * 0.55, "pale_bark", 7, end_radius=0.05))
    crown = []
    if dwells:
        tall = radius * 0.3
        parts.append(tube([top - UP * 1.0, top + Vector((0.5, -0.2, tall * 0.35)), top + Vector((-0.3, 0.2, tall * 0.7)), top + Vector((0.2, 0, tall))], radius * 0.05, "pale_bark", 12, end_radius=radius * 0.028))
        for i in range(5):
            a = i * math.tau / 5 + 0.4
            parts.append(tube([top + UP * tall * (0.55 + 0.07 * i), top + Vector((math.cos(a) * tall * 0.4, math.sin(a) * tall * 0.4, tall * (0.85 + 0.06 * i))), top + Vector((math.cos(a) * tall * 0.75, math.sin(a) * tall * 0.75, tall * (1.05 + 0.08 * i)))], radius * 0.018, "pale_bark", 7, end_radius=0.08))
        crown = [round(v, 2) for v in (top.x, top.z + tall * 1.1, -top.y, tall * 0.85)]
        taken.append((top.x, top.y, 3.2))
        # A bridge over the stream.
        crossing = pond.x + (edge[0] - pond.x) * 0.62
        arch = [(crossing, bend(crossing) + (i / 8 - 0.5) * 7.4, 0.55 + 1.5 * math.sin(math.pi * i / 8)) for i in range(9)]
        parts.append(sheet([[(x - 1.0, y, z) for x, y, z in arch], [(x + 1.0, y, z) for x, y, z in arch]], 0.22, "plank"))
        parts += [tube([(x + side, y, z + 0.8) for x, y, z in arch], 0.1, "plank_dark", 6) for side in (-1.0, 1.0)]
        parts += [tube([(x + side, y, z - 0.1), (x + side, y, z + 0.95)], 0.1, "plank_dark", 6) for x, y, z in arch[::2] for side in (-1.0, 1.0)]
        taken.append((crossing, bend(crossing), 3.0))
        # They were lifted off a road: a piece of it came along and ends at the rim.
        a = math.pi + 0.12
        k = int(a / math.tau * count)
        road, side = [], Vector((-math.sin(a), math.cos(a), 0)) * 2.6
        for step in range(8):
            at = Vector((math.cos(a), math.sin(a), 0)) * (edge[k] + 0.9 - step * radius * 0.065)
            taken.append((at.x, at.y, 2.6))
            road.append([Vector((q.x, q.y, max(ground(q.x, q.y), ground(at.x, at.y)) + 0.14)) for q in (at - side * (1 + 0.12 * math.sin(step * 2.3)), at, at + side * (1 + 0.1 * math.cos(step * 1.9)))])
        parts.append(sheet(road, 0.5, "asphalt"))
        for step in (0, 2, 4):
            low, high = road[step][1].lerp(road[step + 1][1], 0.2), road[step][1].lerp(road[step + 1][1], 0.8)
            across = side.normalized() * 0.1
            parts.append(sheet([[low - across + UP * 0.03, low + across + UP * 0.03], [high - across + UP * 0.03, high + across + UP * 0.03]], 0.05, "pillow"))
        foot = road[2][2] + side * 0.2
        parts += [tube([foot - UP, foot + UP * 4.6, foot + UP * 5.3 - side * 0.35], 0.13, "steel", 7), block(foot + UP * 5.25 - side * 0.5, (0.9, 0.5, 0.18), "night", loose=True)]

    lamp = []
    if use == "lamp":
        # Elin's home on the front rim: the blue of a door they left, a bench, and the lamp.
        k = int(0.75 * count)
        x, y = math.cos(angles[k]) * (edge[k] - 6.5), math.sin(angles[k]) * (edge[k] - 6.5)
        parts += place(cabin(0, "blue"), (x + 2.5, y, max(ground(x + 2.5, y), 0.6)))
        taken += [(x + 2.5, y, 4.2), (x - 2, y - 3.5, 3.6)]
        foot = on(math.cos(angles[k]) * (edge[k] - 1.4) - 2.6, math.sin(angles[k]) * (edge[k] - 1.4), 0.2)
        parts += [tube([foot - UP * 0.5, foot + UP * 3.3], 0.11, "plank_dark", 7), tube([foot + UP * 3.2, foot + Vector((0, -0.9, 3.35))], 0.08, "plank_dark", 6)]
        light = foot + Vector((0, -0.9, 2.85))
        parts += [lathe([(0.2, -0.35), (0.27, -0.25), (0.27, 0.25), (0.2, 0.35)], "glow_warm", 8, (light.x, light.y)).moved(Matrix.Translation((0, 0, light.z))), lathe([(0.36, 0.33), (0.05, 0.6)], "night", 8, (light.x, light.y)).moved(Matrix.Translation((0, 0, light.z)))]
        parts += place(garden_bench(), foot + Vector((2.2, 0.6, 0.15)), math.pi)
        lamp = [round(v, 2) for v in (light.x, light.z, -light.y)]
    if dwells:
        # Homes look to the pond, with washing and vegetables beside them.
        homes = 0
        for i in range(200):
            a, out = rng.uniform(0, math.tau), radius * rng.uniform(0.45, 0.8)
            x, y = math.cos(a) * out, math.sin(a) * out
            level = [ground(x + u, y + v) for u in (-2.5, 0, 2.5) for v in (-2.5, 0, 2.5)]
            if homes < (4 if use == "village" else 2) and free(x, y, 3.4) and max(level) - min(level) < 1.9 and min(level) > 0.45:
                homes += 1
                parts += place(cabin(homes + seed), (x, y, max(level) - 0.25), math.atan2(pond.y - y, pond.x - x) + math.pi / 2)
                taken.append((x, y, 3.4))
        for i, make in enumerate((washing, vegetables, washing, vegetables)):
            for tried in range(80):
                a, out = rng.uniform(0, math.tau), radius * rng.uniform(0.3, 0.85)
                x, y = math.cos(a) * out, math.sin(a) * out
                if free(x, y, 2.2):
                    parts += place(make(), on(x, y, 0.05), rng.uniform(0, math.tau))
                    taken.append((x, y, 2.4))
                    break

    # Trees keep off the water, the buildings, and each other.
    trees = []
    for i in range(400):
        a, out = rng.uniform(0, math.tau), radius * 1.1 * math.sqrt(rng.random())
        x, y, scale = math.cos(a) * out, math.sin(a) * out, rng.uniform(1.0, 2.0)
        if len(trees) < radius * (0.42 if dwells else 0.7) and free(x, y, 1.2 * scale):
            taken.append((x, y, 1.2 * scale))
            at = on(x, y, 0.2)
            trees.append([round(v, 2) for v in (at.x, at.z, -at.y, scale)] + [int(rng.random() < 0.3)])
    # Stones on the shore, and creepers from the rim.
    for i in range(14):
        a = i * 2.4 + seed
        p = on(pond.x + math.cos(a) * wide * 1.15, math.sin(a) * wide * 1.05, 0.25)
        if p.x < pond.x + wide * 0.8:
            parts.append(lump(p, rng.uniform(0.35, 0.95), "rock", i, 0.35, (1, 1, 0.7), 2))
    for i in range(20):
        k = int(rng.random() * count)
        if calm[k] < 1:
            continue
        a, long = angles[k], rng.uniform(3, 9) * radius / 26
        foot = Vector((math.cos(a) * (edge[k] + 0.35), math.sin(a) * (edge[k] + 0.35), -0.4))
        parts.append(tube([foot, foot + Vector((0.2, 0.1, -long * 0.5)), foot + Vector((-0.1, 0.2, -long))], 0.16, "turf_dark", 5, end_radius=0.05))
        parts += [lump(foot - UP * long * s, 0.75 - 0.4 * s, "leaf_dark", i + s, 0.4, (1, 1, 1.25), 1) for s in (0.15, 0.4, 0.65, 0.9)]
    # Small broken pieces drift beside the land, some with turf on them.
    for i in range(7):
        a, piece = 0.6 + i * 0.85 + rng.uniform(-0.2, 0.2), radius * rng.uniform(0.05, 0.13)
        out, z = radius * rng.uniform(1.35, 1.7), -radius * rng.uniform(0.02, 0.6)
        x, y = math.cos(a) * out, math.sin(a) * out
        parts.append(lump((x, y, z), piece, "cliff", i + seed * 9, 0.7, (1, 0.9, 1.15), 2))
        if i % 2 == 0:
            parts.append(lump((x, y, z + piece * 0.62), piece * 0.86, "turf", i + seed * 9, 0.35, (1, 0.92, 0.5), 2))

    lands = json.loads(SKY_LANDS.read_text(encoding="utf8")) if SKY_LANDS.exists() else {}
    middle = [[round(x, 2), round(-bend(x), 2)] for x in (pond.x + (edge[0] + 0.6 - pond.x) * i / 12 for i in range(13))]
    lands[name] = dict(pond=[round(pond.x, 2), 0.0, round(wide * 1.5, 2)], stream=middle, half_width=round(stream * 0.95, 2), trees=trees, crown=crown, lamp=lamp)
    SKY_LANDS.write_text(json.dumps(lands, indent="\t", sort_keys=True) + "\n", encoding="utf8", newline="\n")
    return parts


def lookout(seed):
    """A small place to rest and look: a rail, a bench, and a telescope or a flag."""
    parts = [plate(outline(6.4, 6.4, 2.4, 16), -1.2, 0.18, "plank" if seed % 2 else "rock")]
    parts += [tube([(math.cos(a) * 3.0, math.sin(a) * 3.0, 0), (math.cos(a) * 3.0, math.sin(a) * 3.0, 1.1)], 0.08, "plank_dark", 6) for a in (math.pi * (0.05 + 0.15 * i) for i in range(7))]
    parts += [tube([(math.cos(a) * 3.0, math.sin(a) * 3.0, 1.08) for a in (math.pi * (0.05 + 0.15 * i) for i in range(7))], 0.06, "plank_dark", 6)]
    parts += place(garden_bench(), (0, 0.4, 0.18), math.pi)
    if seed % 2:
        parts += [tube([(1.6, 1.6, 0), (1.6, 1.6, 1.3)], 0.07, "night", 6), tube([(1.45, 1.2, 1.25), (1.75, 2.1, 1.5)], 0.13, "gold", 10)]
    else:
        parts += [tube([(-2.4, 0, 0), (-2.4, 0, 5.2)], 0.07, "plank_light", 6), cloth(1.4, 0.9, 5.1, "petal_b", x=-1.68, tail=0), cloth(1.4, 0.8, 4.1, "sheet", x=-1.68, tail=0)]
    return parts


# --- Export -----------------------------------------------------------------

MODELS_TO_BUILD = {
    "camp_hut_a": lambda: camp_hut(1), "camp_hut_b": lambda: camp_hut(2), "barracks": lambda: barracks(1),
    "tent_a": lambda: tent(0), "tent_b": lambda: tent(1), "tent_c": lambda: tent(2), "watchtower": lambda: watchtower(1),
    "palisade_a": lambda: palisade(1), "palisade_b": lambda: palisade(2), "camp_gate": camp_gate, "camp_gate_clay": lambda: camp_gate("clay"), "camp_gate_ice": lambda: camp_gate("ice"), "camp_gate_drift": lambda: camp_gate("drift"), "gate_wreck": gate_wreck,
    **{f"camp_wall_{kind}_{'ab'[i]}": lambda kind=kind, i=i: camp_wall(kind, i + 1) for kind in ("clay", "ice", "drift") for i in range(2)},
    "cover_wall": cover_wall, "cover_bags": lambda: cover_bags("canvas"), "cover_snow": lambda: cover_bags("roof_snow"), "log_pile": log_pile, "guard_post": guard_post, "supply_cart": supply_cart,
    "door_home": lambda: leaf(1.78, 2.42, "home"), "door_camp": lambda: leaf(GATE_HALF, 3.3, "camp"), "door_fort": lambda: leaf(3.0, 5.0, "fort"),
    "barricade": lambda: barricade(1),
    "crates_a": lambda: crates(1), "crates_b": lambda: crates(2), "camp_banner": camp_banner, "leader_banner": lambda: camp_banner(True),
    "camp_fire": camp_fire, "brazier": brazier, "weapon_rack": weapon_rack, "dummy": dummy, "camp_table": lambda: table((0, 0), 2.2, 1.0),
    "fort_wall": fort_wall, "fort_stairs": fort_stairs, "fort_gate": fort_gate, "fort_tower": fort_tower, "fort_hall": fort_hall,
    "home": home, "fence": fence, "flower_bed_a": lambda: flower_bed(1), "flower_bed_b": lambda: flower_bed(2), "vegetables": vegetables,
    "garden_bench": garden_bench, "stone_lantern": stone_lantern, "mailbox": mailbox, "blue_door": blue_door, "world_tree": world_tree,
    "giant_trunk_a": lambda: trunk(1, 30, 2.2), "giant_trunk_b": lambda: trunk(2, 26, 1.8, "pale_bark", 5, 6),
}
VARIANTS = {
    obelisk: 3, giant_sword: 2, bell_tower: 3, moon_gate: 3, windmill: 2, gate_row: 3, tea_house: 3, koi_banners: 2, lantern_shrine: 2, glow_caps: 2, pillars: 3,
    stone_faces: 2, lighthouse: 3, stone_ring: 3, ship_wreck: 2, rock_arch: 3, ice_arch: 2, crystals: 3, colossus: 2, sky_wreck: 2, sea_gate: 1, sky_island: 4, sky_rock: 2, lookout: 2,
}
for build, amount in VARIANTS.items():
    for index in range(amount):
        MODELS_TO_BUILD["%s_%s" % (build.__name__, "abcd"[index])] = lambda b=build, i=index: b(i)
# Turned and grown things have round faces; built ones keep their edges.
SMOOTH = ("world_tree", "giant_trunk", "glow_caps", "lighthouse", "sky_island", "sky_rock", "colossus", "koi_banners", "bell_tower", "windmill")


def outwards(part):
    """Turns a closed solid right side out, whichever way its rings were given."""
    volume = 0.0
    for face in part.faces:
        a = part.points[face[0]]
        volume += sum(a.dot(part.points[face[i]].cross(part.points[face[i + 1]])) for i in range(1, len(face) - 1))
    if volume < 0:
        part.faces = [tuple(reversed(f)) for f in part.faces]
    return part


def main():
    wanted = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else list(MODELS_TO_BUILD)
    MODELS.mkdir(parents=True, exist_ok=True)
    for name in wanted:
        for obj in list(bpy.data.objects):
            bpy.data.objects.remove(obj)
        parts = [outwards(p) for p in MODELS_TO_BUILD[name]() if p is not None]
        span = max(max(p.bounds()[1]) for p in parts)
        # assemble() drops what lies below the ground, which floating land must keep.
        lift = 90.0 if name.startswith(("sky_island", "sky_rock")) else 0.0
        parts = [p.moved(Matrix.Translation((0, 0, lift))) for p in parts]
        obj = br.assemble(name, parts, cell=max(1.6, span / 12), rays=16, smooth=name.startswith(SMOOTH))
        obj.data.transform(Matrix.Translation((0, 0, -lift)))
        for other in bpy.data.objects:
            other.select_set(other == obj)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.export_scene.gltf(
            filepath=str(MODELS / f"{name}.glb"), export_format="GLB", use_selection=True, export_animations=False,
            export_materials="EXPORT", export_vertex_color="ACTIVE",
        )
        print("MODEL", name, len(obj.data.polygons), [round(v, 1) for v in obj.dimensions], flush=True)


if __name__ == "__main__":
    main()
