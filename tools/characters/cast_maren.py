"""Maren, a storm courier: quick, cheeky, always late. A short bob that is longer on one side,
a boxy coral jacket, wide shorts, and heavy boots."""

import math

import numpy as np

import cast_common as C
import figure as skin
import paint
from core import bump, smooth
from face import Face
from hair import Hair
from wardrobe import Wardrobe

D = math.radians


def style_hair(face, sheet):
    hair = Hair(face, sheet, dict(
        dark="14394a", main="1f6373", light="46a3ab", shine="8fe0de", ring=0.098, ring_height=0.015, volume=0.013, back=0.008,
        tip="ff7a5c", tip_at=(0.250, 0.256), tip_strips=(5, 6), inner="102c3a", seed=4))
    hair.cap(lambda a: np.interp(a, [0, 0.7, 1.2, 1.5, 2.0, 3.2], [3.05, 3.2, 4.4, 6.0, 8.0, 8.6]))
    # Back, the big shape: rounded locks that tuck in at the nape, longer on its left.
    for k in range(9):
        angle = math.pi + D(-118 + 236 * k / 8)
        angle = angle if angle <= math.pi else angle - 2 * math.pi
        left = max(0.0, math.sin(angle))
        path = hair.drape(angle, 0.2, 5.2, 0.305 + 0.055 * left, 0.013, flare=0.10, turn_in=0.65)
        hair.lock(path, 0.074, 0.016, strip=k % 5, chain=(3, 0.38))
    # The middle shapes over it: fewer, uneven, with their ends flicked out.
    flick = [(0, 0.45), (0.2, 0.92), (0.5, 1.0), (0.74, 0.80), (0.9, 0.42), (1, 0)]
    for k, (deg, more, wide, turn, sway, flare) in enumerate((
            (174, 0.004, 0.062, -1.7, 0.18, 0.10), (142, 0.036, 0.056, -1.9, -0.22, 0.16), (113, 0.060, 0.054, -1.5, 0.20, 0.12),
            (-148, -0.004, 0.058, -2.0, 0.24, 0.16), (-118, -0.022, 0.052, -1.6, -0.18, 0.14),
            (158, 0.050, 0.026, -2.4, 0.30, 0.20), (-164, 0.034, 0.024, -2.4, -0.30, 0.22), (127, 0.078, 0.022, -2.2, -0.25, 0.20))):
        path = hair.drape(D(deg), 0.3, 4.7, 0.292 + more, 0.026 + 0.004 * (k > 4), flare=flare, turn_in=turn, sway=sway, drift=D(9 if k % 2 else -8))
        hair.lock(path, wide, wide * 0.26, strip=(k + 2) % 5, chain=(3, 0.42), taper=flick)
    # The sides: a wide lock that hugs the cheek, one behind it that flicks away, and thin loose ones.
    for side, reach in ((1, 0.335), (-1, 0.245)):
        for k, (deg, more, wide, lift, turn, flare) in enumerate((
                (88, 0.006, 0.058, 0.018, 0.30, 0.05), (75, 0.0, 0.040, 0.021, 0.55, 0.10), (100, 0.012, 0.036, 0.030, -1.9, 0.14),
                (63, -0.060, 0.013, 0.027, 0.5, 0.12), (80, 0.030, 0.016, 0.031, -1.2, 0.10))):
            path = hair.drape(D(deg) * side, 0.3, 4.7, reach + more, lift, flare=flare, turn_in=turn, sway=0.12 * side * (-1) ** k)
            hair.lock(path, wide, max(0.006, wide * 0.25), strip=(6 if side > 0 and k in (1, 4) else (k + 1) % 5), chain=(3, 0.45), taper=flick)
    # The fringe sweeps from a parting over its right eye: three big shapes, and a few thin ones that break them.
    part = D(-24)
    hair.fringe(part, ((-62, 5.75, 0.060, -12), (30, 4.75, 0.074, 22), (58, 5.75, 0.066, 20), (-4, 4.45, 0.056, 12), (14, 4.5, 0.040, 16)), rise=0.016)
    hair.fringe(part, ((-36, 4.95, 0.044, -7), (-19, 5.0, 0.020, 3), (44, 5.45, 0.020, 24)), rise=0.021)
    # A loose strand on the crown.
    top = hair.skull(np.array([D(160)] * 2), np.array([0.6, 1.4]), np.array([0.016, 0.020]))
    hair.lock(np.vstack((top[::-1], [(-0.004, 0.268, 0.004), (-0.022, 0.276, 0.030), (-0.040, 0.262, 0.044)])), 0.013, 0.005, strip=2, ring=False)
    return hair


CORAL, CREAM, INK, TEAL, DARK = "ff6d4d", "fff3e2", "262c42", "2f7f8c", "1a1e30"


def dress(w):
    jacket_low, jacket_high = 1.055, 1.325

    # The suit under everything, up to the chin.
    def suit(a):
        a.fill(INK)
        for side in (-1, 1):
            C.seam([(side * 62, 1.30), (side * 48, 1.16), (side * 58, 1.02), (side * 72, 0.93)], "3c4668", 3.0)(a)
            a.polygon([(side * 74, 1.2), (side * 66, 1.05), (side * 84, 0.93), (side * 120, 0.93), (side * 112, 1.05), (side * 104, 1.2)], "39536b")
        a.box(-3.2, 0.9, 3.2, 1.5, "39425f")
        a.box(-1.3, 0.9, 1.3, 1.5, CORAL)
        a.box(-180, 1.333, 180, 1.36, CORAL)

    area = w.area(300, 300, (-180, 0.92, 180, 1.36), suit)
    neck = lambda t, h: 0.0045 + 0.006 * smooth(1.318, 1.343, h)  # noqa: E731
    w.on_torso(w.around(28), [0.925, 0.96, 1.0, 1.035, 1.07, 1.105, 1.14, 1.17, 1.20, 1.23, 1.26, 1.285, 1.305, 1.320, 1.332, 1.343], area, out=neck, hem=(0, 0.02))

    # Wide shorts with a stripe, and tights below.
    def hips(a):
        C.cloth("39425f", "2b3350")(a)
        C.seam([(0, 0.95), (0, 0.80)], DARK, 3)(a)
        for side in (-1, 1):
            C.seam([(side * 22, 0.94), (side * 40, 0.90), (side * 66, 0.885)], DARK, 3)(a)
            a.box(side * 90 - 9, 0.7, side * 90 + 9, 0.99, CREAM)
            a.box(side * 90 - 3, 0.7, side * 90 + 3, 0.99, CORAL)

    def short_leg(a):
        C.cloth("39425f", "2b3350")(a)
        a.box(81, 0.728, 99, 1, CREAM)
        a.box(87, 0.728, 93, 1, CORAL)
        a.box(-180, 0.700, 180, 0.715, DARK)
        a.box(-180, 0.720, 180, 0.726, CORAL)

    top = w.area(300, 130, (-180, 0.79, 180, 0.98), hips)
    legs = w.area(240, 120, (-180, 0.700, 180, 0.80), short_leg)
    w.trousers(top, legs, 0.968, 0.704, lambda t, h: 0.010 + 0.012 * smooth(0.96, 0.84, h),
               lambda t, h: 0.014 + 0.016 * smooth(0.80, 0.71, h) + 0.006 * np.cos(np.radians(t) * 3) * smooth(0.77, 0.71, h), rows=9, hem=0.03)

    def tights(a):
        C.cloth("2f3650", "242a40")(a)
        C.seam([(180, 0.7), (180, 0.1)], "49557a", 3)(a)
        a.box(-180, 0.572, 180, 0.578, "49557a")

    area = w.area(160, 220, (-180, 0.24, 180, 0.74), tights)
    rows = [0.74, 0.69, 0.64, 0.60, 0.565, 0.54, 0.515, 0.49, 0.465, 0.43, 0.39, 0.35, 0.31, 0.27]
    w.on_leg("R", w.around(18), rows, area, out=0.002)

    # One leg wears a long striped sock: the odd one out.
    def sock(a):
        C.cloth("2f3650", "242a40")(a)
        a.box(-180, 0.20, 180, 0.600, CREAM)
        for y in (0.576, 0.556):
            a.box(-180, y, 180, y + 0.010, CORAL)

    area = w.area(160, 220, (-180, 0.24, 180, 0.74), sock)
    thick = lambda t, h: 0.002 + 0.0035 * smooth(0.606, 0.598, h) + 0.0025 * bump(h, 0.594, 0.006)  # noqa: E731
    w.on_leg("L", w.around(18), [0.74, 0.69, 0.64, 0.612, 0.603, 0.598, 0.592, 0.565, 0.54, 0.515, 0.49, 0.465, 0.43, 0.39, 0.35, 0.31, 0.27], area, out=thick)

    # Boots: big, with a folded collar and a strap.
    def boot(a):
        C.cloth(CREAM, "d9c9d2")(a)
        a.box(-180, 0.02, 180, 0.075, CORAL)
        a.polygon([(-40, 0.02), (40, 0.02), (32, 0.105), (-32, 0.105)], INK)
        a.box(-24, 0.10, 24, 0.40, INK)
        for y in np.arange(0.125, 0.28, 0.026):
            a.box(-20, y, 20, y + 0.008, CREAM)
        for x in (-29, 29):
            C.seam([(x, 0.10), (x, 0.40)], "b58d92", 3)(a)
        a.box(150, 0.09, 180, 0.40, CORAL)
        a.box(-180, 0.09, -150, 0.40, CORAL)
        a.box(-180, 0.285, 180, 0.40, INK)
        a.box(-180, 0.292, 180, 0.299, CORAL)

    def sole(a):
        a.fill(DARK)
        a.box(-180, 0.55, 180, 0.80, CORAL)
        for x in range(-180, 180, 15):
            a.box(x, 0.0, x + 7, 0.30, "3a4058")

    area = w.area(300, 210, (-180, 0.03, 180, 0.33), boot)
    under = w.area(200, 36, (-180, 0, 180, 1), sole)
    for side in "LR":
        w.shoe(side, area, under, sole=0.034, top=0.300, width=0.046, length=0.150, heel=-0.094, open_out=0.013, flare=0.006, bulk=0.001)
        strap = w.area(40, 60, (-1, 0, 1, 1), CORAL) if side == "L" else strap
        ring = lambda t, h, o, side=side: w.leg(side, t, h, o)  # noqa: E731
        w.strap([(-180, 0.205), (-90, 0.200), (0, 0.196), (90, 0.200), (179, 0.205)], 0.020, strap, out=0.0150, thick=0.005, count=20,
                place=ring, weigh=lambda p, h, side=side: skin.leg(h, side))

    # The jacket: boxy, short, open. Its left sleeve is cream.
    def jacket(a):
        C.cloth(CORAL, "e2475a")(a)
        a.polygon([(0, 1.40), (360, 1.40), (360, 1.245), (300, 1.225), (180, 1.215), (60, 1.225), (0, 1.245)], CREAM)
        C.seam([(0, 1.245), (60, 1.225), (180, 1.215), (300, 1.225), (360, 1.245)], "b8413c", 3)(a)
        # A storm mark: three slanted bars.
        for x in (150, 172, 194):
            a.polygon([(x, 1.105), (x + 13, 1.105), (x + 27, 1.185), (x + 14, 1.185)], CREAM)
        for x in (98, 262):
            C.seam([(x, 1.22), (x, 1.09)], "c8433f", 3)(a)
        a.box(0, 1.0, 360, 1.084, INK)
        for x in range(0, 360, 6):
            a.box(x, 1.0, x + 2, 1.080, "39425f")
        a.box(0, 1.084, 360, 1.089, CREAM)
        # Zip tapes on both front edges.
        for x0, x1 in ((0, 32), (328, 360)):
            a.box(x0, 1.0, x1, 1.4, INK)
            C.seam([((x0 + x1) / 2, 1.0), ((x0 + x1) / 2, 1.4)], CREAM, 3)(a)

    area = w.area(420, 270, (24, 1.045, 336, 1.335), jacket)
    inside = w.swatch(TEAL)

    def open_front(t, h, o):
        # The front edges fall apart towards the hem.
        wide = 1.0 + 0.05 * smooth(1.10, 1.28, h)
        return w.torso(180 + (t - 180) * wide, h, o)

    def loose(t, h):
        shape = 0.012 + 0.026 * smooth(1.30, 1.17, h) + 0.012 * bump(h, 1.115, 0.030) - 0.020 * smooth(1.092, 1.078, h)
        return shape + 0.004 * np.sin(np.radians(t) * 7 + 1.0) * bump(h, 1.115, 0.030)

    heights = [1.055, 1.068, 1.080, 1.090, 1.104, 1.122, 1.145, 1.17, 1.195, 1.22, 1.245, 1.268, 1.288, 1.305, 1.318, 1.328]
    w.sheet_of(open_front, lambda p, h: w.torso_weights(p, h), np.linspace(24, 336, 37), heights, area, out=loose, closed=False, thick=0.005, lining=inside)

    def neck_band(a):
        a.fill(CREAM)
        a.box(-400, 0.80, 400, 1.0, CORAL)
        for x0, x1 in ((0, 40), (320, 360)):
            a.box(x0, 0, x1, 1, INK)

    area = w.area(260, 60, (30, 0, 330, 1), neck_band)
    C.collar(w, area, (0.066, 1.318, 1.300), (0.082, 1.384, 1.352), 34, 326, inside, thick=0.006, deep=0.92)

    # Sleeves: wide, gathered at the wrist, with folds at the elbow.
    def sleeve(main, dark, stripe):
        def paint(a):
            a.fill(main)
            a.paint(lambda x, y: smooth(0.40, 0.485, y) * 0.5, dark)
            a.box(-180, 0.165, 180, 0.190, stripe)
            a.box(-180, 0.196, 180, 0.202, stripe)
            a.box(-180, 0.474, 180, 0.60, INK)
            a.box(-180, 0.467, 180, 0.474, stripe)
            for x in range(-180, 180, 12):
                a.box(x, 0.478, x + 4, 0.60, "39425f")
        return paint

    xs = [0.080, 0.100, 0.122, 0.148, 0.178, 0.208, 0.238, 0.264, 0.286, 0.304, 0.320, 0.336, 0.354, 0.376, 0.400, 0.424, 0.446, 0.462, 0.472, 0.486, 0.504]
    creases = C.total(C.folds(0.328, 0.060, 0.010, 2.6, 0.45, 90), C.folds(0.445, 0.035, 0.007, 2.0, 0.6, -40), C.folds(0.15, 0.05, 0.004, 1.5, 0.8, 0))
    puff = lambda t, x: (0.011 + 0.008 * smooth(0.09, 0.20, x) + 0.012 * bump(x, 0.425, 0.045) - 0.013 * smooth(0.455, 0.480, x)  # noqa: E731
                         - 0.010 * smooth(0.14, 0.085, x))
    for side, colors in (("L", (CREAM, "d8b9c6", CORAL)), ("R", (CORAL, "e2475a", CREAM))):
        area = w.area(200, 290, (-180, 0.06, 180, 0.515), sleeve(*colors))
        w.on_arm(side, w.around(18), xs, area, out=puff, hem=(0, 0.03), fold=creases)
    # Gloves without fingertips, and forearms in the suit.
    dark = w.swatch(INK)
    for side in "LR":
        w.hand(side, glove=dark, cover=0.42)
        area = w.area(60, 40, (-180, 0.44, 180, 0.56), INK) if side == "L" else area
        w.on_arm(side, w.around(12), [0.44, 0.47, 0.50, 0.525, 0.545], area, out=0.0035)

    # A belt, a pouch on the thigh, and the courier's box.
    def belt(a):
        a.fill(DARK)
        a.box(-13, 0, 13, 1, CREAM)
        a.box(-8, 0.25, 8, 0.75, DARK)

    area = w.area(300, 24, (-180, 0, 180, 1), belt)
    flat = lambda t, v, o: w.torso(t, 0.948 + 0.026 * v, 0.020 + o)  # noqa: E731
    w.sheet_of(flat, lambda p, v: w.torso_weights(p, 0.948 + 0.026 * v), w.around(28), [0, 0.12, 0.88, 1.0], area,
               out=lambda t, v: 0.004 * np.minimum(1, 8 * np.minimum(v, 1 - v)), hem=(0.1, 0.1))

    def pouch(a):
        a.fill(TEAL)
        a.box(-1, 0.1, 1, 0.22, "1c5664")
        a.box(-0.22, -0.1, 0.22, 0.45, CREAM)
        a.box(-1, 0.72, 1, 1, CORAL)

    area = w.area(80, 80, (-1, -1, 1, 1), pouch)
    w.leg_plate("R", (98, 0.735), (62, 0.115), area, out=0.040, height=0.024, cells=(5, 5))

    def crate(a):
        a.fill(CREAM)
        a.box(-1, -1, -0.72, 1, CORAL)
        a.box(-0.72, 0.30, 1, 0.42, INK)
        a.box(-0.30, 0.12, 0.10, 0.58, CORAL)
        a.polygon([(0.3, -0.6), (0.62, -0.1), (0.80, -0.1), (0.48, -0.6)], TEAL)
        a.polygon([(0.05, -0.6), (0.37, -0.1), (0.55, -0.1), (0.23, -0.6)], TEAL)

    area = w.area(150, 110, (-1, -1, 1, 1), crate)
    spot = w.torso(152, 0.925, 0.062)
    C.box_prop(w, spot, (0.185, 0.125, 0.075), 152 + 180 - 180, area, "J_Bip_C_Hips", 0.22)
    area = w.area(30, 120, (-1, 0, 1, 1), lambda a: (a.fill(DARK), a.box(-0.4, 0, 0.4, 1, CORAL)))
    w.strap([(-38, 1.312), (-20, 1.24), (4, 1.15), (34, 1.05), (72, 0.985), (110, 0.955), (146, 0.95)], 0.024, area, out=(0.012, 0.012, 0.010, 0.010, 0.014, 0.018), thick=0.004, count=22)


def build(path):
    fig = skin.Figure(leg=1.05)
    sheets = paint.Sheet(color="ffe3d6"), paint.Sheet(color="123240"), paint.Sheet(color=INK)
    face = Face(dict(eyes="soft", iris=("0b3a44", "19a7a8", "a8fff0"), lash="16242e", brow="1c4754", scalp="14394a", smile=0.0016), sheets[0])
    face.build()
    hair = style_hair(face, sheets[1])
    wardrobe = Wardrobe(fig, sheets[2], face.flat_uv)
    dress(wardrobe)
    C.finish(path, "Maren", fig, face, hair, wardrobe, sheets, {
        "Skin": dict(shade_color="eab4bd", softness=0.02, shadow_push=0.06),
        "Hair": dict(shade_color="8f9bd8", border_color="ffffff"),
        "Outfit": dict(shade_color="a7a0dc", border_color="ffe0d8")})
