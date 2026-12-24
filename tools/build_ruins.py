"""Models the ruined cities' buildings, streets, and street props in Blender.

Run: blender --background --factory-startup --python tools/build_ruins.py [-- name ...]
Then import the project and run tools/build_ruins_assets.gd, which adds materials and collision.

Every building is put together whole from solid walls, floors, and roofs. Then rough blobs
bite pieces out of it, so walls keep their thickness, floors show, and the bites leave
chunky broken faces. Rubble gathers below each bite, and cables hang out of broken floors.

Vertex data, as Godot reads it: COLOR is the paint in sRGB; UV.x is the kind of surface
(see KINDS); UV.y is how near a break is, 0 to 1; UV2.x is a painted shade, 0 to 1.
"""

import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

MODELS = Path(__file__).resolve().parents[1] / "assets" / "models" / "ruins"
STOREY = 3.5
WALL = 0.32
UP = Vector((0, 0, 1))
GOLDEN_ANGLE = 2.39996323

KINDS = {"plain": 0, "panel": 1, "solar": 2, "glass": 3, "glow": 4, "metal": 5, "asphalt": 6, "paving": 7}
# Paint -> colour and kind of surface.
PAINTS = {
    "broken": ("d6d8e2", "plain"),
    "hull": ("8f98b4", "panel"),
    "slab": ("a6abbd", "plain"),
    "trim": ("f4f5fa", "plain"),
    "dark": ("30344c", "plain"),
    "white": ("e9ebf3", "panel"),
    "coral": ("f58f78", "panel"),
    "teal": ("6cc5c4", "panel"),
    "mustard": ("f3c158", "panel"),
    "sky": ("9cc4ec", "panel"),
    "rose": ("eaa6b8", "panel"),
    "lilac": ("b9aee6", "panel"),
    "inside": ("5c6488", "panel"),
    "inside_b": ("7d87a8", "panel"),
    "solar": ("3b5fae", "solar"),
    "glass": ("4f9cc8", "glass"),
    "screen": ("232a4e", "plain"),
    "lime": ("b9ee2c", "plain"),
    "glow_lime": ("b4ff2a", "glow"),
    "glow_warm": ("ffb545", "glow"),
    "glow_cyan": ("52e6ff", "glow"),
    "glow_pink": ("ff6fb0", "glow"),
    "red": ("e2524a", "metal"),
    "blue": ("4a80d8", "metal"),
    "yellow": ("f5bc3a", "metal"),
    "steel": ("8b93a3", "metal"),
    "rubber": ("2e2d38", "plain"),
    "asphalt": ("5d6078", "asphalt"),
    "paving": ("c6cad6", "paving"),
    "dust": ("a7a3a4", "plain"),
}
PAINT_NAMES = list(PAINTS)


# --- Solids -----------------------------------------------------------------


class Part:
    """A closed solid of one paint. Loose parts are never cut."""

    def __init__(self, points, faces, paint, loose=False):
        self.points = [Vector(p) for p in points]
        self.faces = faces
        self.paints = [PAINT_NAMES.index(paint)] * len(faces)
        self.loose = loose
        self.is_slab = False

    def bounds(self):
        xs, ys, zs = zip(*self.points)
        return Vector((min(xs), min(ys), min(zs))), Vector((max(xs), max(ys), max(zs)))

    def moved(self, matrix):
        self.points = [matrix @ p for p in self.points]
        return self


BOX_FACES = [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]


def box(low, high, paint, loose=False):
    points = [(high[0] if i & 1 else low[0], high[1] if i & 2 else low[1], high[2] if i & 4 else low[2]) for i in range(8)]
    return Part(points, BOX_FACES, paint, loose)


def block(center, size, paint, turn=None, loose=False):
    half = Vector(size) / 2
    part = box(-half, half, paint, loose)
    matrix = Matrix.Translation(center)
    if turn is not None:
        matrix = matrix @ turn.to_4x4()
    return part.moved(matrix)


def prism(outline, low, high, paint, axis="y"):
    """Pulls an (across, up) outline, counter-clockwise seen from -Y, along Y or X."""
    count = len(outline)
    place = (lambda a, z, t: (a, t, z)) if axis == "y" else (lambda a, z, t: (-t, a, z))
    points = [place(a, z, low) for a, z in outline] + [place(a, z, high) for a, z in outline]
    faces = [tuple(range(count)), tuple(range(2 * count - 1, count - 1, -1))]
    faces += [(i, i + count, (i + 1) % count + count, (i + 1) % count) for i in range(count)]
    return Part(points, faces, paint)


def tube(points, radius, paint, sides=6, loose=True, end_radius=None):
    points = [Vector(p) for p in points]
    rings, faces = [], []
    for index, point in enumerate(points):
        along = (points[min(index + 1, len(points) - 1)] - points[max(index - 1, 0)]).normalized()
        reference = Vector((1, 0, 0)) if abs(along.x) < 0.9 else Vector((0, 1, 0))
        u = (reference - along * reference.dot(along)).normalized()
        v = along.cross(u)
        t = index / (len(points) - 1)
        width = radius + ((end_radius if end_radius is not None else radius) - radius) * t
        rings += [point + (u * math.cos(math.tau * s / sides) + v * math.sin(math.tau * s / sides)) * width for s in range(sides)]
    for ring in range(len(points) - 1):
        for side in range(sides):
            a, b = ring * sides + side, ring * sides + (side + 1) % sides
            faces.append((a, b, b + sides, a + sides))
    faces.append(tuple(reversed(range(sides))))
    last = (len(points) - 1) * sides
    faces.append(tuple(range(last, last + sides)))
    return Part(rings, faces, paint, loose)


def lettering(text, height, paint, depth=0.08):
    """Raised letters centred on the origin, facing -Y."""
    curve = bpy.data.curves.new("Text", "FONT")
    curve.body, curve.size, curve.extrude, curve.offset = text, height * 1.35, depth, height * 0.02
    curve.align_x, curve.align_y, curve.resolution_u = "CENTER", "CENTER", 2
    obj = bpy.data.objects.new("Text", curve)
    bpy.context.collection.objects.link(obj)
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    turn = Matrix.Rotation(math.pi / 2, 4, "X")
    part = Part([turn @ v.co for v in mesh.vertices], [tuple(p.vertices) for p in mesh.polygons], paint, True)
    bpy.data.objects.remove(obj)
    bpy.data.meshes.remove(mesh)
    return part


# --- Breaking ---------------------------------------------------------------


class Blob:
    """A rough ball that bites a piece out of a building."""

    def __init__(self, center, radius, seed, squash=1.0):
        self.center, self.radius, self.squash = Vector(center), radius, squash
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=3 if radius > 1.6 else 2, radius=1.0)
        offset = Vector((seed * 5.7, seed * 1.3, 0))
        for vertex in bm.verts:
            p = vertex.co.copy()
            rough = 0.42 * noise.noise(p * 1.4 + offset) + 0.34 * noise.noise(p * 4.1 + offset) + 0.2 * noise.noise(p * 9.0 + offset)
            p *= radius * (1 + rough)
            vertex.co = self.center + Vector((p.x, p.y, p.z * squash))
        self.obj = make_cutter(bm)
        self.low, self.high = mesh_bounds(self.obj.data)

    def holds(self, p, margin=0.0):
        d = Vector(p) - self.center
        return Vector((d.x, d.y, d.z / self.squash)).length < self.radius + margin


class Collapse:
    """Takes away everything above a ragged surface."""

    def __init__(self, half, top, seed, height_at):
        self.height_at = height_at
        step = 0.75
        nx, ny = int(half[0] * 2 / step) + 5, int(half[1] * 2 / step) + 5
        bm = bmesh.new()
        lower, upper = [], []
        offset = Vector((seed * 3.1, seed * 7.7, 0))
        for iy in range(ny):
            for ix in range(nx):
                x, y = (ix - (nx - 1) / 2) * step, (iy - (ny - 1) / 2) * step
                jitter = noise.noise_vector(Vector((x, y, 0)) * 1.7 + offset) * 0.3
                z = height_at(x, y) + 0.7 * noise.noise(Vector((x, y, 0)) * 0.9 + offset) + 0.55 * noise.noise(Vector((x, y, 3)) * 2.3 + offset)
                lower.append(bm.verts.new((x + jitter.x, y + jitter.y, min(z, top - 0.1))))
                upper.append(bm.verts.new((x, y, top)))
        for iy in range(ny - 1):
            for ix in range(nx - 1):
                a = iy * nx + ix
                for tri in ((a, a + nx, a + 1), (a + 1, a + nx, a + nx + 1)):
                    bm.faces.new([lower[i] for i in tri])
                    bm.faces.new([upper[i] for i in reversed(tri)])
        rim = [iy * nx for iy in range(ny)], [iy * nx + nx - 1 for iy in range(ny)], list(range(nx)), [(ny - 1) * nx + i for i in range(nx)]
        for line in rim:
            for a, b in zip(line, line[1:]):
                bm.faces.new((lower[a], lower[b], upper[b], upper[a]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        self.obj = make_cutter(bm)
        self.low, self.high = mesh_bounds(self.obj.data)

    def holds(self, p, margin=0.0):
        return p[2] > self.height_at(p[0], p[1]) - margin


def mesh_bounds(mesh):
    co = np.empty(len(mesh.vertices) * 3)
    mesh.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    return Vector(co.min(axis=0)), Vector(co.max(axis=0))


def add_slots(mesh):
    for name in PAINT_NAMES:
        mesh.materials.append(bpy.data.materials.get(name) or bpy.data.materials.new(name))


def make_cutter(bm):
    mesh = bpy.data.meshes.new("Cutter")
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    add_slots(mesh)
    mesh.polygons.foreach_set("material_index", [PAINT_NAMES.index("broken")] * len(mesh.polygons))
    obj = bpy.data.objects.new("Cutter", mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def box_cutter(boxes, paint):
    """Window and door openings of one wall, as one solid."""
    points, faces = [], []
    for low, high in boxes:
        part = box(low, high, paint)
        faces += [tuple(i + len(points) for i in f) for f in part.faces]
        points += part.points
    mesh = bpy.data.meshes.new("Openings")
    mesh.from_pydata(points, [], faces)
    add_slots(mesh)
    mesh.polygons.foreach_set("material_index", [PAINT_NAMES.index(paint)] * len(mesh.polygons))
    obj = bpy.data.objects.new("Openings", mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def cut(part, cutters):
    """Takes the cutters away from a part. Returns None when nothing is left."""
    mesh = bpy.data.meshes.new("Part")
    mesh.from_pydata(part.points, [], part.faces)
    add_slots(mesh)
    mesh.polygons.foreach_set("material_index", part.paints)
    obj = bpy.data.objects.new("Part", mesh)
    bpy.context.collection.objects.link(obj)
    for cutter in cutters:
        modifier = obj.modifiers.new("Cut", "BOOLEAN")
        modifier.operation, modifier.solver, modifier.object = "DIFFERENCE", "EXACT", cutter
    result = bpy.data.meshes.new_from_object(obj.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    part.points = [v.co.copy() for v in result.vertices]
    part.faces = [tuple(p.vertices) for p in result.polygons]
    part.paints = [p.material_index for p in result.polygons]
    bpy.data.objects.remove(obj)
    bpy.data.meshes.remove(mesh)
    bpy.data.meshes.remove(result)
    return part if part.faces else None


def overlaps(low, high, cutter):
    return all(low[i] < cutter.high[i] and high[i] > cutter.low[i] for i in range(3))


def break_parts(parts, cutters):
    """Bites every part, and returns what is left."""
    kept = []
    for part in parts:
        low, high = part.bounds()
        if part.loose:
            if not any(c.holds((low + high) / 2, 0.25) for c in cutters):
                kept.append(part)
            continue
        near = [c.obj for c in cutters if overlaps(low, high, c)]
        if near:
            part = cut(part, near)
        if part is not None:
            kept.append(part)
    return drop_floating(kept)


def islands(part):
    """Splits a part into the pieces that hang together."""
    owner = list(range(len(part.points)))

    def find(i):
        while owner[i] != i:
            owner[i] = owner[owner[i]]
            i = owner[i]
        return i

    for face in part.faces:
        for index in face[1:]:
            owner[find(index)] = find(face[0])
    groups = {}
    for face, paint in zip(part.faces, part.paints):
        groups.setdefault(find(face[0]), []).append((face, paint))
    if len(groups) == 1:
        return [part]
    pieces = []
    for group in groups.values():
        used = sorted({i for face, _ in group for i in face})
        place = {old: new for new, old in enumerate(used)}
        piece = Part([part.points[i] for i in used], [tuple(place[i] for i in face) for face, _ in group], "broken", part.loose)
        piece.paints = [paint for _, paint in group]
        piece.is_slab = part.is_slab
        pieces.append(piece)
    return pieces


def drop_floating(parts):
    """Keeps only pieces that still rest on the ground through the pieces they touch."""
    pieces = [piece for part in parts for piece in islands(part)]
    bounds = [piece.bounds() for piece in pieces]
    reached = {i for i, (low, _) in enumerate(bounds) if low.z < 0.3}
    front = list(reached)
    while front:
        low, high = bounds[front.pop()]
        for index, (other_low, other_high) in enumerate(bounds):
            if index not in reached and all(low[a] < other_high[a] + 0.03 and high[a] > other_low[a] - 0.03 for a in range(3)):
                reached.add(index)
                front.append(index)
    return [piece for index, piece in enumerate(pieces) if index in reached]


def chunk(rng, center, size, paint="broken"):
    """A broken lump: a box with cut-off corners."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=2.0)
    for _ in range(rng.randint(3, 5)):
        normal = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))).normalized()
        found = bmesh.ops.bisect_plane(
            bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=normal * rng.uniform(0.75, 1.1), plane_no=normal, clear_outer=True
        )
        rim = [e for e in found["geom_cut"] if isinstance(e, bmesh.types.BMEdge)]
        if rim:
            bmesh.ops.contextual_create(bm, geom=rim)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.verts.index_update()
    turn = Matrix.Rotation(rng.uniform(0, math.tau), 3, "Z") @ Matrix.Rotation(rng.uniform(-0.6, 0.6), 3, "X") @ Matrix.Rotation(rng.uniform(-0.6, 0.6), 3, "Y")
    points = [Vector(center) + turn @ Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2])) / 2 for v in bm.verts]
    part = Part(points, [tuple(v.index for v in f.verts) for f in bm.faces], paint, True)
    bm.free()
    return part


def mound(rng, center, radius, height, seed):
    """The dusty heap under a pile of rubble."""
    rings, sides = 5, 16
    points, faces = [Vector((center[0], center[1], height))], []
    for ring in range(1, rings + 1):
        t = ring / rings
        for side in range(sides):
            angle = math.tau * side / sides
            reach = radius * t * (1 + 0.28 * noise.noise(Vector((math.cos(angle), math.sin(angle), seed)) * 1.5))
            lump = 0.25 * noise.noise(Vector((math.cos(angle) * t * 3, math.sin(angle) * t * 3, seed)))
            points.append(Vector((
                center[0] + math.cos(angle) * reach, center[1] + math.sin(angle) * reach,
                height * max((1 - t) ** 1.3 + lump * (1 - t), 0) - 0.12 * t,
            )))
    for side in range(sides):
        after = (side + 1) % sides
        faces.append((0, 1 + side, 1 + after))
        for ring in range(rings - 1):
            a, b = 1 + ring * sides + side, 1 + ring * sides + after
            faces.append((a, a + sides, b + sides, b))
    return Part(points, faces, "dust", True)


def rubble(rng, center, radius, height, paints, pieces):
    """A heap that is high in the middle, with its largest pieces near the bottom."""
    seed = rng.random() * 50
    parts = [mound(rng, center, radius, height, seed)]
    for _ in range(pieces):
        angle, out = rng.uniform(0, math.tau), rng.random() ** 0.7
        x, y = center[0] + math.cos(angle) * radius * out * 1.1, center[1] + math.sin(angle) * radius * out * 1.1
        z = height * max(1 - out, 0) ** 1.3
        scale = rng.uniform(0.3, 1.0) * min(0.35 + radius * 0.16, 1.15)
        if rng.random() < 0.3:
            size = (scale * 1.9, scale * 1.4, 0.24)
        else:
            size = (scale, scale * rng.uniform(0.6, 1.0), scale * rng.uniform(0.5, 0.9))
        paint = rng.choice(paints) if rng.random() < 0.45 else "broken"
        parts.append(chunk(rng, (x, y, z + size[2] * 0.2), size, paint))
    return parts


def bars(rng, parts, limit):
    """Torn cables hanging out of broken floors, a few of them still live."""
    broken = PAINT_NAMES.index("broken")
    found = []
    for part in parts:
        if not part.is_slab:
            continue
        low, high = part.bounds()
        middle = (low + high) / 2
        for face, paint in zip(part.faces, part.paints):
            if paint != broken:
                continue
            points = [part.points[i] for i in face]
            normal = (points[1] - points[0]).cross(points[2] - points[1])
            center = sum(points, Vector()) / len(points)
            flat = Vector((normal.x, normal.y, 0))
            if flat.length > 0.7 * normal.length and normal.length > 1e-4 and low.z < center.z < high.z:
                found.append((center, flat.normalized()))
    rng.shuffle(found)
    result, used = [], []
    for center, out in found:
        if len(result) >= limit:
            break
        if any((center - other).length < 0.45 for other in used):
            continue
        used.append(center)
        length = rng.uniform(0.35, 1.0)
        side = Vector((-out.y, out.x, 0)) * rng.uniform(-0.25, 0.25)
        droop = rng.uniform(-1.6, -0.2)
        result.append(tube(
            [center - out * 0.1, center + out * length * 0.55 + side * 0.4, center + out * length + side + UP * droop * length],
            0.035, rng.choice(("rubber", "rubber", "rubber", "coral", "glow_cyan")), 4,
        ))
    return result


# --- Buildings --------------------------------------------------------------


def outline(width, depth, power=4.0, count=28, turn=0.0):
    """A rounded rectangle, counter-clockwise from above. A higher power has tighter corners."""
    points = []
    for index in range(count):
        angle = math.tau * (index + 0.5) / count
        c, s = math.cos(angle), math.sin(angle)
        x = math.copysign(abs(c) ** (2 / power), c) * width / 2
        y = math.copysign(abs(s) ** (2 / power), s) * depth / 2
        points.append((x * math.cos(turn) - y * math.sin(turn), x * math.sin(turn) + y * math.cos(turn)))
    return points


def shrink(points, by):
    """Moves an outline inwards."""
    return [(x * (1 - by / math.hypot(x, y)), y * (1 - by / math.hypot(x, y))) for x, y in points]


def plate(points, low, high, paint, upper=None):
    """A solid slab with an outline seen from above."""
    count, upper = len(points), upper or points
    corners = [(x, y, low) for x, y in points] + [(x, y, high) for x, y in upper]
    faces = [tuple(reversed(range(count))), tuple(range(count, 2 * count))]
    faces += [(i, (i + 1) % count, (i + 1) % count + count, i + count) for i in range(count)]
    return Part(corners, faces, paint)


def shell(points, low, high, thickness, paint, upper=None):
    """A wall that follows an outline; upper is the outline at its top."""
    count, upper = len(points), upper or points
    corners = [(x, y, low) for x, y in points] + [(x, y, high) for x, y in upper]
    corners += [(x, y, low) for x, y in shrink(points, thickness)] + [(x, y, high) for x, y in shrink(upper, thickness)]
    faces = []
    for i in range(count):
        j = (i + 1) % count
        faces += [
            (i, j, j + count, i + count), (j + 2 * count, i + 2 * count, i + 3 * count, j + 3 * count),
            (i + count, j + count, j + 3 * count, i + 3 * count), (j, i, i + 2 * count, j + 2 * count),
        ]
    return Part(corners, faces, paint)


class Building:
    """A rounded building of storeys, with its front towards -Y, standing on the origin.

    Each storey has a panelled sill, a ribbon of glass, and a lip that can carry a light.
    """

    def __init__(self, seed, width, depth, floors, paint, **options):
        self.rng = random.Random(seed)
        self.seed, self.w, self.d, self.floors, self.paint = seed, width, depth, floors, paint
        self.options = {
            "power": 4.0, "taper": 0.0, "twist": 0.0, "bulge": 0.0, "accent": "coral", "glow": "glow_cyan",
            "fins": 0, "crown": "pad", "shop": "", "lights": 1,
        } | options
        self.top = floors * STOREY
        self.parts = []
        self._build()

    def _ring(self, height, out=0.0):
        """The outline at a height, grown outwards."""
        t = height / self.top
        size = 1 - self.options["taper"] * t + self.options["bulge"] * math.sin(math.pi * min(t, 1))
        turn = math.radians(self.options["twist"]) * height / STOREY
        return outline(self.w * size + 2 * out, self.d * size + 2 * out, self.options["power"], turn=turn)

    def _build(self):
        add, options = self.parts.append, self.options
        add(plate(self._ring(0, 0.5), -0.8, 0.14, "hull"))
        door = box_cutter([((-1.3, -self.d, 0.16), (1.3, -self.d * 0.2, 2.75))], "dark")
        for floor in range(self.floors):
            z = floor * STOREY + 0.14
            sill = 0.5 if floor == 0 and options["shop"] else 0.95
            rings = [
                shell(self._ring(z), z, z + sill, WALL, self.paint, self._ring(z + sill)),
                shell(self._ring(z + STOREY - 0.7), z + STOREY - 0.7, z + STOREY - 0.12, WALL, self.paint, self._ring(z + STOREY - 0.12)),
            ]
            if floor == 0:
                rings = [cut(ring, [door]) for ring in rings]
            self.parts += rings
            self._add_glass(floor, z, z + sill, z + STOREY - 0.7)
            if floor:
                slab = plate(self._ring(z, -WALL * 0.8), z - 0.24, z, "slab")
                slab.is_slab = True
                add(slab)
            add(shell(self._ring(z + STOREY, 0.32), z + STOREY - 0.16, z + STOREY + 0.1, 0.62, options["accent"] if floor % 3 == 0 else "trim"))
            if options["lights"] and floor % options["lights"] == 0:
                add(shell(self._ring(z + STOREY, 0.35), z + STOREY - 0.08, z + STOREY + 0.02, 0.1, options["glow"]))
        bpy.data.objects.remove(door)
        # A service shaft holds the storeys up, and a wall divides them.
        add(plate(outline(self.w * 0.26, self.d * 0.26, 6, 12), 0.1, self.top + 0.1, "inside"))
        add(box((-self.w * 0.4, 0.05, 0.14), (-self.w * 0.1, 0.2, self.top), "inside_b"))
        self._add_fins()
        getattr(self, "_crown_" + options["crown"])()
        if options["shop"]:
            self._add_shop_front()

    def _add_glass(self, floor, base, low, high):
        """One pane for each stretch of the outline; some are gone and a few are still lit."""
        ring, upper = self._ring(low, -0.1), self._ring(high, -0.1)
        inner, inner_upper = shrink(ring, 0.07), shrink(upper, 0.07)
        for index in range(len(ring)):
            after = (index + 1) % len(ring)
            middle = (Vector(ring[index]) + Vector(ring[after])) / 2
            if floor == 0 and middle.y < 0 and abs(middle.x) < 1.6:
                continue
            fate = self.rng.random()
            if fate > 0.86:
                continue
            corners = [
                (*ring[index], low), (*ring[after], low), (*upper[after], high), (*upper[index], high),
                (*inner[index], low), (*inner[after], low), (*inner_upper[after], high), (*inner_upper[index], high),
            ]
            faces = [(0, 1, 2, 3), (5, 4, 7, 6)]
            self.parts.append(Part(corners, faces, self.options["glow"] if fate < 0.025 else "glass", True))
            if index % 2 == 0:
                self.parts.append(tube([(*ring[index], low), (*upper[index], high)], 0.06, "dark", 4))

    def _add_fins(self):
        """Blades that climb the outside and follow its twist."""
        count = self.options["fins"]
        for index in range(count):
            rows = []
            for step in range(self.floors + 1):
                z = 0.14 + step * STOREY
                ring = self._ring(min(z, self.top))
                x, y = ring[(index * len(ring) // count) % len(ring)]
                rows.append((Vector((x, y, z)), Vector((x, y, 0)).normalized()))
            for (a, out_a), (b, out_b) in zip(rows, rows[1:]):
                side_a, side_b = Vector((-out_a.y, out_a.x, 0)) * 0.11, Vector((-out_b.y, out_b.x, 0)) * 0.11
                corners = []
                for point, out, side in ((a, out_a, side_a), (b, out_b, side_b)):
                    corners += [point - side - out * 0.1, point + side - out * 0.1, point - side + out * 0.6, point + side + out * 0.6]
                self.parts.append(Part(corners, BOX_FACES, "trim"))

    def _roof(self):
        slab = plate(self._ring(self.top, -0.1), self.top - 0.02, self.top + 0.26, "slab")
        slab.is_slab = True
        self.parts.append(slab)
        return self.top + 0.26

    def _crown_pad(self):
        """A landing pad and a few machines."""
        add, z, size = self.parts.append, self._roof(), min(self.w, self.d) * (1 - self.options["taper"])
        ring = self._ring(self.top)
        add(shell(ring, z - 0.1, z + 0.75, 0.25, self.paint))
        add(plate(outline(size * 0.62, size * 0.62, 2, 24), z, z + 0.3, "hull"))
        add(shell(outline(size * 0.56, size * 0.56, 2, 24), z + 0.28, z + 0.34, 0.16, self.options["glow"]))
        add(shell(outline(size * 0.3, size * 0.3, 2, 16), z + 0.28, z + 0.34, 0.12, "trim"))
        for side in (-1, 1):
            at = Vector((side * self.w * 0.33, self.d * 0.27, z + 0.55))
            add(block(at, (1.1, 0.9, 1.1), "hull", loose=True))
            add(tube([at + UP * 0.5, at + UP * (2.2 + side)], 0.05, "dark", 5))

    def _crown_dome(self):
        """A glass dome with ribs and a light at its top."""
        z, steps = self._roof(), 5
        rise = min(self.w, self.d) * 0.36
        ring = self._ring(self.top)
        rows = []
        for step in range(steps + 1):
            angle = math.pi / 2 * step / steps * 0.93
            rows.append(([(x * math.cos(angle), y * math.cos(angle)) for x, y in ring], z - 0.05 + rise * math.sin(angle)))
        for step, ((low, z0), (high, z1)) in enumerate(zip(rows, rows[1:])):
            self.parts.append(shell(low, z0, z1, min(0.3, 0.3 * (steps - step) / 2), self.options["accent"] if step == 0 else "solar" if step < 4 else self.paint, high))
        top = Vector((0, 0, rows[-1][1]))
        self.parts.append(tube([top - UP * 0.2, top + UP * 1.6], 0.09, "trim", 6))
        self.parts.append(block(top + UP * 1.6, (0.28, 0.28, 0.28), self.options["glow"], loose=True))

    def _crown_spire(self):
        """A needle that carries two rings of light."""
        z = self._roof()
        size = min(self.w, self.d) * (1 - self.options["taper"])
        base = outline(size * 0.6, size * 0.6, 3, 16)
        self.parts.append(plate(base, z, z + 2.0, self.paint, shrink(base, size * 0.1)))
        self.parts.append(tube([(0, 0, z + 1.9), (0, 0, z + 5), (0, 0, z + 11)], 0.42, "trim", 8, False, 0.05))
        for height, radius in ((3.6, size * 0.34), (5.6, size * 0.22)):
            around = outline(radius * 2, radius * 2, 2, 24)
            self.parts.append(shell(around, z + height, z + height + 0.22, 0.3, "trim"))
            self.parts.append(shell(shrink(around, -0.03), z + height + 0.07, z + height + 0.15, 0.08, self.options["glow"]))
            for index in range(3):
                x, y = around[index * 8]
                self.parts.append(tube([(0, 0, z + height + 0.1), (x * 0.95, y * 0.95, z + height + 0.1)], 0.05, "dark", 4))

    def _add_shop_front(self):
        """A thin canopy and a floating sign with glowing letters."""
        add, front, glow = self.parts.append, -self.d / 2, self.options["glow"]
        width = self.w * 0.78
        canopy = [(-width / 2, 0.3), (-width / 2 + 0.5, -1.7), (width / 2 - 0.5, -1.7), (width / 2, 0.3)]
        add(plate([(x, front + y) for x, y in canopy], 3.0, 3.14, "trim"))
        add(block((0, front - 1.72, 3.07), (width - 1.0, 0.06, 0.1), glow, loose=True))
        for x in (-width / 2 + 0.6, width / 2 - 0.6):
            add(tube([(x, front - 1.5, 0.1), (x, front - 1.5, 3.0)], 0.06, "dark", 6))
        board = min(width * 0.9, 8.0)
        z = STOREY + 0.95
        add(block((0, front - 0.62, z), (board, 0.16, 1.3), "dark"))
        for x in (-board * 0.36, board * 0.36):
            add(block((x, front - 0.2, z), (0.14, 0.9, 0.14), "dark"))
        for edge in (-0.68, 0.68):
            add(block((0, front - 0.64, z + edge), (board + 0.3, 0.22, 0.07), glow, loose=True))
        text = lettering(self.options["shop"], 0.7, glow)
        low, high = text.bounds()
        fit = min((board - 0.6) / (high.x - low.x), 1.0)
        add(text.moved(Matrix.Translation((0, front - 0.76, z)) @ Matrix.Scale(fit, 4)))


class Capsules:
    """Living capsules plugged into a frame, each pushed in or out a little."""

    WIDE, TALL, DEEP = 3.9, 3.3, 5.2

    def __init__(self, seed, columns, floors, paint, **options):
        self.rng = random.Random(seed)
        self.seed, self.paint, self.floors = seed, paint, floors
        self.options = {"accent": "coral", "glow": "glow_warm", "crown": "frame"} | options
        self.w, self.d, self.top = columns * self.WIDE + 0.6, 2 * self.DEEP + 1.2, floors * self.TALL + 0.6
        self.parts = []
        add, rng = self.parts.append, self.rng
        add(box((-self.w / 2 - 0.4, -self.d / 2 - 0.2, -0.8), (self.w / 2 + 0.4, self.d / 2 + 0.2, 0.14), "hull"))
        add(box((-self.w / 2, -0.55, 0.1), (self.w / 2, 0.55, self.top + 1.6), "inside"))
        for floor in range(floors + 1):
            z = 0.36 + floor * self.TALL
            slab = box((-self.w / 2, -self.d / 2 + 1.4, z - 0.2), (self.w / 2, self.d / 2 - 1.4, z), "slab")
            slab.is_slab = True
            add(slab)
        for column in range(columns + 1):
            x = -self.w / 2 + 0.3 + column * self.WIDE
            for y in (-self.d / 2 + 1.6, self.d / 2 - 1.6):
                add(box((x - 0.14, y - 0.14, 0), (x + 0.14, y + 0.14, self.top + 0.4), "dark"))
        for floor in range(floors):
            for column in range(columns):
                for side in (-1, 1):
                    if rng.random() < 0.08:
                        continue
                    x = (column - (columns - 1) / 2) * self.WIDE
                    out = 0.75 + rng.choice((0.0, 0.45, 0.9))
                    paint = self.options["accent"] if rng.random() < 0.22 else paint_or(self.paint, rng)
                    self._add_capsule(Vector((x, side * out, 0.36 + floor * self.TALL + self.TALL / 2 - 0.08)), side, paint)
        for x in (-self.w * 0.3, self.w * 0.25):
            add(tube([(x, 0, self.top + 1.5), (x, 0, self.top + 4.5)], 0.07, "dark", 5))
            add(block((x, 0, self.top + 4.5), (0.24, 0.24, 0.24), self.options["glow"], loose=True))
        add(box((-self.w / 2 + 0.3, 0.55, 0.3), (-self.w / 2 + 0.6, 0.62, self.top + 1.2), self.options["glow"]))

    def _add_capsule(self, at, side, paint):
        """A tube with a rounded square section, open towards the street behind its window."""
        section = outline(self.WIDE - 0.35, self.TALL - 0.12, 5, 20)
        turn = Matrix.Translation(at) @ (Matrix.Rotation(math.pi / 2, 4, "X") if side < 0 else Matrix.Rotation(-math.pi / 2, 4, "X"))
        glow, rng = self.options["glow"], self.rng
        self.parts.append(shell(section, 0, self.DEEP - 0.2, 0.24, paint).moved(turn))
        self.parts.append(shell(shrink(section, -0.08), self.DEEP - 0.55, self.DEEP - 0.2, 0.3, "trim").moved(turn))
        inner = shrink(section, 0.24)
        fate = rng.random()
        if fate < 0.82:
            pane = plate(inner, self.DEEP - 0.75, self.DEEP - 0.68, glow if fate < 0.14 else "glass")
            pane.loose = True
            self.parts.append(pane.moved(turn))
        if rng.random() < 0.4:
            self.parts.append(shell(shrink(section, 0.02), self.DEEP - 0.24, self.DEEP - 0.16, 0.12, glow).moved(turn))

    def _place(self, side, along, out, z):
        return place_by_wall(self, side, along, out, z)


def paint_or(paint, rng):
    return paint if rng.random() < 0.8 else "hull"


def place_by_wall(b, side, along, out, z):
    """A point by a side: 0 front, 1 back, 2 left, 3 right; out points away from the building."""
    if side < 2:
        sign = -1 if side == 0 else 1
        return Vector((along, sign * (b.d / 2 + out), z))
    sign = -1 if side == 2 else 1
    return Vector((sign * (b.w / 2 + out), along, z))


def shell_damage(b, amount):
    """Bites for a building that still stands: a corner of the top, and holes in the walls."""
    rng, cutters = b.rng, []
    size = min(b.w, b.d)
    corners = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
    rng.shuffle(corners)
    for index, (sx, sy) in enumerate(corners[:1 + (amount > 0.6)]):
        radius = size * rng.uniform(0.28, 0.36) * (0.75 + amount * 0.6) * (1 - 0.25 * index)
        cutters.append(Blob((sx * b.w * 0.42, sy * b.d * 0.38, b.top + 0.6 - radius * 0.15), radius, b.seed + index, 1.15))
    for index in range(1 + int(amount * 2.5)):
        side = 0 if index == 0 else rng.randint(0, 3)
        length = b.w if side < 2 else b.d
        at = place_by_wall(b, side, rng.uniform(-0.3, 0.3) * length, -0.2, rng.uniform(0.25, 0.75) * b.top + 0.4)
        cutters.append(Blob(at, rng.uniform(0.7, 1.3) * (0.8 + amount * 0.4), b.seed * 3 + index + 9))
    return cutters


def collapse_damage(b, low, high, lean):
    """Most of the building is gone; one corner still stands."""
    rng = b.rng
    direction = Vector((math.cos(lean), math.sin(lean)))
    reach = abs(direction.x) * b.w / 2 + abs(direction.y) * b.d / 2

    def height_at(x, y):
        t = min(max((Vector((x, y)).dot(direction) / reach + 1) / 2, 0), 1)
        wave = 0.13 * math.sin(x * 0.9 + b.seed) + 0.1 * math.sin(y * 1.3 + b.seed * 2)
        t = min(max(t + wave, 0), 1)
        return low + (high - low) * t * t * (3 - 2 * t)

    cutters = [Collapse((b.w / 2 + 2.5, b.d / 2 + 2.5), b.top + 18, b.seed, height_at)]
    for index in range(2):
        side = rng.randint(0, 3)
        length = b.w if side < 2 else b.d
        at = place_by_wall(b, side, rng.uniform(-0.3, 0.3) * length, 0, rng.uniform(1.0, max(low, 1.5)))
        cutters.append(Blob(at, rng.uniform(0.9, 1.4), b.seed * 3 + index))
    return cutters


def finish_building(b, cutters, heaps, is_collapsed):
    """Breaks a building and gathers rubble where it fell."""
    rng = b.rng
    parts = break_parts(b.parts, cutters)
    parts += bars(rng, parts, 14 if b.floors < 4 else 34)
    paints = [b.paint, b.paint, "slab", "hull", b.options["accent"]]
    for cutter in cutters:
        if isinstance(cutter, Blob):
            if cutter.radius < 0.95:
                continue
            out = Vector((cutter.center.x / b.w, cutter.center.y / b.d))
            out = Vector((math.copysign(1, out.x) if abs(out.x) > 0.35 else 0, math.copysign(1, out.y) if abs(out.y) > 0.35 else 0))
            at = Vector((cutter.center.x, cutter.center.y)) + out * 1.2
            size = min(cutter.radius * 0.95, 3.4)
            parts += rubble(rng, (at.x, at.y, 0), size, size * 0.36, paints, int(6 + size * 6))
    if is_collapsed:
        for _ in range(heaps):
            at = (rng.uniform(-0.45, 0.45) * b.w, rng.uniform(-0.45, 0.45) * b.d, 0)
            size = rng.uniform(0.28, 0.42) * min(b.w, b.d)
            parts += rubble(rng, at, size, size * rng.uniform(0.3, 0.5), paints, int(8 + size * 5))
    for cutter in cutters:
        bpy.data.objects.remove(cutter.obj)
    return parts


def standing(amount, kind, seed, *args, **options):
    def build():
        b = kind(seed, *args, **options)
        return finish_building(b, shell_damage(b, amount), 0, False)
    return build


def collapsed(low, high, lean, heaps, kind, seed, *args, **options):
    def build():
        b = kind(seed, *args, **options)
        return finish_building(b, collapse_damage(b, low, high, lean), heaps, True)
    return build


def leaning_tower():
    """A tall twisted tower that has sunk at one side and lost its top."""
    b = Building(77, 14, 14, 10, "white", power=3.0, taper=0.22, twist=6, fins=7, accent="teal", glow="glow_cyan", lights=2)
    cutters = collapse_damage(b, 21, 33.5, 0.7)
    cutters.append(Blob((-6.2, -4.5, 9.5), 3.3, 5))
    cutters.append(Blob((6.0, -3, 17), 2.4, 6))
    cutters.append(Blob((1, -6, 23), 1.8, 7))
    parts = break_parts(b.parts, cutters)
    parts += bars(b.rng, parts, 60)
    turn = Matrix.Translation((0, 0, -1.7)) @ Matrix.Rotation(0.14, 4, "Y") @ Matrix.Rotation(0.06, 4, "X")
    for part in parts:
        part.moved(turn)
    # Its foundation reaches down, so the raised side does not float.
    parts.append(plate(outline(15, 15, 3), -4.5, -0.7, "hull").moved(turn))
    for x, y, size in ((-8, -6.5, 4.0), (8.5, -4, 3.6), (7.5, 5, 3.0), (-2, -8.5, 2.6), (-8, 5, 2.4)):
        parts += rubble(b.rng, (x, y, 0), size, size * 0.42, ["white", "slab", "hull", "teal"], int(10 + size * 6))
    for cutter in cutters:
        bpy.data.objects.remove(cutter.obj)
    return parts


def beacon():
    """The landmark of the first city: a blade with rings around its core. One ring has fallen."""
    rng = random.Random(31)
    base = outline(8.4, 8.4, 2, 24)
    parts = [plate(base, -0.8, 0.5, "hull"), plate(shrink(base, 0.7), 0.5, 1.1, "white", shrink(base, 1.2)),
             shell(shrink(base, 0.55), 0.48, 0.58, 0.14, "glow_lime")]
    for index in range(3):
        turn = Matrix.Rotation(math.tau * index / 3, 4, "Z")
        blade = prism([(1.0, 1.0), (2.9, 1.0), (2.2, 9), (1.5, 18), (0.8, 27), (0.7, 27), (0.9, 18), (1.2, 9)], -0.28, 0.28, "white")
        parts.append(blade.moved(turn))
        parts.append(prism([(2.86, 2), (2.98, 2), (2.3, 9), (1.6, 18), (1.52, 18), (2.2, 9)], -0.09, 0.09, "glow_lime").moved(turn))
    parts.append(tube([(0, 0, 1), (0, 0, 12), (0, 0, 28)], 0.75, "glass", 10, False, 0.3))
    parts.append(tube([(0, 0, 28), (0, 0, 33)], 0.28, "trim", 8, False, 0.03))
    for z, radius, tilt in ((8.5, 4.6, 0.0), (15.5, 3.7, 0.16)):
        around = outline(radius * 2, radius * 2, 2, 32)
        turn = Matrix.Translation((0, 0, z)) @ Matrix.Rotation(tilt, 4, "Y")
        parts.append(shell(around, -0.35, 0.35, 0.5, "white").moved(turn))
        parts.append(shell(shrink(around, -0.03), -0.09, 0.09, 0.1, "glow_lime").moved(turn))
        for index in range(3):
            x, y = around[(index * 32 // 3 + 1) % 32]
            parts.append(tube([(0, 0, 0), (x * 0.96, y * 0.96, 0)], 0.13, "dark", 6, False).moved(turn))
    cutters = [Blob((3.9, -2.4, 8.4), 1.6, 3), Blob((-1.3, 0.6, 22.5), 1.5, 8), Blob((1.6, -1.6, 4.6), 0.9, 12)]
    parts = break_parts(parts, cutters)
    around = outline(6.2, 6.2, 2, 28)
    fallen = shell(around, -0.35, 0.35, 0.5, "white").moved(Matrix.Translation((-5.2, 2.4, 1.6)) @ Matrix.Rotation(-0.85, 4, "Y"))
    parts += break_parts([fallen], [cutters[0]]) + rubble(rng, (3.9, -3.6, 0), 2.4, 0.9, ["white", "hull"], 22)
    parts += rubble(rng, (-6.4, 2.4, 0), 2.0, 0.6, ["white", "hull"], 14)
    for cutter in cutters:
        bpy.data.objects.remove(cutter.obj)
    return parts


# --- Streets ----------------------------------------------------------------

ROAD, WALK, TILE = 7.0, 2.6, 8.0


def street(seed, bites):
    """Eight metres of road along X, with pavements and lights set into the kerbs."""
    def build():
        rng = random.Random(seed)
        half = TILE / 2
        parts = [box((-half, -ROAD / 2, -0.35), (half, ROAD / 2, 0.05), "asphalt")]
        for x in (-2, 2):
            parts.append(prism([(x - 1.2, 0), (x + 0.8, 0), (x + 1.2, 0.062), (x - 0.8, 0.062)], -0.09, 0.09, "trim"))
        for side in (-1, 1):
            for near, far, top, paint in ((0, 0.3, 0.2, "trim"), (0.3, WALK, 0.17, "paving")):
                y0, y1 = sorted((side * (ROAD / 2 + near), side * (ROAD / 2 + far)))
                parts.append(box((-half, y0, -0.35), (half, y1, top), paint))
            if seed % 2 or rng.random() < 0.5:
                y = side * (ROAD / 2 + 0.15)
                parts.append(box((-half + 0.4, y - 0.05, 0.1), (half - 0.4, y + 0.05, 0.215), "glow_cyan"))
        cutters = []
        for index in range(bites):
            at = (rng.uniform(-2.6, 2.6), rng.uniform(-1, 1) * (ROAD / 2 + WALK), 0.25)
            cutters.append(Blob(at, rng.uniform(0.7, 1.5), seed * 7 + index, 0.5))
        parts = break_parts(parts, cutters)
        for cutter in cutters:
            for _ in range(4):
                angle = rng.uniform(0, math.tau)
                out = cutter.radius * rng.uniform(0.7, 1.3)
                x = min(max(cutter.center.x + math.cos(angle) * out, -3.6), 3.6)
                size = rng.uniform(0.2, 0.5)
                parts.append(chunk(rng, (x, cutter.center.y + math.sin(angle) * out, 0.08), (size, size, size * 0.5), "asphalt"))
            bpy.data.objects.remove(cutter.obj)
        return parts
    return build


def crossing():
    """Where two streets meet: road in the middle and pavement at its corners."""
    outer, inner = ROAD / 2 + WALK, ROAD / 2
    parts = [box((-outer, -inner, -0.35), (outer, inner, 0.05), "asphalt")]
    for side in (-1, 1):
        y0, y1 = sorted((side * inner, side * outer))
        parts.append(box((-inner, y0, -0.35), (inner, y1, 0.05), "asphalt"))
        for x in (-1, 1):
            x0, x1 = sorted((x * inner, x * outer))
            parts.append(box((x0, y0, -0.35), (x1, y1, 0.17), "paving"))
        for index in range(6):
            a = -inner + 0.65 + index * 1.14
            parts.append(box((a - 0.28, side * (inner + 1.3) - 1.0, 0.0), (a + 0.28, side * (inner + 1.3) + 1.0, 0.062), "trim"))
            parts.append(box((side * (inner + 1.3) - 1.0, a - 0.28, 0.0), (side * (inner + 1.3) + 1.0, a + 0.28, 0.062), "trim"))
    parts.append(shell(outline(4.4, 4.4, 2, 28), 0.0, 0.065, 0.16, "glow_cyan"))
    blob = Blob((2.2, -1.2, 0.3), 1.5, 4, 0.5)
    parts = break_parts(parts, [blob])
    bpy.data.objects.remove(blob.obj)
    return parts


def plaza():
    """A paved square, 28 m wide, with rings of light and darker stone."""
    parts = [box((-14.1, -14.1, -0.35), (14.1, 14.1, 0.17), "paving")]
    rng = random.Random(8)
    for radius, width, paint in ((12.4, 0.18, "glow_lime"), (11.0, 1.4, "hull"), (7.2, 0.18, "glow_lime")):
        parts.append(shell(outline(radius * 2, radius * 2, 2, 40), 0.0, 0.19, width, paint))
    blobs = [Blob((rng.uniform(-10, 10), rng.uniform(-10, 10), 0.35), rng.uniform(1.0, 1.9), 60 + i, 0.4) for i in range(7)]
    parts = break_parts(parts, blobs)
    for blob in blobs:
        bpy.data.objects.remove(blob.obj)
    return parts


def torn(points, rng, by, step=0.9):
    """The same outline with an edge that has broken away unevenly, never outwards."""
    out = []
    for (ax, ay), (bx, by_) in zip(points, points[1:] + points[:1]):
        count = max(int(math.hypot(bx - ax, by_ - ay) / step), 1)
        for i in range(count):
            t = i / count
            x, y = ax + (bx - ax) * t, ay + (by_ - ay) * t
            far = math.hypot(x, y) or 1
            pull = rng.uniform(0, by) if i % 2 else rng.uniform(0, by * 0.4)
            out.append((x - x / far * pull, y - y / far * pull))
    return out


def lot(seed, bites):
    """The worn ground of a building, 15 m wide: big slabs with torn edges, some of them gone."""
    def build():
        rng = random.Random(seed)
        parts, size = [], 5.0
        for row in range(3):
            for column in range(3):
                x, y = (column - 1) * size, (row - 1) * size
                half = size / 2 - 0.05
                corners = [(-half, -half), (half, -half), (half, half), (-half, half)]
                loose = 1.1 if (row, column) != (1, 1) else 0.3
                around = [(x + a, y + b) for a, b in torn(corners, rng, loose)]
                parts.append(plate(around, -0.3, 0.05 + rng.uniform(-0.02, 0.02), "paving"))
        cutters = [Blob((rng.uniform(-6.5, 6.5), rng.uniform(-6.5, 6.5), 0.2), rng.uniform(0.9, 1.9), seed * 5 + i, 0.5) for i in range(bites)]
        parts = break_parts(parts, cutters)
        for cutter in cutters:
            for _ in range(3):
                size = rng.uniform(0.2, 0.55)
                parts.append(chunk(rng, (cutter.center.x + rng.uniform(-1, 1), cutter.center.y + rng.uniform(-1, 1), 0.02), (size, size, size * 0.45), "paving"))
            bpy.data.objects.remove(cutter.obj)
        return parts
    return build


def street_end():
    """The last eight metres of a road. Towards +X it breaks into plates that sink into the ground."""
    rng = random.Random(47)
    parts = []
    bottom, half = -0.6, ROAD / 2
    edge = [(-4, -half), (0.6, -half), (1.7, -half * 0.55), (0.4, -half * 0.2), (2.5, half * 0.1), (1.2, half * 0.45), (1.9, half * 0.7), (0.2, half), (-4, half)]
    parts.append(plate(edge, bottom, 0.05, "asphalt"))
    for side, far in ((-1, 1.4), (1, -0.6)):
        walk = [(-4, side * half), (far, side * half), (far - 0.9, side * (half + WALK * 0.5)), (far + 0.3, side * (half + WALK)), (-4, side * (half + WALK))]
        parts.append(plate(walk if side > 0 else walk[::-1], bottom, 0.17, "paving"))
    for index in range(15):
        x = rng.uniform(1.6, 5.6)
        y = rng.uniform(-1, 1) * (half + WALK) * (1.05 - x * 0.09)
        size = rng.uniform(0.7, 1.7) * (1.15 - x * 0.1)
        piece = plate(torn(outline(size * 1.6, size * 1.2, 3, 7), rng, 0.25, 9), -0.22, 0.0, "asphalt" if abs(y) < half else "paving")
        tilt = Matrix.Translation((x, y, 0.05 - x * 0.012)) @ Matrix.Rotation(rng.uniform(0, math.tau), 4, "Z") @ Matrix.Rotation(rng.uniform(-0.13, 0.13), 4, "X")
        parts.append(piece.moved(tilt))
    for _ in range(9):
        size = rng.uniform(0.2, 0.45)
        parts.append(chunk(rng, (rng.uniform(0.8, 6.0), rng.uniform(-5, 5), 0.02), (size, size, size * 0.5), "asphalt"))
    return parts


def maglev(is_broken):
    """Sixteen metres of raised magnetic track along X, on one forked pier."""
    def build():
        rng = random.Random(90 + is_broken)
        section = [(-2.6, 8.2), (-1.5, 7.2), (1.5, 7.2), (2.6, 8.2), (2.6, 8.75), (2.2, 8.75), (2.0, 8.35), (-2.0, 8.35), (-2.2, 8.75), (-2.6, 8.75)]
        deck = prism(section, -8, 8, "white", "x")
        deck.is_slab = True
        parts = [deck, box((-8, -0.45, 8.3), (8, 0.45, 8.8), "dark"), box((-8, -0.2, 8.78), (8, 0.2, 8.86), "glow_cyan")]
        for side in (-1, 1):
            y0, y1 = sorted((side * 2.58, side * 2.66))
            parts.append(box((-8, y0, 8.35), (8, y1, 8.5), "glow_cyan"))
            parts.append(prism([(side * 0.5, 3.2), (side * 0.5 + 0.9 * side, 3.6), (side * 2.0, 7.3), (side * 1.1, 7.3)][::side], -0.55, 0.55, "hull", "x"))
        parts.append(plate(outline(1.7, 2.6, 3, 16), -1, 4.2, "hull", outline(1.3, 2.4, 3, 16)))
        parts.append(shell(outline(1.75, 2.66, 3, 16), 2.0, 2.16, 0.3, "lime"))
        cutters = [Blob((-3, 2.6, 8.7), 0.9, 2)]
        if is_broken:
            cutters += [Blob((8.2, 0.8, 8), 3.6, 21), Blob((5.2, -2.4, 7.8), 1.9, 22), Blob((0.7, -1.3, 2.6), 0.7, 23)]
        parts = break_parts(parts, cutters)
        parts += bars(rng, parts, 26)
        if is_broken:
            fallen = prism(section, -3.0, 3.0, "white", "x").moved(
                Matrix.Translation((7.4, 0.6, 1.5)) @ Matrix.Rotation(0.42, 4, "Y") @ Matrix.Rotation(0.3, 4, "X") @ Matrix.Translation((0, 0, -8)))
            bite = Blob((10, 2.4, 0.8), 1.6, 31)
            fallen = cut(fallen, [bite.obj])
            bpy.data.objects.remove(bite.obj)
            parts.append(fallen)
            parts += rubble(rng, (7.5, 0, 0), 3.8, 1.0, ["white", "hull", "slab"], 34)
        for cutter in cutters:
            bpy.data.objects.remove(cutter.obj)
        return parts
    return build


# --- Props ------------------------------------------------------------------


def tram():
    """A carriage that came off the track, 13 m along X."""
    rng = random.Random(44)
    turn = Matrix.Rotation(math.pi / 2, 4, "Y") @ Matrix.Rotation(math.pi / 2, 4, "Z")
    parts = []
    spans = [(-6.6, 0.45), (-5.6, 0.82), (-4.2, 1.0), (4.2, 1.0), (5.6, 0.82), (6.6, 0.45)]
    for (a, small), (b, large) in zip(spans, spans[1:]):
        section, after = outline(3.0 * small, 2.9 * small, 4, 20), outline(3.0 * large, 2.9 * large, 4, 20)
        parts.append(shell(section, a, b, 0.16, "white", after).moved(turn))
    parts.append(box((-5.0, -1.2, -1.15), (5.0, 1.2, -0.95), "hull"))
    for side in (-1, 1):
        for index in range(5):
            x = -3.6 + index * 1.8
            parts.append(block((x, side * 1.5, 0.35), (1.5, 0.05, 0.95), "glass" if rng.random() < 0.8 else "dark", loose=True))
        parts.append(block((0, side * 1.5, -0.45), (9.2, 0.06, 0.16), "lime", loose=True))
        parts.append(block((0, side * 1.5, -0.25), (9.2, 0.05, 0.06), "glow_cyan", loose=True))
    parts = [part.moved(Matrix.Translation((0, 0, 1.5))) for part in parts]
    cutters = [Blob((3.6, -1.4, 2.4), 1.35, 9), Blob((-2.6, 0.5, 3.0), 1.1, 10)]
    parts = break_parts(parts, cutters)
    for cutter in cutters:
        bpy.data.objects.remove(cutter.obj)
    lean = Matrix.Translation((0, 0, 0.15)) @ Matrix.Rotation(0.2, 4, "X") @ Matrix.Rotation(-0.05, 4, "Y")
    return [part.moved(lean) for part in parts] + rubble(rng, (4.5, -2.4, 0), 1.8, 0.5, ["white", "hull"], 12)


def street_lamp(is_bent):
    def build():
        if is_bent:
            pole = [(0, 0, 0), (0, 0, 2.2), (0.3, 0, 3.1), (1.5, 0.1, 3.7), (2.9, 0.2, 3.1)]
        else:
            pole = [(0, 0, 0), (-0.25, 0, 2.6), (-0.1, 0, 4.6), (0.7, 0, 5.9), (2.2, 0, 6.3)]
        start, end = Vector(pole[-2]), Vector(pole[-1])
        parts = [tube(pole, 0.13, "white", 8, end_radius=0.05), plate(outline(0.6, 0.6, 2, 12), 0, 0.3, "hull")]
        parts.append(tube([start.lerp(end, 0.25) - UP * 0.1, end - UP * 0.08], 0.05, "dark" if is_bent else "glow_warm", 6))
        parts.append(tube([Vector(pole[0]) + UP * 0.9, Vector(pole[0]).lerp(Vector(pole[1]), 0.5) + UP * 0.2], 0.15, "lime", 8))
        return parts
    return build


def relay_pylon():
    """A mast with a dish and a ring, trailing cut cables."""
    rng = random.Random(3)
    parts = [plate(outline(1.3, 1.3, 3, 12), -0.5, 0.6, "hull", outline(0.9, 0.9, 3, 12)), tube([(0, 0, 0.4), (0, 0, 9.4)], 0.2, "white", 8, end_radius=0.08)]
    for z, radius in ((8.2, 0.9), (7.1, 1.25)):
        around = outline(radius * 2, radius * 2, 2, 18)
        for wall, paint in ((shell(around, z, z + 0.14, 0.16, "trim"), None), (shell(shrink(around, -0.02), z + 0.04, z + 0.1, 0.05, "glow_cyan"), None)):
            wall.loose = True
            parts.append(wall)
        for index in range(3):
            x, y = around[index * 6]
            parts.append(tube([(0, 0, z + 0.07), (x, y, z + 0.07)], 0.035, "dark", 4))
            reach = rng.uniform(0.6, 1.5)
            parts.append(tube([
                (x, y, z), (x * (1 + reach * 0.4), y * (1 + reach * 0.4), z - 1.6), (x * (1 + reach * 0.6), y * (1 + reach * 0.6), z - 3.6 - rng.random() * 2),
            ], 0.03, "rubber", 4))
    dish = shell(outline(1.5, 1.5, 2, 14), 0, 0.3, 0.1, "white", outline(0.3, 0.3, 2, 14))
    dish.loose = True
    parts.append(dish.moved(Matrix.Translation((0.5, 0, 5.2)) @ Matrix.Rotation(-1.2, 4, "Y")))
    return parts


def kiosk():
    """A drinks machine behind a screen of light."""
    body = plate(outline(1.3, 0.85, 5, 20), 0, 2.05, "white")
    parts = [body, plate(outline(1.4, 0.95, 5, 20), 2.05, 2.15, "lime"), plate(outline(1.4, 0.95, 5, 20), -0.05, 0.12, "dark")]
    for part in parts:
        part.loose = True
    parts += [block((-0.1, -0.42, 1.3), (0.8, 0.06, 1.05), "dark", loose=True), block((-0.1, -0.45, 1.3), (0.72, 0.03, 0.97), "glow_cyan", loose=True),
              block((0.44, -0.42, 1.2), (0.16, 0.06, 0.6), "dark", loose=True), block((0, -0.42, 0.42), (0.8, 0.06, 0.28), "dark", loose=True)]
    for row in range(3):
        for column in range(4):
            paint = ("coral", "mustard", "lime", "white", "blue")[(row * 2 + column) % 5]
            parts.append(tube([(-0.36 + column * 0.17, -0.48, 0.9 + row * 0.32), (-0.36 + column * 0.17, -0.48, 1.1 + row * 0.32)], 0.05, paint, 6))
    return parts


def loft(rings, paint, loose=False):
    """A solid skin over closed rings with the same number of points."""
    count = len(rings[0])
    points = [p for ring in rings for p in ring]
    faces = []
    for row in range(len(rings) - 1):
        for i in range(count):
            a, b = row * count + i, row * count + (i + 1) % count
            faces.append((a, a + count, b + count, b))
    last = (len(rings) - 1) * count
    faces += [tuple(range(count)), tuple(reversed(range(last, last + count)))]
    return Part(points, faces, paint, loose)


class CarBody:
    """The surface of a car along X, with its nose towards +X; all sizes are in metres.

    A shape gives (x, height) points for the bonnet line and the roof, and where the glass ends.
    """

    SHAPES = {
        "sedan": {
            "belt": [(-2.3, 0.88), (-2.2, 0.97), (-1.6, 1.0), (0.0, 0.93), (0.95, 0.9), (1.6, 0.8), (2.15, 0.66), (2.3, 0.55)],
            "roof": [(-1.95, 0.99), (-1.25, 1.3), (-0.6, 1.43), (-0.1, 1.44), (0.3, 1.36), (1.1, 0.88)], "rear": -1.2, "front": 0.28,
        },
        "hatch": {
            "belt": [(-2.05, 0.92), (-1.95, 1.05), (-1.4, 1.05), (0.0, 0.98), (1.05, 0.95), (1.6, 0.86), (2.0, 0.72), (2.12, 0.58)],
            "roof": [(-2.0, 1.04), (-1.72, 1.46), (-1.0, 1.58), (-0.1, 1.58), (0.35, 1.48), (1.2, 0.93)], "rear": -1.66, "front": 0.36,
        },
    }
    AXLES = (-1.38, 1.36)

    def __init__(self, style):
        self.shape = self.SHAPES[style]
        self.low, self.high = self.shape["belt"][0][0], self.shape["belt"][-1][0]

    @staticmethod
    def _soft(points, x):
        """Reads a line of points with its corners rounded off."""
        xs, ys = zip(*points)
        return sum(np.interp(x + d, xs, ys) for d in (-0.16, -0.08, 0, 0.08, 0.16)) / 5

    def width(self, x):
        """Half the width: a little narrower towards the ends, with rounded corners."""
        t = (x - self.low) / (self.high - self.low) * 2 - 1
        return 0.93 * (1 - 0.07 * t * t) * (1 - max(abs(t) - 0.8, 0) ** 2 * 7.5)

    def ring(self, x):
        """Half a section from the floor to the bonnet, then its mirror image."""
        w, top = self.width(x), self._soft(self.shape["belt"], x)
        t = abs((x - self.low) / (self.high - self.low) * 2 - 1)
        floor = 0.2 + 0.16 * max(t - 0.78, 0) / 0.22
        # Wings swell over the wheels.
        swell = 0.035 * sum(math.exp(-((x - axle) / 0.42) ** 2) for axle in self.AXLES)
        half = [
            (0.0, floor), (w * 0.8, floor), (w * 0.95, floor + 0.05), (w * 0.985 + swell * 0.5, floor + 0.16), (w * 0.985 + swell, 0.5),
            (w + swell, 0.62 * top + 0.1), (w * 0.985 + swell * 0.6, top - 0.13), (w * 0.95, top - 0.05), (w * 0.86, top), (w * 0.5, top + 0.025), (0.0, top + 0.035),
        ]
        return [Vector((x, -y, z)) for y, z in half] + [Vector((x, y, z)) for y, z in reversed(half[1:-1])]

    def side(self, x, z, out=0.0):
        """The point of the right-hand side at a height."""
        ring = self.ring(x)[2:9]
        for a, b in zip(ring, ring[1:]):
            if a.z <= z <= b.z:
                return a.lerp(b, (z - a.z) / max(b.z - a.z, 1e-6)) - Vector((0, out, 0))
        return ring[-1].copy()

    def cabin(self, x, out=0.0):
        """Half a section of the glasshouse: belt, shoulder of the roof, and its middle."""
        belt, roof = self._soft(self.shape["belt"], x), max(self._soft(self.shape["roof"], x), 0)
        rise = max(roof - belt, 0.0)
        low = 0.8 * self.width(x) / 0.93 + out
        lean = 0.42 * rise
        return [(low, belt - 0.06), (low - lean * 0.55, belt + rise * 0.55), (low - lean, belt + rise * 0.9 + out), ((low - lean) * 0.6, roof - 0.005 + out), (0.0, roof + 0.015 + out)]

    def cabin_ring(self, x, out=0.0):
        half = self.cabin(x, out)
        return [Vector((x, -y, z)) for y, z in half] + [Vector((x, y, z)) for y, z in reversed(half[:-1])]


def wheel(rng, is_flat):
    """A tyre with a five-spoked rim, its outside towards -Y, with the hub on the origin."""
    sides, outer = 24, 0.34
    profile = [(-0.11, 0.21), (-0.115, 0.3), (-0.085, outer), (0.085, outer), (0.115, 0.3), (0.11, 0.21)]
    points, faces = [], []
    for side in range(sides):
        angle = math.tau * side / sides
        for y, r in profile:
            z = math.sin(angle) * r
            if is_flat and z < -0.24:
                y, z = y * 1.35, -0.24 + (z + 0.24) * 0.12
            points.append((math.cos(angle) * r, y, z))
    n = len(profile)
    for side in range(sides):
        after = (side + 1) % sides
        faces += [(side * n + i, side * n + (i + 1) % n, after * n + (i + 1) % n, after * n + i) for i in range(n)]
    parts = [Part(points, faces, "rubber", True), tube([(0, 0.05, 0), (0, -0.03, 0)], 0.22, "dark", 20)]
    rim = shell(outline(0.44, 0.44, 2, 24), 0.03, 0.12, 0.03, "steel").moved(Matrix.Rotation(math.pi / 2, 4, "X"))
    rim.loose = True
    parts.append(rim)
    start = rng.uniform(0, math.tau)
    for index in range(5):
        turn = Matrix.Rotation(start + math.tau * index / 5, 4, "Y")
        parts.append(block((0.11, -0.075, 0), (0.2, 0.035, 0.05), "steel", loose=True).moved(turn))
    parts.append(tube([(0, -0.02, 0), (0, -0.105, 0)], 0.055, "steel", 10))
    return parts


def car(style, paint, seed, crash, missing=None):
    """An abandoned car. The crash is (x, y, z, radius, depth): where the body is crumpled."""
    def build():
        rng, form = random.Random(seed), CarBody(style)
        stations = np.concatenate([np.linspace(form.low, form.low + 0.3, 5)[:-1], np.linspace(form.low + 0.3, form.high - 0.3, 44), np.linspace(form.high - 0.3, form.high, 5)[1:]])
        body = loft([form.ring(x) for x in stations], paint)
        # Wheel arches.
        for axle in form.AXLES:
            for side in (-1, 1):
                arch = tube([(axle, side * 0.62, 0.36), (axle, side * 1.2, 0.36)], 0.405, "dark", 24, False)
                mesh = bmesh.new()
                corners = [mesh.verts.new(p) for p in arch.points]
                for face in arch.faces:
                    mesh.faces.new([corners[i] for i in face])
                bmesh.ops.recalc_face_normals(mesh, faces=mesh.faces[:])
                cutter = make_cutter(mesh)
                cutter.data.polygons.foreach_set("material_index", [PAINT_NAMES.index("rubber")] * len(cutter.data.polygons))
                body = cut(body, [cutter])
                bpy.data.objects.remove(cutter)
        parts = [body]
        # The glasshouse is dark glass; roof and pillars lie over it in the car's paint.
        rear, front = form.shape["roof"][0][0], form.shape["roof"][-1][0]
        parts.append(loft([form.cabin_ring(x) for x in np.linspace(rear, front, 26)], "glass"))
        roof = []
        for x in np.linspace(form.shape["rear"], form.shape["front"], 14):
            upper, lower = form.cabin(x, 0.022)[2:], form.cabin(x, -0.01)[2:]
            row = [(-y, z) for y, z in upper] + [(y, z) for y, z in reversed(upper[:-1])] + [(y, z - 0.02) for y, z in lower[:-1]] + [(-y, z - 0.02) for y, z in reversed(lower)]
            roof.append([Vector((x, y, z)) for y, z in row])
        parts.append(loft(roof, paint))
        for side in (-1, 1):
            rail = [Vector((x, side * form.cabin(x, 0.006)[2][0], form.cabin(x, 0.006)[2][1])) for x in np.linspace(rear + 0.05, front - 0.05, 20)]
            parts.append(tube(rail, 0.034, paint, 6))
            sill = [Vector((x, side * form.cabin(x, 0.01)[0][0], form.cabin(x)[0][1] + 0.075)) for x in np.linspace(rear + 0.12, front - 0.1, 14)]
            parts.append(tube(sill, 0.016, "steel", 5))
            for x in (-0.42, form.shape["rear"] + 0.22):
                foot, middle, head = (Vector((x + lean, side * form.cabin(x, 0.004)[i][0], form.cabin(x, 0.004)[i][1])) for i, lean in ((0, 0.04), (1, 0.02), (2, 0)))
                parts.append(tube([foot, middle, head], 0.03, "dark" if x == -0.42 else paint, 5))
            # Seams of the doors, handles, mirror, and a line of light along the sill.
            mirror = Matrix.Diagonal((1, -side, 1, 1))
            for x, lean in ((0.82, -0.02), (-0.42, 0.0), (-1.02 if style == "sedan" else -0.98, 0.1)):
                line = [mirror @ form.side(x + lean * t * 2, 0.3 + 0.58 * t if x > -1 else 0.62 + 0.27 * t, 0.001) for t in np.linspace(0, 1, 7)]
                parts.append(tube(line, 0.009, "rubber", 4))
            for x in (-0.24, -0.9):
                parts.append(block(mirror @ form.side(x, 0.76, 0.012), (0.17, 0.03, 0.028), "steel", loose=True))
            parts.append(tube([mirror @ form.side(x, 0.31, 0.004) for x in np.linspace(-0.85, 0.85, 8)], 0.014, "glow_cyan" if seed % 2 else "steel", 5))
            glass_foot = Vector((0.72, side * 0.84, 1.0))
            parts.append(tube([glass_foot - Vector((0, side * 0.12, 0.02)), glass_foot + Vector((0, side * 0.06, 0.03))], 0.02, "dark", 5))
            shape = plate(outline(0.13, 0.2, 3, 12), 0, 0.12, paint, outline(0.1, 0.18, 3, 12))
            shape.loose = True
            parts.append(shape.moved(Matrix.Translation(glass_foot + Vector((0.02, side * 0.12, -0.02)))))
            # Lamps follow the rounded corners.
            lamp_z = form._soft(form.shape["belt"], form.high - 0.2) - 0.1
            lamp = [mirror @ form.side(x, lamp_z, 0.004) for x in np.linspace(form.high - 0.42, form.high - 0.02, 6)]
            parts.append(tube(lamp, 0.035, "trim", 6))
            parts.append(tube([p + Vector((0.012, side * 0.012, 0.0)) for p in lamp[1:]], 0.026, "glow_warm" if side == (1 if seed % 2 else -1) else "steel", 6))
            tail = [mirror @ form.side(x, 0.8, 0.004) for x in np.linspace(form.low + 0.32, form.low + 0.02, 5)]
            parts.append(tube(tail, 0.034, "glow_pink" if seed % 2 else "red", 6))
        parts.append(block((form.low + 0.005, 0, 0.8), (0.03, 1.2, 0.03), "red", loose=True))
        parts.append(block((form.low - 0.0, 0, 0.6), (0.03, 0.5, 0.12), "trim", loose=True))
        parts.append(block((form.low + 0.02, 0, 0.42), (0.06, 1.25, 0.1), "rubber", loose=True))
        parts.append(block((form.high - 0.01, 0, 0.46), (0.05, 1.15, 0.13), "rubber", loose=True))
        parts.append(block((form.high + 0.016, 0, 0.47), (0.02, 1.0, 0.018), "steel", loose=True))
        for side in (-1, 1):
            parts.append(tube([(1.0, side * 0.12, form._soft(form.shape["belt"], 1.0) + 0.045), (0.92, side * 0.62, form._soft(form.shape["belt"], 1.0) + 0.05)], 0.011, "rubber", 4))
        # Metal folds in: points near the crash move inwards, in ridges.
        at, radius, depth = Vector(crash[:3]), crash[3], crash[4]
        inwards = (Vector((0, 0, 0.6)) - at).normalized()
        for part in parts:
            for point in part.points:
                near = max(1 - (point - at).length / radius, 0)
                if near > 0:
                    fold = 0.75 + 0.5 * noise.noise(point * 4.5) + 0.25 * noise.noise(point * 11)
                    point += inwards * depth * near ** 0.8 * fold
        for index, (axle, side) in enumerate((a, s) for a in form.AXLES for s in (-1, 1)):
            if index == missing:
                parts.append(tube([(axle, side * 0.5, 0.33), (axle, side * 0.74, 0.33)], 0.13, "steel", 12))
                continue
            steer = Matrix.Rotation(0.3 if axle > 0 and seed % 2 else 0, 4, "Z")
            turn = Matrix.Translation((axle, side * 0.79, 0.34)) @ steer @ Matrix.Rotation(0 if side < 0 else math.pi, 4, "Z")
            parts += [part.moved(turn) for part in wheel(rng, rng.random() < 0.6)]
        if missing is not None:
            axle, side = form.AXLES[missing // 2], (-1, 1)[missing % 2]
            lean = Matrix.Rotation(math.copysign(0.085, side), 4, "X") @ Matrix.Rotation(math.copysign(0.045, axle), 4, "Y")
            parts = [part.moved(Matrix.Translation((0, 0, -0.03)) @ lean) for part in parts]
            # The wheel lies beside the car.
            turn = Matrix.Translation((axle + 0.3, side * 1.7, 0.13)) @ Matrix.Rotation(-math.pi / 2, 4, "X")
            parts += [part.moved(turn) for part in wheel(rng, False)]
        for _ in range(7):
            size = rng.uniform(0.05, 0.14)
            parts.append(chunk(rng, (at.x + rng.uniform(-0.3, 0.7), at.y + rng.uniform(-0.6, 0.6), 0.03), (size * 1.6, size, 0.03), rng.choice((paint, "glass", "rubber"))))
        return parts
    build.smooth = True
    return build


def barrier():
    """A road barrier with slanted stripes and a line of light."""
    parts = [prism([(-0.36, 0), (0.36, 0), (0.3, 0.2), (0.16, 0.32), (0.12, 0.98), (0.04, 1.06), (-0.04, 1.06), (-0.12, 0.98), (-0.16, 0.32), (-0.3, 0.2)], -1.0, 1.0, "white", "x")]
    parts.append(block((0, 0, 1.05), (1.7, 0.07, 0.06), "glow_lime", loose=True))
    for index in range(5):
        for side in (-1, 1):
            parts.append(block((-0.8 + index * 0.4, side * 0.14, 0.66), (0.15, 0.05, 0.46), "dark" if index % 2 else "lime", Matrix.Rotation(0.6, 3, "Y"), loose=True))
    return parts


def cone():
    """A warning light on a low foot."""
    foot = plate(outline(0.5, 0.5, 3, 12), 0, 0.12, "dark", outline(0.36, 0.36, 3, 12))
    foot.loose = True
    return [foot, tube([(0, 0, 0.1), (0, 0, 0.62)], 0.11, "coral", 8, end_radius=0.06), tube([(0, 0, 0.36), (0, 0, 0.46)], 0.1, "glow_warm", 8)]


def road_sign():
    """A sheet of light on a leaning post."""
    parts = [
        tube([(0.85, 0, -0.3), (0.85, 0, 3.1)], 0.07, "white", 6), block((0, 0, 2.62), (1.9, 0.07, 0.8), "dark", loose=True),
        block((0, -0.05, 2.98), (1.8, 0.05, 0.05), "glow_lime", loose=True), block((0, -0.05, 2.26), (1.8, 0.05, 0.05), "glow_lime", loose=True),
        lettering("SECTOR 07", 0.24, "glow_lime", 0.02).moved(Matrix.Translation((0, -0.06, 2.62))),
    ]
    return [part.moved(Matrix.Rotation(0.12, 4, "X")) for part in parts]


def billboard():
    """A large screen that has slipped to one side."""
    parts = []
    for x in (-2.6, 2.6):
        parts.append(tube([(x, 0.4, -0.5), (x, 0.4, 3.0), (x * 0.9, 0, 5.4)], 0.16, "white", 8))
    tilt = Matrix.Translation((0, 0, 4.8)) @ Matrix.Rotation(0.09, 4, "Y")
    face = [block((0, -0.2, 0), (7.6, 0.22, 3.3), "dark"), block((0, -0.32, 0), (7.2, 0.05, 2.9), "screen"),
            block((0, -0.33, 1.56), (7.3, 0.06, 0.07), "glow_pink"), block((0, -0.33, -1.56), (7.3, 0.06, 0.07), "glow_pink")]
    for index in range(4):
        face.append(block((-3.0 + index * 0.5, -0.36, 0), (0.2, 0.04, 2.7), "glow_pink", Matrix.Rotation(0.3, 3, "Y")))
    face.append(lettering("STAY", 1.0, "glow_cyan", 0.03).moved(Matrix.Translation((1.0, -0.36, 0.6))))
    face.append(lettering("BRIGHT", 0.85, "glow_cyan", 0.03).moved(Matrix.Translation((1.0, -0.36, -0.62))))
    parts += [part.moved(tilt) for part in face]
    blob = Blob((3.8, -0.3, 5.9), 1.3, 14)
    parts = break_parts(parts, [blob])
    bpy.data.objects.remove(blob.obj)
    return parts


def bench():
    seat = prism([(-0.95, 0.32), (0.95, 0.32), (1.1, 0.5), (-1.1, 0.5)], -0.27, 0.27, "white")
    seat.loose = True
    return [seat, block((-0.6, 0, 0.17), (0.12, 0.4, 0.34), "dark", loose=True), block((0.6, 0, 0.17), (0.12, 0.4, 0.34), "dark", loose=True),
            block((0, -0.28, 0.42), (1.9, 0.03, 0.05), "glow_cyan", loose=True)]


def rubble_heap(seed, radius, height, pieces, paints):
    def build():
        rng = random.Random(seed)
        parts = rubble(rng, (0, 0, 0), radius, height, paints, pieces)
        for _ in range(int(radius * 2)):
            angle, out = rng.uniform(0, math.tau), rng.uniform(0.1, 0.7) * radius
            at = Vector((math.cos(angle) * out, math.sin(angle) * out, height * 0.5))
            lean = Vector((rng.uniform(-0.6, 0.6), rng.uniform(-0.6, 0.6), 1)).normalized()
            parts.append(tube([at, at + lean * rng.uniform(0.5, 1.5)], 0.05, rng.choice(("dark", "steel", "dark")), 5))
        return parts
    return build


def lone_chunk(seed, size, paint):
    """One lump that a weapon can shatter."""
    def build():
        rng = random.Random(seed)
        parts = [chunk(rng, (0, 0, size[2] * 0.3), size, paint)]
        parts.append(chunk(rng, (size[0] * 0.45, -size[1] * 0.3, size[2] * 0.12), tuple(s * 0.4 for s in size), "broken"))
        for index in range(3):
            y = (index - 1) * size[1] * 0.2
            parts.append(tube([(-size[0] * 0.2, y, size[2] * 0.4), (-size[0] * 0.62, y * 1.2, size[2] * 0.5), (-size[0] * 0.85, y * 1.6, size[2] * rng.uniform(0.4, 0.8))], 0.03, "rubber", 4))
        return parts
    return build


def broken_wall(seed, length, height, paint, glow):
    """A stretch of a boundary wall with a line of light."""
    def build():
        rng = random.Random(seed)
        parts = [prism([(-0.3, -0.4), (0.3, -0.4), (0.16, height), (-0.16, height)], -length / 2, length / 2, paint, "x"),
                 box((-length / 2, -0.24, height), (length / 2, 0.24, height + 0.14), "trim"), box((-length / 2, -0.26, height + 0.04), (length / 2, 0.26, height + 0.09), glow)]
        blobs = [Blob((length * 0.42, 0, height), height * 0.62, seed), Blob((-length * 0.2, 0, height * 1.05), height * 0.35, seed + 5)]
        parts = break_parts(parts, blobs)
        for blob in blobs:
            bpy.data.objects.remove(blob.obj)
        return parts + rubble(rng, (length * 0.36, -0.5, 0), height * 0.55, height * 0.18, [paint], 9)
    return build


# --- Output -----------------------------------------------------------------


def assemble(name, parts, cell=1.6, rays=20, smooth=False):
    """Joins the parts, paints soft occlusion on them, and returns an object."""
    bm = bmesh.new()
    for part in parts:
        vertices = [bm.verts.new(p) for p in part.points]
        for face, paint in zip(part.faces, part.paints):
            if len(set(face)) < 3:
                continue
            try:
                made = bm.faces.new([vertices[i] for i in face])
                made.material_index = paint
            except ValueError:
                pass
    # Faces this far down are never seen.
    buried = [f for f in bm.faces if max(v.co.z for v in f.verts) < -0.4]
    bmesh.ops.delete(bm, geom=buried, context="FACES")
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    bmesh.ops.join_triangles(
        bm, faces=[f for f in bm.faces if len(f.verts) == 3], cmp_materials=True, angle_face_threshold=0.01, angle_shape_threshold=3.1
    )
    # Large faces are divided, so that shade can change across them.
    low, high = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for vertex in bm.verts:
        for axis in range(3):
            low[axis], high[axis] = min(low[axis], vertex.co[axis]), max(high[axis], vertex.co[axis])
    for axis in range(3):
        normal = Vector((axis == 0, axis == 1, axis == 2))
        for index in range(1, int((high[axis] - low[axis]) / cell) + 1):
            place = low + normal * index * cell
            large = [f for f in bm.faces if f.calc_area() > 0.8 and any(e.calc_length() > cell for e in f.edges)]
            geometry = list({e for f in large for e in f.edges}) + large
            bmesh.ops.bisect_plane(bm, geom=geometry, plane_co=place, plane_no=normal)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.calc_area() < 1e-6], context="FACES")
    bm.normal_update()

    tree = BVHTree.FromBMesh(bm)
    broken = PAINT_NAMES.index("broken")
    breaks = [f.calc_center_median() for f in bm.faces if f.material_index == broken]
    near_break = KDTree(len(breaks))
    for index, point in enumerate(breaks):
        near_break.insert(point, index)
    near_break.balance()
    paint_values = [(tuple(int(PAINTS[n][0][i:i + 2], 16) / 255 for i in (0, 2, 4)), KINDS[PAINTS[n][1]]) for n in PAINT_NAMES]
    colors, uvs, shades = [], [], []
    seen = {}
    reach = 2.6
    for face in bm.faces:
        color, kind = paint_values[face.material_index]
        frame = face.normal.to_track_quat("Z", "Y").to_matrix()
        # Broken faces and rubble differ a little, like separate brush strokes.
        tone = 0.13 * noise.noise(face.normal * 2.3 + Vector((face.material_index, 0, 0))) if face.material_index == broken else 0.0
        key_normal = tuple(round(c, 1) for c in face.normal)
        middle = face.calc_center_median()
        for loop in face.loops:
            point = loop.vert.co
            key = (tuple(round(c, 2) for c in point), key_normal)
            if key not in seen:
                start = point.lerp(middle, 0.06) + face.normal * 0.03
                light = 0.0
                for ray in range(rays):
                    rise = math.sqrt((ray + 0.5) / rays)
                    flat = math.sqrt(1 - rise * rise)
                    around = ray * GOLDEN_ANGLE
                    direction = frame @ Vector((math.cos(around) * flat, math.sin(around) * flat, rise))
                    if direction.z < 0 and start.z < -direction.z * reach * 0.6:
                        continue
                    hit = tree.ray_cast(start, direction, reach)[3]
                    light += 1.0 if hit is None else 0.6 * hit / reach
                gap = near_break.find(point)[2] if breaks else None
                seen[key] = (light / rays, max(1 - gap / 1.9, 0) if gap is not None else 0.0)
            light, damage = seen[key]
            colors.append((*color, 1.0))
            uvs.append((kind, 1.0 - damage))
            shades.append((min(max(0.1 + 0.8 * light + tone + 0.06 * face.normal.z, 0), 1), 0.0))

    mesh = bpy.data.meshes.new(name)
    for face in bm.faces:
        face.material_index = 0
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.clear()
    mesh.materials.append(bpy.data.materials.get("Ruin") or bpy.data.materials.new("Ruin"))
    mesh.uv_layers.new(name="UVMap").data.foreach_set("uv", np.array(uvs, dtype=np.float32).ravel())
    mesh.uv_layers.new(name="Shade").data.foreach_set("uv", np.array(shades, dtype=np.float32).ravel())
    layer = mesh.color_attributes.new("Paint", "FLOAT_COLOR", "CORNER")
    layer.data.foreach_set("color", np.array(colors, dtype=np.float32).ravel())
    mesh.color_attributes.active_color = layer
    mesh.polygons.foreach_set("use_smooth", [smooth] * len(mesh.polygons))
    if smooth:
        mesh.set_sharp_from_angle(angle=math.radians(34))
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


MODELS_TO_BUILD = {
    # The half-ruined city.
    "pod_white": standing(0.5, Building, 1, 10, 9, 1, "white", power=2.6, bulge=0.08, crown="dome", accent="coral", glow="glow_warm"),
    "pod_teal": standing(0.7, Building, 2, 9.5, 9.5, 2, "teal", power=2.4, bulge=0.12, crown="dome", accent="trim", glow="glow_cyan"),
    "pod_rose": standing(0.4, Building, 3, 12, 8.5, 2, "rose", power=3.2, taper=0.12, crown="pad", accent="lilac", glow="glow_pink"),
    "shop_noodles": standing(0.5, Building, 4, 11, 10, 2, "coral", power=5, shop="NOODLES", glow="glow_warm", accent="trim"),
    "shop_radio": standing(0.75, Building, 5, 12, 10, 3, "white", power=4, taper=-0.1, shop="RADIO 88", glow="glow_lime", accent="teal"),
    "shop_arcade": standing(0.45, Building, 6, 13, 11, 2, "lilac", power=5, shop="ARCADE", glow="glow_pink", accent="mustard", crown="dome"),
    "capsules_white": standing(0.55, Capsules, 7, 3, 4, "white", accent="coral", glow="glow_warm"),
    "capsules_sky": standing(0.8, Capsules, 8, 3, 6, "sky", accent="mustard", glow="glow_cyan"),
    "tower_twist": standing(0.6, Building, 9, 13, 13, 7, "white", power=3, taper=0.25, twist=7, fins=7, crown="spire", accent="teal", glow="glow_cyan", lights=2),
    "tower_lilac": standing(0.8, Building, 10, 13, 11, 6, "lilac", power=3.4, bulge=0.1, taper=0.15, fins=4, crown="spire", accent="mustard", glow="glow_pink", shop="CINEMA"),
    # The destroyed city.
    "wreck_pod_a": collapsed(0.6, 6.0, 0.8, 3, Building, 11, 11, 10, 2, "white", power=2.6, bulge=0.08, accent="coral", glow="glow_warm"),
    "wreck_pod_b": collapsed(0.4, 5.2, 2.5, 3, Building, 12, 12, 9, 2, "teal", power=3, accent="trim"),
    "wreck_shop": collapsed(2.0, 7.4, 4.0, 3, Building, 13, 12, 10, 2, "coral", power=5, shop="BAKERY", glow="glow_warm", accent="trim"),
    "wreck_tower_a": collapsed(2.0, 16.0, 0.6, 4, Building, 14, 13, 13, 5, "lilac", power=3, taper=0.12, twist=6, fins=7, accent="mustard", glow="glow_pink", lights=2),
    "wreck_tower_b": collapsed(3.4, 21.0, 3.7, 4, Building, 15, 14, 12, 6, "white", power=4, taper=0.15, fins=4, accent="teal", lights=2),
    "wreck_capsules": collapsed(1.2, 14.0, 5.4, 5, Capsules, 16, 3, 5, "white", accent="mustard"),
    "leaning_tower": leaning_tower,
    "beacon": beacon,
    "maglev": maglev(False),
    "maglev_broken": maglev(True),
    "tram": tram,
    "street_a": street(41, 0),
    "street_b": street(42, 2),
    "street_c": street(43, 5),
    "street_end": street_end,
    "lot_a": lot(44, 3),
    "lot_b": lot(45, 6),
    "crossing": crossing,
    "plaza": plaza,
    "lamp": street_lamp(False),
    "lamp_bent": street_lamp(True),
    "relay_pylon": relay_pylon,
    "kiosk": kiosk,
    "car_red": car("sedan", "red", 51, (2.2, -0.75, 0.65, 1.0, 0.42)),
    "car_blue": car("sedan", "blue", 52, (0.1, 0.95, 0.75, 0.85, 0.26), 0),
    "car_yellow": car("hatch", "yellow", 53, (-1.9, 0.6, 0.9, 0.9, 0.34)),
    "barrier": barrier,
    "cone": cone,
    "road_sign": road_sign,
    "billboard": billboard,
    "bench": bench,
    "wall_white": broken_wall(61, 5.0, 2.0, "white", "glow_cyan"),
    "wall_teal": broken_wall(62, 6.0, 2.6, "teal", "glow_warm"),
    "heap_small": rubble_heap(71, 2.0, 0.7, 20, ["slab", "white"]),
    "heap_large": rubble_heap(72, 4.6, 2.0, 52, ["slab", "white", "hull", "teal"]),
    "chunk_a": lone_chunk(81, (1.3, 1.0, 0.8), "slab"),
    "chunk_b": lone_chunk(82, (0.9, 0.8, 0.7), "white"),
    "chunk_c": lone_chunk(83, (1.8, 1.4, 0.45), "slab"),
}


def main():
    wanted = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else list(MODELS_TO_BUILD)
    MODELS.mkdir(parents=True, exist_ok=True)
    for name in wanted:
        for obj in list(bpy.data.objects):
            bpy.data.objects.remove(obj)
        build = MODELS_TO_BUILD[name]
        obj = assemble(name, build(), smooth=getattr(build, "smooth", False))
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
