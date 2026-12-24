"""Fast loops for tools/plan_world.py: noise, erosion, drainage, climate, and walking.

Needs numpy, scipy, and numba. Arrays are indexed [z, x], and lengths are in metres."""

import heapq

import numpy as np
from numba import njit, prange


# --- Noise --------------------------------------------------------------------


@njit(cache=True, inline="always")
def _hash(ix, iz, seed):
    h = (ix * 374761393 + iz * 668265263 + seed * 1274126177) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return h ^ (h >> 16)


@njit(cache=True, inline="always")
def _gradient(ix, iz, dx, dz, seed):
    angle = (_hash(ix, iz, seed) & 1023) * 0.006135923151542565
    return np.cos(angle) * dx + np.sin(angle) * dz


@njit(cache=True)
def noise_at(x, z, seed):
    """Gradient noise, about -0.7 to 0.7, one bump per unit."""
    ix, iz = int(np.floor(x)), int(np.floor(z))
    dx, dz = x - ix, z - iz
    u = dx * dx * dx * (dx * (dx * 6 - 15) + 10)
    v = dz * dz * dz * (dz * (dz * 6 - 15) + 10)
    top = _gradient(ix, iz, dx, dz, seed) * (1 - u) + _gradient(ix + 1, iz, dx - 1, dz, seed) * u
    low = _gradient(ix, iz + 1, dx, dz - 1, seed) * (1 - u) + _gradient(ix + 1, iz + 1, dx - 1, dz - 1, seed) * u
    return top * (1 - v) + low * v


@njit(parallel=True, cache=True)
def fbm(x, z, wave, octaves, seed, gain=0.5):
    """Layered noise over grids of places. The widest bumps are `wave` metres across. About -1 to 1."""
    out = np.empty(x.shape, np.float32)
    for row in prange(x.shape[0]):
        for column in range(x.shape[1]):
            total, strength, scale, whole = 0.0, 1.0, 1.0 / wave, 0.0
            for octave in range(octaves):
                total += strength * noise_at(x[row, column] * scale + octave * 17.3, z[row, column] * scale - octave * 9.1, seed + octave)
                whole += strength
                strength *= gain
                scale *= 2.03
            out[row, column] = total / whole * 1.5
    return out


# --- Erosion and drainage -----------------------------------------------------

NEIGHBOURS = ((-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1))


@njit(cache=True)
def fill_pits(height, outlets, tilt):
    """Raises pits until water runs from everywhere to an outlet, and tells whom each cell drains to
    and in which order cells were reached (Barnes, Lehman, and Mulla 2014, priority flood)."""
    rows, columns = height.shape
    filled = height.copy()
    receiver = np.full(rows * columns, -1, np.int64)
    order = np.empty(rows * columns, np.int64)
    done = np.zeros(rows * columns, np.uint8)
    queue = [(np.float64(0.0), np.int64(0))]
    queue.pop()
    for row in range(rows):
        for column in range(columns):
            if outlets[row, column] or row == 0 or column == 0 or row == rows - 1 or column == columns - 1:
                index = row * columns + column
                done[index] = 1
                heapq.heappush(queue, (np.float64(height[row, column]), np.int64(index)))
    count = 0
    while queue:
        level, index = heapq.heappop(queue)
        order[count] = index
        count += 1
        row, column = index // columns, index % columns
        for dr, dc in NEIGHBOURS:
            r, c = row + dr, column + dc
            if r < 0 or c < 0 or r >= rows or c >= columns:
                continue
            other = r * columns + c
            if done[other]:
                continue
            done[other] = 1
            receiver[other] = index
            if filled[r, c] <= level:
                filled[r, c] = level + tilt
            heapq.heappush(queue, (np.float64(filled[r, c]), np.int64(other)))
    # Steepest descent on the filled land is a better course than the order of flooding.
    for row in range(1, rows - 1):
        for column in range(1, columns - 1):
            index = row * columns + column
            if receiver[index] < 0:
                continue
            best = 0.0
            for dr, dc in NEIGHBOURS:
                fall = (filled[row, column] - filled[row + dr, column + dc]) / np.sqrt(dr * dr + dc * dc)
                if fall > best:
                    best = fall
                    receiver[index] = (row + dr) * columns + column + dc
    return filled, receiver, order


@njit(cache=True)
def gather(receiver, order, rain):
    """Water that passes each cell: its own rain and all from above."""
    flow = rain.ravel().astype(np.float64)
    for at in range(order.size - 1, -1, -1):
        index = order[at]
        if receiver[index] >= 0:
            flow[receiver[index]] += flow[index]
    return flow


@njit(cache=True)
def incise(height, filled, receiver, order, flow, strength, cell):
    """One implicit step of the stream power law (Braun and Willett 2013)."""
    columns = height.shape[1]
    out = height.copy()
    flat = out.ravel()
    ground = height.ravel()
    for at in range(order.size):
        index = order[at]
        to = receiver[index]
        if to < 0:
            continue
        across = abs(index // columns - to // columns) + abs(index % columns - to % columns)
        length = cell * (1.41421356 if across == 2 else 1.0)
        factor = strength.ravel()[index] * np.sqrt(flow[index]) / length
        if ground[index] > flat[to]:
            flat[index] = (ground[index] + factor * flat[to]) / (1.0 + factor)
    return out


@njit(parallel=True, cache=True)
def slide(height, limit, cell, rounds):
    """Ground steeper than its limit (rise over run) slides downhill."""
    rows, columns = height.shape
    now = height.copy()
    for _round in range(rounds):
        before = now.copy()
        for row in prange(1, rows - 1):
            for column in range(1, columns - 1):
                here = before[row, column]
                change = 0.0
                for dr, dc in NEIGHBOURS:
                    far = 1.41421356 if dr != 0 and dc != 0 else 1.0
                    most = limit[row, column] * cell * far
                    drop = before[row + dr, column + dc] - here
                    if drop > most:
                        change += (drop - most) / far
                    elif drop < -most:
                        change += (drop + most) / far
                now[row, column] = here + change * 0.125
    return now


# --- Climate ------------------------------------------------------------------


@njit(cache=True)
def carry_moisture(height, water, cell, settings):
    """Carries damp air across the land and returns the yearly rain in millimetres.

    The wind blows towards (+x, +z); the air over a cell comes from between its western and
    north-western neighbours. It takes up water over water, drops it where the land lifts it,
    keeps it where it sinks (the lee side), and mixes a little sideways."""
    slope_x, slope_z, uptake, base, lift, sink, spent, mixing, most, recycled = settings
    rows, columns = height.shape
    damp = np.ones((rows, columns), np.float64)
    rain = np.zeros((rows, columns), np.float64)
    share = slope_z / slope_x
    step = cell * np.sqrt(1.0 + share * share)
    for column in range(1, columns):
        for row in range(rows):
            up = max(row - 1, 0)
            came = damp[row, column - 1] * (1.0 - share) + damp[up, column - 1] * share
            below = height[row, column - 1] * (1.0 - share) + height[up, column - 1] * share
            climb = (height[row, column] - below) / step
            falls = came * (base + lift * max(climb, 0.0)) * np.exp(-sink * max(-climb, 0.0))
            rain[row, column] = falls * most
            came -= falls * spent * step
            came += (1.0 - came) * step / uptake * water[row, column]
            came += max(recycled - came, 0.0) * step / (uptake * 4.0)
            damp[row, column] = min(max(came, 0.02), 1.0)
        line = damp[:, column].copy()
        for row in range(1, rows - 1):
            damp[row, column] = line[row] * (1 - mixing) + 0.5 * mixing * (line[row - 1] + line[row + 1])
    return rain, damp


# --- Walking and seeing -------------------------------------------------------


@njit(cache=True)
def flood_walk(height, blocked, starts, cell, steepest, ledge):
    """Every cell a walker can reach: slopes up to `steepest` (rise over run), or a jump of `ledge`
    metres onto ground that is itself gentle enough. Falling down is always possible."""
    rows, columns = height.shape
    reached = np.zeros((rows, columns), np.uint8)
    stack = np.empty(rows * columns, np.int64)
    top = 0
    for start in range(starts.shape[0]):
        row, column = starts[start]
        if not reached[row, column]:
            reached[row, column] = 1
            stack[top] = row * columns + column
            top += 1
    while top:
        top -= 1
        row, column = stack[top] // columns, stack[top] % columns
        for dr, dc in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            r, c = row + dr, column + dc
            if r < 1 or c < 1 or r >= rows - 1 or c >= columns - 1 or reached[r, c] or blocked[r, c]:
                continue
            rise = height[r, c] - height[row, column]
            if rise > steepest * cell:
                if rise > ledge:
                    continue
                tilt_x = (height[r, c + 1] - height[r, c - 1]) / (2 * cell)
                tilt_z = (height[r + 1, c] - height[r - 1, c]) / (2 * cell)
                if tilt_x * tilt_x + tilt_z * tilt_z > steepest * steepest:
                    continue
            reached[r, c] = 1
            stack[top] = r * columns + c
            top += 1
    return reached


@njit(cache=True)
def is_seen(height, cell, from_x, from_z, from_y, to_x, to_z, to_y):
    """Whether the ground leaves the line between two points free. Places are in cells."""
    length = np.hypot(to_x - from_x, to_z - from_z)
    steps = int(length)
    for step in range(2, steps - 2):
        t = step / length
        row, column = int(from_z + (to_z - from_z) * t), int(from_x + (to_x - from_x) * t)
        if height[row, column] > from_y + (to_y - from_y) * t:
            return False
    return True


@njit(parallel=True, cache=True)
def count_seen(height, cell, places, marks, eye):
    """How many marks each place sees. Places: column, row. Marks: column, row, top, and reach in cells."""
    seen = np.zeros((places.shape[0], marks.shape[0]), np.uint8)
    for place in prange(places.shape[0]):
        x, z = places[place, 0], places[place, 1]
        y = height[int(z), int(x)] + eye
        for mark in range(marks.shape[0]):
            if np.hypot(marks[mark, 0] - x, marks[mark, 1] - z) > marks[mark, 3]:
                continue
            seen[place, mark] = is_seen(height, cell, x, z, y, marks[mark, 0], marks[mark, 1], marks[mark, 2])
    return seen


# --- Rivers at one metre ------------------------------------------------------


@njit(parallel=True, cache=True)
def nearest_on_course(x, z, course, starts, reach):
    """Distance to a river's centre line, and the way along it, for grids of places."""
    away = np.full(x.shape, np.float32(1e9))
    along = np.zeros(x.shape, np.float32)
    for row in prange(x.shape[0]):
        for column in range(x.shape[1]):
            px, pz = x[row, column], z[row, column]
            best = reach * reach
            for index in range(course.shape[0] - 1):
                ax, az = course[index, 0], course[index, 2]
                dx, dz = course[index + 1, 0] - ax, course[index + 1, 2] - az
                long = dx * dx + dz * dz
                t = min(max(((px - ax) * dx + (pz - az) * dz) / long, 0.0), 1.0)
                gx, gz = px - ax - dx * t, pz - az - dz * t
                gap = gx * gx + gz * gz
                if gap < best:
                    best = gap
                    away[row, column] = np.sqrt(gap)
                    along[row, column] = starts[index] + np.sqrt(long) * t
    return away, along
