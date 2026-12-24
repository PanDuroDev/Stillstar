#!/usr/bin/env python3
"""Builds every sound of the game from noise and sine waves; nothing is sampled.

python tools/build_sounds.py [--soundcraft PATH] [name ...]

Needs numpy, and SoundCraft's command line (https://getartcraft.com/apps/soundcraft) for the
saturation and compression of the finished sounds. Writes 48 kHz files,
assets/audio/combat/<name>_<n>.wav, and loops in assets/audio/ambience/.

Each sound is a stack of short layers: a crack that says when, a body that says how heavy, a
low thump that is felt. The files are levelled by loudness, not by peak; LOUDNESS is the mix of
the game.

The world is outdoors, so nothing here has a room. Early, dense reflections are what tells the ear
of walls. In the open a blow is dry, and only loud ones come back: late, thin, sparse, and around
1 kHz, as measured in forests (https://eprints.whiterose.ac.uk/id/eprint/78001/). Those returns
are sounds of their own, tail_open and tail_city, and the game picks one by the place.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import tempfile
import wave
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

RATE = 48000
ROOT = Path(__file__).resolve().parents[1]
SOUNDS = ROOT / "assets" / "audio" / "combat"
AMBIENCE = ROOT / "assets" / "audio" / "ambience"
CEILING = 10 ** (-1.5 / 20)
LOOP_RATE = 32000
LOOP_SECONDS = 24
TAU = 2 * np.pi

# Overtones of a free bar, which a struck blade or plate follows.
BAR = (1.0, 2.756, 5.404, 8.933, 13.34)
# A small bell: closer to a pure chord.
BELL = (1.0, 2.0, 3.01, 4.17, 5.43)

# --- layers -------------------------------------------------------------------------------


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
    """Struck metal, stone, or glass. High overtones die first, and each is a close pair that beats."""
    t = span(seconds)
    out = np.zeros_like(t)
    for ratio in ratios:
        f = pitch * ratio * rng.uniform(0.99, 1.01)
        if f > RATE * 0.42:
            continue
        for twin in (1 - spread / 2, 1 + spread / 2):
            out += (rng.uniform(0.7, 1.0) * ratio ** -tilt * np.sin(TAU * f * twin * t + rng.uniform(0, TAU))
                    * decay(t, seconds * ratio ** -damping))
    return out / (np.abs(out).max() + 1e-9)


def zap(start, end, seconds, bend=3.0, wobble=2.0, ratio=1.5):
    """An energy discharge: a falling or rising tone whose colour is modulated."""
    t = span(seconds)
    pitch = end + (start - end) * np.exp(-bend * t / seconds)
    phase = TAU * np.cumsum(pitch) / RATE
    return np.sin(phase + wobble * np.exp(-2 * t / seconds) * np.sin(phase * ratio)) * decay(t, seconds * 1.4)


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
    climb = pitch * (t + 0.1 * fall * t * t / 2)
    return np.sin(TAU * climb) * np.exp(-fall * t) * np.minimum(t / 0.0006, 1)


def bubbles(seconds, count, small, large, rng, when=None, loops=False):
    """Water in motion: many bubbles of many sizes."""
    out = np.zeros(int(seconds * RATE))
    for _ in range(count):
        radius = np.exp(rng.uniform(np.log(small), np.log(large)))
        place = np.clip(when(rng) if when else rng.uniform(0, 1), 0, 1)
        one = bubble(radius, rng) * rng.uniform(0.1, 1.0) ** 2 * (radius / large) ** 0.7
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


def swing_light(r):
    return mix((1.0, 0, whoosh(r.uniform(0.2, 0.25), r.uniform(38, 46), 0.0055, r)),
               (0.10, 0.05, modes(r.uniform(2300, 2700), BAR[:3], 0.3, r)))


def swing_heavy(r):
    return mix((1.0, 0, whoosh(r.uniform(0.4, 0.46), r.uniform(30, 35), 0.013, r, 0.5)),
               (0.45, 0.04, whoosh(0.36, 24, 0.035, r, 0.5, 0.2)),
               (0.08, 0.16, zap(420, 180, 0.3, 2, 3, 1.01)))


def hit_light(r):
    k = r.uniform(0.92, 1.08)
    return mix((1.7, 0, burst(2200, 12000, 0.03, r, 0.0002)), (1.1, 0.001, burst(550, 2600, 0.075, r)),
               (1.0, 0, thump(330 * k, 88, 0.014, 0.17)), (0.28, 0.002, modes(1850 * k, BAR, 0.34, r)),
               (0.22, 0.004, zap(3800 * k, 900, 0.09)), (0.18, 0.03, grains(0.16, 24, 2500, 9000, r)))


def hit_heavy(r):
    k = r.uniform(0.93, 1.07)
    return mix((2.0, 0, burst(1700, 12000, 0.045, r, 0.0002)), (1.25, 0.002, burst(400, 2600, 0.13, r)),
               (1.4, 0, thump(290 * k, 50, 0.024, 0.36)), (0.6, 0.002, thump(420, 130, 0.02, 0.14)),
               (0.26, 0.003, modes(1020 * k, BAR, 0.6, r)), (0.25, 0.006, zap(2600 * k, 260, 0.2)),
               (0.3, 0.04, grains(0.34, 46, 900, 7000, r)))


def hit_shot(r):
    return mix((1.0, 0, burst(2500, 12000, 0.022, r)), (0.6, 0, thump(620, 190, 0.012, 0.07)),
               (0.35, 0.001, zap(r.uniform(4200, 5200), 1100, 0.07)), (0.2, 0.012, grains(0.09, 12, 3000, 9000, r)))


def _shot(r, weight, length):
    """Mechanism, crack, body, low end, discharge, and the shot rolling away."""
    k = r.uniform(0.96, 1.04)
    return mix((1.6, 0.002, burst(1800, 13000, 0.03, r, 0.0002)), (1.3, 0.003, burst(500, 3200, 0.11 * length, r)),
               (weight, 0.002, thump(230 * k, 62, 0.02, 0.2 * length)), (0.42, 0.003, zap(4600 * k, 520, 0.13 * length, 5, 2.6)),
               (0.16, 0.0, modes(3300 * k, BAR[:3], 0.05, r)), (0.14, 0.045 * length, modes(2500 * k, BAR[:3], 0.06, r)),
               (0.1, 0.02, burst(300, 2400, 0.16 * length, r, 0.01)))


def pistol_shot(r):
    return _shot(r, 1.15, 1.0)


def rifle_shot(r):
    return _shot(r, 0.9, 0.62)


def sniper_shot(r):
    """A crack that splits the air, a deep body, the coils running down, and the breech closing after it."""
    k = r.uniform(0.97, 1.03)
    return mix((2.2, 0, burst(1500, 14000, 0.035, r, 0.0002)), (1.5, 0.002, burst(350, 2800, 0.2, r)),
               (1.7, 0.001, thump(210 * k, 38, 0.03, 0.5)), (0.6, 0.002, zap(5600 * k, 240, 0.42, 5, 2.4)),
               (0.22, 0.03, zap(1500 * k, 180, 0.7, 2, 1.2)), (0.16, 0.0, modes(2300 * k, BAR[:4], 0.12, r)),
               (0.2, 0.05, burst(250, 1800, 0.45, r, 0.02)),
               (0.3, 0.42, burst(900, 7000, 0.03, r)), (0.24, 0.42, modes(1250 * k, BAR[:4], 0.13, r)), (0.22, 0.42, thump(300, 130, 0.01, 0.08)))


def scope_in(r):
    return mix((0.5, 0, band(int(0.05 * RATE), 1500, 7000, r) * np.hanning(int(0.05 * RATE))),
               (0.6, 0.05, burst(2200, 9000, 0.014, r)), (0.25, 0.05, modes(2600, BAR[:3], 0.06, r)), (0.2, 0.05, zap(700, 1900, 0.12, 2, 1.2)))


def reload_out(r):
    return mix((0.9, 0, burst(1800, 9000, 0.02, r)), (0.5, 0, modes(1900, BAR[:4], 0.08, r)),
               (0.35, 0.03, band(int(0.11 * RATE), 1200, 5000, r) * np.hanning(int(0.11 * RATE))),
               (0.3, 0.05, zap(900, 260, 0.2, 2, 1)), (0.5, 0.15, burst(700, 4000, 0.03, r)))


def reload_seat(r):
    return mix((0.45, 0, band(int(0.07 * RATE), 1200, 6000, r) * np.hanning(int(0.07 * RATE))),
               (1.0, 0.06, burst(900, 8000, 0.025, r)), (0.8, 0.06, thump(330, 150, 0.01, 0.08)),
               (0.5, 0.06, modes(1500, BAR[:4], 0.1, r)), (0.7, 0.16, burst(2200, 10000, 0.018, r)),
               (0.3, 0.17, zap(500, 1500, 0.2, 2, 1.2)))


def draw(r):
    ring = modes(r.uniform(2050, 2300), BAR[:4], 0.7, r, 0.4)
    slide = whoosh(0.2, 44, 0.004, r, 0.7, 0.9)
    return mix((0.7, 0, slide), (0.4, 0.1, ring), (0.4, 0.11, burst(2500, 9000, 0.03, r)),
               (0.22, 0.08, zap(320, 1100, 0.26, 2, 1.5)))


def dodge(r):
    return mix((1.0, 0, whoosh(0.3, 26, 0.012, r, 0.28, 0.7)), (0.5, 0.01, whoosh(0.24, 18, 0.028, r, 0.3, 0.3)),
               (0.25, 0, thump(170, 80, 0.02, 0.1)))


def perfect_dodge(r):
    chord = sum(np.pad(modes(f, BELL, 0.95, r), (int(i * 0.028 * RATE), int((3 - i) * 0.028 * RATE)))
                for i, f in enumerate((784, 1175, 1568, 2349)))
    return mix((0.55, 0.02, chord / 2.2), (0.75, 0, whoosh(0.5, 30, 0.007, r, 0.2, 0.8)),
               (0.6, 0, thump(150, 48, 0.05, 0.4)), (0.12, 0.05, zap(2600, 500, 0.6, 2, 1)))


def parry(r):
    k = r.uniform(0.97, 1.03)
    return mix((1.0, 0, burst(3000, 14000, 0.03, r, 0.0002)), (0.62, 0, modes(1480 * k, BAR, 0.95, r, 0.45, 0.007)),
               (0.34, 0.001, modes(2217 * k, BAR[:4], 0.7, r, 0.45, 0.005)), (0.95, 0, thump(260, 70, 0.02, 0.24)),
               (0.5, 0.001, burst(500, 3000, 0.09, r)), (0.22, 0.01, grains(0.32, 50, 4000, 12000, r, 0.004)))


def warning(r):
    t = span(0.13)
    pip = lambda f: (np.sin(TAU * f * t) + 0.35 * np.sin(TAU * 2 * f * t) + 0.12 * np.sin(TAU * 3 * f * t)) * decay(t, 0.3, 0.003)
    return mix((1.0, 0, pip(1175)), (1.0, 0.13, pip(1568)), (0.3, 0, burst(2500, 8000, 0.03, r)))


def daze(r):
    return mix((1.0, 0, burst(600, 7000, 0.06, r)), (1.1, 0, thump(190, 48, 0.04, 0.45)),
               (0.5, 0.01, zap(2100, 150, 0.6, 3, 4, 1.41)), (0.3, 0.02, modes(740, BAR, 0.8, r)))


def broken(r):
    return mix((1.0, 0, burst(900, 11000, 0.07, r)), (0.95, 0.004, burst(140, 2200, 0.3, r)),
               (1.3, 0, thump(180, 40, 0.05, 0.6)), (0.4, 0.02, zap(1800, 70, 0.7, 4, 5, 0.51)),
               (0.32, 0.03, modes(620, BAR, 0.8, r)), (0.55, 0.06, grains(0.8, 130, 700, 8000, r, 0.01)))


def charged(r):
    return mix((0.6, 0, modes(1318, BELL, 0.5, r)), (0.55, 0.05, modes(1976, BELL, 0.55, r)),
               (0.35, 0, zap(500, 1976, 0.22, 3, 1.5)), (0.2, 0, burst(3000, 11000, 0.05, r)))


def ultimate(r):
    # The swell breaks when the swords cut, at frame 52 of 60 a second.
    cut = 0.87
    rise = span(cut)
    swell = (rise / cut) ** 2.2
    climb = np.cumsum(140 * 2 ** (3.2 * rise / cut)) / RATE
    lift = np.sin(TAU * climb + 2 * np.sin(np.pi * climb))
    return mix((0.4, 0, lift * swell), (0.5, 0, band(len(rise), 500, 9000, r) * swell), (0.5, 0, thump(160, 60, 0.04, 0.3)),
               (1.0, cut, burst(1500, 12000, 0.06, r)), (1.3, cut, thump(200, 42, 0.05, 0.75)),
               (0.7, cut, burst(170, 2200, 0.26, r)), (0.35, cut, modes(587, BELL, 1.0, r)),
               (0.25, cut, modes(880, BELL, 1.0, r)))


def slam(r):
    return mix((1.9, 0, burst(1000, 10000, 0.07, r)), (1.05, 0.003, burst(130, 1500, 0.26, r)),
               (1.3, 0, thump(170, 44, 0.045, 0.6)), (0.7, 0.002, thump(330, 105, 0.03, 0.22)),
               (0.6, 0.04, grains(0.62, 90, 500, 7000, r, 0.01)))


def hurt(r):
    return mix((0.6, 0, burst(700, 5000, 0.04, r)), (1.0, 0.001, burst(220, 1400, 0.13, r)),
               (1.1, 0, thump(230, 78, 0.025, 0.2)), (0.16, 0.01, zap(700, 220, 0.18, 3, 2)))


def stone_chip(r):
    k = r.uniform(0.85, 1.15)
    return mix((1.0, 0, burst(1600, 10000, 0.03, r)), (0.6, 0, modes(1150 * k, (1, 1.71, 2.43, 3.9), 0.06, r)),
               (0.5, 0, thump(420 * k, 210, 0.012, 0.07)), (0.55, 0.035, grains(0.26, 20, 1500, 7500, r, 0.007)))


def stone_break(r):
    k = r.uniform(0.9, 1.1)
    return mix((1.0, 0, burst(1000, 9500, 0.05, r)), (0.9, 0.002, burst(200, 2200, 0.18, r)),
               (1.0, 0, thump(210 * k, 62, 0.035, 0.36)), (0.4, 0, modes(480 * k, (1, 1.63, 2.51, 3.72), 0.12, r)),
               (0.85, 0.05, grains(0.75, 85, 500, 5500, r, 0.014)), (0.35, 0.3, grains(0.6, 26, 900, 6000, r, 0.01)))


# Wood gives a short, hollow knock: its overtones are those of a free bar and die at once.
WOOD = (1, 2.57, 4.64, 6.9)


def wood_chop(r):
    k = r.uniform(0.88, 1.12)
    return mix((1.5, 0, burst(1500, 9000, 0.03, r, 0.0002)), (1.0, 0.001, modes(310 * k, WOOD, 0.1, r)),
               (0.8, 0, thump(230 * k, 95, 0.014, 0.12)), (0.45, 0.03, grains(0.2, 14, 1200, 6000, r, 0.006)))


def tree_crack(r):
    # Fibres give way one by one, faster and faster, and then all together.
    when, layers = 0.0, []
    for index in range(16):
        layers.append((r.uniform(0.2, 0.5) + 0.03 * index, when, mix(
            (1.0, 0, burst(1200, 8000, 0.02, r, 0.0002)), (0.7, 0, modes(r.uniform(380, 900), WOOD, 0.05, r)))))
        when += 0.13 * 0.86 ** index * r.uniform(0.6, 1.4)
    return mix(*layers, (1.4, when, burst(700, 8000, 0.07, r, 0.0002)), (1.1, when, modes(240, WOOD, 0.16, r)),
               (0.8, when, thump(170, 70, 0.03, 0.25)), (0.4, when + 0.03, grains(0.4, 30, 900, 6000, r, 0.007)))


def tree_fall(r):
    # The crown brushes down first, and then the trunk lands.
    return mix((0.5, 0, _gust(1500, 10000, 0.7, r)), (1.3, 0.22, thump(120, 42, 0.05, 0.45)), (0.9, 0.22, burst(250, 3500, 0.16, r)),
               (0.5, 0.22, modes(130, WOOD, 0.22, r)), (0.7, 0.26, grains(0.8, 70, 900, 7000, r, 0.008)),
               (0.35, 0.3, _gust(2200, 11000, 1.0, r)))


def step_grass(r):
    return mix((0.8, 0, band(int(0.2 * RATE), 1800, 8000, r) * np.interp(span(0.2), (0, 0.02, 0.06, 0.1, 0.2), (0, 0.9, 0.25, 0.6, 0))),
               (0.7, 0, thump(120, 70, 0.02, 0.09, 0.004)), (0.4, 0, grains(0.2, 16, 2500, 8000, r, 0.004, two_steps())))


def step_soil(r):
    return mix((1.0, 0, thump(150, 78, 0.02, 0.11, 0.003)), (0.6, 0, burst(200, 1400, 0.07, r, 0.002)),
               (0.5, 0, grains(0.2, 26, 700, 4000, r, 0.005, two_steps())))


def step_rock(r):
    return mix((0.8, 0, burst(700, 5000, 0.03, r)), (0.7, 0, thump(210, 120, 0.012, 0.07)),
               (0.6, 0.005, grains(0.2, 22, 1500, 7000, r, 0.005, two_steps())), (0.3, 0.09, burst(900, 6000, 0.025, r)))


def step_snow(r):
    crunch = grains(0.27, 230, 500, 3400, r, 0.005, two_steps(0.5))
    return mix((1.0, 0, crunch), (0.4, 0, thump(110, 70, 0.02, 0.1, 0.005)),
               (0.25, 0.02, band(int(0.2 * RATE), 900, 3000, r) * np.hanning(int(0.2 * RATE))))


def step_sand(r):
    hiss = band(int(0.24 * RATE), 1200, 6500, r, slope=2) * np.interp(span(0.24), (0, 0.03, 0.08, 0.13, 0.24), (0, 0.8, 0.35, 0.7, 0))
    return mix((0.8, 0, hiss), (0.35, 0, grains(0.24, 90, 2000, 7000, r, 0.003, two_steps())), (0.55, 0, thump(100, 62, 0.02, 0.1, 0.006)))


def step_concrete(r):
    k = r.uniform(0.92, 1.08)
    return mix((1.0, 0, burst(900, 6500, 0.018, r)), (0.7, 0, modes(420 * k, (1, 2.1, 3.7, 5.2), 0.05, r)),
               (0.6, 0, thump(190, 105, 0.01, 0.06)), (0.45, r.uniform(0.07, 0.1), burst(1200, 7000, 0.02, r)),
               (0.22, 0.02, grains(0.15, 10, 2500, 8000, r, 0.004)))


def splash_in(r):
    after = lambda rng: abs(rng.normal(0.12, 0.2))
    return mix((1.3, 0, burst(900, 11000, 0.1, r)), (0.7, 0, thump(190, 70, 0.03, 0.2, 0.003)),
               (1.3, 0.03, burst(2200, 13000, 0.7, r, 0.05)), (0.8, 0.03, bubbles(0.9, 170, 0.7, 11, r, after)),
               (0.3, 0.25, bubbles(0.7, 40, 0.8, 4, r)))


def splash_out(r):
    return mix((1.1, 0, burst(2200, 12000, 0.4, r, 0.06)), (0.8, 0.02, bubbles(0.7, 60, 0.9, 7, r, lambda rng: rng.uniform(0, 1) ** 2)),
               (0.5, 0.2, bubbles(0.8, 16, 0.7, 2.5, r)))


def swim(r):
    pull = int(0.42 * RATE)
    return mix((0.7, 0, band(pull, 300, 2600, r, slope=2) * np.sin(np.pi * np.linspace(0, 1, pull) ** 0.7) ** 2),
               (0.9, 0.08, bubbles(0.6, 60, 1.5, 12, r, lambda rng: rng.uniform(0, 1) ** 1.4)))


def step_water(r):
    return mix((1.1, 0, burst(1400, 11000, 0.08, r, 0.002)), (0.9, 0.03, burst(2600, 12000, 0.26, r, 0.03)),
               (0.5, 0, thump(150, 85, 0.02, 0.09, 0.004)),
               (0.9, 0.015, bubbles(0.38, 34, 0.9, 7, r, lambda rng: rng.uniform(0, 1) ** 1.8)))


def _returns(seconds, spots, low, high, length, rng):
    """Sound thrown back from single things: `spots` are (seconds, level, pan)."""
    out = np.zeros((2, int(seconds * RATE)))
    for start, loud, pan in spots:
        one = burst(low, high * rng.uniform(0.6, 1.0), length, rng, 0.002) * loud
        first = int(start * RATE)
        one = one[: out.shape[1] - first]
        out[0, first:first + len(one)] += one * np.cos(pan * np.pi / 2)
        out[1, first:first + len(one)] += one * np.sin(pan * np.pi / 2)
    return out


def tail_open(r):
    # Trees and slopes: nothing at first, then thin scattered returns that keep the same density.
    spots = [(t, min((t - 0.07) / 0.12, 1) * 10 ** (-3 * t / 1.25) * r.uniform(0.2, 1), r.uniform(0, 1))
             for t in np.cumsum(r.exponential(1 / 130, 170)) + 0.075 if t < 1.35]
    return _returns(1.4, spots, 450, 2100, 0.03, r)


def tail_city(r):
    # Hard fronts across the street answer one by one, then the streets behind them.
    fronts = [(d * r.uniform(0.95, 1.05), 10 ** (-loss / 20), side) for d, loss, side in
              ((0.066, 0, 0.12), (0.094, 2, 0.88), (0.141, 5, 0.25), (0.193, 8, 0.8), (0.262, 11, 0.1), (0.35, 14, 0.9))]
    behind = [(t, 0.3 * 10 ** (-3 * t / 1.1) * r.uniform(0.2, 1), r.uniform(0, 1))
              for t in np.cumsum(r.exponential(1 / 90, 110)) + 0.16 if t < 1.15]
    return _returns(1.2, fronts, 450, 5200, 0.045, r) + _returns(1.2, behind, 400, 2600, 0.03, r)


def _voice(pitch, overtones, breath, rng):
    """A bird's call: a pitch in Hz for every sample, its overtones, and some breath."""
    phase = TAU * np.cumsum(pitch) / RATE
    tone = sum(loud * np.sin(phase * (index + 1)) for index, loud in enumerate(overtones))
    out = (tone + breath * band(len(pitch), 1500, 9000, rng)) * np.sin(np.pi * np.linspace(0, 1, len(pitch)) ** 0.6) ** 1.5
    return out / (np.abs(out).max() + 1e-9)


def _notes(count, note, gap, rng):
    """Calls the same creature `count` times, `gap` seconds apart."""
    start, layers = 0.0, []
    for index in range(count):
        one = note(index)
        layers.append((rng.uniform(0.65, 1.0), start, one))
        start += len(one) / RATE + gap * rng.uniform(0.7, 1.4)
    return mix(*layers)


def bird_song(r):
    base = r.uniform(3000, 4200)

    def note(_):
        t = span(r.uniform(0.06, 0.16))
        way = r.uniform(-0.25, 0.25)
        return _voice(base * r.uniform(0.85, 1.25) * (1 + way * t / t[-1]) * (1 + 0.025 * np.sin(TAU * 27 * t)), (1, 0.12), 0.02, r)
    return _notes(r.integers(4, 8), note, 0.07, r)


def bird_trill(r):
    base = r.uniform(3600, 5200)
    return _notes(r.integers(9, 15), lambda _: _voice(base * np.linspace(1.12, 0.92, int(0.032 * RATE)), (1, 0.08), 0.03, r), 0.028, r)


def bird_whistle(r):
    # Two clear notes, the second lower: the call of open woodland.
    base = r.uniform(2700, 3300)
    pitches = (1.0, 0.82)
    return _notes(2, lambda index: _voice(np.full(int(0.32 * RATE), base * pitches[index]), (1, 0.06), 0.015, r), 0.1, r)


def _throat(pitch, mouth, breath, rough, r, fall=0.7):
    """An animal's voice: a buzz with every overtone, shaped by a mouth that moves. mouth is a list
    of (loudness, resonance in Hz from start to end of the call, width as a part of it)."""
    count = len(pitch)
    x = np.linspace(0, 1, count)
    pitch = pitch * (1 + rough * band(count, 1, 45, r, slope=1))
    phase = TAU * np.cumsum(pitch) / RATE
    curves = [(loud, np.interp(x, np.linspace(0, 1, len(path)), path), width) for loud, path, width in mouth]
    shape = lambda f: 0.03 + sum(loud / (1 + ((f - centre) / (centre * width)) ** 2) for loud, centre, width in curves)
    out = np.zeros(count)
    for number in range(1, int(9000 / pitch.min()) + 1):
        f = pitch * number
        out += np.sin(phase * number) * shape(f) * number ** -fall * (f < 9500)
    out /= np.abs(out).max() + 1e-9
    air = sum(loud * band(count, path[len(path) // 2] * 0.7, path[len(path) // 2] * 1.5, r) for loud, path, _ in mouth)
    return out + breath * air


def _swell(count, rise, fall):
    x = np.linspace(0, 1, count)
    return np.sin(np.pi / 2 * np.minimum(x / rise, 1)) ** 2 * np.sin(np.pi / 2 * np.minimum((1 - x) / fall, 1)) ** 1.5


def cat_meow(r):
    # The mouth opens from "m" through "ee" to "ah", and closes on "oo".
    count = int(r.uniform(0.5, 0.85) * RATE)
    base = r.uniform(560, 700)
    x = np.linspace(0, 1, count)
    pitch = base * np.interp(x, (0, 0.3, 0.6, 1), (0.86, 1.18, 1.1, r.uniform(0.74, 0.95))) * (1 + 0.01 * np.sin(TAU * 6 * x))
    mouth = ((1.0, (450, 800, 1250, 1100, 650), 0.28), (0.8, (2500, 2700, 2000, 1500, 1000), 0.16), (0.3, (3800, 4300, 4000, 3600), 0.12))
    return _throat(pitch, mouth, 0.04, 0.012, r) * _swell(count, 0.22, 0.5)


def cat_greet(r):
    # A rolled "mrrp" that ends in a question.
    count = int(r.uniform(0.28, 0.38) * RATE)
    x = np.linspace(0, 1, count)
    roll = 1 - 0.75 * np.clip(1.6 - 2.4 * x, 0, 1) * (0.5 + 0.5 * np.sin(TAU * 27 * x * count / RATE))
    mouth = ((1.0, (420, 600, 1000), 0.3), (0.6, (1500, 2300, 2500), 0.16))
    return _throat(r.uniform(430, 500) * (1 + 0.6 * x ** 1.6), mouth, 0.04, 0.02, r) * roll * _swell(count, 0.12, 0.3)


def cat_purr(r):
    # 26 pulses a second, a little lower and louder on the breath out.
    seconds = 2.6
    t = span(seconds)
    breath_out = 0.5 + 0.5 * np.tanh(6 * np.sin(TAU * t / 1.3))
    phase = np.cumsum(27 - 2.5 * breath_out + 0.6 * band(len(t), 1, 6, r)) / RATE
    pulse = np.exp(-(phase % 1.0) * 5) * (1 - np.exp(-(phase % 1.0) * 60))
    body = band(len(t), 110, 420, r) + 0.45 * band(len(t), 420, 1500, r)
    return body * pulse * (0.55 + 0.45 * breath_out) * _swell(len(t), 0.15, 0.25)


def cat_alarm(r):
    count = int(0.4 * RATE)
    x = np.linspace(0, 1, count)
    cry = _throat(r.uniform(780, 880) * np.interp(x, (0, 0.25, 1), (0.9, 1.25, 0.8)), ((1.0, (900, 1500, 1200), 0.3), (0.9, (2600, 2800, 2200), 0.18)), 0.12, 0.05, r)
    return cry * _swell(count, 0.08, 0.5)


def _bark(r, base, seconds):
    count = int(seconds * RATE)
    x = np.linspace(0, 1, count)
    voice = _throat(base * np.interp(x, (0, 0.25, 1), (0.8, 1.2, 0.62)), ((1.0, (600, 1150, 700), 0.35), (0.7, (1500, 2100, 1500), 0.22)), 0.22, 0.09, r)
    return np.tanh(1.8 * voice) * _swell(count, 0.06, 0.75)


def dog_bark(r):
    base = r.uniform(430, 500)
    return _notes(r.integers(1, 4), lambda _: _bark(r, base * r.uniform(0.95, 1.07), r.uniform(0.13, 0.17)), 0.17, r)


def dog_happy(r):
    # Quick panting, and a small bark on top.
    pant = lambda index: burst(700 + 500 * (index % 2), 5200, 0.11, r, 0.03) * 0.5
    return mix((0.45, 0, _notes(6, pant, 0.07, r)), (1.0, 0.45, _bark(r, 560, 0.1)))


def dog_alarm(r):
    count = int(0.3 * RATE)
    x = np.linspace(0, 1, count)
    return _throat(np.interp(x, (0, 0.2, 1), (900, 1450, 820)), ((1.0, (1100, 1700, 1100), 0.4),), 0.05, 0.02, r) * _swell(count, 0.08, 0.6)


def duck_quack(r):
    base = r.uniform(215, 255)

    def note(index):
        count = int((0.19 - 0.015 * index) * RATE)
        x = np.linspace(0, 1, count)
        pitch = base * (1 - 0.05 * index) * np.interp(x, (0, 0.2, 1), (0.88, 1.08, 0.86))
        mouth = ((1.0, (900, 1350, 1100), 0.2), (0.9, (2100, 2500, 2200), 0.14), (0.35, (3600, 3900), 0.12))
        return _throat(pitch, mouth, 0.06, 0.04, r, 0.25) * _swell(count, 0.08, 0.4)
    return _notes(r.integers(2, 5), note, 0.08, r)


def dove_coo(r):
    base = r.uniform(430, 500)
    parts = ((0.2, 0.95), (0.5, 1.12), (0.24, 0.96), (0.3, 0.94))

    def note(index):
        x = np.linspace(0, 1, int(parts[index][0] * RATE))
        return _voice(base * parts[index][1] * (1 + 0.06 * np.sin(np.pi * x)) * (1 + 0.008 * np.sin(TAU * 24 * x)), (1, 0.16, 0.05), 0.03, r)
    return _notes(4, note, 0.07, r)


def bird_chirp(r):
    base = r.uniform(3300, 4300)

    def note(_):
        x = np.linspace(0, 1, int(r.uniform(0.05, 0.09) * RATE))
        return _voice(base * np.interp(x, (0, 0.35, 1), (0.85, 1.3, 0.8)), (1, 0.25, 0.08), 0.03, r)
    return _notes(r.integers(1, 5), note, 0.11, r)


def wing_flutter(r):
    # Several birds at once, each beating slower as it gains speed.
    seconds = 1.1
    t = span(seconds)
    out = np.zeros(len(t))
    for _ in range(4):
        beats = np.clip(np.sin(TAU * np.cumsum(r.uniform(15, 19) - 5 * t / seconds) / RATE + r.uniform(0, TAU)), 0, 1) ** 2.5
        out += beats * band(len(t), 260, r.uniform(1400, 2600), r, slope=2) * np.exp(-r.uniform(1.8, 3.0) * t)
    return out * _swell(len(t), 0.03, 0.5)


def small_splash(r):
    return mix((1.0, 0, bubbles(0.5, 34, 1.0, 5.5, r, lambda g: g.uniform(0, 1) ** 2.2)), (0.28, 0, burst(900, 7000, 0.16, r, 0.006)))


def _gust(low, high, seconds, r):
    """Air that passes: it brightens and dulls again as it goes by."""
    t = np.linspace(0, 1, int(seconds * RATE))
    swell = np.sin(np.pi * t ** 0.8) ** 2
    edges = np.geomspace(low, high, 5)
    return sum(band(len(t), edges[i], edges[i + 1], r, slope=2) * swell ** (1 + 0.8 * i) * 0.9 ** i for i in range(4))


def gust_leaves(r):
    return _gust(1500, 11000, r.uniform(2.0, 3.0), r)


def gust_snow(r):
    return mix((1.0, 0, _gust(500, 5000, r.uniform(2.4, 3.4), r)), (0.25, 0.5, grains(1.8, 260, 3000, 9000, r, 0.002, lambda g: g.normal(0.4, 0.18))))


def ice_crack(r):
    # High pitches run ahead of low ones through a sheet of ice, so a far crack chirps downwards.
    t = span(0.5)
    pitch = 420 + 5200 * np.exp(-t / 0.03)
    chirp = np.sin(TAU * np.cumsum(pitch) / RATE) * decay(t, 0.55, 0.002)
    return mix((1.0, 0, chirp), (0.5, 0.14 + r.uniform(0, 0.2), 0.7 * chirp), (0.3, 0, burst(900, 6000, 0.03, r)))


def gust_sand(r):
    return mix((1.0, 0, _gust(1800, 12000, r.uniform(2.2, 3.4), r)), (0.3, 0.4, grains(1.9, 420, 4000, 11000, r, 0.0015, lambda g: g.normal(0.42, 0.18))))


def gull(r):
    def note(index):
        t = np.linspace(0, 1, int((0.42 - 0.05 * index) * RATE))
        return _voice(np.interp(t, (0, 0.18, 1), (1050, 1500, 900)) * r.uniform(0.95, 1.05), (0.7, 1, 0.7, 0.45, 0.2), 0.12, r)
    return _notes(r.integers(2, 5), note, 0.09, r)


def wave_wash(r):
    return mix((1.0, 0, _gust(250, 5000, 3.0, r)), (0.4, 1.2, bubbles(1.8, 220, 0.6, 5, r, lambda g: g.uniform(0, 1) ** 1.5)))


def metal_groan(r):
    # Metal that slips and sticks while the wind leans on it.
    t = span(r.uniform(1.3, 2.0))
    base = r.uniform(170, 320) * (1 + 0.05 * np.sin(TAU * r.uniform(0.4, 0.9) * t))
    phase = TAU * np.cumsum(base) / RATE
    catch = 0.55 + 0.45 * np.sign(np.sin(TAU * np.cumsum(r.uniform(9, 15) * (1 + 0.5 * t)) / RATE))
    catch = np.convolve(catch, np.hanning(481) / np.hanning(481).sum(), "same")
    tone = sum(np.sin(phase * ratio) * ratio ** -0.7 for ratio in BAR[:4])
    return tone * catch * np.sin(np.pi * t / t[-1]) ** 1.4


def loose_panel(r):
    hits = [(r.uniform(0.3, 1.0), start, mix((1.0, 0, modes(r.uniform(300, 380), (1, 1.58, 2.24, 2.92, 4.1), 0.22, r)), (0.6, 0, burst(700, 5000, 0.03, r))))
            for start in np.cumsum(r.uniform(0.14, 0.5, r.integers(3, 6)))]
    return mix(*hits)


def far_rubble(r):
    return mix((1.0, 0, grains(1.3, 48, 350, 3500, r, 0.014)), (0.5, 0.05, thump(150, 75, 0.03, 0.18)), (0.35, 0.5, grains(1.0, 16, 700, 4500, r, 0.01)))


def spark(r):
    crackle = band(int(0.5 * RATE), 1800, 11000, r) * (r.random(int(0.5 * RATE)) > 0.985)
    return mix(*[(r.uniform(0.4, 1.0), start, crackle[: int(r.uniform(0.04, 0.16) * RATE)]) for start in np.cumsum(r.uniform(0.05, 0.3, 5))])


def ui_move(r):
    return mix((1.0, 0, modes(1760, BELL[:3], 0.06, r)), (0.5, 0, burst(3500, 11000, 0.012, r)))


def ui_accept(r):
    return mix((0.8, 0, modes(1175, BELL[:4], 0.16, r)), (0.8, 0.045, modes(1760, BELL[:4], 0.26, r)),
               (0.6, 0, burst(1500, 9000, 0.02, r)), (0.5, 0, thump(260, 130, 0.015, 0.09)))


# Finishing chains, in SoundCraft: (plugin, settings).
def _glue(drive, attack, ratio=3):
    return [("saturator", {"drive": drive}),
            ("compressor", {"threshold": -18, "ratio": ratio, "attack": attack, "release": 80})]


def _bright(low, presence, top):
    # A hollow at 380 Hz, where small rooms and boxes ring.
    return [("eq_7band", {"low_shelf_freq": 130, "low_shelf_gain": low, "low_mid_freq": 380, "low_mid_gain": -5, "low_mid_q": 0.8,
                          "high_mid_freq": 3400, "high_mid_gain": presence, "high_shelf_freq": 7500, "high_shelf_gain": top})]


# Slow attacks let the front of a blow through before they hold its body.
BLOW = _bright(-2, 6, 5) + _glue(5, 14)
GREAT = _bright(-1, 5, 4) + _glue(6, 18)
SHOT = _bright(-2, 6, 5) + _glue(8, 6, 4)
AIR = _bright(-4, 4, 5)
# Only the two magical moments shimmer.
SHINE = [("plate_reverb", {"mix": 8, "decay": 0.9, "pre_delay": 25, "low_cut": 700})]
WATER = _glue(2, 10, 2)
STEP = _glue(2, 8, 2)
DRY = []

# name: (recipe, variations, loudness, chain, seconds of tail)
# Loudness is the loudest 400 ms in LUFS. The rare, great moments lead; sounds that repeat many
# times a second sit well below them, and steps lie under everything.
LOUDNESS = {
    "ultimate": (ultimate, 1, -14, GREAT, 0.1), "slam": (slam, 3, -14, GREAT, 0.1), "break": (broken, 1, -14, GREAT, 0.1),
    "parry": (parry, 3, -17, _bright(-2, 3, 3) + _glue(4, 12), 0.1), "daze": (daze, 1, -16, GREAT, 0.1),
    "hit_heavy": (hit_heavy, 4, -17, BLOW, 0.1), "stone_break": (stone_break, 3, -17, GREAT, 0.1),
    "perfect_dodge": (perfect_dodge, 1, -17, SHINE, 0.7), "hit_light": (hit_light, 5, -19, BLOW, 0.1),
    "pistol_shot": (pistol_shot, 4, -20, SHOT, 0.1), "hurt": (hurt, 3, -19, BLOW, 0.1), "warning": (warning, 1, -20, DRY, 0.1),
    "tree_fall": (tree_fall, 3, -17, GREAT, 0.1), "tree_crack": (tree_crack, 3, -19, BLOW, 0.1),
    "wood_chop": (wood_chop, 5, -20, BLOW, 0.1),
    "stone_chip": (stone_chip, 4, -21, BLOW, 0.1), "rifle_shot": (rifle_shot, 6, -23, SHOT, 0.1),
    "sniper_shot": (sniper_shot, 4, -16, GREAT, 0.1), "scope_in": (scope_in, 2, -30, DRY, 0.05),
    "charged": (charged, 1, -22, SHINE, 0.5), "swing_heavy": (swing_heavy, 3, -22, AIR, 0.2),
    "hit_shot": (hit_shot, 5, -25, _glue(5, 4), 0.1), "swing_light": (swing_light, 4, -25, AIR, 0.15),
    "dodge": (dodge, 3, -25, AIR, 0.15), "draw": (draw, 2, -26, AIR, 0.1), "reload_seat": (reload_seat, 1, -26, AIR, 0.1),
    "reload_out": (reload_out, 1, -27, AIR, 0.1), "ui_accept": (ui_accept, 1, -26, DRY, 0.05), "ui_move": (ui_move, 1, -32, DRY, 0.05),
    "step_concrete": (step_concrete, 6, -33, STEP, 0.05), "step_rock": (step_rock, 6, -33, STEP, 0.05),
    "step_snow": (step_snow, 6, -33, STEP, 0.05), "step_soil": (step_soil, 6, -34, STEP, 0.05),
    "step_sand": (step_sand, 6, -35, STEP, 0.05), "step_grass": (step_grass, 6, -35, STEP, 0.05),
    "splash_in": (splash_in, 3, -21, WATER, 0.05), "splash_out": (splash_out, 3, -28, WATER, 0.05),
    "swim": (swim, 5, -30, WATER, 0.05), "step_water": (step_water, 6, -31, WATER, 0.05),
    # Only the land itself: every animal is heard from its own place.
    # Heard from 14 to 45 metres away, so they arrive 6 to 16 dB lower. A list takes turns.
    "call_meadow": (gust_leaves, 6, -30, DRY, 0.05),
    "call_snow": ([gust_snow, ice_crack], 6, -28, DRY, 0.05),
    "call_desert": (gust_sand, 6, -29, DRY, 0.05),
    "call_coast": (wave_wash, 6, -28, DRY, 0.05),
    "call_city": ([metal_groan, loose_panel, far_rubble, spark], 8, -29, DRY, 0.05),
    "cat_meow": (cat_meow, 6, -27, DRY, 0.05), "cat_greet": (cat_greet, 4, -28, DRY, 0.05),
    "cat_purr": (cat_purr, 2, -34, DRY, 0.05), "cat_alarm": (cat_alarm, 3, -26, DRY, 0.05),
    "dog_bark": (dog_bark, 5, -25, DRY, 0.05), "dog_happy": (dog_happy, 3, -30, DRY, 0.05),
    "dog_alarm": (dog_alarm, 3, -27, DRY, 0.05), "duck_quack": (duck_quack, 5, -28, DRY, 0.05),
    "dove_coo": (dove_coo, 4, -30, DRY, 0.05), "bird_chirp": ([bird_chirp, bird_chirp, bird_trill], 6, -31, DRY, 0.05),
    "bird_song": ([bird_song, bird_whistle], 6, -31, DRY, 0.05),
    "gull_cry": (gull, 4, -29, DRY, 0.05), "wing_flutter": (wing_flutter, 4, -29, DRY, 0.05),
    "small_splash": (small_splash, 5, -30, WATER, 0.05),
    "tail_city": (tail_city, 3, -33, DRY, 0.05), "tail_open": (tail_open, 4, -39, DRY, 0.05),
}

# --- air of each area ---------------------------------------------------------------------


def _slow(count, periods, rng, low=0.0):
    """A level that wanders between `low` and 1 and meets itself at the loop's end."""
    t = np.arange(count) / count
    out = sum(np.sin(TAU * (p * t + rng.uniform())) / np.sqrt(i + 1) for i, p in enumerate(periods))
    out = (out - out.min()) / (out.max() - out.min())
    return low + (1 - low) * out


def _wind(count, rng, parts, periods, floor=0.2):
    """Wind outdoors: it brightens as it strengthens, and each gust crosses from one side to the
    other. Steady low noise would be the hum of a room, so little is left of it."""
    out = np.zeros((2, count))
    gust = _slow(count, periods, rng, floor)
    for side in range(2):
        passing = np.roll(gust, int(side * 0.45 * LOOP_RATE))
        for index, (low, high, loud) in enumerate(parts):
            flutter = _slow(count, tuple(int(p * rng.uniform(4, 9)) + 1 for p in periods), rng, 0.45)
            out[side] += loud * band(count, low, high, rng, LOOP_RATE, 1) * passing ** (1 + index) * flutter
    return out


# The loops hold only what never stops. Gusts, breaking waves, and creaks are calls that the game places
# around the player, so that the air does not repeat itself.


def air_meadow(count, r):
    return _wind(count, r, ((150, 700, 0.2), (900, 3200, 0.3), (3200, 9500, 0.42)), (1, 2, 3, 5), 0.25)


def air_snow(count, r):
    # Snow swallows the ground's own sounds: a hush, with powder running over it.
    out = _wind(count, r, ((140, 600, 0.36), (600, 2400, 0.42), (2400, 7000, 0.2)), (1, 2, 3), 0.18)
    return out + 0.35 * _wind(count, r, ((4500, 12000, 0.4),), (3, 5, 8), 0.0)


def air_desert(count, r):
    out = _wind(count, r, ((120, 500, 0.3), (500, 1800, 0.34)), (1, 2, 3), 0.12)
    return out + 0.8 * _wind(count, r, ((3500, 12000, 0.4),), (2, 3, 5, 7), 0.0)


def air_coast(count, r):
    out = 0.4 * _wind(count, r, ((130, 600, 0.3), (600, 3000, 0.35)), (1, 2), 0.4)
    t = np.arange(count) / count
    for turns, shift, loud in ((3, 0.0, 1.0), (4, 0.37, 0.7), (5, 0.71, 0.45)):
        for side in range(2):  # Each wave rises, breaks along the shore, and hisses back.
            x = (turns * t + shift + 0.05 * side) % 1.0
            swell = np.interp(x, (0, 0.3, 0.38, 0.55, 1), (0, 0.35, 1, 0.45, 0))
            foam = np.interp(x, (0, 0.34, 0.45, 0.8, 1), (0, 0.1, 1, 0.35, 0))
            out[side] += loud * (0.5 * band(count, 180, 1400, r, LOOP_RATE, 1) * swell + 0.45 * band(count, 1800, 9000, r, LOOP_RATE, 1) * foam)
    return out


def air_city(count, r):
    # Wind between shells: no hum, for nothing here has power and nothing has a roof.
    out = _wind(count, r, ((130, 520, 0.36), (520, 2200, 0.38), (2200, 8000, 0.2)), (1, 2, 3), 0.15)
    t = np.arange(count) / count
    for turns, pitch in ((2, 520), (3, 700)):  # An edge sings when a gust is strong enough.
        for side in range(2):
            strength = np.clip(np.sin(TAU * (turns * t + 0.1 * side + pitch / 1000)), 0, 1) ** 4
            out[side] += 0.07 * band(count, pitch * 0.85, pitch * 1.18, r, LOOP_RATE, 3) * strength
    return out


def _resampled(x):
    """From the rate of the short sounds to that of the loops."""
    spectrum = np.fft.rfft(x)
    count = len(x) * LOOP_RATE // RATE
    return np.fft.irfft(spectrum[: count // 2 + 1], count)


def water_river(count, r):
    """A stream is many places at once: a low rush, a wash that flickers as it tears over
    stones, babble that comes in runs from a few spots, and small bright drops."""
    seconds = count / LOOP_RATE
    out = 0.3 * band(count, 180, 800, r, LOOP_RATE, 1) * _slow(count, (5, 9, 14), r, 0.6)
    for low, high, loud in ((700, 1500, 0.45), (1500, 3200, 0.7), (3200, 6500, 0.7), (6500, 12000, 0.42)):
        flicker = np.interp(np.arange(count), np.linspace(0, count, int(seconds * 9) + 1),
                            np.resize(r.uniform(0.35, 1.0, int(seconds * 9)), int(seconds * 9) + 1))
        out += loud * band(count, low, high, r, LOOP_RATE, 1) * flicker * _slow(count, (3, 7, 11), r, 0.6)
    for small, large, runs, each, loud in ((2.0, 7.0, 90, 26, 2.0), (0.9, 3.0, 130, 30, 1.9), (6.0, 13.0, 34, 9, 1.2)):
        # A run is water that gurgles past one stone for a moment.
        starts = r.uniform(0, 1, runs)
        babble = bubbles(seconds, runs * each, small, large, r, loops=True,
                         when=lambda g: (g.choice(starts) + abs(g.normal(0, 0.35)) / seconds) % 1.0)
        out += loud * np.tanh(_resampled(babble) * 3) / 3
    out += 0.5 * _resampled(bubbles(seconds, 1500, 0.35, 0.9, r, loops=True))
    return out[None]


def water_fall(count, r):
    roar = band(count, 140, 1100, r, LOOP_RATE, 1) * _slow(count, (7, 13, 21), r, 0.8)
    spray = band(count, 1100, 9000, r, LOOP_RATE, 1) * _slow(count, (17, 29, 43), r, 0.7)
    return (roar + 0.75 * spray + 0.25 * _resampled(bubbles(count / LOOP_RATE, 2600, 2, 16, r, loops=True)))[None]


AIR_LOUDNESS = {"river": (water_river, -36), "fall": (water_fall, -36), "meadow": (air_meadow, -37), "snow": (air_snow, -37), "desert": (air_desert, -39), "coast": (air_coast, -37), "city": (air_city, -39)}

# --- weather --------------------------------------------------------------------------------


def _patter(count, drops, low, high, length, r):
    """Single drops that strike leaves and soil, each with a pitch of its own, without a seam."""
    out = np.zeros(count)
    for _ in range(drops):
        t = np.arange(int(length * r.uniform(0.5, 1.6) * LOOP_RATE)) / LOOP_RATE
        f = np.exp(r.uniform(np.log(low), np.log(high)))
        drop = (np.sin(TAU * f * t) + 0.9 * r.standard_normal(len(t))) * 10 ** (-3 * t / t[-1])
        np.add.at(out, (r.integers(count) + np.arange(len(t))) % count, drop * r.uniform(0.1, 1.0) ** 2.5)
    return out / (np.abs(out).max() + 1e-9)


def _rain(count, r, drops, hiss, body):
    # Rain is a crowd of drops: near ones are heard one by one, and far ones melt into a hiss.
    out = np.zeros((2, count))
    for side in range(2):
        out[side] = hiss * band(count, 1800, 10500, r, LOOP_RATE, 1) * _slow(count, (2, 3, 7), r, 0.75)
        out[side] += body * band(count, 280, 1500, r, LOOP_RATE, 1) * _slow(count, (1, 3, 5), r, 0.7)
        out[side] += 0.8 * _patter(count, drops, 1400, 7000, 0.006, r) + 0.5 * _patter(count, drops // 5, 420, 1500, 0.014, r)
    return out


def rain_light(count, r):
    return _rain(count, r, 5200, 0.16, 0.05)


def rain_heavy(count, r):
    return _rain(count, r, 15000, 0.55, 0.42) + 0.25 * _wind(count, r, ((150, 600, 0.4), (600, 2200, 0.3)), (1, 2, 3), 0.3)


def rain_water(count, r):
    # Each drop that breaks the surface leaves a small bubble, and the bubbles ring.
    out = np.zeros((2, count))
    for side in range(2):
        out[side] = _resampled(bubbles(count / LOOP_RATE, 5200, 0.5, 2.2, r, loops=True))
        out[side] += 0.35 * _resampled(bubbles(count / LOOP_RATE, 420, 2.2, 5.0, r, loops=True))
        out[side] += 0.12 * band(count, 2200, 9500, r, LOOP_RATE, 1) * _slow(count, (2, 5, 7), r, 0.8)
    return out


def blizzard(count, r):
    out = _wind(count, r, ((160, 620, 0.5), (620, 2300, 0.5), (2300, 7000, 0.3)), (1, 2, 3, 5), 0.35)
    for side in range(2):  # The gusts whistle over ridges, on a pitch that climbs with them.
        gust = _slow(count, (1, 2, 5), r)
        width = band(count, 1, 26, r, LOOP_RATE, 2)
        pitch = 330 + 270 * gust + 60 * side
        # A whole number of turns, so that the loop closes.
        phase = np.cumsum(pitch) / LOOP_RATE
        phase *= np.round(phase[-1]) / phase[-1]
        out[side] += 0.3 * width * np.sin(TAU * phase) * gust ** 2
    return out


def thunder(r):
    """Far off: no crack, only the long bolt heard from its near end to its far one."""
    t = span(6.5)
    out = np.zeros_like(t)
    for _ in range(int(r.integers(9, 14))):
        start = r.uniform(0, 3.4) ** 1.1
        rise, fall = r.uniform(0.05, 0.3), r.uniform(0.5, 1.6)
        x = np.maximum(t - start, 0)
        far = start / 4
        roll = band(len(t), 55, 520 * (1 - 0.6 * far), r, RATE, 1) + 0.5 * band(len(t), 120, 1300 * (1 - 0.7 * far), r, RATE, 1)
        out += r.uniform(0.35, 1.0) * (1 - 0.6 * far) * roll * np.minimum(x / rise, 1) * np.exp(-x / fall)
    return out * np.minimum((t[-1] - t) / 1.2, 1)


AIR_LOUDNESS.update({"rain_light": (rain_light, -36), "rain_heavy": (rain_heavy, -31), "rain_water": (rain_water, -35), "blizzard": (blizzard, -31)})
LOUDNESS["thunder"] = (thunder, 4, -25, DRY, 0.05)

# --- measuring and writing ------------------------------------------------------------------


def weigh(x, rate):
    """The ear's weighting from ITU-R BS.1770, applied to the spectrum."""
    f = np.fft.rfftfreq(len(x), 1 / rate)
    z = np.exp(1j * TAU * f / rate)

    def stage(b, a):
        return (b[0] + b[1] / z + b[2] / z ** 2) / (1 + a[0] / z + a[1] / z ** 2)

    k = np.tan(np.pi * 1681.974450955533 / rate)
    high, q = 10 ** (3.999843853973347 / 20), 0.7071752369554196
    shelf = high ** 0.4996667741545416
    a0 = 1 + k / q + k * k
    first = stage(((high + shelf * k / q + k * k) / a0, 2 * (k * k - high) / a0, (high - shelf * k / q + k * k) / a0),
                  (2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0))
    k, q = np.tan(np.pi * 38.13547087602444 / rate), 0.5003270373238773
    a0 = 1 + k / q + k * k
    second = stage((1, -2, 1), (2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0))
    return np.fft.irfft(np.fft.rfft(x) * first * second, len(x))


def loudness(channels, rate):
    """The loudest 400 ms, in LUFS."""
    window = int(0.4 * rate)
    power = np.zeros(1)
    for x in channels:
        heard = np.cumsum(np.r_[0, weigh(np.pad(x, (window, window)), rate) ** 2])
        power = power + (heard[window:] - heard[:-window]) / window
    return -0.691 + 10 * np.log10(power.max() + 1e-12)


def true_peak(x):
    """The peak between the samples, from four times as many."""
    spectrum = np.fft.rfft(x)
    return np.abs(np.fft.irfft(spectrum, len(x) * 4)).max() * 4


def level(channels, target, rate):
    channels = [x * 10 ** ((target - loudness(channels, rate)) / 20) for x in channels]
    for _ in range(8):
        peak = max(true_peak(x) for x in channels)
        if peak <= CEILING:
            break
        # Round off the highest peaks, then make up the loudness they carried.
        knee = CEILING * 0.6
        rounded = [np.where(np.abs(x) > knee, np.sign(x) * (knee + (CEILING * 0.97 - knee) * np.tanh((np.abs(x) - knee) / (CEILING * 0.97 - knee))), x) for x in channels]
        makeup = 10 ** ((target - loudness(rounded, rate)) / 20)
        channels = [x * min(makeup, CEILING / max(true_peak(y) for y in rounded)) for x in rounded]
    return channels


def write(path, channels, rate, width=2):
    path.parent.mkdir(parents=True, exist_ok=True)
    samples = np.stack(channels, 1).reshape(-1)
    if width == 2:
        dither = np.random.default_rng(1).uniform(-0.5, 0.5, (2, len(samples))).sum(0)
        data = np.clip(np.round(samples * 32767 + dither), -32768, 32767).astype("<i2").tobytes()
    else:
        whole = np.clip(np.round(samples * 8388607), -8388608, 8388607).astype("<i4")
        data = whole.view(np.uint8).reshape(-1, 4)[:, :3].tobytes()
    with wave.open(str(path), "wb") as file:
        file.setnchannels(len(channels))
        file.setsampwidth(width)
        file.setframerate(rate)
        file.writeframes(data)


def read(path):
    with wave.open(str(path)) as file:
        raw = np.frombuffer(file.readframes(file.getnframes()), np.uint8).reshape(-1, 3)
        channels = file.getnchannels()
    whole = (raw[:, 0].astype(np.int32) << 8 | raw[:, 1].astype(np.int32) << 16 | raw[:, 2].astype(np.int32) << 24) >> 8
    return whole.reshape(-1, channels).T / 8388608


def finish(soundcraft, samples, chain, folder, name):
    """Runs a sound through a chain of SoundCraft's effects and returns it in mono."""
    raw, done = folder / (name + ".wav"), folder / (name + ".done.wav")
    write(raw, [samples * 0.7 / np.abs(samples).max()], RATE, 3)
    calls = [("session.new", {"sample_rate": RATE}), ("file.import_audio", {"path": str(raw)})]
    calls += [("mix.insert", {"track": name, "plugin": plugin, "params": settings}) for plugin, settings in chain]
    calls += [("file.bounce_mix", {"path": str(done), "bit_depth": 24, "dither": False, "start": 0, "end": len(samples)})]
    command = [soundcraft, "run"]
    for call, settings in calls:
        command += ["--cmd", call + "=" + json.dumps(settings)]
    subprocess.run(command, check=True, capture_output=True, env={**os.environ, "SOUNDCRAFT_NO_PREFS": "1"}, timeout=60)
    return read(done).mean(0)


def without_rumble(x):
    """Takes out what lies below hearing and only pushes the speaker off its centre."""
    # The silence on both sides keeps the filter from wrapping the start of the sound onto its end.
    gap = RATE // 2
    padded = np.pad(x, (gap, gap))
    f = np.maximum(np.fft.rfftfreq(len(padded), 1 / RATE), 1e-3)
    return np.fft.irfft(np.fft.rfft(padded) / np.sqrt(1 + (32 / f) ** 6), len(padded))[gap:gap + len(x)]


def trim(channels):
    """Ends the sound where nobody hears it any more, with a short fade."""
    heard = np.abs(channels).max(0)
    channels = channels[:, : np.nonzero(heard > heard.max() * 10 ** (-54 / 20))[0][-1] + 1].copy()
    fade = min(int(0.03 * RATE), channels.shape[1])
    channels[:, -fade:] *= np.linspace(1, 0, fade) ** 2
    return list(channels)


def build(job):
    soundcraft, folder, name, number = job
    recipe, count, target, chain, tail = LOUDNESS[name]
    rng = np.random.default_rng([ord(letter) for letter in name] + [number])
    if isinstance(recipe, list):
        recipe = recipe[(number - 1) % len(recipe)]
    samples = np.atleast_2d(recipe(rng))
    samples = np.pad(samples, ((0, 0), (0, int(tail * RATE))))
    title = "%s_%d" % (name, number)
    if chain:
        samples = finish(soundcraft, samples[0], chain, folder, title)[None]
    channels = [without_rumble(x) for x in samples]
    write(SOUNDS / (title + ".wav"), level(trim(np.stack(channels)), target, RATE), RATE)
    return title


def build_air(name):
    recipe, target = AIR_LOUDNESS[name]
    rng = np.random.default_rng([ord(letter) for letter in name])
    count = LOOP_RATE * LOOP_SECONDS
    # Loud loops, turned down in the game, keep the quiet parts above 16-bit noise.
    write(AMBIENCE / (name + ".wav"), level(list(recipe(count, rng)), target + 18, LOOP_RATE), LOOP_RATE)
    return name


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--soundcraft", default=os.environ.get("SOUNDCRAFT_CLI", "soundcraft-cli"))
    parser.add_argument("names", nargs="*")
    options = parser.parse_args()
    known = set(LOUDNESS) | set(AIR_LOUDNESS)
    if set(options.names) - known:
        parser.error("unknown sounds: " + ", ".join(sorted(set(options.names) - known)))
    wanted = set(options.names) or known
    with tempfile.TemporaryDirectory() as folder, ThreadPoolExecutor(4) as pool:
        jobs = [(options.soundcraft, Path(folder), name, number)
                for name in LOUDNESS if name in wanted for number in range(1, LOUDNESS[name][1] + 1)]
        done = list(pool.map(build, jobs)) + list(pool.map(build_air, [name for name in AIR_LOUDNESS if name in wanted]))
    print("Built %d sounds" % len(done))


if __name__ == "__main__":
    main()
