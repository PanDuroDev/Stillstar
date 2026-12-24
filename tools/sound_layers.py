"""The layered sounds: the player's blades, guns, steps, and dodge, the blow of a Masked blade,
and the answers of the lands. sound_physics.py and sound_parts.py hold the parts.

A recipe takes a random generator and returns stems and a bus. Stems are {name: (level in dB, 48 kHz
stereo, chain)}: each is a track of its own in SoundCraft with its own chain, and the bus chain runs
over their sum. The targets the sounds are measured against stand in docs/sound.md.
"""

from __future__ import annotations

import numpy as np

import sound_parts as parts
from sound_physics import (
    answer, between, blade_modes, blast, cloth, cloud, convolved, debris, driven, engine, halved, layered,
    let_go, lives_of, lump_modes, push, shaped, struck, swung, weight,
)

RATE = parts.RATE


# --- mixing -----------------------------------------------------------------------------------


def _normal(x):
    return x / (np.abs(x).max() + 1e-12)


def _both(x):
    """One signal for both ears."""
    return np.stack([x, x])


def _half(x):
    """From the 96 kHz of sound_physics to the 48 kHz of the files."""
    return _normal(halved(x))


def _late(x, seconds):
    return np.pad(x, ((0, 0), (int(seconds * RATE), 0)))


def _stack(*layers):
    """Layers are (level in dB, start in seconds, stereo samples)."""
    out = np.zeros((2, max(int(start * RATE) + x.shape[-1] for _, start, x in layers)))
    for loud, start, x in layers:
        first = int(start * RATE)
        out[:, first:first + x.shape[-1]] += _normal(x) * 10 ** (loud / 20)
    return _normal(out)


def _wide(x, share):
    """The difference between the ears, scaled: 0 is mono, 1 leaves it as it is."""
    middle, side = x.mean(0), (x[0] - x[1]) / 2 * share
    return np.stack([middle + side, middle - side])


def _eq(**bands):
    return ("eq_7band", {name: float(value) for name, value in bands.items()})


def _drive(drive, mix=100, bias=0):
    return ("saturator", {"drive": drive, "mix": mix, "bias": bias})


def _squeeze(threshold, ratio, attack, release, mix=100):
    return ("compressor", {"threshold": threshold, "ratio": ratio, "attack": attack, "release": release, "mix": mix})


def _above(edge, slope=1):
    return _eq(hpf_on=1, hpf_freq=edge, hpf_slope=slope)


FRONT = [_above(200, 2), _eq(high_mid_freq=3600, high_mid_gain=4, high_shelf_freq=8000, high_shelf_gain=3), _drive(6)]
BODY = [_eq(hpf_on=1, hpf_freq=35, low_mid_freq=380, low_mid_gain=-3, low_mid_q=0.8), _drive(9, 80, 15), _squeeze(-20, 3, 12, 90)]
SIDE = [_above(700), _eq(high_mid_freq=3400, high_mid_gain=2)]


def _bus(low, presence, top, drive, attack, ratio=2.5):
    """Over all stems. The slow attack lets the front through before the compressor holds the rest."""
    return [_eq(low_shelf_freq=120, low_shelf_gain=low, high_mid_freq=3400, high_mid_gain=presence, high_shelf_freq=7500, high_shelf_gain=top),
            _drive(drive), _squeeze(-16, ratio, attack, 110, 85)]


# --- shared bodies ------------------------------------------------------------------------------


def _steel(r, seconds, first, twist, hold, loss, contact=0.00022, chatter=3, top=15000, tilt=-2.0):
    modes = blade_modes(first * r.uniform(0.94, 1.06), twist * r.uniform(0.93, 1.07), r, top)
    return struck(seconds, modes, lives_of(modes, hold, loss), push(0.05, contact, r, chatter, 0.003), r, tilt, 0.85)


def _bulk(r, seconds, low, high, count, hold, loss, contact, tilt=-5.0):
    modes = lump_modes(low, high, count, r)
    return struck(seconds, modes, lives_of(modes, hold, loss), push(0.05, contact, r, 2, 0.006), r, tilt, 0.4)


def _metal_part(r, low, high, count, hold, contact=0.0002):
    modes = lump_modes(low, high, count, r)
    return struck(0.16, modes, lives_of(modes, hold, 0.006), push(0.05, contact, r, 4, 0.002), r, 0, 0.7)


def _tread(r, long, heel=0.42):
    """Moments of a foot's pressure: the heel, then the ball, and a little as it leaves."""
    def when(count):
        kind = r.random(count)
        return np.clip(np.where(kind < heel, np.abs(r.normal(0.02, 0.05, count)), np.where(kind < 0.88, r.normal(0.42, 0.12, count), r.normal(0.78, 0.07, count))), 0, 1)
    return when


def _saw(r, long, idle, top, end, teeth=5.0):
    # It runs on after the swing, slower and slower.
    return engine(long * 1.35, [(0, idle), (long * 0.42, top), (long * 0.6, top * 0.95), (long * 1.35, end * 0.8)], r, teeth,
                  [(0, 0.05), (long * 0.12, 0.4), (long * 0.45, 1), (long * 0.62, 0.8), (long * 1.35, 0.5)])


def _bite(r, long, pace):
    """Teeth that catch and tear: the motor is held back, then runs free."""
    k = r.uniform(0.94, 1.06)
    course = [(0, pace * k), (long * 0.25, pace * 0.62 * k), (long * 0.6, pace * 0.8 * k), (long * 1.6, pace * 0.9 * k)]
    return let_go(driven(engine(long * 1.6, course, r, 9.0, [(0, 1), (long * 0.5, 0.75), (long * 1.6, 0.5)]), 12), long * 0.35, long * 1.7)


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


def _bar(pitch, seconds, r):
    """The few clear overtones of a struck bar, quiet under the noise of a blow."""
    t = parts.span(seconds)
    out = np.zeros_like(t)
    for ratio in parts.BAR:
        f = pitch * ratio * r.uniform(0.99, 1.01)
        if f > RATE * 0.42:
            continue
        for twin in (0.997, 1.003):
            out += r.uniform(0.7, 1.0) * ratio ** -0.8 * np.sin(parts.TAU * f * twin * t + r.uniform(0, parts.TAU)) * parts.decay(t, seconds * ratio ** -0.6)
    return out / (np.abs(out).max() + 1e-9)


# --- blades in the air ----------------------------------------------------------------------


def _swing(r, long, speed, edge, low_edge, hiss_level, low_level, peak, motor=None):
    way = r.choice((-1, 1))
    core = _both(parts.whoosh(long, speed * r.uniform(0.94, 1.06), edge, r, peak, 0.45))
    air = _half(swung(long, speed * 1.1, edge, 1.0, r, peak, 0.6, way, 2.0))
    low = _half(swung(long, speed * 0.62, low_edge, 0.9, r, peak + 0.03, 0.2, way * 0.6))
    hiss = _half(shaped(swung(long * 0.85, 56, 0.004, 1.0, r, peak + 0.03, 0.9, way * 1.2), between(3000, 15000)))
    sleeve = _half(cloth(long + 0.12, [(0, 0.04, 0.7), (long * 0.55, 0.05, 1)], r, 260, 5000))
    stems = {
        "core": (0, core, [_eq(hpf_on=1, hpf_freq=60, low_mid_freq=380, low_mid_gain=-2, high_mid_freq=2800, high_mid_gain=4), _drive(2)]),
        "air": (0, _wide(air, 1.15), [_above(300), _drive(1)]),
        "low": (low_level, _wide(low, 0.5), [_above(45), _drive(6)]),
        "hiss": (hiss_level, _late(hiss, 0.01), [_above(2500)]),
        "sleeve": (-16, sleeve, []),
    }
    if motor is not None:
        stems["motor"] = motor
    return stems


def swing_light(r):
    return _swing(r, r.uniform(0.25, 0.29), 44, 0.0055, 0.02, -11, -9, 0.4), _bus(-2, 3, 1, 1, 30, 1.6)


def swing_heavy(r):
    return _swing(r, r.uniform(0.42, 0.47), 34, 0.0115, 0.038, -8, -5, 0.46), _bus(0, 4, 2, 1, 40, 1.6)


def _teeth(r, long, top, loud):
    """The saw's motor beside its swing."""
    k = r.uniform(0.95, 1.05)
    x = let_go(driven(_saw(r, long + 0.1, 60 * k, top * k, 68 * k), 7), long * 0.6, 0.7)
    return (loud, _wide(_half(x), 0.6), [_above(80), _eq(low_mid_freq=300, low_mid_gain=-5, low_mid_q=0.7, high_mid_freq=2600, high_mid_gain=6), _drive(5)])


def saw_swing(r):
    long = r.uniform(0.44, 0.5)
    motor = _teeth(r, long, 150, -6)
    return _swing(r, long, 33, 0.013, 0.044, -9, -4, 0.46, motor), _bus(-1, 4, 2, 2, 40, 1.6)


def saw_swing_heavy(r):
    long = r.uniform(0.6, 0.68)
    motor = _teeth(r, long, 176, -4)
    return _swing(r, long, 35, 0.015, 0.055, -8, -4, 0.5, motor), _bus(-1, 4, 2, 2, 45, 1.6)


# --- blows ------------------------------------------------------------------------------------


def _hit(r, size, low, ring_pitch, ring_level, start=330, bite=None):
    """`size` is 1 for a quick cut. The front says when, the body how heavy, the ring what with."""
    k = r.uniform(0.93, 1.07)
    edge, plate, pad, tear, deep, bits = _cut(r, size, low)
    front = _stack((0, 0, _both(parts.burst(2200, 13000, 0.028 * size ** 0.5, r, 0.0001))), (-2, 0, _wide(_half(edge), 0.4)),
                   (-7, 0, _both(parts.burst(900, 3000, 0.03, r, 0.0002))))
    body = _stack((0, 0, _both(parts.thump(start * k, low * 1.05, 0.013 * size, 0.17 * size))), (1, 0.0008, _both(parts.burst(170, 900, 0.1 * size, r, 0.0006))),
                  (-3, 0.0005, _wide(_half(pad), 0.7)), (-5, 0.0003, _wide(_half(plate), 0.3)), (-5, 0.001, _half(deep)))
    steel = _half(_steel(r, 0.75 * size, 4.0 / size ** 0.4, 700 / size ** 0.4, 14, 0.0017, 0.0002, 4))
    ring = _stack((0, 0, steel), (-6, 0.001, _both(_bar(ring_pitch * k, 0.4 * size, r))))
    side = _stack((0, 0.003, _half(tear)), (-5, 0.012, _half(bits)))
    stems = {
        "front": (3, front, FRONT),
        "body": (1.5, body, BODY),
        "ring": (ring_level, _wide(ring, 1.3), [_above(900), _eq(high_mid_freq=5200, high_mid_gain=3)]),
        "side": (-5, side, SIDE),
    }
    if bite is not None:
        stems["bite"] = bite
    return stems


def hit_light(r):
    return _hit(r, 1.0, 92, 1850, -8), _bus(-1, 3, 2, 4, 15)


def hit_heavy(r):
    return _hit(r, 1.6, 56, 1020, -8, 290), _bus(2, 2, 1, 4, 22)


def _torn(r, long, pace, loud):
    return (loud, _late(_wide(_half(_bite(r, long, pace)), 0.6), 0.008),
            [_above(160), _eq(low_mid_freq=330, low_mid_gain=-6, low_mid_q=0.7, high_mid_freq=2600, high_mid_gain=6), _drive(4)])


def saw_hit(r):
    bite = _torn(r, 0.33, 120, -5)
    return _hit(r, 1.25, 70, 1300, -12, 300, bite), _bus(0, 4, 2, 4, 20)


def saw_hit_heavy(r):
    bite = _torn(r, 0.54, 105, -4)
    return _hit(r, 1.9, 48, 900, -12, 270, bite), _bus(3, 4, 2, 4, 28)


def fang_hit(r):
    """A Masked soldier's blade on the player. Duller, and in one place: mono."""
    stems = {name: (loud, _wide(x, 0), chain) for name, (loud, x, chain) in _hit(r, 0.9, 84, 1400, -16, 260).items()}
    stems["side"] = (-15, *stems["side"][1:])
    return stems, _bus(0, 0, -3, 5, 15) + [_eq(lpf_on=1, lpf_freq=6500, lpf_slope=1)]


# --- guns -------------------------------------------------------------------------------------


def _charge(r, start, seconds):
    """What leaves these guns besides gas: a falling tone, torn by noise until no clean sweep is left."""
    t = parts.span(seconds)
    phase = parts.TAU * np.cumsum(480 + (start - 480) * np.exp(-5 * t / seconds)) / RATE
    tone = np.sin(phase + 2.6 * np.exp(-2 * t / seconds) * np.sin(phase * 1.5)) * parts.decay(t, seconds * 1.4)
    return tone * (0.35 + 0.65 * _normal(parts.band(len(t), 200, 2500, r)))


def _shot(r, size, low, start, charge, slide):
    """The blast, the gas behind it, its weight, and the gun's own parts, which end after the blast."""
    k = r.uniform(0.96, 1.04)
    bang = _half(blast(0.12, 0.0008 + 0.0007 * size, r))
    crack = _half(cloud(0.08, 1800, 17000, 0.03, r, 0.0001, 0, 0.25, 0.4, 1.5))
    gas = _half(cloud(0.6 * size, 300, 12000, 0.28 * size, r, 0.0005, -1.5, 0.6, 0.6, 3))
    smoke = _half(cloud(0.8 * size, 300, 7000, 0.6 * size, r, 0.02, -4, 0.6, 1, 5))
    spark = _half(debris(0.3 * size, int(60 * size), 2600, 14000, r, lambda n: np.clip(r.exponential(0.2, n), 0, 1), 0.0025))
    front = _stack((0, 0, _both(parts.burst(1800, 14000, 0.026, r, 0.0001))), (0, 0, _wide(crack, 0.4)),
                   (-3, 0, halved(shaped(np.repeat(blast(0.05, 0.0009, r)[:1], 2, 0), between(500, 20000, 1)))))
    body = _stack((0, 0, _wide(bang, 0.2)), (0, 0.0005, _both(parts.burst(350, 3000, 0.09 * size, r, 0.0003))),
                  (0, 0.0003, _both(parts.thump(start * k, low, 0.016 * size ** 0.6, 0.17 * size))),
                  (-6, 0.001, _half(weight(0.4 * size, [low * k, low * 1.7 * k], 0.18 * size, r, 0.002, 0.6))))
    discharge = _both(_charge(r, charge * k, 0.12 * size))
    metal = _stack((0, slide * k, _half(_metal_part(r, 900, 8000, 26, 90))), (1, slide * 2.2 * k, _half(_metal_part(r, 600, 6500, 30, 70))))
    return {
        "front": (4, front, FRONT),
        "body": (2, body, BODY),
        "gas": (-3, _wide(_stack((0, 0.0006, gas), (-13, 0.012, smoke)), 1.3), [_above(260), _eq(high_mid_freq=3000, high_mid_gain=2), _drive(4)]),
        "charge": (-13, _stack((0, 0.002, discharge), (-2, 0.004, spark)), [_above(900)]),
        "parts": (-13, metal, [_above(500)]),
    }


def pistol_shot(r):
    return _shot(r, 0.8, 66, 240, 4600, 0.038), _bus(-1, 3, 2, 5, 10, 3)


def rifle_shot(r):
    # Eleven of these a second: the front carries it, and the rest makes room for the next.
    return _shot(r, 0.52, 84, 250, 4800, 0.024), _bus(-1, 3, 2, 5, 8, 3)


def sniper_shot(r):
    stems = _shot(r, 1.6, 40, 210, 5400, 0.05)
    late = r.uniform(0.4, 0.44)
    bolt = _stack((0, late, _half(_metal_part(r, 420, 5000, 34, 45, 0.0004))), (-1, late, _half(_bulk(r, 0.3, 130, 900, 16, 50, 0.02, 0.002))),
                  (-4, late + 0.11, _half(_metal_part(r, 900, 7500, 26, 60))))
    stems["bolt"] = (-11, bolt, [_above(100)])
    return stems, _bus(1, 3, 2, 6, 18, 3)


# --- feet and body ------------------------------------------------------------------------------


def step_grass(r):
    long = r.uniform(0.24, 0.28)
    tread = _tread(r, long)
    foot = _stack((0, 0, _both(parts.thump(130, 72, 0.018, 0.09, 0.003))), (-3, 0, _half(_bulk(r, 0.25, 60, 420, 12, 60, 0.05, 0.008, -4))),
                  (-9, long * 0.38, _half(_bulk(r, 0.2, 80, 600, 12, 75, 0.05, 0.007, -4))))
    blades = _stack((0, 0.001, _half(debris(long, 190, 1100, 9500, r, tread, 0.0032, 2.6, 0.6))),
                    (-3, 0, _half(cloth(long, [(0, 0.022, 1), (long * 0.38, 0.035, 0.8)], r, 1500, 10000, 0.7, 0.7))),
                    (-8, 0.003, _half(debris(long, 40, 350, 1600, r, tread, 0.008, 2.4, 0.5, 0.3))))
    return {
        "foot": (-8, foot, [_above(50), _drive(3)]),
        "blades": (2, _wide(blades, 0.85), [_above(400), _eq(high_shelf_freq=6500, high_shelf_gain=-5), _drive(3)]),
    }, [_eq(high_mid_freq=4200, high_mid_gain=1), _squeeze(-16, 2, 10, 70)]


def step_rock(r):
    gap = r.uniform(0.07, 0.1)

    def click(hard):
        return _half(struck(0.1, lump_modes(900, 9000, 26, r), r.uniform(0.012, 0.035, 26), push(0.05, 0.0004 / hard, r, 5, 0.0025), r, -2, 0.7))

    foot = _stack((0, 0, _both(parts.thump(215, 115, 0.01, 0.07))), (-1, 0, _half(_bulk(r, 0.2, 150, 1500, 22, 100, 0.03, 0.001, -3))),
                  (-8, gap, _half(_bulk(r, 0.15, 180, 1800, 20, 110, 0.03, 0.0013, -3))))
    tick = _stack((0, 0, click(1)), (0, 0, _both(parts.burst(1200, 9000, 0.022, r, 0.0002))), (-7, gap, click(0.8)))
    grit = _stack((0, 0.002, _half(debris(0.26, 50, 1800, 11000, r, _tread(r, 0.26), 0.0025, 1.9, 0.8))),
                  (-4, gap, _half(cloth(0.18, [(0, 0.035, 1)], r, 1800, 11000, 0.8, 0.7))))
    return {
        "foot": (-5, _wide(foot, 0.6), [_above(60), _drive(3)]),
        "tick": (2, _wide(tick, 1.1), [_above(500), _drive(3)]),
        "grit": (-6, grit, [_above(1200)]),
    }, [_squeeze(-16, 2, 8, 70)]


def dodge(r):
    long = r.uniform(0.3, 0.35)
    way = r.choice((-1, 1))
    core = _both(parts.whoosh(long, 28, 0.0105, r, 0.28, 0.7))
    rush = _half(swung(long * 1.15, 30, 0.014, 0.9, r, 0.28, 0.9, way * 0.7, 1.6))
    low = _both(parts.whoosh(long * 0.9, 18, 0.028, r, 0.3, 0.3))
    coat = _half(cloth(long + 0.15, [(0, 0.03, 1), (0.06, 0.028, 0.8), (0.13, 0.035, 0.6), (0.22, 0.045, 0.4)], r, 280, 6500, 0.7, 0.9))
    kick = _stack((0, 0, _both(parts.thump(170, 78, 0.018, 0.1))), (-3, 0, _half(_bulk(r, 0.2, 70, 500, 14, 65, 0.05, 0.005, -4))))
    return {
        "core": (0, core, [_above(80), _drive(4)]),
        "rush": (1, _wide(rush, 1.1), [_above(250), _drive(1)]),
        "low": (-6, low, [_above(45)]),
        "coat": (-3, coat, [_above(300)]),
        "kick": (-9, kick, [_drive(5)]),
    }, _bus(-2, 3, 3, 1, 30, 1.6)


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
