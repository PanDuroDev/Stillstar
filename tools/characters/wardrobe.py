"""Bodies as measured outlines, and the clothes, hands and shoes that are built around them.

Every garment is a surface in body coordinates: (turn, height) on the torso and legs, (turn, x)
on the arms. turn is in degrees, 0 is the front and 90 the character's left. The same
coordinates are used for paint, so a seam or a trim lies where its numbers say.

Rules used here: the thigh is widest just under the pelvis, the calf's back swells high on the
shin, the forearm is thickest after the elbow; knuckles lie on an arc that falls from the middle
finger to the little one, the thumb leaves the palm at about 45 degrees and its base is a wedge;
fingers are as long as the palm on women, a little shorter on men; a foot is about as long as
the head is high; joints get at least four rings.
"""

import math

import numpy as np

import figure as skin
from core import Curve, Part, bump, grid_faces, mix, smooth, smooth_normals, spline, unit

# Plain height, half width, front, back.
WOMAN_TORSO = [
    (0.770, 0.116, 0.066, -0.096), (0.830, 0.132, 0.076, -0.105), (0.875, 0.134, 0.079, -0.104), (0.930, 0.121, 0.078, -0.086),
    (0.985, 0.101, 0.074, -0.066), (1.030, 0.091, 0.070, -0.060), (1.080, 0.094, 0.075, -0.066), (1.130, 0.103, 0.088, -0.076),
    (1.175, 0.112, 0.098, -0.085), (1.220, 0.118, 0.085, -0.091), (1.262, 0.119, 0.062, -0.091), (1.290, 0.112, 0.044, -0.085),
    (1.308, 0.094, 0.030, -0.077), (1.322, 0.066, 0.019, -0.069), (1.334, 0.045, 0.014, -0.063), (1.352, 0.037, 0.012, -0.058),
]
MAN_TORSO = [
    (0.770, 0.116, 0.074, -0.094), (0.830, 0.128, 0.082, -0.102), (0.875, 0.129, 0.084, -0.100), (0.930, 0.122, 0.084, -0.086),
    (0.985, 0.116, 0.083, -0.076), (1.030, 0.116, 0.084, -0.074), (1.080, 0.124, 0.090, -0.082), (1.130, 0.137, 0.099, -0.092),
    (1.175, 0.148, 0.106, -0.099), (1.220, 0.155, 0.101, -0.104), (1.262, 0.155, 0.080, -0.103), (1.290, 0.146, 0.056, -0.096),
    (1.308, 0.122, 0.039, -0.087), (1.322, 0.090, 0.027, -0.078), (1.334, 0.062, 0.021, -0.070), (1.352, 0.048, 0.018, -0.065),
]
# Plain height, offset outwards and forwards from the joint line, half width, front, back.
WOMAN_LEG = [
    (0.868, 0.004, 0.0, 0.076, 0.078, 0.098), (0.800, 0.003, 0.0, 0.077, 0.077, 0.086), (0.720, 0.001, 0.0, 0.069, 0.071, 0.071),
    (0.620, -0.001, 0.0, 0.058, 0.061, 0.060), (0.545, 0.000, 0.0, 0.048, 0.052, 0.049), (0.505, 0.000, -0.002, 0.0445, 0.050, 0.044),
    (0.460, 0.001, -0.006, 0.0445, 0.045, 0.050), (0.390, 0.003, -0.012, 0.0485, 0.042, 0.058), (0.330, 0.002, -0.014, 0.0450, 0.040, 0.053),
    (0.240, 0.000, -0.018, 0.0355, 0.036, 0.040), (0.150, -0.001, -0.024, 0.0285, 0.032, 0.032), (0.095, -0.001, -0.028, 0.0285, 0.034, 0.034),
]
MAN_LEG = [
    (0.868, 0.002, 0.0, 0.078, 0.082, 0.094), (0.800, 0.002, 0.0, 0.079, 0.082, 0.086), (0.720, 0.001, 0.0, 0.073, 0.077, 0.074),
    (0.620, 0.000, 0.0, 0.063, 0.068, 0.064), (0.545, 0.000, 0.0, 0.054, 0.058, 0.053), (0.505, 0.000, -0.002, 0.051, 0.057, 0.049),
    (0.460, 0.001, -0.006, 0.051, 0.051, 0.056), (0.390, 0.004, -0.012, 0.055, 0.048, 0.064), (0.330, 0.003, -0.014, 0.051, 0.046, 0.058),
    (0.240, 0.000, -0.018, 0.041, 0.041, 0.045), (0.150, -0.001, -0.024, 0.034, 0.037, 0.037), (0.095, -0.001, -0.028, 0.034, 0.039, 0.039),
]
# Plain x, half height, half depth.
WOMAN_ARM = [
    (0.070, 0.044, 0.046), (0.109, 0.0425, 0.044), (0.150, 0.0385, 0.041), (0.200, 0.0345, 0.036), (0.260, 0.031, 0.032),
    (0.328, 0.0275, 0.029), (0.370, 0.0290, 0.0305), (0.420, 0.0270, 0.028), (0.480, 0.0220, 0.024), (0.525, 0.0180, 0.0222), (0.548, 0.0165, 0.0225),
]
MAN_ARM = [
    (0.070, 0.052, 0.056), (0.109, 0.0515, 0.055), (0.150, 0.0475, 0.052), (0.200, 0.0435, 0.046), (0.260, 0.039, 0.040),
    (0.328, 0.0345, 0.036), (0.370, 0.0365, 0.0385), (0.420, 0.0340, 0.035), (0.480, 0.0275, 0.029), (0.525, 0.0220, 0.0265), (0.548, 0.0190, 0.0260),
]


class Wardrobe:
    def __init__(self, figure, sheet, skin_sheet_uv, man=False, bulk=1.0):
        self.fig, self.sheet, self.bare = figure, sheet, skin_sheet_uv
        self.man = man
        self.torso_table = Curve(MAN_TORSO if man else WOMAN_TORSO)
        self.leg_table = Curve(MAN_LEG if man else WOMAN_LEG)
        self.arm_table = Curve(MAN_ARM if man else WOMAN_ARM)
        self.bulk = bulk
        self.parts = []
        self.skyline = np.zeros(sheet.size, int)
        self.coat = None
        self.bones, self.springs = [], []

    # Paint.

    def area(self, w, h, bounds, paint):
        """Reserves a rectangle of the outfit's texture and paints it. paint: color or function(area)."""
        size = self.sheet.size
        # The lowest free place along the skyline of what is already there.
        best = min(range(0, size - w + 1, 4), key=lambda at: (self.skyline[at:at + w].max(), at))
        x, y = best, int(self.skyline[best:best + w].max())
        assert y + h <= size, "The outfit's texture is full."
        self.skyline[x:x + w] = y + h
        a = self.sheet.area(x + 3, y + 3, w - 6, h - 6, bounds)
        if callable(paint):
            paint(a)
        else:
            a.fill(paint)
        self.sheet.bleed(x + 3, y + 3, w - 6, h - 6, 3)
        return a

    def swatch(self, color):
        return self.area(16, 16, (0, 0, 1, 1), color).uv(0.5, 0.5)

    # Body coordinates to the character's space.

    def torso(self, turn, height, out=0.0):
        turn, height, out = np.broadcast_arrays(*(np.asarray(v, float) for v in (turn, height, out)))
        a = np.radians(turn)
        w, front, back = np.moveaxis(self.torso_table(height), -1, 0) * self.bulk
        s, c = np.sin(a), np.cos(a)
        middle = (front + back) / 2 * 0.5 - 0.004
        n = 2.0 / 2.25
        x = (w + out) * np.sign(s) * np.abs(s) ** n
        z = middle + np.where(c >= 0, front + out - middle, middle - back + out) * np.sign(c) * np.abs(c) ** n
        return np.stack((x, self.fig.y(height), z), -1)

    def torso_weights(self, p, height):
        """p in the character's space."""
        wide = 1 + self.fig.shoulder / 0.109 * smooth(1.10, 1.25, height)
        return skin.torso(p[..., 0] / wide, height)

    def leg(self, side, turn, height, out=0.0):
        turn, height, out = np.broadcast_arrays(*(np.asarray(v, float) for v in (turn, height, out)))
        k = 1 if side == "L" else -1
        a = np.radians(turn) * k  # 90 is the outer side of either leg.
        cx, cz, w, front, back = np.moveaxis(self.leg_table(height), -1, 0)
        s, c = np.sin(a) * k, np.cos(a)
        x = 0.077 * self.fig.leg + cx + (w * self.bulk + out) * s
        z = cz + np.where(c >= 0, front * self.bulk + out, back * self.bulk + out) * c
        return np.stack((x * k, height * self.fig.leg, z), -1)

    def arm(self, side, turn, x, out=0.0):
        """turn 0 is the upper edge in the T-pose, 90 the front."""
        turn, x, out = np.broadcast_arrays(*(np.asarray(v, float) for v in (turn, x, out)))
        k = 1 if side == "L" else -1
        a = np.radians(turn)
        up, deep = np.moveaxis(self.arm_table(x), -1, 0) * self.bulk
        elbow = -0.003 * bump(x, 0.328, 0.05)
        return np.stack((self.fig.x(x) * k, self.fig.shoulder_y + (up + out) * np.cos(a), skin.ARM_Z + elbow + (deep + out) * np.sin(a)), -1)

    # Surfaces.

    def _add(self, p, faces, uv, weights, surface="Outfit", outward=None, **kind):
        part = Part(p, faces, uv, weights, surface, **kind)
        if outward is not None and ((part.p - outward) * smooth_normals(part.p, part.f)).sum() < 0:
            part.f = part.f[:, ::-1]
            part.n = part.h = smooth_normals(part.p, part.f)
        self.parts.append(part)
        return part

    def sheet_of(self, place, weigh, turns, along, area, out=0.0, closed=True, hem=(0.0, 0.0), thick=0.0, lining=None, fold=None, uv_along=None, inner_tone=0.12):
        """A garment surface over a grid of turns and heights (or x along an arm).

        place(turn, along, out) gives points, weigh(points, along) weights. out: number or
        function(turn, along). hem: depth to which the first and last edge turn inwards.
        thick: a second layer inside at this distance, painted with the lining's uv."""
        turns, along = np.asarray(turns, float), np.asarray(along, float)
        T, A = np.meshgrid(turns, along)
        if closed:
            T = T[:, :-1] if abs(turns[-1] - turns[0]) >= 359.9 else T
            A = A[:, : T.shape[1]]
        gap = out(T, A) if callable(out) else np.full(T.shape, float(out))
        if fold is not None:
            gap = gap + fold(T, A)
        rows, columns = T.shape
        layers_p, layers_uv, layers_a = [place(T, A, gap)], [area.uv(T, A)], [A]
        ends = []
        for depth, row in ((hem[0], 0), (hem[1], -1)):
            if depth > 0:
                ends.append((row, depth))
        p, uv, a = layers_p[0], layers_uv[0], A
        seam = closed
        tone = np.full((rows, columns), 0.5)
        if thick > 0:
            inside = place(T, A, gap - thick)
            uv_in = np.broadcast_to(lining, inside.shape[:2] + (2,)) if lining is not None and np.ndim(lining) == 1 else (lining or area).uv(T, A)
            p = np.concatenate((p, inside[::-1]), 0)
            uv = np.concatenate((uv, uv_in[::-1]), 0)
            a = np.concatenate((a, A[::-1]), 0)
            tone = np.concatenate((tone, np.full((rows, columns), inner_tone)), 0)
            faces = grid_faces(2 * rows, columns, closed)
            # Close the first edge, and both sides of an open garment.
            base = np.array([[(2 * rows - 1) * columns + c, (2 * rows - 1) * columns + (c + 1) % columns, (c + 1) % columns, c] for c in range(columns if closed else columns - 1)])
            faces = np.vstack((faces, base[:, [0, 1, 2]], base[:, [0, 2, 3]]))
            if not closed:
                for c, flip in ((0, False), (columns - 1, True)):
                    for r in range(rows - 1):
                        q = [r * columns + c, (r + 1) * columns + c, (2 * rows - 2 - r) * columns + c, (2 * rows - 1 - r) * columns + c]
                        q = q if flip else q[::-1]
                        faces = np.vstack((faces, [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]))
        else:
            for row, depth in ends:
                # The edge folds in: once around its thickness and then up inside.
                for inset, deep, dark in ((0.0035, 0.0, 0.5), (0.0045, depth, 0.0)):
                    sign = 1 if row == 0 else -1
                    step = np.sign(along[-1] - along[0]) * sign * deep
                    A2 = A[row] + step
                    ring = place(T[row], A2, gap[row] - inset)
                    uv2 = area.uv(T[row], A[row])
                    if row == 0:
                        p, uv, a, tone = np.vstack((ring[None], p)), np.vstack((uv2[None], uv)), np.vstack((A2[None], a)), np.vstack((np.full((1, columns), dark), tone))
                    else:
                        p, uv, a, tone = np.vstack((p, ring[None])), np.vstack((uv, uv2[None])), np.vstack((a, A2[None])), np.vstack((tone, np.full((1, columns), dark)))
            faces = grid_faces(p.shape[0], columns, closed)
        flat = p.reshape(-1, 3)
        uv = np.array(uv).reshape(-1, 2)
        weights = {k: np.asarray(v).reshape(-1) for k, v in weigh(p, a).items()}
        if seam:
            # Split the seam, so that the paint does not run backwards over it.
            last = np.arange(0, len(flat), columns)
            n = len(flat)
            extra = {i: n + k for k, i in enumerate(last)}
            for f in faces:
                here = f % columns
                if here.max() == columns - 1 and here.min() == 0:
                    for j in range(3):
                        if f[j] % columns == 0:
                            f[j] = extra[f[j]]
            flat = np.vstack((flat, flat[last]))
            back = area.uv(np.full(len(last), turns[-1]), a.reshape(-1)[last])
            back[:, 1] = uv[last, 1]
            if thick > 0 and lining is not None and np.ndim(lining) == 1:
                back[rows:] = uv[last][rows:]
            uv = np.vstack((uv, back))
            weights = {k: np.concatenate((v, v[last])) for k, v in weights.items()}
            tone = np.concatenate((tone.reshape(-1), tone.reshape(-1)[last]))
        # Outside is where the first layer looks away from its own middle line.
        test = p[0 if thick > 0 else p.shape[0] // 2]
        part = Part(flat, faces, uv, weights, "Outfit", tone=tone.reshape(-1))
        inner = place(T, A, gap - 0.01)
        outer = place(T, A, gap)
        start = 0 if thick > 0 or hem[0] <= 0 else 2
        normal = part.n[start * columns:(start + rows) * columns]
        if (normal * (outer - inner).reshape(-1, 3)).sum() < 0:
            part.f = part.f[:, ::-1]
            part.n = part.h = smooth_normals(part.p, part.f)
        del test
        self.parts.append(part)
        return part

    def around(self, count=28, first=-180.0, last=180.0):
        return np.linspace(first, last, count + 1)

    def on_torso(self, turns, heights, area, **kind):
        return self.sheet_of(self.torso, lambda p, h: self.torso_weights(p, h), turns, heights, area, **kind)

    def on_leg(self, side, turns, heights, area, **kind):
        return self.sheet_of(lambda t, h, o: self.leg(side, t, h, o), lambda p, h: skin.leg(h, side), turns, heights, area, **kind)

    def on_arm(self, side, turns, xs, area, **kind):
        k = 1 if side == "L" else -1
        return self.sheet_of(lambda t, x, o: self.arm(side, t, x, o), lambda p, x: skin.arm(x * k), turns, xs, area, **kind)

    def trousers(self, area_top, area_leg, top, bottom, out_top, out_leg, crotch=0.795, count=28, rows=22, hem=0.02, fold=None):
        """One surface from the belt over the crotch into both legs.
        out_top(turn, height), out_leg(turn, height)."""
        half = count // 2
        turns = np.linspace(-180, 180, count + 1)[:-1]
        heights = np.linspace(top, crotch, 7)
        T, H = np.meshgrid(turns, heights)
        upper = self.torso(T, H, out_top(T, H))
        p = [upper.reshape(-1, 3)]
        uv = [area_top.uv(T, H).reshape(-1, 2)]
        w = [skin.pelvis(upper[..., 0], H)]
        w = [{k: v.reshape(-1) for k, v in w[0].items()}]
        faces = [grid_faces(len(heights), count, True)]
        # The seam's texture: a doubled column at the back.
        edge = upper[-1]
        front, back = half, 0  # Columns at turn 0 and -180.
        bridge = 5
        t = np.linspace(0, 1, bridge + 2)[1:-1]
        low = 0.030 * np.sin(np.pi * t)
        cross = mix(edge[front], edge[back], t[:, None]) * np.array([0, 1, 1]) - np.stack((0 * low, low * 0.35, 0 * low), -1)
        start = len(p[0])
        p.append(cross)
        uv.append(area_top.uv(np.zeros(bridge), np.full(bridge, crotch)))
        w.append({k: v.reshape(-1) for k, v in skin.pelvis(cross[:, 0], np.full(bridge, crotch)).items()})
        base = (len(heights) - 1) * count
        at = start + bridge
        for side in "LR":
            k = 1 if side == "L" else -1
            # Loop around the leg: from the front over the outside to the back, then the bridge.
            if side == "L":
                loop = [base + (front + j) % count for j in range(half + 1)]
            else:
                loop = [base + (front - j) % count for j in range(half + 1)]
            loop += [start + bridge - 1 - j for j in range(bridge)]
            n = len(loop)
            angles = np.concatenate((np.linspace(0, 180, half + 1), 180 + 180 * (np.arange(bridge) + 1) / (bridge + 1)))
            hs = crotch - 0.012 - (crotch - 0.012 - bottom) * np.linspace(0, 1, rows) ** 0.92
            known = np.vstack(p)[loop]
            grid = []
            for j, h in enumerate(hs):
                ring = self.leg(side, angles, h, out_leg(angles, np.full(n, h)) + (fold(angles, np.full(n, h)) if fold else 0.0))
                share = smooth(crotch, crotch - 0.110, h)
                start_ring = known + np.array([0, float(self.fig.y(h) - self.fig.y(crotch)), 0])
                grid.append(mix(start_ring, ring, share))
            if hem:
                for inset, deep in ((0.0035, 0.0), (0.0045, hem)):
                    grid.append(self.leg(side, angles, bottom + deep, out_leg(angles, np.full(n, bottom)) - inset))
            grid = np.array(grid)
            hs_all = np.concatenate((hs, [bottom, bottom + hem] if hem else []))
            m = len(hs_all)
            p.append(grid.reshape(-1, 3))
            A, HH = np.meshgrid(np.where(angles > 180, angles - 360, angles), hs_all)
            uv.append(area_leg[side].uv(A, np.maximum(HH, bottom)).reshape(-1, 2) if isinstance(area_leg, dict) else area_leg.uv(A, np.maximum(HH, bottom)).reshape(-1, 2))
            share = smooth(crotch, crotch - 0.060, HH.reshape(-1))
            a = skin.pelvis(grid.reshape(-1, 3)[:, 0], HH.reshape(-1))
            b = skin.leg(HH.reshape(-1), side)
            w.append({name: a.get(name, 0) * (1 - share) + b.get(name, 0) * share for name in set(a) | set(b)})
            f = grid_faces(m, n, True) + at
            first = np.array([[loop[c], loop[(c + 1) % n], at + (c + 1) % n, at + c] for c in range(n)])
            f = np.vstack((first[:, [0, 1, 2]], first[:, [0, 2, 3]], f))
            if side == "R":
                f = f[:, ::-1]
            faces.append(f if True else None)
            at += m * n
            del k
        count_all = sum(len(q) for q in p)
        names = set().union(*w)
        weights = {name: np.concatenate([part.get(name, np.zeros(len(q))) for part, q in zip(w, p)]) for name in names}
        flat = np.vstack(p)
        assert count_all == len(flat)
        # Upper and leg faces may wind differently: fix each by itself.
        fixed = []
        for f, middle in zip(faces, ((0, 0), (1, 0), (-1, 0))):
            center = flat[f].mean(1)
            axis = np.stack((np.full(len(center), middle[0] * 0.077 * self.fig.leg), center[:, 1], np.full(len(center), -0.01)), -1)
            normal = np.cross(flat[f[:, 1]] - flat[f[:, 0]], flat[f[:, 2]] - flat[f[:, 0]])
            fixed.append(f if (normal * (center - axis)).sum() > 0 else f[:, ::-1])
        uv = np.vstack(uv)
        f = np.vstack(fixed)
        flat, uv, weights, f = self._split_wrapped(flat, uv, weights, f, area_top)
        part = Part(flat, f, uv, weights, "Outfit")
        self.parts.append(part)
        return part

    def _split_wrapped(self, p, uv, weights, faces, area):
        """Gives triangles that cross the back seam their own corners on the far edge."""
        x0 = area.rect[0] / area.sheet.size
        x1 = (area.rect[0] + area.rect[2]) / area.sheet.size
        faces = faces.copy()
        top = area.rect[1] / area.sheet.size, (area.rect[1] + area.rect[3]) / area.sheet.size
        extra, made = {}, []
        for f in faces:
            u = uv[f, 0]
            if u.max() - u.min() > (x1 - x0) * 0.5 and (uv[f, 1] <= top[1]).all() and (uv[f, 1] >= top[0]).all():
                for j in range(3):
                    if u[j] < (x0 + x1) / 2:
                        if f[j] not in extra:
                            extra[f[j]] = len(p) + len(made)
                            made.append(f[j])
                        f[j] = extra[f[j]]
        if made:
            more = uv[made].copy()
            more[:, 0] = x1 - 0.7 / area.sheet.size
            p, uv = np.vstack((p, p[made])), np.vstack((uv, more))
            weights = {k: np.concatenate((v, v[made])) for k, v in weights.items()}
        return p, uv, weights, faces

    # Things on a surface.

    def plate(self, place, weigh, center, size, area, out=0.0, height=0.006, round_corners=0.25, tilt=0.0, cells=(5, 5), bevel=0.75, corners=None):
        """A raised patch, such as a pocket or a guard. center and size in surface coordinates
        (degrees and metres of height). corners: four points instead of center and size."""
        nx, ny = cells
        gx, gy = np.meshgrid(np.linspace(-1, 1, nx), np.linspace(-1, 1, ny))
        r = round_corners
        big = np.maximum(np.abs(gx), np.abs(gy))
        length = np.hypot(gx, gy)
        k = mix(1.0, big / np.maximum(length, 1e-9), r)
        sx, sy = gx * k, gy * k

        def spot(scale):
            x, y = sx * scale, sy * scale
            if corners is not None:
                c = np.asarray(corners, float)  # Top left, top right, bottom right, bottom left.
                u, v = (x + 1) / 2, (1 - y) / 2
                q = (c[0] * ((1 - u) * (1 - v))[..., None] + c[1] * (u * (1 - v))[..., None] + c[2] * (u * v)[..., None] + c[3] * ((1 - u) * v)[..., None])
                return q[..., 0], q[..., 1]
            c, s = math.cos(tilt), math.sin(tilt)
            ratio = size[0] / size[1]
            xx, yy = x * c - y * s / ratio * 1.0, x * s * ratio + y * c
            return center[0] + xx * size[0] / 2, center[1] + yy * size[1] / 2

        T, A = spot(bevel)
        top = place(T, A, out + height)
        T0, A0 = spot(1.0)
        bottom = place(T0, A0, out - 0.002)
        rim = [(0, c) for c in range(nx)] + [(r_, nx - 1) for r_ in range(1, ny)] + [(ny - 1, c) for c in range(nx - 2, -1, -1)] + [(r_, 0) for r_ in range(ny - 2, 0, -1)]
        side_top = np.array([mix(place(T0[i], A0[i], out + height), top[i], 0.0) for i in rim])
        side_low = np.array([bottom[i] for i in rim])
        n = len(rim)
        p = np.vstack((top.reshape(-1, 3), side_top, side_low))
        uv_top = area.uv(gx * bevel, gy * bevel)
        uv_rim = np.array([area.uv(gx[i], gy[i]) for i in rim])
        uv = np.vstack((uv_top.reshape(-1, 2), uv_rim, uv_rim))
        faces = [grid_faces(ny, nx)]
        inner = [i[0] * nx + i[1] for i in rim]
        m = nx * ny
        for c in range(n):
            d = (c + 1) % n
            faces.append([[inner[c], inner[d], m + d], [inner[c], m + d, m + c], [m + c, m + d, m + n + d], [m + c, m + n + d, m + n + c]])
        f = np.vstack(faces)
        heights = np.concatenate((A.reshape(-1), [A0[i] for i in rim], [A0[i] for i in rim]))
        weights = {k_: np.asarray(v).reshape(-1) for k_, v in weigh(p, heights).items()}
        normal = np.cross(p[f[0, 1]] - p[f[0, 0]], p[f[0, 2]] - p[f[0, 0]])
        if (normal * (top[0, 0] - bottom[0, 0])).sum() < 0:
            f = f[:, ::-1]
        part = Part(p, f, uv, weights, "Outfit")
        self.parts.append(part)
        return part

    def torso_plate(self, center, size, area, **kind):
        return self.plate(self.torso, lambda p, h: self.torso_weights(p, h), center, size, area, **kind)

    def leg_plate(self, side, center, size, area, **kind):
        return self.plate(lambda t, h, o: self.leg(side, t, h, o), lambda p, h: skin.leg(h, side), center, size, area, **kind)

    def arm_plate(self, side, center, size, area, **kind):
        k = 1 if side == "L" else -1
        return self.plate(lambda t, x, o: self.arm(side, t, x, o), lambda p, x: skin.arm(x * k), center, size, area, **kind)

    def strap(self, path, width, area, out=0.008, thick=0.004, count=20, place=None, weigh=None, closed=False):
        """A band along (turn, height) points of the torso."""
        place = place or self.torso
        weigh = weigh or (lambda p, h: self.torso_weights(p, h))
        q = spline(np.array(path, float), count)
        gaps = np.interp(np.linspace(0, 1, count), np.linspace(0, 1, np.size(out)), np.atleast_1d(out))
        middle = place(q[:, 0], q[:, 1], gaps)
        lifted = place(q[:, 0], q[:, 1], gaps + thick)
        way = unit(np.gradient(middle, axis=0))
        up = unit(lifted - place(q[:, 0], q[:, 1], gaps - 0.02))
        side = unit(np.cross(way, up)) * width / 2
        rows = np.stack((middle - side, lifted - side * 0.86, lifted + side * 0.86, middle + side), 1)
        p = rows.reshape(-1, 3)
        across = np.tile([-1, -0.86, 0.86, 1], count)
        run = np.repeat(np.linspace(0, 1, count), 4)
        weights = {k: np.asarray(v).reshape(-1) for k, v in weigh(p, np.repeat(q[:, 1], 4)).items()}
        f = grid_faces(count, 4)
        part = Part(p, f, area.uv(across, run), weights, "Outfit")
        if (part.n * np.repeat(up, 4, 0)).sum() < 0:
            part.f = f[:, ::-1]
            part.n = part.h = smooth_normals(part.p, part.f)
        self.parts.append(part)
        return part

    # Hands.

    def hand(self, side, bare_fingers=True, glove=None, glove_out=0.0012, cover=1.0, nails=True):
        """A palm with five fingers. glove: uv of the glove, or None for skin; cover: how much of
        each finger it hides (0.45 leaves fingertips free)."""
        k = 1 if side == "L" else -1
        fat = 1.0 if not self.man else 1.06
        parts = []

        def add(p, faces, uv, weights, surface, axis):
            q = np.asarray(p, float) * np.array([k, 1, 1])
            q = self.fig.hand_point(q)
            f = np.asarray(faces)
            center = q[f].mean(1)
            normal = np.cross(q[f[:, 1]] - q[f[:, 0]], q[f[:, 2]] - q[f[:, 0]])
            a = self.fig.hand_point(np.asarray(axis, float) * np.array([k, 1, 1]))
            near = np.linalg.norm(center[:, None] - a[None], axis=-1).argmin(1)
            if (normal * (center - a[near])).sum() < 0:
                f = f[:, ::-1]
            part = Part(q, f, np.broadcast_to(uv, (len(q), 2)), weights, surface)
            parts.append(part)
            return part

        name = lambda bone: "J_Bip_%s_%s" % (side, bone)  # noqa: E731
        palm_uv, palm_surface = (glove, "Outfit") if glove is not None else (self.bare("skin"), "Skin")
        grow = glove_out if glove is not None else 0.0
        # Wrist to knuckles: x, middle z, half width, half thickness, middle y.
        table = [(0.520, -0.0255, 0.0215, 0.0165, 1.2740), (0.540, -0.0260, 0.0222, 0.0155, 1.2745), (0.556, -0.0275, 0.0260, 0.0140, 1.2760),
                 (0.574, -0.0295, 0.0325, 0.0135, 1.2780), (0.592, -0.0305, 0.0365, 0.0128, 1.2795), (0.604, -0.0305, 0.0375, 0.0118, 1.2805), (0.614, -0.0305, 0.0340, 0.0075, 1.2805)]
        turns = np.linspace(0, 2 * np.pi, 15)[:-1]
        rows = []
        for x, z, wide, high, y in table:
            c, s = np.cos(turns), np.sin(turns)
            zz = z + (wide * fat + grow) * np.sign(c) * np.abs(c) ** 0.85
            yy = y + (high * fat + grow) * np.sign(s) * np.abs(s) ** 0.85
            # Knuckles on an arc, highest at the middle finger.
            arc = -0.0045 * smooth(0.58, 0.61, x) * ((zz + 0.022) / 0.03) ** 2
            rows.append(np.stack((np.full(len(turns), x) + arc, yy, zz), -1))
        p = np.array(rows).reshape(-1, 3)
        n = len(turns)
        f = grid_faces(len(table), n, True)
        fan = [[(len(table) - 1) * n, (len(table) - 1) * n + j, (len(table) - 1) * n + j + 1] for j in range(1, n - 1)]
        xs = p[:, 0]
        roll = smooth(0.550, 0.520, xs)
        add(p, np.vstack((f, fan)), palm_uv, {name("Hand"): 1 - roll, "J_Roll_%s_Hand" % side: roll}, palm_surface, [(x, y, z) for x, z, _, _, y in table])
        fingers = {
            "Index": (0.0083, 0.0215), "Middle": (0.0085, 0.0235), "Ring": (0.0081, 0.0220), "Little": (0.0070, 0.0185), "Thumb": (0.0105, 0.0240),
        }
        for finger, (size, end) in fingers.items():
            joints = np.array([skin.PLAIN["J_Bip_L_%s%d" % (finger, j)][1] for j in (1, 2, 3)])
            way = unit(joints[2] - joints[1])
            tip = joints[2] + way * end * (0.92 if self.man else 1.0)
            root = joints[0] - unit(joints[1] - joints[0]) * (0.016 if finger != "Thumb" else 0.006)
            line = np.vstack((root, joints, tip))
            run = np.concatenate(([0], np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))))
            a, b, c, e = run[1:]
            size = size * fat * (1.05 if self.man else 1.0)
            spots = [0, a * 0.7, a + 0.004, (a + b) / 2, b - 0.004, b, b + 0.004, (b + c) / 2, c - 0.0035, c, c + 0.0035, mix(c, e, 0.55), mix(c, e, 0.85), e]
            wide = [0.92, 1.0, 1.0, 0.93, 0.94, 0.985, 0.94, 0.86, 0.86, 0.90, 0.86, 0.80, 0.60, 0.16]
            if finger == "Thumb":
                wide = [1.42, 1.34, 1.18, 1.0, 0.98, 1.02, 0.97, 0.90, 0.90, 0.93, 0.90, 0.86, 0.64, 0.18]
            spots = np.array(spots)
            points = np.stack([np.interp(spots, run, line[:, j]) for j in range(3)], -1)
            direction = unit(np.gradient(points, axis=0))
            up = np.array([0.0, 1.0, 0.0]) if finger != "Thumb" else unit(np.array([0.25, 0.62, 0.74]))
            up = unit(up - direction * (direction @ up)[:, None])
            across = np.cross(direction, up)
            m = 8
            ts = np.linspace(0, 2 * np.pi, m + 1)[:-1] + np.pi / m
            covered = spots <= a + (e - a) * cover + 1e-9 if glove is not None else np.zeros(len(spots), bool)
            radius = np.array(wide) * size
            flat = np.where(spots > c, 0.86, 1.0)

            def rings(keep, more):
                r = radius[keep] + more
                return points[keep][:, None] + up[keep][:, None] * (np.sin(ts)[None, :, None] * (r * flat[keep])[:, None, None]) + across[keep][:, None] * (np.cos(ts)[None, :, None] * r[:, None, None])

            def weigh(at):
                s1 = smooth(a - 0.007, a + 0.007, at)
                s2 = smooth(b - 0.005, b + 0.005, at)
                s3 = smooth(c - 0.005, c + 0.005, at)
                if finger == "Thumb":
                    s1 = smooth(-0.004, 0.012, at)
                out = {name("Hand"): 1 - s1, name(finger + "1"): s1 - s2, name(finger + "2"): s2 - s3, name(finger + "3"): s3}
                return {key: np.repeat(v, m) for key, v in out.items()}

            def tube(keep, more, uv, surface, close):
                q = rings(keep, more).reshape(-1, 3)
                r = int(keep.sum())
                fs = grid_faces(r, m, True)
                if close:
                    last = (r - 1) * m
                    fs = np.vstack((fs, [[last, last + j, last + j + 1] for j in range(1, m - 1)]))
                add(q, fs, uv, weigh(spots[keep]), surface, points)

            if glove is not None:
                if cover >= 1.0:
                    tube(np.ones(len(spots), bool), grow, glove, "Outfit", True)
                else:
                    tube(covered, grow + 0.0004, glove, "Outfit", False)
                    first = max(0, int(covered.sum()) - 2)
                    tube(np.arange(len(spots)) >= first, 0.0, self.bare("skin"), "Skin", True)
            else:
                tube(np.ones(len(spots), bool), 0.0, self.bare("skin"), "Skin", True)
            if nails and (glove is None or cover < 1.0):
                base, far = mix(c, e, 0.42), mix(c, e, 0.96)
                q = []
                for along in (base, mix(base, far, 0.5), far):
                    at = np.array([np.interp(along, spots, points[:, j]) for j in range(3)])
                    r = np.interp(along, spots, radius * flat)
                    up1, ac1 = up[-3], across[-3]
                    for s in (-0.62, 0.0, 0.62):
                        lift = math.sqrt(1 - s * s) * r + 0.0005
                        q.append(at + up1 * lift + ac1 * s * np.interp(along, spots, radius) * (0.85 if along == far else 1.0))
                q = np.array(q)
                axis = [q.mean(0) - up[-3] * 0.01]
                nail = add(q, grid_faces(3, 3), self.bare("nail"), {name(finger + "3"): np.ones(9)}, "Skin", axis)
                nail.line[:] = 0.0
        self.parts += parts
        return parts

    # Shoes.

    def shoe(self, side, area, sole_area, sole=0.030, length=0.152, heel=-0.088, width=0.046, top=0.13, round_toe=2.6, bulk=0.0,
             open_out=0.006, flare=0.006, vamp=None, step=0.5):
        """A stack of outlines from the sole to the ankle. sole: thickness; top: plain height of
        the opening; length and heel: ends of the foot along z."""
        k = 1 if side == "L" else -1
        s = self.fig.leg
        size = self.fig.hand  # Feet grow like hands.
        joint = 0.077 * s
        turns = np.radians(np.linspace(-180, 180, 25))
        length, heel, width = length * size, heel * size, width * size
        ankle = self.leg_table(0.095)
        lift = sole
        # height over the sole, front end, back end, half width
        span = top * s - lift
        shape = vamp or [(0.00, 1.0), (0.10, 1.015), (0.20, 1.0), (0.30, 0.94), (0.40, 0.82), (0.51, 0.64), (0.64, 0.44), (0.80, 0.27), (1.0, 0.18)]
        ankle_front = ankle[1] + ankle[3] + open_out
        rows, across, hs = [], [], []
        high = min(span, 0.112 * s)
        for part, reach in shape:
            h = lift + part * high
            f = ankle_front + (length - ankle_front) * np.interp(reach, [0.18, 1.0], [0, 1]) if reach > 0.18 else ankle_front
            t = smooth(0.0, 0.9, part)
            b = mix(heel + 0.004, ankle[1] - ankle[4] - open_out, t) - 0.004 * math.sin(math.pi * part)
            wide = mix(width - 0.001, ankle[2] + open_out + 0.004, smooth(0.10, 0.85, part)) + bulk * math.sin(math.pi * min(1, part * 1.2))
            rows.append((h, f, b, wide))
        if span > high + 0.004:
            for h in np.linspace(high + lift, top * s, 4)[1:]:
                leg = self.leg_table(h / s)
                rows.append((h, leg[1] + leg[3] * self.bulk + open_out, leg[1] - leg[4] * self.bulk - open_out, leg[2] * self.bulk + open_out))

        def outline(h, front, back, wide, grow=0.0, power=round_toe):
            mid = mix(back, front, 0.42)
            c, q = np.cos(turns), np.sin(turns)
            reach = np.where(c >= 0, front + grow - mid, mid - back + grow)
            z = mid + reach * np.sign(c) * np.abs(c) ** (2 / power)
            x = (wide + grow) * np.sign(q) * np.abs(q) ** (2 / power)
            u = np.clip((z - heel) / (length - heel), 0, 1)
            low = smooth(0.12, 0.05, h)
            # The ball is wide, the middle narrow, the heel round, and the toes lean inwards.
            x = x * mix(1.0, 0.80 + 0.24 * bump(u, 0.70, 0.24) + 0.04 * bump(u, 0.05, 0.15), low)
            lean = -0.007 * size * smooth(0.55, 1.0, u) * low + 0.004 * bump(u, 0.45, 0.2) * low
            spring = 0.010 * smooth(0.72, 1.0, u) ** 1.5 * low  # The toe's tip leaves the ground a little.
            return np.stack(((joint + ankle[0] * mix(1, 0, low) + x + lean) * 1.0, h + spring, z), -1)

        grid = np.array([outline(*row) for row in rows])
        # Fold the opening in.
        last = grid[-1]
        middle = last.mean(0)
        inner = middle + (last - middle) * 0.90
        grid = np.concatenate((grid, inner[None], (inner - np.array([0, 0.02, 0]))[None]), 0)
        r, n = grid.shape[:2]
        p = grid.reshape(-1, 3) * np.array([k, 1, 1])
        degrees = np.degrees(turns)
        heights = np.array([row[0] for row in rows] + [rows[-1][0]] * 2) / s
        uv = area.uv(np.tile(degrees, r), np.repeat(heights, n))
        weights = self._foot_weights(p, side)
        tone = np.repeat(np.array([0.5] * (r - 1) + [0.0]), n)
        self._add(p, grid_faces(r, n), uv, weights, outward=np.array([k * joint, 0.05, 0.01]), tone=tone)
        # The sole.
        h0, f0, b0, w0 = rows[0]
        layers = []
        for h, grow in ((0.0, flare * 0.35), (sole * 0.10, flare), (sole * 0.86, flare * 0.85), (sole * 1.12, flare * 0.35)):
            ring = outline(h, f0, b0, w0, grow)
            along = np.clip((ring[:, 2] - b0) / (f0 - b0), 0, 1)
            if h < sole * 0.5:  # A heel block and an arch, not one slab.
                ring[:, 1] += step * sole * smooth(0.27, 0.31, along) * smooth(0.58, 0.44, along)
            layers.append(ring)
        base = np.array(layers)
        r = len(layers)
        p = base.reshape(-1, 3) * np.array([k, 1, 1])
        f = grid_faces(r, n)
        center = len(p)
        p = np.vstack((p, [[k * joint, 0.0, 0.03]]))
        f = np.vstack((f, [[center, j + 1, j] for j in range(n - 1)]))
        v = np.repeat([0.0, 0.10, 0.86, 1.0], n)
        uv = np.vstack((sole_area.uv(np.tile(degrees, r), v), sole_area.uv(0.0, 0.0)))
        part = self._add(p, f, uv, self._foot_weights(p, side), outward=np.array([k * joint, sole / 2, 0.03]))
        return part

    def _foot_weights(self, p, side):
        z = p[:, 2] / self.fig.hand
        h = p[:, 1] / self.fig.leg
        toe = smooth(0.055, 0.098, z) * smooth(0.085, 0.045, h)
        up = smooth(0.085, 0.150, h)
        return {
            "J_Bip_%s_ToeBase" % side: toe, "J_Bip_%s_Foot" % side: (1 - toe) * (1 - up), "J_Bip_%s_LowerLeg" % side: (1 - toe) * up,
        }

    # Cloth that the game moves: the coat's grid.

    def tail(self, area, columns, rows, place, lining, thick=0.005, weigh_top=None, fine=2, guards=True):
        """place(c, r) with c and r from 0 to 1 gives the cloth's points, r 0 at the belt. The
        grid's points become bones, and the mesh follows them."""
        c = np.linspace(0, 1, columns)
        points = np.array([place(c, np.full(columns, r)) for r in np.linspace(0, 1, rows)])
        points[..., :] = points
        self.coat = dict(columns=columns, points=points.reshape(-1, 3).tolist(), guards=self._guards() if guards else [])
        hips = "J_Bip_C_Hips"
        for r in range(1, rows):
            for j in range(columns):
                self.bones.append(("Coat_%d_%d" % (r, j), hips, points[r, j]))
        nc, nr = (columns - 1) * fine + 1, (rows - 1) * fine + 1
        C, R = np.meshgrid(np.linspace(0, 1, nc), np.linspace(0, 1, nr))
        outer = np.array([place(C[r], R[r]) for r in range(nr)])
        flat = outer.reshape(-1, 3)
        f = grid_faces(nr, nc)
        normal = smooth_normals(flat, f)
        if (normal * (flat * np.array([1, 0, 1]))).sum() < 0:
            f, normal = f[:, ::-1], -normal
        inner = flat - normal * thick
        n = len(flat)
        rim = [j for j in range(nc)] + [r * nc + nc - 1 for r in range(1, nr)] + [(nr - 1) * nc + j for j in range(nc - 2, -1, -1)] + [r * nc for r in range(nr - 2, 0, -1)]
        sides = []
        for a, b in zip(rim, rim[1:] + rim[:1]):
            sides += [[a, b, b + n], [a, b + n, a + n]]
        sides = np.array(sides)
        test = np.cross(flat[sides[0, 1]] - flat[sides[0, 0]], np.vstack((flat, inner))[sides[0, 2]] - flat[sides[0, 0]])
        if test @ (flat[rim[0]] - flat[(nr // 2) * nc + nc // 2]) < 0:
            sides = sides[:, ::-1]
        faces = np.vstack((f, f[:, ::-1] + n, sides))
        weights = {}
        cc, rr = C.reshape(-1) * (columns - 1), R.reshape(-1) * (rows - 1)
        c0, r0 = np.minimum(cc.astype(int), columns - 2), np.minimum(rr.astype(int), rows - 2)
        for dr in (0, 1):
            for dc in (0, 1):
                share = np.abs(1 - dr - (rr - r0)) * np.abs(1 - dc - (cc - c0))
                for i in range(n):
                    r, j = r0[i] + dr, c0[i] + dc
                    bone = hips if r == 0 else "Coat_%d_%d" % (r, j)
                    weights.setdefault(bone, np.zeros(2 * n))
                    weights[bone][i] += share[i]
                    weights[bone][i + n] += share[i]
        uv = np.vstack((area.uv(C.reshape(-1), R.reshape(-1)), np.broadcast_to(lining, (n, 2))))
        tone = np.concatenate((np.full(n, 0.5), np.full(n, 0.2)))
        part = Part(np.vstack((flat, inner)), faces, uv, weights, "Outfit", tone=tone)
        self.parts.append(part)
        return part

    def _guards(self):
        """Balls from the hips down each leg that keep the cloth off."""
        out = []
        for side in "LR":
            k = 1 if side == "L" else -1
            for height, bone, more in ((0.900, "J_Bip_C_Hips", 0.0), (0.820, "J_Bip_%s_UpperLeg", 0.0), (0.720, "J_Bip_%s_UpperLeg", 0.0), (0.620, "J_Bip_%s_UpperLeg", 0.0),
                                       (0.520, "J_Bip_%s_UpperLeg", 0.004), (0.400, "J_Bip_%s_LowerLeg", 0.0), (0.260, "J_Bip_%s_LowerLeg", 0.0)):
                cx, cz, w, front, back = self.leg_table(height)
                at = [k * (0.077 * self.fig.leg + cx * 0.5), float(self.fig.y(height)), cz + (front - back) * 0.4]
                out.append([bone % side if "%s" in bone else bone, *at, float(max(w, (front + back) / 2) * self.bulk + self.leg_slack + more)])
        return out

    leg_slack = 0.008
