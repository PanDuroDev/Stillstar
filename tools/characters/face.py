"""The head: one smooth surface with real eye openings, eyes, lashes, brows, mouth and ears.

Head space: the chin is at y 0 and the crown near y 0.237, before the character's own scale.
The surface is a stack of rounded outlines. (round, down) are its coordinates: the angle from
the front, and the row in the table. Eyes, lashes, and paint are placed by looking up the
surface under a point of the front view.
"""

import math

import numpy as np
from mathutils import Vector
from mathutils.geometry import delaunay_2d_cdt

from core import Curve, Part, bump, grid_faces, mix, smooth, smooth_normals, spline, unit
from paint import rgb, tint

# y, rise towards the jaw's corner, half width, front, back, front roundness (2 is an ellipse)
WOMAN = [
    (0.2350, 0.000, 0.0010, -0.0080, -0.0130, 2.0),
    (0.2275, 0.000, 0.0450, 0.0355, -0.0610, 2.0),
    (0.2070, 0.000, 0.0700, 0.0600, -0.0910, 2.1),
    (0.1720, 0.000, 0.0838, 0.0762, -0.1070, 2.15),
    (0.1350, 0.000, 0.0866, 0.0772, -0.1090, 2.2),
    (0.1020, 0.000, 0.0843, 0.0722, -0.1050, 2.3),
    (0.0750, 0.000, 0.0795, 0.0700, -0.0940, 2.55),
    (0.0530, 0.003, 0.0728, 0.0712, -0.0820, 2.7),
    (0.0330, 0.008, 0.0632, 0.0722, -0.0720, 2.55),
    (0.0150, 0.014, 0.0515, 0.0700, -0.0630, 2.3),
    (0.0020, 0.022, 0.0430, 0.0632, -0.0550, 2.05),
    (0.0012, 0.021, 0.0385, 0.0460, -0.0530, 1.95),
    (-0.0010, 0.012, 0.0325, 0.0140, -0.0530, 2.0),
    (-0.0350, 0.000, 0.0310, 0.0100, -0.0560, 2.0),
    (-0.0750, 0.000, 0.0335, 0.0080, -0.0620, 2.0),
]
MAN = [
    (0.2370, 0.000, 0.0010, -0.0080, -0.0130, 2.0),
    (0.2290, 0.000, 0.0470, 0.0390, -0.0620, 2.0),
    (0.2080, 0.000, 0.0745, 0.0670, -0.0930, 2.1),
    (0.1720, 0.000, 0.0885, 0.0825, -0.1100, 2.2),
    (0.1350, 0.000, 0.0900, 0.0865, -0.1120, 2.3),
    (0.1020, 0.000, 0.0870, 0.0835, -0.1080, 2.35),
    (0.0750, 0.000, 0.0825, 0.0825, -0.0980, 2.3),
    (0.0500, 0.003, 0.0770, 0.0815, -0.0870, 2.15),
    (0.0280, 0.010, 0.0720, 0.0800, -0.0790, 2.0),
    (0.0080, 0.022, 0.0665, 0.0785, -0.0710, 1.90),
    (-0.0060, 0.034, 0.0610, 0.0745, -0.0640, 1.85),
    (-0.0010, 0.029, 0.0520, 0.0540, -0.0600, 1.9),
    (-0.0040, 0.012, 0.0440, 0.0190, -0.0600, 2.0),
    (-0.0350, 0.000, 0.0415, 0.0160, -0.0630, 2.0),
    (-0.0750, 0.000, 0.0440, 0.0130, -0.0690, 2.0),
]
MIDDLE = -0.010  # The widest place of the head, from front to back.

# Eye outline in the front view, from the inner corner along the upper lid and back below.
EYES = {
    "soft": dict(
        upper=[(0.0198, 0.0860), (0.0213, 0.0938), (0.0284, 0.1024), (0.0394, 0.1058), (0.0512, 0.1046), (0.0604, 0.0996), (0.0643, 0.0933)],
        lower=[(0.0643, 0.0925), (0.0609, 0.0828), (0.0523, 0.0762), (0.0410, 0.0742), (0.0302, 0.0760), (0.0230, 0.0810), (0.0198, 0.0860)],
        iris=(0.0415, 0.0918, 0.0142, 0.0180), wing=(0.0070, 0.0036), lash=0.0062),
    "sharp": dict(
        upper=[(0.0192, 0.0835), (0.0222, 0.0918), (0.0302, 0.0990), (0.0410, 0.1028), (0.0528, 0.1022), (0.0625, 0.0985), (0.0673, 0.0935)],
        lower=[(0.0673, 0.0935), (0.0630, 0.0850), (0.0539, 0.0788), (0.0426, 0.0762), (0.0313, 0.0770), (0.0230, 0.0804), (0.0192, 0.0835)],
        iris=(0.0424, 0.0902, 0.0132, 0.0162), wing=(0.0082, 0.0046), lash=0.0048),
    "bright": dict(
        upper=[(0.0200, 0.0850), (0.0211, 0.0945), (0.0281, 0.1055), (0.0394, 0.1102), (0.0512, 0.1078), (0.0598, 0.1000), (0.0630, 0.0905)],
        lower=[(0.0630, 0.0905), (0.0600, 0.0808), (0.0517, 0.0738), (0.0407, 0.0718), (0.0302, 0.0738), (0.0227, 0.0795), (0.0200, 0.0850)],
        iris=(0.0411, 0.0912, 0.0148, 0.0190), wing=(0.0046, 0.0004), lash=0.0048),
    "man": dict(
        upper=[(0.0190, 0.0890), (0.0225, 0.0950), (0.0290, 0.0995), (0.0375, 0.1012), (0.0465, 0.1003), (0.0535, 0.0972), (0.0570, 0.0942)],
        lower=[(0.0570, 0.0942), (0.0535, 0.0885), (0.0465, 0.0842), (0.0380, 0.0825), (0.0290, 0.0835), (0.0225, 0.0865), (0.0190, 0.0890)],
        iris=(0.0375, 0.0928, 0.0098, 0.0118), wing=(0.0042, 0.0012), lash=0.0030),
}

STYLE = dict(
    rows=WOMAN, eyes="soft", eye_shift=(0.0, 0.0), eye_size=(1.0, 1.0), eye_tilt=0.0,
    nose=1.0, nose_width=1.0, nose_drop=0.0, lips=1.0, chin=1.0, cheek=1.0, width=1.0, jaw=1.0,
    smirk=0.0, brow_raise=0.0, skin="ffe3d6", blush="f79a90", iris=("2b1a4a", "7a4fd0", "d7b8ff"), lash="2a1c28", brow="3a2b40",
    brow_line=[(0.0175, 0.1212), (0.0315, 0.1258), (0.0475, 0.1266), (0.0640, 0.1196)], brow_width=(0.0030, 0.0052, 0.0044, 0.0008),
    mouth=0.0120, mouth_y=0.0288, smile=0.0010, lip="d98176", pupil="round", scalp="444444", neck=0.0,
)

SURFACE = "Skin"


class Face:
    def __init__(self, style, sheet):
        self.s = {**STYLE, **style}
        self.sheet = sheet
        rows = np.array(self.s["rows"], float)
        rows[:, 2] *= np.where(rows[:, 0] > 0.0, self.s["width"], 1.0)
        low = smooth(0.08, 0.02, rows[:, 0]) * (rows[:, 0] > -0.01)
        rows[:, 2] *= 1.0 + (self.s["jaw"] - 1.0) * low
        self.rows = Curve([(k, *row) for k, row in enumerate(rows)])
        self.last = len(rows) - 1
        self.eye = self._eye_shape()
        self.parts = []

    # The surface.

    def base(self, angle, down):
        """Points of the head without nose and eyes. angle: 0 is the front, pi the back."""
        y0, rise, width, front, back, power = np.moveaxis(self.rows(down), -1, 0)
        s, c = np.sin(angle), np.cos(angle)
        n = np.where(c >= 0, power, 2.0)
        x = width * np.sign(s) * np.abs(s) ** (2.0 / n)
        z = MIDDLE + np.where(c >= 0, front - MIDDLE, MIDDLE - back) * np.sign(c) * np.abs(c) ** (2.0 / n)
        y = y0 + rise * smooth(math.radians(8), math.radians(84), np.abs(angle))
        return np.stack((x, y, z), -1)

    def details(self, x, y):
        """Height of nose, lips, sockets and cheeks above the plain head, in the front view."""
        s = self.s
        x = np.abs(x)
        (ex, ey) = self.eye["center"]
        out = -0.0014 * bump(x, ex - 0.004, 0.022) * bump(y, ey + 0.004, 0.017)
        out += -0.0008 * bump(x, 0.0, 0.012) * bump(y, 0.096, 0.014)
        out += 0.0012 * bump(x, 0.030, 0.026) * bump(y, 0.126, 0.012)
        out += 0.0016 * s["cheek"] * bump(x, 0.046, 0.020) * bump(y, 0.066, 0.017)
        drop = s["nose_drop"]
        ridge = Curve([(0.110, 0.0), (0.096, 0.0004), (0.084, 0.0022), (0.073, 0.0066), (0.0640 - drop, 0.0128),
                       (0.0585 - drop, 0.0158), (0.0555 - drop, 0.0146), (0.0520 - drop, 0.0072), (0.0485 - drop, 0.0016), (0.044 - drop, 0.0)])
        wide = Curve([(0.110, 0.0060), (0.088, 0.0050), (0.070, 0.0054), (0.058, 0.0064), (0.050, 0.0078), (0.044, 0.0080)])
        w = wide(y) * s["nose_width"]
        out += ridge(y) * s["nose"] * np.exp(-((x / w) ** 2) ** 0.85)
        m = s["mouth_y"]
        lips = 0.0016 * bump(y, m + 0.0042, 0.0034) - 0.0014 * bump(y, m, 0.0018) + 0.0022 * bump(y, m - 0.0050, 0.0040)
        lips += -0.0022 * bump(y, m - 0.0125, 0.0050)
        out += s["lips"] * lips * bump(x, 0.0, 0.0135)
        out += 0.0010 * s["chin"] * bump(x, 0.0, 0.013) * bump(y, 0.0075, 0.0075)
        return out

    def at(self, angle, down):
        p = self.base(angle, down)
        near = smooth(math.radians(88), math.radians(70), np.abs(angle)) * smooth(10.6, 9.8, down)
        p = p.copy()
        p[..., 2] += self.details(p[..., 0], p[..., 1]) * near
        return p

    def find(self, x, y):
        """Surface coordinates of points of the front view."""
        x, y = np.broadcast_arrays(np.asarray(x, float), np.asarray(y, float))
        side = np.where(x < 0, -1.0, 1.0)
        goal = np.stack((np.abs(x), y), -1)
        angle = np.clip(np.arcsin(np.clip(np.abs(x) / 0.092, 0, 0.98)), 0.0, 1.5)
        table = np.linspace(1.0, 10.0, 200)
        height = self.base(np.zeros(200), table)[:, 1]
        down = np.interp(y, height[::-1], table[::-1])
        for _ in range(14):
            here = self.base(angle, down)[..., :2]
            step = 1e-4
            da = (self.base(angle + step, down)[..., :2] - here) / step
            dd = (self.base(angle, down + step)[..., :2] - here) / step
            miss = goal - here
            det = da[..., 0] * dd[..., 1] - da[..., 1] * dd[..., 0]
            det = np.where(np.abs(det) < 1e-9, 1e-9, det)
            angle = np.clip(angle + np.clip((miss[..., 0] * dd[..., 1] - miss[..., 1] * dd[..., 0]) / det, -0.3, 0.3), 0, 1.52)
            down = np.clip(down + np.clip((da[..., 0] * miss[..., 1] - da[..., 1] * miss[..., 0]) / det, -0.8, 0.8), 1.0, 10.2)
        return angle * side, down

    def on(self, x, y, lift=0.0, plain=False):
        """The point of the face at (x, y) of the front view, lifted towards the viewer."""
        angle, down = self.find(x, y)
        p = self.base(angle, down) if plain else self.at(angle, down)
        out = np.stack(np.broadcast_arrays(np.asarray(x, float), np.asarray(y, float), p[..., 2]), -1).copy()
        out[..., 2] += lift
        return out

    # The eye's outline.

    def _eye_shape(self):
        s = self.s
        shape = EYES[s["eyes"]] if isinstance(s["eyes"], str) else s["eyes"]
        center = np.array([0.0378, 0.0930] if s["rows"] is MAN else [0.0412, 0.0912])
        c, k = math.cos(s["eye_tilt"]), math.sin(s["eye_tilt"])

        def place(points):
            p = (np.array(points, float) - center) * np.array(s["eye_size"])
            p = np.stack((p[:, 0] * c - p[:, 1] * k, p[:, 0] * k + p[:, 1] * c), -1)
            return p + center + np.array(s["eye_shift"])

        upper = spline(place(shape["upper"]), 17)
        lower = spline(place(shape["lower"]), 15)
        ix, iy, rx, ry = shape["iris"]
        ix, iy = place([(ix, iy)])[0]
        size = s["eye_size"]
        return dict(upper=upper, lower=lower, iris=(ix, iy, rx * size[0], ry * size[1]), wing=shape["wing"],
                    lash=shape["lash"], center=tuple(center + np.array(s["eye_shift"])))

    def lid(self, x):
        """Heights of the upper and lower lid above and below x."""
        up, low = self.eye["upper"], self.eye["lower"][::-1]
        order = np.argsort(up[:, 0])
        return np.interp(x, up[order, 0], up[order, 1]), np.interp(x, np.sort(low[:, 0]), low[np.argsort(low[:, 0]), 1])

    def closing(self, x, y):
        """How far a point of the lid moves down when the eye shuts."""
        x = np.abs(x)
        up, low = self.lid(x)
        first, last = self.eye["upper"][0, 0], self.eye["upper"][-1, 0]
        inside = smooth(first - 0.004, first + 0.002, x) * smooth(last + 0.007, last - 0.001, x)
        shut = mix(up, low, 0.93)
        above = np.maximum(y - up, 0.0)
        fall = 1.0 - smooth(0.0, 0.017, above)
        return np.where(y >= up - 0.0006, -(up - shut) * fall, 0.0) * inside

    # Building.

    def head(self):
        s = self.s
        eye = self.eye
        ring = np.vstack((eye["upper"], eye["lower"][1:-1]))
        middle = ring.mean(0)
        out = unit(ring - middle)
        rings = [ring, ring + out * 0.0016, ring + out * 0.0045]
        spots = []
        meridian = np.linspace(0, self.last, 400)
        length = np.concatenate(([0], np.cumsum(np.linalg.norm(np.diff(self.base(np.full(400, 0.6), meridian), axis=0), axis=1))))
        flat = lambda a, d: np.stack((np.asarray(a) * 0.085, -np.interp(d, meridian, length)), -1)  # noqa: E731
        # Fine points over the face, wide ones on the skull.
        fine_x = np.concatenate((np.arange(0, 0.013, 0.0022), np.arange(0.0145, 0.078, 0.0045)))
        fine_y = np.concatenate((np.arange(0.0165, 0.076, 0.0026), np.arange(0.0785, 0.142, 0.0048)))
        for y in fine_y:
            angle, down = self.find(fine_x, np.full(len(fine_x), y))
            ok = np.abs(self.base(angle, down)[:, 0] - fine_x) < 1e-4
            spots.append(np.stack((angle[ok], down[ok]), -1))
        fine = np.vstack(spots)
        taken = flat(fine[:, 0], fine[:, 1])
        coarse = [(a, d) for d in np.concatenate((np.arange(0, 9.6, 0.5), np.arange(9.6, 11.3, 0.25), np.arange(11.5, self.last + 0.01, 0.5)))
                  for a in np.radians(np.concatenate((np.arange(0, 80, 9), np.arange(80, 181, 12.5)))) if d > 0 or a == 0]
        # The jaw's edge is a silhouette from every side.
        jaw = [(a, d) for d in (9.25, 9.6, 9.95, 10.3, 10.7, 11.2) for a in np.radians(np.arange(0, 101, 5.0))]
        coarse = [(a, d) for a, d in coarse if not (d > 9.0 and d < 11.4 and a <= math.radians(104))]
        coarse = np.array(sorted(set((round(a, 5), round(d, 4)) for a, d in coarse)))
        gap = np.linalg.norm(flat(coarse[:, 0], coarse[:, 1])[:, None] - taken[None], axis=-1).min(1)
        edge = (coarse[:, 0] == 0) | (coarse[:, 0] > 3.14) | (coarse[:, 1] == self.last)
        # Coarse points that would lie on one another give way to the first of them.
        near = np.linalg.norm(flat(coarse[:, 0], coarse[:, 1])[:, None] - flat(coarse[:, 0], coarse[:, 1])[None], axis=-1)
        gap = np.where((np.tril(near < 0.0022, -1)).any(1) & ~edge, 0.0, gap)
        fine = fine[fine[:, 1] < 9.05]
        points = np.vstack((fine, jaw, coarse[gap > np.where(edge, 0.0015, np.where(np.abs(coarse[:, 1] - 10.0) < 0.75, 0.0022, 0.0052))]))
        p = self.base(points[:, 0], points[:, 1])
        near = np.linalg.norm(p[:, None, :2] - rings[1][None], axis=-1).min(1)
        near2 = np.linalg.norm(p[:, None, :2] - rings[2][None], axis=-1).min(1)
        inside = np.zeros(len(p), bool)
        outline = rings[2]
        for (ax, ay), (bx, by) in zip(outline, np.roll(outline, -1, 0)):
            cross = (ay > p[:, 1]) != (by > p[:, 1])
            with np.errstate(divide="ignore", invalid="ignore"):
                inside ^= cross & (p[:, 0] < (bx - ax) * (p[:, 1] - ay) / (by - ay) + ax)
        front = points[:, 0] < 1.3
        points = points[~(front & (inside | (near < 0.0016) | (near2 < 0.0016)))]
        ring_spots = [np.stack(self.find(r[:, 0], r[:, 1]), -1) for r in rings]
        n = len(ring)
        spots = np.vstack(ring_spots + [points])
        plane = flat(spots[:, 0], spots[:, 1])
        edges = [(k, (k + 1) % n) for k in range(n)]
        done = delaunay_2d_cdt([Vector(q) for q in plane], edges, [], 0, 1e-7)
        assert len(done[0]) == len(spots), "The head's points must stay apart."
        order = [o[0] for o in done[3]]
        faces = np.array([[order[k] for k in f] for f in done[2]])
        keep = ~(faces < n).all(1)
        faces = faces[keep]
        centers = spots[faces].mean(1)
        faces = faces[centers[:, 1] > 0.01]
        p = self.at(spots[:, 0], spots[:, 1])
        p[spots[:, 0] == 0, 0] = 0.0
        p[:n, 2] -= 0.0004
        # Outwards.
        normal = np.cross(p[faces[:, 1]] - p[faces[:, 0]], p[faces[:, 2]] - p[faces[:, 0]])
        wrong = (normal * (p[faces].mean(1) - np.array([0, 0.10, MIDDLE]))).sum(1) < 0
        under = p[faces].mean(1)[:, 1] < 0.0
        faces[wrong] = faces[wrong][:, ::-1]
        del under
        # The other half.
        n_all = len(p)
        mirror = p * np.array([-1, 1, 1])
        center = np.nonzero(spots[:, 0] == 0)[0]
        other = np.arange(n_all) + n_all
        other[center] = center
        faces = np.vstack((faces, other[faces][:, ::-1]))
        p = np.vstack((p, mirror))
        spots = np.vstack((spots, spots * np.array([-1, 1])))
        used = np.unique(faces)
        lookup = np.zeros(len(p), int)
        lookup[used] = np.arange(len(used))
        p, spots, faces = p[used], spots[used], lookup[faces]
        true = smooth_normals(p, faces)
        down, angle = spots[:, 1], np.abs(spots[:, 0])
        # Clean light: the face borrows the normals of a plain egg, the nose and lips fade in it.
        egg = unit((p - np.array([0, 0.088, -0.022])) / np.array([0.088, 0.125, 0.098]) ** 2)
        plain = smooth(math.radians(118), math.radians(80), angle) * smooth(10.2, 9.2, down) * smooth(1.0, 3.0, down)
        normals = unit(mix(true, egg, 0.88 * plain[:, None]))
        tone = np.full(len(p), 0.5)
        tone -= 0.5 * smooth(10.6, 11.4, down) * smooth(14.0, 12.5, down)  # Always shade under the jaw.
        skin = self._paint_face()
        uv = skin.uv(np.where(np.abs(p[:, 0]) > 0.0985, np.sign(p[:, 0]) * 0.0985, p[:, 0]), np.clip(p[:, 1], 0.001, 0.199))
        bare = self.flat_uv("skin")
        uv[(down > 10.5) | (angle > 1.75)] = bare
        top = (angle > math.radians(100)) & (down < 8.2) | (down < 3.4)
        uv[top] = self.flat_uv("scalp")
        w = {"J_Bip_C_Head": smooth(-0.035, 0.012, p[:, 1]) * 1.0}
        w["J_Bip_C_Head"] = np.where(down < 10.2, 1.0, w["J_Bip_C_Head"])
        low = smooth(-0.045, -0.085, p[:, 1])
        w["J_Bip_C_Neck"] = (1 - w["J_Bip_C_Head"]) * (1 - low)
        w["J_Bip_C_UpperChest"] = (1 - w["J_Bip_C_Head"]) * low
        part = Part(p, faces, uv, w, SURFACE, normals, true, tone)
        part.line[:] = np.where((angle < 1.2) & (down > 3) & (down < 9.3), 0.85, 1.0) * mix(1.0, 0.10, smooth(9.95, 10.5, down) * smooth(12.6, 11.8, down))
        shut = np.zeros_like(p)
        face_part = (angle < 1.35) & (down < 9)
        dy = np.where(face_part, self.closing(p[:, 0], p[:, 1]), 0.0)
        moving = np.abs(dy) > 1e-6
        shut[moving] = self.on(p[moving, 0], p[moving, 1] + dy[moving], 0.0004) - p[moving]
        part.shapes["Blink"] = shut
        self.parts.append(part)
        self._wall(ring)

    def _wall(self, ring):
        """The thickness of the lids, down to the eyeball."""
        n = len(ring)
        middle = ring.mean(0)
        edge = self.on(ring[:, 0], ring[:, 1], -0.0004)
        deep = edge.copy()
        deep[:, :2] += unit(ring - middle) * 0.0012
        deep[:, 2] -= 0.0044
        p = np.vstack((edge, deep))
        k = np.arange(2 * n) % n
        uv = np.where(((k < len(self.eye["upper"])) & (k > 4))[:, None], self.flat_uv("lash"), self.flat_uv("lid"))
        for side in (1, -1):
            q = p * np.array([side, 1, 1])
            part = self._small(q, grid_faces(2, n, True, side > 0), uv, line=0.0)
            shut = np.zeros_like(q)
            top = np.arange(2 * n) % n < len(self.eye["upper"])
            shut[:, 1] = np.where(top, self.closing(q[:, 0], np.tile(ring[:, 1], 2)), 0)
            part.shapes["Blink"] = shut
            part.tone[:] = 0.3

    def _small(self, p, faces, uv, line=0.0, glow=0.0, tone=0.5, normals=None):
        if normals is None:
            normals = unit((p - np.array([0, 0.088, -0.022])) / np.array([0.088, 0.125, 0.098]) ** 2)
        part = Part(p, faces, np.broadcast_to(uv, (len(p), 2)), {"J_Bip_C_Head": 1.0}, SURFACE, normals, None, tone, glow, line)
        self.parts.append(part)
        return part

    def _facing(self, p, faces):
        """Turns faces towards the front."""
        n = np.cross(p[faces[:, 1]] - p[faces[:, 0]], p[faces[:, 2]] - p[faces[:, 0]])
        faces = faces.copy()
        faces[n[:, 2] < 0] = faces[n[:, 2] < 0][:, ::-1]
        return faces

    def strip(self, rows, uv, **kind):
        """rows: point rows of equal length, laid side by side on both halves of the face."""
        rows = np.array(rows)
        count, n = rows.shape[:2]
        flat = rows.reshape(-1, 3)
        made = []
        for side in (1, -1):
            p = flat * np.array([side, 1, 1])
            made.append(self._small(p, self._facing(p, grid_faces(count, n)), uv, **kind))
        return made

    def eyes(self):
        eye = self.eye
        ix, iy, rx, ry = eye["iris"]
        low = np.minimum(eye["upper"].min(0), eye["lower"].min(0)) - 0.0035
        high = np.maximum(eye["upper"].max(0), eye["lower"].max(0)) + 0.0035
        white, iris = self._paint_eye(low, high)
        # The white: flatter than the face, a little hollow, so that the gaze follows the viewer.
        gx, gy = np.meshgrid(np.linspace(low[0], high[0], 9), np.linspace(high[1], low[1], 8))
        back = self._ball(gx, gy)
        for side in (1, -1):
            q = back.reshape(-1, 3) * np.array([side, 1, 1])
            self._small(q, self._facing(q, grid_faces(8, 9)), white.uv(gx.ravel(), gy.ravel()), glow=0.35, tone=0.8)
        # The iris disc.
        around = np.linspace(0, 2 * np.pi, 29)[:-1]
        disc = np.vstack([[(ix, iy)]] + [np.stack((ix + rx * r * np.cos(around), iy + ry * r * np.sin(around)), -1) for r in (0.5, 1.0)])
        d = self._ball(disc[:, 0], disc[:, 1])
        d[:, 2] += 0.0007
        fan = [(0, 1 + k, 1 + (k + 1) % 28) for k in range(28)]
        faces = np.vstack((fan, grid_faces(2, 28, True) + 1))
        for side in (1, -1):
            q = d * np.array([side, 1, 1])
            local = (disc - (ix, iy)) / (rx, ry)
            uv = iris.uv(local[:, 0] * side, local[:, 1])
            part = self._small(q, self._facing(q, faces), uv, glow=0.55, tone=0.8)
            look = np.zeros_like(q)
            part.shapes["LookSide"] = look + np.array([0.004, 0, 0])
        # Highlights sit on the same side of both eyes.
        for side in (1, -1):
            for ox, oy, sx, sy, count in ((-0.34, 0.40, 0.30, 0.235, 14), (0.40, -0.42, 0.13, 0.11, 10)):
                around = np.linspace(0, 2 * np.pi, count + 1)[:-1]
                spot = np.stack((side * ix + rx * (ox + sx * np.cos(around)), iy + ry * (oy + sy * np.sin(around))), -1)
                q = self._ball(np.abs(spot[:, 0]), spot[:, 1])
                q[:, 0] *= side
                q[:, 2] += 0.0014
                fan = np.array([(0, k, k + 1) for k in range(1, count - 1)])
                self._small(q, self._facing(q, fan), self.flat_uv("shine"), glow=1.0)

    def _ball(self, x, y):
        eye = self.eye
        cx, cy = eye["center"]
        skin = self.on(x, y, plain=True)
        middle = self.on(np.array([cx]), np.array([cy]), plain=True)[0]
        # Between the face's own curve and a flat plate.
        slope = -0.42
        plate = middle[2] + slope * (x - cx)
        out = skin.copy()
        out[..., 2] = mix(skin[..., 2], plate, 0.48) - 0.0042
        # The plate sinks away under the skin outside the lids, most at the outer corner.
        up, low = self.lid(x)
        first, last = eye["upper"][0, 0], eye["upper"][-1, 0]
        beyond = np.maximum.reduce([y - up, low - y, first - x, x - last, 0 * x])
        out[..., 2] -= 1.6 * beyond + 0.0022 * smooth(last - 0.008, last, x)
        return out

    def lashes(self):
        eye, s = self.eye, self.s
        upper = eye["upper"]
        n = len(upper)
        t = np.linspace(0, 1, n)
        way = unit(np.gradient(upper, axis=0))
        out = np.stack((-way[:, 1], way[:, 0]), -1)
        thick = eye["lash"] * Curve([(0, 0.18), (0.12, 0.42), (0.45, 0.82), (0.8, 1.0), (1.0, 0.78)])(t)
        wing = np.array(eye["wing"])
        tip = upper[-1] + wing
        # The last points run out into the wing.
        inner = np.vstack((upper, mix(upper[-1], tip, 0.55) + (0.0, -0.0004), tip))
        outer = np.vstack((upper + out * thick[:, None], mix(upper[-1], tip, 0.55) + out[-1] * thick[-1] * 0.45 + (0, 0.0006), tip + (0.0002, 0.0002)))
        lift = np.concatenate((0.0005 + 0.0022 * np.sin(np.pi * np.clip(t * 0.8 + 0.18, 0, 1)), [0.0016, 0.0010]))
        hidden = np.vstack((upper - out * 0.0003, inner[-2:]))
        rows = [self.on(hidden[:, 0], hidden[:, 1], -0.0035), self.on(inner[:, 0], inner[:, 1], 0.0009),
                self.on(outer[:, 0], outer[:, 1], lift)]
        for part, side in zip(self.strip(rows, self.flat_uv("lash"), tone=0.5, glow=0.4), (1, -1)):
            shut = np.zeros_like(part.p)
            m = n + 2
            base = np.concatenate((upper[:, 1], [upper[-1, 1]] * 2))
            dy = self.closing(np.abs(inner[:, 0]), base)
            for r in range(3):
                shut[r * m:(r + 1) * m, 1] = dy
            # Shut lashes hang down: fold the thick side under the lid's edge.
            edge = part.p[m:2 * m, 1]
            shut[2 * m:, 1] -= (part.p[2 * m:, 1] - edge) * 1.25 * smooth(0.0, 0.002, -dy)
            shut[2 * m:, 2] += 0.0004
            part.shapes["Blink"] = shut
        # Two short points behind the wing, and the corner under it.
        for at, reach, wide in ((14, (0.0070, 0.0040), 0.0028), (11, (0.0052, 0.0056), 0.0024)):
            if s["rows"] is MAN:
                continue
            root = upper[at] + out[at] * thick[at] * 0.35
            a, b, c = root - way[at] * wide, root + way[at] * wide, root + np.array(reach) * (eye["lash"] / 0.0042)
            tri = np.array([a, b, c])
            rows = self.on(tri[:, 0], tri[:, 1], np.array([0.0020, 0.0020, 0.0030]))
            for side in (1, -1):
                q = rows * np.array([side, 1, 1])
                part = self._small(q, self._facing(q, np.array([[0, 1, 2]])), self.flat_uv("lash"), glow=0.4)
                dy = float(self.closing(upper[at, 0], upper[at, 1]))
                part.shapes["Blink"] = np.array([[0, dy - 0.002, 0], [0, dy - 0.002, 0], [0, dy - 0.0085, 0.0005]])
        # The lower lashes: a fine line that starts at the outer corner.
        lower = eye["lower"][:10]
        way = unit(np.gradient(lower, axis=0))
        down = np.stack((-way[:, 1], way[:, 0]), -1)
        thick = 0.0019 * Curve([(0, 1.0), (0.35, 0.75), (1.0, 0.12)])(np.linspace(0, 1, 10))
        far = lower + down * thick[:, None]
        rows = [self.on(lower[:, 0], lower[:, 1], -0.002), self.on(lower[:, 0], lower[:, 1], 0.0006), self.on(far[:, 0], far[:, 1], 0.0005)]
        self.strip(rows, self.flat_uv("lash_low"), glow=0.3)

    def brows(self):
        s = self.s
        line = spline(np.array(s["brow_line"]) + np.array(s["eye_shift"]) * 0.5, 13)
        t = np.linspace(0, 1, 13)
        wide = np.interp(t, np.linspace(0, 1, len(s["brow_width"])), s["brow_width"])
        way = unit(np.gradient(line, axis=0))
        out = np.stack((-way[:, 1], way[:, 0]), -1)
        top, low = line + out * wide[:, None] * 0.5, line - out * wide[:, None] * 0.5
        rows = [self.on(top[:, 0], top[:, 1], 0.0012), self.on(line[:, 0], line[:, 1], 0.0017), self.on(low[:, 0], low[:, 1], 0.0012)]
        for part, side in zip(self.strip(rows, self.flat_uv("brow"), glow=0.25), (1, -1)):
            x = np.abs(part.p[:, 0])
            if side > 0:
                part.p[:, 1] += s["brow_raise"] * smooth(0.012, 0.045, x)
            near = smooth(0.055, 0.020, x)
            part.shapes["Angry"] = np.stack((0 * x, -0.0072 * near + 0.0012 * (1 - near), 0.0010 * near), -1)
            part.shapes["Smile"] = np.stack((0 * x, 0.0024 + 0.0012 * (1 - near), 0 * x), -1)
            part.shapes["Surprise"] = np.stack((0 * x, 0.0068 + 0 * x, -0.0004 + 0 * x), -1)

    def mouth(self):
        """A drawn line with a mouth folded inside it, which the expressions open."""
        s = self.s
        half, y0, smile = s["mouth"], s["mouth_y"], s["smile"]
        n = 17
        t = np.linspace(-1, 1, n)
        # The line dips under the upper lip's middle and lifts at the corners.
        line = y0 + smile * (t**2) * 1.6 + s["smirk"] * np.clip(t, 0, 1) ** 1.5 - 0.0007 * bump(t, 0.0, 0.22) + 0.0005 * bump(np.abs(t), 0.42, 0.3)
        thick = 0.00074 + 0.00034 * bump(t, 0, 0.30) + 0.00055 * bump(np.abs(t), 0.93, 0.10)
        x = t * half

        def put(upper, lower, wide, lift):
            """Rows of the line's upper edge, the opening's two edges, and the line's lower edge."""
            up, low = line + upper, line + lower
            return [self.on(x * wide, up + thick, lift), self.on(x * wide, up - thick * 0.2, lift),
                    self.on(x * wide, low + thick * 0.2, lift), self.on(x * wide, low - thick * 0.7, lift)]

        rows = put(0 * t, 0 * t, 1.0, 0.0006)
        arch = np.sqrt(np.clip(1 - t**2, 0, 1))
        poses = {
            "Smile": put(0.0030 * t**2 - 0.0002, 0.0030 * t**2 - 0.0095 * arch, 1.16, 0.0008),
            "Angry": put(-0.0022 * t**2 + 0.0006, -0.0022 * t**2 - 0.0002, 0.92, 0.0006),
            "Surprise": put(0.0032 * arch, -0.0062 * arch, 0.52, 0.0008),
        }
        inside = self.mouth_area
        for first, name in ((0, "line"), (1, "in"), (2, "line")):
            p = np.vstack(rows[first:first + 2])
            if name == "in":
                uv = np.vstack((inside.uv(t, np.full(n, 1.0)), inside.uv(t, np.full(n, 0.0))))
            else:
                uv = self.flat_uv("mouth")
            part = self._small(p, self._facing(p + np.repeat([[0, 1e-5, 0], [0, 0, 0]], n, 0), grid_faces(2, n)), uv, glow=0.25)
            for pose, there in poses.items():
                part.shapes[pose] = np.vstack(there[first:first + 2]) - p

    def ears(self):
        """A simple shell: a rim, a hollow, and a lobe."""
        outline = spline(np.array([
            (0.000, 0.066), (-0.006, 0.060), (-0.013, 0.064), (-0.019, 0.076), (-0.0235, 0.092),
            (-0.022, 0.104), (-0.013, 0.109), (-0.004, 0.105), (0.001, 0.096)]), 19)
        middle = np.array([-0.0075, 0.086])
        rows = []
        # Rings from the back of the ear over the rim into the hollow: size and distance from the head.
        for size, out in ((0.55, -0.003), (0.93, 0.003), (1.03, 0.0065), (0.97, 0.0090), (0.80, 0.0082), (0.62, 0.0045), (0.25, 0.0038)):
            q = middle + (outline - middle) * size * 0.84
            lean = np.clip(-q[:, 0], 0, 1) * 0.42
            rows.append(np.stack((np.full(len(q), out) + lean, q[:, 1], q[:, 0] - 0.012), -1))
        n = len(outline)
        rows = np.array(rows).reshape(-1, 3)
        faces = grid_faces(7, n, False)
        size = 1.0
        x0 = self.base(np.array([math.pi / 2]), np.array([5.6]))[0, 0] - 0.0045
        for side in (1, -1):
            p = rows * size + np.array([x0, 0, 0])
            p = p * np.array([side, 1, 1])
            shade = np.repeat(np.array([0, 0, 0, 0, 0.3, 1.0, 1.0]), n)
            uv = np.where(shade[:, None] > 0.5, self.flat_uv("ear"), self.flat_uv("skin"))
            f = faces if side < 0 else faces[:, ::-1]
            part = Part(p, f, uv, {"J_Bip_C_Head": 1.0}, SURFACE)
            part.line = np.repeat(np.array([0, 1.0, 1.0, 0, 0, 0, 0]), n)
            self.parts.append(part)

    # Paint. The face takes 704 pixels, the eyes and flat colors the strip beside it.

    FLAT = ["skin", "lash", "lash_low", "brow", "mouth", "shine", "lid", "ear", "scalp", "nail", "extra", "extra2"]

    def flat_uv(self, name):
        k = self.FLAT.index(name)
        return (np.array([24 + 48 * k, 1024 - 24]) / 1024.0)

    def palette(self):
        s = self.s
        skin = rgb(s["skin"])
        colors = dict(
            skin=skin, lash=s["lash"], lash_low=tint(tint(s["lash"], "8a4a48", 0.45), skin, 0.25), brow=s["brow"], mouth=tint("7a2f35", s["lash"], 0.25),
            shine="ffffff", lid=tint(skin, s["blush"], 0.55), ear=tint(skin, s["blush"], 0.42), scalp=s["scalp"],
            nail=tint(skin, "ff9d95", 0.38), extra=s.get("extra", "ffffff"), extra2=s.get("extra2", "ffffff"),
        )
        for k, name in enumerate(self.FLAT):
            self.sheet.area(48 * k, 1024 - 48, 48, 48, (0, 0, 1, 1)).fill(colors[name])

    def _paint_face(self):
        s, eye = self.s, self.eye
        a = self.sheet.area(0, 0, 704, 704, (-0.1, 0.0, 0.1, 0.2))
        skin, blush = rgb(s["skin"]), rgb(s["blush"])
        a.fill(skin)
        ex, ey = eye["center"]
        for side in (1, -1):
            a.ellipse(side * 0.048, 0.0645, 0.021, 0.0105, blush, 0.30, 1.0)
            # Warm shadow in the socket and beside the nose.
            a.ellipse(side * (ex + 0.002), ey + 0.0165, 0.026, 0.0085, tint(skin, blush, 0.85), 0.24, 1.0)
            a.ellipse(side * 0.0165, ey + 0.004, 0.006, 0.014, blush, 0.12, 1.0)
            crease = eye["upper"][3:] + np.array([0.0002, 0.0060])
            crease[:, 1] += np.linspace(-0.0012, 0.0008, len(crease))
            a.line(crease * (side, 1), [0.0002, 0.0009, 0.0011, 0.0002], tint(skin, "a04a50", 0.55))
            under = eye["lower"][3:-3] + np.array([0.0, -0.0036])
            a.line(under * (side, 1), [0.0001, 0.0006, 0.0001], tint(skin, blush, 0.75))
        # The hair's shade on the forehead: soft, and only near the hairline.
        a.paint(lambda x, y: 0.5 * smooth(0.128, 0.165, y), tint(skin, "c98f9f", 0.45))
        drop = s["nose_drop"]
        # Under the nose: a small painted shadow, and a light on its tip.
        a.shape([(-0.0030, 0.0532 - drop), (0.0, 0.0543 - drop), (0.0030, 0.0532 - drop), (0.0, 0.0516 - drop)], tint(skin, "b05a5e", 0.42))
        a.ellipse(0.0, 0.0600 - drop, 0.0042, 0.0034, blush, 0.22, 0.9)
        m = s["mouth_y"]
        lip = rgb(s["lip"])
        a.ellipse(0, m - 0.0036, s["mouth"] * 0.62, 0.0034, lip, 0.42, 0.7)
        a.ellipse(0, m + 0.0022, s["mouth"] * 0.62, 0.0022, lip, 0.32, 0.7)
        a.ellipse(0, m - 0.0100, 0.0070, 0.0011, tint(skin, "a8505a", 0.40), 0.75, 0.5)
        self.area = a
        if "marks" in s:
            s["marks"](a, self)
        return a

    def _paint_eye(self, low, high):
        s, eye = self.s, self.eye
        white = self.sheet.area(704, 330, 320, 250, (low[0], low[1], high[0], high[1]))
        white.fade("ffffff", "f3f1fb")
        up = eye["upper"]
        # The lid and lashes throw a cool shadow on the ball.
        shadow = np.vstack((up + (0, 0.004), (up - np.stack((0 * up[:, 0], 0.0042 + 0 * up[:, 0]), -1))[::-1]))
        white.polygon(shadow, "aab2d6")
        white.ellipse(up[0, 0] + 0.001, up[0, 1] - 0.0015, 0.0036, 0.0026, "f0b7ac", 0.9, 0.5)
        iris = self.sheet.area(704, 0, 320, 330, (-1.04, -1.04, 1.04, 1.04))
        dark, main, light = (rgb(c) for c in s["iris"])

        def draw(x, y):
            r = np.hypot(x, y)
            angle = np.arctan2(y, x)
            up_down = smooth(-0.75, 0.55, y)[..., None]
            color = mix(light, main, smooth(-0.95, 0.05, y)[..., None])
            color = mix(color, mix(dark, main, 0.28), smooth(-0.05, 0.75, y)[..., None])
            # Rays around the pupil.
            ray = 0.5 + 0.5 * np.sin(angle * 34 + 2.0 * np.sin(angle * 5))
            color = mix(color, mix(main, light, 0.85), (ray * smooth(0.42, 0.62, r) * smooth(0.90, 0.66, r) * 0.34)[..., None] * (1.0 - 0.7 * up_down))
            # A bright bowl low in the eye.
            bowl = smooth(0.86, 0.80, np.hypot(x / 0.92, (y + 0.02) / 0.94)) * smooth(0.60, 0.68, np.hypot(x / 1.02, (y - 0.12) / 1.02)) * smooth(-0.10, -0.34, y)
            color = mix(color, mix(light, np.ones(3), 0.35), 0.75 * bowl[..., None])
            # Dark ring.
            ring = smooth(0.84, 0.90, r + 0.03 * y)
            return mix(color, dark, ring[..., None])

        iris.paint(draw)
        if s["pupil"] == "slit":
            iris.shape([(0, 0.50), (0.17, 0.06), (0, -0.42), (-0.17, 0.06)], tint(dark, "000000", 0.45))
        elif s["pupil"] == "ring":
            iris.ellipse(0, 0.05, 0.36, 0.38, tint(dark, "000000", 0.35))
            iris.ellipse(0, 0.05, 0.20, 0.22, light)
            iris.ellipse(0, 0.05, 0.13, 0.15, tint(dark, "000000", 0.45))
        else:
            iris.ellipse(0, 0.05, 0.32, 0.36, tint(dark, "000000", 0.45))
        # Shadow of the lid.
        iris.paint(lambda x, y: smooth(0.40, 0.46, y + 0.10 * x * x) * 0.45, tint(dark, "000000", 0.3))
        self.mouth_area = self.sheet.area(704, 590, 160, 110, (-1, 0, 1, 1))
        self.mouth_area.fill("6d2230")
        self.mouth_area.box(-1, 0.80, 1, 1.0, "fff6f2")
        self.mouth_area.shape([(-0.62, 0.0), (-0.3, 0.36), (0, 0.30), (0.3, 0.36), (0.62, 0.0)], "e2777b")
        return white, iris

    def build(self, ears=True):
        self.palette()
        self.head()
        self.eyes()
        self.lashes()
        self.brows()
        self.mouth()
        if ears:
            self.ears()
        return self.parts
