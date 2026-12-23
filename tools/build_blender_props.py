"""Models the project's own palms and wooden bridge in Blender and exports them as GLB.

Run: blender --background --factory-startup --python tools/build_blender_props.py
Then import the project and run tools/build_vegetation_assets.gd, which adds the materials.
"""

import math
import random
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

OUTPUT = Path(__file__).resolve().parents[1] / "assets" / "props"
PALM_HEIGHT = 7.5
BRIDGE_HALF_LENGTH = 11.0
BRIDGE_HALF_WIDTH = 1.7


def new_object(name, mesh_builder, material_names, closed=False):
    mesh = bpy.data.meshes.new(name)
    for material_name in material_names:
        material = bpy.data.materials.get(material_name) or bpy.data.materials.new(material_name)
        mesh.materials.append(material)
    bm = bmesh.new()
    bm.loops.layers.uv.new("UVMap")
    mesh_builder(bm)
    if closed:
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def add_face(bm, points, uvs, material=0, smooth=True):
    face = bm.faces.new([bm.verts.new(p) for p in points])
    face.material_index = material
    face.smooth = smooth
    layer = bm.loops.layers.uv.active
    for loop, uv in zip(face.loops, uvs):
        loop[layer].uv = uv


def palm_axis(t):
    """The trunk leans, then straightens towards the light."""
    return Vector((1.5 * t * t * (1.6 - 0.6 * t), 0.0, PALM_HEIGHT * t))


def build_palm(sides, rings, fronds, leaflets):
    def builder(bm):
        rng = random.Random(77)
        grid = []
        for ring in range(rings + 1):
            t = ring / rings
            # A swollen foot and ringed bark.
            radius = 0.17 + 0.16 * (1.0 - t) ** 3 + (0.025 if ring % 2 else 0.0)
            center = palm_axis(t) - Vector((0, 0, 0.4 * (1 - t)))
            grid.append([
                center + Vector((math.cos(a), math.sin(a), 0)) * radius
                for a in (math.tau * s / sides for s in range(sides + 1))
            ])
        for ring in range(rings):
            for side in range(sides):
                u0, u1 = side / sides * 2, (side + 1) / sides * 2
                v0, v1 = ring / rings * 7, (ring + 1) / rings * 7
                add_face(
                    bm,
                    [grid[ring][side], grid[ring][side + 1], grid[ring + 1][side + 1], grid[ring + 1][side]],
                    [(u0, v0), (u1, v0), (u1, v1), (u0, v1)],
                )
        top = palm_axis(1.0)
        for index in range(fronds):
            angle = index * 2.39996 + rng.uniform(-0.15, 0.15)
            rise = 0.15 + 0.75 * ((index * 5) % fronds) / fronds
            add_frond(bm, top, angle, rise, rng.uniform(2.9, 3.6), leaflets)

    return builder


def add_frond(bm, top, angle, rise, length, leaflets):
    forward = Vector((math.cos(angle), math.sin(angle), 0))
    side = Vector((-forward.y, forward.x, 0))

    def spine(t):
        return top + forward * length * t * (1 - 0.18 * t) + Vector((0, 0, length * (rise * t - 1.05 * t * t)))

    for index in range(leaflets):
        t0, t1 = index / leaflets, (index + 1) / leaflets
        middle = (t0 + t1) / 2
        reach = 0.85 * math.sin(math.pi * min(middle * 0.86 + 0.14, 1.0)) ** 0.7
        for sign in (-1, 1):
            tip = spine(min(middle + 0.13, 1.08)) + side * sign * reach - Vector((0, 0, reach * 0.4))
            corners = [spine(t0), spine(t1), tip]
            uvs = [(0.5, t0), (0.5, t1), (0.5 + 0.5 * sign, middle)]
            add_face(bm, corners if sign > 0 else corners[::-1], uvs if sign > 0 else uvs[::-1], 1)


def bridge_height(x):
    """Deck height: an arch whose ends run just below the ground."""
    return 1.55 * math.cos(math.pi * x / (2 * BRIDGE_HALF_LENGTH)) ** 1.3 - 0.25


def add_box(bm, center, size, tilt=0.0):
    result = bmesh.ops.create_cube(bm, size=1.0)
    transform = Matrix.Translation(center) @ Matrix.Rotation(-tilt, 4, "Y") @ Matrix.Diagonal((*size, 1))
    bmesh.ops.transform(bm, matrix=transform, verts=result["verts"])
    faces = {face for vert in result["verts"] for face in vert.link_faces}
    edges = {edge for face in faces for edge in face.edges}
    beveled = bmesh.ops.bevel(
        bm, geom=list(edges), offset=min(size) * 0.18, segments=1, affect="EDGES", profile=0.5
    )
    layer = bm.loops.layers.uv.active
    for face in faces.union(beveled["faces"]):
        if not face.is_valid:
            continue
        for loop in face.loops:
            p = loop.vert.co
            # The grain runs along the longest side.
            across, along = (p.x + p.z, p.y) if size[1] > size[0] else (p.y + p.z, p.x)
            loop[layer].uv = (across * 0.8, along * 0.5)


def build_bridge(bm):
    rng = random.Random(5)
    planks = 44
    step = 2 * BRIDGE_HALF_LENGTH / planks
    for index in range(planks):
        x = -BRIDGE_HALF_LENGTH + (index + 0.5) * step
        slope = math.atan2(bridge_height(x + 0.05) - bridge_height(x - 0.05), 0.1)
        width = 2 * BRIDGE_HALF_WIDTH + rng.uniform(-0.12, 0.12)
        add_box(bm, Vector((x, 0, bridge_height(x))), (step * 0.94, width, 0.12), slope)
    segments = 12
    for side in (-1, 1):
        y = side * (BRIDGE_HALF_WIDTH - 0.12)
        points = [
            Vector((x, y, bridge_height(x)))
            for x in (-9.6 + 19.2 * i / segments for i in range(segments + 1))
        ]
        for index, point in enumerate(points):
            if index % 2 == 0:
                add_box(bm, point + Vector((0, 0, 0.45)), (0.2, 0.2, 1.3))
                add_box(bm, point + Vector((0, 0, 1.16)), (0.28, 0.28, 0.12))
            if index == 0:
                continue
            middle = (point + points[index - 1]) / 2
            offset = point - points[index - 1]
            tilt = math.atan2(offset.z, offset.x)
            for height, size in ((0.95, 0.13), (0.52, 0.09), (-0.2, 0.26)):
                add_box(bm, middle + Vector((0, 0, height)), (offset.length + 0.05, size, size), tilt)
    for x in (-4.6, 4.6):
        for side in (-1, 1):
            add_box(bm, Vector((x, side * 1.45, bridge_height(x) - 1.9)), (0.34, 0.34, 3.6))


def export(name, objects):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=str(OUTPUT / f"{name}.glb"), export_format="GLB", use_selection=True,
        export_animations=False, export_materials="EXPORT",
    )
    print(name, [(obj.name, len(obj.data.polygons)) for obj in objects])


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj)
    export("palm", [
        new_object("PalmLOD0", build_palm(9, 16, 13, 18), ["Bark", "Leaves"]),
        new_object("PalmLOD1", build_palm(6, 7, 11, 8), ["Bark", "Leaves"]),
        new_object("PalmLOD2", build_palm(4, 3, 8, 4), ["Bark", "Leaves"]),
    ])
    export("wooden_bridge", [new_object("Bridge", build_bridge, ["Wood"], closed=True)])


if __name__ == "__main__":
    main()
