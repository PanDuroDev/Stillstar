"""Paints textures with shapes and lines, drawn at twice the size and scaled down once."""

import struct
import zlib

import numpy as np

from core import mix, smooth, spline

SCALE = 2


def rgb(color):
    if isinstance(color, str):
        color = [int(color[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return np.array(color, float)


def tint(color, other, amount):
    return mix(rgb(color), rgb(other), amount)


class Sheet:
    def __init__(self, size=1024, color="000000"):
        self.size = size
        n = size * SCALE
        self.a = np.empty((n, n, 3), np.float32)
        self.a[:] = rgb(color)

    def area(self, x, y, w, h, bounds):
        """A rectangle in pixels whose drawing coordinates are bounds = (left, bottom, right, top)."""
        return Area(self, x, y, w, h, bounds)

    def bleed(self, x, y, w, h, rim):
        """Repeats an area's edge around it, so that small mipmaps do not mix in its neighbours."""
        s = SCALE
        x0, y0, x1, y1, r = x * s, y * s, (x + w) * s, (y + h) * s, rim * s
        self.a[y0 - r:y0, x0:x1] = self.a[y0, x0:x1]
        self.a[y1:y1 + r, x0:x1] = self.a[y1 - 1, x0:x1]
        self.a[y0 - r:y1 + r, x0 - r:x0] = self.a[y0 - r:y1 + r, x0][:, None]
        self.a[y0 - r:y1 + r, x1:x1 + r] = self.a[y0 - r:y1 + r, x1 - 1][:, None]

    def save(self, path):
        n = self.size
        small = self.a.reshape(n, SCALE, n, SCALE, 3).mean((1, 3))
        pixels = (np.clip(small, 0, 1) * 255 + 0.5).astype(np.uint8)
        raw = np.hstack((np.zeros((n, 1), np.uint8), pixels.reshape(n, -1))).tobytes()

        def chunk(kind, data):
            return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

        with open(path, "wb") as file:
            file.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", n, n, 8, 2, 0, 0, 0)))
            file.write(chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


class Area:
    def __init__(self, sheet, x, y, w, h, bounds):
        self.sheet, self.rect, self.bounds = sheet, (x, y, w, h), bounds
        s = SCALE
        self.view = sheet.a[y * s:(y + h) * s, x * s:(x + w) * s]
        left, bottom, right, top = bounds
        self.gx = left + (np.arange(w * s) + 0.5) / (w * s) * (right - left)
        self.gy = top - (np.arange(h * s) + 0.5) / (h * s) * (top - bottom)

    def uv(self, x, y):
        left, bottom, right, top = self.bounds
        px, py, w, h = self.rect
        # Half a pixel inside, so that filtering does not fetch the neighbour.
        u = px + np.clip((np.asarray(x, float) - left) / (right - left) * w, 0.7, w - 0.7)
        v = py + np.clip((top - np.asarray(y, float)) / (top - bottom) * h, 0.7, h - 0.7)
        return np.stack(np.broadcast_arrays(u, v), -1) / self.sheet.size

    def _window(self, x0, y0, x1, y1):
        xs = np.nonzero((self.gx >= x0) & (self.gx <= x1))[0]
        ys = np.nonzero((self.gy >= y0) & (self.gy <= y1))[0]
        if not len(xs) or not len(ys):
            return None
        view = self.view[ys[0]:ys[-1] + 1, xs[0]:xs[-1] + 1]
        return view, *np.meshgrid(self.gx[xs[0]:xs[-1] + 1], self.gy[ys[0]:ys[-1] + 1])

    def fill(self, color):
        self.view[:] = rgb(color)

    def paint(self, function, color=None):
        """function(x, y) gives cover 0 to 1, or with no color the colors themselves."""
        x, y = np.meshgrid(self.gx, self.gy)
        if color is None:
            self.view[:] = function(x, y)
            return
        cover = np.clip(function(x, y), 0, 1)[..., None]
        self.view[:] = self.view * (1 - cover) + rgb(color) * cover

    def fade(self, bottom, top, y0=None, y1=None, power=1.0):
        y0 = self.bounds[1] if y0 is None else y0
        y1 = self.bounds[3] if y1 is None else y1
        t = np.clip((self.gy - y0) / (y1 - y0), 0, 1)[:, None, None] ** power
        self.view[:] = rgb(bottom) * (1 - t) + rgb(top) * t

    def polygon(self, points, color, alpha=1.0):
        p = np.asarray(points, float)
        found = self._window(p[:, 0].min(), p[:, 1].min(), p[:, 0].max(), p[:, 1].max())
        if found is None:
            return
        view, x, y = found
        inside = np.zeros(x.shape, bool)
        for (ax, ay), (bx, by) in zip(p, np.roll(p, -1, 0)):
            if ay == by:
                continue
            crosses = (ay > y) != (by > y)
            inside ^= crosses & (x < (bx - ax) * (y - ay) / (by - ay) + ax)
        cover = inside[..., None] * alpha
        view[:] = view * (1 - cover) + rgb(color) * cover

    def shape(self, points, color, alpha=1.0, count=60):
        """Closed smooth outline through the points."""
        p = np.asarray(points, float)
        self.polygon(spline(np.vstack((p, p[:1])), count), color, alpha)

    def line(self, points, width, color, alpha=1.0, curved=True, count=48, taper=False):
        """width: one number, or one per point; taper: thin at both ends."""
        p = np.asarray(points, float)
        n = len(p)
        path = spline(p, count) if curved and n > 2 else np.stack(
            [np.interp(np.linspace(0, n - 1, count), np.arange(n), p[:, k]) for k in range(2)], -1)
        w = np.interp(np.linspace(0, 1, count), np.linspace(0, 1, np.size(width)), np.atleast_1d(width))
        if taper:
            w = w * np.sin(np.linspace(0.0, np.pi, count)) ** 0.6
        way = np.gradient(path, axis=0)
        side = np.stack((-way[:, 1], way[:, 0]), -1)
        side /= np.maximum(np.linalg.norm(side, axis=1, keepdims=True), 1e-12)
        half = side * (w / 2)[:, None]
        self.polygon(np.vstack((path + half, (path - half)[::-1])), color, alpha)

    def ellipse(self, x, y, rx, ry, color, alpha=1.0, soft=0.0, angle=0.0):
        reach = max(rx, ry) * (1 + soft) * 1.05
        found = self._window(x - reach, y - reach, x + reach, y + reach)
        if found is None:
            return
        view, gx, gy = found
        dx, dy = gx - x, gy - y
        c, s = np.cos(angle), np.sin(angle)
        d = np.hypot((dx * c + dy * s) / rx, (-dx * s + dy * c) / ry)
        cover = (1.0 - smooth(1.0 - soft, 1.0 + soft, d) if soft > 0 else d <= 1.0) * alpha
        view[:] = view * (1 - cover[..., None]) + rgb(color) * cover[..., None]

    def box(self, x0, y0, x1, y1, color, alpha=1.0):
        found = self._window(x0, y0, x1, y1)
        if found is not None:
            found[0][:] = found[0] * (1 - alpha) + rgb(color) * alpha
