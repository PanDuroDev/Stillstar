"""The player character's street-courier outfit, sewn onto the measurements of the original clothes.

Usage: blender --background --factory-startup --python tools/character_motion/outfit.py
Then run tools/dress_character.gd in Godot.

A white cropped jacket over a black high-neck top, a short coat tail that scripts/player/coat_cloth.gd
moves as cloth, shorts over tights, gloves, one belt, and plain boots. Lime is the only accent, in
thin lines. The original shirt, shorts, and shoes give the shapes and bone weights; skin that
the clothes hide is removed so it can never show through.

Blender space: the character faces -Y and its left is +X. Angles start at the front and turn to
its left.
"""

import json
import math
import os

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

CACHE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".asset_cache", "character")
SOURCE = os.path.join(CACHE, "VRM1_Constraint_Twist_Sample.vrm")
OUTPUT = os.path.join(CACHE, "outfit.json")

# Each color is a vertical gradient: (top, bottom). dress_character.gd paints them into one texture.
COLORS = {
    "white": ("fbf8f5", "dfdae6"), "black": ("3a3846", "201f29"), "coal": ("4a4858", "33313f"),
    "lime": ("c8ff2e", "a4ec10"), "lining": ("57537a", "423f63"), "metal": ("d9dbe8", "8d90a8"),
}
NAMES = list(COLORS)
UP = Vector((0, 0, 1))

surfaces = {}
coat = {}


# --- The original clothes ---------------------------------------------------------------------


def renamed(group):
    """Soft bones of the old shirt hand over to the solid bones that carry them."""
    if "Bust" in group:
        return "J_Bip_C_UpperChest"
    if "TopsUpperArm" in group and "_Sec_" in group:
        return group.replace("_Sec_", "_Aim_").replace("Outside", "").replace("Inside", "")
    if "TopsUpperLeg" in group:
        return "J_Bip_C_Hips"
    return group


class Source:
    """One part of the original body: its triangles, and the weights near any point."""

    def __init__(self, body, slot):
        mesh = body.data
        self.faces = [p for p in mesh.polygons if p.material_index == slot]
        self.used = sorted({v for p in self.faces for v in p.vertices})
        place = {v: i for i, v in enumerate(self.used)}
        self.points = [body.matrix_world @ mesh.vertices[v].co for v in self.used]
        self.triangles = [[place[v] for v in p.vertices] for p in self.faces]
        self.weights = []
        for v in self.used:
            found = {}
            for entry in mesh.vertices[v].groups:
                name = renamed(body.vertex_groups[entry.group].name)
                found[name] = found.get(name, 0.0) + entry.weight
            self.weights.append(found)
        layer = mesh.uv_layers[0].data
        self.uvs = [[tuple(layer[i].uv) for i in p.loop_indices] for p in self.faces]
        self.normals = [[tuple(mesh.corner_normals[i].vector) for i in p.loop_indices] for p in self.faces]
        self.tree = BVHTree.FromPolygons(self.points, self.triangles)
        self.near = KDTree(len(self.points))
        for i, p in enumerate(self.points):
            self.near.insert(p, i)
        self.near.balance()

    def weights_at(self, point):
        total = {}
        for _place, index, distance in self.near.find_n(point, 5):
            for name, weight in self.weights[index].items():
                total[name] = total.get(name, 0.0) + weight / (distance + 0.004)
        return total

    def radius(self, center, direction, reach=0.4):
        """Distance from an inner point to the outermost surface that way."""
        hit = self.tree.ray_cast(center + direction * reach, -direction, reach)
        return reach - hit[3] if hit[0] else None


def around(angle):
    a = math.radians(angle)
    return Vector((math.sin(a), -math.cos(a), 0))


def mix(a, b, t):
    return a + (b - a) * t


def ease(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def table(rows, x):
    """Linear lookup in rows of (x, value)."""
    if x <= rows[0][0]:
        return rows[0][1]
    for (x0, a), (x1, b) in zip(rows, rows[1:]):
        if x <= x1:
            return mix(a, b, (x - x0) / (x1 - x0))
    return rows[-1][1]


# --- Sewing -----------------------------------------------------------------------------------


def add_piece(name, points, faces, paints, weights, thickness=0.0, lining=None, rim=None, smooth=0,
              sharp=50.0, offset=1.0):
    """Turns a sheet into cloth. weights: a Source to copy from, or one dict per point."""
    if hasattr(weights, "weights_at"):
        weights = [weights.weights_at(p) for p in points]
    if isinstance(weights, dict):
        weights = [weights] * len(points)
    paints = [paints] * len(faces) if isinstance(paints, str) else paints
    used = sorted(set(paints))
    slots = used + [lining or used[0]] * len(used) + [rim or lining or used[0]] * len(used)
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([tuple(p) for p in points], [], faces)
    for slot in range(len(slots)):
        mesh.materials.append(bpy.data.materials.new("%s_%d" % (name, slot)))
    for polygon, paint in zip(mesh.polygons, paints):
        polygon.material_index = used.index(paint)
        polygon.use_smooth = True
    thing = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(thing)
    for index, found in enumerate(weights):
        for group, weight in found.items():
            (thing.vertex_groups.get(group) or thing.vertex_groups.new(name=group)).add([index], weight, "REPLACE")
    if smooth:
        soft = thing.modifiers.new("Smooth", "SUBSURF")
        soft.levels = smooth
        soft.boundary_smooth = "PRESERVE_CORNERS"
    if thickness:
        thick = thing.modifiers.new("Thick", "SOLIDIFY")
        thick.thickness = thickness
        thick.offset = offset
        thick.use_even_offset = False
        thick.material_offset = len(used)
        thick.material_offset_rim = len(used) * 2
    done = bpy.data.meshes.new_from_object(thing.evaluated_get(bpy.context.evaluated_depsgraph_get()),
                                           preserve_all_data_layers=True,
                                           depsgraph=bpy.context.evaluated_depsgraph_get())
    done.set_sharp_from_angle(angle=math.radians(sharp))
    done.calc_loop_triangles()
    heights = [v.co.z for v in done.vertices]
    low, high = min(heights), max(max(heights), min(heights) + 0.001)
    groups = [g.name for g in thing.vertex_groups]
    out = surfaces.setdefault("Outfit", {"points": [], "normals": [], "hulls": [], "uvs": [], "weights": []})
    for triangle in done.loop_triangles:
        cell = NAMES.index(slots[min(triangle.material_index, len(slots) - 1)])
        for loop in triangle.loops:
            vertex = done.vertices[done.loops[loop].vertex_index]
            up = (vertex.co.z - low) / (high - low)
            put(out, vertex.co, done.corner_normals[loop].vector,
                ((cell + 0.5) / len(NAMES), 0.98 - up * 0.96),
                {groups[e.group]: e.weight for e in vertex.groups}, vertex.normal)
    return done


def put(out, point, normal, uv, weights, hull=None):
    """hull: the rounded normal along which the outline is pushed out, so it stays closed at hard edges."""
    hull = hull or normal
    out["hulls"] += [round(hull[0], 4), round(hull[2], 4), round(-hull[1], 4)]
    best = sorted(weights.items(), key=lambda e: -e[1])[:4]
    total = sum(w for _n, w in best) or 1.0
    # Blender (x, y, z) is (x, z, -y) in Godot.
    out["points"] += [round(point[0], 5), round(point[2], 5), round(-point[1], 5)]
    out["normals"] += [round(normal[0], 4), round(normal[2], 4), round(-normal[1], 4)]
    out["uvs"] += [round(uv[0], 5), round(uv[1], 5)]
    out["weights"].append([[n, round(w / total, 4)] for n, w in best])


def grid(rows, closed, paint):
    """Faces between rows of points. paint: a color, or a function of (row, column)."""
    wide = len(rows[0])
    points = [p for row in rows for p in row]
    faces, paints = [], []
    for r in range(len(rows) - 1):
        for c in range(wide if closed else wide - 1):
            d = (c + 1) % wide
            faces.append((r * wide + c, r * wide + d, (r + 1) * wide + d, (r + 1) * wide + c))
            paints.append(paint(r, c) if callable(paint) else paint)
    return points, faces, paints


def outwards(points, faces, center):
    """Turns the faces of a sheet so they look away from a center line."""
    total = 0.0
    for face in faces:
        a, b, c = (points[i] for i in face[:3])
        middle = (a + b + c) / 3
        total += (b - a).cross(c - a).dot(middle - center(middle))
    return faces if total >= 0 else [tuple(reversed(f)) for f in faces]


def band(name, source, center, heights, gap, paint, weights, angles=None, columns=36, ironing=2, **cloth):
    """A strip around a limb or the waist. heights: rows of height, or functions of the angle."""
    closed = angles is None
    first, last = angles or (0.0, 360.0)
    rows = []
    for index, height in enumerate(heights):
        row = []
        for c in range(columns):
            angle = mix(first, last, c / (columns if closed else columns - 1))
            z = height(angle) if callable(height) else height
            middle = center(z)
            reach = None
            for wiggle in (0, 4, -4, 9, -9):
                reach = source.radius(middle, around(angle + wiggle))
                if reach:
                    break
            row.append(middle + around(angle) * ((reach or 0.05) + (gap(index) if callable(gap) else gap)))
        # Cloth bridges the hollows of what is under it.
        for _pass in range(ironing):
            row = [p if not closed and i in (0, len(row) - 1) else
                   p * 0.5 + (row[i - 1] + row[(i + 1) % len(row)]) * 0.25 for i, p in enumerate(row)]
        rows.append(row)
    points, faces, paints = grid(rows, closed, paint)
    faces = outwards(points, faces, lambda p: center(p.z))
    return add_piece(name, points, faces, paints, weights, **cloth)


def box(name, place, out, size, paint, weights, up=UP, taper=0.85, sharp=30.0):
    """A block whose back lies on a surface. size: width, height, depth."""
    out = out.normalized()
    side = up.cross(out).normalized()
    up = out.cross(side)
    points = []
    for depth, scale in ((0.0, 1.0), (0.75, 1.0), (1.0, taper)):
        for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            points.append(place + side * x * size[0] / 2 * scale + up * y * size[1] / 2 * scale + out * depth * size[2])
    faces = [(8, 9, 10, 11), (3, 2, 1, 0)]
    for layer in (0, 4):
        faces += [(layer + i, layer + (i + 1) % 4, layer + 4 + (i + 1) % 4, layer + 4 + i) for i in range(4)]
    fixed = weights.weights_at(place) if hasattr(weights, "weights_at") else weights
    add_piece(name, points, faces, paint, [fixed] * len(points), sharp=sharp)


def cut(source, change, planes, paint, keep, **cloth):
    """Re-cuts one of the original garments: move its points, slice it on planes, keep and paint faces."""
    work = bmesh.new()
    layer = work.verts.layers.deform.verify()
    names = sorted({n for found in source.weights for n in found})
    made = []
    for point, found in zip(source.points, source.weights):
        vertex = work.verts.new(point)
        for name, weight in found.items():
            vertex[layer][names.index(name)] = weight
        made.append(vertex)
    for triangle in source.triangles:
        try:
            work.faces.new([made[i] for i in triangle])
        except ValueError:
            pass
    bmesh.ops.remove_doubles(work, verts=work.verts, dist=0.0002)
    bmesh.ops.recalc_face_normals(work, faces=work.faces)
    for where, normal, only in planes:
        faces = [f for f in work.faces if only is None or only(f.calc_center_median())]
        shapes = faces + list({e for f in faces for e in f.edges}) + list({v for f in faces for v in f.verts})
        bmesh.ops.bisect_plane(work, geom=shapes, plane_co=where, plane_no=normal, dist=0.0004)
    bmesh.ops.delete(work, geom=[f for f in work.faces if not keep(f.calc_center_median())], context="FACES")
    colors = {f: paint(f.calc_center_median()) for f in work.faces}
    work.normal_update()
    moved = {v: change(v.co.copy(), v.normal.copy()) for v in work.verts}
    for vertex, place in moved.items():
        vertex.co = place
    work.verts.index_update()
    points = [v.co.copy() for v in work.verts]
    weights = [{names[i]: w for i, w in v[layer].items()} for v in work.verts]
    faces = [tuple(v.index for v in f.verts) for f in work.faces]
    paints = [colors[f] for f in work.faces]
    work.free()
    return points, faces, paints, weights


# --- The garments -----------------------------------------------------------------------------


def torso(z):
    return Vector((0, table([(0.8, 0.0), (0.92, -0.005), (1.04, -0.035), (1.2, -0.015), (1.3, 0.02)], z), z))


def neck(z):
    return Vector((0, 0.024, z))


def build_top(tops, skin):
    """The old shirt, drawn in to the waist, with a high neck."""
    waist = [(0.90, 0.146), (0.96, 0.132), (1.0, 0.116), (1.04, 0.101), (1.08, 0.102), (1.14, 0.122), (1.2, 0.15)]
    front = [(0.90, -0.106), (0.96, -0.115), (1.04, -0.12), (1.12, -0.121), (1.2, -0.122)]
    back = [(0.90, 0.097), (0.96, 0.084), (1.0, 0.054), (1.06, 0.039), (1.12, 0.05), (1.2, 0.078)]
    size = {}
    for height in range(88, 122, 2):
        z = height / 100
        near = [p for p in tops.points if abs(p.z - z) < 0.03 and abs(p.x) < 0.2]
        size[z] = (max(p.x for p in near), min(p.y for p in near), max(p.y for p in near))
    old = [[(z, s[i]) for z, s in sorted(size.items())] for i in range(3)]

    def change(p, n):
        snug = 1.0 - ease(1.13, 1.2, p.z)
        x = p.x * table(waist, p.z) / table(old[0], p.z)
        y0, y1 = table(old[1], p.z), table(old[2], p.z)
        y = mix(table(front, p.z), table(back, p.z), (p.y - y0) / (y1 - y0))
        return Vector((mix(p.x, x, snug), mix(p.y, y, snug), p.z)) - n * 0.004 * (1 - snug)

    points, faces, paints, weights = cut(
        tops, change, [(Vector((0, 0, 0.955)), UP, None), (Vector((0.16, 0, 0)), Vector((1, 0, 0)), None),
                       (Vector((-0.16, 0, 0)), Vector((1, 0, 0)), None), (Vector((0, 0, 1.27)), UP, None),
                       (Vector((0.045, 0, 0)), Vector((1, 0, 0)), None),
                       (Vector((-0.045, 0, 0)), Vector((1, 0, 0)), None)],
        lambda p: "coal" if abs(p.x) < 0.045 and p.z < 1.27 else "black",
        lambda p: p.z > 0.955 and abs(p.x) < 0.16)
    add_piece("Top", points, faces, paints, weights)
    rows = [[neck(z) + Vector((d.x * wide, d.y * deep, 0)) for d in (around(a * 15) for a in range(24))]
            for z, wide, deep in ((1.272, 0.104, 0.082), (1.305, 0.082, 0.066), (1.32, 0.058, 0.056),
                                  (1.335, 0.046, 0.051), (1.357, 0.044, 0.05))]
    points, faces, paints = grid(rows, True, lambda r, c: "coal" if r == 3 else "black")
    weights = [mixed(tops.weights_at(p), skin.weights_at(p), ease(1.29, 1.33, p.z)) for p in points]
    add_piece("Neck", points, outwards(points, faces, lambda p: neck(p.z)), paints, weights, smooth=1,
              thickness=0.003)


def mixed(a, b, t):
    found = {}
    for source, share in ((a, 1 - t), (b, t)):
        total = sum(source.values()) or 1.0
        for name, weight in source.items():
            found[name] = found.get(name, 0.0) + weight / total * share
    return found


def build_jacket(tops):
    hem, line, end = 1.052, 1.082, 0.165

    def opening(z):
        return 0.03 + (z - hem) * 0.16

    front = lambda p: p.y < 0.0 and abs(p.x) < 0.13
    planes = [(Vector((0, 0, z)), UP, None) for z in (hem, line, line + 0.006)]
    for side in (1, -1):
        planes.append((Vector((side * end, 0, 0)), Vector((1, 0, 0)), None))
        slope = Vector((side * 1.0, 0, -0.16)).normalized()
        for extra in (0.0, 0.012):
            planes.append((Vector((side * (0.03 + extra), 0, hem)), slope, front))

    def paint(p):
        if front(p) and abs(p.x) - opening(p.z) < 0.012:
            return "black"
        return "lime" if line < p.z < line + 0.006 else "black" if p.z < line else "white"

    def change(p, n):
        # The hem stands off the waist, and the lapels open outwards.
        loose = 0.009 + 0.012 * (1 - ease(1.05, 1.16, p.z))
        if front(p):
            loose += 0.012 * (1 - ease(0.0, 0.05, abs(p.x) - opening(p.z)))
        return p + Vector((n.x, n.y, n.z * 0.5)) * loose

    points, faces, paints, weights = cut(
        tops, change, planes, paint,
        lambda p: p.z > hem and abs(p.x) < end and not (front(p) and abs(p.x) < opening(p.z)))
    add_piece("Jacket", points, faces, paints, weights, thickness=0.005, lining="lining", rim="black", sharp=60)

    rows = []
    for z, wide, deep in ((1.29, 0.086, 0.07), (1.318, 0.077, 0.064), (1.345, 0.079, 0.068), (1.372, 0.088, 0.079)):
        rows.append([neck(z - 0.022 * abs(math.cos(math.radians(a / 2))) * (z > 1.3))
                     + Vector((around(a).x * wide, around(a).y * deep, 0)) for a in range(48, 313, 12)])
    points, faces, paints = grid(rows, False, "white")
    add_piece("Collar", points, outwards(points, faces, lambda p: neck(p.z)), paints,
              [mixed(tops.weights_at(p), {"J_Bip_C_Neck": 1.0}, ease(1.31, 1.38, p.z) * 0.35) for p in points],
              thickness=0.005, lining="lining", rim="white", smooth=1)


def build_sleeve(name, side, skin, rows, paint, **cloth):
    """rows: (x, radius, drop). Folds come from the small steps between the radii."""
    rings = []
    for x, radius, drop in rows:
        ring = []
        for c in range(20):
            a = math.tau * c / 20
            ring.append(Vector((side * x, 0.025 + math.cos(a) * radius, 1.274 - drop + math.sin(a) * radius)))
        rings.append(ring)
    points, faces, paints = grid(rings, True, paint)
    faces = outwards(points, faces, lambda p: Vector((p.x, 0.025, 1.274)))
    letter = "L" if side > 0 else "R"

    def weights(p):
        return mixed(skin.weights_at(Vector((p.x, 0.025, 1.274)) + (p - Vector((p.x, 0.025, 1.274))) * 0.5),
                     {"J_Aim_%s_TopsUpperArm" % letter: 0.75, "J_Bip_%s_Shoulder" % letter: 0.25},
                     1 - ease(0.13, 0.2, abs(p.x)))

    add_piece(name, points, faces, paints, [weights(p) for p in points], smooth=1, **cloth)


def build_sleeves(skin):
    for side, letter in ((1, "L"), (-1, "R")):
        build_sleeve("Sleeve" + letter, side, skin, [
            (0.135, 0.066, 0.012), (0.165, 0.072, 0.014), (0.21, 0.064, 0.011), (0.25, 0.057, 0.009),
            (0.29, 0.054, 0.006), (0.325, 0.051, 0.004), (0.355, 0.053, 0.005), (0.395, 0.055, 0.008),
            (0.43, 0.053, 0.008), (0.452, 0.043, 0.003), (0.458, 0.040, 0.001), (0.464, 0.040, 0.001),
            (0.49, 0.039, 0.0), (0.497, 0.040, 0.0),
        ], lambda r, c: "lime" if r == 10 else "black" if r > 10 else "white",
            thickness=0.004, lining="lining", rim="black")


def build_shorts(bottoms):
    points, faces, paints, weights = cut(
        bottoms, lambda p, n: p + n * (0.003 if p.z < 0.9 else -0.002), [], lambda p: "coal", lambda p: True)
    # Shorts, coat, and belt share one bone at the waist, so none slides through another.
    weights = [mixed(w, {"J_Bip_C_Hips": 1.0}, ease(0.88, 0.93, p.z)) for w, p in zip(weights, points)]
    add_piece("Shorts", points, faces, paints, weights)


COAT_COLUMNS, COAT_ROWS = 13, 5
COAT_TOP, COAT_FIRST, COAT_LAST = 0.95, 62.0, 298.0


def build_tail(bottoms, hem_at=lambda t: 0.60 + 0.07 * abs(2 * t - 1) ** 2.5, colors=("white", "lime", "black"), room=0.022, drop=None):
    """The coat tail, open at the front. A grid of points carries it: the first row hangs from
    the belt and the others are bones that coat_cloth.gd moves. room: how far it stands off the hips;
    drop: the height below the belt where it does, for coats much longer than the first one."""
    def place(angle, s):
        t = (angle - COAT_FIRST) / (COAT_LAST - COAT_FIRST)
        z = mix(COAT_TOP, hem_at(t), s)
        waist = (bottoms.radius(torso(COAT_TOP), around(angle)) or 0.12) + 0.005
        hips = max(bottoms.radius(torso(h), around(angle)) or 0.0 for h in (0.88, 0.84, 0.80)) + room
        wide = mix(waist, max(waist, hips), ease(0.0, drop, COAT_TOP - z) if drop else ease(0.0, 0.32, s))
        return Vector((0, 0, z)) + Vector((0, torso(max(z, 0.82)).y, 0)) + around(angle) * (wide + 0.03 * s * s)

    angle_of = lambda c: mix(COAT_FIRST, COAT_LAST, c / (COAT_COLUMNS - 1))
    knots = [place(angle_of(c), r / (COAT_ROWS - 1)) for r in range(COAT_ROWS) for c in range(COAT_COLUMNS)]
    coat.update({"columns": COAT_COLUMNS, "rows": COAT_ROWS, "points": [[k.x, k.z, -k.y] for k in knots]})

    def weights(across, s):
        down = s * (COAT_ROWS - 1)
        c, r = min(int(across), COAT_COLUMNS - 2), min(int(down), COAT_ROWS - 2)
        found = {}
        for column, u in ((c, 1 - across + c), (c + 1, across - c)):
            for row, v in ((r, 1 - down + r), (r + 1, down - r)):
                if u * v > 0.0 and row:
                    found["Coat_%d_%d" % (row, column)] = u * v
        if r == 0 and down < 1.0:
            found["J_Bip_C_Hips"] = 1 - down
        return found

    fine, rows, skins = 3, [], []
    levels = [0.0, 0.08, 0.17, 0.25, 0.33, 0.42, 0.5, 0.58, 0.67, 0.75, 0.83, 0.9, 0.94, 0.965, 1.0]
    for s in levels:
        steps = [c / fine for c in range((COAT_COLUMNS - 1) * fine + 1)]
        rows.append([place(angle_of(a), s) for a in steps])
        skins += [weights(a, s) for a in steps]
    paint = lambda r, c: colors[1] if levels[r] == 0.94 else colors[2] if levels[r] >= 0.9 else colors[0]
    points, faces, paints = grid(rows, False, paint)
    add_piece("Tail", points, outwards(points, faces, lambda p: Vector((0, 0, p.z))), paints, skins,
              thickness=0.004, lining="lining", rim=colors[2])
    return rows


def measure_legs(sources):
    """Round guards that keep the coat off the body: [bone, x, y, z, radius] from the hips down."""
    guards = {}
    for side, letter in ((1, "L"), (-1, "R")):
        chain = []
        for z, bone in ((0.875, "C_Hips"), (0.80, "%s_UpperLeg"), (0.72, "%s_UpperLeg"), (0.62, "%s_UpperLeg"),
                        (0.50, "%s_UpperLeg"), (0.36, "%s_LowerLeg"), (0.20, "%s_LowerLeg")):
            near = [p for source in sources for p in source.points
                    if abs(p.z - z) < 0.02 and p.x * side > 0.0 and abs(p.x) < 0.22]
            y0, y1 = min(p.y for p in near), max(p.y for p in near)
            wide = max(abs(p.x) for p in near)
            radius = (y1 - y0) / 2
            center = Vector((side * (wide - radius), (y0 + y1) / 2, z))
            boot = 0.018 if z < 0.4 else 0.0
            name = "J_Bip_" + (bone % letter if "%" in bone else bone)
            chain.append([name, center.x, center.z, -center.y, round(radius + 0.004 + boot, 4)])
        guards[letter] = chain
    coat["guards"] = guards


class Over:
    """The outermost of a garment and the sheet that hangs over it."""

    def __init__(self, source, rows):
        self.source = source
        points, faces, _paints = grid(rows, False, "black")
        self.tree = BVHTree.FromPolygons(points, faces)

    def radius(self, center, direction, reach=0.4):
        hit = self.tree.ray_cast(center + direction * reach, -direction, reach)
        return max(self.source.radius(center, direction) or 0.0, reach - hit[3] if hit[0] else 0.0) or None


def build_belt(bottoms, rows):
    band("Belt", Over(bottoms, rows), torso, (0.934, 0.955, 0.974), 0.014, "black", {"J_Bip_C_Hips": 1.0}, thickness=0.004, columns=48, ironing=6)
    front = torso(0.957) + around(0) * ((bottoms.radius(torso(0.957), around(0)) or 0.11) + 0.02)
    box("Buckle", front, around(0), (0.044, 0.036, 0.007), "metal", bottoms)


BOOT_HEIGHTS = (0.07, 0.10, 0.125, 0.16, 0.20, 0.24, 0.28, 0.315, 0.32, 0.35)
BOOT_GAPS = (0.012, 0.012, 0.008, 0.009, 0.008, 0.009, 0.010, 0.012, 0.012, 0.014)


def build_boots(shoes, skin, heights=BOOT_HEIGHTS, gaps=BOOT_GAPS, sole="white", upper="black", line_row=7, rim="black"):
    line = 0.03

    def change(p, n):
        wide = 0.007 if p.z < line else 0.004
        return Vector((p.x + n.x * wide, p.y + n.y * wide, max(p.z + n.z * 0.004, 0.0) if p.z > 0.01 else p.z))

    points, faces, paints, weights = cut(
        shoes, change, [(Vector((0, 0, line)), UP, None)],
        lambda p: sole if p.z < line else upper, lambda p: True)
    add_piece("Shoes", points, faces, paints, weights, sharp=45)
    for side, letter in ((1, "L"), (-1, "R")):
        def leg(z, side=side):
            return Vector((side * 0.08, table([(0.06, 0.034), (0.2, 0.038), (0.36, 0.045), (0.5, 0.022), (0.65, 0.004)], z), z))

        class Side:
            """Only this leg, so a ray from the other side cannot find the wrong one."""
            @staticmethod
            def radius(center, direction):
                hit = skin.tree.ray_cast(center, direction, 0.12)
                return hit[3] if hit[0] else None

        class Shaft:
            """Boot leather is stiff: above the ankle it follows the shin alone."""
            @staticmethod
            def weights_at(p, letter=letter):
                return mixed(skin.weights_at(p), {"J_Bip_%s_LowerLeg" % letter: 1.0}, ease(0.09, 0.16, p.z))

        band("Boot" + letter, Side, leg, heights, lambda i: gaps[i],
             lambda r, c: "lime" if r == line_row else upper, Shaft, columns=24, ironing=4,
             thickness=0.004, lining="lining", rim=rim, smooth=1)


def keep_skin(skin):
    """What stays of the body: head, neck, and hands as skin; legs and gloves as cloth."""
    names = sorted({n for found in skin.weights for n in found})
    fingers = [i for i, n in enumerate(names) if n[-1] in "23" and any(f in n for f in ("Thumb", "Index", "Middle", "Ring", "Little"))]
    plain = surfaces.setdefault("Body_00_SKIN", {"points": [], "normals": [], "hulls": [], "uvs": [], "weights": []})
    cloth = surfaces["Outfit"]
    black = (NAMES.index("black") + 0.5) / len(NAMES)
    for triangle, uvs, normals in zip(skin.triangles, skin.uvs, skin.normals):
        corners = [skin.points[i] for i in triangle]
        middle = sum(corners, Vector()) / 3
        limit = 0.44 if middle.x > 0 else 0.27
        if middle.z > 0.87 and abs(middle.x) < limit and (middle.z < 1.305 or (abs(middle.x) > 0.05 and middle.z < 1.335)):
            continue
        weights = [skin.weights[i] for i in triangle]
        strongest = max(weights[0], key=weights[0].get)
        is_glove = abs(middle.x) > (0.44 if middle.x > 0 else 0.0) and abs(middle.x) < 0.617 and names.index(strongest) not in fingers
        is_covered = middle.z < 0.87 or (is_glove and middle.z < 1.335 and abs(middle.x) > 0.2)
        for corner, uv, normal, weight in zip(corners, uvs, normals, weights):
            if is_covered:
                shade = 0.98 - 0.96 * (min(corner.z / 0.8, 1.0) if middle.z < 0.87 else 0.4)
                put(cloth, corner + Vector(normal) * 0.0012, normal, (black, shade), weight)
            else:
                put(plain, corner, normal, (uv[0], 1.0 - uv[1]), weight)


def keep_whole(source, name):
    out = surfaces.setdefault(name, {"points": [], "normals": [], "hulls": [], "uvs": [], "weights": []})
    for triangle, uvs, normals in zip(source.triangles, source.uvs, source.normals):
        for index, uv, normal in zip(triangle, uvs, normals):
            put(out, source.points[index], normal, (uv[0], 1.0 - uv[1]), source.weights[index])


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    copy = os.path.join(CACHE, "outfit_source.glb")
    with open(SOURCE, "rb") as source, open(copy, "wb") as target:
        target.write(source.read())
    bpy.ops.import_scene.gltf(filepath=copy)
    os.remove(copy)
    body = bpy.data.objects["Body"]
    slots = {m.name.split("_")[0]: i for i, m in enumerate(body.data.materials)}
    parts = {name: Source(body, slot) for name, slot in slots.items()}
    skin, tops, bottoms = parts["Body"], parts["Tops"], parts["Bottoms"]
    build_top(tops, skin)
    build_jacket(tops)
    build_sleeves(skin)
    build_shorts(bottoms)
    build_belt(bottoms, build_tail(bottoms))
    measure_legs((skin, bottoms))
    build_boots(parts["Shoes"], skin)
    keep_skin(skin)
    keep_whole(parts["HairBack"], "HairBack_00_HAIR")
    with open(OUTPUT, "w", encoding="utf-8") as file:
        json.dump({"colors": list(COLORS.values()), "coat": coat, "surfaces": surfaces}, file)
    print("OUTFIT", {n: len(s["weights"]) // 3 for n, s in surfaces.items()}, "triangles")


if __name__ == "__main__":
    main()
