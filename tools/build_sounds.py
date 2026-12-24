#!/usr/bin/env python3
"""Builds every sound of the game from noise and sine waves; nothing is sampled.

python tools/build_sounds.py [--soundcraft PATH] [name ...]

Needs numpy, and SoundCraft's command line (https://getartcraft.com/apps/soundcraft) for the
saturation, compression, and room of the finished sounds. Writes 48 kHz mono files,
assets/audio/combat/<name>_<n>.wav, and stereo loops in assets/audio/ambience/.

Each sound is a stack of short layers: a crack that says when, a body that says how heavy, a
low thump that is felt, and a tail that says where. The files are levelled by loudness, not by
peak; LOUDNESS is the mix of the game.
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
LOOP_SECONDS = 16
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
    t = span(seconds)
    return band(len(t), low, high, rng) * decay(t, seconds, attack)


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
    return mix((1.0, 0, burst(2200, 11000, 0.035, r)), (0.9, 0.001, burst(350, 2400, 0.1, r)),
               (0.95, 0, thump(260 * k, 95, 0.016, 0.16)), (0.28, 0.002, modes(1850 * k, BAR, 0.34, r)),
               (0.22, 0.004, zap(3800 * k, 900, 0.09)), (0.18, 0.03, grains(0.16, 24, 2500, 9000, r)))


def hit_heavy(r):
    k = r.uniform(0.93, 1.07)
    return mix((1.0, 0, burst(1500, 10000, 0.05, r)), (1.1, 0.002, burst(180, 1600, 0.2, r)),
               (1.35, 0, thump(210 * k, 52, 0.028, 0.38)), (0.6, 0.002, thump(420, 130, 0.02, 0.14)),
               (0.26, 0.003, modes(1020 * k, BAR, 0.6, r)), (0.25, 0.006, zap(2600 * k, 260, 0.2)),
               (0.3, 0.04, grains(0.34, 46, 900, 7000, r)))


def hit_shot(r):
    return mix((1.0, 0, burst(2500, 12000, 0.022, r)), (0.6, 0, thump(620, 190, 0.012, 0.07)),
               (0.35, 0.001, zap(r.uniform(4200, 5200), 1100, 0.07)), (0.2, 0.012, grains(0.09, 12, 3000, 9000, r)))


def _shot(r, weight, length):
    """Mechanism, crack, body, low end, discharge, and the shot rolling away."""
    k = r.uniform(0.96, 1.04)
    return mix((1.0, 0.002, burst(1800, 13000, 0.03, r, 0.0002)), (1.0, 0.003, burst(300, 2600, 0.11 * length, r)),
               (weight, 0.002, thump(230 * k, 62, 0.02, 0.2 * length)), (0.42, 0.003, zap(4600 * k, 520, 0.13 * length, 5, 2.6)),
               (0.16, 0.0, modes(3300 * k, BAR[:3], 0.05, r)), (0.14, 0.045 * length, modes(2500 * k, BAR[:3], 0.06, r)),
               (0.17, 0.03, burst(140, 1500, 0.55 * length, r, 0.02)))


def pistol_shot(r):
    return _shot(r, 1.15, 1.0)


def rifle_shot(r):
    return _shot(r, 0.9, 0.62)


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
    return mix((1.0, 0, burst(900, 11000, 0.07, r)), (1.0, 0.004, burst(120, 1800, 0.55, r)),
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
               (0.7, cut, burst(150, 1800, 0.45, r)), (0.35, cut, modes(587, BELL, 1.0, r)),
               (0.25, cut, modes(880, BELL, 1.0, r)))


def slam(r):
    return mix((1.0, 0, burst(800, 9000, 0.06, r)), (1.25, 0.003, burst(110, 1300, 0.45, r)),
               (1.3, 0, thump(170, 44, 0.045, 0.6)), (0.7, 0.002, thump(330, 105, 0.03, 0.22)),
               (0.6, 0.05, grains(0.75, 110, 400, 6000, r, 0.012)), (0.3, 0.04, burst(90, 600, 0.9, r, 0.04)))


def hurt(r):
    return mix((0.6, 0, burst(700, 5000, 0.04, r)), (1.0, 0.001, burst(220, 1400, 0.13, r)),
               (1.1, 0, thump(230, 78, 0.025, 0.2)), (0.16, 0.01, zap(700, 220, 0.18, 3, 2)))


def stone_chip(r):
    k = r.uniform(0.85, 1.15)
    return mix((1.0, 0, burst(1600, 10000, 0.03, r)), (0.6, 0, modes(1150 * k, (1, 1.71, 2.43, 3.9), 0.06, r)),
               (0.5, 0, thump(420 * k, 210, 0.012, 0.07)), (0.55, 0.035, grains(0.26, 20, 1500, 7500, r, 0.007)))


def stone_break(r):
    k = r.uniform(0.9, 1.1)
    return mix((1.0, 0, burst(1000, 9500, 0.05, r)), (1.0, 0.002, burst(160, 1900, 0.32, r)),
               (1.0, 0, thump(210 * k, 62, 0.035, 0.36)), (0.4, 0, modes(480 * k, (1, 1.63, 2.51, 3.72), 0.12, r)),
               (0.85, 0.05, grains(0.75, 85, 500, 5500, r, 0.014)), (0.35, 0.3, grains(0.6, 26, 900, 6000, r, 0.01)))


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
    return [("eq_7band", {"low_shelf_freq": 130, "low_shelf_gain": low, "low_mid_freq": 320, "low_mid_gain": -3,
                          "high_mid_freq": 3400, "high_mid_gain": presence, "high_shelf_freq": 7500, "high_shelf_gain": top})]


def _room(amount, seconds, size=40):
    return [("room_reverb", {"mix": amount, "decay": seconds, "size": size, "pre_delay": 8, "low_cut": 180})]


def _plate(amount, seconds):
    return [("plate_reverb", {"mix": amount, "decay": seconds, "pre_delay": 12, "low_cut": 400})]


BLOW = _bright(-3, 6, 5) + _glue(6, 6) + _room(9, 0.4)
GREAT = _bright(-2, 5, 4) + _glue(7, 10) + _room(14, 0.9, 65)
SHOT = _bright(-2, 6, 5) + _glue(9, 3, 4) + _room(13, 0.6, 60)
AIR = _bright(-4, 4, 4) + _room(7, 0.35)
SHINE = _plate(16, 1.1)
STEP = _glue(2, 8, 2)
DRY = []

# name: (recipe, variations, loudness, chain, seconds of tail)
# Loudness is the loudest 400 ms in LUFS. The rare, great moments lead; sounds that repeat many
# times a second sit well below them, and steps lie under everything.
LOUDNESS = {
    "ultimate": (ultimate, 1, -14, GREAT, 0.6), "slam": (slam, 3, -14, GREAT, 0.6), "break": (broken, 1, -14, GREAT, 0.6),
    "parry": (parry, 3, -17, _bright(-2, 3, 3) + _glue(4, 5) + SHINE, 0.6), "daze": (daze, 1, -16, GREAT, 0.5),
    "hit_heavy": (hit_heavy, 4, -17, BLOW, 0.3), "stone_break": (stone_break, 3, -17, GREAT, 0.5),
    "perfect_dodge": (perfect_dodge, 1, -17, SHINE, 0.7), "hit_light": (hit_light, 5, -19, BLOW, 0.2),
    "pistol_shot": (pistol_shot, 4, -20, SHOT, 0.4), "hurt": (hurt, 3, -19, BLOW, 0.2), "warning": (warning, 1, -20, DRY, 0.1),
    "stone_chip": (stone_chip, 4, -21, BLOW, 0.2), "rifle_shot": (rifle_shot, 6, -23, SHOT, 0.25),
    "charged": (charged, 1, -22, SHINE, 0.5), "swing_heavy": (swing_heavy, 3, -22, AIR, 0.2),
    "hit_shot": (hit_shot, 5, -25, _glue(5, 4), 0.1), "swing_light": (swing_light, 4, -25, AIR, 0.15),
    "dodge": (dodge, 3, -25, AIR, 0.15), "draw": (draw, 2, -26, SHINE, 0.4), "reload_seat": (reload_seat, 1, -26, AIR, 0.1),
    "reload_out": (reload_out, 1, -27, AIR, 0.1), "ui_accept": (ui_accept, 1, -26, DRY, 0.05), "ui_move": (ui_move, 1, -32, DRY, 0.05),
    "step_concrete": (step_concrete, 6, -33, STEP + _room(8, 0.4), 0.15), "step_rock": (step_rock, 6, -33, STEP, 0.05),
    "step_snow": (step_snow, 6, -33, STEP, 0.05), "step_soil": (step_soil, 6, -34, STEP, 0.05),
    "step_sand": (step_sand, 6, -35, STEP, 0.05), "step_grass": (step_grass, 6, -35, STEP, 0.05),
}

# --- air of each area ---------------------------------------------------------------------


def _slow(count, periods, rng, low=0.0):
    """A level that wanders between `low` and 1 and meets itself at the loop's end."""
    t = np.arange(count) / count
    out = sum(np.sin(TAU * (p * t + rng.uniform())) / np.sqrt(i + 1) for i, p in enumerate(periods))
    out = (out - out.min()) / (out.max() - out.min())
    return low + (1 - low) * out


def _place(out, start, samples, level, pan):
    """Adds a sound to a loop, around its end if need be."""
    index = (int(start) + np.arange(len(samples))) % out.shape[1]
    out[0, index] += samples * level * np.cos(pan * np.pi / 2)
    out[1, index] += samples * level * np.sin(pan * np.pi / 2)


def _wind(count, rng, low, high, periods, floor, whistles=()):
    out = np.zeros((2, count))
    gust = _slow(count, periods, rng, floor)
    for side in range(2):
        out[side] = band(count, low, high, rng, LOOP_RATE, 1) * gust
        for pitch, level in whistles:
            tone = band(count, pitch * 0.94, pitch * 1.06, rng, LOOP_RATE, 6)
            out[side] += tone * level * _slow(count, periods, rng) ** 2
    return out


def _chirp(rng):
    """One small bird: a few quick whistled notes."""
    notes = []
    base = rng.uniform(2800, 4600)
    for _ in range(rng.integers(2, 6)):
        t = np.arange(int(rng.uniform(0.05, 0.13) * LOOP_RATE)) / LOOP_RATE
        pitch = base * rng.uniform(0.85, 1.2) * (1 + rng.uniform(-0.18, 0.18) * t / t[-1])
        pitch *= 1 + 0.03 * np.sin(TAU * rng.uniform(18, 34) * t)
        notes += [np.sin(TAU * np.cumsum(pitch) / LOOP_RATE) * np.hanning(len(t)), np.zeros(int(rng.uniform(0.03, 0.09) * LOOP_RATE))]
    return np.concatenate(notes)


def air_meadow(count, r):
    out = _wind(count, r, 180, 1100, (1, 2, 3, 5), 0.35) * 0.5
    out += _wind(count, r, 2200, 7000, (1, 2, 3, 5), 0.05) * 0.16
    for _ in range(9):
        _place(out, r.uniform(0, count), _chirp(r), r.uniform(0.03, 0.12), r.uniform(0.1, 0.9))
    return out


def air_snow(count, r):
    return _wind(count, r, 120, 700, (1, 2, 3), 0.25, ((420, 0.35), (640, 0.25), (910, 0.12)))


def air_desert(count, r):
    return _wind(count, r, 90, 900, (1, 2, 3, 4), 0.2, ((300, 0.2),)) + 0.14 * _wind(count, r, 3500, 9000, (2, 3, 5), 0.0)


def air_coast(count, r):
    out = _wind(count, r, 100, 600, (1, 2), 0.5) * 0.3
    t = np.arange(count) / count
    for side in range(2):
        wave_in = np.clip(np.sin(TAU * (2 * t + 0.03 * side)), 0, 1) ** 1.5 + 0.6 * np.clip(np.sin(TAU * (3 * t + 0.4 + 0.03 * side)), 0, 1) ** 2
        out[side] += band(count, 250, 3500, r, LOOP_RATE, 1) * (0.12 + 0.7 * wave_in)
    return out


def air_city(count, r):
    out = _wind(count, r, 70, 420, (1, 2, 3), 0.35, ((196, 0.3), (294, 0.16)))
    t = np.arange(count) / LOOP_RATE
    hum = sum(level * np.sin(TAU * f * t) for f, level in ((60, 0.05), (120, 0.035), (240, 0.012)))
    out += hum * _slow(count, (3, 7, 11), r, 0.3)
    for _ in range(4):
        long = np.arange(int(1.6 * LOOP_RATE)) / LOOP_RATE
        pitch = r.uniform(240, 520)
        creak = sum(np.sin(TAU * pitch * k * (1 + 0.02 * np.sin(TAU * 0.7 * long)) * long) / k for k in BAR[:3])
        _place(out, r.uniform(0, count), creak * np.hanning(len(long)) ** 2, r.uniform(0.02, 0.05), r.uniform(0.1, 0.9))
    for _ in range(5):
        spark = band(int(0.12 * LOOP_RATE), 2500, 9000, r, LOOP_RATE) * (r.random(int(0.12 * LOOP_RATE)) > 0.985)
        _place(out, r.uniform(0, count), spark, r.uniform(0.2, 0.5), r.uniform(0.1, 0.9))
    return out


AIR_LOUDNESS = {"meadow": (air_meadow, -40), "snow": (air_snow, -37), "desert": (air_desert, -39), "coast": (air_coast, -37), "city": (air_city, -39)}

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


def trim(x):
    """Ends the sound where nobody hears it any more, with a short fade."""
    loud = np.nonzero(np.abs(x) > np.abs(x).max() * 10 ** (-54 / 20))[0]
    x = x[: loud[-1] + 1].copy()
    fade = min(int(0.03 * RATE), len(x))
    x[-fade:] *= np.linspace(1, 0, fade) ** 2
    return x


def build(job):
    soundcraft, folder, name, number = job
    recipe, count, target, chain, tail = LOUDNESS[name]
    rng = np.random.default_rng([ord(letter) for letter in name] + [number])
    samples = np.pad(recipe(rng), (0, int(tail * RATE)))
    title = "%s_%d" % (name, number)
    if chain:
        samples = finish(soundcraft, samples, chain, folder, title)
    samples = trim(without_rumble(samples))
    write(SOUNDS / (title + ".wav"), level([samples], target, RATE), RATE)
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
