"""Shapes the planned world (tools/plan_world.py) at one metre and writes what the generator needs.

Run: python tools/shape_land.py [folder for pictures]
Writes heights and grids to .asset_cache/world/ and the plan of water and places to
resources/world/land_plan.json. The styles of gullies, ledges, dunes, lakes, and river beds are those
of the first world. Needs numpy, scipy, numba, and Pillow."""

import json
import sys
from pathlib import Path

import numpy as np
from numba import njit, prange
from PIL import Image
from scipy import ndimage

import plan_world as pw
import world_kernels as wk

ROOT = pw.ROOT
CACHE = ROOT / ".asset_cache" / "world"
PLAN = ROOT / "resources" / "world" / "land_plan.json"
SIZE, SEA_LEVEL, SEED = pw.SIZE, pw.SEA_LEVEL, pw.SEED
smooth = pw.smooth

MEADOW, MEADOW_BLEND = 256, 110.0
WATERFALL_DROP, WATERFALL_REACH = 4.0, 2.0
RIVER_HALF, POOL_EXTRA, RIVER_DEPTH, BANK_HEIGHT, VALLEY = 6.0, 6.0, 2.2, 1.2, 45.0
RIVER_SPREAD = 2.6  # Away from falls the water may reach this much further. LandscapeBuilder has the same number.
STRATA = 13.0
CRATER = (-24.0, -22.0, 12.5, 4.2)  # From the middle of the Fallen District: x, z, radius, depth.
# The last ground a walker can stand on ends below this cliff, 70 degrees steep.
# The border's cliff: lowest and highest face, and the width it takes with its ledge.
CLIFF_LOW, CLIFF_HIGH, CLIFF_WIDTH = 38.0, 88.0, 34.0
# Buttresses step forward and gullies cut back by this many metres.
CLIFF_RELIEF = 26.0
FAR_CELL = 16  # Metres between the points of the land beyond the main terrain.
FAR_FADE = 420.0  # Over this distance that land takes over the height of the main terrain's edge.
STEPS = 128.0  # Heights are kept to 1/128 m, which packs well and is finer than a footstep shows.


def smooth_course(points):
    """The same curve that LandscapeBuilder draws through the points of a river."""
    p = np.asarray(points, np.float64)
    out = [p[0]]
    for i in range(1, len(p)):
        a, b = p[i - 1], p[i]
        if a[1] - b[1] < WATERFALL_DROP:
            before, after = p[max(i - 2, 0)], p[min(i + 1, len(p) - 1)]
            before = a if before[1] - a[1] >= WATERFALL_DROP else before
            after = b if b[1] - after[1] >= WATERFALL_DROP else after
            for step in range(1, 6):
                t = step / 6
                q = 0.5 * (2 * a + (b - before) * t + (2 * before - 5 * a + 4 * b - after) * t * t + (3 * a - before - 3 * b + after) * t**3)
                q[1] = a[1] + (b[1] - a[1]) * t
                out.append(q)
        out.append(b)
    return np.array(out)


CITY_GROUND = {"Sector 07": 165.0, "Fallen District": 112.0}  # Radius of the level ground under a city.


class Shape:
    def __init__(self, land, water, places):
        self.land, self.water, self.places = land, water, places
        line = np.arange(SIZE, dtype=np.float32) - SIZE / 2
        self.x, self.z = np.meshgrid(line, line)
        self.height = self.fine(land.height, 3)
        self.snow = np.clip(self.fine(land.snow, 1), 0, 1)
        self.desert = np.clip(self.fine(land.desert, 1), 0, 1)
        self.forest = np.clip(self.fine(land.forest, 1), 0, 1)
        self.border = self.fine(land.border, 1)
        self.shore = self.fine(land.shore, 1)
        self.level = np.full(self.height.shape, SEA_LEVEL, np.float32)
        self._detail()
        self._pads()
        self._meadow(MEADOW_BLEND)
        self._lakes()
        self._rivers()
        self._open_lakes()
        self._mouths()
        self._meadow(10.0)
        self._cliffs()
        self.height = np.round(self.height * STEPS) / STEPS

    def fine(self, field, order):
        """A field of the coarse grid at every metre of the terrain."""
        margin = 8
        half = (pw.FAR_SIZE - SIZE) // 2 // pw.CELL
        cut = field[half - margin:-half + margin, half - margin:-half + margin].astype(np.float32)
        at = (np.arange(SIZE, dtype=np.float32) / pw.CELL + margin).astype(np.float32)
        if order == 3:
            cut = ndimage.spline_filter(cut, 3, output=np.float32)
        out = np.empty((SIZE, SIZE), np.float32)
        for first in range(0, SIZE, 512):
            rows = np.broadcast_to(at[first:first + 512, None], (512, SIZE))
            columns = np.broadcast_to(at[None, :], (512, SIZE))
            out[first:first + 512] = ndimage.map_coordinates(cut, [rows, columns], order=order, prefilter=False, output=np.float32)
        return out

    def _slope(self, step=2):
        gz, gx = np.gradient(ndimage.uniform_filter(self.height, 3) if step > 1 else self.height)
        return np.hypot(gx, gz).astype(np.float32)

    def _detail(self):
        x, z = self.x, self.z
        inland = smooth(6, 60, self.shore).astype(np.float32)
        self.height += (1.5 * wk.fbm(x, z, 74.0, 3, SEED + 51) + 0.35 * wk.fbm(x, z, 17.0, 2, SEED + 52)) * inland
        wander = wk.fbm(x, z, 170.0, 2, SEED + 53)
        # Dunes: a gentle rise, and a slip face on the lee side. Only where the sand lies low and open.
        wind = (x * pw.WIND[0] + z * pw.WIND[1] + wander * 34.0) / 74.0
        phase = wind - np.floor(wind)
        profile = np.where(phase < 0.72, smooth(0, 0.72, phase), smooth(1.0, 0.72, phase))
        open_sand = self.desert * smooth(0.36, 0.16, self._slope()) * smooth(-0.35, 0.35, wk.fbm(x, z, 260.0, 2, SEED + 54)) * smooth(40, 140, self.shore)
        self.height += (7.5 * profile * open_sand).astype(np.float32)
        slope = self._slope()
        gully = np.abs(wk.fbm(x, z, 38.0, 3, SEED + 55)) * 6.0 + np.abs(wk.fbm(x, z, 15.0, 2, SEED + 56)) * 2.6
        self.height -= (gully * smooth(0.42, 0.85, slope)).astype(np.float32)
        dip = wk.fbm(x, z, 210.0, 2, SEED + 57) * 9.0
        high = self.height + dip
        step = high / STRATA
        ledge = (np.floor(step) + smooth(0.25, 1.0, step - np.floor(step))) * STRATA - dip
        share = self.desert * smooth(12, 18, self.height) * smooth(0.10, 0.30, slope)
        self.height += ((ledge - self.height) * share).astype(np.float32)
        soft = ndimage.gaussian_filter(self.height, 1.1)
        self.height += (soft - self.height) * np.minimum(self.desert + 0.35, 1.0)

    def _window(self, x, z, reach):
        half = SIZE // 2
        r0, r1 = max(int(z + half - reach), 0), min(int(z + half + reach) + 2, SIZE)
        c0, c1 = max(int(x + half - reach), 0), min(int(x + half + reach) + 2, SIZE)
        return slice(r0, r1), slice(c0, c1)

    def _pads(self):
        """Level ground where something is built. Its height is the median of the ground it replaces."""
        soft = ndimage.gaussian_filter(self.height, 3)
        for place in self.places.list:
            if place["kind"] in ("waterfall", "lake", "ice", "island", "sea_gate", "sky_island", "house"):
                continue
            radius = place["radius"]
            blend = 70.0 if place["kind"] == "city" else 14.0 + radius * 0.6
            at = self._window(place["x"], place["z"], radius + blend + 4)
            away = np.hypot(self.x[at] - place["x"], self.z[at] - place["z"])
            ground = float(np.median(soft[at][away < radius]))
            if place["kind"] == "viewpoint":
                ground = float(np.percentile(soft[at][away < radius], 85))
            ground = max(ground, SEA_LEVEL + 2.2)
            place["ground"] = round(ground * STEPS) / STEPS
            # Camps and landmarks keep a little of the lie of the land; cities are level.
            kept = 0.0 if place["kind"] in ("city", "camp", "leader", "lighthouse", "windmill") else 0.12
            level = ground + (soft[at] - ground) * kept
            if place["title"] in CITY_GROUND:
                # The outer streets need more level ground than the plan looked for.
                radius = place["radius"] = CITY_GROUND[place["title"]]
                at = self._window(place["x"], place["z"], radius + blend + 4)
                away = np.hypot(self.x[at] - place["x"], self.z[at] - place["z"])
                level = ground
            share = smooth(radius, radius + blend, away)
            self.height[at] = level * (1 - share) + self.height[at] * share
            if place["title"] == "Fallen District":
                out = np.hypot(self.x[at] - place["x"] - CRATER[0], self.z[at] - place["z"] - CRATER[1]) / CRATER[2]
                self.height[at] += np.where(out < 1.6, -CRATER[3] * (1 - smooth(0, 0.95, out)) + 0.7 * np.exp(-(((out - 1.08) / 0.2) ** 2)), 0)

    def _cliffs(self):
        """The rim that ends the walkable land wherever the border runs over land."""
        ribs = 1.0 - np.abs(wk.fbm(self.x, self.z, 115.0, 3, SEED + 58)) * 2.4  # Sharp ribs, round gullies.
        beyond = -(self.border + 5.0 * wk.fbm(self.x, self.z, 46.0, 2, SEED + 60)) - CLIFF_RELIEF * (0.55 - ribs * 0.5)
        tall = CLIFF_LOW + (CLIFF_HIGH - CLIFF_LOW) * smooth(-0.5, 0.55, wk.fbm(self.x, self.z, 420.0, 3, SEED + 61))
        # Two faces with a ledge between them that lies higher in one place and lower in the next.
        split = 0.5 + 0.22 * wk.fbm(self.x, self.z, 150.0, 2, SEED + 62)
        faces = split * smooth(0, 9, beyond) + (1 - split) * smooth(15 + 8 * split, CLIFF_WIDTH, beyond)
        crest = 9.0 * np.abs(wk.fbm(self.x, self.z, 34.0, 3, SEED + 63)) * smooth(20, 60, beyond)
        self.height += ((tall * faces + crest) * smooth(-70, -35, self.shore)).astype(np.float32)

    def _lake_field(self, x, z, radius, at):
        """How far each place lies from the middle of a lake, as if the lake were round: `radius`
        is its shore. Bays and points come from noise that grows with the lake. The second field
        says how far the shelf of shallow water reaches, from 0 for a steep side to 1."""
        away = np.hypot(self.x[at] - x, self.z[at] - z)
        bend = wk.fbm(self.x[at], self.z[at], radius * 1.5, 3, SEED + 59) * 0.42 + wk.fbm(self.x[at], self.z[at], 13.0, 2, SEED + 64) * 0.05
        # Every lake is longer one way than the other.
        longer = (x * 0.37 + z * 0.61) % np.pi
        bend = bend + 0.2 * np.cos(2 * (np.arctan2(self.z[at] - z, self.x[at] - x) - longer))
        # The middle stays where it is, and the outline inside the disc of water.
        bend = np.clip(bend, -0.3, 0.5) * smooth(0.1, 0.7, away / radius)
        shelf = smooth(-0.3, 0.35, wk.fbm(self.x[at], self.z[at], radius * 1.1, 2, SEED + 65))
        return away * (1 + bend), shelf

    def _bowl(self, radius, near, shelf):
        """Depth of a lake: a shallow shelf, and then the slope into the deep."""
        deep = min(9.0, 1.5 + radius * 0.13)
        inner = radius * (0.95 - 0.35 * shelf)
        return 0.8 * smooth(radius, radius * 0.8, near) + (deep - 0.8) * np.clip(1 - near / inner, 0, 1) ** 1.15

    def _lakes(self):
        for lake in self.water.lakes + self.water.frozen:
            x, z, radius, level = lake
            at = self._window(x, z, radius * 2 + 240)
            away = np.hypot(self.x[at] - x, self.z[at] - z)
            past = np.maximum(away - radius * pw.LAKE_REACH, 0)
            near, shelf = self._lake_field(x, z, radius, at)
            high = self.height[at]
            share = smooth(radius, radius * 1.9, near)
            high = (level - 0.3) * (1 - share) + high * share
            high = np.maximum(high, level - 0.3 + 2.8 * smooth(radius, radius * 1.3, near) - past * 1.1)
            high -= self._bowl(radius, near, shelf)
            self.height[at] = high
            disc = away < radius * pw.LAKE_REACH
            self.level[at] = np.where(disc, np.maximum(self.level[at], level), self.level[at])

    def _open_lakes(self):
        """Digs the lakes out again, where rivers have carried their banks into them."""
        for x, z, radius, level in self.water.lakes:
            at = self._window(x, z, radius * 1.5)
            near, shelf = self._lake_field(x, z, radius, at)
            bowl = level - 0.3 - self._bowl(radius, near, shelf)
            self.height[at] = np.where(near < radius * 0.96, np.minimum(self.height[at], bowl), self.height[at])
            for course, _ in self.courses:
                for end in (course[0], course[-1]):
                    if np.hypot(end[0] - x, end[2] - z) > radius * 1.05:
                        continue
                    # The river keeps an open way to the middle, whatever the shelf does.
                    line = np.array([[end[0], 0, end[2]], [x, 0, z]], np.float64)
                    gap, _ = wk.nearest_on_course(self.x[at].astype(np.float64), self.z[at].astype(np.float64), line, np.zeros(2), 12.0)
                    self.height[at] = np.where(gap < 11, np.minimum(self.height[at], level - 1.7 + np.maximum(gap - 4, 0) ** 2 * 0.05), self.height[at])

    def _mouths(self):
        """Opens the rivers into the sea: a channel that widens and runs on until the water is deep."""
        slope_z, slope_x = np.gradient(ndimage.gaussian_filter(self.shore[::4, ::4], 5))
        for course, starts in self.courses:
            if course[-1, 1] > SEA_LEVEL + 0.5:
                continue
            place = np.array([np.interp(starts[-1] - 14.0, starts, course[:, k]) for k in (0, 2)])
            ahead = course[-1][[0, 2]] - place
            ahead /= np.hypot(*ahead)
            line = [place]
            for step in range(70):
                r, c = (np.clip(place[::-1] + SIZE / 2, 0, SIZE - 1) / 4).astype(int)
                down = -np.array([slope_x[r, c], slope_z[r, c]])
                ahead = ahead + 0.12 * down / max(np.hypot(*down), 1e-6)
                ahead /= np.hypot(*ahead)
                place = place + ahead * 4.0
                line.append(place)
                if step > 6 and self.height[int(np.clip(place[1] + SIZE / 2, 0, SIZE - 1)), int(np.clip(place[0] + SIZE / 2, 0, SIZE - 1))] < SEA_LEVEL - 2.4:
                    break
            line = np.array(line)
            low, top = line.min(0) - 45, line.max(0) + 45
            half = SIZE // 2
            at = (slice(max(int(low[1]) + half, 0), int(top[1]) + half), slice(max(int(low[0]) + half, 0), int(top[0]) + half))
            along = np.arange(len(line)) * 4.0
            gap, here = wk.nearest_on_course(self.x[at].astype(np.float64), self.z[at].astype(np.float64), np.column_stack([line[:, 0], np.zeros(len(line)), line[:, 1]]), along, 44.0)
            wide = 5.5 + 11.0 * smooth(0, 90, here) + 2.5 * wk.fbm(self.x[at], self.z[at], 22.0, 2, SEED + 66)
            bed = SEA_LEVEL - 0.1 - 2.2 * np.clip(1 - (gap / wide) ** 2, 0, 1) ** 0.8 + np.maximum(gap - wide, 0) * 0.13
            self.height[at] = np.where(gap < wide + 24, np.minimum(self.height[at], bed), self.height[at])

    def _rivers(self):
        wobble = wk.fbm(self.x, self.z, 10.0, 2, SEED + 60)
        self.courses, self.falls = [], []
        for points in self.water.rivers:
            course = smooth_course(points)
            starts = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(course[:, [0, 2]], axis=0).T))])
            falls = np.flatnonzero(course[:-1, 1] - course[1:, 1] >= WATERFALL_DROP) + 1
            in_lake = any(np.hypot(l[0] - course[0, 0], l[1] - course[0, 2]) < l[2] for l in self.water.lakes)
            self.courses.append((course, starts))
            reach = 150.0
            low, high = course.min(0), course.max(0)
            half = SIZE // 2
            at = (slice(max(int(low[2] + half - reach), 0), min(int(high[2] + half + reach) + 1, SIZE)),
                  slice(max(int(low[0] + half - reach), 0), min(int(high[0] + half + reach) + 1, SIZE)))
            away, along = wk.nearest_on_course(self.x[at].astype(np.float64), self.z[at].astype(np.float64), course, starts, reach)
            ground = self.height[at].copy()
            level_here = self.level[at].copy()
            side = self._side(course, starts, at, along)
            width = wk.fbm(self.x[at], self.z[at], 70.0, 2, SEED + 67) * 1.5
            carve(ground, level_here, away, along, wobble[at], side, width, course[:, 1].copy(), starts, starts[falls], 0.4 if in_lake else 1.0, starts[-6], starts[5] if in_lake else -1000.0)
            self.height[at], self.level[at] = ground, level_here
            for fall in falls:
                top, foot = course[fall - 1], course[fall]
                ahead = (foot - top)[[0, 2]]
                ahead /= np.hypot(*ahead)
                self.falls.append((foot[0] + ahead[0] * WATERFALL_REACH, foot[1], foot[2] + ahead[1] * WATERFALL_REACH, top[1] - foot[1], ahead[0], ahead[1]))
        for x, y, z, drop, ax, az in self.falls:
            at = self._window(x, z, 30)
            fx, fz = self.x[at] - x, self.z[at] - z
            away = np.hypot((fx * ax + fz * az - 2) / 6, (fx * az - fz * ax) / 11) + wobble[at] * 0.1
            basin = np.where(away < 1, y - 0.1 - RIVER_DEPTH * (1 - away * away), y - 0.1 + (away - 1) * max(drop * 3, 20))
            self.height[at] = np.minimum(self.height[at], basin)

    def _side(self, course, starts, at, along):
        """1 on the inner side of a sharp bend, -1 on its outer side, 0 where the river runs straight."""
        steps = np.arange(0, starts[-1] + 3, 3.0)
        line = np.column_stack([np.interp(steps, starts, course[:, k]) for k in (0, 2)])
        way = ndimage.gaussian_filter1d(np.gradient(line, axis=0), 2.5, axis=0)
        turn = ndimage.gaussian_filter1d(np.gradient(np.unwrap(np.arctan2(way[:, 1], way[:, 0]))), 3.0) / 3.0
        index = np.clip((along / 3.0).astype(int), 0, len(steps) - 1)
        across = way[index, 0] * (self.z[at] - line[index, 1]) - way[index, 1] * (self.x[at] - line[index, 0])
        return np.sign(across) * np.clip(turn[index] * 45.0, -1, 1)

    def _meadow(self, blend):
        """The start meadow stays as it was, to the last vertex."""
        meadow = np.fromfile(CACHE / "meadow.f32", np.float32).reshape(MEADOW, MEADOW)
        half = SIZE // 2
        reach = int(blend) + 2
        at = (slice(half - reach, half + MEADOW + reach), slice(half - reach, half + MEADOW + reach))
        columns = np.clip(self.x[at], 0, MEADOW - 1).astype(int)
        rows = np.clip(self.z[at], 0, MEADOW - 1).astype(int)
        outside = np.hypot(np.maximum(np.maximum(-self.x[at], self.x[at] - MEADOW + 1), 0), np.maximum(np.maximum(-self.z[at], self.z[at] - MEADOW + 1), 0))
        share = smooth(0, blend, outside)
        self.height[at] = meadow[rows, columns] * (1 - share) + self.height[at] * share
        self.kept = (slice(half, half + MEADOW), slice(half, half + MEADOW))
        self.meadow = meadow


@njit(cache=True)
def level_at(levels, starts, along):
    last = starts.size - 1
    along = min(max(along, 0.0), starts[last])
    index = min(max(np.searchsorted(starts, along), 1), last)
    t = (along - starts[index - 1]) / max(starts[index] - starts[index - 1], 1e-6)
    return levels[index - 1] + (levels[index] - levels[index - 1]) * t


@njit(cache=True)
def step_up(low, high, value):
    t = min(max((value - low) / (high - low), 0.0), 1.0)
    return t * t * (3 - 2 * t)


@njit(parallel=True, cache=True)
def carve(ground, water, away, along, wobble, side, width, levels, starts, falls, spring, mouth, outlet):
    """Lays a river's bed, banks, and valley into the ground. The valley sides lean back in a gorge."""
    for row in prange(ground.shape[0]):
        for column in range(ground.shape[1]):
            gap, here = away[row, column], along[row, column]
            if gap > 130.0:
                continue
            extra = spring * np.exp(-((here / 14.0) ** 2))
            free = 1.0
            for start in falls:
                past = here - start
                free = min(free, step_up(12.0, 32.0, abs(past)))
                if past > -1.0:
                    extra = max(extra, np.exp(-((max(abs(past - 4.0) - 4.0, 0.0) / 8.0) ** 2)))
            half = RIVER_HALF + POOL_EXTRA * extra + RIVER_SPREAD * free
            # Wide and shallow inside a bend, steep and deep outside.
            inner = side[row, column] * free
            high = ground[row, column]
            limit = level_at(levels, starts, here) + BANK_HEIGHT + max(gap - 14.0, 0.0) * 0.55
            low = limit - max(gap - 14.0, 0.0) * 1.0 - 1.0
            fade = min(step_up(0.0, 30.0, here - max(outlet, 0.0)), step_up(0.0, 30.0, mouth - here))
            if high > limit:
                kept = 0.12 + 0.88 * step_up(58.0, 130.0, gap)
                high = high + (limit + (high - limit) * kept - high) * fade
            elif high < low:
                high = high + (low - high) * fade
            if gap < VALLEY + half:
                spare = RIVER_SPREAD * free
                narrow = half - 0.9 - spare + wobble[row, column] * 1.0 + min(max(width[row, column] + 1.7 * inner, -1.3), 2.4) * free
                narrow = min(narrow, half - 0.7)
                rise = 4.0 + 3.5 * max(inner, 0.0)
                if gap < narrow:
                    across = gap / narrow
                    even, shoal, steep = (1 - across * across) ** 2, (1 - across) ** 1.25, (1 - across**4) ** 1.5
                    lie = even + (shoal - even) * max(inner, 0.0) + (steep - even) * max(-inner, 0.0)
                    bed = level_at(levels, starts, here) - RIVER_DEPTH * lie - 0.1
                    high = bed if outlet < here < mouth else min(bed, high)
                else:
                    spread = (gap - narrow) * 0.8
                    level = 0.0
                    for sample in range(-3, 4):
                        level += level_at(levels, starts, here + spread * sample / 3.0) / 7.0
                    bank = level - 0.1 + (BANK_HEIGHT + 0.1) * step_up(narrow, narrow + rise, gap)
                    in_lake = max(step_up(mouth - 4.0, mouth, here), step_up(-outlet - 4.0, -outlet, -here))
                    bank = bank + (min(bank, high) - bank) * in_lake
                    high = bank + (high - bank) * step_up(narrow + rise, narrow + VALLEY, gap)
            ground[row, column] = high
            if gap < half + 1.0:
                water[row, column] = level_at(levels, starts, here)


def shaded(shape, step=2):
    """A picture of the finished heights from above."""
    s = (slice(None, None, step),) * 2
    high = shape.height[s]
    gz, gx = np.gradient(high, step)
    base = np.array((146, 190, 100)) * np.ones((*high.shape, 1))
    for share, colour in ((shape.forest, (72, 124, 70)), (shape.desert, (232, 190, 124)), (shape.snow, (242, 247, 252))):
        base = base * (1 - share[s][..., None]) + np.array(colour) * share[s][..., None]
    rock = smooth(0.7, 0.95, np.hypot(gx, gz))[..., None] * 0.8
    base = base * (1 - rock) + np.array((136, 130, 126)) * rock
    base *= np.clip((1 + 1.1 * (gx + gz) * 0.7) / np.sqrt(1 + gx * gx + gz * gz), 0.4, 1.35)[..., None]
    wet = (shape.level[s] > high)[..., None]
    deep = smooth(0, 14, shape.level[s] - high)[..., None]
    base = np.where(wet, np.array((116, 202, 216)) * (1 - deep) + np.array((50, 116, 172)) * deep, base)
    return Image.fromarray(np.clip(base, 0, 255).astype(np.uint8))


def check(shape):
    """Where a walker who also jumps can get to from home, and whether that ends at the border."""
    half = SIZE // 2
    start = np.array([[half + int(pw.SPAWN[1]), half + int(pw.SPAWN[0])]])
    deep = (shape.level - shape.height > 1.3).astype(np.uint8)
    walk = wk.flood_walk(shape.height.astype(np.float64), deep, start, 1.0, np.tan(np.radians(pw.STEEPEST_WALK)), pw.JUMP_HEIGHT) > 0
    # The current turns swimmers back at the border, so the open sea beyond it is closed.
    current = ((shape.border < 0) & (shape.level > shape.height)).astype(np.uint8)
    swim = wk.flood_walk(shape.height.astype(np.float64), current, start, 1.0, np.tan(np.radians(pw.STEEPEST_WALK)), pw.JUMP_HEIGHT) > 0
    beyond = swim & (shape.border < -CLIFF_WIDTH - CLIFF_RELIEF - 6) & (shape.shore > 10)
    print("reached on foot km2 %.2f; land beyond the border reached: %d m2" % (walk.sum() / 1e6, beyond.sum()))
    leaks = []
    if beyond.any():
        labels, count = ndimage.label(ndimage.binary_dilation(beyond, iterations=8))
        # Closed halfway up the cliff, so nobody runs along its top: what is reached there are the leaks.
        middle = shape.border < -CLIFF_WIDTH * 0.75 - CLIFF_RELIEF * 0.5
        half_way = wk.flood_walk(shape.height.astype(np.float64), (middle | (current > 0)).astype(np.uint8), start, 1.0, np.tan(np.radians(pw.STEEPEST_WALK)), pw.JUMP_HEIGHT) > 0
        crossed = half_way & ndimage.binary_dilation(middle) & (shape.shore > -20)
        labels, count = ndimage.label(ndimage.binary_dilation(crossed, iterations=5))
        for spot in ndimage.center_of_mass(crossed, labels, range(1, min(count, 14) + 1)):
            print("   leak near x %d z %d of %d" % (spot[1] - half, spot[0] - half, count))
            leaks.append((spot[1] - half, spot[0] - half))
    for place in shape.places.list:
        if place["kind"] in ("waterfall", "lake", "sky_island", "sea_gate", "island"):
            continue
        at = shape._window(place["x"], place["z"], max(place["radius"] * 0.6, 6))
        if walk[at].mean() < 0.4:
            print("   not reached on foot:", place["kind"], place["x"], place["z"], "share %.2f" % walk[at].mean(), "swimming %.2f" % swim[at].mean())
    return walk, leaks


def far_land(shape, land):
    """Heights beyond the main terrain on a coarser grid, joined to its edge without a step."""
    line = np.arange(-pw.FAR_SIZE // 2, pw.FAR_SIZE // 2 + 1, FAR_CELL, dtype=np.float64)
    x, z = np.meshgrid(line, line)
    skip = FAR_CELL // pw.CELL
    size = land.height.shape[0]
    pick = np.minimum(np.arange(line.size) * skip, size - 1)
    high = land.height[np.ix_(pick, pick)].astype(np.float64)
    relief = wk.fbm(x, z, 210.0, 4, SEED + 64)
    high += np.where(high > SEA_LEVEL + 3, 16.0 * relief * smooth(SEA_LEVEL + 3, SEA_LEVEL + 40, high), 0)
    half = SIZE // 2
    ex, ez = np.clip(x, -half, half - 1), np.clip(z, -half, half - 1)
    away = np.maximum(np.abs(x), np.abs(z)) - half
    edge = shape.height[(ez + half).astype(int), (ex + half).astype(int)]
    ei, ej = ((np.clip(z, -half, half) + pw.FAR_SIZE / 2) / FAR_CELL).astype(int), ((np.clip(x, -half, half) + pw.FAR_SIZE / 2) / FAR_CELL).astype(int)
    high += (edge - high[ei, ej]) * smooth(FAR_FADE, 0, away)
    # Under the main terrain it dives out of sight.
    high = np.where(away < 0, edge - 5.0 + np.maximum(away, -64) * 0.5, high)
    return high.astype(np.float32)


def write_plan(plan):
    text = json.dumps(plan, separators=(",", ":"), default=float).replace('],"', '],\n"').replace("},{", "},\n{")
    PLAN.write_text(text + "\n", encoding="utf-8", newline="\n")


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else CACHE
    CACHE.mkdir(parents=True, exist_ok=True)
    land = pw.Land()
    water = pw.Water(land)
    places = pw.Places(land, water)
    shape = Shape(land, water, places)
    print("height %.1f to %.1f m; meadow unchanged: %s" % (shape.height.min(), shape.height.max(), np.abs(shape.height[shape.kept] - shape.meadow).max() <= 0.5 / STEPS + 1e-6))
    walk, leaks = check(shape)
    for _ in range(5):
        if not leaks:
            break
        # Where the land behind the cliff falls away, the cliff grows until nobody climbs it.
        for x, z in leaks:
            near = np.exp(-(((shape.x - x) ** 2 + (shape.z - z) ** 2) / 45.0**2))
            shape.height += (40.0 * near * smooth(4, 16 + CLIFF_RELIEF, -shape.border)).astype(np.float32)
        shape.height = np.round(shape.height * STEPS) / STEPS
        walk, leaks = check(shape)
    assert not leaks, "The border can be climbed"
    shaded(shape).save(out / "shape.png")
    shape.height.astype(np.float32).tofile(CACHE / "height.f32")
    shape.level.astype(np.float32).tofile(CACHE / "water.f32")
    for name in ("snow", "desert", "forest"):
        (getattr(shape, name) * 255).round().astype(np.uint8).tofile(CACHE / (name + ".u8"))
    walk.astype(np.uint8).tofile(CACHE / "walk.u8")
    shape.border.astype(np.float32).tofile(CACHE / "border.f32")
    np.repeat(np.repeat(places.districts.of.astype(np.uint8), 8, 0), 8, 1).tofile(CACHE / "district.u8")
    far_land(shape, land).tofile(CACHE / "far_height.f32")
    PLAN.parent.mkdir(parents=True, exist_ok=True)
    districts = [dict(x=round(float(s[0]), 1), z=round(float(s[1]), 1), **l) for s, l in zip(places.districts.spots, places.districts.looks)]
    plan = dict(size=SIZE, sea_level=SEA_LEVEL, lakes=water.lakes, frozen_lakes=water.frozen, rivers=water.rivers, border=[list(p) for p in pw.BORDER], places=places.list, districts=districts)
    write_plan(plan)


if __name__ == "__main__":
    main()
