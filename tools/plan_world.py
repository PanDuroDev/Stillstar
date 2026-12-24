"""Plans the open world by calculation: land, climate, rivers, and places.

Run: python tools/plan_world.py [output folder for pictures]
Needs numpy, scipy, numba, and Pillow. See docs/world_plan.md for the reasons behind the numbers.

The layout of the ranges, coasts, and lowlands is drawn by hand below. Everything else follows:
rain and temperature from the land and one wind, rivers from the drainage of the eroded land,
and places from slope, climate, sight, and distance."""

import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage

import world_kernels as wk

ROOT = Path(__file__).resolve().parents[1]

# --- Size ---------------------------------------------------------------------

SEED = 20261224
SIZE = 4096  # Side of the terrain, 1 m per vertex.
FAR_SIZE = 8192  # Side of the land that can be seen beyond it.
CELL = 8  # The large forms are worked out on this grid, over FAR_SIZE.
SEA_LEVEL = -6.0

# --- Pace: resources/player/default_player_movement.tres ------------------------

WALK_SPEED = 4.5
SPRINT_SPEED = 7.0
STEEPEST_WALK = 48.0
JUMP_HEIGHT = 5.0**2 / (2 * 9.8)

# --- The hand-drawn part --------------------------------------------------------

HOME = (128.0, 128.0)
# Coast from north to south-east; land lies to the east and north of it.
COAST = [
    (-1500, -4400), (-1650, -2600), (-1850, -1950), (-1800, -1560), (-1520, -1330), (-1180, -1190), (-1010, -1060),
    (-1180, -930), (-1540, -900), (-1760, -720), (-1700, -330), (-1790, 80), (-1690, 480), (-1740, 860), (-1520, 1010),
    (-1330, 1150), (-1430, 1290), (-1660, 1360), (-1700, 1620), (-1420, 1760), (-1020, 1700), (-770, 1480), (-540, 1310),
    (-270, 1400), (0, 1640), (340, 1690), (520, 1500), (590, 1260), (720, 1200), (840, 1330), (930, 1540), (1180, 1700),
    (1500, 1660), (1740, 1780), (1950, 2150), (2600, 2500), (4400, 2700),
]
# Middle x, z, radius, height above the sea.
ISLANDS = [
    (-1330, -1090, 48, 17), (-560, 1700, 85, 26), (560, 1770, 60, 20), (-1880, 640, 62, 22), (1260, 1880, 55, 20),
    (-3000, 700, 420, 130), (-2900, -1300, 330, 100), (-1100, 3000, 460, 150), (900, 3100, 380, 120), (-2700, 2500, 420, 120),
]
# Massifs: middle x, z, height, reach. Each one makes its own snow on top, forest on the side the wind meets, and
# dry land behind it. So they are many, of middle size, and evenly spread: 700 to 950 m from one to the next.
MASSIFS = {
    "Frostcrown": [(-420, -1130, 158, 300), (-600, -960, 104, 220)],
    "Mirrorhorn": [(470, -1420, 150, 290), (640, -1290, 100, 220)],
    "Whitehorn": [(1350, -1330, 160, 300), (1280, -1080, 96, 210)],
    "Pilgrim's Tooth": [(-1300, -1520, 132, 240)],
    "Westwall": [(-1330, -330, 136, 270), (-1210, -120, 98, 220)],
    "Heron Peak": [(-560, -260, 126, 235)],
    "Sunbreak": [(760, -560, 146, 270), (880, -360, 100, 220)],
    "Eastwatch": [(1500, -240, 134, 250)],
    "Skyhorn": [(820, 420, 140, 260), (740, 610, 84, 190)],
    "Southspine": [(-330, 760, 140, 260), (-440, 930, 90, 200)],
    "Emberpeak": [(1370, 760, 148, 270), (1500, 960, 92, 210)],
    "Tidehorn": [(-1230, 1500, 138, 260)],
    "Lantern Hill": [(330, 1380, 112, 215)],
}
# Single hills break up the lowland and carry views: middle x, z, height, reach.
HILLS = [
    (-250, 250, 34, 170), (330, -230, 40, 180), (430, 330, 30, 150), (-60, 470, 28, 140), (120, -620, 32, 170), (-820, 330, 40, 180),
    (360, 1010, 36, 160), (880, 1080, 40, 180), (1440, 330, 38, 170), (-1500, -760, 34, 170), (-1010, 720, 34, 160), (1200, 1400, 32, 150),
    (-900, -1500, 38, 190), (-60, -1560, 36, 170), (-620, 1300, 34, 160), (1000, -960, 36, 170), (-1500, 480, 36, 170), (-120, -820, 30, 150),
]
# High ground with cliffs: middle x, z, radius, height. The three highest carry open snowfields one can cross.
PLATEAUS = [
    (-170, -1330, 250, 74), (1130, -700, 230, 72), (-1010, -90, 210, 70), (1180, 560, 220, 58), (-640, 640, 200, 52), (-1060, 1330, 170, 46),
    (330, -930, 260, 24), (-880, -620, 250, 26), (1400, 60, 260, 26), (560, 1200, 210, 22), (-1330, 980, 230, 20),
]
# A mountain that lost its top: middle x, z, radius of the ring, height of the ring, floor. A round lake lies within.
CALDERA = (-880, 1020, 190, 62, 24)
LOWLANDS = [
    (1.0, 330, [(128, 128), (380, 380), (470, 760), (600, 1080), (660, 1300)]),
    (3.0, 210, [(-330, -120), (128, 60)]),
    (2.0, 200, [(-760, 700), (-650, 1000), (-560, 1330)]),
    (4.0, 180, [(-870, -760), (-1000, -930), (-1080, -1060)]),
    (4.0, 170, [(1080, 1250), (960, 1450), (900, 1560)]),
    (15.0, 230, [(330, -1600), (330, -1250), (230, -900), (160, -500), (128, 60)]),
    (12.0, 200, [(1500, -1180), (1330, -1000), (1500, -520), (1480, 60)]),
    (8.0, 190, [(-1180, -1420), (-1000, -1230), (-1010, -1060)]),
]
# The walker's limit. Between the marks of BORDER_LAND it runs along a wall of rock, elsewhere through the sea.
BORDER = [
    (-2000, -1800), (-1760, -1860), (-1300, -1925), (-820, -1900), (-300, -1945), (220, -1915), (760, -1950), (1250, -1910),
    (1640, -1790), (1790, -1330), (1845, -880), (1790, -420), (1850, 60), (1795, 560), (1845, 1040), (1800, 1480), (1850, 1990),
    (1300, 1985), (700, 1960), (0, 1950), (-700, 1965), (-1300, 1960), (-1820, 1900), (-1975, 1450), (-1990, 700), (-1985, -200), (-1990, -1000),
]
BORDER_LAND = (0, 16)

# --- Climate --------------------------------------------------------------------

WIND = (0.8, 0.6)  # Where it blows to: the direction of the game's dust and dunes.
SEA_WARMTH = 10.2  # Yearly mean at the sea in the middle of the map, in degrees Celsius.
NORTHWARD_COOLING = 3.0 / 4096.0
VERTICAL_SCALE = 20.0  # One metre of the game stands for this many of the real world.
LAPSE = 6.5 / 1000.0 * VERTICAL_SCALE
SHADE_COOLING = 1.5
SNOW_BELOW = 0.0
DESERT_BELOW = 250.0
STEPPE_BELOW = 400.0
FOREST_ABOVE = 640.0
TREELINE = 1.5
# The damp air: uptake length over water, rain on level ground and from lift, drying where it sinks,
# share of its water that rain costs per metre, sideways mixing, rain of a soaked sky, damp given back by land.
UPTAKE = 420.0
BASE_RAIN = 0.42
LIFT_RAIN = 3.0
SINK_DRYING = 5.0
SPENT = 1.0 / 1300.0
MIXING = 0.16
MOST_RAIN = 2300.0
RECYCLED = 0.27
BANK_WATER = 560.0  # River and lake shores drink from the ground as if this much more rain fell.
BANK_REACH = 150.0


def grid(size, cell):
    line = np.arange(size // cell, dtype=np.float64) * cell - size / 2
    return np.meshgrid(line, line)


def smooth(low, high, value):
    t = np.clip((value - low) / (high - low), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def to_line(x, z, points):
    """Distance to a line of points, and the share of the way along it."""
    points = np.asarray(points, np.float64)
    lengths = np.hypot(*np.diff(points, axis=0).T)
    starts = np.concatenate([[0.0], np.cumsum(lengths)])
    course = np.column_stack([points[:, 0], np.zeros(len(points)), points[:, 1]])
    away, along = wk.nearest_on_course(x, z, course, starts, 1e5)
    return away.astype(np.float64), along / starts[-1]


def inside(x, z, points):
    """Signed distance to a closed outline, positive within."""
    points = np.asarray(points, np.float64)
    away, _ = to_line(x, z, np.vstack([points, points[:1]]))
    within = np.zeros(x.shape, bool)
    for (ax, az), (bx, bz) in zip(points, np.roll(points, -1, axis=0)):
        crosses = (az > z) != (bz > z)
        if az != bz:
            within ^= crosses & (x < (bx - ax) * (z - az) / (bz - az) + ax)
    return np.where(within, away, -away)


def warped(x, z, wave, strength, seed):
    return x + wk.fbm(x, z, wave, 3, seed) * strength, z + wk.fbm(x, z, wave, 3, seed + 50) * strength


class Land:
    """The large forms of the world on a grid of CELL metres over FAR_SIZE."""

    def __init__(self):
        self.x, self.z = grid(FAR_SIZE, CELL)
        x, z = self.x, self.z
        cx, cz = warped(x, z, 300.0, 170.0, SEED + 1)
        self.shore = inside(cx, cz, COAST + [(4400, -4400)])  # Metres inland; negative at sea.
        for ix, iz, radius, _high in ISLANDS:
            self.shore = np.maximum(self.shore, radius - np.hypot(cx - ix, cz - iz))
        self.border = inside(*warped(x, z, 160.0, 26.0, SEED + 9), BORDER)
        self.home = smooth(150, 60, np.hypot(np.maximum(np.abs(x - 128) - 128, 0), np.maximum(np.abs(z - 128) - 128, 0)))
        self.banks = np.zeros(x.shape)
        self.design = self._design(x, z)
        self.height = self._erode(self.design)
        self.climate()
        self._shape_desert()
        self.climate()
        self.drain()

    def _design(self, x, z):
        inland = np.maximum(self.shore, 0.0)
        broad = wk.fbm(x, z, 620.0, 4, SEED + 2)
        height = 3.0 + 15.0 * smooth(40, 1100, inland) + 24.0 * smooth(760, 40, self.border) * smooth(80, 420, inland) + 11.0 * broad
        for px, pz, radius, high in PLATEAUS:
            wx, wz = warped(x, z, 240.0, 70.0, SEED + 11)
            height += high * smooth(radius, radius * (0.80 if high > 40 else 0.72), np.hypot(wx - px, wz - pz))
        for high, wide, line in LOWLANDS:
            away, _ = to_line(*warped(x, z, 300.0, 60.0, SEED + 12), line)
            share = smooth(wide * 1.5, wide * 0.35, away)
            height = height * (1 - share) + (high + 5.0 * broad) * share
        ring_x, ring_z, ring, ring_high, floor = CALDERA
        away = np.hypot(*(a - b for a, b in zip(warped(x, z, 150.0, 34.0, SEED + 15), (ring_x, ring_z))))
        bowl = smooth(ring * 0.95, ring * 0.55, away)
        height = height * (1 - bowl) + floor * bowl + ring_high * np.exp(-(((away - ring) / 62.0) ** 2))
        wx, wz = warped(*warped(x, z, 480.0, 90.0, SEED + 13), 150.0, 60.0, SEED + 16)
        rough = 0.5 + 0.5 * wk.fbm(x, z, 260.0, 4, SEED + 14)
        self.mountain = np.zeros(x.shape)
        for px, pz, high, reach in [peak for massif in MASSIFS.values() for peak in massif] + HILLS:
            self.mountain += high * np.exp(-1.9 * (np.hypot(wx - px, wz - pz) / reach) ** 1.55)
        # The rim of the world and what lies behind it.
        behind = -self.border * smooth(-60, 260, self.shore)
        rim = (128.0 * smooth(-120, 230, behind) * (0.78 + 0.5 * rough) - 58.0 * smooth(420, 1500, behind)) * smooth(-30, 200, self.shore)
        self.mountain = np.maximum(self.mountain, np.maximum(rim, 0.0))
        # Sharp crests and spurs between the valleys that the rivers will deepen.
        spurs = 1.0 - np.abs(wk.fbm(wx, wz, 330.0, 4, SEED + 17)) * 2.2
        height += self.mountain * (0.55 + 0.3 * rough + 0.34 * spurs)
        coast = smooth(0, 190, self.shore)
        beach = SEA_LEVEL + np.where(self.shore > 0, self.shore * 0.045, np.maximum(self.shore * 0.07, -24.0))
        # Steep land meets the sea in cliffs, low land in beaches.
        coast = np.maximum(coast, smooth(0, 45, self.shore) * smooth(28, 70, self.mountain))
        height = beach * (1 - coast) + np.maximum(height, SEA_LEVEL + 2.5) * coast
        for ix, iz, radius, high in ISLANDS:
            away = np.hypot(cx_(x, z) - ix, cz_(x, z) - iz) / radius
            height = np.maximum(height, SEA_LEVEL - 14 + (high + 14) * smooth(1.35, 0.1, away) * (0.8 + 0.3 * rough))
        return height

    def _erode(self, height):
        """Rivers cut the valleys, and slopes that are too steep slide into them."""
        sea = height < SEA_LEVEL
        rain = np.full(height.shape, CELL * CELL / 1e6)
        limit = 0.86 + 0.3 * wk.fbm(self.x, self.z, 140.0, 3, SEED + 18)
        for step in range(34):
            if step % 3 == 0:
                filled, receiver, order = wk.fill_pits(height, sea, 1e-3)
                flow = wk.gather(receiver, order, rain)
            soft = 13.0 * smooth(4, 60, self.mountain) + 1.2
            height = wk.incise(height, filled, receiver, order, flow, soft, CELL)
            height = np.maximum(height + 0.009 * self.mountain * (self.shore > 0), np.where(sea, height, SEA_LEVEL + 0.4))
            height = wk.slide(height, limit, CELL, 6)
        return height

    def _shape_desert(self):
        """Dry land weathers into table mountains; dunes and ledges follow at one metre."""
        ridges = wk.fbm(self.x, self.z, 210.0, 2, SEED + 31)
        table = smooth(0.20, 0.36, ridges) * smooth(60, 20, self.mountain) * smooth(60, 200, self.shore)
        self.table = 34.0 * table * smooth(0.45, 0.8, ndimage.gaussian_filter(self.desert, 5)) * (1 - self.home)
        self.height = self.height + self.table

    def drain(self):
        """Where the rain runs together, in square kilometres that get a metre of rain."""
        kept = self.height + 14.0 * smooth(0.02, 0.5, self.home)  # Rivers go around the start meadow.
        for px, pz, radius in getattr(self, "kept_dry", []):
            kept = kept + 10.0 * smooth(radius + 60, radius, np.hypot(self.x - px, self.z - pz))
        self.filled, self.receiver, order = wk.fill_pits(kept, self.height < SEA_LEVEL, 1e-3)
        self.flow = wk.gather(self.receiver, order, self.rain / 1000.0 * CELL * CELL / 1e6).reshape(kept.shape)

    def climate(self):
        x, z, high = self.x, self.z, self.height
        soft = ndimage.gaussian_filter(np.maximum(high, SEA_LEVEL), 40 / CELL)
        north = np.gradient(soft, CELL, axis=0)  # Rises southwards: the slope looks north, away from the sun.
        self.warmth = SEA_WARMTH + z * NORTHWARD_COOLING - LAPSE * (np.maximum(high, SEA_LEVEL) - SEA_LEVEL) - SHADE_COOLING * np.clip(north / 0.5, -1, 1)
        broad = ndimage.gaussian_filter(np.maximum(high, SEA_LEVEL), 72 / CELL)
        water = ndimage.gaussian_filter((high < SEA_LEVEL).astype(np.float64), 16 / CELL)
        settings = (WIND[0], WIND[1], UPTAKE, BASE_RAIN, LIFT_RAIN, SINK_DRYING, SPENT, MIXING, MOST_RAIN, RECYCLED)
        rain, self.damp = wk.carry_moisture(broad, water, CELL, tuple(float(s) for s in settings))
        # Clouds drift on while they rain out.
        self.rain = ndimage.gaussian_filter(rain, 48 / CELL)
        self.rain = self.rain + BANK_WATER * self.banks
        patchy = wk.fbm(x, z, 90.0, 3, SEED + 21)
        groves = wk.fbm(x, z, 230.0, 3, SEED + 22)
        self.snow = smooth(0.9, -0.9, self.warmth - SNOW_BELOW + 1.6 * patchy)
        self.desert = smooth(DESERT_BELOW + 60, DESERT_BELOW - 60, self.rain + 90 * patchy) * (1 - self.snow)
        self.forest = smooth(FOREST_ABOVE - 110, FOREST_ABOVE + 110, self.rain + 150 * patchy + 330 * groves) * (1 - self.snow) * smooth(TREELINE - 0.6, TREELINE + 0.6, self.warmth)


def cx_(x, z):
    return warped(x, z, 300.0, 170.0, SEED + 1)[0]


def cz_(x, z):
    return warped(x, z, 300.0, 170.0, SEED + 1)[1]


# --- Rivers and lakes -----------------------------------------------------------

STEM_FLOW = 0.12  # A river needs this much water at its mouth, and a side river at its confluence.
SPRING_FLOW = 0.02  # Rivers begin where this much has run together.
SHORTEST_RIVER = 420.0
RIVER_STEP = 52.0  # Between course points. A bend takes 7 to 12 channel widths of 12 m.
BEND = 15.0
WIDE_BEND = 34.0  # Slow wide bends on open ground; none in gorges.
REACH_FALL = 0.012  # Slope of the water between falls.
GORGE = 8.0  # The river cuts this deep before its bed steps down, and up to DEEP_GORGE in the mountains.
DEEP_GORGE = 34.0
LEAST_FALL = 4.5
LAKE_EVERY = 640.0
LAKE_REACH = 1.75
SEA_MOUTH = SEA_LEVEL - 0.1
JOIN = 0.015  # A river meets a lake this far below the lake's level.
HOME_POND = (122.0, 214.0, 23.0, -2.2)


class Water:
    """Rivers along the computed drainage, with lakes where they meet and where the valley is flat."""

    def __init__(self, land):
        self.land = land
        self.rivers, self.lakes, self.frozen, self.falls = [], [], [], []
        self.low = ndimage.minimum_filter(land.height, 3)
        smooth_high = ndimage.gaussian_filter(land.height, 2.0)
        self.relief = ndimage.maximum_filter(smooth_high, 11) - ndimage.minimum_filter(smooth_high, 11)
        ring_x, ring_z, ring, _, floor = CALDERA
        self._add_lake(ring_x, ring_z, ring * 0.36, floor - 1.0)
        for path in self._stems():
            self._lay(path)
        self._add_still_water()
        land.banks = smooth(BANK_REACH, 25, self.near(land.x, land.z))
        land.climate()

    def _cell(self, x, z):
        half = FAR_SIZE / 2
        return int(np.clip((z + half) / CELL + 0.5, 0, FAR_SIZE // CELL - 1)), int(np.clip((x + half) / CELL + 0.5, 0, FAR_SIZE // CELL - 1))

    def _stems(self):
        """Courses from mouth to spring, as cells, the largest first. Each knows the river it joins."""
        land, columns = self.land, self.land.height.shape[1]
        flow = land.flow.ravel()
        wet = np.flatnonzero((flow > SPRING_FLOW) & (land.height.ravel() > SEA_LEVEL) & (land.border.ravel() > 24))
        above = {}
        for index in wet:
            above.setdefault(int(land.receiver[index]), []).append(int(index))
        sea = land.height.ravel() <= SEA_LEVEL
        starts = sorted((i for i in wet if flow[i] > STEM_FLOW and sea[land.receiver[i]]), key=lambda i: -flow[i])
        queue = [(int(i), None) for i in starts]
        stems = []
        while queue:
            index, joins = queue.pop(0)
            path = [int(land.receiver[index]), index] if joins is not None else [index]
            side = []
            while index in above:
                into = sorted(above[index], key=lambda i: -flow[i])
                side += [(other, index) for other in into[1:] if flow[other] > STEM_FLOW * 0.75]
                index = into[0]
                path.append(index)
            if len(path) * CELL * 1.2 > SHORTEST_RIVER:
                spots = np.array([(i % columns * CELL - FAR_SIZE / 2, i // columns * CELL - FAR_SIZE / 2) for i in path], np.float64)
                stems.append((spots, joins is not None))
                queue += side
        return stems

    def _lay(self, stem):
        """Smooths a course, bends it, finds the water levels from the mouth up, and splits it at lakes."""
        spots, joins = stem
        spots = np.column_stack([ndimage.gaussian_filter1d(spots[:, k], 4.0, mode="nearest") for k in range(2)])
        lengths = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(spots, axis=0).T))])
        count = max(int(lengths[-1] / RIVER_STEP), 5)
        along = np.linspace(0, lengths[-1], count + 1)
        course = np.column_stack([np.interp(along, lengths, spots[:, k]) for k in range(2)])
        ahead = np.gradient(course, axis=0)
        aside = np.column_stack([-ahead[:, 1], ahead[:, 0]]) / np.maximum(np.hypot(*ahead.T), 1e-6)[:, None]
        wave = np.sin(along / 118.0 * np.pi + len(self.rivers) * 1.7) * BEND * smooth(0, 120, along) * smooth(lengths[-1], lengths[-1] - 120, along)
        open_ground = np.array([smooth(14, 5, self.relief[self._cell(*spot)]) for spot in course])
        ends = smooth(60, 260, along) * smooth(lengths[-1] - 60, lengths[-1] - 260, along)
        wave += WIDE_BEND * open_ground * ends * np.sin(along / 205.0 * np.pi + 2.0 + 1.3 * len(self.rivers) + 0.9 * np.sin(along / 330.0))
        course += aside * wave[:, None]
        ground = np.array([self.low[self._cell(x, z)] for x, z in course])
        peaks = np.array([ndimage.maximum(self.land.mountain[max(r - 6, 0):r + 7, max(c - 6, 0):c + 7]) for r, c in (self._cell(x, z) for x, z in course)])
        if joins:
            lake = self._lake_at(course[0], 60.0)
            if lake is None:
                level = self._level_at(course[0])
                lake = self._add_lake(course[0, 0], course[0, 1], 27.0, level)
                if lake is None:
                    return
            level = lake[3] - JOIN
        else:
            level = SEA_MOUTH
        # From the mouth upstream: the water climbs gently, and steps up where the gorge gets too deep.
        levels, steps = [level], [0.0]
        since_lake, lakes_here = 260.0, []
        is_sea = not joins
        for at in range(1, len(course)):
            step = np.hypot(*(course[at] - course[at - 1]))
            level += step * REACH_FALL
            deep = GORGE + (DEEP_GORGE - GORGE) * smooth(18, 80, peaks[at])
            cut = ground[at] - 1.0 - level
            drop = cut if cut > deep and at < len(course) - 1 else 0.0
            level += drop
            since_lake += step
            levels.append(level)
            steps.append(drop)
            flat = self.relief[self._cell(*course[at])]
            near_end = at < 4 or at > len(course) - 4
            if since_lake > LAKE_EVERY and drop == 0 and flat < 9 and cut < 6 and not near_end and steps[at - 1] == 0:
                radius = float(np.clip(74 - 5.5 * flat, 28, 66))
                lake = self._add_lake(course[at, 0], course[at, 1], radius, level)
                if lake is not None:
                    lakes_here.append(at)
                    since_lake = 0.0
        self._write(course, np.array(levels), np.array(steps), joins, lakes_here)

    def _write(self, course, levels, steps, joins, lakes_here):
        """Turns the course round, spring first, with two close points at each fall and gaps at lakes."""
        points = []
        for at in range(len(course) - 1, -1, -1):
            x, z = course[at]
            if at + 1 < len(course) and steps[at + 1] > 0:
                pass
            if steps[at] > 0:
                ahead = (course[at - 1] - course[at]) / np.hypot(*(course[at - 1] - course[at]))
                points.append([x, levels[at], z, at])
                foot = course[at] + ahead * 6.0
                points.append([foot[0], levels[at] - steps[at], foot[1], at])
            else:
                points.append([x, levels[at], z, at])
        points = np.array(points)
        splits = [(self._lake_at(course[at], 5.0), at) for at in lakes_here]
        if joins:
            points[-1, 1] = self._lake_at(course[0], 60.0)[3] - JOIN
        parts, rest = [], points
        for lake, at in sorted(splits, key=lambda s: -s[1]):
            cut = int(np.flatnonzero(rest[:, 3] == at)[0])
            parts.append((rest[:cut + 1], None, lake))
            rest = rest[cut:]
        parts.append((rest, None, None))
        before = None
        for part, _, lake in parts:
            river = [list(p[:3]) for p in part]
            if before is not None:
                river = self._leave_lake(river, before, True)
            if lake is not None:
                river = self._leave_lake(river[::-1], lake, False)[::-1]
            elif joins:
                river = self._leave_lake(river[::-1], self._lake_at(course[0], 60.0), False)[::-1]
            before = lake
            if river is not None and len(river) >= 4:
                river = self._downhill(river)
                self.rivers.append([[round(float(v), 3) for v in p] for p in river])
                for a, b in zip(river, river[1:]):
                    if a[1] - b[1] >= LEAST_FALL - 0.5:
                        self.falls.append((b[0], b[2], b[1], a[1] - b[1]))

    @staticmethod
    def _downhill(river):
        for at in range(1, len(river)):
            river[at][1] = min(river[at][1], river[at - 1][1])
        return river

    @staticmethod
    def _leave_lake(river, lake, starts):
        """Begins a river inside a lake, at half its radius, on the lake's level until it is well out."""
        cx, cz, radius, level = lake[:4]
        out = [p for p in river if np.hypot(p[0] - cx, p[2] - cz) > radius + 16]
        if len(out) < 3:
            return river
        first = out[0]
        way = np.array([first[0] - cx, first[2] - cz])
        way /= np.hypot(*way)
        flat = level - JOIN
        rim = [[cx + way[0] * radius * share, flat, cz + way[1] * radius * share] for share in (0.5, 1.02)]
        if starts:
            out[0][1] = min(out[0][1], flat)
        else:
            out[0][1] = max(out[0][1], flat)
        return rim + out

    def _level_at(self, place):
        best, level = 1e9, None
        for river in self.rivers:
            for a in river:
                gap = np.hypot(a[0] - place[0], a[2] - place[1])
                if gap < best:
                    best, level = gap, a[1]
        return level + JOIN

    def _lake_at(self, place, margin):
        for lake in self.lakes:
            if np.hypot(lake[0] - place[0], lake[1] - place[1]) < lake[2] + margin:
                return lake
        return None

    def _add_lake(self, x, z, radius, level):
        for lake in self.lakes + self.frozen:
            if np.hypot(lake[0] - x, lake[1] - z) < (lake[2] + radius) * 1.9 + 70:
                return None
        gap = np.hypot(max(abs(x - 128) - 128, 0), max(abs(z - 128) - 128, 0))
        if gap < radius * LAKE_REACH + 12 or level < SEA_LEVEL + 1.5:
            return None
        lake = [round(float(x), 1), round(float(z), 1), round(float(radius), 1), round(float(level), 3)]
        self.lakes.append(lake)
        return lake

    def _add_still_water(self):
        """Oases in the dry land and frozen tarns in the snow, on the flattest spots far from other water."""
        land = self.land
        near = np.full(land.height.shape, 1e9)
        for x, z in [(p[0], p[2]) for river in self.rivers for p in river] + [(l[0], l[1]) for l in self.lakes]:
            near = np.minimum(near, np.hypot(land.x - x, land.z - z))
        for field, count, radius, frozen in ((land.desert, 4, 27.0, False), (land.snow, 5, 38.0, True)):
            cold = land.warmth < (-0.6 if frozen else 99)
            for _ in range(count):
                fit = (ndimage.minimum_filter(field, 9) > 0.55) & cold & (land.border > 190) & (land.shore > 120) & (near > 330)
                if not fit.any():
                    break
                at = np.unravel_index(np.argmin(np.where(fit, self.relief - np.minimum(near, 900) / 150, 1e9)), fit.shape)
                x, z = land.x[at], land.z[at]
                near = np.minimum(near, np.hypot(land.x - x, land.z - z))
                if self.relief[at] > 17:
                    continue
                size = radius * (1.0 - 0.02 * self.relief[at])
                level = float(np.percentile(land.height[at[0] - 4:at[0] + 5, at[1] - 4:at[1] + 5], 25)) - 0.8
                (self.frozen if frozen else self.lakes).append([round(float(x), 1), round(float(z), 1), round(size, 1), round(level, 3)])
        self.lakes.append(list(HOME_POND))

    def near(self, x, z):
        """Distance to the nearest river or lake shore, for grids of places."""
        away = np.full(np.shape(x), 1e9)
        for river in self.rivers:
            gap, _ = to_line(x, z, [(p[0], p[2]) for p in river])
            away = np.minimum(away, gap - 7)
        for lake in self.lakes + self.frozen:
            away = np.minimum(away, np.hypot(x - lake[0], z - lake[1]) - lake[2] * 1.3)
        return away


# --- Places ---------------------------------------------------------------------

# How far apart things may be. Forty seconds at a walk is 180 m; the farthest spot is under a minute.
EVERY_SECONDS = 40.0
GOOD_GAP = WALK_SPEED * EVERY_SECONDS
FARTHEST = 250.0
# What the eye makes out: 1 degree of height, and never through more haze than this.
SEEN_ANGLE = np.radians(1.0)
HAZE_END = 1500.0
CAMP_AREA = 0.52  # Square kilometres of walkable land for each camp.
CAMP_GAP = 400.0
SAFE_HOME = 400.0
STEEPEST_GROUND = np.tan(np.radians(44.0))  # On the coarse grid; the last word has the check at one metre.
HOUSE = (150.0, 160.0)
SPAWN = (131.0, 146.0)
# Name, radius of the level ground, model height in metres for sight.
CITY_SIZES = {"Sector 07": (135.0, 34.0), "Fallen District": (84.0, 30.0)}
# Kind -> title, where it belongs, level ground it needs, height in metres.
LANDMARKS = {
    "blossom_tree": ("Thousand-Year Blossom", "green", 24, 30), "windmill": ("Windmill", "green", 14, 17), "stone_ring": ("Ring of Standing Stones", "green", 18, 7),
    "gate_row": ("Red Gates", "green forest snow", 14, 8), "giant_sword": ("Fallen Star Blade", "green desert snow", 16, 34),
    "giant_tree": ("Old Giant", "forest", 18, 32), "lantern_shrine": ("Lantern Shrine", "forest snow green", 16, 9), "glow_caps": ("Glowcap Ring", "forest", 16, 8),
    "rock_arch": ("Wind Arch", "desert", 20, 20), "pillars": ("Stone Pillars", "desert green", 26, 38), "colossus": ("Sleeping Colossus", "desert snow", 26, 17), "sky_wreck": ("Fallen Skyship", "desert snow", 28, 15),
    "crystals": ("Crystal Grove", "snow desert", 20, 16), "relay": ("Silent Relay", "green desert forest snow", 18, 16),
    "bell_tower": ("Bell Tower", "green forest snow", 14, 18), "moon_gate": ("Moon Gate", "forest green snow", 14, 11), "koi_banners": ("Banner Field", "green coast", 16, 10),
    "stone_faces": ("Watching Heads", "green desert", 18, 8), "tea_house": ("Tea House", "forest green coast", 14, 6), "obelisk": ("Star Obelisk", "desert snow", 12, 20), "ice_arch": ("Ice Arch", "snow", 18, 14),
    "lighthouse": ("Lighthouse", "coast", 14, 26), "ship_wreck": ("Stranded Ship", "coast", 18, 13), "sea_gate": ("Gate of the Tides", "sea", 10, 14),
}
# The great wonders stay rare, or they are no wonders. The rest may come back up to COMMON times.
RARE = {"giant_sword": 2, "colossus": 2, "sky_wreck": 2, "windmill": 4, "lighthouse": 3, "ship_wreck": 4, "giant_tree": 4, "rock_arch": 5, "sea_gate": 3}
COMMON = 5
SKY_ISLANDS = 7  # Groups of floating islands, over the emptiest skies.
CAMPS = {"outpost": 24.0, "camp": 34.0, "fort": 46.0, "stronghold": 64.0}


class Places:
    """Cities, camps, landmarks, and viewpoints, each on the best spot that the rules leave."""

    def __init__(self, land, water):
        self.land, self.water = land, water
        self.list = []
        half = (FAR_SIZE - SIZE) // 2 // CELL
        self.cut = (slice(half, -half), slice(half, -half))
        cut = self.cut
        self.x, self.z, self.high = land.x[cut], land.z[cut], land.height[cut]
        gz, gx = np.gradient(self.high, CELL)
        self.slope = np.hypot(gx, gz)
        self.wet = water.near(self.x, self.z)
        self.shore = land.shore[cut]
        sea = self.high < SEA_LEVEL + 0.2
        outside = land.border[cut] < 18
        start = np.array([[int((HOME[1] + SIZE / 2) / CELL), int((HOME[0] + SIZE / 2) / CELL)]])
        self.walk = wk.flood_walk(self.high, (sea | outside).astype(np.uint8), start, float(CELL), STEEPEST_GROUND, 0.0) > 0
        dry = {"snow": land.snow[cut] > 0.5, "desert": land.desert[cut] > 0.5, "forest": land.forest[cut] > 0.5}
        dry["green"] = ~(dry["snow"] | dry["desert"] | dry["forest"]) & (self.shore > 60)
        dry["coast"] = (self.shore > 12) & (self.shore < 95) & (self.high < 14)
        dry["sea"] = (self.shore < -18) & (self.shore > -60) & (land.border[cut] > 60)
        self.ground = dry
        self.gap = np.full(self.x.shape, 1e9)
        self.rough, self.fields = {}, {}
        self._add("house", "Home", HOUSE[0], HOUSE[1], 22.0, 7.0)
        self._natural()
        self._cities()
        self._world_tree()
        self._camps()
        self._landmarks()
        self._sky()
        self.districts = Districts(self)

    def _add(self, kind, title, x, z, radius, tall, **more):
        self.list.append(dict(kind=kind, title=title, x=round(float(x), 1), z=round(float(z), 1), radius=radius, tall=tall, **more))
        away = np.hypot(self.x - x, self.z - z)
        self.gap = np.minimum(self.gap, np.maximum(away - radius * 0.5, 0.0))
        self.fields[kind] = np.minimum(self.fields.get(kind, 1e9), away - radius)

    def _roughness(self, radius):
        """How uneven the ground is: the standard deviation of the height around, in metres."""
        cells = max(int(radius * 2 / CELL), 2)
        if cells not in self.rough:
            mean = ndimage.uniform_filter(self.high, cells)
            self.rough[cells] = np.sqrt(np.maximum(ndimage.uniform_filter(self.high**2, cells) - mean**2, 0))
        return self.rough[cells]

    def _pick(self, allowed, cost):
        cost = np.where(allowed, cost, np.inf)
        at = np.unravel_index(np.argmin(cost), cost.shape)
        return at if np.isfinite(cost[at]) else None

    def _from(self, kinds):
        known = [self.fields[kind] for kind in kinds if kind in self.fields]
        return np.minimum.reduce(known) if known else np.full(self.x.shape, 1e9)

    def _natural(self):
        """What the land itself offers: falls, lakes, islands, and summits with a view."""
        for index, (x, z, _y, drop) in enumerate(self.water.falls):
            self._add("waterfall", "Waterfall", x, z, 12.0, float(drop), index=index)
        for index, (x, z, radius, _level) in enumerate(self.water.lakes[:-1]):
            self._add("lake", "Oasis" if self.ground["desert"][self._at(x, z)] else "Lake", x, z, radius, 0.0, index=index)
        for index, (x, z, radius, _level) in enumerate(self.water.frozen):
            self._add("ice", "Frozen Lake", x, z, radius, 0.0, index=index)
        for x, z, radius, high in ISLANDS[:5]:
            place = self._at(x, z)
            near = np.hypot(self.x - x, self.z - z) < radius * 1.6
            place = np.unravel_index(np.argmax(np.where(near, self.high, -99)), near.shape)
            if self.high[place] > SEA_LEVEL + 4:
                self._add("island", "Island", self.x[place], self.z[place], radius * 0.7, high)
        soft = ndimage.gaussian_filter(self.high, 1.0)
        reach = int(170 / CELL) * 2 + 1
        top = (soft == ndimage.maximum_filter(soft, reach)) & self.walk & (soft - ndimage.minimum_filter(soft, reach) > 26)
        for z, x in np.argwhere(top):
            if self._from(("viewpoint",))[z, x] > 260:
                self._add("viewpoint", "Lookout", self.x[z, x], self.z[z, x], 10.0, 6.0)

    def _at(self, x, z):
        return int(np.clip((z + SIZE / 2) / CELL, 0, SIZE // CELL - 1)), int(np.clip((x + SIZE / 2) / CELL, 0, SIZE // CELL - 1))

    def _cities(self):
        home = np.hypot(self.x - HOME[0], self.z - HOME[1])
        for name, ground, near, far in (("Sector 07", "green", 520, 1150), ("Fallen District", "desert", 900, 1500)):
            radius, tall = CITY_SIZES[name]
            allowed = self.walk & (self.wet > radius + 32) & (self.shore > radius + 60) & (self.land.border[self.cut] > radius + 170) & (home > near) & (home < far)
            allowed &= self._from(("city",)) > 1200
            fit = ndimage.uniform_filter(self.ground[ground].astype(float), 21)
            at = self._pick(allowed & (fit > 0.4), self._roughness(radius) - 9.0 * fit)
            self._add("city", name, self.x[at], self.z[at], radius, tall)

    def _world_tree(self):
        """One tree above all others, near enough to home to be the first thing one walks to."""
        home = np.hypot(self.x - HOME[0], self.z - HOME[1])
        allowed = self.walk & (home > 380) & (home < 760) & (self.wet > 62) & (self._from(("city",)) > 320) & (self.slope < 0.3) & ~self.ground["desert"] & ~self.ground["snow"]
        at = self._pick(allowed, self._roughness(55.0) - self.high / 12)
        self._add("world_tree", "World Tree", self.x[at], self.z[at], 48.0, 96.0)

    def _sky(self):
        """Floating islands: spread apart, never over a city or the house, and in sight of many paths."""
        for _ in range(SKY_ISLANDS):
            away = np.minimum(self._from(("sky_island",)), self._from(("world_tree", "city", "leader")) + 250)
            allowed = self.walk & (self.land.border[self.cut] > 330) & (self.shore > -200) & (self.high < 55)
            at = self._pick(allowed, -np.minimum(away, 1100) - 0.2 * self.wet)
            self.list.append(dict(kind="sky_island", title="Floating Isles", x=float(self.x[at]), z=float(self.z[at]), radius=60.0, tall=float(100 - self.high[at])))
            self.fields["sky_island"] = np.minimum(self.fields.get("sky_island", 1e9), np.hypot(self.x - self.x[at], self.z - self.z[at]))

    def _camps(self):
        count = round(self.walk.sum() * CELL * CELL / 1e6 / CAMP_AREA)
        home = np.hypot(self.x - HOME[0], self.z - HOME[1])
        turns = ["forest", "desert", "snow", "coast", "green"]
        for index in range(count):
            size = "stronghold" if index == 0 else ("fort", "camp", "outpost", "camp")[index % 4]
            radius = CAMPS[size]
            apart = np.minimum(self._from(("camp", "leader")), self._from(("city",)) + CAMP_GAP - 190)
            allowed = self.walk & (self.wet > radius + 22) & (self.land.border[self.cut] > radius + 60) & (self.slope < 0.42) & (home > (1300 if index == 0 else SAFE_HOME + 60)) & (apart > CAMP_GAP - radius)
            allowed &= self._from(("waterfall", "lake", "ice", "viewpoint", "world_tree")) > radius + 25
            allowed &= self._roughness(radius) < 4.5 + radius * 0.05
            if not allowed.any():
                break
            for turn in range(5):
                setting = "desert" if index == 0 else turns[(index + turn) % 5]
                fits = allowed & self.ground[setting] & ((self.shore > radius + 14) | (index == 0)) if setting != "coast" else allowed & (self.shore > radius + 8) & (self.shore < radius + 90)
                if fits.any():
                    break
            else:
                continue
            at = self._pick(fits, self._roughness(radius) - np.minimum(apart, 900) / 130 - np.minimum(self.gap, 300) / 90)
            self._add("leader" if index == 0 else "camp", "Sovra's Stronghold" if index == 0 else "Camp", self.x[at], self.z[at], radius, 20.0 if index == 0 else 12.0, size=size, setting=setting)

    def _landmarks(self):
        """Fills the emptiest spot again and again, each time with a kind that is rare and far away."""
        used = dict.fromkeys(LANDMARKS, 0)
        for _ in range(140):
            empty = np.where(self.walk, self.gap, 0.0)
            worst = np.unravel_index(np.argmax(empty), empty.shape)
            if empty[worst] < FARTHEST * 0.86:
                break
            near = np.hypot(self.x - self.x[worst], self.z - self.z[worst])
            best = None
            for kind, (title, grounds, radius, tall) in LANDMARKS.items():
                if used[kind] >= RARE.get(kind, COMMON):
                    continue
                room = np.minimum.reduce([self._from(("camp", "leader", "city", "house", "world_tree")) - radius - 40, self._from(("lake", "ice", "waterfall")) - radius - 8])
                fits = np.zeros(self.walk.shape, bool)
                for ground in grounds.split():
                    fits |= self.ground[ground]
                on_land = self.walk & (self.wet > radius + 10) & (self.slope < 0.45) if kind != "sea_gate" else np.ones(self.walk.shape, bool)
                fits &= on_land & (near < 130) & (room > 0) & (self.land.border[self.cut] > radius + 24)
                if not fits.any():
                    continue
                cost = self._roughness(radius) * 1.3 + near / 45
                at = self._pick(fits, cost)
                far = self._from((kind,))[at]
                value = cost[at] + used[kind] * 2.2 + (30 if far < 900 else 0) - tall * 0.03
                if best is None or value < best[0]:
                    best = (value, kind, at, title, radius, tall)
            if best is None:
                self.gap[near < 40] = 0  # Nothing fits here: too steep or too close to the edge.
                self.unfilled = getattr(self, "unfilled", 0) + 1
                continue
            _, kind, at, title, radius, tall = best
            used[kind] += 1
            self._add(kind, title, self.x[at], self.z[at], float(radius), float(tall))


DISTRICT_GAP = 560.0  # From one district's middle to the next: two minutes at a walk.
# Climate -> looks: name, colour of the crowns or the ground. Neighbours never share a look.
LOOKS = {
    "forest": [("Cedar", (58, 122, 78)), ("Blossom", (244, 166, 200)), ("Maple", (226, 98, 58)), ("Glowcap", (70, 150, 160)), ("Bamboo", (150, 196, 88))],
    "green": [("Skybell", (120, 150, 236)), ("Goldgrass", (238, 206, 92)), ("Blossom", (244, 176, 206)), ("Windgrass", (140, 206, 104)), ("Lavender", (180, 140, 222))],
    "desert": [("Red Rock", (222, 126, 82)), ("Gold Dune", (240, 200, 122)), ("Rose Sand", (236, 170, 150)), ("Crystal", (176, 176, 214))],
    "snow": [("White Birch", (238, 244, 252)), ("Blue Ice", (178, 214, 246)), ("Starfrost", (214, 206, 246))],
}


class Districts:
    """Named parts of the land. Each has a look of its own, so that one always knows where one is."""

    def __init__(self, places):
        x, z = warped(places.x, places.z, 210.0, 75.0, SEED + 41)
        land = places.high > SEA_LEVEL + 0.2
        away = np.full(x.shape, 1e9)
        spots = [HOME]
        while True:
            away = np.minimum(away, np.hypot(places.x - spots[-1][0], places.z - spots[-1][1]))
            free = np.where(places.walk & (places.land.border[places.cut] > 110), away, 0)
            if free.max() < DISTRICT_GAP:
                break
            # The nearest spot that is far enough packs them evenly.
            at = np.unravel_index(np.argmin(np.where(free >= DISTRICT_GAP, free, np.inf)), free.shape)
            spots.append((float(places.x[at]), float(places.z[at])))
        spots = np.array(spots)
        self.of = np.argmin([np.hypot(x - sx, z - sz) for sx, sz in spots], axis=0)
        self.spots, self.looks = spots, []
        kinds = np.select([places.ground["snow"], places.ground["desert"], places.ground["forest"]], [3, 2, 0], 1)
        order = ["forest", "green", "desert", "snow"]
        apart = np.hypot(spots[:, None, 0] - spots[None, :, 0], spots[:, None, 1] - spots[None, :, 1])
        picture = np.zeros((*x.shape, 3))
        for index in range(len(spots)):
            here = (self.of == index) & land
            looks = {}
            for kind, name in enumerate(order):
                # In each climate the look that is farthest away and least used.
                best = max(range(len(LOOKS[name])), key=lambda k: min([min(apart[index, j], 1500) for j in range(index) if self.looks[j][name] == LOOKS[name][k][0]], default=1800) - 160 * sum(l[name] == LOOKS[name][k][0] for l in self.looks))
                looks[name] = LOOKS[name][best][0]
                picture[here & (kinds == kind)] = LOOKS[name][best][1]
            looks["main"] = order[int(np.argmax(np.bincount(kinds[here], minlength=4)))] if here.any() else "green"
            self.looks.append(looks)
        self.picture = picture
        self.shares = {name: {} for name in order}
        for index, looks in enumerate(self.looks):
            for kind, name in enumerate(order):
                self.shares[name][looks[name]] = self.shares[name].get(looks[name], 0) + ((self.of == index) & land & (kinds == kind)).sum() * CELL * CELL / 1e4


def distances(places, x, z):
    away = np.full(x.shape, 1e9)
    for place in places:
        away = np.minimum(away, np.maximum(np.hypot(x - place["x"], z - place["z"]) - place["radius"] * 0.5, 0))
    return away


def sight(high, cell, size, walk, places, step=6):
    """How many places a walker sees from each sampled spot."""
    spots = np.argwhere(walk)[:: step * step]
    marks = []
    for place in places:
        if place["tall"] < 4:
            continue
        column, row = (place["x"] + size / 2) / cell, (place["z"] + size / 2) / cell
        ground = high[int(np.clip(row, 0, high.shape[0] - 1)), int(np.clip(column, 0, high.shape[1] - 1))]
        marks.append((column, row, ground + place["tall"], min(place["tall"] / SEEN_ANGLE, HAZE_END) / cell))
    seen = wk.count_seen(high.astype(np.float64), float(cell), spots[:, ::-1].astype(np.float64) + 0.5, np.array(marks, np.float64), 1.6)
    return spots, seen.sum(axis=1)


def report(title, high, cell, size, walk, kinds, places):
    """The numbers by which two worlds are compared. Kinds: 0 meadow, 1 snow, 2 desert, 3 forest, 4 steppe."""
    line = np.arange(high.shape[0]) * cell - size / 2
    x, z = np.meshgrid(line, line)
    area = cell * cell / 1e6
    print("==", title)
    print("walkable km2 %.2f, places %d, one for every %.2f km2" % (walk.sum() * area, len(places), walk.sum() * area / len(places)))
    away = distances(places, x, z)[walk]
    print("to the nearest place: mean %.0f m, median %.0f, 95 %% within %.0f, farthest %.0f; within 180 m %.0f %%" % (away.mean(), np.median(away), np.percentile(away, 95), away.max(), 100 * (away < 180).mean()))
    points = np.array([(p["x"], p["z"]) for p in places])
    gaps = np.sort(np.hypot(points[:, None, 0] - points[None, :, 0], points[:, None, 1] - points[None, :, 1]), axis=1)[:, 1]
    print("place to next place: mean %.0f m = %.0f s walking, %.0f s sprinting" % (gaps.mean(), gaps.mean() / WALK_SPEED, gaps.mean() / SPRINT_SPEED))
    _, seen = sight(high, cell, size, walk, places)
    print("places in sight: mean %.1f; none from %.1f %%, at least two from %.0f %%" % (seen.mean(), 100 * (seen == 0).mean(), 100 * (seen >= 2).mean()))
    for kind, name in enumerate(("meadow", "snow", "desert", "forest", "steppe")):
        share = (kinds == kind) & walk
        labels, _ = ndimage.label(ndimage.binary_opening((kinds == kind) & (high > SEA_LEVEL), iterations=max(int(12 / cell), 1)))
        sizes = np.sort(np.bincount(labels[walk].ravel(), minlength=2)[1:])[::-1] * area * 100
        print("  %-7s %4.1f %%  patches over 2 ha: %d, largest %.0f ha" % (name, 100 * share.sum() / walk.sum(), (sizes > 2).sum(), sizes[0]))
    block = int(512 / cell)
    mixes = []
    for row in range(0, high.shape[0], block):
        for column in range(0, high.shape[1], block):
            here = kinds[row:row + block, column:column + block]
            land_here = high[row:row + block, column:column + block] > SEA_LEVEL
            if land_here.mean() > 0.5:
                mixes.append(sum((((here % 4) == k) & land_here).sum() > 0.05 * land_here.sum() for k in range(4)) + (land_here.mean() < 0.95))
    print("kinds of land in each half-kilometre square: mean %.2f, least %d" % (np.mean(mixes), min(mixes)))
    # How well the kinds are mixed, with the dry grass counted as meadow: from how many spots several of them lie within two minutes at a walk.
    reach = WALK_SPEED * 120
    dry_land = high > SEA_LEVEL
    away_from = [ndimage.distance_transform_edt(~((ndimage.uniform_filter((((kinds % 4) == k) & dry_land).astype(np.float32), int(48 / cell))) > 0.7)) * cell for k in range(4)]
    within = sum((a[walk] < reach).astype(int) for a in away_from)
    print("kinds of land within two minutes at a walk (%.0f m): mean %.2f; at least three from %.0f %%, all four from %.0f %%" % (reach, within.mean(), 100 * (within >= 3).mean(), 100 * (within == 4).mean()))
    print("mean way to snow %.0f m, desert %.0f, forest %.0f; farthest %s" % (away_from[1][walk].mean(), away_from[2][walk].mean(), away_from[3][walk].mean(), [int(a[walk].max()) for a in away_from]))
    # The widest open circle without any place.
    empty = np.where(walk, distances(places, x, z), 0)
    print("largest empty circle: radius %.0f m" % empty.max())


# --- Pictures -------------------------------------------------------------------

COLOURS = {"meadow": (146, 186, 96), "steppe": (190, 184, 110), "forest": (70, 120, 66), "snow": (240, 246, 252), "desert": (226, 184, 120), "rock": (138, 134, 132)}


def paint(land):
    dry = smooth(STEPPE_BELOW + 60, STEPPE_BELOW - 60, land.rain)[..., None]
    c = {k: np.array(v, np.float64) for k, v in COLOURS.items()}
    out = c["meadow"] * (1 - dry) + c["steppe"] * dry
    for share, name in ((land.forest, "forest"), (land.desert, "desert"), (land.snow, "snow")):
        out = out * (1 - share[..., None]) + c[name] * share[..., None]
    gz, gx = np.gradient(land.height, CELL)
    steep = smooth(0.62, 0.86, np.hypot(gx, gz))[..., None] * 0.75
    out = out * (1 - steep) + c["rock"] * steep
    light = np.clip((1 + 1.5 * (gx * 0.6 + gz * 0.6)) / np.sqrt(1 + gx * gx + gz * gz) * 1.0, 0.45, 1.35)[..., None]
    out *= light
    depth = SEA_LEVEL - land.height
    sea = smooth(-0.2, 0.2, depth)[..., None]
    blue = np.array((120, 200, 214)) * (1 - smooth(0, 16, depth))[..., None] + np.array((52, 118, 172)) * smooth(0, 16, depth)[..., None]
    return np.clip(out * (1 - sea) + blue * sea, 0, 255).astype(np.uint8)


def on_sheet(x, z):
    return (x + SIZE / 2) / 2, (z + SIZE / 2) / 2


def draw_water(sheet, water):
    pen = ImageDraw.Draw(sheet)
    for river in water.rivers:
        pen.line([on_sheet(p[0], p[2]) for p in river], (74, 160, 206), 6, "curve")
    for lakes, colour in ((water.lakes, (74, 160, 206)), (water.frozen, (196, 226, 240))):
        for x, z, radius, _level in lakes:
            cx, cz = on_sheet(x, z)
            r = radius / 2
            pen.ellipse((cx - r, cz - r, cx + r, cz + r), colour, (40, 100, 150))
    for x, z, _y, drop in water.falls:
        cx, cz = on_sheet(x, z)
        r = 3 + drop / 5
        pen.ellipse((cx - r, cz - r, cx + r, cz + r), (255, 255, 255), (20, 80, 140), 2)


MARKS = {"city": ((208, 60, 60), 11), "camp": ((150, 30, 40), 8), "leader": ((120, 10, 60), 12), "house": ((250, 90, 160), 10), "world_tree": ((40, 200, 90), 14), "sky_island": ((150, 220, 255), 12), "viewpoint": ((90, 70, 160), 6)}


def draw_places(sheet, places, border):
    pen = ImageDraw.Draw(sheet)
    font = ImageFont.truetype("arial.ttf", 17)
    outline = [on_sheet(*p) for p in border]
    pen.line(outline + outline[:1], (230, 40, 40), 3)
    for place in places:
        if place["kind"] in ("lake", "ice", "waterfall"):
            continue
        cx, cz = on_sheet(place["x"], place["z"])
        colour, r = MARKS.get(place["kind"], ((255, 214, 64), 6))
        if place["kind"] in ("city", "camp", "leader"):
            wide = place["radius"] / 2
            pen.ellipse((cx - wide, cz - wide, cx + wide, cz + wide), None, colour, 3)
        pen.ellipse((cx - r, cz - r, cx + r, cz + r), colour, (20, 20, 20))
        name = place["title"] if place["kind"] not in ("viewpoint",) else ""
        if place["kind"] == "camp":
            name = place["size"]
        pen.text((cx + r + 2, cz - 9), name, (15, 15, 20), font, stroke_width=2, stroke_fill=(255, 255, 255))


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / ".asset_cache"
    land = Land()
    water = Water(land)
    places = Places(land, water)
    cut = places.cut
    picture = paint(land)
    Image.fromarray(picture).save(out / "far.png")
    sheet = Image.fromarray(picture[cut]).resize((2048, 2048), Image.LANCZOS)
    draw_water(sheet, water)
    sheet.save(out / "land.png")
    looks = places.districts
    ground = picture[cut].astype(np.float64)
    light = (ground.mean(axis=2) / np.maximum(ndimage.gaussian_filter(ground.mean(axis=2), 14), 1))[..., None]
    steep = smooth(0.75, 1.0, places.slope)[..., None]
    tinted = np.where((looks.picture.sum(axis=2) > 0)[..., None], looks.picture * np.clip(light, 0.55, 1.25) * (1 - 0.75 * steep) + 112 * np.clip(light, 0.6, 1.2) * 0.75 * steep, ground)
    tinted = np.where((land.border[cut] < 0)[..., None], ground, tinted)
    looks_sheet = Image.fromarray(np.clip(tinted, 0, 255).astype(np.uint8)).resize((2048, 2048), Image.LANCZOS)
    draw_water(looks_sheet, water)
    looks_sheet.save(out / "looks.png")
    draw_places(looks_sheet, places.list, BORDER)
    looks_sheet.save(out / "plan.png")
    print("districts", len(looks.spots), "looks in ha", {k: {n: int(v) for n, v in w.items()} for k, w in looks.shares.items()})
    print("rivers %d, km %.1f; lakes %d, frozen %d; falls %s" % (len(water.rivers), sum(np.hypot(*np.diff(np.array(r)[:, [0, 2]], axis=0).T).sum() for r in water.rivers) / 1000, len(water.lakes), len(water.frozen), " ".join("%.0f" % f[3] for f in water.falls)))
    kinds = np.select([land.snow > 0.5, land.desert > 0.5, land.forest > 0.5, land.rain < STEPPE_BELOW], [1, 2, 3, 4], 0)[cut]
    report("planned", places.high, CELL, SIZE, places.walk, kinds, places.list)
    counts = {}
    for place in places.list:
        counts[place["kind"]] = counts.get(place["kind"], 0) + 1
    print(counts, "unfilled", getattr(places, "unfilled", 0))
    for place in places.list:
        if place["kind"] in ("city", "leader", "camp"):
            print(" ", place)


if __name__ == "__main__":
    main()
