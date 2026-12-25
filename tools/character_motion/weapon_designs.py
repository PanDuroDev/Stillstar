"""Anime-style weapon designs on the display weapons' measurements, so every clip fits them unchanged.

Usage: blender --background --factory-startup --python tools/character_motion/weapon_designs.py

Handles keep their length and thickness, guns keep the grip, trigger, support surface, stock end,
and magazine of weapons.py, and tips stay where the strikes expect them. Only the look differs.
Outlines are (y, z): y along the weapon, z towards the edge or the gun's top. A paint is a color
name, or (from, to, y0, y1) for a gradient along the weapon.

Breeze: ivory and gold over lit crystal. Ember: black lacquer, fangs, and a molten edge.
Pulse: a street-built machine in white, black, and lime.
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import bmesh
import bpy
from mathutils import Vector
from mathutils.geometry import delaunay_2d_cdt

from weapons import Builder

OUTPUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".asset_cache", "character", "designs")
COLORS = {
    "ivory": "fff3e0", "gold": "f5b942", "copper": "b5682a", "white": "ffffff", "aqua": "4df0ea", "sky": "2f86ff",
    "deep": "2338b8", "navy": "1f2658", "mint": "9ffff2",
    "obsidian": "1d1624", "plum": "45183a", "crimson": "cf1430", "hot": "ff4a1c", "amber": "ffc53d", "fang": "e8a94e", "flare": "fff1b8",
    "shell": "f3f4f8", "ink": "15171d", "ash": "5d6472", "steel": "b9c6dc", "lime": "c4ff2b", "violet": "7446ff", "lilac": "b9a4ff",
}
GLOW = {"mint", "amber", "flare", "lime", "white"}
METAL = {"gold", "copper", "fang", "steel", "ash"}


def color(name):
    """The linear color of a hex entry."""
    values = [int(COLORS[name][i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in values]


def material(role):
    """Three materials do for everything; the colors are on the vertices."""
    found = bpy.data.materials.get("Design_" + role)
    if found:
        return found
    made = bpy.data.materials.new("Design_" + role)
    made.use_nodes = True
    nodes, links = made.node_tree.nodes, made.node_tree.links
    shader = next(node for node in nodes if node.type == "BSDF_PRINCIPLED")
    paint = nodes.new("ShaderNodeVertexColor")
    paint.layer_name = "Color"
    links.new(paint.outputs["Color"], shader.inputs["Base Color"])
    shader.inputs["Roughness"].default_value = {"matte": 0.55, "metal": 0.28, "glow": 0.4}[role]
    shader.inputs["Metallic"].default_value = 0.6 if role == "metal" else 0.0
    return made


def smooth(points, steps=6):
    """A curve through the points."""
    out = []
    for i in range(len(points) - 1):
        a, b, c, d = points[max(i - 1, 0)], points[i], points[i + 1], points[min(i + 2, len(points) - 1)]
        for k in range(steps):
            t = k / steps
            out.append(tuple(0.5 * (2 * b[j] + (c[j] - a[j]) * t + (2 * a[j] - 5 * b[j] + 4 * c[j] - d[j]) * t * t
                                    + (3 * b[j] - a[j] - 3 * c[j] + d[j]) * t ** 3) for j in (0, 1)))
    return out + [points[-1]]


def mirror(side):
    """A symmetric outline from its front half, base to tip."""
    back = [(y, -z) for y, z in reversed(side) if abs(z) > 1e-6]
    return list(side) + back


def circle(y, z, radius, sides=20, start=0.0, sweep=360.0):
    count = sides if sweep >= 360 else sides + 1
    return [(y + math.cos(math.radians(start + sweep * i / sides)) * radius, z + math.sin(math.radians(start + sweep * i / sides)) * radius)
            for i in range(count)]


def crescent(y, z, radius, width, start, sweep, sides=18):
    """A ring segment that thins to points at both ends."""
    outer = circle(y, z, radius, sides, start, sweep)
    inner = []
    for i in range(sides - 1, 0, -1):
        angle, r = math.radians(start + sweep * i / sides), radius - width * math.sin(math.pi * i / sides)
        inner.append((y + math.cos(angle) * r, z + math.sin(angle) * r))
    return outer + inner


def area(points):
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(points, points[1:] + points[:1])) / 2


def inset(points, distance):
    """Moves an outline inwards, less where it is narrow, so thin parts never fold over.

    Returns the points and how much of the distance each one got.
    """
    out, part, n = [], [], len(points)
    for i, p in enumerate(points):
        p, a, b = Vector(p), Vector(points[i - 1]), Vector(points[(i + 1) % n])
        u, v = (p - a).normalized(), (b - p).normalized()
        normal = Vector((-u.y - v.y, u.x + v.x))
        if normal.length < 1e-6:
            normal = Vector((-u.y, u.x))
        normal.normalize()
        reach = distance / max(0.28, normal.dot(Vector((-u.y, u.x))))
        room = 1.0
        for j in range(n):
            if j in (i, (i - 1) % n):
                continue
            c, d = Vector(points[j]), Vector(points[(j + 1) % n])
            cross = normal.x * (d - c).y - normal.y * (d - c).x
            if abs(cross) < 1e-9:
                continue
            t = ((c - p).x * (d - c).y - (c - p).y * (d - c).x) / cross
            s = ((c - p).x * normal.y - (c - p).y * normal.x) / cross
            if t > 1e-6 and -1e-6 <= s <= 1 + 1e-6:
                room = min(room, t)
        out.append(tuple(p + normal * min(reach, room * 0.42)))
        part.append(min(1.0, room * 0.42 / reach))
    return out, part


def within(point, loop):
    hit = False
    for (ay, az), (by, bz) in zip(loop, loop[1:] + loop[:1]):
        if (az > point[1]) != (bz > point[1]) and point[0] < (by - ay) * (point[1] - az) / (bz - az) + ay:
            hit = not hit
    return hit


def triangles(loops):
    """Fills the first loop except the others; returns indices into all points in order."""
    points, edges = [], []
    for loop in loops:
        first = len(points)
        points += [Vector(p) for p in loop]
        edges += [(first + i, first + (i + 1) % len(loop)) for i in range(len(loop))]
    made, _, faces, source, _, _ = delaunay_2d_cdt(points, edges, [], 0, 1e-7)
    found = []
    for face in faces:
        middle = sum((made[i] for i in face), Vector((0, 0))) / len(face)
        if within(middle, loops[0]) and not any(within(middle, h) for h in loops[1:]) and all(source[i] for i in face):
            found.append([source[i][0] for i in face])
    return found


def sweep(base, angle, length, width, bend=0.0, leaf=True, steps=9):
    """A curved feather (widest near its middle) or horn (widest at its root). Angle 0 points along the weapon, 90 to the edge."""
    left, right, (y, z) = [], [], base
    for i in range(steps + 1):
        t = i / steps
        heading = math.radians(angle + bend * t)
        half = width * ((0.45 + 0.9 * t) * (1 - t) ** 0.7 if leaf else (1 - t) ** 0.8)
        if i < steps:
            left.append((y - math.sin(heading) * half, z + math.cos(heading) * half))
            right.append((y + math.sin(heading) * half, z - math.cos(heading) * half))
            y, z = y + math.cos(heading) * length / steps, z + math.sin(heading) * length / steps
        else:
            left.append((y, z))
    return left + right[::-1]


def flames(y0, y1, count, low, high):
    """Tongues that lean forward, for the border between a dark back and a molten edge."""
    out, step = [], (y1 - y0) / count
    for i in range(count):
        y, h = y0 + step * i, high - low
        tall = 1.0 if i % 3 != 1 else 0.6
        out += [(y, low), (y + step * 0.5, low + h * 0.22 * tall), (y + step * 0.85, low + h * 0.6 * tall), (y + step * 1.15, low + h * tall), (y + step * 1.02, low + h * 0.3 * tall)]
    return out + [(y1 + step * 0.05, low)]


class Design(Builder):
    def plate(self, outline, half, paint, bevel=0.003, edge=None, rim=None, holes=(), x=0.0):
        """A flat part with chamfered borders. rim is half its thickness at the border: near zero for a blade."""
        rim = max(half - bevel, 0.0005) if rim is None else rim
        loops = [list(outline) if area(outline) > 0 else list(outline)[::-1]]
        loops += [list(h)[::-1] if area(h) > 0 else list(h) for h in holes]
        body, border = self.slot(paint), self.slot(edge or paint)
        caps = {1: [], -1: []}
        for loop in loops:
            (inner, part), n, rings = inset(loop, bevel), len(loop), {}
            for side in (1, -1):
                rings[side] = [self.mesh.verts.new((x + side * rim, -z, y)) for y, z in loop]
                top = [self.mesh.verts.new((x + side * (rim + (half - rim) * k), -z, y)) for (y, z), k in zip(inner, part)]
                caps[side].append(top)
                for i in range(n):
                    j = (i + 1) % n
                    self.mesh.faces.new((rings[side][i], rings[side][j], top[j], top[i])[::side]).material_index = border
            for i in range(n):
                j = (i + 1) % n
                self.mesh.faces.new((rings[-1][i], rings[-1][j], rings[1][j], rings[1][i])).material_index = border
        # The outline itself decides how the caps are filled; the inset one can touch itself at thin tips.
        filling = triangles(loops)
        for side, parts in caps.items():
            flat = [v for top in parts for v in top]
            for tri in filling:
                if len(set(tri)) == 3:
                    self.mesh.faces.new([flat[i] for i in tri][::side]).material_index = body

    def block(self, y, z, half, paint, bevel=0.004, edge=None, lean=0.0):
        """A plate from ranges; lean moves the top along y."""
        self.plate([(y[0], z[0]), (y[1], z[0]), (y[1] + lean, z[1]), (y[0] + lean, z[1])], half, paint, bevel, edge)

    def tube(self, points, paint, z=0.0, x=0.0, sides=14, flat=False):
        """points: (y, radius) along the weapon."""
        self.loft([[(x + math.cos(math.tau * (i + 0.5) / sides) * r, y, z + math.sin(math.tau * (i + 0.5) / sides) * r)
                    for i in range(sides)] for y, r in points], paint, smooth=not flat)

    def pair(self, outline, *args, **more):
        """The plate and its mirror image across the weapon's axis."""
        for s in (1, -1):
            self.plate([(y, z * s) for y, z in outline], *args, **more)

    def gem(self, y, z, radius, half, paint, frame=None, sides=6, stretch=1.0):
        """A cut stone with a bright heart, in a ring when it has a frame."""
        def cut(size):
            return [(y + (a - y) * stretch, b) for a, b in circle(y, z, radius * size, sides, 0)]
        if frame:
            self.plate(cut(1.5), half * 0.82, frame, radius * 0.22, holes=[cut(1.12)])
        self.plate(cut(1.0), half, paint, radius * 0.45, rim=half * 0.6)
        self.plate(cut(0.4), half * 1.05, "white", radius * 0.1)

    def hoop(self, y, radius, width, depth, paint, sides=24, x=0.0, z=0.0):
        """A ring around the weapon's axis."""
        def ring(r, at):
            return [self.mesh.verts.new((x + math.cos(math.tau * i / sides) * r, -z - math.sin(math.tau * i / sides) * r, at)) for i in range(sides)]
        rings = [ring(radius, y), ring(radius + width, y + depth / 2), ring(radius, y + depth), ring(radius - width, y + depth / 2)]
        for a, b in zip(rings, rings[1:] + rings[:1]):
            for i in range(sides):
                j = (i + 1) % sides
                self.mesh.faces.new((a[i], a[j], b[j], b[i])).material_index = self.slot(paint)

    def stripes(self, y, z, count, half, paint, lean=0.6):
        """Warning stripes that fill a band."""
        step, shift = (y[1] - y[0]) / count, (z[1] - z[0]) * lean
        for i in range(count):
            a = y[0] + step * i
            self.plate([(a, z[0]), (a + step * 0.5, z[0]), (a + step * 0.5 + shift, z[1]), (a + shift, z[1])], half, paint, 0.0004)

    def label(self, text, y, z, size, x, paint):
        """Letters on both faces, each the right way round."""
        curve = bpy.data.curves.new("label", "FONT")
        curve.body, curve.size, curve.resolution_u = text, size, 2
        holder = bpy.data.objects.new("label", curve)
        flat = holder.to_mesh()
        points, faces = [v.co.copy() for v in flat.vertices], [list(p.vertices) for p in flat.polygons]
        holder.to_mesh_clear()
        bpy.data.objects.remove(holder)
        width = max(p.x for p in points)
        for side in (1, -1):
            made = [self.mesh.verts.new((side * x, -(z + p.y), y + (p.x if side > 0 else width - p.x))) for p in points]
            for face in faces:
                self.letters.append(self.mesh.faces.new([made[i] for i in face]))
                self.letters[-1].material_index = self.slot(paint)

    def wrap(self, low, high, radius, paint, band, turns, diamond=None):
        """A handle of the exact thickness the hands close on, with bands and diamonds nearly flush with it."""
        step = (high - low) / turns
        for i in range(turns):
            a = low + step * i
            self.tube([(a, radius), (a + step * 0.8, radius)], paint)
            self.tube([(a + step * 0.8, radius - 0.0006), (a + step, radius - 0.0006)], band)
            if diamond:
                self.plate([(a + step * 0.1, 0), (a + step * 0.4, 0.0045), (a + step * 0.7, 0), (a + step * 0.4, -0.0045)], radius + 0.0004, diamond, 0.0005)

    def __init__(self, name):
        super().__init__(name)
        self.letters = []

    def finish(self, forward):
        """Puts the colors on the vertices and the grip in the hand."""
        layer = self.mesh.loops.layers.float_color.new("Color")
        roles = ("matte", "metal", "glow")
        solid = [f for f in self.mesh.faces if f not in set(self.letters)]
        bmesh.ops.recalc_face_normals(self.mesh, faces=solid)
        for face in self.letters:
            face.normal_update()
            if face.normal.x * face.verts[0].co.x < 0:
                face.normal_flip()
        for face in self.mesh.faces:
            paint = self.slots[face.material_index]
            if isinstance(paint, str):
                paint = (paint, paint, 0.0, 1.0)
            low, high = color(paint[0]), color(paint[1])
            for loop in face.loops:
                t = min(1.0, max(0.0, (loop.vert.co.z - paint[2]) / (paint[3] - paint[2])))
                loop[layer] = [a + (b - a) * t for a, b in zip(low, high)] + [1.0]
            face.material_index = roles.index("glow" if paint[0] in GLOW else "metal" if paint[0] in METAL else "matte")
        bmesh.ops.translate(self.mesh, verts=self.mesh.verts, vec=(0, 0, forward))
        data = bpy.data.meshes.new(self.name)
        self.mesh.to_mesh(data)
        self.mesh.free()
        data.color_attributes.active_color = data.color_attributes["Color"]
        for role in roles:
            data.materials.append(material(role))
        made = bpy.data.objects.new(self.name, data)
        bpy.context.scene.collection.objects.link(made)
        return made


# Swords: handle -0.06..0.06, blade 0.08..0.84.
def sword_breeze():
    b = Design("sword_breeze")
    b.wrap(-0.06, 0.06, 0.0142, "navy", "gold", 4, "gold")
    b.tube([(-0.074, 0.007), (-0.07, 0.016), (-0.062, 0.018), (-0.056, 0.0145)], "gold")
    b.pair(sweep((-0.07, 0.009), 115, 0.036, 0.0075, 60), 0.006, "ivory", 0.002, "gold")
    b.plate([(-0.07, 0.007), (-0.088, 0.0105), (-0.116, 0), (-0.088, -0.0105), (-0.07, -0.007)], 0.008, "mint", 0.004, "aqua")
    # Lit crystal: deep at the root, bright at the tip, with a white vein that opens into a diamond.
    side = smooth([(0.075, 0.016), (0.16, 0.021), (0.3, 0.0185), (0.5, 0.0245), (0.66, 0.029), (0.76, 0.0195), (0.84, 0.0)])
    b.plate(mirror(side), 0.0065, ("deep", "aqua", 0.1, 0.72), 0.0085, ("sky", "white", 0.1, 0.6), rim=0.0006)
    b.plate(mirror([(0.2, 0.0045), (0.34, 0.0024), (0.375, 0.0024), (0.4, 0.0105), (0.425, 0.0024), (0.6, 0.0016), (0.72, 0.0)]), 0.0074, "white", 0.0008,
            holes=[[(0.386, 0), (0.4, 0.0062), (0.414, 0), (0.4, -0.0062)]])
    for y, size in ((0.27, 0.04), (0.47, 0.034), (0.54, 0.024)):
        b.pair([(y, 0.001), (y + size, 0.0125), (y + size * 0.9, 0.014), (y - 0.006, 0.0025)], 0.0073, "white", 0.0004)
    # The sleeve: a tulip in ivory that closes over the root of the blade.
    b.plate(mirror([(0.066, 0.02), (0.1, 0.032)] + smooth([(0.135, 0.029), (0.165, 0.032), (0.205, 0.047)], 4) + smooth([(0.172, 0.0225), (0.165, 0.014), (0.19, 0.0105), (0.255, 0.0)], 4)), 0.0095, "ivory", 0.003, "gold")
    b.pair(sweep((0.108, 0.004), 12, 0.07, 0.0045, 18), 0.0104, ("sky", "aqua", 0.11, 0.17), 0.001)
    # Wings: three feathers a side, longest in front, colour gathering in the tips.
    for angle, length, width, bend, half, reach in ((52, 0.118, 0.0165, -58, 0.0105, 0.012), (88, 0.092, 0.0145, -52, 0.0085, 0.012), (124, 0.062, 0.0115, -44, 0.0065, 0.012)):
        b.pair(sweep((0.076, reach), angle, length, width, bend), half, "ivory", 0.0028, "gold")
        b.pair(sweep((0.078, reach + 0.012), angle - 3, length * 0.66, width * 0.34, bend * 0.8), half + 0.0011, ("aqua", "sky", 0.06, 0.15), 0.001)
    b.plate(circle(0.082, 0, 0.0255, 28), 0.0135, "gold", 0.003, holes=[circle(0.082, 0, 0.0185, 28)])
    b.gem(0.082, 0, 0.0145, 0.0135, "mint", sides=8)
    b.pair([(0.226, 0.034), (0.244, 0.040), (0.274, 0.0385), (0.244, 0.0335)], 0.004, "mint", 0.0018)
    return b.finish(-0.012)


def sword_ember():
    b = Design("sword_ember")
    b.wrap(-0.06, 0.06, 0.0142, "crimson", "obsidian", 5, "fang")
    # A claw closes on an ember at the end of the handle.
    b.pair(sweep((-0.06, 0.012), 160, 0.052, 0.0085, 48, leaf=False), 0.0085, "obsidian", 0.0025, "fang")
    b.gem(-0.083, 0, 0.008, 0.0075, "amber", sides=6, stretch=1.3)
    edge = smooth([(0.078, 0.021), (0.18, 0.033), (0.4, 0.039), (0.6, 0.031), (0.74, 0.008), (0.84, -0.034)])
    spine = [(0.74, -0.026), (0.7, -0.037), (0.64, -0.021), (0.58, -0.02), (0.54, -0.034), (0.48, -0.017), (0.078, -0.018)]
    b.plate(edge + spine, 0.0066, ("crimson", "hot", 0.1, 0.7), 0.0085, ("hot", "flare", 0.1, 0.6), rim=0.0006)
    # Black lacquer over the back; the heat licks out from under it.
    b.plate([(0.08, -0.0175), (0.47, -0.0165), (0.535, -0.0315), (0.575, -0.019), (0.645, -0.0195), (0.698, -0.034), (0.725, -0.0245), (0.7, -0.012)][::-1] + flames(0.08, 0.66, 9, -0.002, 0.026), 0.0078, "obsidian", 0.0012, "plum")
    b.plate(sweep((0.17, -0.0075), 2, 0.3, 0.0035, -4), 0.0086, "fang", 0.0006)
    # Horns, long over the fingers and hooked at the back, on a mask with one eye.
    b.plate(sweep((0.075, 0.014), 68, 0.125, 0.0205, 80, leaf=False), 0.0115, "obsidian", 0.004, "crimson")
    b.plate(sweep((0.09, 0.016), 62, 0.075, 0.0125, -62, leaf=False), 0.0095, "fang", 0.003)
    b.plate(sweep((0.075, -0.014), -72, 0.09, 0.0185, 95, leaf=False), 0.0115, "obsidian", 0.004, "crimson")
    b.plate(sweep((0.1, -0.012), -38, 0.055, 0.009, 34, leaf=False), 0.009, "fang", 0.0025)
    b.plate([(0.054, -0.02), (0.054, 0.02), (0.074, 0.03), (0.1, 0.024), (0.138, 0.004), (0.1, -0.021), (0.072, -0.027)], 0.0145, "obsidian", 0.005, "fang")
    b.plate([(0.066, 0.0), (0.078, 0.0125), (0.104, 0.008), (0.118, 0.001), (0.098, -0.007), (0.076, -0.009)], 0.0158, "crimson", 0.002)
    b.plate([(0.073, 0.0005), (0.083, 0.0065), (0.104, 0.0025), (0.085, -0.004)], 0.0168, "amber", 0.0018)
    b.plate([(0.0845, 0.005), (0.0885, 0.001), (0.0845, -0.003), (0.0835, 0.001)], 0.0172, "obsidian", 0.0004)
    for y, z, size in ((0.77, -0.046, 0.02), (0.725, -0.051, 0.013)):
        b.plate([(y, z), (y + size, z + 0.004), (y + size * 1.7, z - 0.003), (y + size * 0.6, z - 0.006)], 0.0035, "amber", 0.0015)
    return b.finish(-0.012)


def sword_pulse():
    b = Design("sword_pulse")
    b.wrap(-0.06, 0.06, 0.0142, "ink", "ash", 9)
    b.block((-0.098, -0.06), (-0.02, 0.02), 0.0165, "shell", 0.004)
    b.block((-0.088, -0.07), (-0.0215, 0.0215), 0.0174, "lime", 0.0015, lean=0.004)
    b.plate([(-0.098, -0.012), (-0.116, -0.012), (-0.116, 0.012), (-0.098, 0.012)], 0.005, "ink", 0.002, holes=[[(-0.099, -0.006), (-0.11, -0.006), (-0.11, 0.006), (-0.099, 0.006)]])
    # A giant snap-off cutter: a wide blade scored into segments, held in a rail.
    b.plate([(0.09, -0.012), (0.09, 0.037), (0.79, 0.037), (0.84, -0.024), (0.70, -0.024), (0.68, -0.012)], 0.0056, ("steel", "shell", 0.1, 0.7), 0.0085, ("lilac", "white", 0.2, 0.75), rim=0.0007)
    for i in range(6):
        y = 0.245 + i * 0.098
        b.plate([(y, 0.03), (y + 0.0035, 0.03), (y - 0.0305, -0.01), (y - 0.034, -0.01)], 0.0062, "ash", 0.0003)
    b.plate([(0.09, -0.034), (0.09, -0.006), (0.6, -0.006), (0.625, -0.016), (0.695, -0.016), (0.675, -0.036), (0.5, -0.036), (0.485, -0.028), (0.36, -0.028), (0.345, -0.036)], 0.0088, "ink", 0.0025, "ash",
            holes=[[(0.37, -0.0205), (0.37, -0.0125), (0.476, -0.0125), (0.482, -0.0205)]])
    b.block((0.15, 0.34), (-0.0165, -0.0115), 0.0096, "lime", 0.0006, lean=0.003)
    b.stripes((0.51, 0.655), (-0.031, -0.0215), 7, 0.0094, "lime")
    # The housing: a white shell with a vent, a dial, and its number.
    b.plate([(0.054, -0.044), (0.054, 0.034), (0.07, 0.05), (0.2, 0.05), (0.228, 0.028), (0.196, 0.004), (0.196, -0.024), (0.172, -0.044)], 0.0135, "shell", 0.0035, holes=[[(0.164, 0.024), (0.176, 0.038), (0.196, 0.038), (0.184, 0.024)]])
    b.plate([(0.054, -0.044), (0.054, -0.028), (0.16, -0.028), (0.178, -0.046), (0.166, -0.058), (0.066, -0.058)], 0.0148, "ink", 0.003, "ash")
    b.label("07", 0.104, -0.006, 0.042, 0.01375, "ink")
    b.plate([(0.06, -0.022), (0.06, 0.03), (0.07, 0.04), (0.088, 0.04), (0.088, -0.022)], 0.0144, "violet", 0.0015)
    b.plate(circle(0.074, 0.006, 0.0115, 16), 0.0165, "ink", 0.0025, "ash")
    b.plate(circle(0.074, 0.006, 0.006, 16), 0.0178, "lime", 0.0015)
    b.stripes((0.07, 0.155), (-0.053, -0.035), 5, 0.0152, "lime", 0.5)
    b.label("PULSE", 0.1, 0.0345, 0.011, 0.01375, "violet")
    return b.finish(-0.012)


# Greatswords: handle -0.23..0.07, blade 0.1..1.3; no wider than 0.085 where the blade rests on the shoulder.
def greatsword_breeze():
    b = Design("greatsword_breeze")
    b.wrap(-0.23, 0.07, 0.0152, "navy", "gold", 9, "gold")
    b.tube([(-0.25, 0.01), (-0.243, 0.02), (-0.233, 0.021), (-0.226, 0.0155)], "gold")
    b.pair(sweep((-0.243, 0.011), 118, 0.055, 0.0105, 72), 0.0085, "ivory", 0.0028, "gold")
    b.plate([(-0.244, 0.009), (-0.268, 0.0145), (-0.306, 0), (-0.268, -0.0145), (-0.244, -0.009)], 0.011, "mint", 0.006, "aqua")
    side = smooth([(0.1, 0.03), (0.2, 0.055), (0.36, 0.061), (0.5, 0.054), (0.7, 0.062), (0.92, 0.09), (1.04, 0.1), (1.14, 0.082), (1.3, 0.0)])
    window = mirror(smooth([(0.2, 0.0), (0.232, 0.024), (0.285, 0.033), (0.338, 0.024), (0.37, 0.0)]))
    b.plate(mirror(side), 0.0105, ("deep", "aqua", 0.2, 1.15), 0.024, ("sky", "white", 0.2, 1.0), rim=0.0008, holes=[window])
    b.plate(mirror([(0.58, 0.012), (0.72, 0.005), (0.77, 0.005), (0.82, 0.03), (0.87, 0.005), (1.0, 0.0035), (1.04, 0.0035), (1.065, 0.014), (1.09, 0.003), (1.2, 0.0)]), 0.0118, "white", 0.0012,
            holes=[[(0.79, 0), (0.82, 0.0205), (0.85, 0), (0.82, -0.0205)]])
    b.gem(0.82, 0, 0.0085, 0.0125, "mint", sides=4, stretch=1.3)
    for y, size in ((0.66, 0.06), (0.92, 0.07), (0.98, 0.05)):
        b.pair([(y, 0.002), (y + size, 0.036), (y + size * 1.35, 0.04), (y + size * 0.95, 0.041), (y - 0.012, 0.005)], 0.0114, "white", 0.0006)
    # The frame: ivory arms run up both edges and close in a point over the vein.
    arms = [(0.092, 0.036), (0.15, 0.062)] + smooth([(0.24, 0.072), (0.36, 0.069), (0.46, 0.071), (0.6, 0.083)], 5) + smooth([(0.5, 0.055), (0.435, 0.039), (0.43, 0.026), (0.49, 0.018), (0.65, 0.0)], 5)
    b.plate(mirror(arms), 0.0145, "ivory", 0.005, "gold", holes=[mirror(smooth([(0.182, 0.0), (0.222, 0.032), (0.285, 0.043), (0.35, 0.032), (0.39, 0.0)]))])
    b.pair(sweep((0.4, 0.05), 4, 0.13, 0.0075, 6), 0.0154, ("sky", "aqua", 0.4, 0.52), 0.001)
    b.pair(sweep((0.17, 0.05), 28, 0.09, 0.006, -34), 0.0154, "gold", 0.001)
    # A star hangs free inside a ring in the window.
    b.plate(circle(0.285, 0, 0.0255, 28), 0.0065, "gold", 0.002, holes=[circle(0.285, 0, 0.0205, 28)])
    b.plate([(0.285 + math.cos(math.radians(a)) * r, math.sin(math.radians(a)) * r * 0.8) for a, r in ((0, 0.034), (45, 0.0075), (90, 0.0215), (135, 0.0075), (180, 0.034), (225, 0.0075), (270, 0.0215), (315, 0.0075))], 0.0085, "mint", 0.003)
    # A half sun behind two pairs of wings.
    for start in (38, -98):
        b.plate(crescent(0.092, 0, 0.128, 0.012, start, 60), 0.0065, "gold", 0.002)
    for angle, length in ((46, 0.03), (60, 0.042), (76, 0.034), (90, 0.024)):
        way = math.radians(angle)
        b.pair(sweep((0.092 + math.cos(way) * 0.122, math.sin(way) * 0.122), angle, length, 0.0065, 0, leaf=False), 0.005, ("aqua", "mint", 0.1, 0.2), 0.0015)
    for angle, length, width, bend, half in ((58, 0.17, 0.027, -62, 0.0155), (92, 0.125, 0.022, -58, 0.0125), (128, 0.08, 0.016, -44, 0.0095)):
        b.pair(sweep((0.086, 0.016), angle, length, width, bend), half, "ivory", 0.0042, "gold")
        b.pair(sweep((0.09, 0.034), angle - 4, length * 0.64, width * 0.34, bend * 0.8), half + 0.0012, ("aqua", "sky", 0.07, 0.2), 0.0012)
    b.plate(circle(0.098, 0, 0.037, 32), 0.0195, "gold", 0.0045, holes=[circle(0.098, 0, 0.027, 32)])
    b.gem(0.098, 0, 0.0215, 0.02, "mint", sides=8)
    return b.finish(-0.015)


def greatsword_ember():
    b = Design("greatsword_ember")
    b.wrap(-0.23, 0.07, 0.0152, "crimson", "obsidian", 9, "fang")
    b.pair(sweep((-0.23, 0.013), 160, 0.078, 0.0125, 52, leaf=False), 0.0125, "obsidian", 0.004, "fang")
    b.gem(-0.264, 0, 0.0115, 0.0105, "amber", stretch=1.3)
    # A blade broken in three; what holds it together is the fire in the cracks.
    pieces = (
        [(0.1, 0.05), (0.17, 0.068), (0.53, 0.072), (0.5, 0.035), (0.548, 0.008), (0.503, -0.022), (0.522, -0.064), (0.41, -0.05), (0.37, -0.08), (0.22, -0.052), (0.1, -0.046)],
        [(0.556, 0.074), (0.862, 0.09), (0.83, 0.045), (0.885, 0.01), (0.838, -0.025), (0.862, -0.078), (0.76, -0.053), (0.71, -0.092), (0.62, -0.053), (0.55, -0.062), (0.532, -0.02), (0.578, 0.008), (0.528, 0.036)],
        [(0.89, 0.092), (1.12, 0.112), (1.3, 0.03), (1.215, -0.02), (1.205, -0.075), (1.09, -0.06), (1.03, -0.102), (0.892, -0.074), (0.868, -0.024), (0.916, 0.01), (0.86, 0.046)],
    )
    for outline in pieces:
        b.plate(outline, 0.0125, "obsidian", 0.0205, ("crimson", "amber", 0.1, 1.2), rim=0.001)
    b.plate([(0.4, -0.03), (0.4, 0.04), (0.95, 0.055), (1.0, 0.01), (0.95, -0.045)], 0.0062, "amber", 0.002)
    for y0, y1, z, rise in ((0.21, 0.47, 0.0, 0.028), (0.61, 0.8, 0.0, 0.034), (0.95, 1.13, 0.006, 0.042)):
        b.plate([(y1, z - 0.013), (y0, z - 0.013)] + flames(y0, y1 - 0.02, 4, z, z + rise), 0.0136, ("hot", "amber", 0.2, 1.1), 0.0015)
        b.plate([(y0 + 0.012, z - 0.022), (y1 - 0.01, z - 0.022), (y1 - 0.03, z - 0.028), (y0 + 0.03, z - 0.028)], 0.0136, "fang", 0.001)
    # Jaws over the root: a dark skull plate with fangs that bite down on the blade.
    b.plate([(0.08, -0.045), (0.08, 0.045), (0.11, 0.075), (0.16, 0.078), (0.2, 0.05), (0.26, 0.022), (0.29, 0.0), (0.25, -0.022), (0.2, -0.046), (0.16, -0.068), (0.105, -0.066)], 0.0205, "obsidian", 0.0075, "crimson")
    for base, angle, length, bend in (((0.17, 0.062), 8, 0.105, 14), ((0.215, 0.036), 4, 0.085, 8)):
        b.pair(sweep(base, angle, length, 0.0105, bend, leaf=False), 0.0185, "fang", 0.0035)
    b.pair([(0.12, 0.022), (0.16, 0.05), (0.2, 0.033), (0.225, 0.014), (0.17, 0.017)], 0.0222, "amber", 0.003, "hot")
    b.pair(sweep((0.098, 0.05), 22, 0.12, 0.0105, -34), 0.0235, "fang", 0.0025)
    for s, long in ((1, 1.0), (-1, 0.8)):
        b.plate([(y, z * s) for y, z in sweep((0.108, 0.03), 76, 0.2 * long, 0.034, 88, leaf=False)], 0.0175, "obsidian", 0.007, "crimson")
        b.plate([(y, z * s) for y, z in sweep((0.115, 0.05), 66, 0.115 * long, 0.019, -62, leaf=False)], 0.0145, "fang", 0.005)
    b.gem(0.116, 0, 0.0145, 0.0255, "amber", "fang", sides=4, stretch=1.5)
    for y, z, size in ((1.225, 0.082, 0.032), (1.19, 0.106, 0.02), (1.24, -0.055, 0.026)):
        b.plate([(y, z), (y + size, z + 0.006), (y + size * 1.9, z - 0.008), (y + size * 0.7, z - 0.012)], 0.006, "obsidian", 0.0028, "amber")
    return b.finish(-0.015)


def greatsword_pulse():
    b = Design("greatsword_pulse")
    b.wrap(-0.23, 0.07, 0.0152, "ink", "ash", 15)
    b.block((-0.275, -0.228), (-0.028, 0.028), 0.0215, "shell", 0.006)
    b.block((-0.263, -0.243), (-0.0297, 0.0297), 0.0226, "lime", 0.002, lean=0.005)
    b.plate([(-0.275, -0.018), (-0.302, -0.018), (-0.302, 0.018), (-0.275, 0.018)], 0.008, "ink", 0.003, "ash", holes=[[(-0.276, -0.009), (-0.293, -0.009), (-0.293, 0.009), (-0.276, 0.009)]])
    # A dark spine, a heavy white cutting plate on it, and a bright channel between them.
    b.plate([(0.2, -0.062), (0.2, 0.04), (1.12, 0.04), (1.2, -0.01), (1.16, -0.06), (0.98, -0.06), (0.95, -0.046), (0.7, -0.046), (0.67, -0.062)], 0.0095, "ink", 0.004, "ash")
    b.plate([(0.3, 0.016), (0.3, 0.072), (0.33, 0.082), (0.62, 0.082), (0.64, 0.094), (1.08, 0.094), (1.3, -0.035), (1.27, -0.056), (1.185, -0.056), (1.11, 0.03), (0.86, 0.03), (0.84, 0.016)], 0.0125, ("shell", "shell", 0, 1), 0.0175, ("violet", "lilac", 0.3, 1.2), rim=0.001)
    b.plate([(0.33, 0.076), (0.61, 0.076), (0.63, 0.088), (1.075, 0.088), (1.1, 0.074), (0.64, 0.074), (0.62, 0.064), (0.33, 0.064)], 0.0075, "white", 0.0006)
    b.block((0.32, 1.1), (-0.003, 0.0115), 0.0112, "lime", 0.002)
    for i in range(5):
        b.block((0.44 + i * 0.13, 0.456 + i * 0.13), (-0.012, 0.022), 0.0128, "ash", 0.002, lean=0.01)
    b.stripes((0.73, 0.94), (-0.041, -0.018), 6, 0.0106, "lime")
    b.label("PULSE-07", 0.355, 0.0355, 0.034, 0.01285, "ink")
    b.label("CAUTION: HOT EDGE", 0.87, 0.052, 0.0165, 0.01285, "violet")
    b.block((0.98, 1.12), (-0.05, -0.02), 0.0125, "shell", 0.003, lean=0.022)
    b.label("07", 1.02, -0.0465, 0.03, 0.01285, "violet")
    # The motor: a drum in a shell, a carry bar, and three thrusters on the back.
    b.plate([(0.06, -0.07), (0.06, 0.05), (0.09, 0.084), (0.27, 0.084), (0.318, 0.05), (0.318, 0.0), (0.3, -0.03), (0.3, -0.06), (0.28, -0.08), (0.09, -0.08)], 0.023, "shell", 0.006, holes=[circle(0.178, 0.004, 0.05, 28)])
    b.plate(circle(0.178, 0.004, 0.049, 28), 0.0185, "ink", 0.004, "ash")
    b.plate(circle(0.178, 0.004, 0.039, 28), 0.0225, "violet", 0.003, holes=[circle(0.178, 0.004, 0.0285, 28)])
    for i in range(6):
        a = math.radians(i * 60 + 15)
        b.plate(circle(0.178 + math.cos(a) * 0.0335, 0.004 + math.sin(a) * 0.0335, 0.0032, 6), 0.0238, "shell", 0.0006)
    b.plate(circle(0.178, 0.004, 0.0215, 6), 0.0245, "ash", 0.004)
    b.plate(circle(0.178, 0.004, 0.0125, 16), 0.0262, "lime", 0.003)
    b.block((0.066, 0.092), (-0.06, 0.046), 0.0242, "ink", 0.0015)
    for i in range(5):
        b.plate([(0.068, -0.054 + i * 0.02), (0.09, -0.044 + i * 0.02), (0.09, -0.034 + i * 0.02), (0.068, -0.044 + i * 0.02)], 0.025, "lime", 0.0006)
    b.plate([(0.24, 0.08), (0.262, 0.112), (0.39, 0.112), (0.42, 0.08)], 0.0095, "ink", 0.0035, "ash", holes=[[(0.265, 0.083), (0.276, 0.1), (0.38, 0.1), (0.392, 0.083)]])
    for y in (0.325, 0.39, 0.455):
        b.block((y, y + 0.05), (-0.082, -0.05), 0.0165, "shell", 0.004, lean=0.016)
        b.block((y - 0.004, y + 0.006), (-0.079, -0.056), 0.0125, "lime", 0.001, lean=0.012)
    return b.finish(-0.015)


def spear_pulse():
    """A cable lance: a dark mast in white clips, and a white cutter plate for a head."""
    b = Design("spear_pulse")
    b.tube([(-0.62, 0.0135), (0.94, 0.0135)], "ink", sides=12)
    b.wrap(-0.52, -0.3, 0.0137, "ink", "ash", 11)
    b.wrap(-0.06, 0.24, 0.0137, "ink", "ash", 15)
    b.plate([(-0.72, -0.003), (-0.6, -0.021), (-0.575, -0.021), (-0.575, 0.021), (-0.6, 0.021), (-0.72, 0.003)], 0.0165, "shell", 0.005)
    b.block((-0.603, -0.587), (-0.0222, 0.0222), 0.0172, "lime", 0.0015)
    for y in (-0.24, 0.34, 0.62):
        b.tube([(y, 0.0138), (y + 0.004, 0.0182), (y + 0.034, 0.0182), (y + 0.038, 0.0138)], "shell", sides=8, flat=True)
        b.tube([(y + 0.046, 0.0146), (y + 0.056, 0.0146)], "lime", sides=8, flat=True)
    # The socket holds the plate like the cutter's rail: white shell, a dial, and warning stripes.
    b.plate([(0.86, -0.02), (0.86, 0.02), (0.9, 0.036), (1.06, 0.036), (1.1, 0.018), (1.1, -0.018), (1.06, -0.036), (0.9, -0.036)], 0.0185, "shell", 0.005)
    b.block((0.895, 0.925), (-0.0365, 0.0365), 0.0192, "violet", 0.002)
    b.plate(circle(0.975, 0.0, 0.018, 20), 0.0205, "ink", 0.003, "ash")
    b.plate(circle(0.975, 0.0, 0.009, 16), 0.0218, "lime", 0.002)
    b.stripes((1.01, 1.055), (-0.026, 0.026), 3, 0.0192, "lime", 0.4)
    b.plate([(1.07, -0.03), (1.07, 0.03), (1.14, 0.052), (1.22, 0.046), (1.4, 0.002), (1.4, -0.002), (1.24, -0.032), (1.14, -0.032)], 0.0065, ("steel", "shell", 1.07, 1.25), 0.013, ("lilac", "white", 1.1, 1.35), rim=0.0007)
    b.plate([(1.06, -0.012), (1.06, 0.012), (1.2, 0.012), (1.25, 0.0), (1.2, -0.012)], 0.0095, "ink", 0.003, "ash")
    b.block((1.1, 1.19), (-0.003, 0.003), 0.0102, "lime", 0.0008)
    b.plate([(1.0, 0.034), (1.09, 0.034), (1.13, 0.085), (1.09, 0.074), (1.03, 0.046)], 0.006, "violet", 0.0025, "lilac")
    b.plate([(1.0, -0.034), (1.09, -0.034), (1.12, -0.064), (1.08, -0.058), (1.03, -0.043)], 0.006, "violet", 0.0025, "lilac")
    return b.finish(0.42)


def magazine(gun, forward, body, base, slot, parts):
    """The part a reload takes out: the same size and slant as the display gun's, in the design's colors."""
    b = Design("magazine_" + gun.name)
    b.box(*body[:3], parts[0], slant=body[3])
    b.box(*base, parts[1], cut=0.002)
    b.box(*slot, parts[2], slant=body[3], cut=0.0005)
    b.finish(forward).parent = gun
    return gun


def grip(b, back, front, low, high, slant, half, paint, edge, inlay, line):
    """The block the hand closes on, a millimetre or two softer than a plain box, with a raised panel."""
    def at(y, z):
        return (y + slant * (high - z), z)
    span = high - low
    b.plate([at(front, high), at(back, high), at(back + 0.0015, low + span * 0.62), at(back, low + span * 0.3), at(back - 0.003, low), at(front + 0.002, low),
             at(front - 0.001, low + span * 0.16), at(front + 0.0006, low + span * 0.34), at(front - 0.0012, low + span * 0.5), at(front + 0.0006, low + span * 0.68)], half, paint, 0.0035, edge)
    b.plate([at(back + 0.007, high - span * 0.2), at(back + 0.007, low + span * 0.12), at(front - 0.013, low + span * 0.08), at(front - 0.007, low + span * 0.3), at(front - 0.007, high - span * 0.26)], half + 0.0006, inlay, 0.0006)
    for i in range(5):
        z = low + span * (0.18 + 0.11 * i)
        b.plate([at(back + 0.01, z), at(front - 0.0105, z + 0.006), at(front - 0.0105, z + 0.009), at(back + 0.01, z + 0.003)], half + 0.001, line, 0.0003)


def trigger(b, front, low, top, paint, half):
    """A guard with a curved front and the trigger inside it."""
    b.plate([(0.022, top), (0.0225, low)] + smooth([(0.046, low - 0.001), (front - 0.004, low + 0.004), (front + 0.001, top - 0.012), (front + 0.004, top)], 4), half, paint, 0.0012,
            holes=[[(0.0265, top - 0.002), (0.027, low + 0.0045)] + smooth([(0.045, low + 0.0038), (front - 0.0075, low + 0.008), (front - 0.004, top - 0.012), (front - 0.003, top - 0.002)], 4)])
    b.plate(smooth([(0.038, top), (0.036, (top + low) / 2 + 0.003), (0.0405, low + 0.01)], 4) + smooth([(0.0445, low + 0.011), (0.0415, (top + low) / 2 + 0.004), (0.045, top)], 4), half * 0.7, paint, 0.0008)


def pistol_base(b, *paints):
    grip(b, -0.028, 0.024, -0.075, 0.038, -0.22, 0.014, *paints[:4])
    trigger(b, 0.064, 0.0045, 0.036, paints[4], 0.0042)


def rifle_base(b, *paints):
    grip(b, -0.03, 0.022, -0.08, 0.034, -0.25, 0.015, *paints[:4])
    trigger(b, 0.062, 0.0, 0.034, paints[4], 0.0045)
    b.box((-0.021, 0.021), (0.17, 0.36), (0.034, 0.06), paints[5])


PISTOL_MAG = ((-0.0095, 0.0095), (-0.018, 0.014), (-0.076, 0.03), -0.22)
PISTOL_FLOOR = ((-0.0125, 0.0125), (-0.049, 0.002), (-0.084, -0.0755))
PISTOL_SLOT = ((-0.0102, 0.0102), (-0.008, 0.002), (-0.06, 0.01))
RIFLE_MAG = ((-0.013, 0.013), (0.07, 0.125), (-0.09, 0.05), 0.18)
RIFLE_FLOOR = ((-0.0155, 0.0155), (0.09, 0.151), (-0.098, -0.089))
RIFLE_SLOT = ((-0.0137, 0.0137), (0.09, 0.102), (-0.075, 0.02))


def pistol_breeze():
    b = Design("pistol_breeze")
    pistol_base(b, "navy", "gold", "ivory", "gold", "gold")
    # A lit crystal barrel floats in a gold cage; the frame sweeps back into a wing.
    b.tube([(0.02, 0.0095), (0.05, 0.0115), (0.19, 0.0085), (0.225, 0.001)], ("deep", "aqua", 0.03, 0.17), z=0.068, sides=6, flat=True)
    b.tube([(0.03, 0.004), (0.19, 0.0015)], "white", z=0.0785, sides=6)
    b.plate(smooth([(-0.05, 0.035), (0.03, 0.0325), (0.1, 0.034), (0.16, 0.043), (0.215, 0.06)]) + smooth([(0.16, 0.0565), (0.1, 0.053), (0.03, 0.054), (-0.045, 0.056)]), 0.0135, "ivory", 0.0038, "gold")
    b.plate(smooth([(0.0, 0.088), (0.08, 0.0855), (0.16, 0.0835), (0.222, 0.0775)]) + smooth([(0.18, 0.0925), (0.1, 0.0985), (0.03, 0.1005), (0.0, 0.098)]), 0.0085, "ivory", 0.003, "gold")
    b.plate([(-0.05, 0.05), (0.034, 0.05), (0.05, 0.062), (0.042, 0.078), (0.056, 0.092), (0.03, 0.101), (-0.02, 0.1), (-0.05, 0.084), (-0.06, 0.066)], 0.0165, "ivory", 0.0048, "gold")
    for y in (0.085, 0.13, 0.17):
        b.hoop(y, 0.0165 - (y - 0.085) * 0.03, 0.0028, 0.007, "gold", z=0.069)
    b.gem(-0.002, 0.075, 0.0118, 0.0185, "mint", "gold", sides=8)
    for angle, length, width, half in ((172, 0.088, 0.0125, 0.0105), (150, 0.07, 0.0105, 0.0085), (128, 0.05, 0.0085, 0.0065)):
        b.plate(sweep((-0.035, 0.078), angle, length, width, -26), half, "ivory", 0.0025, "gold")
        b.plate(sweep((-0.045, 0.08), angle - 2, length * 0.62, width * 0.34, -20), half + 0.0009, "aqua", 0.0008)
    b.plate(sweep((-0.03, 0.044), 4, 0.15, 0.004, 8), 0.0144, ("sky", "aqua", 0, 0.12), 0.0008)
    b.plate(sweep((0.16, 0.09), 62, 0.026, 0.005, -40, leaf=False), 0.003, "gold", 0.001)
    b.plate([(0.246, 0.0675), (0.254, 0.0735), (0.272, 0.0675), (0.254, 0.0615)], 0.005, "mint", 0.0028)
    return magazine(b.finish(0.008), 0.008, PISTOL_MAG, PISTOL_FLOOR, PISTOL_SLOT, ("sky", "gold", "mint"))


def pistol_ember():
    b = Design("pistol_ember")
    pistol_base(b, "crimson", "obsidian", "obsidian", "fang", "fang")
    # A beast with the barrel in its throat: skull, jaws, and a hot drum behind the teeth.
    b.plate([(-0.05, 0.034), (0.07, 0.034), (0.086, 0.022), (0.15, 0.02), (0.222, 0.036), (0.19, 0.045), (0.16, 0.053), (-0.055, 0.055)], 0.0155, "obsidian", 0.0045, "crimson")
    b.plate([(-0.066, 0.058), (-0.05, 0.05), (0.02, 0.05), (0.03, 0.06), (0.03, 0.088), (0.085, 0.079), (0.18, 0.074), (0.236, 0.06), (0.222, 0.08), (0.17, 0.094), (0.09, 0.1), (0.03, 0.112), (-0.03, 0.108), (-0.062, 0.088)], 0.0175, "obsidian", 0.0055, "crimson")
    b.tube([(0.03, 0.0105), (0.196, 0.0105), (0.2, 0.0085)], ("hot", "amber", 0.06, 0.2), z=0.0635, sides=8, flat=True)
    b.tube([(0.034, 0.0185), (0.04, 0.021), (0.074, 0.021), (0.08, 0.0185)], "fang", z=0.066, sides=8, flat=True)
    b.tube([(0.046, 0.0218), (0.068, 0.0218)], "obsidian", z=0.066, sides=8, flat=True)
    for i in range(4):
        b.plate(sweep((0.108 + i * 0.026, 0.0835 - i * 0.0025), -68, 0.02, 0.0062, 22, leaf=False), 0.0135, "fang", 0.0015)
        b.plate(sweep((0.12 + i * 0.024, 0.044 + i * 0.0005), 66, 0.0165, 0.0055, -18, leaf=False), 0.0125, "fang", 0.0015)
    b.plate([(0.09, 0.0875), (0.112, 0.097), (0.142, 0.0875), (0.115, 0.0855)], 0.0186, "amber", 0.0016, "hot")
    b.plate(sweep((0.07, 0.1), 152, 0.12, 0.0135, 22, leaf=False), 0.0125, "fang", 0.004)
    b.plate(sweep((0.02, 0.102), 158, 0.09, 0.0105, 34, leaf=False), 0.0095, "obsidian", 0.003, "crimson")
    b.plate([(-0.05, 0.062), (-0.03, 0.082), (0.012, 0.09), (0.02, 0.074), (0.004, 0.062)], 0.0188, "crimson", 0.002)
    b.plate(flames(-0.044, 0.004, 3, 0.064, 0.085) + [(0.004, 0.0635), (-0.044, 0.0635)], 0.0196, "amber", 0.0006)
    b.plate(sweep((-0.03, 0.0445), -2, 0.14, 0.0042, -3), 0.0163, "fang", 0.0008)
    return magazine(b.finish(0.008), 0.008, PISTOL_MAG, PISTOL_FLOOR, PISTOL_SLOT, ("obsidian", "fang", "amber"))


def pistol_pulse():
    b = Design("pistol_pulse")
    pistol_base(b, "ink", "ash", "ink", "lime", "ink")
    # A chunky machine: white shell, split rails over a lit coil, and a fat black muzzle.
    b.plate([(-0.046, 0.034), (0.13, 0.034), (0.14, 0.028), (0.19, 0.028), (0.196, 0.036), (0.196, 0.051), (-0.052, 0.051)], 0.0145, "ink", 0.003, "ash")
    b.plate([(-0.066, 0.052), (0.07, 0.052), (0.092, 0.068), (0.092, 0.084), (0.076, 0.102), (-0.04, 0.102), (-0.066, 0.086)], 0.0185, "shell", 0.0048)
    b.plate([(0.086, 0.081), (0.176, 0.081), (0.19, 0.089), (0.176, 0.101), (0.08, 0.101)], 0.0135, "shell", 0.0035)
    b.tube([(0.08, 0.0072), (0.186, 0.0072)], "lime", z=0.0665)
    for i in range(5):
        b.tube([(0.096 + i * 0.0165, 0.0112), (0.103 + i * 0.0165, 0.0112)], "violet", z=0.0665, sides=8, flat=True)
    b.block((0.178, 0.212), (0.024, 0.104), 0.0165, "ink", 0.0045, "ash", lean=0.005)
    b.block((0.21, 0.217), (0.055, 0.078), 0.009, "lime", 0.0015)
    for i in range(3):
        b.block((0.186, 0.207), (0.034 + i * 0.0235, 0.0405 + i * 0.0235), 0.0174, "lime", 0.0008, lean=0.0025)
    b.plate([(-0.06, 0.06), (-0.034, 0.06), (-0.022, 0.095), (-0.04, 0.095), (-0.06, 0.081)], 0.0194, "violet", 0.0015)
    b.stripes((-0.022, 0.05), (0.056, 0.0645), 6, 0.0193, "ink")
    b.label("07", -0.012, 0.0695, 0.034, 0.01875, "ink")
    b.label("PULSE", 0.032, 0.0745, 0.0105, 0.01875, "violet")
    b.block((0.034, 0.066), (0.0855, 0.0905), 0.0193, "lime", 0.0008, lean=0.003)
    # An open sight frame on top.
    b.plate([(-0.03, 0.1), (-0.022, 0.126), (0.03, 0.126), (0.046, 0.1)], 0.0105, "ink", 0.003, "ash", holes=[[(-0.019, 0.103), (-0.014, 0.118), (0.024, 0.118), (0.033, 0.103)]])
    b.plate(circle(0.005, 0.1105, 0.0045, 12), 0.004, "lime", 0.001)
    b.block((-0.02, 0.09), (0.0395, 0.0455), 0.0151, "violet", 0.0008, lean=0.003)
    return magazine(b.finish(0.008), 0.008, PISTOL_MAG, PISTOL_FLOOR, PISTOL_SLOT, ("violet", "lime", "lime"))


def rifle_breeze():
    b = Design("rifle_breeze")
    rifle_base(b, "navy", "gold", "ivory", "gold", "gold", "ivory")
    # Two ivory arms hold a crystal lance; the stock is a folded wing.
    b.plate(smooth([(-0.1, 0.04), (-0.02, 0.031), (0.08, 0.03), (0.18, 0.036)]) + [(0.2, 0.062), (0.18, 0.094)] + smooth([(0.12, 0.103), (0.0, 0.104), (-0.09, 0.09), (-0.125, 0.066)]), 0.0225, "ivory", 0.007, "gold")
    b.tube([(0.17, 0.014), (0.22, 0.0165), (0.52, 0.0115), (0.63, 0.001)], ("deep", "aqua", 0.2, 0.55), z=0.076, sides=6, flat=True)
    b.tube([(0.2, 0.0045), (0.5, 0.0018)], "white", z=0.0905, sides=6)
    b.plate(smooth([(0.17, 0.038), (0.3, 0.036), (0.4, 0.04), (0.5, 0.052), (0.6, 0.072)]) + smooth([(0.5, 0.0635), (0.4, 0.058), (0.3, 0.057), (0.17, 0.06)]), 0.0175, "ivory", 0.0045, "gold")
    b.plate(smooth([(0.165, 0.098), (0.3, 0.0965), (0.42, 0.0935), (0.545, 0.084)]) + smooth([(0.45, 0.106), (0.35, 0.113), (0.25, 0.1145), (0.165, 0.108)]), 0.0125, "ivory", 0.004, "gold")
    for y, r in ((0.25, 0.024), (0.4, 0.0215), (0.47, 0.0185)):
        b.hoop(y, r, 0.0035, 0.01, "gold", z=0.077)
    b.hoop(0.548, 0.036, 0.0026, 0.007, "mint", z=0.077, sides=32)
    b.plate(sweep((-0.09, 0.054), 14, 0.26, 0.0095, -20), 0.0236, ("sky", "aqua", -0.05, 0.16), 0.0012)
    b.plate(sweep((-0.08, 0.044), -3, 0.24, 0.0035, 8), 0.0236, "gold", 0.0008)
    b.gem(0.035, 0.082, 0.0125, 0.0255, "mint", "gold", sides=8)
    # Stock: a spine to the shoulder with feathers under it.
    b.plate([(-0.09, 0.05)] + smooth([(-0.15, 0.052), (-0.22, 0.036), (-0.262, -0.018)]) + smooth([(-0.284, -0.02), (-0.276, 0.04), (-0.284, 0.094)]) + smooth([(-0.22, 0.092), (-0.15, 0.088), (-0.09, 0.09)]), 0.0165, "ivory", 0.0055, "gold")
    for y, length, half in ((-0.115, 0.115, 0.0125), (-0.15, 0.092, 0.0105), (-0.185, 0.068, 0.0085)):
        b.plate(sweep((y, 0.052), 212, length, 0.0135, 22), half, "ivory", 0.0032, "gold")
        b.plate(sweep((y - 0.01, 0.046), 212, length * 0.62, 0.0045, 16), half + 0.0011, "aqua", 0.0008)
    b.plate(sweep((-0.12, 0.074), 178, 0.13, 0.0065, 4), 0.0174, ("aqua", "sky", -0.25, -0.12), 0.001)
    # A sight of two rings with a lens held between them.
    for y in (-0.012, 0.075):
        b.hoop(y, 0.0165, 0.0035, 0.009, "gold", z=0.136)
        b.plate(smooth([(y - 0.006, 0.1), (y + 0.001, 0.11), (y - 0.001, 0.121)], 4) + smooth([(y + 0.01, 0.121), (y + 0.008, 0.11), (y + 0.015, 0.1)], 4), 0.006, "gold", 0.002)
    b.tube([(-0.006, 0.0135), (0.035, 0.0105), (0.08, 0.0135)], ("sky", "aqua", 0, 0.08), z=0.136)
    return magazine(b.finish(0.008), 0.008, RIFLE_MAG, RIFLE_FLOOR, RIFLE_SLOT, ("sky", "gold", "mint"))


def rifle_ember():
    b = Design("rifle_ember")
    rifle_base(b, "crimson", "obsidian", "obsidian", "fang", "fang", "obsidian")
    # A dragon along the gun: spined back, ribs over a hot barrel, open jaws at the muzzle.
    b.plate([(-0.12, 0.038), (0.17, 0.03), (0.195, 0.05), (0.18, 0.102), (0.13, 0.118), (-0.03, 0.114), (-0.08, 0.1), (-0.125, 0.092)], 0.0238, "obsidian", 0.007, "crimson")
    b.tube([(0.17, 0.0135), (0.58, 0.0125), (0.6, 0.009)], ("hot", "amber", 0.2, 0.6), z=0.077, sides=8, flat=True)
    for i in range(6):
        y = 0.196 + i * 0.046
        b.plate(sweep((y, 0.106 - i * 0.002), -62, 0.05, 0.0105, -26, leaf=False), 0.0205 - i * 0.0008, "obsidian", 0.003, "crimson")
    b.plate([(0.17, 0.1), (0.47, 0.092), (0.5, 0.1), (0.46, 0.108), (0.17, 0.116)], 0.0145, "obsidian", 0.004, "crimson")
    b.plate([(0.35, 0.036), (0.35, 0.056), (0.48, 0.062), (0.5, 0.052), (0.46, 0.044)], 0.0165, "obsidian", 0.005, "crimson")
    b.plate([(0.47, 0.09), (0.5, 0.084), (0.6, 0.088), (0.66, 0.076), (0.64, 0.1), (0.585, 0.116), (0.52, 0.118), (0.47, 0.11)], 0.0188, "obsidian", 0.0055, "fang")
    b.plate([(0.47, 0.066), (0.5, 0.068), (0.585, 0.062), (0.645, 0.066), (0.61, 0.046), (0.54, 0.038), (0.47, 0.046)], 0.0178, "obsidian", 0.005, "fang")
    for i in range(3):
        b.plate(sweep((0.555 + i * 0.027, 0.09 - i * 0.001), -72, 0.02, 0.0068, 18, leaf=False), 0.0145, "fang", 0.0018)
        b.plate(sweep((0.545 + i * 0.027, 0.0625), 70, 0.016, 0.006, -18, leaf=False), 0.0135, "fang", 0.0018)
    b.plate([(0.51, 0.1), (0.53, 0.111), (0.565, 0.1), (0.535, 0.0965)], 0.02, "amber", 0.002, "hot")
    b.plate(sweep((0.52, 0.113), 146, 0.105, 0.0115, 26, leaf=False), 0.0125, "fang", 0.0035)
    for i in range(5):
        b.plate(sweep((0.155 - i * 0.052, 0.112 - max(0, i - 3) * 0.006), 128, 0.05 - i * 0.004, 0.0135, 28, leaf=False), 0.0085, "fang" if i % 2 else "crimson", 0.0028)
    b.plate([(-0.085, 0.05), (0.13, 0.046), (0.155, 0.066), (0.12, 0.096), (-0.05, 0.094), (-0.09, 0.076)], 0.0248, "crimson", 0.003)
    b.plate([(0.115, 0.053), (-0.075, 0.056)] + flames(-0.075, 0.085, 5, 0.062, 0.093), 0.0258, ("amber", "hot", -0.08, 0.12), 0.001)
    # The tail curls into the shoulder.
    b.plate([(-0.11, 0.046), (-0.17, 0.036), (-0.215, -0.012), (-0.282, -0.024), (-0.27, 0.036), (-0.284, 0.096), (-0.2, 0.098), (-0.16, 0.09), (-0.11, 0.09)], 0.0175, "obsidian", 0.006, "crimson",
            holes=[[(-0.175, 0.07), (-0.248, 0.072), (-0.238, 0.03), (-0.212, 0.026)]])
    b.plate(sweep((-0.17, 0.092), 164, 0.105, 0.0125, 30, leaf=False), 0.0115, "fang", 0.0035)
    b.gem(-0.222, 0.055, 0.0095, 0.0085, "amber", sides=4, stretch=1.2)
    b.plate(sweep((-0.17, 0.03), 224, 0.075, 0.0095, -30, leaf=False), 0.0188, "fang", 0.0028)
    return magazine(b.finish(0.008), 0.008, RIFLE_MAG, RIFLE_FLOOR, RIFLE_SLOT, ("obsidian", "fang", "amber"))


def rifle_pulse():
    b = Design("rifle_pulse")
    rifle_base(b, "ink", "ash", "ink", "lime", "ink", "ink")
    b.plate([(-0.1, 0.034), (0.17, 0.03), (0.19, 0.06), (0.19, 0.09), (-0.1, 0.09)], 0.0205, "ink", 0.003, "ash")
    b.plate([(-0.12, 0.052), (-0.05, 0.052), (-0.034, 0.042), (0.06, 0.042), (0.076, 0.054), (0.2, 0.054), (0.236, 0.076), (0.212, 0.108), (-0.095, 0.108), (-0.128, 0.084)], 0.0248, "shell", 0.006)
    # Split rails with a lit coil between them, and a drum brake at the end.
    b.plate([(0.36, 0.034), (0.55, 0.034), (0.57, 0.046), (0.55, 0.058), (0.36, 0.058)], 0.0165, "shell", 0.004)
    b.plate([(0.22, 0.088), (0.55, 0.088), (0.575, 0.1), (0.55, 0.116), (0.3, 0.116), (0.285, 0.108), (0.205, 0.108)], 0.0175, "shell", 0.0045)
    b.tube([(0.2, 0.0085), (0.6, 0.0085)], "lime", z=0.0735)
    for i in range(8):
        y = 0.246 + i * 0.041
        b.tube([(y, 0.0132), (y + 0.017, 0.0132)], "violet", z=0.0735, sides=8, flat=True)
    b.block((0.552, 0.604), (0.03, 0.118), 0.0195, "ink", 0.0055, "ash", lean=0.006)
    b.block((0.6, 0.632), (0.052, 0.095), 0.0145, "ink", 0.004, "ash")
    b.block((0.63, 0.636), (0.064, 0.083), 0.008, "lime", 0.0015)
    for i in range(3):
        b.block((0.564, 0.596), (0.043 + i * 0.0235, 0.051 + i * 0.0235), 0.0205, "lime", 0.0008, lean=0.003)
    b.stripes((0.315, 0.52), (0.094, 0.109), 7, 0.0182, "ink")
    b.stripes((0.385, 0.53), (0.04, 0.052), 5, 0.0172, "violet")
    b.label("PULSE-07", -0.045, 0.0665, 0.032, 0.02505, "ink")
    b.label("KEEP CLEAR", 0.115, 0.0935, 0.0095, 0.02505, "violet")
    b.plate([(-0.118, 0.06), (-0.066, 0.06), (-0.05, 0.1), (-0.092, 0.1), (-0.118, 0.081)], 0.0256, "violet", 0.0015)
    b.block((-0.02, 0.05), (0.0485, 0.0545), 0.0257, "lime", 0.0008, lean=0.004)
    b.plate([(0.14, 0.061), (0.196, 0.061), (0.216, 0.0755), (0.204, 0.088), (0.156, 0.088)], 0.0257, "ink", 0.0015)
    b.stripes((0.15, 0.19), (0.065, 0.084), 3, 0.0264, "lime", 0.6)
    # Carry handle with the sight in its opening.
    b.plate([(-0.07, 0.105), (-0.034, 0.158), (0.13, 0.158), (0.176, 0.105)], 0.0115, "ink", 0.004, "ash", holes=[[(-0.034, 0.112), (-0.014, 0.143), (0.118, 0.143), (0.144, 0.112)]])
    b.block((0.0, 0.1), (0.154, 0.166), 0.0145, "shell", 0.003, lean=0.004)
    b.block((0.03, 0.082), (0.157, 0.1625), 0.0152, "lime", 0.0008, lean=0.002)
    # A stock on two struts, its pad where the shoulder expects it.
    b.block((-0.23, -0.1), (0.072, 0.086), 0.0095, "ash", 0.002)
    b.plate([(-0.1, 0.036), (-0.1, 0.052), (-0.225, 0.01), (-0.225, -0.006)], 0.0085, "ash", 0.002)
    b.plate([(-0.28, -0.024), (-0.284, 0.092), (-0.27, 0.106), (-0.175, 0.106), (-0.175, 0.066), (-0.214, 0.05), (-0.214, -0.014), (-0.23, -0.028)], 0.0182, "shell", 0.005)
    b.block((-0.29, -0.276), (-0.02, 0.092), 0.0165, "ink", 0.003)
    b.block((-0.262, -0.246), (-0.012, 0.094), 0.0192, "lime", 0.0008)
    b.label("07", -0.232, 0.071, 0.026, 0.01845, "ink")
    return magazine(b.finish(0.008), 0.008, RIFLE_MAG, RIFLE_FLOOR, RIFLE_SLOT, ("violet", "lime", "lime"))


def sniper_pulse():
    """A long coil gun. Grip, trigger, support, stock, and magazine are the rifle's, so its clips fit."""
    b = Design("sniper_pulse")
    rifle_base(b, "ink", "ash", "ink", "lime", "ink", "ink")
    b.plate([(-0.1, 0.034), (0.17, 0.03), (0.2, 0.06), (0.2, 0.094), (-0.1, 0.094)], 0.0205, "ink", 0.003, "ash")
    # The receiver: one long slanted shell, open above the coils.
    b.plate([(-0.13, 0.05), (-0.05, 0.05), (-0.034, 0.042), (0.06, 0.042), (0.076, 0.054), (0.3, 0.054), (0.342, 0.08), (0.318, 0.116),
             (0.1, 0.116), (0.086, 0.108), (-0.03, 0.108), (-0.044, 0.116), (-0.1, 0.116), (-0.138, 0.088)], 0.0258, "shell", 0.006)
    b.plate([(0.112, 0.061), (0.296, 0.061), (0.32, 0.08), (0.306, 0.1), (0.14, 0.1)], 0.0268, "ink", 0.0015)
    b.stripes((0.146, 0.292), (0.066, 0.095), 6, 0.0276, "lime", 0.6)
    b.label("LANCE-08", -0.068, 0.0665, 0.03, 0.02605, "ink")
    b.plate([(-0.126, 0.06), (-0.082, 0.06), (-0.062, 0.106), (-0.104, 0.106), (-0.126, 0.086)], 0.0266, "violet", 0.0015)
    # Two rails that part towards the muzzle, with a lit core and seven coils between them.
    b.plate([(0.3, 0.03), (0.76, 0.034), (0.98, 0.026), (1.03, 0.034), (1.0, 0.05), (0.74, 0.054), (0.32, 0.056)], 0.0165, "shell", 0.004)
    b.plate([(0.3, 0.092), (0.74, 0.094), (1.0, 0.098), (1.06, 0.112), (1.02, 0.126), (0.78, 0.118), (0.32, 0.12)], 0.0175, "shell", 0.0045)
    b.plate([(0.42, 0.112), (0.7, 0.11), (0.72, 0.124), (0.68, 0.132), (0.45, 0.132)], 0.0125, "ink", 0.003, "ash")
    b.tube([(0.28, 0.0085), (1.05, 0.0085)], "lime", z=0.0745)
    for i in range(7):
        y = 0.37 + i * 0.088
        b.tube([(y, 0.0125), (y + 0.006, 0.0185), (y + 0.032, 0.0185), (y + 0.038, 0.0125)], "ink", z=0.0745, sides=10, flat=True)
        b.tube([(y + 0.012, 0.0197), (y + 0.026, 0.0197)], "violet", z=0.0745, sides=10, flat=True)
    b.stripes((0.8, 0.97), (0.101, 0.113), 6, 0.0182, "ink")
    b.stripes((0.44, 0.66), (0.0375, 0.0495), 7, 0.0172, "violet")
    b.label("KEEP CLEAR", 0.505, 0.1175, 0.0095, 0.0128, "lilac")
    # The muzzle: a slotted brake with a lit mouth.
    b.block((0.985, 1.075), (0.044, 0.104), 0.0205, "ink", 0.006, "ash", lean=0.008)
    for i in range(3):
        b.block((1.0 + i * 0.022, 1.01 + i * 0.022), (0.052, 0.096), 0.0214, "lime", 0.0008, lean=0.006)
    b.block((1.072, 1.092), (0.058, 0.092), 0.0145, "shell", 0.004)
    b.block((1.09, 1.096), (0.067, 0.083), 0.0085, "lime", 0.0015)
    # A folded stand under the rails.
    b.block((0.37, 0.41), (0.008, 0.036), 0.012, "ink", 0.003, "ash")
    for side in (1, -1):
        b.plate([(0.38, 0.008), (0.4, 0.022), (0.665, 0.026), (0.69, 0.02), (0.67, 0.012)], 0.0042, "ash", 0.0015, x=side * 0.012)
        b.block((0.655, 0.695), (0.01, 0.028), 0.0055, "lime", 0.001, lean=0.004) if side > 0 else None
    # The scope on two mounts: a tube that opens into a bell, lit glass at both ends.
    for y in (0.0, 0.15):
        b.plate([(y, 0.106), (y + 0.044, 0.106), (y + 0.036, 0.15), (y + 0.008, 0.15)], 0.0125, "ink", 0.003, "ash")
    b.tube([(-0.075, 0.021), (-0.068, 0.0245), (-0.03, 0.0245), (-0.015, 0.0185), (0.17, 0.0185), (0.21, 0.031), (0.285, 0.033), (0.292, 0.03)], "ink", z=0.168, sides=16)
    b.tube([(-0.052, 0.0262), (-0.04, 0.0262)], "lime", z=0.168, sides=16)
    b.tube([(0.225, 0.0345), (0.262, 0.0352)], "shell", z=0.168, sides=16)
    b.tube([(0.268, 0.0352), (0.276, 0.0352)], "lime", z=0.168, sides=16)
    b.tube([(0.2915, 0.0255), (0.2935, 0.0255)], "violet", z=0.168, sides=16)
    b.tube([(0.2934, 0.012), (0.2945, 0.012)], "mint", z=0.168, x=0.006, sides=12)
    b.tube([(-0.0765, 0.017), (-0.0745, 0.017)], "lime", z=0.168, sides=16)
    b.block((0.06, 0.1), (0.182, 0.202), 0.0125, "shell", 0.003, lean=0.004)
    b.block((0.066, 0.096), (0.2, 0.205), 0.009, "lime", 0.001, lean=0.002)
    b.block((0.062, 0.098), (0.155, 0.181), 0.027, "ink", 0.004, "ash")
    # An open stock with a cheek rest; its pad stays where the shoulder expects it.
    b.plate([(-0.12, 0.054), (-0.13, 0.09), (-0.19, 0.102), (-0.284, 0.102), (-0.288, -0.028), (-0.24, -0.034), (-0.2, 0.006)], 0.0182, "shell", 0.005,
            holes=[[(-0.156, 0.058), (-0.168, 0.074), (-0.24, 0.078), (-0.24, 0.0), (-0.212, 0.016)]])
    b.plate([(-0.15, 0.1), (-0.162, 0.119), (-0.256, 0.119), (-0.268, 0.1)], 0.0145, "ink", 0.004, "ash")
    b.block((-0.298, -0.284), (-0.03, 0.1), 0.0165, "ink", 0.003)
    b.block((-0.272, -0.256), (-0.022, 0.098), 0.0192, "lime", 0.0008)
    gun = magazine(b.finish(0.008), 0.008, RIFLE_MAG, RIFLE_FLOOR, RIFLE_SLOT, ("violet", "lime", "lime"))
    # The breech is a part of its own: every shot throws it back.
    b = Design("breech_sniper_pulse")
    b.plate([(-0.022, 0.1), (0.082, 0.1), (0.094, 0.112), (0.078, 0.128), (-0.012, 0.128), (-0.03, 0.114)], 0.0215, "violet", 0.004)
    b.block((-0.004, 0.066), (0.108, 0.12), 0.0224, "lime", 0.0008, lean=0.004)
    b.finish(0.008).parent = gun
    return gun


ALL = (sword_breeze, sword_ember, sword_pulse, greatsword_breeze, greatsword_ember, greatsword_pulse, spear_pulse,
       pistol_breeze, pistol_ember, pistol_pulse, rifle_breeze, rifle_ember, rifle_pulse, sniper_pulse)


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
        for part in parts:
            part.select_set(True)
        bpy.ops.export_scene.gltf(filepath=os.path.join(OUTPUT, made.name + ".glb"), use_selection=True, export_animations=False)
        print("Design %s: %d triangles" % (made.name, sum(len(f.vertices) - 2 for p in parts for f in p.data.polygons)))
        for part in reversed(parts):
            bpy.data.objects.remove(part)


if __name__ == "__main__":
    main()
