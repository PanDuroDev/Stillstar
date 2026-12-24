"""The small parts that both tools/build_sounds.py and tools/sound_layers.py make sounds from, in mono at 48 kHz.

Nothing here is a clean tone that holds or slides: single sine waves are how old game machines
sounded. A pitch always comes with neighbours, noise, or a body around it.
"""

from __future__ import annotations

import numpy as np

RATE = 48000
TAU = 2 * np.pi

# Overtones of a free bar, which a struck blade or plate follows.
BAR = (1.0, 2.756, 5.404, 8.933, 13.34)
# A small bell.
BELL = (1.0, 2.0, 3.01, 4.17, 5.43)

# Wood, and thin glass or porcelain.
WOOD = (1, 2.57, 4.64, 6.9)
GLASS = (1.0, 2.32, 4.25, 6.63)

def span(seconds):
    return np.arange(int(seconds * RATE)) / RATE


def decay(t, seconds, attack=0.0008):
    """Falls by 60 dB in `seconds`."""
    return np.minimum(t / attack, 1.0) * 10 ** (-3 * t / seconds)


def band(count, low, high, rng, rate=RATE, slope=3):
    """Noise between two frequencies. It repeats without a seam."""
    spectrum = np.fft.rfft(rng.standard_normal(count))
    f = np.maximum(np.fft.rfftfreq(count, 1 / rate), 1e-3)
    spectrum *= 1 / np.sqrt((1 + (low / f) ** (2 * slope)) * (1 + (f / high) ** (2 * slope)))
    out = np.fft.irfft(spectrum, count)
    return out / (np.abs(out).max() + 1e-9)


def burst(low, high, seconds, rng, attack=0.0005):
    """A short noise that darkens as it fades. One colour throughout would sound like a small room."""
    t = span(seconds)
    edges = np.geomspace(low, high, 4)
    out = np.zeros_like(t)
    for index, share in enumerate((1.0, 0.62, 0.36)):
        out += band(len(t), edges[index], edges[index + 1], rng) * decay(t, seconds * share, attack)
    return out / (np.abs(out).max() + 1e-9)


def thump(start, end, fall, seconds, attack=0.001):
    """A drum's body: a sine that drops fast to its resting pitch."""
    t = span(seconds)
    pitch = end + (start - end) * np.exp(-t / fall)
    return np.sin(TAU * np.cumsum(pitch) / RATE) * decay(t, seconds, attack)


def modes(pitch, ratios, seconds, rng, damping=0.6, spread=0.004, tilt=0.8):
    """Struck metal, stone, wood, or glass. Five clean tones are what old game machines played, so
    every overtone here is a crowd: neighbours that beat, weaker modes that belong to the uneven body
    between them, and the noise of the contact itself. High ones die first."""
    t = span(seconds)
    out = np.zeros_like(t)
    crowd = []
    for ratio in ratios:
        for index in range(5):
            crowd.append((ratio * (1 + rng.normal(0, 0.006 + 0.012 * index + spread)), 0.62 ** index, 1 - 0.12 * index))
    top = max(ratios)
    for _ in range(9 * len(ratios)):
        crowd.append((np.exp(rng.uniform(np.log(0.8), np.log(top * 1.4))), rng.uniform(0.1, 0.42), rng.uniform(0.25, 0.7)))
    for ratio, size, life in crowd:
        f = pitch * ratio
        if not 30 < f < RATE * 0.42:
            continue
        wander = 1 + 0.0016 * band(len(t), 2, 40, rng, slope=1)
        out += (size * rng.uniform(0.6, 1.0) * ratio ** -tilt * np.sin(TAU * f * np.cumsum(wander) / RATE + rng.uniform(0, TAU))
                * decay(t, seconds * life * ratio ** -damping))
    out /= np.abs(out).max() + 1e-9
    touch = burst(max(pitch * 0.8, 200), min(pitch * 7, 14000), min(0.03, seconds * 0.4), rng, 0.0002)
    out[: len(touch)] += 0.55 * touch
    return out / (np.abs(out).max() + 1e-9)


def discharge(start, end, seconds, rng):
    """A charge that leaves: hot air whose colour runs from `start` to `end` in Hz, torn by crackle.
    It is an octave wide. A tone in its place sounds like an old game machine."""
    t = span(seconds)
    centre = end + (start - end) * np.exp(-3 * t / seconds)
    out = np.zeros_like(t)
    for shift, size in ((0.72, 0.7), (1.0, 1.0), (1.45, 0.6)):
        width = 0.3 * shift * np.sqrt(start * end)
        core = band(len(t), 1, width, rng, slope=1) + 1j * band(len(t), 1, width, rng, slope=1)
        out += size * np.real(core * np.exp(1j * TAU * np.cumsum(centre * shift) / RATE))
    crackle = np.convolve(rng.random(len(t)) > 1 - 90 / RATE, np.exp(-span(0.004) / 0.0008))[: len(t)]
    out = out / (np.abs(out).max() + 1e-9) * (0.55 + 0.45 * np.abs(band(len(t), 5, 120, rng, slope=1)))
    out += 0.35 * band(len(t), 1800, 11000, rng, slope=1) * np.minimum(crackle, 1)
    out *= decay(t, seconds * 1.4)
    return out / (np.abs(out).max() + 1e-9)


def whoosh(seconds, speed, thickness, rng, peak=0.45, air=0.5):
    """A blade in the air. Vortices leave it at 0.2 * speed / thickness, so the pitch follows the
    swing, and the loudness grows far faster than the speed."""
    t = span(seconds)
    x = t / seconds
    swing = np.where(x < peak, np.sin(np.pi / 2 * np.clip(x / peak, 0, 1)) ** 1.6,
                     np.cos(np.pi / 2 * np.clip((x - peak) / (1 - peak), 0, 1)) ** 1.3)
    out = np.zeros_like(t)
    for part in np.linspace(0.35, 1.0, 7):
        flow = speed * part * swing
        centre = np.maximum(0.2 * flow / thickness, 20)
        width = 0.14 * centre.max()
        core = band(len(t), 1, width, rng, slope=2) + 1j * band(len(t), 1, width, rng, slope=2)
        out += np.real(core * np.exp(1j * TAU * np.cumsum(centre) / RATE)) * (flow / speed) ** 2.6
    out /= np.abs(out).max() + 1e-9
    top = 0.2 * speed / thickness
    return out + air * band(len(t), top * 0.8, min(top * 5, 14000), rng, slope=2) * swing ** 3


def grains(seconds, count, low, high, rng, length=0.006, when=None):
    """Many small random collisions: snow, gravel, rubble. `when` places them, from 0 to 1."""
    out = np.zeros(int(seconds * RATE))
    for _ in range(count):
        place = when(rng) if when else rng.uniform(0, 1) ** 1.7
        place = np.clip(place, 0, 0.96)
        start = int(place * len(out))
        f = np.exp(rng.uniform(np.log(low), np.log(high)))
        t = span(length * rng.uniform(0.5, 1.8))
        grain = (np.sin(TAU * f * t + rng.uniform(0, TAU)) + 0.8 * rng.standard_normal(len(t))) * decay(t, t[-1])
        end = min(start + len(t), len(out))
        out[start:end] += grain[: end - start] * rng.uniform(0.15, 1.0) ** 2 * (1 - place) ** 1.3
    out = np.convolve(out, np.ones(3) / 3, "same")
    return out / (np.abs(out).max() + 1e-9)


def bubble(radius, rng):
    """One bubble in water, `radius` in mm. Minnaert gives its pitch, 3.26 / radius in metres, and
    the pitch climbs as the bubble nears the surface."""
    metres = radius / 1000
    pitch = 3.26 / metres
    fall = 0.13 / metres + 0.0072 * metres ** -1.5
    t = span(min(6 / fall, 0.25))
    climb = pitch * (t + rng.uniform(0, 0.05) * fall * t * t / 2)
    return np.sin(TAU * climb) * np.exp(-fall * t) * np.minimum(t / 0.0006, 1)


def bubbles(seconds, count, small, large, rng, when=None, loops=False):
    """Water in motion: many bubbles of many sizes."""
    out = np.zeros(int(seconds * RATE))
    # Water is hundreds of them. A few loud ones by themselves are the bloop of an old game.
    for _ in range(count * 5):
        radius = np.exp(rng.uniform(np.log(small * 0.6), np.log(large)))
        place = np.clip(when(rng) if when else rng.uniform(0, 1), 0, 1)
        one = bubble(radius, rng) * rng.uniform(0.1, 1.0) ** 2 * (radius / large) ** 0.35
        index = int(place * (len(out) - 1)) + np.arange(len(one))
        keep = slice(None) if loops else index < len(out)
        np.add.at(out, index[keep] % len(out), one[keep] * (1.0 if loops else (1 - 0.8 * place)))
    return out / (np.abs(out).max() + 1e-9)


def mix(*layers):
    """Layers are (level, start in seconds, samples)."""
    out = np.zeros(max(int(start * RATE) + len(samples) for _, start, samples in layers))
    for level, start, samples in layers:
        first = int(start * RATE)
        out[first:first + len(samples)] += samples * level
    return out


def two_steps(gap=0.42):
    """The heel lands, then the sole."""
    return lambda rng: abs(rng.normal(0.03, 0.05)) if rng.random() < 0.45 else rng.normal(gap, 0.13)


# --- sounds -------------------------------------------------------------------------------
