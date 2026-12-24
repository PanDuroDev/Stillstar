"""Solid hair locks: each one a pointed, ridged tube along a curve, with its own bones if it swings."""

import math

import numpy as np

from core import Curve, Part, grid_faces, mix, smooth, spline, unit
from paint import rgb, tint

SURFACE = "Hair"
LENGTH = 1.0  # Metres of hair that one texture height shows.
STRIPS = 7
# Five points above and four below; both edges are double, so that no triangle runs from the
# outer paint across the sheet to the paint of the underside.
RIDGE = np.array([(-1.0, 0.0), (-0.60, 0.70), (0.0, 1.0), (0.60, 0.70), (1.0, 0.0), (1.0, 0.0), (0.45, -0.45), (-0.45, -0.45), (-1.0, 0.0)])
UNDER = np.arange(9) >= 5
FLAT = np.array([(-1.0, 0.0), (-0.5, 0.62), (0.0, 0.80), (0.5, 0.62), (1.0, 0.0), (0.0, -0.30)])


class Hair:
    def __init__(self, face, sheet, look):
        """look: dark, main, light, shine, tip (colors), tip_at (metres from the root, start and end),
        ring (metres from the crown), inner (color of the undersides)."""
        self.face, self.sheet, self.look = face, sheet, look
        self.parts, self.bones, self.springs = [], [], []
        self.random = np.random.default_rng(look.get("seed", 3))
        self._paint()

    # Paint.

    def _paint(self):
        look = self.look
        size = self.sheet.size
        wide = size // (STRIPS + 1)
        self.strips = []
        dark, main, light = rgb(look["dark"]), rgb(look["main"]), rgb(look["light"])
        random = np.random.default_rng(11)
        for k in range(STRIPS):
            a = self.sheet.area(k * wide, 0, wide, size, (0, -LENGTH, 1, 0))
            tip = k in look.get("tip_strips", range(STRIPS))

            def base(x, y, tip=tip):
                s = -y
                c = mix(dark, main, smooth(0.0, 0.075, s)[..., None])
                c = mix(c, mix(main, light, 0.75), smooth(0.12, 0.36, s)[..., None] * 0.75)
                # The ridge catches light, the edges fall off.
                c = mix(c, mix(dark, main, 0.45), (smooth(0.66, 1.0, np.abs(x * 2 - 1)) * 0.55)[..., None])
                if tip and "tip" in look:
                    t0, t1 = look["tip_at"]
                    zig = 0.018 * np.abs(((x * 5.0) % 2.0) - 1.0)
                    c = mix(c, rgb(look["tip"]), smooth(t0, t1, s + zig)[..., None])
                return c

            a.paint(base)
            for _ in range(14):
                x = random.uniform(0.06, 0.94)
                start = random.uniform(0.0, 0.5)
                run = random.uniform(0.15, 0.5)
                ys = np.linspace(start, min(start + run, LENGTH), 4)
                xs = x + random.uniform(-0.05, 0.05, 4)
                tone = dark if random.random() < 0.62 else mix(main, light, 0.9)
                a.line(np.stack((xs, -ys), -1), 0.030 * random.uniform(0.5, 1.2), tone, 0.26, taper=True)
            # The light around the crown: a soft wide glow, and one calm crisp band in it.
            if "ring" in look:
                r0, high = look["ring"], look.get("ring_height", 0.016)
                shine = rgb(look["shine"])
                a.paint(lambda x, y: 0.55 * np.exp(-(((-y - r0) / (high * 2.6)) ** 2)), mix(light, shine, 0.35))
                bow = lambda x: r0 + high * 0.9 * (2 * x - 1) ** 2  # noqa: E731
                reach = lambda x: high * (0.40 + 0.16 * np.sin(x * 11 + k * 2.1)) * np.sqrt(np.clip(1 - ((x - 0.5) / 0.44) ** 2, 0, 1))  # noqa: E731
                a.paint(lambda x, y: 0.72 * (np.abs(-y - bow(x)) < reach(x)), shine)
            self.strips.append(a)
        rest = self.sheet.area(STRIPS * wide, 0, size - STRIPS * wide, size, (0, -LENGTH, 1, 0))
        inner = rgb(look.get("inner", tint(dark, "000000", 0.12)))
        rest.paint(lambda x, y: mix(tint(inner, dark, 0.35), inner, smooth(0.02, 0.18, -y)[..., None]))
        self.under = rest

    # Paths.

    def skull(self, angle, down, lift):
        """A point over the head; angle 0 is the front, pi the back, positive on its left."""
        f = self.face
        angle, down, lift = np.broadcast_arrays(*(np.asarray(v, float) for v in (angle, down, lift)))
        p = f.base(angle, down)
        e = 1e-3
        n = np.cross(f.base(angle, down + 0.02) - f.base(angle, np.maximum(down - 0.02, 0.01)), f.base(angle + e, down) - f.base(angle - e, down))
        out = p - np.array([0, 0.115, -0.012])
        n = np.where((n * out).sum(-1, keepdims=True) < 0, -n, n)
        n = np.where(down[..., None] < 0.6, unit(out), unit(n))
        more = self.look.get("volume", 0.010) * smooth(4.6, 1.4, down) + self.look.get("back", 0.004) * smooth(1.6, 2.8, np.abs(angle)) * smooth(7.5, 4.0, down)
        return p + n * (lift + more * smooth(0.0, 0.010, lift))[..., None]

    def drape(self, angle, start, leave, length, lift=0.010, flare=0.10, turn_in=0.0, sway=0.0, drop=0.9, lift_end=None, drift=0.0):
        """Key points of a lock that follows the head from row start to row leave and then hangs.
        flare: how far out it hangs; turn_in: bends the end to the head (or out, if negative);
        sway: sideways bend; drift: change of angle on the way over the head."""
        lift_end = lift if lift_end is None else lift_end
        t = np.linspace(0, 1, 9)
        rows = start + (leave - start) * t
        p = self.skull(angle + drift * t**1.5, rows, mix(lift * 0.6, lift_end, smooth(0, 0.6, t)))
        done = np.linalg.norm(np.diff(p, axis=0), axis=1).sum()
        rest = length - done
        points = list(p)
        if rest > 0.01:
            way = unit(p[-1] - p[-2])
            out = unit(p[-1] * np.array([1, 0, 1]) - np.array([0, 0, -0.012]))
            side = np.array([out[2], 0, -out[0]])
            steps = 8
            here = p[-1]
            for k in range(steps):
                u = (k + 1) / steps
                want = np.array([0, -1.0, 0]) + out * (flare * (1 - 0.4 * u) - turn_in * smooth(0.35, 1.0, u)) + side * sway * math.sin(u * math.pi * 1.2)
                way = unit(mix(way, unit(want), min(1.0, drop * (0.25 + 0.75 * u))))
                here = here + way * rest / steps
                points.append(here)
        return np.array(points)

    # Hair that grows from one whorl.

    def dome(self, d, lift):
        """A point of the hair's own smooth shell in direction d: a superellipsoid around the
        skull that runs on as a tube below its widest line, fuller at the back."""
        d = unit(np.asarray(d, float))
        n = 2.3
        high = np.where(d[..., 1] > 0, 0.101, 0.30)
        q = np.stack((d[..., 0] / 0.0868, d[..., 1] / high, d[..., 2] / 0.0935), -1)
        r = (np.abs(q) ** n).sum(-1) ** (-1 / n)
        p = np.array([0, 0.135, -0.016]) + d * r[..., None]
        normal = unit(np.sign(q) * np.abs(q) ** (n - 1) / np.stack((np.full(high.shape, 0.0868), high, np.full(high.shape, 0.0935)), -1))
        full = self.look.get("volume", 0.008) * (1 - 0.70 * smooth(0.25, 0.85, d[..., 2])) + self.look.get("back", 0.014) * smooth(-0.1, 0.9, -0.75 * d[..., 2] + 0.45 * d[..., 1])
        return p + normal * (np.asarray(lift, float) + full)[..., None]

    def comb(self, to, height, end, lift=0.010, bow=0.0, start=0.06, flare=0.06, flick=0.0, sway=0.0, rise=0.0):
        """Key points of a lock from the whorl. to, height: the direction where it leaves the head,
        in degrees around (0 front, 90 left) and up; end: the height of its tip over the chin;
        bow: degrees that the way over the head swings sideways; flick: turns the tip out, or in
        if negative; rise: more lift in the middle of the way."""
        pole = unit(np.array(self.look.get("whorl", (0.16, 0.86, -0.46)), float))
        a, e = math.radians(to), math.radians(height)
        goal = np.array([math.sin(a) * math.cos(e), math.sin(e), math.cos(a) * math.cos(e)])
        whole = math.acos(np.clip(pole @ goal, -1, 1))
        side = unit(np.cross(pole, goal))
        t = np.linspace(start, 1, 12)
        d = (np.sin((1 - t) * whole)[:, None] * pole + np.sin(t * whole)[:, None] * goal) / math.sin(whole)
        d = unit(d + side * (math.radians(bow) * np.sin(np.pi * t) * (1 - 0.35 * t))[:, None])
        p = self.dome(d, lift * smooth(0.0, 0.30, t) * (0.65 + 0.35 * t) + rise * np.sin(np.pi * t))
        points = list(p)
        rest = p[-1][1] - end
        if rest > 0.004:
            way = unit(p[-1] - p[-2])
            out = unit(p[-1] * np.array([1, 0, 1]) - np.array([0, 0, -0.016]))
            across = np.array([out[2], 0, -out[0]])
            here, steps = p[-1], 9
            for k in range(steps):
                u = (k + 1) / steps
                want = np.array([0, -1.0, 0]) + out * (flare * (1 - u) + flick * smooth(0.45, 1.0, u)) + across * sway * math.sin(u * math.pi * 1.3)
                way = unit(mix(way, unit(want), 0.16 + 0.50 * u))
                here = here + way * rest * 1.06 / steps
                points.append(here)
        return np.array(points)

    def strand(self, points, width, thick=None, strip=0, tip=False, **kind):
        """A solid lock whose light lies level around the head, whatever the lock's length."""
        q = spline(np.asarray(points, float), 60)
        run = np.concatenate(([0], np.cumsum(np.linalg.norm(np.diff(q, axis=0), axis=1))))
        ring = self.look.get("ring", 0.09)
        level = self.look.get("ring_level", 0.196)
        below = np.nonzero(q[:, 1] < level)[0]
        offset = ring - run[below[0]] if len(below) else 0.0
        if tip:
            offset = self.look["tip_at"][0] + 0.052 - run[-1]
        taper = [(0, 0.34), (0.10, 0.66), (0.30, 0.96), (0.55, 1.0), (0.74, 0.88), (0.88, 0.58), (0.96, 0.27), (1, 0.03)]
        return self.lock(points, width, max(0.0062, width * 0.28) if thick is None else thick, strip=strip, offset=offset, **{"taper": taper, **kind})

    # Shapes.

    def lock(self, points, width, thick=None, strip=None, chain=None, taper=None, shape=RIDGE, ring=True, offset=0.0,
             twist=0.0, segment=0.020, out_from=None, inner_strip=False, blunt=0.0, stiff=None, keep=0.02):
        """points: key points from root to tip, in head space. width and thick in metres.
        chain: number of bones for swinging, with the share that hangs free."""
        points = np.asarray(points, float)
        total = np.linalg.norm(np.diff(points, axis=0), axis=1).sum()
        count = max(5, int(round(total / segment)) + 1)
        p = spline(points, count)
        s = np.linspace(0, 1, count)
        thick = width * 0.30 if thick is None else thick
        taper = taper or [(0, 0.55), (0.18, 0.95), (0.45, 1.0), (0.75, 0.72), (0.92, 0.32), (1, blunt)]
        w = Curve(taper)(s) * width * 0.5
        h = Curve([(0, 0.6), (0.3, 1.0), (0.7, 0.92), (0.92, 0.62), (1, max(blunt, 0.04))])(s) * thick
        way = unit(np.gradient(p, axis=0))
        middle = np.array([0, 0.110, -0.016]) if out_from is None else np.asarray(out_from, float)
        out = p - middle
        low = smooth(0.09, 0.02, p[:, 1])[:, None]
        out = unit(mix(out, (p - middle) * np.array([1, 0, 1]), low))
        out = unit(out - way * (out * way).sum(1, keepdims=True))
        side = np.cross(way, out)
        if twist:
            c, k = np.cos(twist * s)[:, None], np.sin(twist * s)[:, None]
            out, side = out * c + side * k, side * c - out * k
        m = len(shape)
        rows = p[:, None] + side[:, None] * shape[None, :, 0, None] * w[:, None, None] + out[:, None] * shape[None, :, 1, None] * h[:, None, None]
        q = rows.reshape(-1, 3)
        faces = grid_faces(count, m, True)
        mixed = np.ptp(((faces % m) >= 5).astype(int), axis=1) if shape is RIDGE else np.zeros(len(faces), bool)
        faces = faces[~mixed.astype(bool)]
        # Outward faces.
        a = q[faces[:, 0]]
        n = np.cross(q[faces[:, 1]] - a, q[faces[:, 2]] - a)
        away = q[faces].mean(1) - np.repeat(p, m, 0)[faces].mean(1)
        if (n * away).sum() < 0:
            faces = faces[:, ::-1]
        run = np.concatenate(([0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1)))) + offset
        k = int(self.random.integers(STRIPS)) if strip is None else strip % STRIPS
        across = np.tile(0.07 + 0.86 * (shape[:, 0] + 1) / 2, count)
        depth = np.repeat(run, m)
        if not ring:
            depth = np.maximum(depth, self.look.get("ring", 0) + self.look.get("ring_height", 0.02) * 1.8 + 0.004)
        depth = np.clip(depth, 0.004, LENGTH - 0.004)
        uv = self.strips[k].uv(across, -depth)
        below = np.tile(UNDER if shape is RIDGE else shape[:, 1] < 0, count)
        inner = self.under.uv(across, -depth)
        uv[below] = inner[below]
        if inner_strip:
            uv = inner
        weights = {"J_Bip_C_Head": np.ones(len(q))}
        if chain:
            weights = self._chain(p, run - offset, chain, m, stiff, keep, width)
        part = Part(q, faces, uv, weights, SURFACE)
        ball = unit(q - np.array([0, 0.10, -0.014]))
        level = unit((q - middle) * np.array([1, 0.25, 1]))
        ball = unit(mix(ball, level, smooth(0.10, 0.0, q[:, 1])[:, None]))
        part.n = unit(mix(part.n, ball, np.where(below, 0.0, 0.68)[:, None]))
        part.tone[below] = 0.12
        self.parts.append(part)
        return part

    def fringe(self, part, locks, rise=0.012, first=0.35, lift=0.012, **kind):
        """Locks that fan out from a parting: (degrees at the tip, last row, width, bow in degrees)."""
        for k, (end, down, wide, bow) in enumerate(locks):
            t = np.linspace(0, 1, 9)
            end = math.radians(end)
            start = part + (end - part) * 0.30
            angle = start + (end - start) * t**0.75 + math.radians(bow) * np.sin(t * math.pi) * t
            out = lift + rise * np.sin(np.minimum(t * 1.15, 1) * math.pi * 0.72) + 0.0022 * (k % 3)
            points = self.skull(angle, first + (down - first) * t, out)
            self.lock(points, wide, wide * 0.25, segment=0.016, **{"strip": k % 5, **kind})

    def _chain(self, p, run, chain, m, stiff, keep, width):
        """Adds a chain of bones that starts where the lock leaves the head."""
        joints, free = chain
        total = run[-1]
        start = total * (1 - free)
        at = np.linspace(start, total, joints + 1)
        number = len(self.springs) + 1
        names = ["J_Sec_Hair%d_%02d" % (k + 1, number) for k in range(joints)] + ["J_Sec_Hair%d_%02d_end" % (joints, number)]
        above = "J_Bip_C_Head"
        for name, along in zip(names, at):
            self.bones.append((name, above, np.array([np.interp(along, run, p[:, c]) for c in range(3)])))
            above = name
        stiffness, drag, gravity = stiff or (1.6, 0.42, 1.0)
        self.springs.append([names[0], names[-1], stiffness, drag, gravity, max(0.008, width * 0.22)])
        weights = {}
        reach = (total - start) / joints
        steps = [np.ones_like(run)] + [smooth(a - reach * 0.35, a + reach * 0.35, run) for a in at[:-1]] + [np.zeros_like(run)]
        for k, name in enumerate(["J_Bip_C_Head"] + names[:-1]):
            weights[name] = np.repeat(steps[k] - steps[k + 1], m)
        return weights

    def cap(self, hairline, lift=0.007, columns=40, rows=9):
        """The layer under the locks, from the crown to a hairline: angle -> last row."""
        angles = np.linspace(-math.pi, math.pi, columns + 1)
        t = np.linspace(0.0, 1.0, rows)
        grid = []
        for r in t:
            ends = np.array([hairline(abs(a)) for a in angles])
            down = 0.05 + (ends - 0.05) * r
            grid.append(self.skull(angles, down, np.full(len(angles), lift * (1 - 0.75 * smooth(0.8, 1.0, r)))))
        grid = np.array(grid)
        q = grid.reshape(-1, 3)
        faces = grid_faces(rows, columns + 1)
        n = np.cross(q[faces[:, 1]] - q[faces[:, 0]], q[faces[:, 2]] - q[faces[:, 0]])
        if (n * (q[faces].mean(1) - (0, 0.11, -0.012))).sum() < 0:
            faces = faces[:, ::-1]
        run = np.concatenate((np.zeros((1, columns + 1)), np.cumsum(np.linalg.norm(np.diff(grid, axis=0), axis=2), 0)))
        strip = np.clip(((angles + math.pi) / (2 * math.pi) * 14), 0, 13.999)
        uv = np.empty((rows, columns + 1, 2))
        for c in range(columns + 1):
            k = int(strip[c])
            x = strip[c] - k
            uv[:, c] = self.strips[k % 5].uv(np.full(rows, abs((x if k % 2 == 0 else 1 - x))) * 0.0 + 0.5, -run[:, c])
        part = Part(q, faces, uv.reshape(-1, 2), {"J_Bip_C_Head": 1.0}, SURFACE)
        part.n = unit(mix(part.n, unit(q - np.array([0, 0.10, -0.014])), 0.5))
        self.parts.append(part)
        return part
