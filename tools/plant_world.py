"""Paints and plants the shaped world: ground layers, climate and look maps, rocks, and every plant.

Run after tools/shape_land.py: python tools/plant_world.py
Reads and writes .asset_cache/world/; tools/create_first_terrain_region.gd packs the result.
The rules of paint and growth are those of the first world, for districts of different looks."""

import heapq
import json
import struct
import sys

import numpy as np
from numba import njit
from scipy import ndimage

import plan_world as pw
import shape_land as sl
import world_kernels as wk

CACHE, SIZE, SEA_LEVEL, SEED = sl.CACHE, sl.SIZE, sl.SEA_LEVEL, pw.SEED + 100
smooth = pw.smooth
TILE = 256
GRASS, SOIL, ROCK, SNOW, SAND, RED_ROCK = range(6)
# Mesh ids of the generator's MESH_ASSETS.
CLUMP, BROADLEAF, TUFT, FERN, SHRUB, FLOWER, CONIFER, SNOWY, CACTUS, PALM = 0, 1, 4, 5, 6, 7, 8, 10, 11, 12
TREE_CELL, TREE_SPACING = 8, 5.6
FLOWER_SEAS = ("Skybell", "Goldgrass", "Blossom", "Lavender")
# Crown and petal colours, sRGB. The strength says how far a crown leaves its own green.
CROWNS = {"Cedar": (70, 128, 84, 0.0), "Blossom": (250, 170, 205, 0.95), "Maple": (236, 104, 52, 0.92), "Glowcap": (72, 178, 184, 0.7), "Bamboo": (170, 212, 92, 0.6)}
FIELDS = {"Skybell": (122, 154, 244, 0.55), "Goldgrass": (244, 208, 92, 0.6), "Blossom": (250, 188, 212, 0.5), "Windgrass": (150, 214, 110, 0.0), "Lavender": (186, 144, 230, 0.55)}
SANDS = {"Red Rock": (230, 140, 92, 0.45), "Gold Dune": (246, 210, 134, 0.2), "Rose Sand": (244, 178, 160, 0.5), "Crystal": (186, 190, 226, 0.45)}
SNOWS = {"White Birch": (244, 248, 255, 0.0), "Blue Ice": (184, 218, 250, 0.4), "Starfrost": (220, 210, 250, 0.35)}


# Where the path leaves the gate of the garden, from the middle of the house.
HOME_GATE = np.array([-9.4, -10.1])
STEEP_WAY = 1.0  # The player can climb 48 degrees. Paths keep away from ground steeper than 45, even in one spot.
RAMP_FROM = 38.0  # Degrees from which the ground under a path is made gentler.
CITY_MAP = 440  # Side of the map of covered ground around a city, in metres.
DISTRICT_BEND = 110.0  # Metres by which the edge of a district leaves its straight line.


def read(name, kind=np.float32):
    return np.fromfile(CACHE / name, kind).reshape(SIZE, SIZE)


@njit(cache=True)
def space_out(x, z, room, size, cell):
    """Keeps, in order, the points with room around them."""
    side = int(size / cell) + 2
    head = np.full((side, side), -1, np.int64)
    after = np.full(x.size, -1, np.int64)
    kept = np.zeros(x.size, np.uint8)
    for i in range(x.size):
        column, row = int((x[i] + size / 2) / cell), int((z[i] + size / 2) / cell)
        free = True
        for r in range(max(row - 1, 0), min(row + 2, side)):
            for c in range(max(column - 1, 0), min(column + 2, side)):
                at = head[r, c]
                while at >= 0 and free:
                    if (x[at] - x[i]) ** 2 + (z[at] - z[i]) ** 2 < room * room:
                        free = False
                    at = after[at]
        if free:
            kept[i] = 1
            after[i] = head[row, column]
            head[row, column] = i
    return kept


class Garden:
    def __init__(self):
        self.plan = json.loads(sl.PLAN.read_text(encoding="utf-8"))
        self.height = read("height.f32")
        self.water = read("water.f32")
        self.snow, self.desert, self.forest = (read(n + ".u8", np.uint8).astype(np.float32) / 255 for n in ("snow", "desert", "forest"))
        self.district = read("district.u8", np.uint8)
        self.border = read("border.f32")
        line = np.arange(SIZE, dtype=np.float32) - SIZE / 2
        self.x, self.z = np.meshgrid(line, line)
        # Districts meet in straight lines on the plan. Here their edges wander.
        east = self.x + DISTRICT_BEND * wk.fbm(self.x, self.z, 240.0, 3, SEED + 95)
        south = self.z + DISTRICT_BEND * wk.fbm(self.x, self.z, 240.0, 3, SEED + 96)
        self.district = self.at(self.district, east, south)
        self._slopes()
        self.rng = np.random.default_rng(SEED)
        self.built = np.full(self.height.shape, 1e9, np.float32)  # Metres to the edge of what is built.
        self.town = np.full(self.height.shape, 1e9, np.float32)  # Metres to the edge of a city.
        self.street_ends = {}
        for place in self.plan["places"]:
            if place["kind"] == "city":
                self._mark_city(place)
            elif place["kind"] not in ("waterfall", "lake", "ice", "island", "sky_island", "sea_gate", "viewpoint"):
                self._mark(place["x"], place["z"], place["radius"] * (0.8 if place["kind"] == "world_tree" else 1.0))

    def _mark_city(self, place):
        """What tools/build_ruined_cities.gd covers. Grass and trees grow in the gaps."""
        file, half = place["title"].lower().replace(" ", "_"), SIZE // 2
        cover = np.fromfile(CACHE / (file + ".u8"), np.uint8).reshape(CITY_MAP, CITY_MAP)
        x, z = int(place["x"]) + half - CITY_MAP // 2, int(place["z"]) + half - CITY_MAP // 2
        at = (slice(z, z + CITY_MAP), slice(x, x + CITY_MAP))
        gap = ndimage.distance_transform_edt(cover == 0) - 0.5
        self.built[at] = np.minimum(self.built[at], gap)
        self.town[at] = np.minimum(self.town[at], np.hypot(self.x[at] - place["x"], self.z[at] - place["z"]) - place["radius"])
        ends = np.array(json.loads((CACHE / (file + ".json")).read_text()))
        self.street_ends[place["title"]] = ends[:, :2] + (place["x"], place["z"])

    def _mark(self, x, z, radius):
        half = SIZE // 2
        reach = int(radius + 40)
        at = (slice(max(int(z) + half - reach, 0), int(z) + half + reach), slice(max(int(x) + half - reach, 0), int(x) + half + reach))
        self.built[at] = np.minimum(self.built[at], np.hypot(self.x[at] - x, self.z[at] - z) - radius)

    def paint(self):
        noise = wk.fbm(self.x, self.z, 50.0, 3, SEED + 2)
        # The lie of the slope decides, not each bump on it: a calm slope of 9 m, or a truly steep face.
        around = np.maximum(ndimage.gaussian_filter(self.slope, 4.5), self.slope - 13)
        snow = np.maximum(self.snow, smooth(96, 124, self.height + noise * 22) * (1 - self.desert))
        rock = smooth(28 + 5 * snow - 4 * self.desert, 45 + 5 * snow, around + noise * 2.5)
        above = self.height - self.water
        soil = smooth(0.35, 0.65, noise) * 0.45
        at_sea = self.water <= SEA_LEVEL
        sand = np.where(at_sea, np.maximum(self.desert, smooth(2.6, 1.0, above + noise)), self.desert)
        # Banks change along the water: grass down to the edge, pebbles, mud, or a little sand.
        kind = wk.fbm(self.x, self.z, 75.0, 2, SEED + 12) + 0.25 * np.array([np.sin(i * 2.4) for i in range(len(self.plan["districts"]))])[self.district]
        ragged = above + wk.fbm(self.x, self.z, 7.0, 2, SEED + 13) * 0.45
        muddy, pebbly, sandy = (smooth(low, low + 0.07, kind) * smooth(high + 0.07, high, kind) for low, high in ((-0.16, 0.1), (0.1, 0.32), (0.32, 9.0)))
        bed = smooth(0.12, -0.12, above)
        # Further out all of them lose themselves in the mud of the bed.
        muddy, pebbly, sandy = (share * smooth(-1.3, -0.35, above + noise * 0.5) for share in (muddy, pebbly, sandy))
        soil = np.where(at_sea, soil, np.maximum(soil, np.maximum(bed * (1 - pebbly * 0.8), muddy * smooth(1.0, 0.3, ragged))))
        sand = np.where(at_sea, sand, np.maximum(sand, sandy * smooth(1.1, 0.4, ragged)))
        rock = np.where(at_sea, rock, np.maximum(rock, pebbly * smooth(0.95, 0.35, ragged) * (1 - snow)))
        self.pebbly = np.where(at_sea, 0, pebbly)
        for place in self.plan["places"]:
            if place["kind"] in ("city", "camp", "leader", "world_tree"):
                near = smooth(place["radius"] + 8, place["radius"] * 0.35, np.hypot(self.x - place["x"], self.z - place["z"]))
                trodden = smooth(-0.7, 0.0, noise) if place["title"] != "Sector 07" else smooth(0.0, 0.4, noise + 0.1)
                soil = np.maximum(soil, near * trodden * (0.9 if place["kind"] != "world_tree" else 0.4))
        self._paths(noise)
        soil = np.maximum(soil, self.path * 0.9)
        ground, bare = 1 - rock, (1 - snow) * (1 - sand)
        shares = np.stack([ground * bare * (1 - soil), ground * bare * soil, rock * (1 - self.desert), ground * snow, ground * (1 - snow) * sand, rock * self.desert])
        # Only two kinds fit in one place. Soft shares make the third one small where they trade
        # places, so no hard line shows there.
        for layer in range(len(shares)):
            shares[layer] = ndimage.gaussian_filter(shares[layer], 1.6)
        shares **= 1.5
        third = np.partition(shares, -3, axis=0)[-3]
        shares = np.maximum(shares - third, 0) + 1e-6 * shares
        first = shares.argmax(0)
        rest = shares.copy()
        np.put_along_axis(rest, first[None], -1, 0)
        second = rest.argmax(0)
        base, overlay = np.minimum(first, second), np.maximum(first, second)
        low, high = np.take_along_axis(shares, base[None], 0)[0], np.take_along_axis(shares, overlay[None], 0)[0]
        blend = np.round(high / np.maximum(low + high, 1e-6) * 255).astype(np.uint32)
        control = base.astype(np.uint32) << 27 | overlay.astype(np.uint32) << 22 | blend << 14
        control.tofile(CACHE / "control.u32")
        self.white, self.rock_share, self.sand_share = snow, rock, sand

    def _paths(self, noise):
        """Trodden ways from home to the nearest places, and on from each to the next, along easy ground."""
        self.path = np.zeros(self.height.shape, np.float32)
        step = 8
        high = self.height[::step, ::step].astype(np.float64)
        gz, gx = np.gradient(high, step)
        fine = np.hypot(*np.gradient(self.height)).reshape(SIZE // step, step, SIZE // step, step)
        tilt = np.maximum(np.hypot(gx, gz), fine.mean((1, 3)))
        wet = (self.water - self.height)[::step, ::step] > 0.1
        cost = 1 + (tilt / 0.22) ** 2 + np.where(fine.max((1, 3)) > STEEP_WAY, 3000, 0) + np.where(wet, 60, 0) + np.where(self.border[::step, ::step] < 10, 500, 0)
        ends = [p for p in self.plan["places"] if p["kind"] in ("house", "city", "camp", "leader", "world_tree", "tea_house", "windmill", "lantern_shrine", "gate_row", "lighthouse", "bell_tower")]
        spots = np.array([(p["x"], p["z"]) for p in ends])
        # Camps have walls, so a way ends before their gate, which looks to where it comes from.
        gates = spots.copy()
        rows, columns = np.mgrid[0:cost.shape[0], 0:cost.shape[1]] * step - SIZE / 2
        for place in ends:
            if place["kind"] == "city":
                cost += np.where(self.built[::step, ::step] < 3, 40, 0)
            if place["kind"] in ("camp", "leader", "house"):
                cost += np.where(np.hypot(columns - place["x"], rows - place["z"]) < place["radius"] + 3, 200, 0)
        assert ends[0]["kind"] == "house"
        gates[0] = spots[0] + HOME_GATE
        joined, open_ends = [0], set(range(1, len(ends)))
        self.ways = []
        while open_ends:
            # The next place is the one nearest to any that has a path already.
            pairs = [(np.hypot(*(spots[a] - spots[b])), a, b) for a in open_ends for b in joined]
            _, a, b = min(pairs)
            if ends[a]["kind"] in ("camp", "leader"):
                ahead = (gates[b] - spots[a]) / np.hypot(*(gates[b] - spots[a]))
                # The easiest ground around the camp decides, near the straight way.
                turns = np.radians(np.arange(-60, 61, 15))
                tries = [np.array([ahead[0] * np.cos(t) - ahead[1] * np.sin(t), ahead[0] * np.sin(t) + ahead[1] * np.cos(t)]) for t in turns]
                reach = ends[a]["radius"] + 10
                rough = [cost[tuple(((spots[a] + way * reach)[::-1] + SIZE / 2).astype(int) // step)] + abs(t) for way, t in zip(tries, turns)]
                ends[a]["gate"] = [round(float(v), 4) for v in tries[int(np.argmin(rough))]]
                gates[a] = spots[a] + np.array(ends[a]["gate"]) * reach
            for one, other in ((a, b), (b, a)):
                # A path runs into the end of the street that is nearest to where it comes from.
                if ends[one]["kind"] == "city":
                    streets = self.street_ends[ends[one]["title"]]
                    gates[one] = streets[np.argmin(np.hypot(*(streets - spots[other]).T))]
            way = find_way(cost, *((gates[a][::-1] + SIZE / 2) / step).astype(int), *((gates[b][::-1] + SIZE / 2) / step).astype(int))
            joined.append(a)
            open_ends.discard(a)
            if way.shape[0] < 3:
                continue
            line = np.column_stack([ndimage.gaussian_filter1d(way[:, k].astype(float), 2.2, mode="nearest") for k in (1, 0)]) * step - SIZE / 2
            line[0], line[-1] = gates[a], gates[b]
            if ends[a]["kind"] in ("camp", "leader"):
                line = np.vstack([spots[a] + (gates[a] - spots[a]) * 0.3, line])
            self.ways.append(line)
        self._ramps()
        # tools/build_places.gd turns the camps to their paths.
        sl.write_plan(self.plan)
        for line in self.ways:
            half = SIZE // 2
            for first in range(0, len(line) - 1, 12):
                part = line[first:first + 13]
                low, top = part.min(0) - 8, part.max(0) + 8
                at = (slice(int(max(low[1] + half, 0)), int(top[1] + half)), slice(int(max(low[0] + half, 0)), int(top[0] + half)))
                course = np.column_stack([part[:, 0], np.zeros(len(part)), part[:, 1]])
                away, _ = wk.nearest_on_course(self.x[at].astype(np.float64), self.z[at].astype(np.float64), course, np.zeros(len(part)), 8.0)
                self.path[at] = np.maximum(self.path[at], smooth(2.6, 1.1, away + noise[at] * 0.9))

    def _ramps(self):
        """Where a path has to cross a step that is too steep to walk, it gets a ramp."""
        half = SIZE // 2
        for _ in range(3):
            most = 0.0
            for way in self.ways:
                long = np.append(0, np.cumsum(np.hypot(*np.diff(way, axis=0).T)))
                steps = np.arange(0, long[-1], 2.0)
                line = np.column_stack([np.interp(steps, long, way[:, k]) for k in (0, 1)])
                steep = self.at(self.slope, line[:, 0], line[:, 1])
                if len(line) < 20 or steep.max() < RAMP_FROM:
                    continue
                level = ndimage.gaussian_filter1d(self.surface(line[:, 0], line[:, 1]).astype(float), 7.0, mode="nearest")
                share = np.clip(ndimage.gaussian_filter1d(ndimage.maximum_filter1d((steep >= RAMP_FROM).astype(float), 21), 5.0), 0, 1)
                for middle in np.flatnonzero(ndimage.maximum_filter1d((share > 0.01).astype(int), 3))[::12]:
                    part = slice(max(middle - 16, 0), middle + 17)
                    low, top = line[part].min(0) - 10, line[part].max(0) + 10
                    at = (slice(int(max(low[1] + half, 0)), int(top[1] + half)), slice(int(max(low[0] + half, 0)), int(top[0] + half)))
                    own = steps[part]
                    course = np.column_stack([line[part][:, 0], np.zeros(len(own)), line[part][:, 1]])
                    away, along = wk.nearest_on_course(self.x[at].astype(np.float64), self.z[at].astype(np.float64), course, own, 9.0)
                    # Only the stretch around the middle, so that neighbouring parts do not cut twice.
                    mine = (np.abs(along - steps[middle]) <= 12.0) & (away < 9.0)
                    pull = np.where(mine, smooth(9.0, 3.5, away) * np.interp(along, steps, share), 0)
                    change = (np.interp(along, steps, level) - self.height[at]) * pull
                    self.height[at] += change.astype(np.float32)
                    most = max(most, float(np.abs(change).max()))
            self._slopes()
            print("ramps, most metres moved", round(most, 1))
        self.height.astype(np.float32).tofile(CACHE / "ground.f32")

    def _slopes(self):
        gz = (np.roll(self.height, -2, 0) - np.roll(self.height, 2, 0)) / 4
        gx = (np.roll(self.height, -2, 1) - np.roll(self.height, 2, 1)) / 4
        self.slope = np.degrees(np.arctan(np.hypot(gx, gz)))

    def maps(self):
        """Climate and look of every place, 8 m to a texel."""
        def shrink(field):
            return field.reshape(SIZE // 8, 8, SIZE // 8, 8).mean((1, 3))
        wet = (self.water > self.height).astype(np.float32)
        sea = ((self.height < SEA_LEVEL) & (self.water <= SEA_LEVEL)).astype(np.float32)
        blur = ndimage.gaussian_filter
        climate = np.stack([blur(shrink(self.snow), 5.5), blur(shrink(self.desert), 5.5), np.minimum(blur(shrink(wet), 3) * 1.6, 1), smooth(0.02, 0.5, blur(shrink(sea), 9))], -1)
        np.clip(climate * 255 + 0.5, 0, 255).astype(np.uint8).tofile(CACHE / "climate.u8")
        looks = self.plan["districts"]
        of = self.district[::8, ::8]
        def tint(tables):
            colour, whole = np.zeros((*of.shape, 4)), np.zeros(of.shape)
            for field, name, table in tables:
                values = np.array([table[d[name]] for d in looks], np.float64)[of]
                share = shrink(field)[..., None]
                colour += np.concatenate([(values[..., :3] / 255) ** 2.2, values[..., 3:]], -1) * share
                whole += share[..., 0]
            colour /= np.maximum(whole, 1e-3)[..., None]
            colour = np.stack([blur(colour[..., k], 1.6) for k in range(4)], -1)
            colour[..., :3] **= 1 / 2.2
            return np.clip(colour * 255 + 0.5, 0, 255).astype(np.uint8)
        green = np.clip(1 - self.snow - self.desert, 0, 1)
        tint([(np.maximum(green, 0.01), "forest", CROWNS)]).tofile(CACHE / "crowns.u8")
        tint([(green * (1 - self.forest) + 0.005, "green", FIELDS), (green * self.forest, "forest", {k: (*v[:3], v[3] * 0.35) for k, v in CROWNS.items()}), (self.desert, "desert", SANDS), (self.snow, "snow", SNOWS)]).tofile(CACHE / "fields.u8")

    def at(self, field, x, z):
        return field[np.clip(np.round(z + SIZE / 2).astype(int), 0, SIZE - 1), np.clip(np.round(x + SIZE / 2).astype(int), 0, SIZE - 1)]

    def surface(self, x, z):
        return ndimage.map_coordinates(self.height, [np.asarray(z) + SIZE / 2, np.asarray(x) + SIZE / 2], order=1, mode="nearest")

    def rocks(self):
        """Groups of one large rock and smaller ones, below slopes, beside water, and a few in the open."""
        shapes = ["rock_outcrop", "rock_spire", "rock_boulder", "rock_slab", "rock_pebbles"]
        room = [1.9, 1.2, 1.3, 1.4, 0.8]
        rng, found = self.rng, []
        x, z = rng.uniform(-1990, 1990, (2, 60000))
        slope, above = self.at(self.slope, x, z), self.at(self.height - self.water, x, z)
        likely = ((slope > 14) & (slope < 34)) | ((above > -0.5) & (above < 3)) | (rng.random(x.size) < 0.15)
        outside = np.maximum(np.abs(x - 127.5), np.abs(z - 127.5)) - 128
        good = likely & (slope < 38) & (above > -1) & (outside > 6) & (self.at(self.built, x, z) > 14) & (self.at(self.border, x, z) > -4) & (self.at(self.path, x, z) < 0.1) & (self.at(self.height, x, z) > SEA_LEVEL - 1)
        # Stones lie closer together on pebbly banks.
        bank = good & (above > -0.6) & (above < 0.8) & (self.at(self.pebbly, x, z) > 0.5)
        near_water = space_out(x[bank], z[bank], 24.0, SIZE, 32.0) > 0
        stones = list(zip(x[bank][near_water], z[bank][near_water]))[:240]
        x, z = x[good], z[good]
        kept = space_out(x, z, 62.0, SIZE, 64.0) > 0
        for cx, cz in list(zip(x[kept], z[kept]))[:620]:
            largest = rng.uniform(2.4, 4.2) if rng.random() < 0.2 else rng.uniform(1.1, 2.2)
            group = [(rng.integers(0, 3), cx, cz, largest)]
            for _ in range(rng.integers(2, 5)):
                angle, away = rng.uniform(0, 2 * np.pi), largest * rng.uniform(1.9, 3.4)
                group.append((rng.integers(2, 5), cx + np.cos(angle) * away, cz + np.sin(angle) * away, largest * rng.uniform(0.3, 0.6)))
            for shape, px, pz, size in group:
                wide = room[shape] * size
                if self.at(self.slope, px, pz) > 38 or self.at(self.path, px, pz) > 0.1 or min(self.at(self.built, px, pz), self.at(self.town, px, pz)) < wide:
                    continue
                if any(np.hypot(px - f[1], pz - f[2]) < wide * 1.8 + room[f[0]] * f[3] for f in found[-12:]):
                    continue
                style = "snow" if self.at(self.snow, px, pz) > 0.5 else "desert" if self.at(self.desert, px, pz) > 0.5 else "meadow"
                found.append((shape, px, pz, size, style))
        for cx, cz in stones:
            for _ in range(rng.integers(2, 5)):
                shape, size = rng.integers(2, 5), rng.uniform(0.35, 0.95)
                px, pz = cx + rng.normal(0, 3.0), cz + rng.normal(0, 3.0)
                if self.at(self.slope, px, pz) > 34 or not -0.9 < self.at(self.height - self.water, px, pz) < 1.4 or self.at(self.path, px, pz) > 0.1:
                    continue
                if any(np.hypot(px - f[1], pz - f[2]) < 1.5 * (room[shape] * size + room[f[0]] * f[3]) for f in found):
                    continue
                found.append((shape, px, pz, size, "snow" if self.at(self.snow, px, pz) > 0.5 else "desert" if self.at(self.desert, px, pz) > 0.5 else "meadow"))
        out = []
        self.stony = np.zeros(self.height.shape, bool)
        for shape, px, pz, size, style in found:
            y = float(self.surface([px], [pz])[0])
            nx = float(self.surface([px - 2], [pz])[0] - self.surface([px + 2], [pz])[0])
            nz = float(self.surface([px], [pz - 2])[0] - self.surface([px], [pz + 2])[0])
            out.append([shapes[shape], style, round(px, 2), round(y, 3), round(pz, 2), round(size, 3), round(rng.uniform(0, 2 * np.pi), 3), round(nx, 3), round(nz, 3)])
            reach = int(room[shape] * size + 2)
            r, c = int(pz + SIZE / 2), int(px + SIZE / 2)
            self.stony[max(r - reach, 0):r + reach, max(c - reach, 0):c + reach] = True
        (CACHE / "rocks.json").write_text(json.dumps(out))
        print("rocks", len(out))

    def plants(self):
        rng = self.rng
        meadow = lambda x, z: (x > -4) & (x < 259) & (z > -4) & (z < 259)
        groups = []

        def add(mesh, x, z, low, high, sink=0.0):
            groups.append((np.broadcast_to(mesh, x.shape), x, self.surface(x, z) - sink, z, rng.uniform(low, high, x.size), rng.random(x.size)))

        # Trees: one try in each cell.
        line = np.arange(-SIZE // 2 + 4, SIZE // 2 - 12, TREE_CELL)
        cx, cz = (a.ravel() for a in np.meshgrid(line, line))
        x, z = cx + rng.random(cx.size) * TREE_CELL, cz + rng.random(cx.size) * TREE_CELL
        slope, high, above = self.at(self.slope, x, z), self.at(self.height, x, z), self.at(self.height - self.water, x, z)
        snow, desert, forest = self.at(self.white, x, z), self.at(self.desert, x, z), self.at(self.forest, x, z)
        by_sea = (self.at(self.water, x, z) <= SEA_LEVEL) & (above < 3.5)
        grove = wk.fbm(x[None], z[None], 82.0, 3, SEED + 4)[0]
        looks = np.array([[list(pw.LOOKS)[0], d["forest"], d["green"]] for d in self.plan["districts"]])[self.at(self.district, x, z)]
        kind = (np.floor(x / 64) * 73856093 + np.floor(z / 64) * 19349663).astype(np.int64) & 0xFFFF
        roll, more = rng.random((2, x.size))
        mesh = np.full(x.size, -1)
        chance = (0.012 + smooth(0.1, 0.45, grove) * 0.30) * (1 - forest) + (0.42 + smooth(-0.3, 0.1, grove) * 0.36) * forest
        # Trees have taken the yards and the park of the overgrown city.
        chance = np.where((self.at(self.town, x, z) < 0) & (desert < 0.3), 0.4, chance)
        cedar = (looks[:, 1] == "Cedar") | ((looks[:, 1] == "Glowcap") & (kind % 4 == 0)) | (high > 52)
        green = np.where(cedar, CONIFER + kind % 2, BROADLEAF + kind % 3)
        mesh = np.where(roll < chance, green, mesh)
        mesh = np.where(desert > 0.4, np.where((above < 5) & (roll < 0.4), PALM, np.where((slope < 22) & (roll < 0.045), CACTUS, -1)), mesh)
        mesh = np.where(by_sea, np.where((roll < 0.12) & (snow < 0.3), PALM, -1), mesh)
        mesh = np.where(snow > 0.45, np.where((roll < 0.04 + smooth(0.0, 0.3, grove) * 0.36) & (high < 150), SNOWY, -1), mesh)
        good = (mesh >= 0) & (slope < 34) & (above > 1) & ~meadow(x, z) & (self.at(self.built, x, z) > np.where(self.at(self.town, x, z) < 0, 2, 4)) & (self.at(self.path, x, z) < 0.05) & ~self.at(self.stony, x, z) & (self.at(self.border, x, z) > -60)
        x, z, mesh = x[good], z[good], mesh[good]
        kept = space_out(x, z, TREE_SPACING, SIZE, 8.0) > 0
        x, z, mesh = x[kept], z[kept], mesh[kept]
        add(mesh, x, z, 0.75, 1.45, 0.1)
        trees = np.zeros(self.height.shape, bool)
        trees[np.round(z + SIZE / 2).astype(int), np.round(x + SIZE / 2).astype(int)] = True
        gap = ndimage.distance_transform_edt(~trees).astype(np.float32)
        print("trees", x.size)

        # Low growth: tries on every square metre of green ground.
        limit = np.where(self.water <= SEA_LEVEL, 1.6, 0.35)
        green = (self.white < 0.35) & (self.desert < 0.35) & (self.slope < 33) & (self.height > self.water + limit) & (self.border > -12) & ~meadow(self.x, self.z)
        green &= (self.built > np.where(self.town < 30, 0.4, -1)) & (self.path < 0.35) & ~self.stony & (self.rock_share < 0.5) & (self.sand_share < 0.5)
        roll = rng.random(self.height.shape, np.float32)
        def sow(mesh, share, low, high):
            rows, columns = np.nonzero(green & (rng.random(self.height.shape, np.float32) < share))
            px = columns - SIZE / 2 + rng.random(rows.size) - 0.5
            pz = rows - SIZE / 2 + rng.random(rows.size) - 0.5
            add(mesh, px, pz, low, high)
            return rows.size
        thick = 0.24 - 0.12 * self.forest
        flowery = np.array([d["green"] in FLOWER_SEAS for d in self.plan["districts"]])[self.district] * (1 - self.forest)
        drifts = smooth(-0.15, 0.35, wk.fbm(self.x, self.z, 34.0, 3, SEED + 8))
        print("grass", sow(CLUMP, thick, 0.95, 1.7), "flowers", sow(FLOWER, 0.004 + 0.16 * flowery * drifts, 0.9, 1.7),
              "tufts", sow(TUFT, 0.006, 0.8, 1.6), "ferns", sow(FERN, 0.012 * (gap < 7) * (gap > 0.9), 0.8, 1.6), "shrubs", sow(SHRUB, 0.012 * (gap < 7) * (gap > 0.9), 0.8, 1.6))
        # Reeds stand in the shallows and on the wet edge, in patches.
        above = self.height - self.water
        patch = smooth(0.02, 0.3, wk.fbm(self.x, self.z, 26.0, 2, SEED + 14))
        green = (self.water > SEA_LEVEL) & (above > -0.38) & (above < 0.45) & (self.white < 0.3) & (self.desert < 0.5) & ~meadow(self.x, self.z) & (self.built > 2) & (self.path < 0.2) & (self.slope < 33)
        print("reeds", sow(CLUMP, 0.55 * patch * (1 - 0.7 * self.pebbly), 1.6, 2.7), "tufts at the water", sow(TUFT, 0.05 * patch, 1.0, 1.8))
        self._write(groups)

    def _write(self, groups):
        """One file for each tile: 8 bytes for each plant, sorted by mesh and by cell of 32 m.

        Head: count of entries; then for each entry mesh, cell x, cell z, count; then the plants:
        x and z in 1/256 m of the tile, y in 1/64 m, turn in 1/256, scale in 1/50."""
        mesh, x, y, z, scale, turn = (np.concatenate([g[k] for g in groups]) for k in range(6))
        half = SIZE // 2
        px = np.clip(np.round((x + half) * 256), 0, SIZE * 256 - 1).astype(np.int64)
        pz = np.clip(np.round((z + half) * 256), 0, SIZE * 256 - 1).astype(np.int64)
        tile = (pz // 65536) * (SIZE // TILE) + px // 65536
        cell_x, cell_z = px % 65536 // 8192, pz % 65536 // 8192
        order = np.lexsort((px, pz, cell_x, cell_z, mesh, tile))
        folder = CACHE / "plants"
        folder.mkdir(exist_ok=True)
        for old in folder.glob("*.bin"):
            old.unlink()
        packed = np.zeros(x.size, np.dtype([("x", "<u2"), ("z", "<u2"), ("y", "<i2"), ("turn", "u1"), ("scale", "u1")]))
        packed["x"], packed["z"] = px % 65536, pz % 65536
        packed["y"] = np.clip(np.round(y * 64), -32768, 32767)
        packed["turn"] = (turn * 256).astype(int) % 256
        packed["scale"] = np.clip(np.round(scale * 50), 1, 255)
        key = np.stack([tile, mesh, cell_z, cell_x])[:, order]
        packed = packed[order]
        cuts = np.flatnonzero(np.any(np.diff(key, axis=1) != 0, axis=0)) + 1
        starts = np.concatenate([[0], cuts])
        ends = np.concatenate([cuts, [x.size]])
        tiles = {}
        for a, b in zip(starts, ends):
            tiles.setdefault(int(key[0, a]), []).append((int(key[1, a]), int(key[3, a]), int(key[2, a]), a, b))
        for number, entries in tiles.items():
            head = struct.pack("<I", len(entries)) + b"".join(struct.pack("<4I", m, c, r, b - a) for m, c, r, a, b in entries)
            body = b"".join(packed[a:b].tobytes() for *_, a, b in entries)
            place = (number % (SIZE // TILE) - half // TILE, number // (SIZE // TILE) - half // TILE)
            (folder / ("%d_%d.bin" % place)).write_bytes(head + body)
        print("plants", x.size, "in", len(tiles), "tiles, MB", round(x.size * 8 / 1e6, 1))


@njit(cache=True)
def find_way(cost, row, column, to_row, to_column):
    """The cheapest way over a grid (Dijkstra), as cells from start to goal."""

    rows, columns = cost.shape
    best = np.full(rows * columns, np.inf)
    came = np.full(rows * columns, -1, np.int64)
    start, goal = row * columns + column, to_row * columns + to_column
    best[start] = 0.0
    queue = [(0.0, start)]
    while queue:
        far, at = heapq.heappop(queue)
        if at == goal:
            break
        if far > best[at]:
            continue
        r, c = at // columns, at % columns
        for dr in (-1, 0, 1):
            for dc in (-1, 0, 1):
                nr, nc = r + dr, c + dc
                if (dr == 0 and dc == 0) or nr < 0 or nc < 0 or nr >= rows or nc >= columns:
                    continue
                on = far + (cost[r, c] + cost[nr, nc]) * 0.5 * np.sqrt(dr * dr + dc * dc)
                other = nr * columns + nc
                if on < best[other]:
                    best[other] = on
                    came[other] = at
                    heapq.heappush(queue, (on, other))
    way = [goal]
    while way[-1] != start and came[way[-1]] >= 0:
        way.append(came[way[-1]])
    out = np.empty((len(way), 2), np.int64)
    for i in range(len(way)):
        out[i, 0], out[i, 1] = way[i] // columns, way[i] % columns
    return out[::-1]


def main():
    garden = Garden()
    garden.paint()
    print("ways", len(garden.ways), "km", round(sum(np.hypot(*np.diff(w, axis=0).T).sum() for w in garden.ways) / 1000, 1))
    garden.maps()
    garden.rocks()
    garden.plants()
    (CACHE / "ways.json").write_text(json.dumps([[[round(float(v), 1) for v in p] for p in w] for w in garden.ways]))


if __name__ == "__main__":
    sys.exit(main())
