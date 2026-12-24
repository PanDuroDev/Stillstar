"""What every character's build shares: saving, guards for the hair, and cloth paint."""

import numpy as np

import core
import figure as skin
from core import bump, mix, smooth, unit
from paint import rgb, tint


def finish(path, title, fig, face, hair, wardrobe, sheets, looks, stance=None):
    """Moves head and hair to their place and writes everything. sheets: face, hair, outfit."""
    for p in face.parts + hair.parts:
        p.p = fig.head_point(p.p)
        p.shapes = {k: v * fig.head for k, v in p.shapes.items()}
    for sheet, name in zip(sheets, ("Face", "Hair", "Outfit")):
        sheet.save("%s_%s.png" % (path, name))
    bones = fig.bones([(n, a, fig.head_point(p)) for n, a, p in hair.bones] + wardrobe.bones)
    y = lambda h: float(fig.y(h))  # noqa: E731
    head = float(fig.y(skin.CHIN))
    wide = 1.12 if wardrobe.man else 1.0
    guards = [
        ["J_Bip_C_Head", [0, head + 0.125 * fig.head, -0.014], [0, head + 0.115 * fig.head, -0.024], 0.093 * fig.head],
        ["J_Bip_C_Neck", [0, y(1.31), -0.026], [0, y(1.36), -0.024], 0.044 * wide],
        ["J_Bip_C_UpperChest", [0.055 * wide, y(1.215), -0.010], [-0.055 * wide, y(1.215), -0.010], 0.092 * wide],
        ["J_Bip_C_UpperChest", [0.085 * wide, y(1.268), -0.028], [-0.085 * wide, y(1.268), -0.028], 0.060 * wide],
        ["J_Bip_C_Chest", [0.020, y(1.10), -0.004], [-0.020, y(1.10), -0.004], 0.098 * wide],
        ["J_Bip_C_Hips", [0.035, y(0.93), -0.008], [-0.035, y(0.93), -0.008], 0.105],
    ]
    for side, k in (("L", 1), ("R", -1)):
        a, b = fig.places["J_Bip_%s_UpperArm" % side], fig.places["J_Bip_%s_LowerArm" % side]
        guards.append(["J_Bip_%s_UpperArm" % side, a.tolist(), b.tolist(), 0.052 * wide])
    details = dict(title=title, hand_scale=fig.hand, leg_scale=fig.leg, springs=hair.springs + wardrobe.springs, guards=guards, materials=looks)
    if stance:
        details["stance"] = stance
    if wardrobe.coat:
        details["coat"] = wardrobe.coat
    core.write(path, bones, {"Body": wardrobe.parts, "Face": face.parts, "Hair": hair.parts}, details)


def cloth(color, dark=None, low=None, high=None):
    """A paint function: a plain color that deepens softly towards the lower edge."""
    dark = tint(color, "2a2050", 0.22) if dark is None else dark

    def paint(a):
        bottom, top = a.bounds[1], a.bounds[3]
        a.fade(dark, color, bottom, mix(bottom, top, 0.45))

    return paint


def paint_all(*steps):
    def paint(a):
        for step in steps:
            step(a)
    return paint


def band(y0, y1, color):
    return lambda a: a.box(a.bounds[0], y0, a.bounds[2], y1, color)


def column(x0, x1, color, y0=-9, y1=9):
    return lambda a: a.box(x0, max(y0, a.bounds[1]), x1, min(y1, a.bounds[3]), color)


def seam(points, color, width):
    """width in the area's horizontal unit is awkward to mix, so lines are drawn as thin boxes."""
    def paint(a):
        left, bottom, right, top = a.bounds
        w, h = a.rect[2], a.rect[3]
        ratio = ((right - left) / w) / ((top - bottom) / h)
        q = np.array(points, float)
        # Work in pixels, so that the line has one width everywhere.
        scaled = np.stack(((q[:, 0] - left) / (right - left) * w, (q[:, 1] - bottom) / (top - bottom) * h), -1)
        del ratio
        keep = a.bounds, a.gx, a.gy
        a.bounds = (0, 0, w, h)
        a.gx = (keep[1] - left) / (right - left) * w
        a.gy = (keep[2] - bottom) / (top - bottom) * h
        a.line(scaled, width, color, curved=len(q) > 2)
        a.bounds, a.gx, a.gy = keep
    return paint


def folds(center, reach, depth, count=3.0, slant=0.5, turn=0.0):
    """Ridges around a joint, sharp on their crest, that run a little diagonally."""
    def shape(t, h):
        u = (h - center) / reach
        wave = np.abs(np.sin(np.pi * (u * count + slant * np.sin(np.radians(t - turn)))))
        return depth * (1.0 - wave) ** 1.6 * np.exp(-(u**2) * 1.6)
    return shape


def total(*functions):
    return lambda t, h: sum(f(t, h) for f in functions)


def collar(w, area, low, high, first, last, lining, thick=0.004, columns=24, lean=0.0, middle=-0.026, deep=1.0, height=1.300):
    """A standing collar. low and high: (radius, height at the back, height at the front)."""
    turns = np.linspace(first, last, columns + 1)

    def place(t, v, out):
        a = np.radians(t)
        front = 0.5 + 0.5 * np.cos(a)
        radius = mix(low[0], high[0], v ** 0.8) + out
        y = mix(mix(low[1], low[2], front), mix(high[1], high[2], front), v)
        return np.stack((radius * np.sin(a), w.fig.y(y), middle + lean * v + radius * deep * np.cos(a)), -1)

    def weigh(p, v):
        return w.torso_weights(p * np.array([0.6, 1, 1]), np.full(v.shape, height))

    return w.sheet_of(place, weigh, turns, np.linspace(0, 1, 6), area, closed=False, thick=thick, lining=lining)


def box_prop(w, center, size, turn, area, bone, round_=0.18, cells=4):
    """A small rigid box with soft corners, on one bone. size: across, high, deep."""
    n = cells
    g = np.linspace(-1, 1, n + 1)
    parts = []
    frame = core.turn(np.radians(turn))
    for axis in range(3):
        for sign in (1, -1):
            u, v = np.meshgrid(g, g)
            q = np.zeros(u.shape + (3,))
            q[..., axis] = sign
            q[..., (axis + 1) % 3] = u
            q[..., (axis + 2) % 3] = v
            inner = np.clip(q, -1 + round_, 1 - round_)
            q = inner + unit(q - inner) * round_ if round_ else q
            uv = area.uv(q[..., 0], q[..., 1]).reshape(-1, 2) if axis == 2 else area.uv(np.clip(q[..., 2] * 0.1 - 0.85, -1, 1), q[..., 1]).reshape(-1, 2)
            p = (q.reshape(-1, 3) * np.array(size) / 2) @ frame.T + np.array(center)
            parts.append(w._add(p, core.grid_faces(n + 1, n + 1), uv, {bone: 1.0}, outward=np.array(center)))
    # Sides share the smooth normals of the whole box.
    pts = np.vstack([q.p for q in parts])
    start = np.cumsum([0] + [len(q.p) for q in parts])
    normals = core.smooth_normals(pts, np.vstack([q.f + s for q, s in zip(parts, start)]))
    for q, s in zip(parts, start):
        q.h = normals[s:s + len(q.p)]
    return parts


LIME = "b8ff3c"  # The heroine's trim: everyone of her world wears a little of it.


def crease(points, color, width=5.0):
    """A painted fold: a stroke that swells and runs out."""
    return seam(points, color, [0.6, width, width * 0.7, 0.4])


def edging(w, place, turn, heights, weigh, area, out, width=0.012, thick=0.010):
    """A clean piped edge that hides where a garment's front ends."""
    hs = np.asarray(heights, float)
    at = lambda t, h, o: place(t, h, o + out(t, h))  # noqa: E731
    return w.strap([(turn, h) for h in hs], width, area, out=-0.005, thick=thick, count=len(hs) * 2, place=at, weigh=weigh)
