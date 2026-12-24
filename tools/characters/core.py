"""Mesh parts, curves, and the file that tools/build_cast.gd turns into a scene.

Space: Y up, the character faces +Z, and its left is +X. Units are metres.
"""

import json
import math

import numpy as np


def smooth(a, b, x):
    t = np.clip((np.asarray(x, float) - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def mix(a, b, t):
    return a + (b - a) * t


def bump(x, center, width):
    return np.exp(-(((np.asarray(x, float) - center) / width) ** 2))


def unit(v):
    v = np.asarray(v, float)
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


class Curve:
    """Smooth curve through keys (t, value or values) that does not overshoot."""

    def __init__(self, keys):
        self.t = np.array([k[0] for k in keys], float)
        self.v = np.array([np.atleast_1d(np.asarray(k[1] if len(k) == 2 else k[1:], float)) for k in keys])
        if self.t[0] > self.t[-1]:
            self.t, self.v = self.t[::-1], self.v[::-1]
        step = np.diff(self.t)[:, None]
        slope = np.diff(self.v, axis=0) / step
        m = np.zeros_like(self.v)
        if len(self.t) > 2:
            left, right = slope[:-1], slope[1:]
            hl, hr = step[:-1], step[1:]
            with np.errstate(divide="ignore", invalid="ignore"):
                h = (3 * (hl + hr)) / ((2 * hr + hl) / left + (hr + 2 * hl) / right)
            m[1:-1] = np.where(left * right > 0, np.nan_to_num(h), 0.0)
        m[0], m[-1] = slope[0], slope[-1]
        self.m = m

    def __call__(self, t):
        t = np.clip(np.asarray(t, float), self.t[0], self.t[-1])
        i = np.clip(np.searchsorted(self.t, t) - 1, 0, len(self.t) - 2)
        h = (self.t[i + 1] - self.t[i])[..., None]
        u = (t - self.t[i])[..., None] / h
        out = (
            (1 + 2 * u) * (1 - u) ** 2 * self.v[i] + u * (1 - u) ** 2 * h * self.m[i]
            + u * u * (3 - 2 * u) * self.v[i + 1] + u * u * (u - 1) * h * self.m[i + 1]
        )
        return out[..., 0] if self.v.shape[1] == 1 else out


def spline(points, count):
    """Even steps along a smooth curve through 2D or 3D points."""
    p = np.asarray(points, float)
    padded = np.vstack((2 * p[0] - p[1], p, 2 * p[-1] - p[-2]))
    dense = []
    for i in range(1, len(padded) - 2):
        a, b, c, d = padded[i - 1:i + 3]
        t = np.linspace(0, 1, 24, endpoint=False)[:, None]
        dense.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t**2 + (3 * b - 3 * c + d - a) * t**3))
    dense = np.vstack(dense + [p[-1:]])
    along = np.concatenate(([0], np.cumsum(np.linalg.norm(np.diff(dense, axis=0), axis=1))))
    want = np.linspace(0, along[-1], count)
    return np.stack([np.interp(want, along, dense[:, k]) for k in range(p.shape[1])], -1)


def face_normals(points, faces):
    a, b, c = (points[faces[:, k]] for k in range(3))
    return np.cross(b - a, c - a)


def smooth_normals(points, faces, weld=1e-5):
    """Area weighted normals, shared by vertices that lie on the same spot."""
    keys = np.round(points / weld).astype(np.int64)
    _, group = np.unique(keys, axis=0, return_inverse=True)
    group = group.ravel()
    total = np.zeros((group.max() + 1, 3))
    flat = face_normals(points, faces)
    for k in range(3):
        np.add.at(total, group[faces[:, k]], flat)
    return unit(total[group])


class Part:
    """Triangles with everything one surface needs. tone: 0 always in shade, 0.5 as lit,
    1 always lit; glow: 1 shows the paint without light; line: outline width."""

    def __init__(self, points, faces, uv, weights, surface, normals=None, hulls=None, tone=0.5, glow=0.0, line=1.0):
        self.p = np.asarray(points, float)
        self.f = np.asarray(faces, int).reshape(-1, 3)
        n = len(self.p)
        self.uv = np.asarray(uv, float)
        self.w = {k: np.broadcast_to(np.asarray(v, float), (n,)).copy() for k, v in weights.items()}
        self.surface = surface
        made = smooth_normals(self.p, self.f)
        self.n = made if normals is None else unit(normals)
        self.h = made if hulls is None else unit(hulls)
        self.tone = np.broadcast_to(np.asarray(tone, float), (n,)).copy()
        self.glow = np.broadcast_to(np.asarray(glow, float), (n,)).copy()
        self.line = np.broadcast_to(np.asarray(line, float), (n,)).copy()
        self.shapes = {}

    def moved(self, points):
        self.p = np.asarray(points, float)
        self.n = self.h = smooth_normals(self.p, self.f)
        return self


def grid_faces(rows, columns, closed=False, flip=False):
    """Two triangles per cell of a (rows, columns) grid, split along the shorter way round."""
    faces = []
    for r in range(rows - 1):
        for c in range(columns if closed else columns - 1):
            d = (c + 1) % columns
            a, b, e, g = r * columns + c, r * columns + d, (r + 1) * columns + d, (r + 1) * columns + c
            faces += [(a, b, e), (a, e, g)]
    f = np.array(faces, int).reshape(-1, 3)
    return f[:, ::-1] if flip else f


def join(parts):
    """One set of arrays per surface name."""
    surfaces = {}
    for part in parts:
        surfaces.setdefault(part.surface, []).append(part)
    return surfaces


def write(path, bones, meshes, details):
    """meshes: mesh name -> list of parts. Four strongest weights are kept for each vertex."""
    head = {"bones": bones, "meshes": {}, **details}
    blob = bytearray()

    def put(array, kind):
        start = len(blob)
        blob.extend(np.ascontiguousarray(array, dtype=kind).tobytes())
        return [start, len(blob) - start]

    names = [b[0] for b in bones]
    report = {}
    for mesh, parts in meshes.items():
        shapes = sorted({s for part in parts for s in part.shapes})
        head["meshes"][mesh] = {"shapes": shapes, "surfaces": {}}
        for surface, group in join(parts).items():
            count = [len(p.p) for p in group]
            start = np.concatenate(([0], np.cumsum(count)))
            weights = np.zeros((start[-1], len(names)))
            for k, part in enumerate(group):
                for bone, w in part.w.items():
                    weights[start[k]:start[k + 1], names.index(bone)] += w
            order = np.argsort(-weights, axis=1)[:, :4]
            top = np.take_along_axis(weights, order, 1)
            top = np.where(top < 0.01, 0.0, top)
            top /= np.maximum(top.sum(1, keepdims=True), 1e-9)
            faces = np.vstack([p.f + start[k] for k, p in enumerate(group)])
            stack = lambda key: np.vstack([getattr(p, key) for p in group])  # noqa: E731
            color = np.stack([np.concatenate([getattr(p, key) for p in group]) for key in ("tone", "glow", "line")], -1)
            hull = np.hstack((stack("h"), np.ones((start[-1], 1))))
            entry = {
                "vertices": start[-1].item(), "triangles": len(faces),
                "points": put(stack("p"), "<f4"), "normals": put(stack("n"), "<f4"), "hulls": put(hull, "<f4"),
                "uvs": put(stack("uv"), "<f4"), "colors": put(np.hstack((color, np.ones((len(color), 1)))), "<f4"),
                "bones": put(order, "<i4"), "weights": put(top, "<f4"),
                # Godot's front faces turn the other way round.
                "indices": put(faces[:, ::-1], "<i4"), "shapes": {},
            }
            for shape in shapes:
                delta = np.vstack([p.shapes.get(shape, np.zeros_like(p.p)) for p in group])
                entry["shapes"][shape] = put(delta, "<f4")
            head["meshes"][mesh]["surfaces"][surface] = entry
            report[mesh + "/" + surface] = len(faces)
    with open(path + ".bin", "wb") as file:
        file.write(blob)
    with open(path + ".json", "w", encoding="utf-8", newline="\n") as file:
        json.dump(head, file)
    print("Triangles", sum(report.values()), report)


def turn(angle, axis=(0, 1, 0)):
    x, y, z = unit(np.array(axis, float))
    c, s = math.cos(angle), math.sin(angle)
    return np.array([
        [c + x * x * (1 - c), x * y * (1 - c) - z * s, x * z * (1 - c) + y * s],
        [y * x * (1 - c) + z * s, c + y * y * (1 - c), y * z * (1 - c) - x * s],
        [z * x * (1 - c) - y * s, z * y * (1 - c) + x * s, c + z * z * (1 - c)],
    ])
