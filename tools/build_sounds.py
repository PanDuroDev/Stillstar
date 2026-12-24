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


# --- the player's other weapons -------------------------------------------------------------
# What the player holds is clean: a crisp front, light metal, and tones without roughness. The
# greatsword is a saw, so its teeth may buzz.


def rough(x, rate, depth, r, drift=0.15):
    """Quick beats of loudness, 30 to 150 a second. The ear hears them as harsh and near."""
    t = np.arange(len(x)) / RATE
    pace = rate * (1 + drift * band(len(x), 1, 9, r, slope=1))
    return x * (1 - depth * (0.5 + 0.5 * np.sin(TAU * np.cumsum(pace) / RATE)))


def motor(start, top, end, seconds, r, teeth=11):
    """Turning teeth: a buzz that spins up to `top` and runs down."""
    t = span(seconds)
    pitch = np.interp(t / seconds, (0, 0.35, 0.55, 1), (start, top, top * 0.96, end)) * (1 + 0.012 * band(len(t), 1, 30, r, slope=1))
    phase = TAU * np.cumsum(pitch) / RATE
    out = sum(np.sin(phase * n + n * n) * n ** -0.75 * (pitch * n < 9000) for n in range(1, teeth))
    return out / np.abs(out).max() * _swell(len(t), 0.25, 0.45)


def saw_swing(r):
    k = r.uniform(0.95, 1.05)
    return mix((1.0, 0, whoosh(r.uniform(0.36, 0.41), r.uniform(30, 35), 0.012, r, 0.5)), (0.4, 0.03, whoosh(0.34, 24, 0.032, r, 0.5, 0.2)),
               (0.2, 0.0, motor(95 * k, 235 * k, 120 * k, 0.42, r)))


def saw_swing_heavy(r):
    k = r.uniform(0.95, 1.05)
    return mix((1.0, 0.02, whoosh(r.uniform(0.48, 0.54), r.uniform(32, 36), 0.014, r, 0.55)), (0.5, 0.05, whoosh(0.42, 25, 0.04, r, 0.55, 0.2)),
               (0.34, 0.0, motor(80 * k, 290 * k, 105 * k, 0.6, r, 15)), (0.14, 0.12, burst(1800, 9000, 0.3, r, 0.12)))


def saw_hit(r):
    k = r.uniform(0.93, 1.07)
    bite = rough(burst(1300, 9500, 0.17, r, 0.001), 88 * k, 0.85, r)
    return mix((1.7, 0, burst(2000, 12000, 0.03, r, 0.0002)), (0.95, 0.004, bite), (0.7, 0.001, burst(420, 1900, 0.09, r)),
               (1.15, 0, thump(300 * k, 66, 0.018, 0.24)), (0.24, 0.002, modes(1240 * k, BAR, 0.36, r)), (0.2, 0.04, grains(0.24, 36, 2200, 9500, r, 0.004)))


def saw_hit_heavy(r):
    k = r.uniform(0.94, 1.06)
    bite = rough(burst(900, 9500, 0.34, r, 0.001), 72 * k, 0.85, r)
    return mix((2.0, 0, burst(1700, 12000, 0.045, r, 0.0002)), (1.1, 0.006, bite), (0.9, 0.002, burst(340, 1700, 0.13, r)),
               (1.4, 0, thump(270 * k, 46, 0.027, 0.4)), (0.26, 0.003, modes(830 * k, BAR, 0.6, r)), (0.35, 0.05, grains(0.42, 70, 1600, 9000, r, 0.005)))


def saw_draw(r):
    return mix((0.7, 0, whoosh(0.26, 34, 0.009, r, 0.7, 0.7)), (0.5, 0.13, burst(1600, 8000, 0.04, r)), (0.45, 0.13, thump(260, 110, 0.015, 0.12)),
               (0.3, 0.13, modes(r.uniform(980, 1080), BAR[:4], 0.5, r)), (0.35, 0.12, motor(60, 190, 85, 0.42, r)))


def gun_draw(r):
    return mix((0.35, 0, whoosh(0.16, 26, 0.008, r, 0.6, 0.8)), (0.8, 0.1, burst(1500, 9000, 0.022, r)), (0.5, 0.1, modes(r.uniform(1750, 1900), BAR[:4], 0.09, r)),
               (0.45, 0.1, thump(310, 150, 0.01, 0.07)), (0.7, 0.2, burst(2300, 10000, 0.016, r)), (0.3, 0.2, zap(620, 1570, 0.2, 2, 1.1)))


def stow(r):
    # Tiles let go of the hand and break up: the drawing sound, turned round and downwards.
    return mix((0.5, 0, burst(2200, 9000, 0.02, r)), (0.4, 0.01, zap(1480, 420, 0.24, 2, 1.2)),
               (0.6, 0.02, grains(0.26, 34, 2600, 9000, r, 0.006)), (0.3, 0.02, whoosh(0.22, 22, 0.009, r, 0.3, 0.6)))


def _surge(r, cut, *blows):
    """A swell that breaks at `cut` seconds, when the blow of the clip lands."""
    rise = span(cut)
    swell = (rise / cut) ** 2.2
    climb = np.cumsum(140 * 2 ** (3.2 * rise / cut)) / RATE
    lift = np.sin(TAU * climb + 2 * np.sin(np.pi * climb))
    return mix((0.4, 0, lift * swell), (0.5, 0, band(len(rise), 500, 9000, r) * swell), (0.5, 0, thump(160, 60, 0.04, 0.3)), *blows)


def _outburst(r, at, size):
    return ((size, at, burst(1500, 12000, 0.06, r)), (1.3 * size, at, thump(200, 42, 0.05, 0.75)), (0.7 * size, at, burst(170, 2200, 0.26, r)),
            (0.35 * size, at, modes(587, BELL, 1.0, r)), (0.25 * size, at, modes(880, BELL, 1.0, r)))


def ultimate(r):
    # The sword cuts at frame 52 of a clip of 60 a second that runs 1.1 times as fast.
    return _surge(r, 52 / 66, *_outburst(r, 52 / 66, 1.0))


def ultimate_saw(r):
    # Two cuts, at frames 15 and 63 of a clip that begins at 2.
    return _surge(r, 13 / 66, *_outburst(r, 13 / 66, 0.55), (0.5, 0.25, motor(90, 380, 160, 0.72, r, 15)), *_outburst(r, 61 / 66, 1.0))


def ultimate_gun(r):
    # The shots begin at once and follow each other, so there is a front and no second blow.
    return mix(*_outburst(r, 0.0, 0.8), (0.3, 0.02, zap(400, 2349, 0.5, 2, 1.6)), (0.3, 0.03, burst(2500, 12000, 0.45, r, 0.05)))


def switch(r):
    # One figure comes apart in tiles and the next stands there.
    return mix((0.75, 0, whoosh(0.3, 30, 0.009, r, 0.4, 0.8)), (0.5, 0.02, grains(0.2, 40, 2600, 9500, r, 0.005)), (0.7, 0.17, burst(1800, 9000, 0.03, r)),
               (0.6, 0.17, thump(230, 92, 0.018, 0.16)), (0.3, 0.17, modes(1175, BELL[:4], 0.32, r)), (0.26, 0.2, modes(1760, BELL[:4], 0.36, r)))


def _cloth(seconds, r, low=900, high=6500):
    """Cloth that rubs on itself: noise whose loudness follows the speed, with small folds in it."""
    count = int(seconds * RATE)
    folds = np.interp(np.arange(count), np.linspace(0, count, 14), r.uniform(0.35, 1.0, 14))
    return band(count, low, high, r, slope=2) * folds * _swell(count, 0.3, 0.6)


def jump(r):
    return mix((0.8, 0, _cloth(0.19, r)), (0.7, 0, thump(165, 85, 0.018, 0.09, 0.003)), (0.4, 0.0, burst(700, 4000, 0.04, r, 0.003)))


def body_fall(r):
    # The knees first, then the weight, then what hangs on it.
    return mix((0.6, 0, thump(170, 80, 0.02, 0.13, 0.003)), (0.45, 0, burst(300, 2500, 0.06, r, 0.002)), (1.1, 0.16, thump(135, 52, 0.03, 0.24, 0.003)),
               (0.7, 0.16, burst(200, 2200, 0.12, r, 0.002)), (0.4, 0.1, _cloth(0.42, r)), (0.25, 0.2, grains(0.3, 16, 1500, 6000, r, 0.006)))


def rise(r):
    return mix((0.35, 0, zap(294, 1175, 0.7, 1.5, 1.2) * _swell(int(0.7 * RATE), 0.6, 0.4)), (0.4, 0.42, modes(1175, BELL[:4], 0.8, r)),
               (0.3, 0.5, modes(1760, BELL[:4], 0.8, r)), (0.35, 0.05, _cloth(0.4, r)))


# --- warnings ---------------------------------------------------------------------------------
# Only warnings hold steady tones between 1 and 4 kHz in a fight. Gold can be struck aside: two
# clear notes that rise. Red can only be dodged: three quick notes that fall, rough, and out of tune.


def _pip(f, seconds, partials, bend=1.0):
    t = span(seconds)
    phase = TAU * np.cumsum(f * bend ** (t / seconds)) / RATE
    return sum(loud * np.sin(phase * ratio) for ratio, loud in partials) * np.minimum(t / 0.004, 1) * np.minimum((seconds - t) / 0.03, 1) * 10 ** (-0.6 * t / seconds)


def warning_parry(r):
    parts = ((1, 1.0), (2, 0.5), (3, 0.24), (4, 0.12))
    return mix((1.0, 0, _pip(1175, 0.11, parts)), (1.0, 0.13, _pip(1568, 0.19, parts)), (0.16, 0.13, modes(3136, BELL[:3], 0.4, r)), (0.3, 0, burst(2500, 9000, 0.03, r)))


def warning_dodge(r):
    parts = ((1, 1.0), (1.06, 0.8), (2.09, 0.6), (3.17, 0.42), (4.3, 0.24))
    notes = [(1.0, i * 0.088, rough(_pip(f, 0.075 if i < 2 else 0.2, parts, 0.94), 70, 0.45, r)) for i, f in enumerate((1245, 1175, 1047))]
    return mix(*notes, (0.45, 0, burst(1800, 8000, 0.035, r)), (0.25, 0, thump(330, 196, 0.02, 0.14)))


def glint(r):
    # Now a blow can be struck aside.
    return mix((0.8, 0, modes(3136, BELL[:3], 0.26, r)), (0.5, 0.012, modes(4699, BELL[:2], 0.2, r)), (0.4, 0, burst(5000, 14000, 0.012, r)))


# --- the Masked ---------------------------------------------------------------------------------
# Porcelain and old iron. Duller and rougher than the player's things, with little below 120 Hz, which
# belongs to the player and to the few blows that shake the ground. Every one of them has a material.


def _dull_hit(r, weight, deep, ring, pitch, seconds):
    """What every blow of theirs has: a front that is less bright, a body, and the weapon's own ring."""
    return ((1.35, 0, burst(1300, 7500, 0.03, r, 0.0003)), (1.0, 0.002, burst(380, 1900, 0.09 * weight, r)),
            (0.75 * weight, 0, thump(300, deep, 0.017, 0.15 * weight)), (ring, 0.002, rough(modes(pitch, BAR, seconds, r, 0.7), 46, 0.35, r)))


def gear_ready(r):
    # A soldier's straps and plates as the arms go up.
    clinks = [(r.uniform(0.3, 0.8), t, modes(r.uniform(1500, 2500), BAR[:3], 0.07, r)) for t in np.cumsum(r.uniform(0.03, 0.09, 4))]
    return mix((0.8, 0, _cloth(0.3, r, 700, 4500)), *clinks, (0.4, 0.05, burst(900, 4500, 0.03, r)))


def fang_swing(r):
    return mix((1.0, 0, whoosh(r.uniform(0.21, 0.26), r.uniform(28, 33), 0.0075, r, 0.5, 0.3)), (0.07, 0.05, rough(modes(r.uniform(850, 950), BAR[:4], 0.24, r), 50, 0.4, r)))


def fang_hit(r):
    return mix(*_dull_hit(r, 1.0, 105, 0.3, 900 * r.uniform(0.93, 1.07), 0.22), (0.2, 0.02, grains(0.12, 14, 1500, 6000, r)))


def bill_swing(r):
    # A long shaft: the air sings low, and the wood creaks.
    return mix((1.0, 0, whoosh(r.uniform(0.3, 0.36), r.uniform(26, 30), 0.012, r, 0.55, 0.3)), (0.4, 0.02, whoosh(0.3, 18, 0.03, r, 0.55, 0.1)),
               (0.12, 0.03, modes(r.uniform(240, 290), WOOD, 0.12, r)))


def bill_hit(r):
    return mix(*_dull_hit(r, 1.15, 98, 0.26, 680 * r.uniform(0.94, 1.06), 0.26), (0.45, 0.004, modes(330 * r.uniform(0.94, 1.06), WOOD, 0.12, r)))


def rasp_shot(r):
    # A rasping cough instead of the player's clear crack.
    k = r.uniform(0.95, 1.05)
    return mix((1.2, 0, burst(1100, 7000, 0.03, r, 0.0004)), (1.0, 0.002, rough(burst(380, 3000, 0.13, r), 105 * k, 0.75, r)),
               (0.6, 0, thump(260 * k, 112, 0.018, 0.12)), (0.3, 0.002, rough(zap(1900 * k, 330, 0.14, 5, 3.2, 0.51), 60, 0.5, r)))


def rasp_hit(r):
    return mix((1.0, 0, burst(1400, 7500, 0.022, r)), (0.6, 0, thump(480, 170, 0.013, 0.08)), (0.4, 0.002, rough(zap(2200, 500, 0.1, 4, 3, 0.7), 80, 0.6, r)),
               (0.25, 0.015, grains(0.1, 12, 1800, 7000, r)))


# Sovra: gold and bronze, a low bell that does not hurry.
BRONZE = (0.5, 1.0, 1.19, 1.5, 2.0, 2.61, 3.0, 4.1)


def verdict_ready(r):
    t = span(0.75)
    drone = sum(np.sin(TAU * 147 * k * t) / (i + 1) for i, k in enumerate((1, 1.007, 2, 3.01, 4.02)))
    return mix((0.45, 0, rough(drone, 37, 0.5, r) * _swell(len(t), 0.7, 0.3)), (0.4, 0, _cloth(0.45, r, 500, 3000)), (0.25, 0.05, modes(294, BRONZE, 0.8, r)))


def verdict_swing(r):
    return mix((1.0, 0, whoosh(r.uniform(0.42, 0.48), r.uniform(27, 31), 0.016, r, 0.55, 0.3)), (0.5, 0.04, whoosh(0.4, 20, 0.04, r, 0.55, 0.1)),
               (0.13, 0.1, rough(modes(294 * r.uniform(0.98, 1.02), BRONZE, 0.55, r, 0.5), 37, 0.4, r)))


def verdict_hit(r):
    return mix(*_dull_hit(r, 1.5, 74, 0.2, 588 * r.uniform(0.97, 1.03), 0.4), (0.34, 0.003, modes(294 * r.uniform(0.98, 1.02), BRONZE, 0.6, r, 0.5)))


def verdict_slam(r):
    return mix((1.5, 0, burst(900, 7500, 0.06, r)), (1.05, 0.003, burst(140, 1400, 0.24, r)), (1.2, 0, thump(160, 46, 0.042, 0.5)),
               (0.42, 0.004, rough(modes(147, BRONZE, 1.1, r, 0.45), 37, 0.35, r)), (0.5, 0.05, grains(0.6, 80, 450, 6000, r, 0.01)))


# Rook: a bell for a mace, and thick plate.


def knell_ready(r):
    return mix((0.5, 0, burst(500, 3200, 0.05, r, 0.003)), (0.35, 0, modes(196, BRONZE, 0.7, r)), (0.5, 0.06, _cloth(0.4, r, 450, 2800)),
               (0.45, 0.2, burst(600, 3500, 0.04, r, 0.002)), (0.25, 0.2, modes(330, BAR[:3], 0.16, r)))


def knell_swing(r):
    return mix((1.0, 0, whoosh(r.uniform(0.36, 0.42), r.uniform(20, 24), 0.024, r, 0.6, 0.25)), (0.12, 0.08, modes(392 * r.uniform(0.98, 1.02), BRONZE[:6], 0.4, r)))


def knell_hit(r):
    return mix(*_dull_hit(r, 1.35, 82, 0.1, 500, 0.2), (0.62, 0.001, modes(392 * r.uniform(0.985, 1.015), BRONZE, 0.9, r, 0.5, 0.008)))


def gate_hit(r):
    return mix((1.4, 0, burst(700, 5500, 0.05, r, 0.0004)), (1.2, 0.002, burst(220, 1500, 0.13, r)), (1.1, 0, thump(190, 66, 0.028, 0.28)),
               (0.55, 0.002, rough(modes(233 * r.uniform(0.96, 1.04), (1, 1.52, 2.1, 2.93, 3.6, 4.7), 0.34, r, 0.5), 41, 0.4, r)))


def shield_block(r):
    # The player's blow does not go through.
    return mix((0.9, 0, burst(900, 6000, 0.03, r, 0.0003)), (0.75, 0.001, modes(262 * r.uniform(0.94, 1.06), (1, 1.52, 2.1, 2.93, 3.6, 4.7), 0.2, r, 0.5)),
               (0.6, 0, thump(220, 120, 0.014, 0.1)))


# Vesk: a hollow hook of bone and steel that drags.


def hook_ready(r):
    count = int(0.42 * RATE)
    catch = np.interp(np.arange(count), np.linspace(0, count, 26), r.uniform(0, 1, 26) ** 1.6)
    scrape = band(count, 1500, 5200, r, slope=2) * catch * _swell(count, 0.4, 0.3)
    return mix((0.9, 0, scrape), (0.2, 0.02, rough(modes(r.uniform(610, 660), BAR[:4], 0.5, r), 55, 0.5, r)))


def hook_swing(r):
    # The curve of the blade holds air and whistles.
    seconds = r.uniform(0.38, 0.44)
    t = span(seconds)
    bend = _swell(len(t), 0.55, 0.4)
    whistle = np.sin(TAU * np.cumsum(420 + 760 * bend * r.uniform(0.94, 1.06)) / RATE) * bend ** 3 * (0.6 + 0.4 * band(len(t), 5, 60, r, slope=1))
    return mix((1.0, 0, whoosh(seconds, r.uniform(29, 33), 0.011, r, 0.55, 0.35)), (0.2, 0, whistle))


def hook_hit(r):
    # It goes in, and tears on its way out.
    count = int(0.17 * RATE)
    tear = rough(band(count, 700, 5000, r, slope=2) * np.interp(np.linspace(0, 1, count), (0, 0.15, 0.7, 1), (0, 0.6, 1, 0)), 62, 0.8, r)
    return mix(*_dull_hit(r, 1.15, 92, 0.24, 640 * r.uniform(0.95, 1.05), 0.3), (0.75, 0.05, tear))


def hook_slam(r):
    return mix((1.6, 0, burst(1000, 8000, 0.05, r)), (1.0, 0.002, burst(170, 1500, 0.2, r)), (1.15, 0, thump(175, 50, 0.036, 0.42)),
               (0.34, 0.003, rough(modes(620, BAR, 0.6, r, 0.6), 55, 0.5, r)), (0.5, 0.04, grains(0.5, 64, 600, 6500, r, 0.009)))


# Noct: thin blades and breath. The quietest of them.


def hush_ready(r):
    return mix((0.7, 0, whoosh(0.2, 26, 0.0045, r, 0.6, 0.4)), (0.5, 0.12, whoosh(0.2, 28, 0.0042, r, 0.6, 0.4)), (0.3, 0.0, band(int(0.45 * RATE), 500, 2200, r, slope=1) * _swell(int(0.45 * RATE), 0.6, 0.4)))


def hush_swing(r):
    return mix((1.0, 0, whoosh(r.uniform(0.13, 0.17), r.uniform(30, 36), 0.0062, r, 0.45, 0.25)), (0.35, 0.02, band(int(0.16 * RATE), 400, 1500, r) * _swell(int(0.16 * RATE), 0.4, 0.5)))


def hush_hit(r):
    # A short cut, and poison that hisses in it.
    count = int(0.24 * RATE)
    hiss = band(count, 2600, 8500, r, slope=2) * _swell(count, 0.15, 0.8) * (0.6 + 0.4 * band(count, 8, 60, r, slope=1))
    return mix((1.3, 0, burst(1700, 8500, 0.022, r, 0.0002)), (0.85, 0.002, burst(480, 2200, 0.06, r)), (0.7, 0, thump(330, 125, 0.012, 0.1)), (0.3, 0.02, hiss),
               (0.16, 0.02, bubbles(0.2, 12, 1.4, 3.5, r)))


def hush_burst(r):
    count = int(0.9 * RATE)
    spread = band(count, 700, 5200, r, slope=1) * np.interp(np.linspace(0, 1, count), (0, 0.05, 0.3, 1), (0, 1, 0.45, 0)) * (0.7 + 0.3 * band(count, 3, 25, r, slope=1))
    return mix((0.9, 0, spread), (0.8, 0, thump(210, 78, 0.035, 0.28, 0.003)), (0.55, 0.04, bubbles(0.8, 60, 1.6, 7, r, lambda g: g.uniform(0, 1) ** 1.6)),
               (0.25, 0, rough(zap(700, 150, 0.6, 2, 3, 0.52), 44, 0.6, r)))


# Thorn: wood, string, and feathers.


def quill_ready(r):
    clicks = [(0.8, t, mix((1.0, 0, burst(1500, 7000, 0.012, r)), (0.6, 0, modes(r.uniform(700, 800), WOOD, 0.05, r)))) for t in (0, 0.075, 0.15, 0.225)]
    count = int(0.32 * RATE)
    creak = np.sin(TAU * np.cumsum(np.linspace(170, 330, count)) / RATE * 1.0) * band(count, 20, 90, r, slope=1)
    return mix(*clicks, (0.35, 0, creak * _swell(count, 0.7, 0.2)))


def quill_shot(r):
    k = r.uniform(0.95, 1.05)
    t = span(0.26)
    string = sum(np.sin(TAU * 196 * k * n * t * (1 + 0.02 * np.exp(-t / 0.03))) / n for n in range(1, 9)) * decay(t, 0.24)
    return mix((1.2, 0, burst(1300, 8000, 0.018, r, 0.0003)), (0.8, 0, modes(290 * k, WOOD, 0.13, r)), (0.5, 0.001, string), (0.7, 0, thump(260 * k, 125, 0.013, 0.1)),
               (0.5, 0.02, whoosh(0.26, 60, 0.008, r, 0.12, 0.5)))


def quill_hit(r):
    return mix((1.2, 0, burst(1500, 8000, 0.018, r, 0.0002)), (0.9, 0.001, modes(410 * r.uniform(0.92, 1.08), WOOD, 0.1, r)), (0.7, 0, thump(290, 120, 0.013, 0.1)),
               (0.3, 0.01, modes(150, WOOD, 0.2, r) * np.sign(np.sin(TAU * 34 * span(0.2)))))


# Cinder: pressure, gas, and fire.


def _flame(seconds, r, roar=0.8, hiss=0.5, cracks=40):
    """Fire: flames that lap, gas that hisses, and wood that cracks."""
    count = int(seconds * RATE)
    lap = np.clip(0.5 + 0.9 * band(count, 3, 16, r, slope=1), 0.1, 2)
    return mix((roar, 0, band(count, 90, 620, r, slope=1) * lap), (0.5 * roar, 0, band(count, 500, 2200, r, slope=1) * lap ** 1.5),
               (hiss, 0, band(count, 2800, 9000, r, slope=1) * np.clip(0.5 + 0.6 * band(count, 5, 30, r, slope=1), 0.05, 2)),
               (0.5, 0, grains(seconds, cracks, 1200, 7000, r, 0.003, lambda g: g.uniform(0, 1))))[:count]


def kiln_ready(r):
    gas = int(0.5 * RATE)
    return mix((0.6, 0, band(gas, 2200, 8000, r, slope=2) * _swell(gas, 0.8, 0.15)), (0.8, 0.0, burst(1200, 6500, 0.02, r)), (0.35, 0, modes(420, BAR[:4], 0.16, r)),
               (0.7, 0.4, burst(1700, 8000, 0.018, r)), (0.45, 0.42, _flame(0.3, r) * _swell(int(0.3 * RATE), 0.2, 0.7)))


def kiln_shot(r):
    # A charge leaves the tube with a hollow cough.
    k = r.uniform(0.96, 1.04)
    return mix((1.0, 0, burst(700, 6000, 0.035, r, 0.0004)), (1.0, 0, thump(240 * k, 92, 0.03, 0.24)), (0.7, 0.002, modes(182 * k, (1, 2.0, 3.0, 4.1), 0.2, r)),
               (0.6, 0.004, burst(260, 2200, 0.16, r)), (0.3, 0.03, burst(1500, 7000, 0.26, r, 0.03)))


def kiln_blast(r):
    return mix((1.6, 0, burst(900, 8000, 0.05, r)), (1.2, 0.002, burst(130, 1500, 0.32, r)), (1.25, 0, thump(150, 44, 0.05, 0.55)),
               (0.75, 0.05, _flame(1.0, r, 0.9, 0.5, 60) * np.exp(-3.4 * span(1.0))), (0.4, 0.08, grains(0.7, 60, 700, 6000, r, 0.007)))


def kiln_breath(r):
    fire = _flame(0.8, r, 1.0, 0.6, 50)
    return mix((1.0, 0, fire * np.interp(span(0.8), (0, 0.05, 0.5, 0.8), (0, 1, 0.75, 0))), (0.6, 0, burst(400, 3500, 0.09, r, 0.004)), (0.5, 0, thump(180, 80, 0.03, 0.2, 0.003)))


# Mirage: glass that is never quite in tune with itself.
GLASS = (1.0, 2.32, 4.25, 6.63)


def moon_ready(r):
    t = span(0.55)
    pitch = 659 * 2 ** (0.5 * t / t[-1])
    hum = np.sin(TAU * np.cumsum(pitch) / RATE) + 0.8 * np.sin(TAU * np.cumsum(pitch * 1.012) / RATE) + 0.3 * np.sin(TAU * np.cumsum(pitch * 2.32) / RATE)
    return mix((0.6, 0, hum * _swell(len(t), 0.8, 0.2)), (0.25, 0, _cloth(0.3, r)))


def moon_swing(r):
    return mix((1.0, 0, whoosh(r.uniform(0.17, 0.22), r.uniform(30, 35), 0.0068, r, 0.5, 0.4)), (0.16, 0.03, modes(r.uniform(850, 910), GLASS, 0.32, r, 0.5, 0.014)))


def moon_hit(r):
    return mix((1.3, 0, burst(1800, 9000, 0.022, r, 0.0002)), (0.85, 0.001, burst(450, 2100, 0.07, r)), (0.7, 0, thump(310, 112, 0.014, 0.12)),
               (0.42, 0.001, modes(880 * r.uniform(0.94, 1.06), GLASS, 0.42, r, 0.5, 0.016)), (0.25, 0.02, grains(0.16, 18, 3200, 9000, r, 0.003)))


def moon_throw(r):
    # The ring turns eleven times a second and sings past.
    seconds = 1.0
    t = span(seconds)
    turn = np.clip(np.sin(TAU * np.cumsum(np.linspace(13, 9, len(t))) / RATE), 0, 1) ** 1.6
    ring = np.sin(TAU * 740 * t + 0.6 * np.sin(TAU * 11 * t)) + 0.7 * np.sin(TAU * 749 * t) + 0.25 * np.sin(TAU * 1717 * t)
    flight = np.interp(t, (0, 0.06, 0.4, 1.0), (0, 1, 0.55, 0))
    return mix((0.9, 0, whoosh(0.24, 34, 0.008, r, 0.35, 0.5)), (0.75, 0.04, band(len(t), 700, 3800, r, slope=2) * turn * flight), (0.22, 0.04, ring * (0.35 + 0.65 * turn) * flight))


def vanish(r):
    # Breath drawn in on one side of the player, and let go on the other.
    count = int(0.3 * RATE)
    drawn = band(count, 900, 6500, r, slope=2) * (np.linspace(0, 1, count) ** 3)
    return mix((0.8, 0, drawn), (0.3, 0, modes(1318, GLASS[:3], 0.3, r, 0.4, 0.016)[::-1]), (0.8, 0.3, burst(900, 6500, 0.07, r)), (0.55, 0.3, thump(200, 92, 0.02, 0.16)),
               (0.3, 0.3, modes(990, GLASS, 0.5, r, 0.5, 0.016)))


# Wisp: lacquered paper, silk, and a small bell.


def _snap(r):
    ribs = [(0.4 + 0.12 * i, i * 0.011, burst(2000, 9000, 0.01, r)) for i in range(6)]
    return mix(*ribs, (0.5, 0.05, modes(r.uniform(520, 600), WOOD, 0.05, r)))


def fan_ready(r):
    return mix((1.0, 0, _snap(r)), (0.12, 0.06, modes(2637, BELL[:3], 0.4, r)), (0.4, 0.05, _cloth(0.2, r, 1500, 8000)))


def fan_swing(r):
    count = int(r.uniform(0.17, 0.22) * RATE)
    flutter = 0.55 + 0.45 * np.sin(TAU * r.uniform(46, 58) * np.arange(count) / RATE)
    return mix((0.9, 0, band(count, 1100, 7000, r, slope=2) * flutter * _swell(count, 0.45, 0.5)), (0.6, 0, whoosh(count / RATE, 20, 0.009, r, 0.5, 0.3)))


def fan_hit(r):
    return mix((1.0, 0, _snap(r)), (0.9, 0.004, burst(600, 3200, 0.05, r)), (0.6, 0, thump(320, 140, 0.012, 0.09)), (0.16, 0.004, modes(1976 * r.uniform(0.97, 1.03), BELL[:3], 0.28, r)))


def fan_gust(r):
    count = int(0.85 * RATE)
    blow = np.interp(np.linspace(0, 1, count), (0, 0.12, 0.4, 1), (0, 1, 0.6, 0))
    return mix((0.6, 0, _snap(r)), (0.9, 0.01, band(count, 260, 1500, r, slope=1) * blow * (0.75 + 0.25 * band(count, 4, 22, r, slope=1))),
               (0.6, 0.02, band(count, 1500, 7500, r, slope=1) * blow ** 2), (0.4, 0.01, thump(150, 80, 0.03, 0.18, 0.004)))


# Voices without words. They come through a mask: no deep notes, no bright ones, and the hollow of
# the shell. The game sets the pitch of each one, so eight of them share these files.


def _behind_mask(x, r, low=230, high=3000, hollow=0.00095):
    late = int(hollow * RATE)
    x = x + 0.55 * np.r_[np.zeros(late), x[:-late]] - 0.3 * np.r_[np.zeros(2 * late), x[:-2 * late]]
    padded = np.pad(x, 2400)
    f = np.maximum(np.fft.rfftfreq(len(padded), 1 / RATE), 1e-3)
    shape = 1 / np.sqrt((1 + (low / f) ** 4) * (1 + (f / high) ** 6))
    out = np.fft.irfft(np.fft.rfft(padded) * shape, len(padded))[2400:-2400]
    return np.tanh(1.6 * out / (np.abs(out).max() + 1e-9))


AH, OH, EH = (720, 1200, 2500), (480, 850, 2350), (540, 1650, 2450)


def _call(r, base, curve, vowels, seconds, breath, rough_part, rise_part=0.12, fall_part=0.5):
    """A voice on a pitch curve that moves from one vowel to the next."""
    count = int(seconds * RATE)
    pitch = base * np.interp(np.linspace(0, 1, count), np.linspace(0, 1, len(curve)), curve)
    mouth = tuple((loud, tuple(v[i] * 1.06 for v in vowels), width) for i, (loud, width) in enumerate(((1.0, 0.2), (0.7, 0.14), (0.3, 0.1))))
    return _throat(pitch, mouth, breath, rough_part, r, 0.9) * _swell(count, rise_part, fall_part)


def masked_effort(r):
    voice = _call(r, r.uniform(205, 235), (0.95, 1.15, 0.8), (EH, AH), r.uniform(0.15, 0.2), 0.5, 0.07)
    return mix((0.9, 0.02, _behind_mask(voice, r)), (0.35, 0, _behind_mask(burst(500, 3800, 0.18, r, 0.03), r)))


def masked_hurt(r):
    voice = _call(r, r.uniform(240, 280), (1.2, 1.05, 0.72), (AH, OH), r.uniform(0.17, 0.24), 0.35, 0.09, 0.05, 0.7)
    return mix((1.0, 0, _behind_mask(voice, r)))


def masked_fall(r):
    voice = _call(r, r.uniform(235, 255), (1.15, 1.0, 0.7, 0.5), (AH, OH, OH), 0.62, 0.55, 0.1, 0.05, 0.8)
    shell = mix((1.0, 0, burst(1800, 9000, 0.03, r)), (0.6, 0, modes(r.uniform(1450, 1650), GLASS, 0.12, r)), (0.7, 0.02, grains(0.32, 30, 2200, 8000, r, 0.005)))
    return mix((0.9, 0, _behind_mask(voice, r)), (0.75, 0.42, body_fall(r)), (0.4, 0.62, shell))


def masked_notice(r):
    # A short, rising "hm?" behind the shell.
    voice = _call(r, r.uniform(190, 215), (0.92, 0.95, 1.32), (OH, EH), r.uniform(0.24, 0.3), 0.3, 0.04, 0.2, 0.3)
    return mix((0.9, 0.05, _behind_mask(voice, r)), (0.35, 0, _cloth(0.22, r, 700, 4000)))


def _radio(x, r):
    """A soldier's radio: narrower still, overdriven, and closed by a burst of noise."""
    out = _behind_mask(x, r, 420, 2600, 0.0007)
    count = int(0.05 * RATE)
    return mix((1.0, 0.03, np.tanh(2.5 * out)), (0.4, 0, band(count, 900, 3400, r) * _swell(count, 0.2, 0.4)),
               (0.5, 0.03 + len(out) / RATE, band(count, 800, 3600, r) * _swell(count, 0.1, 0.6)))


def trooper_notice(r):
    # Two syllables nobody can understand.
    first = _call(r, r.uniform(135, 150), (1.0, 1.12), (EH, AH), 0.13, 0.25, 0.05, 0.15, 0.3)
    second = _call(r, r.uniform(140, 160), (1.25, 0.95), (OH, EH), 0.17, 0.25, 0.05, 0.1, 0.4)
    return _radio(mix((0.9, 0, first), (1.0, 0.16, second)), r)


def trooper_hurt(r):
    return _radio(_call(r, r.uniform(160, 190), (1.2, 1.0, 0.75), (AH, OH), r.uniform(0.14, 0.19), 0.4, 0.1, 0.05, 0.7), r)


def trooper_fall(r):
    voice = _radio(_call(r, 165, (1.15, 0.95, 0.65), (AH, OH), 0.36, 0.5, 0.11, 0.05, 0.8), r)
    return mix((0.8, 0, voice), (0.9, 0.3, body_fall(r)), (0.35, 0.47, gear_ready(r)))


def command(r):
    # A leader's order: a rough low horn of a voice, and the bell under it.
    voice = _call(r, 196, (0.9, 1.15, 1.1, 0.85), (OH, AH, AH), 0.5, 0.3, 0.05, 0.15, 0.35)
    return mix((1.0, 0.04, _behind_mask(voice, r)), (0.42, 0, modes(294, BRONZE, 1.0, r, 0.5)), (0.3, 0, burst(700, 4500, 0.04, r)))


def ordered(r):
    count = int(0.045 * RATE)
    click = lambda: band(count, 900, 3600, r) * _swell(count, 0.1, 0.5)
    return mix((0.8, 0, click()), (0.5, 0.05, _pip(988, 0.05, ((1, 1.0), (3, 0.3)))), (0.7, 0.11, click()))


def armor_step(r):
    return mix((0.7, 0, thump(140, 82, 0.018, 0.09, 0.003)), (0.45, 0, burst(300, 1700, 0.05, r, 0.002)),
               (0.25, r.uniform(0.02, 0.05), modes(r.uniform(1300, 2100), BAR[:3], 0.06, r)), (0.35, 0.01, _cloth(0.13, r, 700, 3500)))


def mended(r):
    return mix((0.6, 0, modes(587, BELL[:4], 0.6, r)), (0.5, 0.09, modes(880, BELL[:4], 0.6, r)), (0.3, 0, zap(300, 880, 0.35, 2, 0.8)))


# --- interface ------------------------------------------------------------------------------------
# Paper, ink, and a small glass: a cut of paper says that something happened, and one or two notes of
# D major pentatonic say what. Up is yes and forward, down is back, and the same note twice is no.
D5, E5, A5, B5, D6, E6, A6, B6, D7 = 587, 659, 880, 988, 1175, 1319, 1760, 1976, 2349


def _paper(seconds, r, low=1800, high=9000):
    count = int(seconds * RATE)
    fibre = np.interp(np.arange(count), np.linspace(0, count, max(int(seconds * 160), 4)), r.uniform(0.4, 1.0, max(int(seconds * 160), 4)))
    return band(count, low, high, r, slope=2) * fibre * _swell(count, 0.35, 0.5)


def _glass(note, seconds, r):
    return modes(note, BELL[:4], seconds, r, 0.7, 0.002)


def ui_move(r):
    return mix((1.0, 0, _glass(A6, 0.06, r)), (0.5, 0, burst(3500, 11000, 0.012, r)))


def ui_accept(r):
    return mix((0.8, 0, _glass(D6, 0.16, r)), (0.8, 0.045, _glass(A6, 0.26, r)), (0.6, 0, burst(1500, 9000, 0.02, r)), (0.4, 0, thump(260, 130, 0.015, 0.09)))


def ui_back(r):
    return mix((0.8, 0, _glass(A5, 0.14, r)), (0.75, 0.05, _glass(D5, 0.22, r)), (0.55, 0, burst(1200, 7000, 0.02, r)))


def ui_change(r):
    return mix((0.7, 0, _glass(E6, 0.05, r)), (0.8, 0, burst(2200, 9000, 0.01, r)))


def ui_deny(r):
    note = lambda: mix((1.0, 0, _pip(311, 0.075, ((1, 1.0), (2.02, 0.6), (3.1, 0.35), (4.2, 0.2)))), (0.5, 0, burst(600, 3500, 0.02, r)))
    return mix((1.0, 0, note()), (0.9, 0.11, note()))


def ui_open(r):
    return mix((0.9, 0, _paper(0.2, r)), (0.5, 0.05, thump(190, 95, 0.02, 0.13)), (0.4, 0.07, _glass(D6, 0.3, r)), (0.35, 0.11, _glass(E6, 0.32, r)))


def ui_close(r):
    return mix((0.9, 0, _paper(0.16, r, 1500, 7500)), (0.35, 0.04, _glass(E6, 0.2, r)), (0.4, 0.08, _glass(A5, 0.26, r)))


def ui_start(r):
    return mix((0.6, 0, _paper(0.3, r)), (0.6, 0.02, thump(170, 60, 0.04, 0.4)), *[(0.42, 0.03 + i * 0.05, _glass(note, 0.7, r)) for i, note in enumerate((D5, A5, D6, A6))])


def map_open(r):
    # A sheet unrolls, and its corners settle.
    return mix((1.0, 0, _paper(0.36, r, 1300, 8000)), (0.6, 0.3, _paper(0.07, r, 1000, 6000)), (0.4, 0.3, thump(180, 100, 0.015, 0.09)),
               (0.3, 0.1, _glass(A5, 0.4, r)), (0.28, 0.17, _glass(E6, 0.4, r)))


def map_close(r):
    return mix((1.0, 0, _paper(0.24, r, 1300, 7500)[::-1]), (0.55, 0.2, burst(900, 5000, 0.03, r)), (0.3, 0.05, _glass(E6, 0.22, r)), (0.3, 0.11, _glass(A5, 0.3, r)))


def pin_place(r):
    # A needle goes through paper into wood.
    return mix((0.9, 0, burst(2200, 10000, 0.012, r)), (0.8, 0.006, modes(620 * r.uniform(0.97, 1.03), WOOD, 0.07, r)), (0.4, 0.004, thump(300, 170, 0.01, 0.06)), (0.4, 0.02, _glass(B6, 0.24, r)))


def pin_remove(r):
    return mix((0.7, 0, _paper(0.07, r, 2200, 9000)), (0.6, 0.05, modes(480, WOOD, 0.05, r)), (0.4, 0.05, _glass(E6, 0.16, r)))


def target_set(r):
    return mix((0.6, 0, burst(1800, 9000, 0.015, r)), *[(0.6, i * 0.06, _glass(note, 0.24, r)) for i, note in enumerate((D6, A6, D7))])


def target_clear(r):
    return mix((0.6, 0, burst(1500, 7000, 0.015, r)), (0.6, 0, _glass(A6, 0.16, r)), (0.6, 0.06, _glass(D6, 0.24, r)))


def map_found(r):
    # The one long sound of the interface: a new place is worth a moment.
    return mix((0.5, 0, _paper(0.3, r)), *[(0.5 - 0.05 * i, 0.04 + 0.09 * i, _glass(note, 1.1, r)) for i, note in enumerate((A5, D6, E6, A6))])


def area_enter(r):
    # A stroke of ink across the screen.
    return mix((0.8, 0, _paper(0.34, r, 900, 6000)), (0.4, 0.05, _glass(D5, 0.9, r)), (0.35, 0.1, _glass(A5, 0.9, r)), (0.35, 0.02, thump(150, 74, 0.03, 0.25)))


def travel_out(r):
    count = int(0.42 * RATE)
    return mix((1.0, 0, whoosh(0.34, 26, 0.01, r, 0.7, 0.8)), (0.5, 0, _paper(0.3, r)), (0.35, 0.02, np.sin(TAU * np.cumsum(np.geomspace(294, 1175, count)) / RATE) * _swell(count, 0.8, 0.2)))


def travel_in(r):
    return mix((1.0, 0, whoosh(0.4, 24, 0.011, r, 0.2, 0.7)), (0.5, 0.02, thump(180, 70, 0.03, 0.25)), (0.4, 0.05, _glass(D6, 0.6, r)), (0.35, 0.1, _glass(A6, 0.6, r)))


def lock_on(r):
    return mix((0.7, 0, burst(3000, 11000, 0.01, r)), (0.7, 0, _glass(E6, 0.07, r)), (0.7, 0.045, _glass(B6, 0.12, r)))


def lock_off(r):
    return mix((0.6, 0, burst(2500, 9000, 0.01, r)), (0.7, 0, _glass(B5, 0.1, r)))


def energy_full(r):
    # The ultimate is ready.
    return mix((0.4, 0, zap(294, 1175, 0.3, 2, 1.0) * _swell(int(0.3 * RATE), 0.7, 0.3)), *[(0.5, 0.2 + i * 0.03, _glass(note, 0.8, r)) for i, note in enumerate((D6, A6, D7))])


def _closed(x, count):
    """A loop without a seam: what runs past the end is folded over the start."""
    lap = len(x) - count
    fade = np.sin(np.pi / 2 * np.linspace(0, 1, lap)) ** 2
    out = x[:count].copy()
    out[:lap] = out[:lap] * np.sqrt(fade) + x[count:] * np.sqrt(1 - fade)
    return out


def fire(count, r):
    seconds = count / LOOP_RATE
    return [_resampled(_closed(_flame(seconds + 0.5, r, 0.9, 0.35, 60), int(seconds * RATE)))]


def poison(count, r):
    # It simmers and breathes.
    seconds = count / LOOP_RATE
    long = int((seconds + 0.5) * RATE)
    simmer = 0.8 * bubbles(seconds + 0.5, 170, 1.4, 6, r)[:long]
    breath = 0.35 * band(long, 500, 3600, r, slope=1) * (0.6 + 0.4 * band(long, 1, 7, r, slope=1))
    return [_resampled(_closed(simmer + breath, int(seconds * RATE)))]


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
# The Masked are duller than the player.
MASK = _bright(-3, 2, 1) + _glue(5, 14)
MASK_AIR = _bright(-5, 2, 1)
DRY = []

# name: (recipe, variations, loudness, chain, seconds of tail)
# Loudness is the loudest 400 ms in LUFS. The rare, great moments lead; sounds that repeat many
# times a second sit well below them, and steps lie under everything.
LOUDNESS = {
    "ultimate": (ultimate, 3, -14, GREAT, 0.1), "slam": (slam, 3, -14, GREAT, 0.1), "break": (broken, 3, -14, GREAT, 0.1),
    "parry": (parry, 3, -17, _bright(-2, 3, 3) + _glue(4, 12), 0.1), "daze": (daze, 3, -16, GREAT, 0.1),
    "hit_heavy": (hit_heavy, 4, -17, BLOW, 0.1), "stone_break": (stone_break, 3, -17, GREAT, 0.1),
    "perfect_dodge": (perfect_dodge, 3, -17, SHINE, 0.7), "hit_light": (hit_light, 5, -19, BLOW, 0.1),
    "pistol_shot": (pistol_shot, 4, -20, SHOT, 0.1), "hurt": (hurt, 3, -19, BLOW, 0.1),
    "tree_fall": (tree_fall, 3, -17, GREAT, 0.1), "tree_crack": (tree_crack, 3, -19, BLOW, 0.1),
    "wood_chop": (wood_chop, 5, -20, BLOW, 0.1),
    "stone_chip": (stone_chip, 4, -21, BLOW, 0.1), "rifle_shot": (rifle_shot, 6, -23, SHOT, 0.1),
    "sniper_shot": (sniper_shot, 4, -16, GREAT, 0.1), "scope_in": (scope_in, 2, -30, DRY, 0.05),
    "charged": (charged, 3, -22, SHINE, 0.5), "swing_heavy": (swing_heavy, 3, -22, AIR, 0.2),
    "hit_shot": (hit_shot, 5, -25, _glue(5, 4), 0.1), "swing_light": (swing_light, 4, -25, AIR, 0.15),
    "dodge": (dodge, 3, -25, AIR, 0.15), "draw": (draw, 4, -26, AIR, 0.1), "reload_seat": (reload_seat, 3, -26, AIR, 0.1),
    "reload_out": (reload_out, 3, -27, AIR, 0.1),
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

def _table(chain, tail, **rows):
    for name, row in rows.items():
        LOUDNESS[name] = (*row, chain, tail)


# The player's other weapons and moves.
_table(AIR, 0.15, saw_swing=(saw_swing, 4, -23), saw_swing_heavy=(saw_swing_heavy, 3, -21),
       saw_draw=(saw_draw, 3, -25), gun_draw=(gun_draw, 3, -26), stow=(stow, 3, -30), switch=(switch, 4, -23))
_table(BLOW, 0.1, saw_hit=(saw_hit, 5, -18.5), saw_hit_heavy=(saw_hit_heavy, 4, -16.5))
_table(GREAT, 0.1, ultimate_saw=(ultimate_saw, 3, -14), ultimate_gun=(ultimate_gun, 3, -16))
_table(STEP, 0.05, jump=(jump, 4, -31), player_fall=(body_fall, 3, -22))
_table(SHINE, 0.5, rise=(rise, 2, -24))
# Warnings lie above every sound but the great blows.
_table(DRY, 0.05, warning_parry=(warning_parry, 3, -21), warning_dodge=(warning_dodge, 3, -20), glint=(glint, 3, -28))
# The Masked: what each weapon does.
_table(MASK_AIR, 0.1, trooper_ready=(gear_ready, 4, -30), fang_swing=(fang_swing, 4, -26), bill_swing=(bill_swing, 4, -26),
       verdict_ready=(verdict_ready, 3, -27), verdict_swing=(verdict_swing, 4, -23), knell_ready=(knell_ready, 3, -27),
       knell_swing=(knell_swing, 4, -23), hook_ready=(hook_ready, 3, -28), hook_swing=(hook_swing, 4, -24),
       hush_ready=(hush_ready, 3, -30), hush_swing=(hush_swing, 5, -27), quill_ready=(quill_ready, 3, -28),
       kiln_ready=(kiln_ready, 3, -28), moon_ready=(moon_ready, 3, -29), moon_swing=(moon_swing, 4, -26),
       moon_throw=(moon_throw, 3, -24), vanish=(vanish, 3, -24), fan_ready=(fan_ready, 3, -29), fan_swing=(fan_swing, 5, -26),
       fan_gust=(fan_gust, 3, -22))
_table(MASK, 0.1, fang_hit=(fang_hit, 4, -21), bill_hit=(bill_hit, 4, -21), rasp_shot=(rasp_shot, 6, -24), rasp_hit=(rasp_hit, 4, -26),
       verdict_hit=(verdict_hit, 4, -18), knell_hit=(knell_hit, 4, -18), gate_hit=(gate_hit, 3, -18), shield_block=(shield_block, 4, -23),
       hook_hit=(hook_hit, 4, -19), hush_hit=(hush_hit, 4, -21), quill_shot=(quill_shot, 4, -23), quill_hit=(quill_hit, 4, -24),
       kiln_shot=(kiln_shot, 4, -20), kiln_breath=(kiln_breath, 3, -20), moon_hit=(moon_hit, 4, -21), fan_hit=(fan_hit, 4, -23),
       hush_burst=(hush_burst, 3, -20))
_table(GREAT, 0.1, verdict_slam=(verdict_slam, 3, -15), hook_slam=(hook_slam, 3, -16), kiln_blast=(kiln_blast, 4, -16))
# Their voices, their steps, and what happens to them.
_table(DRY, 0.05, masked_effort=(masked_effort, 5, -29), masked_hurt=(masked_hurt, 5, -26), masked_notice=(masked_notice, 4, -27),
       trooper_notice=(trooper_notice, 5, -28), trooper_hurt=(trooper_hurt, 5, -27), ordered=(ordered, 3, -30), mended=(mended, 3, -26))
_table(STEP, 0.05, masked_fall=(masked_fall, 3, -20), trooper_fall=(trooper_fall, 4, -21), armor_step=(armor_step, 6, -34))
_table(MASK, 0.1, command=(command, 3, -20))
# The interface. Moving is nearly silent, and only a discovery is long.
_table(DRY, 0.05, ui_move=(ui_move, 4, -34), ui_accept=(ui_accept, 3, -26), ui_back=(ui_back, 3, -28), ui_change=(ui_change, 4, -32),
       ui_deny=(ui_deny, 3, -27), ui_open=(ui_open, 3, -27), ui_close=(ui_close, 3, -28), ui_start=(ui_start, 2, -22),
       map_open=(map_open, 3, -26), map_close=(map_close, 3, -28), pin_place=(pin_place, 3, -26), pin_remove=(pin_remove, 3, -29),
       target_set=(target_set, 3, -26), target_clear=(target_clear, 3, -29), lock_on=(lock_on, 3, -29), lock_off=(lock_off, 3, -32),
       energy_full=(energy_full, 2, -24))
_table(SHINE, 0.4, map_found=(map_found, 2, -24), area_enter=(area_enter, 2, -26), travel_out=(travel_out, 2, -24), travel_in=(travel_in, 2, -24))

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
# Short loops for ground that goes on hurting: (recipe, loudness, seconds).
AIR_LOUDNESS.update({"fire": (fire, -31, 4), "poison": (poison, -33, 4)})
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
    recipe, target, *seconds = AIR_LOUDNESS[name]
    rng = np.random.default_rng([ord(letter) for letter in name])
    count = LOOP_RATE * (seconds[0] if seconds else LOOP_SECONDS)
    # Loud loops, turned down in the game, keep the quiet parts above 16-bit noise.
    write(AMBIENCE / (name + ".wav"), level(list(recipe(count, rng)), target + (0 if seconds else 18), LOOP_RATE), LOOP_RATE)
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
