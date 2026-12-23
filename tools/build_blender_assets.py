"""Models the project's own trees, rocks, cactus, and bridge in Blender, and paints their textures.

Run: blender --background --factory-startup --python tools/build_blender_assets.py
Then import the project and run tools/build_vegetation_assets.gd, which adds the materials.

Meshes carry a painted shade (0 dark to 1 light) in the X of their second UV channel.
Rocks also carry their worn edges (0 to 1) in its Y, as Godot reads it.
"""

import math
import random
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

ROOT = Path(__file__).resolve().parents[1]
MODELS = ROOT / "assets" / "models"
TEXTURES = MODELS / "textures"
GOLDEN_ANGLE = 2.39996323
UP = Vector((0, 0, 1))
PALM_HEIGHT = 7.5
BRIDGE_HALF_LENGTH = 11.0
BRIDGE_HALF_WIDTH = 1.7


# --- Mesh helpers -----------------------------------------------------------


class Shape:
    """Collects faces with their own vertices, normals, UVs, shade, and material."""

    def __init__(self):
        self.points, self.normals, self.uvs, self.shades, self.edges = [], [], [], [], []
        self.faces, self.materials = [], []

    def vertex(self, point, normal, uv, shade=1.0, edge=0.0):
        self.points.append(tuple(point))
        self.normals.append(tuple(Vector(normal).normalized()))
        self.uvs.append(tuple(uv))
        self.shades.append(min(max(shade, 0.0), 1.0))
        self.edges.append(min(max(edge, 0.0), 1.0))
        return len(self.points) - 1

    def face(self, indices, material=0):
        self.faces.append(indices)
        self.materials.append(material)

    def build(self, name, material_names):
        mesh = bpy.data.meshes.new(name)
        for material_name in material_names:
            material = bpy.data.materials.get(material_name) or bpy.data.materials.new(material_name)
            mesh.materials.append(material)
        mesh.from_pydata(self.points, [], self.faces)
        mesh.polygons.foreach_set("material_index", self.materials)
        mesh.polygons.foreach_set("use_smooth", [True] * len(self.faces))
        loops = np.empty(len(mesh.loops), dtype=np.int32)
        mesh.loops.foreach_get("vertex_index", loops)
        uvs = np.array(self.uvs, dtype=np.float32)[loops]
        mesh.uv_layers.new(name="UVMap").data.foreach_set("uv", uvs.ravel())
        shade = np.zeros((len(loops), 2), dtype=np.float32)
        shade[:, 0] = np.array(self.shades, dtype=np.float32)[loops]
        # The glTF exporter flips V.
        shade[:, 1] = 1.0 - np.array(self.edges, dtype=np.float32)[loops]
        mesh.uv_layers.new(name="Shade").data.foreach_set("uv", shade.ravel())
        mesh.normals_split_custom_set_from_vertices(self.normals)
        mesh.update()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


def frame_for(direction):
    """Two axes across a direction; u, v, direction are right-handed."""
    direction = direction.normalized()
    reference = Vector((1, 0, 0)) if abs(direction.x) < 0.9 else Vector((0, 1, 0))
    u = (reference - direction * reference.dot(direction)).normalized()
    return u, direction.cross(u)


def add_tube(shape, points, radii, sides, material=0, shades=(0.6, 1.0), flare=0.0, ribs=0.0):
    """A smooth tube; flare spreads root lobes at its foot, ribs groove its sides."""
    rows, travelled = [], 0.0
    around = max(round(radii[0] * math.tau / 0.8), 1)
    for ring, point in enumerate(points):
        ahead = points[min(ring + 1, len(points) - 1)]
        behind = points[max(ring - 1, 0)]
        u, v = frame_for(ahead - behind)
        if ring:
            travelled += (point - points[ring - 1]).length
        t = ring / (len(points) - 1)
        row = []
        for side in range(sides + 1):
            angle = math.tau * side / sides
            out = u * math.cos(angle) + v * math.sin(angle)
            radius = radii[ring] * (1 + flare * max(1 - t * 5, 0) ** 2 * (1 + 0.6 * math.cos(angle * 5)))
            radius *= 1 - ribs * (side % 2)
            shade = shades[0] + (shades[1] - shades[0]) * t - (0.35 if ribs and side % 2 else 0)
            row.append(shape.vertex(point + out * radius, out, (side / sides * around, travelled / 1.4), shade))
        rows.append(row)
    for low, high in zip(rows, rows[1:]):
        for side in range(sides):
            shape.face((low[side], low[side + 1], high[side + 1], high[side]), material)


def curve(start, end, sag, steps):
    """A path that leaves start steeply and bends towards end."""
    middle = start.lerp(end, 0.5) + sag
    return [
        start.lerp(middle, t).lerp(middle.lerp(end, t), t) for t in (i / steps for i in range(steps + 1))
    ]


# --- Trees ------------------------------------------------------------------

# Name -> trunk height, trunk radius, and crown puffs as x, y, z, radius.
BROADLEAF_TREES = {
    "tree_broadleaf_a": (5.0, 0.32, [
        (0.0, 0.0, 6.6, 2.5), (2.0, 0.5, 5.7, 1.75), (-1.0, 1.9, 5.9, 1.8), (-1.9, -0.7, 5.5, 1.7),
        (0.6, -2.0, 5.8, 1.8), (0.4, 0.3, 8.5, 1.7),
    ]),
    "tree_broadleaf_b": (4.2, 0.24, [
        (0.0, 0.0, 5.3, 1.9), (1.3, 0.4, 4.6, 1.3), (-1.1, 0.9, 4.9, 1.35), (-0.4, -1.4, 4.7, 1.35),
        (0.1, 0.1, 6.9, 1.35),
    ]),
    # Separate leaf pads at different heights.
    "tree_broadleaf_c": (7.4, 0.38, [
        (0.2, 0.0, 9.6, 2.3), (2.5, 0.8, 7.7, 1.8), (-2.4, 0.6, 7.0, 1.8), (-0.4, -2.3, 7.9, 1.75),
        (0.6, 2.2, 8.6, 1.6), (-0.4, 0.2, 11.4, 1.5),
    ]),
}
# Leaf cards on a puff of 2 m radius, card size, trunk sides, core subdivisions.
BROADLEAF_LODS = [(78, 1.0, 10, 2), (34, 1.4, 6, 2), (12, 2.0, 5, 1), (0, 0.0, 3, 1)]
PUFF_SQUASH = 0.82


def add_leaf_card(shape, center, facing, up_hint, size, normal, shade):
    """One card on the leaf cluster half of the foliage atlas, slightly cupped."""
    facing = facing.normalized()
    side = facing.cross(up_hint)
    side = side.normalized() if side.length > 0.01 else frame_for(facing)[0]
    up = side.cross(facing)
    corners = [
        shape.vertex(
            center + (side * x + up * y) * size * 0.5, normal, (0.25 + x * 0.24, 0.5 + y * 0.48), shade
        )
        for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))
    ]
    middle = shape.vertex(center + facing * size * 0.14, normal, (0.25, 0.5), shade)
    for index in range(4):
        shape.face((corners[index], corners[(index + 1) % 4], middle), 1)


def add_core(shape, center, radius, squash, subdivisions, crown_center, rng, shade):
    """An opaque leafy ball that fills a puff, so no sky shows through it."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdivisions, radius=1.0)
    for face in bm.faces:
        u, v = rng.uniform(0.53, 0.77), rng.uniform(0.03, 0.57)
        uvs = ((u, v), (u + 0.2, v), (u + 0.1, v + 0.38))
        indices = []
        for vert, uv in zip(face.verts, uvs):
            n = vert.co.normalized()
            point = center + Vector((n.x, n.y, n.z * squash)) * radius
            normal = n * 0.75 + (point - crown_center).normalized() * 0.25
            indices.append(shape.vertex(point, normal, uv, shade + 0.25 * n.z))
        shape.face(tuple(indices), 1)
    bm.free()


def build_broadleaf(seed, height, radius, puffs, lod):
    cards, card_size, sides, core = lod
    rng = random.Random(seed)
    shape = Shape()
    centers = [Vector(puff[:3]) for puff in puffs]
    crown = sum(centers, Vector()) / len(centers)
    lowest = min(c.z - p[3] for c, p in zip(centers, puffs))
    highest = max(c.z + p[3] for c, p in zip(centers, puffs))

    steps = 8 if sides > 6 else 4
    lean = Vector((rng.uniform(-0.3, 0.3), rng.uniform(-0.3, 0.3), 0))
    trunk = curve(Vector((0, 0, -0.4)), Vector((centers[0].x, centers[0].y, height * 1.1)), lean, steps)
    add_tube(shape, trunk, [radius * (1 - 0.6 * i / steps) for i in range(steps + 1)], sides, flare=0.5)
    if sides > 4:
        for center in centers[1:]:
            start = trunk[-1].lerp(trunk[steps // 2], rng.uniform(0.2, 0.9))
            branch = curve(start, center, Vector((0, 0, -0.4)), 4)
            add_tube(shape, branch, [radius * k for k in (0.42, 0.34, 0.26, 0.2, 0.12)], max(sides - 4, 3))

    for center, puff in zip(centers, puffs):
        puff_radius = puff[3]
        height_share = (center.z - lowest) / (highest - lowest)
        full = 1.0 if cards == 0 else 0.86
        add_core(shape, center, puff_radius * full, PUFF_SQUASH, core, crown, rng, 0.2 + 0.3 * height_share)
        count = round(cards * (puff_radius / 2.0) ** 2)
        for index in range(count):
            z = 1 - 2 * (index + 0.5) / count
            angle = index * GOLDEN_ANGLE
            flat = math.sqrt(1 - z * z)
            n = Vector((math.cos(angle) * flat, math.sin(angle) * flat, z))
            point = center + Vector((n.x, n.y, n.z * PUFF_SQUASH)) * puff_radius * rng.uniform(0.9, 1.02)
            # Cards buried inside a neighbouring puff would only cost fill rate.
            if any(
                (point - other).length < other_puff[3] * 0.78
                for other, other_puff in zip(centers, puffs) if other is not center
            ):
                continue
            wobble = Vector([rng.uniform(-1, 1) for _ in range(3)])
            shade = 0.42 + 0.3 * (n.z * 0.5 + 0.5) + 0.28 * height_share + rng.uniform(-0.11, 0.11)
            normal = n * 0.75 + (point - crown).normalized() * 0.25
            add_leaf_card(
                shape, point, n + wobble * 0.75, UP + wobble * 0.35,
                card_size * rng.uniform(0.85, 1.15), normal, shade
            )
    return shape


CONIFERS = {"tree_conifer_a": (15.0, 0.27), "tree_conifer_b": (11.0, 0.21)}
# Tiers, boughs on the lowest tier, segments along a bough, trunk sides.
CONIFER_LODS = [(13, 11, 3, 8), (10, 9, 2, 6), (7, 7, 1, 4), (5, 5, 1, 3)]


def build_conifer(seed, height, radius, lod):
    tiers, boughs, segments, sides = lod
    rng = random.Random(seed)
    shape = Shape()
    trunk = [Vector((0, 0, -0.4)), Vector((0, 0, height * 0.12)), Vector((0, 0, height * 0.5)), Vector((0, 0, height * 0.96))]
    add_tube(shape, trunk, [radius * 1.15, radius, radius * 0.6, 0.03], sides, flare=0.4)
    spin = rng.uniform(0, math.tau)
    for tier in range(tiers):
        t = tier / (tiers - 1)
        reach = height * 0.24 * (1 - t) ** 0.85 + 0.2
        base = height * (0.18 + 0.78 * t ** 0.92)
        count = max(round(boughs * (1 - 0.55 * t)), 4)
        spin += 0.7
        width = math.tau * reach / count * 1.05 + 0.35
        drop = reach * (0.42 - 0.12 * t)
        for index in range(count):
            angle = spin + math.tau * (index + rng.uniform(-0.12, 0.12)) / count
            out = Vector((math.cos(angle), math.sin(angle), 0))
            side = Vector((-out.y, out.x, 0))
            length = reach * rng.uniform(0.9, 1.08)
            lift = rng.uniform(-0.04, 0.04) * height / tiers
            rows = []
            for segment in range(segments + 1):
                s = segment / segments
                # A bough arches down and lifts at its tip, with drooping edges.
                spine = out * length * s + UP * (base + lift + height / tiers * 0.55 - drop * s ** 1.4)
                if segment == segments and segments > 1:
                    spine += UP * drop * 0.12
                half = width * 0.5
                row = []
                for across in (-1, 0, 1):
                    point = spine + side * across * half * (0.25 + 0.75 * s) - UP * abs(across) * half * 0.42
                    normal = out * 0.75 + UP * 0.7 + side * across * 0.45
                    shade = 0.3 + 0.45 * s + 0.25 * t - 0.12 * abs(across)
                    row.append(shape.vertex(point, normal, (0.25 + across * 0.235, 0.02 + 0.96 * s), shade))
                rows.append(row)
            for low, high in zip(rows, rows[1:]):
                for column in (0, 1):
                    shape.face((low[column], high[column], high[column + 1], low[column + 1]), 1)
    # A dark leafy cone closes the gaps between the boughs.
    core_sides = 7 if sides > 4 else 5
    top = shape.vertex((0, 0, height * 1.0), UP, (0.75, 0.95), 0.6)
    ring = []
    for index in range(core_sides + 1):
        angle = math.tau * index / core_sides
        out = Vector((math.cos(angle), math.sin(angle), 0))
        reach = height * 0.075
        ring.append(shape.vertex(out * reach + UP * height * 0.24, out + UP * 0.4, (0.54 + 0.42 * index / core_sides, 0.05), 0.12))
    for index in range(core_sides):
        shape.face((ring[index], ring[index + 1], top), 1)
    return shape


def palm_axis(t):
    """The trunk leans, then straightens towards the light."""
    return Vector((1.5 * t * t * (1.6 - 0.6 * t), 0.0, PALM_HEIGHT * t))


def build_palm(sides, rings, fronds, leaflets):
    rng = random.Random(77)
    shape = Shape()
    path = [palm_axis(i / rings) - UP * 0.4 * (1 - i / rings) for i in range(rings + 1)]
    radii = [0.17 + 0.16 * (1 - i / rings) ** 3 + (0.03 if i % 2 else 0) for i in range(rings + 1)]
    add_tube(shape, path, radii, sides)
    top = palm_axis(1.0)
    for index in range(fronds):
        angle = index * GOLDEN_ANGLE + rng.uniform(-0.15, 0.15)
        rise = 0.15 + 0.75 * ((index * 5) % fronds) / fronds
        length = rng.uniform(2.9, 3.6)
        forward = Vector((math.cos(angle), math.sin(angle), 0))
        side = Vector((-forward.y, forward.x, 0))

        def spine(t):
            return top + forward * length * t * (1 - 0.18 * t) + UP * length * (rise * t - 1.05 * t * t)

        for leaflet in range(leaflets):
            t0, t1 = leaflet / leaflets, (leaflet + 1) / leaflets
            middle = (t0 + t1) / 2
            reach = 0.9 * math.sin(math.pi * min(middle * 0.86 + 0.14, 1.0)) ** 0.7
            for sign in (-1, 1):
                tip = spine(min(middle + 0.13, 1.08)) + side * sign * reach - UP * reach * 0.4
                normal = UP + side * sign * 0.4 + forward * 0.2
                shape.face((
                    shape.vertex(spine(t0), normal, (0.75, 0.5), 0.45),
                    shape.vertex(spine(t1), normal, (0.75, 0.5), 0.45),
                    shape.vertex(tip, normal, (0.75, 0.5), 0.95),
                ), 1)
    return shape


def build_cactus(sides, steps):
    shape = Shape()

    def column(points, radius):
        points = list(points)
        radii = [radius] * len(points)
        # Round the tip.
        end, direction = points[-1], (points[-1] - points[-2]).normalized()
        for angle in (30, 60, 88):
            points.append(end + direction * radius * math.sin(math.radians(angle)))
            radii.append(radius * math.cos(math.radians(angle)))
        add_tube(shape, points, radii, sides, shades=(0.45, 1.0), ribs=0.16)

    column([Vector((0, 0, -0.3 + 3.5 * i / steps)) for i in range(steps + 1)], 0.34)
    for sign, height, reach, rise, radius in ((1, 1.25, 0.95, 1.5, 0.22), (-1, 1.8, 0.8, 1.0, 0.19)):
        start = Vector((0, 0, height))
        elbow = [
            Vector((sign * (0.25 + (reach - 0.25) * math.sin(a)), 0, height + 0.4 * (1 - math.cos(a))))
            for a in (math.pi / 2 * i / steps for i in range(steps + 1))
        ]
        column([start] + elbow + [Vector((sign * reach, 0, height + rise))], radius)
    return shape


# --- Rocks ------------------------------------------------------------------

# Name -> chunks as x, y, z, size x, size y, size z.
ROCKS = {
    "rock_boulder": [(0, 0, 0.45, 1.1, 0.95, 0.8), (0.75, 0.35, 0.2, 0.6, 0.55, 0.5)],
    "rock_slab": [(0, 0, 0.18, 1.5, 1.0, 0.38), (-0.35, 0.2, 0.48, 0.95, 0.7, 0.3)],
    "rock_spire": [(0, 0, 1.2, 0.75, 0.7, 1.9), (0.6, 0.2, 0.55, 0.55, 0.5, 1.0), (-0.45, -0.4, 0.35, 0.5, 0.5, 0.7)],
    "rock_outcrop": [
        (0, 0, 0.6, 1.2, 0.9, 1.0), (1.1, 0.3, 0.35, 0.8, 0.7, 0.7), (-0.95, -0.35, 0.4, 0.8, 0.75, 0.7),
        (0.35, -0.9, 0.2, 0.6, 0.5, 0.45),
    ],
    "rock_pebbles": [
        (0, 0, 0.12, 0.35, 0.3, 0.24), (0.6, 0.25, 0.08, 0.22, 0.24, 0.17), (-0.45, 0.4, 0.07, 0.2, 0.18, 0.15),
        (0.2, -0.55, 0.09, 0.26, 0.2, 0.18),
    ],
}


def cut_block(rng, center, size):
    """A block chiselled by random planes into a few broad faces."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=2.0)
    for index in range(13):
        # Most cuts are steep, so that the block keeps standing walls and a clear top.
        angle = index * GOLDEN_ANGLE + rng.uniform(-0.4, 0.4)
        rise = rng.choice([0.05, 0.25, 0.55, 0.9]) + rng.uniform(-0.1, 0.1)
        normal = Vector((math.cos(angle), math.sin(angle), rise)).normalized()
        reach = sum(abs(c) for c in normal) * rng.uniform(0.6, 0.76)
        cut = bmesh.ops.bisect_plane(
            bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=normal * reach, plane_no=normal,
            clear_outer=True,
        )
        rim = [e for e in cut["geom_cut"] if isinstance(e, bmesh.types.BMEdge)]
        if rim:
            bmesh.ops.contextual_create(bm, geom=rim)
    turn = Matrix.Rotation(rng.uniform(0, math.tau), 3, "Z") @ Matrix.Rotation(rng.uniform(-0.16, 0.16), 3, "X")
    for vertex in bm.verts:
        p = vertex.co
        vertex.co = Vector(center) + turn @ Vector((p.x * size[0], p.y * size[1], p.z * size[2]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new("Block")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("Block", mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def apply_modifier(obj, kind, **settings):
    modifier = obj.modifiers.new(kind, kind)
    for key, value in settings.items():
        setattr(modifier, key, value)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=modifier.name)


def build_rock(seed, chunks, triangles):
    """Large blocks, then small chips against them, fused into one worn body.

    The shade holds a ground-to-top gradient, occlusion, and a tone per face; the edge
    channel holds where corners are worn bright, in broken strokes rather than an outline.
    """
    rng = random.Random(seed)
    blocks = []
    for x, y, z, *size in chunks:
        blocks.append(cut_block(rng, (x, y, z), size))
        # Medium shapes: slabs that split off the block and lean on it.
        for index in range(2):
            angle = rng.uniform(0, math.tau)
            part = rng.uniform(0.4, 0.6)
            blocks.append(cut_block(rng, (
                x + math.cos(angle) * size[0] * 0.62, y + math.sin(angle) * size[1] * 0.62,
                z - size[2] * rng.uniform(0.1, 0.5),
            ), [size[0] * part, size[1] * part, size[2] * rng.uniform(0.45, 0.8)]))
    bpy.ops.object.select_all(action="DESELECT")
    for block in blocks:
        block.select_set(True)
    body = blocks[0]
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()
    reach = max(body.dimensions)
    apply_modifier(body, "REMESH", mode="VOXEL", voxel_size=reach / 75)
    apply_modifier(body, "SMOOTH", factor=0.5, iterations=3)
    # Small shapes: corners crumble a little, while faces stay almost flat.
    offset = Vector((seed * 7.3, 0, 0))
    for vertex in body.data.vertices:
        chip = noise.noise(vertex.co * 7.0 / reach + offset) * 0.6 + noise.noise(vertex.co * 19.0 / reach) * 0.4
        # Tilted beds of harder and softer stone step in and out.
        bed = vertex.co.dot(Vector((0.16, 0.1, 1.0))) / (reach * 0.13) + noise.noise(vertex.co * 2.0 / reach) * 0.5
        step = min((bed - math.floor(bed)) / 0.22, 1.0)
        ledge = (1 - step) * noise.cell(Vector((math.floor(bed) - 0.5, seed, 0.5))) + step * noise.cell(
            Vector((math.floor(bed) + 0.5, seed, 0.5)))
        side = Vector((vertex.normal.x, vertex.normal.y, 0))
        vertex.co += vertex.normal * chip * reach * 0.009 + side * ledge * reach * 0.022
    # Where a corner stands out from the stone around it, wind and water have worn it.
    surroundings = KDTree(len(body.data.vertices))
    for vertex in body.data.vertices:
        surroundings.insert(vertex.co, vertex.index)
    surroundings.balance()
    apply_modifier(body, "DECIMATE", ratio=min(triangles / (len(body.data.polygons) * 2), 1.0))
    mesh = body.data
    mesh.calc_loop_triangles()
    tree = BVHTree.FromPolygons([v.co for v in mesh.vertices], [t.vertices[:] for t in mesh.loop_triangles])

    # Wide area-weighted normals read as planes with soft corners.
    normals = [Vector() for _ in mesh.vertices]
    for triangle in mesh.loop_triangles:
        for index in triangle.vertices:
            normals[index] += triangle.normal * triangle.area
    normals = [n.normalized() for n in normals]

    bottom = min(v.co.z for v in mesh.vertices)
    top = max(v.co.z for v in mesh.vertices)
    shades, edges = [], []
    for vertex, normal in zip(mesh.vertices, normals):
        point = vertex.co
        open_rays = 0
        frame = normal.to_track_quat("Z", "Y").to_matrix()
        for ray in range(40):
            rise = math.sqrt((ray + 0.5) / 40)
            around = ray * GOLDEN_ANGLE
            flat = math.sqrt(1 - rise * rise)
            direction = frame @ Vector((math.cos(around) * flat, math.sin(around) * flat, rise))
            blocked = direction.z < 0 and point.z - bottom < -direction.z * reach * 0.3
            if not blocked and tree.ray_cast(point + normal * reach * 0.012, direction, reach * 0.4)[0] is None:
                open_rays += 1
        near = surroundings.find_range(point, reach * 0.055)
        middle = sum((found[0] for found in near), Vector()) / max(len(near), 1)
        bulge = normal.dot(point - middle) / (reach * 0.055) if near else 0.0
        height = (point.z - bottom) / (top - bottom)
        # Faces that look the same way share a tone, like separate brush strokes.
        facing = noise.noise(Vector((round(normal.x * 2.2), round(normal.y * 2.2), seed * 3.7 + round(normal.z * 2.0))) * 0.73)
        shade = -0.12 + 0.6 * (open_rays / 40) + 0.24 * height + 0.1 * normal.z + 0.34 * facing
        worn = max(bulge - 0.13, 0.0) * 4.5
        worn *= 0.6 + 0.9 * max(0.0, noise.noise(point * 5.5 / reach + offset) + 0.45)
        shades.append(shade)
        edges.append(worn * (0.55 + 0.45 * height))

    shape = Shape()
    for point, normal, shade, edge in zip((v.co for v in mesh.vertices), normals, shades, edges):
        shape.vertex(point, normal, (point.x, point.z), shade, edge)
    for triangle in mesh.loop_triangles:
        shape.face(tuple(triangle.vertices))
    bpy.data.objects.remove(body)
    return shape


# --- Bridge -----------------------------------------------------------------


def bridge_height(x):
    """Deck height: an arch whose ends run just below the ground."""
    return 1.55 * math.cos(math.pi * x / (2 * BRIDGE_HALF_LENGTH)) ** 1.3 - 0.25


def add_box(shape, rng, center, size, tilt=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    scale = Matrix.Diagonal((*size, 1))
    bmesh.ops.transform(bm, matrix=scale, verts=bm.verts)
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=min(size) * 0.18, segments=1, affect="EDGES", profile=0.5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    turn = Matrix.Rotation(-tilt, 3, "Y")
    tone = rng.uniform(0.6, 0.95)
    offset = rng.random()
    for face in bm.faces:
        indices = []
        for vert in face.verts:
            p = vert.co
            # The grain runs along the longest side.
            across, along = (p.x + p.z, p.y) if size[1] > size[0] else (p.y + p.z, p.x)
            uv = (across * 0.8 + offset, along * 0.5 + offset)
            indices.append(shape.vertex(center + turn @ p, turn @ face.normal, uv, tone))
        shape.face(tuple(indices))
    bm.free()


def build_bridge():
    rng = random.Random(5)
    shape = Shape()
    planks = 44
    step = 2 * BRIDGE_HALF_LENGTH / planks
    for index in range(planks):
        x = -BRIDGE_HALF_LENGTH + (index + 0.5) * step
        slope = math.atan2(bridge_height(x + 0.05) - bridge_height(x - 0.05), 0.1)
        width = 2 * BRIDGE_HALF_WIDTH + rng.uniform(-0.12, 0.12)
        add_box(shape, rng, Vector((x, 0, bridge_height(x))), (step * 0.94, width, 0.12), slope)
    segments = 12
    for side in (-1, 1):
        y = side * (BRIDGE_HALF_WIDTH - 0.12)
        points = [
            Vector((x, y, bridge_height(x)))
            for x in (-9.6 + 19.2 * i / segments for i in range(segments + 1))
        ]
        for index, point in enumerate(points):
            if index % 2 == 0:
                add_box(shape, rng, point + UP * 0.45, (0.2, 0.2, 1.3))
                add_box(shape, rng, point + UP * 1.16, (0.28, 0.28, 0.12))
            if index == 0:
                continue
            middle = (point + points[index - 1]) / 2
            offset = point - points[index - 1]
            tilt = math.atan2(offset.z, offset.x)
            for height, size in ((0.95, 0.13), (0.52, 0.09), (-0.2, 0.26)):
                add_box(shape, rng, middle + UP * height, (offset.length + 0.05, size, size), tilt)
    for x in (-4.6, 4.6):
        for side in (-1, 1):
            add_box(shape, rng, Vector((x, side * 1.45, bridge_height(x) - 1.9)), (0.34, 0.34, 3.6))
    return shape


# --- Textures ---------------------------------------------------------------


class Canvas:
    """A greyscale painting with alpha; the materials turn its tones into colour."""

    def __init__(self, width, height, tone=0.5, alpha=0.0):
        self.tone = np.full((height, width), tone, dtype=np.float32)
        self.alpha = np.full((height, width), alpha, dtype=np.float32)

    def leaf(self, x, y, angle, length, half_width, tone, bounds, power=0.8):
        """Paints a pointed leaf with a light midrib, clipped to x bounds; y points up."""
        reach = length + half_width + 2
        x0, x1 = max(int(x - reach), bounds[0]), min(int(x + reach) + 1, bounds[1])
        y0, y1 = max(int(y - reach), 0), min(int(y + reach) + 1, self.tone.shape[0])
        if x0 >= x1 or y0 >= y1:
            return
        gy, gx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        gx, gy = gx + 0.5 - x, gy + 0.5 - y
        along = (gx * math.cos(angle) + gy * math.sin(angle)) / length
        across = -gx * math.sin(angle) + gy * math.cos(angle)
        inside = np.clip(along, 0, 1)
        outline = np.sin(np.pi * inside**power) * half_width
        cover = np.clip(outline - np.abs(across) + 0.5, 0, 1) * ((along > 0) & (along < 1))
        shade = tone * (0.86 + 0.26 * inside) * np.where(across > 0, 1.07, 0.93)
        rib = np.clip(1.5 - np.abs(across) / max(half_width * 0.09, 0.8), 0, 1) * (inside < 0.85)
        shade = shade + rib * 0.05
        # A dark rim separates overlapping leaves.
        rim = np.clip((outline - np.abs(across)) / max(half_width * 0.22, 1.0), 0, 1)
        shade = shade * (0.72 + 0.28 * rim)
        region = np.s_[y0:y1, x0:x1]
        self.tone[region] = self.tone[region] * (1 - cover) + shade * cover
        self.alpha[region] = np.maximum(self.alpha[region], cover)

    def save(self, name):
        height, width = self.tone.shape
        pixels = np.empty((height, width, 4), dtype=np.float32)
        pixels[..., :3] = np.clip(self.tone, 0, 1)[..., None]
        pixels[..., 3] = self.alpha
        image = bpy.data.images.new(name, width, height, alpha=True)
        image.pixels.foreach_set(pixels.ravel())
        image.filepath_raw = str(TEXTURES / f"{name}.png")
        image.file_format = "PNG"
        image.save()


def paint_leaf_atlas(size=1024):
    """Left half: a leaf cluster with alpha. Right half: a solid wall of leaves."""
    rng = random.Random(11)
    canvas = Canvas(size * 2, size)
    half = size
    canvas.tone[:, half:] = 0.3
    canvas.alpha[:, half:] = 1.0
    for index in range(700):
        x, y = rng.uniform(half, half * 2), rng.uniform(0, size)
        length = rng.uniform(95, 130)
        canvas.leaf(x, y, rng.uniform(0, math.tau), length, length * 0.27, rng.uniform(0.42, 0.72), (half, half * 2))
    count = 130
    for index in range(count):
        t = index / (count - 1)
        angle = index * GOLDEN_ANGLE
        spread = math.sqrt(1 - 0.93 * t)
        x = half * 0.5 + math.cos(angle) * half * 0.32 * spread
        y = half * 0.5 + math.sin(angle) * half * 0.32 * spread
        length = rng.uniform(115, 165)
        # Mostly drooping leaves in mixed directions, so cards do not read as flowers.
        direction = -math.pi / 2 + rng.gauss(0, 0.95) if t > 0.25 else angle + rng.uniform(-0.6, 0.6)
        # Leaves near the middle start on its far side, so they cover it.
        x -= math.cos(direction) * length * 0.45 * t
        y -= math.sin(direction) * length * 0.45 * t
        canvas.leaf(x, y, direction, length, length * 0.27, 0.5 + 0.1 * t + rng.uniform(-0.13, 0.13), (4, half - 4))
    canvas.save("leaf_atlas")


def paint_fir_atlas(size=1024):
    """Left half: one fir bough, stem at the bottom. Right half: a solid needle wall."""
    rng = random.Random(23)
    canvas = Canvas(size, size)
    half = size // 2
    canvas.tone[:, half:] = 0.24
    canvas.alpha[:, half:] = 1.0
    for index in range(1500):
        length = rng.uniform(55, 85)
        canvas.leaf(
            rng.uniform(half, size), rng.uniform(0, size), -math.pi / 2 + rng.uniform(-0.6, 0.6), length,
            length * 0.1, rng.uniform(0.35, 0.66), (half, size)
        )
    middle = half / 2

    def twig(x, y, angle, length, tone):
        needles = max(int(length / 7), 5)
        for index in range(needles):
            t = index / needles
            px, py = x + math.cos(angle) * length * t, y + math.sin(angle) * length * t
            needle = (52 - 22 * t) * rng.uniform(0.85, 1.15)
            for sign in (-1, 1):
                canvas.leaf(
                    px, py, angle + sign * (0.75 - 0.35 * t), needle, needle * 0.12,
                    tone + 0.22 * t + rng.uniform(-0.04, 0.04), (4, half - 4), 0.7
                )

    # Side twigs from the stem to the tip; later ones overlap earlier ones.
    rows = 17
    for row in range(rows):
        t = row / rows
        y = size * (0.0 + 0.84 * t)
        length = half * (0.52 - 0.3 * t ** 1.6) * rng.uniform(0.9, 1.05)
        for sign in (-1, 1):
            twig(middle, y, math.pi / 2 - sign * (1.05 - 0.4 * t), length, 0.36 + 0.14 * t)
    twig(middle, size * 0.02, math.pi / 2, size * 0.88, 0.5)
    canvas.save("fir_atlas")


def periodic_cells(size, count, stretch, seed):
    """Distance to the nearest cell border and a random tone per cell; tiles in x and y."""
    rng = np.random.default_rng(seed)
    seeds = rng.random((count, 2))
    tones = rng.random(count)
    grid = (np.arange(size) + 0.5) / size
    gx, gy = np.meshgrid(grid, grid)
    wobble = 0.012 * np.sin(math.tau * (3 * gy + np.sin(math.tau * 2 * gx) * 0.3))
    nearest = np.full((size, size), 9.0)
    second = np.full((size, size), 9.0)
    tone = np.zeros((size, size))
    for (sx, sy), value in zip(seeds, tones):
        dx = np.abs(gx + wobble - sx)
        dy = np.abs(gy - sy)
        dx = np.minimum(dx, 1 - dx) * stretch
        dy = np.minimum(dy, 1 - dy)
        distance = np.sqrt(dx * dx + dy * dy)
        closer = distance < nearest
        second = np.where(closer, nearest, np.minimum(second, distance))
        tone = np.where(closer, value, tone)
        nearest = np.where(closer, distance, nearest)
    return second - nearest, tone


def paint_bark(size=512):
    """Tall plates of bark with dark cracks between them."""
    canvas = Canvas(size, size, alpha=1.0)
    border, tone = periodic_cells(size, 70, 3.2, 3)
    grid = (np.arange(size) + 0.5) / size
    gx, gy = np.meshgrid(grid, grid)
    grain = 0.5 + 0.5 * np.sin(math.tau * (14 * gx + 0.35 * np.sin(math.tau * 2 * gy) + tone * 3))
    plate = np.clip(border / 0.05, 0, 1)
    canvas.tone[:] = 0.16 + plate * (0.38 + 0.26 * tone + 0.12 * grain)
    canvas.save("bark")


def paint_rock(size=512):
    """Overlapping dry brush strokes, broad ones first."""
    canvas = Canvas(size, size, alpha=1.0)
    rng = np.random.default_rng(9)
    grid = np.arange(size, dtype=np.float32)
    gx, gy = np.meshgrid(grid, grid)

    def stroke(x, y, angle, length, width, tone, strength):
        # Distances wrap around, so the painting tiles.
        dx = (gx - x + size / 2) % size - size / 2
        dy = (gy - y + size / 2) % size - size / 2
        along = (dx * math.cos(angle) + dy * math.sin(angle)) / length
        across = (-dx * math.sin(angle) + dy * math.cos(angle)) / width
        across = across + 0.35 * np.sin(along * 2.2 + x)
        # Bristles leave streaks and a ragged end.
        bristle = np.sin(across * 9.0 + y) * 0.5 + np.sin(across * 23.0 + x) * 0.3
        cover = np.clip((1.0 - np.abs(across)) * 4.0, 0, 1) * np.clip((1.0 - np.abs(along) + bristle * 0.16) * 5.0, 0, 1)
        cover = cover * strength * (0.88 + 0.12 * bristle)
        canvas.tone[:] = canvas.tone * (1 - cover) + tone * cover

    for count, length, width, spread, strength in [(90, 105, 36, 0.13, 0.8), (190, 52, 15, 0.12, 0.6), (150, 26, 6, 0.15, 0.5)]:
        for _ in range(count):
            angle = 0.7 + rng.normal(0, 0.35) + (1.4 if rng.random() < 0.3 else 0.0)
            stroke(
                rng.uniform(0, size), rng.uniform(0, size), angle, length * rng.uniform(0.6, 1.3),
                width * rng.uniform(0.6, 1.3), 0.5 + rng.uniform(-spread, spread), strength,
            )
    canvas.save("rock")


# --- Export -----------------------------------------------------------------


def export(name, objects):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=str(MODELS / f"{name}.glb"), export_format="GLB", use_selection=True,
        export_animations=False, export_materials="EXPORT",
    )
    print("MODEL", name, [sum(len(p.vertices) - 2 for p in obj.data.polygons) for obj in objects])


def main():
    TEXTURES.mkdir(parents=True, exist_ok=True)
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj)

    foliage = ["Bark", "Leaves"]
    for seed, (name, tree) in enumerate(BROADLEAF_TREES.items()):
        export(name, [
            build_broadleaf(40 + seed, *tree, lod).build(f"{name}_LOD{index}", foliage)
            for index, lod in enumerate(BROADLEAF_LODS)
        ])
    for seed, (name, (height, radius)) in enumerate(CONIFERS.items()):
        export(name, [
            build_conifer(60 + seed, height, radius, lod).build(f"{name}_LOD{index}", foliage)
            for index, lod in enumerate(CONIFER_LODS)
        ])
    export("tree_palm", [
        build_palm(*lod).build(f"tree_palm_LOD{index}", foliage)
        for index, lod in enumerate([(9, 16, 13, 18), (6, 7, 11, 8), (4, 3, 8, 4)])
    ])
    export("cactus", [
        build_cactus(*lod).build(f"cactus_LOD{index}", ["Skin"])
        for index, lod in enumerate([(16, 6), (8, 2)])
    ])
    for seed, (name, chunks) in enumerate(ROCKS.items()):
        export(name, [build_rock(80 + seed, chunks, 600 if name == "rock_pebbles" else 2000).build(name, ["Rock"])])
    export("wooden_bridge", [build_bridge().build("wooden_bridge", ["Wood"])])

    paint_leaf_atlas()
    paint_fir_atlas()
    paint_bark()
    paint_rock()


if __name__ == "__main__":
    main()
