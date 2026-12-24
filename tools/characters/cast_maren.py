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
        dark="123848", main="1d6474", light="4fb4b8", shine="a6f0e8", ring=0.100, ring_height=0.013, ring_level=0.200, volume=0.008, back=0.015,
        whorl=(0.17, 0.85, -0.47), tip="ff7a5c", tip_at=(0.250, 0.256), tip_strips=(5, 6), inner="0f2b3a", seed=4))
    hair.cap(lambda a: np.interp(a, [0, 0.7, 1.2, 1.5, 2.0, 3.2], [2.7, 2.9, 4.4, 6.0, 8.0, 8.6]))
    # Every lock leaves the whorl and bends the same way round it. Three layers end at three
    # heights, so that the back is a staircase of tips and not one hem.
    # direction, lowest tip, width, sideways bend, flick, sway
    under = ((80, -0.026, 0.056, 6, -0.10, 0.1), (106, -0.030, 0.064, 7, -0.30, -0.1), (132, -0.024, 0.068, 8, -0.30, 0.1), (157, -0.014, 0.068, 8, -0.25, -0.1),
             (182, -0.018, 0.070, 8, -0.30, 0.1), (207, -0.008, 0.066, 8, -0.25, -0.1), (232, -0.004, 0.066, 7, -0.3, 0.1), (257, 0.004, 0.060, 6, -0.25, -0.1), (281, 0.008, 0.052, 5, -0.1, 0.1))
    for k, (to, end, wide, bow, flick, sway) in enumerate(under):
        hair.strand(hair.comb(to, -14, end, 0.003, bow, flare=0.04, flick=flick, sway=sway), wide, strip=k % 5, chain=(3, 0.36))
    middle = ((95, 0.018, 0.058, 10, 0.55, 0.16), (121, 0.030, 0.050, 13, 0.75, -0.14), (146, 0.020, 0.062, 12, 0.60, 0.18), (172, 0.034, 0.052, 14, 0.80, -0.16),
              (196, 0.026, 0.060, 12, 0.65, 0.15), (222, 0.044, 0.050, 13, 0.80, -0.18), (246, 0.034, 0.056, 10, 0.60, 0.16), (268, 0.046, 0.046, 8, 0.70, -0.12))
    for k, (to, end, wide, bow, flick, sway) in enumerate(middle):
        hair.strand(hair.comb(to, 2, end, 0.013, bow, flare=0.10, flick=flick, sway=sway), wide, strip=(k + 2) % 5, chain=(3, 0.32))
    upper = ((108, 0.078, 0.052, 16, 0.85, 0.2), (138, 0.094, 0.044, 19, 1.0, -0.2), (163, 0.080, 0.056, 17, 0.9, 0.2), (190, 0.098, 0.044, 20, 1.05, -0.2),
             (216, 0.086, 0.052, 17, 0.9, 0.2), (243, 0.100, 0.042, 15, 1.0, -0.2))
    for k, (to, end, wide, bow, flick, sway) in enumerate(upper):
        hair.strand(hair.comb(to, 16, end, 0.022, bow, flare=0.16, flick=flick, sway=sway), wide, strip=(k + 4) % 5, chain=(2, 0.24))
    # Small locks that break the rhythm: short, but solid to their ends.
    for to, end, wide, bow, flick, height, lift in ((128, -0.004, 0.024, 4, 0.9, 4, 0.018), (184, 0.004, 0.026, 20, 1.0, 4, 0.019), (209, 0.060, 0.022, 9, 1.2, 12, 0.027), (152, 0.056, 0.022, 24, 1.2, 12, 0.027), (258, 0.010, 0.022, 14, 1.0, 2, 0.017)):
        hair.strand(hair.comb(to, height, end, lift, bow, flare=0.14, flick=flick), wide, 0.0075, strip=3, chain=(2, 0.25))
    # Around the face: a long lock on her left, a short one on her right, and the coral stripe behind.
    for side, to, end, wide, bow, flick, lift, strip in ((1, 80, -0.030, 0.036, 7, -0.12, 0.013, 1), (1, 94, -0.036, 0.036, 8, 0.30, 0.020, 6), (1, 69, 0.040, 0.018, 5, -0.08, 0.014, 3),
                                                         (-1, -81, 0.008, 0.036, -7, -0.12, 0.013, 2), (-1, -88, 0.002, 0.034, -5, 0.45, 0.019, 0), (-1, -69, 0.054, 0.018, -5, 0.0, 0.014, 4)):
        hair.strand(hair.comb(to, 0, end, lift, bow, flare=0.05, flick=flick, sway=0.10 * side), wide, strip=strip, tip=strip == 6, chain=(3, 0.36))
    # The fringe. First a closed sheet of broad locks that lies flat on the crown, so that no gap
    # shows; then two large shapes swept away from the parting over her right eye; then what breaks them.
    swept = [(0, 0.62), (0.12, 0.86), (0.35, 1.0), (0.60, 0.94), (0.78, 0.66), (0.92, 0.30), (1, 0.03)]
    flat = [(0, 0.62), (0.12, 0.86), (0.35, 1.0), (0.66, 1.0), (0.84, 0.70), (0.95, 0.30), (1, 0.03)]
    for k, (to, height, end, wide, bow) in enumerate(((-58, 6, 0.090, 0.058, -10), (-39, 12, 0.108, 0.054, -8), (-19, 16, 0.133, 0.050, -4), (2, 17, 0.136, 0.056, 6), (23, 15, 0.126, 0.060, 10), (45, 10, 0.106, 0.060, 12))):
        hair.strand(hair.comb(to, height, end, 0.006, bow, start=0.10), wide, 0.010, strip=(k * 2) % 5, taper=flat)
    for k, (to, height, end, wide, bow, lift) in enumerate(((37, 10, 0.092, 0.060, 19, 0.010), (11, 14, 0.108, 0.058, 15, 0.012), (-46, 9, 0.086, 0.046, -12, 0.010), (60, 5, 0.066, 0.038, 14, 0.010))):
        hair.strand(hair.comb(to, height, end, lift, bow, start=0.10, flick=-0.08, sway=(0.34, 0.36, -0.28, 0.2)[k]), wide, strip=(k * 2 + 1) % 5, taper=swept, segment=0.011)
    for to, height, end, wide, bow, lift, sway in ((-9, 12, 0.098, 0.024, 4, 0.014, 0.2), (26, 11, 0.100, 0.019, 17, 0.015, 0.35), (-31, 12, 0.110, 0.020, -7, 0.013, -0.25)):
        hair.strand(hair.comb(to, height, end, lift, bow, start=0.12, flick=0.06, sway=sway), wide, 0.0068, strip=3, taper=flat, segment=0.012)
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
        a.box(-180, 1.328, 180, 1.36, CORAL)

    area = w.area(300, 300, (-180, 0.92, 180, 1.36), suit)
    neck = lambda t, h: 0.0045 + 0.0075 * smooth(1.322, 1.329, h)  # noqa: E731
    w.on_torso(w.around(28), [0.925, 0.96, 1.0, 1.035, 1.07, 1.105, 1.14, 1.17, 1.20, 1.23, 1.26, 1.285, 1.303, 1.315, 1.3215, 1.328, 1.336, 1.345], area, out=neck, hem=(0, 0.02))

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
    w.trousers(top, legs, 0.968, 0.704, lambda t, h: 0.008 + 0.008 * smooth(0.96, 0.84, h),
               lambda t, h: 0.011 + 0.013 * smooth(0.80, 0.71, h) + 0.006 * np.cos(np.radians(t) * 3) * smooth(0.77, 0.71, h), rows=9, hem=0.03)

    def tights(a):
        C.cloth("2f3650", "242a40")(a)
        C.seam([(180, 0.7), (180, 0.1)], "49557a", 3)(a)
        a.box(-180, 0.572, 180, 0.578, "49557a")

    area = w.area(160, 220, (-180, 0.22, 180, 0.74), tights)
    rows = [0.74, 0.69, 0.64, 0.60, 0.565, 0.54, 0.515, 0.49, 0.465, 0.43, 0.39, 0.35, 0.31, 0.27, 0.235]
    w.on_leg("R", w.around(18), rows, area, out=0.002)

    # One leg wears a long striped sock: the odd one out.
    def sock(a):
        C.cloth("2f3650", "242a40")(a)
        a.box(-180, 0.20, 180, 0.600, CREAM)
        for y in (0.576, 0.556):
            a.box(-180, y, 180, y + 0.010, CORAL)

    area = w.area(160, 220, (-180, 0.22, 180, 0.74), sock)
    thick = lambda t, h: 0.002 + 0.0035 * smooth(0.606, 0.598, h) + 0.0025 * bump(h, 0.594, 0.006)  # noqa: E731
    w.on_leg("L", w.around(18), [0.74, 0.69, 0.64, 0.612, 0.603, 0.598, 0.592, 0.565, 0.54, 0.515, 0.49, 0.465, 0.43, 0.39, 0.35, 0.31, 0.27, 0.235], area, out=thick)

    # Boots: a slim shaft over a heel, a tongue, and one strap.
    def boot(a):
        C.cloth(CREAM, "e2cdd2")(a)
        a.box(-180, 0.02, 180, 0.060, CORAL)
        a.polygon([(-52, 0.02), (52, 0.02), (40, 0.088), (-40, 0.088)], INK)
        a.polygon([(-40, 0.088), (40, 0.088), (17, 0.125), (17, 0.40), (-17, 0.40), (-17, 0.125)], DARK)
        for y in np.arange(0.130, 0.235, 0.021):
            C.seam([(-19, y), (0, y + 0.006), (19, y)], CORAL, 5)(a)
        for x in (-1, 1):
            C.seam([(x * 40, 0.088), (x * 21, 0.125), (x * 21, 0.40)], "c79aa0", 3)(a)
            C.seam([(x * 128, 0.03), (x * 122, 0.085), (x * 150, 0.13)], "c79aa0", 3)(a)
        a.polygon([(180, 0.03), (128, 0.03), (124, 0.080), (150, 0.125), (180, 0.13)], INK)
        a.polygon([(-180, 0.03), (-128, 0.03), (-124, 0.080), (-150, 0.125), (-180, 0.13)], INK)
        a.box(-180, 0.246, 180, 0.40, INK)
        a.box(-180, 0.252, 180, 0.258, CORAL)

    def sole(a):
        a.fill(DARK)
        a.box(-180, 0.62, 180, 0.86, CORAL)

    area = w.area(300, 200, (-180, 0.03, 180, 0.28), boot)
    under = w.area(200, 36, (-180, 0, 180, 1), sole)
    tongue = w.area(50, 60, (-1, -1, 1, 1), lambda a: (a.fill(CORAL), a.box(-0.55, -0.9, 0.55, 0.62, "e2475a"), a.box(-0.2, 0.1, 0.2, 0.4, CREAM)))
    strap = w.area(60, 30, (-1, 0, 1, 1), INK)
    for side in "LR":
        w.shoe(side, area, under, sole=0.034, top=0.262, width=0.0415, length=0.134, heel=-0.083, open_out=0.0075, flare=0.0035, bulk=0.0, step=0.62)
        w.leg_plate(side, (0, 0.262), (44, 0.040), tongue, out=0.009, height=0.005, round_corners=0.5)
        ring = lambda t, h, o, side=side: w.leg(side, t, h, o)  # noqa: E731
        w.strap([(-180, 0.176), (-90, 0.172), (0, 0.168), (90, 0.172), (179, 0.176)], 0.015, strap, out=0.0095, thick=0.004, count=20,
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
        for x, lean in ((62, 9), (84, -8), (112, 10), (140, -7), (220, 8), (246, -10), (276, 8), (300, -9)):
            C.crease([(x, 1.090), (x + lean * 0.4, 1.112), (x + lean, 1.140)], "c93a4c", 7)(a)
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
        # The front edges are straight lines that part towards the hem.
        return w.torso(180 + (t - 180) * np.interp(h, levels, widths), h, o)

    def loose(t, h):
        # The cloth hangs from the shoulders, blouses over the ribbed hem, and is pulled in by it.
        shape = 0.014 + 0.024 * smooth(1.30, 1.18, h) + 0.016 * bump(h, 1.112, 0.030) - 0.024 * smooth(1.092, 1.078, h)
        wave = np.abs(np.sin(np.radians(t) * 4.5 + 0.9 * np.sin(np.radians(t) * 2)))
        front = smooth(95, 135, np.abs(t - 180))
        shape = shape + front * (0.016 * smooth(1.175, 1.12, h) - 0.004 * bump(h, 1.19, 0.03))
        return shape - 0.007 * (1 - wave) ** 2 * bump(h, 1.115, 0.032)

    # Where the edge must lie on the body, for a line that is straight from the neck to the hem.
    levels = np.linspace(1.05, 1.33, 29)
    turns = np.linspace(4, 80, 153)
    widths = np.array([(180 - np.interp(0.046 + 0.026 * smooth(1.33, 1.05, h), w.torso(turns, h, loose(turns, np.full(153, h)))[:, 0], turns)) / 156 for h in levels])

    heights = [1.055, 1.068, 1.080, 1.090, 1.104, 1.122, 1.145, 1.17, 1.195, 1.22, 1.245, 1.268, 1.288, 1.305, 1.318, 1.328]
    chest = lambda p, h: w.torso_weights(p, h)  # noqa: E731
    w.sheet_of(open_front, chest, np.linspace(24, 336, 41), heights, area, out=loose, closed=False, thick=0.005, lining=inside)
    piping = w.area(24, 120, (-1, 0, 1, 1), lambda a: (a.fill(CREAM), a.box(-0.35, 0, 0.35, 1, INK)))
    for turn in (24, 336):
        C.edging(w, open_front, turn, heights[:-1], chest, piping, loose, width=0.014, thick=0.0085)

    def neck_band(a):
        a.fill(CREAM)
        a.box(-400, 0.80, 400, 1.0, CORAL)
        for x0, x1 in ((0, 40), (320, 360)):
            a.box(x0, 0, x1, 1, INK)

    area = w.area(260, 60, (30, 0, 330, 1), neck_band)
    C.collar(w, area, (0.066, 1.318, 1.300), (0.082, 1.384, 1.352), 34, 326, inside, thick=0.006, deep=0.92)

    # Sleeves: the cloth drops from the shoulder, breaks at the elbow, and gathers over a tight cuff.
    def sleeve(main, dark, stripe):
        def paint(a):
            a.fill(main)
            a.paint(lambda x, y: smooth(0.36, 0.475, y) * 0.55, dark)
            a.box(-180, 0.165, 180, 0.190, stripe)
            a.box(-180, 0.196, 180, 0.202, stripe)
            # Zigzag folds between the elbow and the cuff, and rays from the bend.
            for x, y, dx, dy in ((-150, 0.452, 60, -0.028), (-90, 0.424, 66, 0.022), (-20, 0.452, 62, -0.030), (44, 0.420, 60, 0.026), (106, 0.450, 60, -0.026),
                                 (60, 0.330, 70, -0.020), (66, 0.338, 76, 0.014), (30, 0.322, -50, -0.018), (24, 0.336, -56, 0.016)):
                C.crease([(x, y), (x + dx * 0.5, y + dy * 0.75), (x + dx, y + dy)], dark, 4)(a)
            a.box(-180, 0.474, 180, 0.60, INK)
            a.box(-180, 0.467, 180, 0.474, stripe)
            for x in range(-180, 180, 12):
                a.box(x, 0.478, x + 4, 0.60, "39425f")
        return paint

    xs = [0.080, 0.100, 0.122, 0.148, 0.178, 0.208, 0.238, 0.264, 0.286, 0.304, 0.320, 0.336, 0.354, 0.376, 0.400, 0.424, 0.446, 0.462, 0.472, 0.486, 0.504]
    creases = C.total(C.folds(0.328, 0.055, 0.009, 2.4, 0.45, 90), C.folds(0.436, 0.038, 0.012, 1.8, 0.6, -40), C.folds(0.15, 0.05, 0.004, 1.5, 0.8, 0))
    puff = lambda t, x: (0.011 + 0.008 * smooth(0.09, 0.20, x) + 0.019 * bump(x, 0.432, 0.048) - 0.013 * smooth(0.455, 0.480, x)  # noqa: E731
                         - 0.010 * smooth(0.14, 0.085, x))
    for side, colors in (("L", (CREAM, "d8b9c6", CORAL)), ("R", (CORAL, "e2475a", CREAM))):
        area = w.area(200, 290, (-180, 0.06, 180, 0.515), sleeve(*colors))
        w.on_arm(side, w.around(20), xs, area, out=puff, hem=(0, 0.03), fold=creases)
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
        a.box(-0.30, 0.12, 0.10, 0.58, C.LIME)
        a.polygon([(0.3, -0.6), (0.62, -0.1), (0.80, -0.1), (0.48, -0.6)], TEAL)
        a.polygon([(0.05, -0.6), (0.37, -0.1), (0.55, -0.1), (0.23, -0.6)], TEAL)

    area = w.area(150, 110, (-1, -1, 1, 1), crate)
    spot = w.torso(152, 0.925, 0.062)
    C.box_prop(w, spot, (0.185, 0.125, 0.075), 152 + 180 - 180, area, "J_Bip_C_Hips", 0.22)


def build(path):
    fig = skin.Figure(leg=1.10, torso=0.985, head=0.94)
    sheets = paint.Sheet(color="ffe3d6"), paint.Sheet(color="123240"), paint.Sheet(color=INK)
    face = Face(dict(eyes="soft", iris=("0b3a44", "19a7a8", "a8fff0"), lash="101a24", brow="123542", scalp="123848", smile=0.0010, smirk=0.0022, brow_raise=0.0030), sheets[0])
    face.build()
    hair = style_hair(face, sheets[1])
    wardrobe = Wardrobe(fig, sheets[2], face.flat_uv)
    dress(wardrobe)
    C.finish(path, "Maren", fig, face, hair, wardrobe, sheets, {
        "Skin": dict(shade_color="eab4bd", softness=0.02, shadow_push=0.06),
        "Hair": dict(shade_color="8f9bd8", border_color="ffffff"),
        "Outfit": dict(shade_color="a7a0dc", border_color="ffe0d8", shadow_push=0.05)}, STANCE)


# Weight on her right leg, hips out, a hand on the belt, the head cocked: she has heard your excuse before.
STANCE = dict(
    hips=[-0.034, -0.014, 0.004],
    feet=dict(L=[0.128, 0.050, 24, 0.0], R=[-0.066, -0.020, -8, 0.0]),
    turns={
        "J_Bip_C_Hips": [2, -8, -6], "J_Bip_C_Spine": [-3, 3, 5], "J_Bip_C_Chest": [-3, 4, 5], "J_Bip_C_UpperChest": [2, 2, 2],
        "J_Bip_C_Neck": [3, 4, -4], "J_Bip_C_Head": [3, 6, -7],
        "J_Bip_L_Shoulder": [0, 0, 3], "J_Bip_L_UpperArm": [0, 24, -52], "J_Bip_L_LowerArm": [0, -22, -92], "J_Bip_L_Hand": [0, -10, 28],
        "J_Bip_R_Shoulder": [0, 0, 2], "J_Bip_R_UpperArm": [0, 6, 72], "J_Bip_R_LowerArm": [0, 26, 8], "J_Bip_R_Hand": [0, 6, 4],
        **{"J_Bip_R_%s%d" % (f, j): [0, 0, 14 + 5 * k] for k, f in enumerate(("Index", "Middle", "Ring", "Little")) for j in (1, 2, 3)},
        **{"J_Bip_L_%s%d" % (f, j): [0, 0, -12 - 5 * k] for k, f in enumerate(("Index", "Middle", "Ring", "Little")) for j in (1, 2, 3)},
    })
