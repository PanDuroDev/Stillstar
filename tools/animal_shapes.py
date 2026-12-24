"""Shapes, skins, and paint for tools/build_animals.py.

An animal is one signed distance field: every part melts into its neighbours, so no seam or
crossing shows. The field becomes a mesh by surface nets, and the paint is a function of the
place on the body, baked into a texture. Forward is +Y and up is +Z, which Godot sees as -Z and +Y.
"""

import math
from itertools import repeat

import bmesh
import bpy
import numpy as np

FAR = 10.0


def vec(*values):
    return np.array(values, dtype=np.float32)


def unit(value):
    value = np.asarray(value, dtype=np.float32)
    return value / max(np.linalg.norm(value), 1e-9)


def smooth(low, high, value):
    t = np.clip((value - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def turn(axis, degrees):
    """A rotation matrix whose rows are the turned axes, so it takes world to local."""
    a, c, s = "xyz".index(axis), math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
    b, d = (a + 1) % 3, (a + 2) % 3
    matrix = np.eye(3, dtype=np.float32)
    matrix[b, b] = matrix[d, d] = c
    matrix[b, d], matrix[d, b] = s, -s
    return matrix


# --- Parts --------------------------------------------------------------------


class Part:
    """A distance function, how softly it melts into the rest, and the bones that move it."""

    def __init__(self, name, distance, bones, melt=0.02):
        self.name, self.distance, self.bones, self.melt = name, distance, bones, melt

    def weights(self, points):
        if isinstance(self.bones, str):
            return {self.bones: np.ones(len(points), dtype=np.float32)}
        return self.bones(points)


def ellipsoid(center, radii, matrix=None):
    center, radii = vec(*center), vec(*radii)

    def distance(p):
        q = p - center
        if matrix is not None:
            q = q @ matrix.T
        near = np.linalg.norm(q / radii, axis=1)
        steep = np.linalg.norm(q / (radii * radii), axis=1)
        return near * (near - 1) / np.maximum(steep, 1e-6)

    return distance


def _along(p, start, end):
    line = end - start
    t = np.clip(((p - start) @ line) / max(line @ line, 1e-9), 0, 1)
    return t, np.linalg.norm(p - start - t[:, None] * line, axis=1)


def chain(points, radii, flat=None):
    """A bent tube through points with a radius at each."""
    points = [vec(*point) for point in points]

    def distance(p):
        best = np.full(len(p), FAR, dtype=np.float32)
        for index in range(len(points) - 1):
            t, away = _along(p, points[index], points[index + 1])
            ease = t * t * (3 - 2 * t)
            best = np.minimum(best, away - (radii[index] * (1 - ease) + radii[index + 1] * ease))
        return best

    return distance


def chain_bones(points, names, blend=0.3):
    """Weights along a chain: each piece follows its bone and shares its ends."""
    points = [vec(*point) for point in points]

    def weights(p):
        place, nearest = np.zeros(len(p)), np.full(len(p), FAR)
        for index in range(len(points) - 1):
            t, away = _along(p, points[index], points[index + 1])
            closer = away < nearest
            place[closer], nearest[closer] = (index + t)[closer], away[closer]
        found = {}
        last = len(names) - 1
        for index, name in enumerate(names):
            rise = 1.0 if index == 0 else smooth(index - blend, index + blend, place)
            fall = 0.0 if index == last else smooth(index + 1 - blend, index + 1 + blend, place)
            found[name] = found.get(name, 0) + np.asarray(rise - fall, dtype=np.float32) * np.ones(len(p))
        return found

    return weights


def curve_points(points, steps=6, closed=False):
    """A Catmull-Rom curve through control points."""
    points = np.array(points, dtype=np.float32)
    count, found = len(points), []
    for index in range(count if closed else count - 1):
        ids = [index - 1, index, index + 1, index + 2]
        ids = [i % count for i in ids] if closed else [min(max(i, 0), count - 1) for i in ids]
        a, b, c, d = points[ids]
        for step in range(steps):
            t = step / steps
            found.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t**2 + (3 * b - a - 3 * c + d) * t**3))
    if not closed:
        found.append(points[-1])
    return np.array(found, dtype=np.float32)


def outline_distance(outline, u, v):
    """Signed distance to a closed outline: negative inside."""
    nearest, inside = np.full(len(u), 1e9, dtype=np.float32), np.zeros(len(u), dtype=bool)
    for a, b in zip(outline, np.roll(outline, -1, axis=0)):
        e = b - a
        t = np.clip(((u - a[0]) * e[0] + (v - a[1]) * e[1]) / max(e @ e, 1e-12), 0, 1)
        nearest = np.minimum(nearest, (u - a[0] - t * e[0]) ** 2 + (v - a[1] - t * e[1]) ** 2)
        crosses = (a[1] > v) != (b[1] > v)
        with np.errstate(divide="ignore", invalid="ignore"):
            inside ^= crosses & (u < (b[0] - a[0]) * (v - a[1]) / (b[1] - a[1]) + a[0])
    nearest = np.sqrt(nearest)
    return np.where(inside, -nearest, nearest)


def plate(origin, u_axis, v_axis, outline, thickness, edge=None, cup=0.0, bow=0.0, sharp=False):
    """A fin, feather fan, or ear: an outline in the plane of two axes, thick at its middle.
    cup hollows it across u, and bow bends it along v."""
    origin, u_axis = vec(*origin), unit(u_axis)
    normal = unit(np.cross(u_axis, unit(v_axis)))
    v_axis = np.cross(normal, u_axis)
    outline = np.array(outline, dtype=np.float32) if sharp else curve_points(outline, closed=True)
    edge = thickness * 0.55 if edge is None else edge
    reach = np.abs(outline).max()

    def distance(p):
        q = p - origin
        u, v, w = q @ u_axis, q @ v_axis, q @ normal
        w = w - cup * u * u / reach - bow * v * v / reach
        rim = outline_distance(outline, u, v)
        half = edge + (thickness - edge) * np.clip(-rim / (reach * 0.25), 0, 1)
        side = np.abs(w) - half
        a, b = rim + edge * 0.6, side + edge * 0.6
        return np.minimum(np.maximum(a, b), 0) + np.hypot(np.maximum(a, 0), np.maximum(b, 0)) - edge * 0.6

    return distance


def melt(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0, 1)
    return b * (1 - h) + a * h - k * h * (1 - h)


class Body:
    """Parts melted together, minus hollows such as the inside of an ear."""

    def __init__(self, parts, hollows=()):
        self.parts, self.hollows = parts, hollows
        # Distances at the last painted places, which every coat asks for again.
        self.known = None
        # Moves places of the finished animal to where the parts are drawn.
        self.warp = lambda points: points

    def __call__(self, points):
        points = self.warp(points)
        total = None
        for part in self.parts:
            d = part.distance(points)
            total = d if total is None else melt(total, d, part.melt)
        for hollow, k in self.hollows:
            total = -melt(-total, hollow(points), k)
        return total

    def distances(self, points):
        """Distance to each named part; parts that share a name count as one."""
        found = {}
        points = self.warp(points)
        for part in self.parts:
            d = part.distance(points)
            found[part.name] = np.minimum(found[part.name], d) if part.name in found else d
        return found

    def gradient(self, points, step=0.0012):
        found = np.empty_like(points)
        for axis in range(3):
            offset = np.zeros(3, dtype=np.float32)
            offset[axis] = step
            found[:, axis] = self(points + offset) - self(points - offset)
        return found / np.maximum(np.linalg.norm(found, axis=1, keepdims=True), 1e-9)

    def settle(self, points, rounds=4, limit=0.004):
        """Moves points onto the surface."""
        for _ in range(rounds):
            gradient = np.empty_like(points)
            for axis in range(3):
                offset = np.zeros(3, dtype=np.float32)
                offset[axis] = 0.0012
                gradient[:, axis] = (self(points + offset) - self(points - offset)) / 0.0024
            steep = np.maximum((gradient**2).sum(axis=1), 0.2)
            move = np.clip(self(points) / steep, -limit, limit)
            points = points - gradient * move[:, None]
        return points

    def bone_weights(self, points, names, softness):
        total = np.zeros((len(points), len(names)), dtype=np.float32)
        points = self.warp(points)
        near = [part.distance(points) for part in self.parts]
        lowest = np.min(near, axis=0)
        for part, d in zip(self.parts, near):
            share = np.exp(-(d - lowest) / softness)
            for bone, weight in part.weights(points).items():
                total[:, names.index(bone)] = np.maximum(total[:, names.index(bone)], share * weight)
        # Four bones at most, as Godot skins by default.
        cut = np.sort(total, axis=1)[:, -4][:, None]
        total[(total < cut) | (total < 0.03)] = 0
        return total / total.sum(axis=1, keepdims=True)


# --- Meshes -------------------------------------------------------------------


def surface_nets(field, low, high, cell):
    """Quads around the zero surface of a field."""
    axes = [np.arange(low[i], high[i] + cell, cell, dtype=np.float32) for i in range(3)]
    shape = tuple(len(axis) for axis in axes)
    # A coarse look first: only blocks near the surface need every sample.
    block = 6
    starts = [np.arange(0, n, block) for n in shape]
    middle = [axis[np.minimum(start, len(axis) - 1)] + cell * block / 2 for axis, start in zip(axes, starts)]
    coarse = field(np.stack(np.meshgrid(*middle, indexing="ij"), axis=-1).reshape(-1, 3).astype(np.float32))
    coarse = coarse.reshape([len(start) for start in starts])
    whole = np.repeat(np.repeat(np.repeat(coarse, block, 0), block, 1), block, 2)
    values = whole[:shape[0], :shape[1], :shape[2]].copy()
    near = np.argwhere(np.abs(values) < cell * block * 1.4)
    for start in range(0, len(near), 200000):
        some = near[start:start + 200000]
        values[tuple(some.T)] = field(np.stack([axes[i][some[:, i]] for i in range(3)], axis=1))
    inside = values < 0
    total, count = np.zeros(tuple(n - 1 for n in shape) + (3,), dtype=np.float32), np.zeros(tuple(n - 1 for n in shape), dtype=np.int32)
    corners = [(x, y, z) for x in (0, 1) for y in (0, 1) for z in (0, 1)]
    pick = lambda a, c: a[tuple(slice(o, n - 1 + o) for o, n in zip(c, shape))]
    for a in corners:
        for axis in range(3):
            if a[axis]:
                continue
            b = tuple(1 if i == axis else v for i, v in enumerate(a))
            va, vb = pick(values, a), pick(values, b)
            crossed = pick(inside, a) != pick(inside, b)
            t = np.where(crossed, va / np.where(crossed, va - vb, 1), 0)
            for i in range(3):
                total[..., i] += np.where(crossed, a[i] + (t if i == axis else 0), 0)
            count += crossed
    used = count > 0
    index = np.full(used.shape, -1, dtype=np.int64)
    index[used] = np.arange(used.sum())
    cells = np.argwhere(used)
    points = (cells + total[used] / count[used][:, None]) * cell + np.array(low, dtype=np.float32)
    quads = []
    for axis in range(3):
        after = tuple(slice(1, None) if i == axis else slice(None) for i in range(3))
        before = tuple(slice(None, -1) if i == axis else slice(None) for i in range(3))
        crossed = np.argwhere(inside[before] != inside[after])
        b, c = (axis + 1) % 3, (axis + 2) % 3
        crossed = crossed[(crossed[:, b] > 0) & (crossed[:, c] > 0)]
        starts_inside = inside[tuple(crossed.T)]
        ring = []
        for db, dc in ((1, 1), (0, 1), (0, 0), (1, 0)):
            place = crossed.copy()
            place[:, b] -= db
            place[:, c] -= dc
            ring.append(index[tuple(place.T)])
        ring = np.stack(ring, axis=1)
        ring[~starts_inside] = ring[~starts_inside][:, ::-1]
        quads.append(ring)
    return points.astype(np.float32), np.concatenate(quads)


def select_only(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def build_mesh(name, field, low, high, cell, triangles, mirrored=True):
    points, quads = surface_nets(field, low, high, cell)
    points = field.settle(points)
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(points.tolist(), [], quads.tolist())
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    select_only(obj)
    modifier = obj.modifiers.new("Decimate", "DECIMATE")
    modifier.ratio = min(triangles / (2 * len(quads)), 1.0)
    if mirrored:
        modifier.use_symmetry = True
        modifier.symmetry_axis = "X"
    bpy.ops.object.modifier_apply(modifier="Decimate")
    obj.modifiers.new("Triangles", "TRIANGULATE")
    bpy.ops.object.modifier_apply(modifier="Triangles")
    mend(obj, field)
    obj.data.polygons.foreach_set("use_smooth", [True] * len(obj.data.polygons))
    return obj


def mend(obj, field):
    """Evens out triangles that the decimation turned over or made into slivers."""
    mesh = obj.data
    edges = np.array([edge.vertices for edge in mesh.edges])
    triangles = np.array([polygon.vertices for polygon in mesh.polygons])
    points = positions(obj)
    for _ in range(40):
        a, b, c = (points[triangles[:, i]] for i in range(3))
        across = np.cross(b - a, c - a)
        size = np.linalg.norm(across, axis=1)
        away = field.gradient((a + b + c) / 3)
        longest = np.max([np.linalg.norm(b - a, axis=1), np.linalg.norm(c - b, axis=1), np.linalg.norm(a - c, axis=1)], axis=0)
        bad = ((across * away).sum(axis=1) < size * 0.2) | (size < longest**2 * 0.03)
        if not bad.any():
            break
        moved = np.unique(triangles[bad])
        total, count = np.zeros_like(points), np.zeros(len(points))
        for one, other in ((0, 1), (1, 0)):
            np.add.at(total, edges[:, one], points[edges[:, other]])
            np.add.at(count, edges[:, one], 1)
        middle = total / np.maximum(count, 1)[:, None]
        points[moved] = points[moved] * 0.5 + middle[moved] * 0.5
        points[moved] = field.settle(points[moved], 1, 0.0015)
    print("MENDED", obj.name, "left", int(bad.sum()))
    mesh.vertices.foreach_set("co", points.ravel())


def positions(obj):
    found = np.empty(len(obj.data.vertices) * 3, dtype=np.float32)
    obj.data.vertices.foreach_get("co", found)
    return found.reshape(-1, 3)


def unwrap(obj, margin=0.006, region=(0.0, 0.0, 1.0, 1.0), angle=66):
    """Spreads the mesh over a region of the texture."""
    select_only(obj)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(angle), island_margin=margin, area_weight=0.6)
    bpy.ops.object.mode_set(mode="OBJECT")
    layer = obj.data.uv_layers.active
    uvs = np.empty(len(layer.data) * 2, dtype=np.float32)
    layer.data.foreach_get("uv", uvs)
    uvs = uvs.reshape(-1, 2)
    uvs = np.array(region[:2]) + uvs * (np.array(region[2:]) - np.array(region[:2]))
    layer.data.foreach_set("uv", uvs.astype(np.float32).ravel())


def set_second_uv(obj, values):
    """Per-vertex numbers for the shaders. The glTF exporter flips V."""
    loops = np.empty(len(obj.data.loops), dtype=np.int32)
    obj.data.loops.foreach_get("vertex_index", loops)
    data = np.array(values, dtype=np.float32)[loops]
    data[:, 1] = 1.0 - data[:, 1]
    obj.data.uv_layers.new(name="Motion").data.foreach_set("uv", data.ravel())


def join(objects, name):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    if len(objects) > 1:
        bpy.ops.object.join()
    objects[0].name = objects[0].data.name = name
    return objects[0]


def face_patch(name, field, center, direction, width, height, upright=(0, 0, 1), mirror=False, tilt=0.0, lift=0.0008, steps=8):
    """A round patch that lies on the body, for an eye or a mouth. Its UVs span 0 to 1."""
    direction = unit(direction)
    side = unit(np.cross(direction, vec(*upright)))
    up = np.cross(side, direction)
    c, s = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
    side, up = side * c + up * s, up * c - side * s
    points, uvs, faces = [], [], []
    for j in range(steps + 1):
        for i in range(steps + 1):
            a, b = i / steps * 2 - 1, j / steps * 2 - 1
            points.append(vec(*center) + direction * 0.05 + side * a * width / 2 + up * b * height / 2)
            uvs.append((((-a if mirror else a) + 1) / 2, (b + 1) / 2))
    points = np.array(points, dtype=np.float32)
    for _ in range(60):
        points = points - direction * (field(points) * 0.7)[:, None]
    points = points + field.gradient(points) * lift
    for j in range(steps):
        for i in range(steps):
            a = j * (steps + 1) + i
            faces.append((a, a + steps + 1, a + steps + 2, a + 1))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(points.tolist(), [], faces)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    mesh.polygons.foreach_set("use_smooth", [True] * len(faces))
    loops = np.empty(len(mesh.loops), dtype=np.int32)
    mesh.loops.foreach_get("vertex_index", loops)
    mesh.uv_layers.new(name="UVMap").data.foreach_set("uv", np.array(uvs, dtype=np.float32)[loops].ravel())
    return obj


# --- Paint --------------------------------------------------------------------


def color(code):
    return np.array([int(code[i:i + 2], 16) / 255 for i in (0, 2, 4)], dtype=np.float32)


def noise(points, scale, seed=0):
    """Smooth random values from 0 to 1."""
    p = points / scale + seed * 17.31
    cell = np.floor(p).astype(np.int64)
    f = p - cell
    f = f * f * (3 - 2 * f)
    total = np.zeros(len(points), dtype=np.float32)
    for x in (0, 1):
        for y in (0, 1):
            for z in (0, 1):
                n = (cell[:, 0] + x) * 374761393 + (cell[:, 1] + y) * 668265263 + (cell[:, 2] + z) * 2147483647 + seed * 97
                n = (n ^ (n >> 13)) * 1274126177
                value = ((n ^ (n >> 16)) & 0xFFFF) / 65535.0
                weight = (f[:, 0] if x else 1 - f[:, 0]) * (f[:, 1] if y else 1 - f[:, 1]) * (f[:, 2] if z else 1 - f[:, 2])
                total += value * weight
    return total


class Paint:
    """Lays flat colours over each other; every mask is a distance, negative inside."""

    def __init__(self, points, normals, body, base):
        self.p, self.n = body.warp(points), normals
        if body.known is None or body.known[0] is not points:
            body.known = (points, body.distances(points))
        self.near = body.known[1]
        self.rgb = np.tile(color(base), (len(points), 1))

    def lay(self, code, mask, soft=0.0012):
        share = (1 - smooth(-soft, soft, mask))[:, None]
        self.rgb = self.rgb * (1 - share) + color(code) * share
        return self


def bake(obj, field, painters, size, oversample=2):
    """An image per painter of its colours at every place of the unwrapped mesh, bleeding past the edges."""
    n = size * oversample
    mesh = obj.data
    mesh.calc_loop_triangles()
    corners = np.array([t.loops for t in mesh.loop_triangles])
    vertices = np.array([t.vertices for t in mesh.loop_triangles])
    uvs = np.empty(len(mesh.loops) * 2, dtype=np.float32)
    mesh.uv_layers[0].data.foreach_get("uv", uvs)
    uvs = uvs.reshape(-1, 2)[corners] * n
    spots = np.concatenate([positions(obj), field.gradient(positions(obj))], axis=1)[vertices]
    where, owner = np.zeros((n, n, 6), dtype=np.float32), np.zeros((n, n), dtype=bool)
    # First a little past each triangle, so no gaps stay; then exactly, so that no triangle keeps
    # pixels of its neighbour in the texture.
    for uv, spot, reach in [*zip(uvs, spots, repeat(0.02)), *zip(uvs, spots, repeat(0.0))]:
        x0, y0 = np.maximum(np.floor(uv.min(axis=0)).astype(int) - 1, 0)
        x1, y1 = np.minimum(np.ceil(uv.max(axis=0)).astype(int) + 2, n)
        xs, ys = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
        a, b, c = uv
        area = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])
        if abs(area) < 1e-9:
            continue
        w1 = ((xs - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (ys - a[1])) / area
        w2 = ((b[0] - a[0]) * (ys - a[1]) - (xs - a[0]) * (b[1] - a[1])) / area
        w0 = 1 - w1 - w2
        hit = np.minimum(np.minimum(w0, w1), w2) > -reach
        window = where[y0:y1, x0:x1]
        window[hit] = np.stack([w0[hit], w1[hit], w2[hit]], axis=1) @ spot
        owner[y0:y1, x0:x1] |= hit
    points, normals = where[owner][:, :3], where[owner][:, 3:]
    normals = normals / np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-6)
    pictures = []
    for painter in painters:
        picture = np.zeros((n, n, 3), dtype=np.float32)
        colors = np.clip(painter(points, normals, field), 0, 1)
        picture[owner] = colors
        shares = owner.reshape(size, oversample, size, oversample).sum(axis=(1, 3))
        small = picture.reshape(size, oversample, size, oversample, 3).sum(axis=(1, 3)) / np.maximum(shares, 1)[..., None]
        # Colours run on past the edges, so no seam shows from far away.
        known = shares > 0
        for _ in range(10):
            spread, count = np.zeros_like(small), np.zeros((size, size), dtype=np.float32)
            for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
                beside = np.roll(known, (dy, dx), (0, 1))
                spread += np.roll(small, (dy, dx), (0, 1)) * beside[..., None]
                count += beside
            fresh = ~known & (count > 0)
            small[fresh] = spread[fresh] / count[fresh][:, None]
            known |= fresh
        small[~known] = colors.mean(axis=0)
        pictures.append(small)
    return pictures


def save_picture(path, picture):
    """Rows run from bottom to top, as in Blender."""
    height, width = picture.shape[:2]
    rgba = np.ones((height, width, 4), dtype=np.float32)
    rgba[..., :picture.shape[2]] = picture
    image = bpy.data.images.new(path.stem, width, height, alpha=picture.shape[2] == 4)
    image.colorspace_settings.name = "sRGB"
    image.pixels.foreach_set(rgba.ravel())
    image.file_format = "PNG"
    image.filepath_raw = str(path)
    image.save()
