"""The recipes of the layered sounds: the player's blades, guns, steps, and dodge, the blow of a
Masked blade, and the answers of the lands. sound_physics.py holds the parts.

Each function takes a random generator and returns 48 kHz stereo. The targets they are measured
against stand in docs/sound.md.
"""

from __future__ import annotations

import numpy as np

from sound_physics import (
    answer, blade_modes, blast, between, cloth, cloud, convolved, debris, driven, engine, grounded, halved, layered,
    let_go, lives_of, lump_modes, push, shaped, struck, swung, toned, weight, widened, RATE,
)


# How the octaves from 31 Hz to 16 kHz stand to each other, in dB. Measured on every take.
CUT = (-22, -8, -4, -6, -6, -4, -2, -2, -5, -13)
GREAT_CUT = (-14, -3, -2, -5, -6, -5, -3, -4, -7, -15)
MASKED_CUT = (-22, -8, -3, -3, -3, -3, -4, -8, -14, -24)
AIR = (-34, -22, -14, -8, -4, -1, 0, -1, -4, -10)
GREAT_AIR = (-28, -14, -7, -3, -1, 0, -2, -4, -8, -15)
SAW_AIR = (-28, -13, -5, -3, -2, -1, -2, -4, -7, -14)
SHOT = (-20, -7, -3, -4, -4, -3, -2, -2, -4, -9)
GREAT_SHOT = (-12, -2, -1, -3, -4, -4, -3, -4, -6, -12)
GRASS = (-30, -14, -9, -9, -9, -6, -3, -1, -2, -8)
STONE = (-30, -12, -7, -6, -4, -2, -1, -2, -5, -12)
COAT = (-30, -15, -8, -4, -2, -1, -1, -3, -6, -13)


def _steel(r, seconds, first, twist, hold, loss, contact=0.00022, chatter=3, top=15000, tilt=-2.0):
    modes = blade_modes(first * r.uniform(0.94, 1.06), twist * r.uniform(0.93, 1.07), r, top)
    return struck(seconds, modes, lives_of(modes, hold, loss), push(0.05, contact, r, chatter, 0.003), r, tilt, 0.85)


def _bulk(r, seconds, low, high, count, hold, loss, contact, tilt=-5.0):
    modes = lump_modes(low, high, count, r)
    return struck(seconds, modes, lives_of(modes, hold, loss), push(0.05, contact, r, 2, 0.006), r, tilt, 0.4)


def _early(spread=0.03, lean=1.6):
    """Moments that crowd at the start."""
    return lambda r: lambda count: np.clip(r.exponential(spread, count) * lean, 0, 1)


# --- blades in the air ----------------------------------------------------------------------


def swing_light(r):
    way = r.choice((-1, 1))
    long = r.uniform(0.36, 0.44)
    air = swung(long, r.uniform(44, 52), 0.0062, 0.95, r, 0.42, 0.55, way)
    low = swung(long * 0.95, r.uniform(24, 29), 0.021, 0.8, r, 0.45, 0.25, way * 0.7)
    hiss = shaped(swung(long * 0.8, 58, 0.0035, 1.0, r, 0.46, 0.9, way * 1.2), between(3500, 16000))
    sleeve = cloth(0.42, [(0.0, 0.05, 0.6), (long * 0.55, 0.05, 1.0)], r, 300, 5000)
    ring = _steel(r, 0.5, 4.2, 730, 22, 0.0016, tilt=1.0)
    x = layered((0, 0, air), (-7, 0.005, low), (-9, 0.03, hiss), (-17, 0, sleeve), (-31, long * 0.36, ring))
    return halved(grounded(driven(toned(x, AIR), 2.5), r))


def swing_heavy(r):
    way = r.choice((-1, 1))
    long = r.uniform(0.54, 0.64)
    air = swung(long, r.uniform(40, 46), 0.0095, 1.1, r, 0.48, 0.6, way)
    low = swung(long, r.uniform(26, 30), 0.036, 1.0, r, 0.5, 0.2, way * 0.6)
    hiss = shaped(swung(long * 0.8, 55, 0.004, 1.1, r, 0.5, 0.9, way * 1.2), between(3000, 15000))
    sleeve = cloth(0.6, [(0.0, 0.07, 0.8), (long * 0.5, 0.06, 1.0), (long * 0.8, 0.05, 0.6)], r, 220, 4500)
    ring = _steel(r, 0.7, 3.4, 610, 14, 0.0014, tilt=1.0)
    x = layered((0, 0, air), (-3, 0.01, low), (-9, 0.06, hiss), (-16, 0, sleeve), (-29, long * 0.42, ring))
    return halved(grounded(driven(toned(x, GREAT_AIR), 4), r))


def _saw(r, long, idle, top, end, teeth=5.0):
    # It runs on after the swing, slower and slower.
    return engine(long * 1.35, [(0, idle), (long * 0.42, top), (long * 0.6, top * 0.95), (long * 1.35, end * 0.8)], r, teeth,
                  [(0, 0.05), (long * 0.12, 0.4), (long * 0.45, 1), (long * 0.62, 0.8), (long * 1.35, 0.5)])


def saw_swing(r):
    way = r.choice((-1, 1))
    long = r.uniform(0.56, 0.66)
    air = swung(long, r.uniform(36, 42), 0.012, 1.2, r, 0.48, 0.5, way)
    low = swung(long, r.uniform(24, 28), 0.045, 1.1, r, 0.5, 0.2, way * 0.6)
    k = r.uniform(0.94, 1.06)
    motor = let_go(driven(_saw(r, long + 0.1, 62 * k, 148 * k, 70 * k), 7), long * 0.55, 0.75)
    x = layered((0, 0, air), (-3, 0.01, low), (-10, 0, motor), (-17, 0, cloth(0.6, [(0, 0.07, 0.7), (long * 0.55, 0.06, 1)], r, 220, 4200)))
    return halved(grounded(driven(toned(x, SAW_AIR), 4), r))


def saw_swing_heavy(r):
    way = r.choice((-1, 1))
    long = r.uniform(0.76, 0.88)
    air = swung(long, r.uniform(38, 44), 0.013, 1.3, r, 0.52, 0.5, way)
    low = swung(long, r.uniform(26, 30), 0.055, 1.2, r, 0.54, 0.2, way * 0.6)
    k = r.uniform(0.94, 1.06)
    motor = let_go(driven(_saw(r, long + 0.12, 55 * k, 176 * k, 62 * k, 6.0), 9), long * 0.58, 0.9)
    x = layered((0, 0, air), (-1.5, 0.01, low), (-8, 0, motor), (-16, 0, cloth(0.8, [(0, 0.08, 0.8), (long * 0.6, 0.07, 1)], r, 200, 4000)))
    return halved(grounded(driven(toned(x, SAW_AIR), 5), r))


# --- blows ------------------------------------------------------------------------------------


def _cut(r, size, low):
    """What a blade does to a padded, plated body: a sharp front, the plate, the padding under it,
    the weight, torn threads, and splinters. `size` is 1 for a quick cut."""
    k = r.uniform(0.92, 1.08)
    front = cloud(0.05, 1200, 16000, 0.03, r, 0.00005, 0.5, 0.35, 0.35, 1.5)
    plate = _bulk(r, 0.5, 420 * k, 7000, 46, 26 / size, 0.011, 0.0007, -3)
    pad = cloud(0.6 * size, 220, 5200, 0.2 * size, r, 0.0009, -1.5, 0.6, 0.6, 3)
    tear = cloud(0.7 * size, 1500, 13000, 0.42 * size, r, 0.002, -1.5, 1.0, 0.95, 5, start=0.012)
    deep = weight(0.7 * size, [low * k, low * 1.62 * k, low * 2.35 * k], 0.24 * size, r, 0.006)
    bits = debris(0.5 * size, int(70 * size), 1400, 9500, r, lambda n: np.clip(0.02 + r.exponential(0.12, n), 0, 1), 0.006)
    return front, plate, pad, tear, deep, bits


def hit_light(r):
    front, plate, pad, tear, deep, bits = _cut(r, 1.0, 92)
    ring = _steel(r, 0.7, 4.2, 730, 17, 0.0018, 0.0002, 4)
    body = layered((-3, 0, front), (0, 0.0002, plate), (0, 0.0006, pad), (-7, 0.0005, deep))
    x = layered((6, 0, front), (0, 0, driven(body, 8)), (-9, 0.003, tear), (-3, 0.0005, ring), (-15, 0.012, bits))
    return halved(grounded(driven(toned(x, CUT), 3), r))


def hit_heavy(r):
    front, plate, pad, tear, deep, bits = _cut(r, 1.5, 58)
    ring = _steel(r, 1.1, 3.4, 610, 10, 0.0015, 0.0003, 5)
    second = cloud(0.3, 200, 5000, 0.12, r, 0.003, -2, 0.5, 0.6)
    body = layered((-3, 0, front), (0, 0.0003, plate), (0, 0.0008, pad), (-4, 0.0008, deep), (-9, r.uniform(0.045, 0.06), second))
    x = layered((7, 0, front), (0, 0, driven(body, 9)), (-8, 0.004, tear), (-3, 0.0005, ring), (-14, 0.02, bits))
    return halved(grounded(driven(toned(x, GREAT_CUT), 3), r))


def _bite(r, long, pace):
    """Teeth that catch and tear: the motor is held back, then runs free."""
    k = r.uniform(0.94, 1.06)
    course = [(0, pace * k), (long * 0.25, pace * 0.62 * k), (long * 0.6, pace * 0.8 * k), (long * 1.6, pace * 0.9 * k)]
    return let_go(driven(engine(long * 1.6, course, r, 9.0, [(0, 1), (long * 0.5, 0.75), (long * 1.6, 0.5)]), 12), long * 0.35, long * 1.7)


def saw_hit(r):
    front, plate, pad, tear, deep, bits = _cut(r, 1.2, 70)
    bite = _bite(r, r.uniform(0.3, 0.36), 120)
    body = layered((-3, 0, front), (0, 0.0003, plate), (0, 0.0007, pad), (-6, 0.0006, deep))
    x = layered((7, 0, front), (0, 0, driven(body, 8)), (-9, 0.006, bite), (-8, 0.003, tear), (-13, 0.02, bits), (-18, 0.001, _steel(r, 0.7, 2.9, 420, 20, 0.002)))
    return halved(grounded(driven(toned(x, CUT), 4), r))


def saw_hit_heavy(r):
    front, plate, pad, tear, deep, bits = _cut(r, 1.8, 47)
    bite = _bite(r, r.uniform(0.5, 0.58), 105)
    body = layered((-3, 0, front), (0, 0.0004, plate), (0, 0.0009, pad), (-4, 0.0009, deep))
    x = layered((8, 0, front), (0, 0, driven(body, 9)), (-8, 0.008, bite), (-7, 0.004, tear), (-13, 0.03, bits), (-17, 0.001, _steel(r, 1.0, 2.6, 380, 13, 0.0018)))
    return halved(grounded(driven(toned(x, GREAT_CUT), 4), r))


def fang_hit(r):
    """A Masked soldier's blade on the player. Duller, and in one place: mono."""
    front, plate, pad, tear, deep, bits = _cut(r, 0.95, 78)
    body = layered((-3, 0, front), (0, 0.0005, plate), (0, 0.001, pad), (-5, 0.0008, deep))
    x = layered((1, 0, front), (0, 0, driven(body, 8)), (-14, 0.004, tear), (-17, 0.012, bits), (-20, 0.001, _steel(r, 0.5, 3.1, 520, 30, 0.004)))
    return shaped_low(halved(grounded(driven(toned(x, MASKED_CUT), 3), r)).mean(0), 5200)


def shaped_low(x, edge):
    f = np.fft.rfftfreq(len(x), 1 / 48000)
    return np.fft.irfft(np.fft.rfft(x) / np.sqrt(1 + (f / edge) ** 3), len(x))


# --- guns -------------------------------------------------------------------------------------


def _metal_part(r, low, high, count, hold, contact=0.0002):
    modes = lump_modes(low, high, count, r)
    return struck(0.16, modes, lives_of(modes, hold, 0.006), push(0.05, contact, r, 4, 0.002), r, 0, 0.7)


def _shot(r, length, size, low, slide):
    """The blast, the gas behind it, its weight, the ground's answer, and the gun's own parts. The
    parts start before the blast is over and end after it."""
    k = r.uniform(0.95, 1.05)
    bang = blast(0.12, length * k, r)
    crack = cloud(0.08, 1800, 17000, 0.03, r, 0.0001, 0, 0.25, 0.4, 1.5)
    gas = cloud(0.7 * size, 260, 12000, 0.34 * size, r, 0.0005, -1.5, 0.6, 0.6, 3)
    deep = weight(0.5 * size, [low * k, low * 1.7 * k], 0.2 * size, r, 0.002, 0.8)
    core = driven(layered((-2, 0, bang), (-2, 0, crack), (0, 0.0004, gas), (-7, 0.001, deep)), 9)
    # A charge leaves these guns, not only gas: a crackle that thins out.
    spark = debris(0.3 * size, int(60 * size), 2600, 14000, r, lambda n: np.clip(r.exponential(0.2, n), 0, 1), 0.0025)
    smoke = cloud(0.9 * size, 300, 7000, 0.75 * size, r, 0.02, -4, 0.6, 1.0, 5)
    back, home = slide * r.uniform(0.94, 1.06), slide * r.uniform(2.1, 2.4)
    return [(0, 0, core), (5, 0, crack), (-1, 0, shaped(bang, between(500, 20000, 1))), (-17, 0.004, spark), (-19, 0.015, smoke),
            (-17, back, _metal_part(r, 900, 8000, 26, 90)), (-15, home, _metal_part(r, 600, 6500, 30, 70)), (-20, home, _bulk(r, 0.2, 180, 1200, 14, 70, 0.02, 0.0012))]


def pistol_shot(r):
    x = layered(*_shot(r, 0.0011, 0.85, 105, 0.034))
    return halved(grounded(driven(toned(x, SHOT), 4), r, share=0.6, dull=5000))


def rifle_shot(r):
    # Eleven of these a second: the front carries it, and the rest makes room for the next.
    x = layered(*_shot(r, 0.0009, 0.55, 125, 0.024))
    return halved(grounded(driven(toned(x, SHOT), 4), r, share=0.6, dull=5000))


def sniper_shot(r):
    parts = _shot(r, 0.0021, 1.7, 52, 0.05)
    # A bullet faster than sound drags a crack of its own: a quick rise, a fall, and a rise.
    n = np.zeros((2, int(0.02 * RATE)))
    wide = int(0.00032 * RATE)
    n[:, :wide] = np.linspace(1, -1, wide)
    snap = shaped(n, between(500, 20000, 1))
    late = r.uniform(0.4, 0.44)
    bolt = [(-15, late, _metal_part(r, 420, 5000, 34, 45, 0.0004)), (-14, late, _bulk(r, 0.3, 130, 900, 16, 50, 0.02, 0.002)), (-19, late + 0.11, _metal_part(r, 900, 7500, 26, 60)),
            (-24, late - 0.09, cloud(0.12, 1500, 9000, 0.3, r, 0.03, 0, 0.3, 0.6, 4))]
    x = layered(*parts, (0, 0.0004, snap), *bolt)
    return halved(grounded(driven(toned(x, GREAT_SHOT), 5), r, share=0.6, dull=5000))


# --- feet and body ------------------------------------------------------------------------------


def _tread(r, long, heel=0.42):
    """Moments of a foot's pressure: the heel, then the ball, and a little as it leaves."""
    def when(count):
        kind = r.random(count)
        return np.clip(np.where(kind < heel, np.abs(r.normal(0.02, 0.05, count)), np.where(kind < 0.88, r.normal(0.42, 0.12, count), r.normal(0.78, 0.07, count))), 0, 1)
    return when


def step_grass(r):
    long = r.uniform(0.3, 0.36)
    soil = _bulk(r, 0.3, 55, 420, 12, 55, 0.05, r.uniform(0.007, 0.011), -4)
    toe = _bulk(r, 0.25, 80, 600, 12, 70, 0.05, r.uniform(0.006, 0.009), -4)
    stalks = debris(long, int(r.uniform(150, 210)), 900, 9000, r, _tread(r, long), 0.0035, 2.6, 0.7)
    wet = debris(long, 40, 350, 1600, r, _tread(r, long), 0.009, 2.4, 0.5, 0.35)
    brush = cloth(long, [(0.0, 0.03, 1.0), (long * 0.36, 0.045, 0.9), (long * 0.7, 0.03, 0.45)], r, 1400, 10000, 0.7, 0.8)
    x = layered((-9, 0, soil), (-13, long * 0.36, toe), (-3, 0.002, stalks), (-7, 0.004, wet), (-6, 0.0, brush), (-15, 0.02, cloth(0.3, [(0, 0.05, 1)], r, 200, 2500)))
    x = let_go(x, long * 0.6, 0.3)
    return halved(grounded(driven(toned(x, GRASS), 3), r, 0.1, share=0.25))


def step_rock(r):
    gap = r.uniform(0.075, 0.115)
    def contact(level, at, hard):
        sole = _bulk(r, 0.2, 130, 1500, 22, 95, 0.03, 0.0011 / hard, -3)
        face = struck(0.1, lump_modes(900, 9000, 26, r), r.uniform(0.012, 0.04, 26), push(0.05, 0.0004 / hard, r, 5, 0.0025), r, -2, 0.8)
        snap = cloud(0.06, 1500, 12000, 0.03, r, 0.0003, -2, 0.3, 0.5)
        return [(level - 3, at, sole), (level - 3, at, face), (level - 5, at, snap)]
    deep = weight(0.2, [r.uniform(72, 88), r.uniform(120, 145)], 0.09, r, 0.003, 0.15)
    scuff = cloth(0.24, [(0.012, 0.03, 0.6), (gap + 0.01, 0.045, 1.0)], r, 1800, 11000, 0.8, 0.7)
    grit = debris(0.34, int(r.uniform(40, 70)), 1800, 11000, r, _tread(r, 0.3), 0.0025, 1.9, 0.9)
    x = layered(*contact(0, 0, 1.0), *contact(-6, gap, 0.8), (-9, 0.001, deep), (-14, 0, scuff), (-11, 0.003, grit))
    return halved(grounded(driven(toned(x, STONE), 4), r, 0.1, share=0.35, dull=8000))


def dodge(r):
    long = r.uniform(0.44, 0.52)
    flaps = [(0.0, 0.035, 1.0), (0.07 * r.uniform(0.9, 1.1), 0.03, 0.8), (0.135, 0.032, 0.65), (0.21, 0.04, 0.5), (0.31, 0.05, 0.35)]
    coat = cloth(long + 0.08, flaps, r, 260, 6500, 0.7, 0.95)
    rush = swung(long, r.uniform(17, 21), 0.03, 0.9, r, 0.3, 0.9, 0.5, 1.6)
    thin = swung(long, r.uniform(26, 32), 0.012, 0.9, r, 0.32, 0.8, 0.9, 1.8)
    kick = _bulk(r, 0.25, 65, 500, 14, 60, 0.05, 0.006, -4)
    scrape = cloth(0.2, [(0.0, 0.03, 1.0)], r, 1200, 8000, 0.8, 0.6)
    x = layered((0, 0.01, rush), (-5, 0.01, thin), (-3, 0, coat), (-7, 0, kick), (-13, 0, scrape))
    return halved(grounded(driven(toned(widened(x, 1.3), COAT), 3), r))


# --- the land's answers -------------------------------------------------------------------------


def _answered(land):
    def tail(r):
        shot = driven(layered((0, 0, blast(0.1, 0.0016, r)), (-6, 0, cloud(0.15, 200, 9000, 0.12, r, 0.0005, -3))), 6)
        x = convolved(answer(land, r), shot.mean(0, keepdims=True))
        return halved(x)
    return tail


# Loudest 400 ms, in LUFS.
TAIL_LEVELS = {"open": -38, "snow": -39, "wood": -34, "street": -32, "canyon": -33, "indoors": -30}


def lands():
    return {land: _answered(land) for land in ("open", "snow", "wood", "street", "canyon", "indoors")}
