#!/usr/bin/env python3
"""Synthesizes the combat sound effects from noise and sine waves; nothing is sampled.

python tools/build_combat_sounds.py

Writes assets/audio/combat/<name>.wav: 16-bit mono at 32 kHz.
"""

from __future__ import annotations

import array
import math
import random
import wave
from pathlib import Path

RATE = 32000
OUTPUT = Path(__file__).resolve().parents[1] / "assets" / "audio" / "combat"
TAU = 2.0 * math.pi


def noise(seconds, low, high, shape, seed=1, sweep=None):
    """Filtered noise; low and high are the band's edges in Hz, sweep moves both by a factor over time."""
    source, out = random.Random(seed), []
    fast = slow = 0.0
    count = int(seconds * RATE)
    for i in range(count):
        t = i / count
        scale = sweep(t) if sweep else 1.0
        value = source.uniform(-1.0, 1.0)
        fast += (value - fast) * (1.0 - math.exp(-TAU * high * scale / RATE))
        slow += (fast - slow) * (1.0 - math.exp(-TAU * low * scale / RATE))
        out.append((fast - slow) * shape(t))
    return out


def tone(seconds, start, end, shape, overtones=((1.0, 1.0),)):
    """A sine that glides from one pitch to another, with overtones as (ratio, level)."""
    out, phase = [], 0.0
    count = int(seconds * RATE)
    for i in range(count):
        t = i / count
        phase += start * (end / start) ** t / RATE
        out.append(sum(level * math.sin(TAU * phase * ratio) for ratio, level in overtones) * shape(t))
    return out


def fade(power, attack=0.005):
    return lambda t: min(t / attack, 1.0) * (1.0 - t) ** power


def swell(peak, power=2.0):
    """Rises to its loudest at peak, then falls: air moved by a blade."""
    return lambda t: (t / peak) ** power if t < peak else ((1.0 - t) / (1.0 - peak)) ** power


def mix(*layers):
    """Layers are (level, start in seconds, samples)."""
    length = max(int(start * RATE) + len(samples) for _, start, samples in layers)
    out = [0.0] * length
    for level, start, samples in layers:
        first = int(start * RATE)
        for i, value in enumerate(samples):
            out[first + i] += value * level
    return out


def save(name, samples, loudness):
    peak = max(abs(value) for value in samples)
    # A soft clip keeps the body of the sound loud without a harsh edge.
    shaped = [math.tanh(1.6 * value / peak) / math.tanh(1.6) * loudness for value in samples]
    data = array.array("h", (int(value * 32767) for value in shaped))
    with wave.open(str(OUTPUT / (name + ".wav")), "wb") as file:
        file.setnchannels(1)
        file.setsampwidth(2)
        file.setframerate(RATE)
        file.writeframes(data.tobytes())


BELL = ((1.0, 1.0), (2.76, 0.55), (5.4, 0.3), (8.9, 0.15))


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    arc = lambda t: 0.5 + 1.3 * math.sin(math.pi * min(t * 1.3, 1.0))
    save("swing_light", noise(0.24, 700, 3800, swell(0.35), 2, arc), 0.5)
    save("swing_heavy", mix((1.0, 0, noise(0.42, 260, 1900, swell(0.4), 3, arc)), (0.35, 0.04, tone(0.36, 95, 60, swell(0.4)))), 0.62)
    save("hit_light", mix((1.0, 0, noise(0.13, 900, 6500, fade(4), 4)), (0.8, 0, tone(0.14, 260, 90, fade(3))),
                          (0.22, 0, tone(0.22, 1900, 1750, fade(4), BELL))), 0.68)
    save("hit_heavy", mix((1.0, 0, noise(0.26, 300, 4200, fade(4), 5)), (1.3, 0, tone(0.34, 170, 42, fade(2.4))),
                          (0.2, 0, tone(0.4, 1150, 1080, fade(4), BELL))), 0.85)
    save("hit_shot", mix((1.0, 0, noise(0.07, 1500, 8000, fade(4), 6)), (0.4, 0, tone(0.08, 900, 300, fade(3)))), 0.5)
    save("pistol_shot", mix((1.0, 0, noise(0.2, 350, 7000, fade(6), 7)), (0.9, 0, tone(0.16, 330, 60, fade(3))),
                            (0.35, 0, tone(0.12, 2600, 500, fade(3)))), 0.72)
    save("rifle_shot", mix((1.0, 0, noise(0.13, 500, 6000, fade(6), 8)), (0.8, 0, tone(0.11, 240, 70, fade(3))),
                           (0.25, 0, tone(0.08, 1900, 600, fade(3)))), 0.6)
    save("reload_out", mix((1.0, 0, noise(0.05, 1800, 7000, fade(3), 9)), (0.7, 0.07, noise(0.07, 700, 3500, fade(3), 10))), 0.45)
    save("reload_seat", mix((0.8, 0, noise(0.05, 900, 4500, fade(3), 11)), (1.0, 0.09, noise(0.05, 2000, 8000, fade(3), 12)),
                            (0.6, 0, tone(0.07, 300, 180, fade(3)))), 0.5)
    save("draw", mix((1.0, 0, noise(0.2, 1800, 7500, swell(0.25), 13)), (0.5, 0.03, tone(0.42, 1400, 2100, fade(3), BELL))), 0.4)
    save("dodge", noise(0.3, 350, 2600, swell(0.2), 14, lambda t: 1.4 - t), 0.5)
    save("perfect_dodge", mix((1.0, 0, tone(0.75, 660, 1320, fade(2.5), BELL)), (0.5, 0, noise(0.6, 900, 5000, swell(0.15), 15, lambda t: 1.6 - t))), 0.55)
    save("parry", mix((1.0, 0, tone(0.8, 1760, 1740, fade(3), BELL)), (0.8, 0, noise(0.12, 1500, 9000, fade(4), 16)),
                      (0.6, 0, tone(0.2, 220, 70, fade(3)))), 0.75)
    save("warning", mix((1.0, 0, tone(0.16, 880, 880, fade(1.5), ((1, 1), (2, 0.4)))), (1.0, 0.17, tone(0.24, 1175, 1175, fade(1.5), ((1, 1), (2, 0.4))))), 0.38)
    save("daze", mix((1.0, 0, tone(0.6, 1320, 440, fade(2), BELL)), (0.9, 0, tone(0.3, 140, 45, fade(2)))), 0.65)
    save("break", mix((1.0, 0, noise(0.6, 200, 5000, fade(3), 17)), (1.0, 0, tone(0.5, 200, 38, fade(2))),
                      (0.3, 0.05, tone(0.6, 900, 300, fade(3), BELL))), 0.8)
    save("charged", tone(0.3, 990, 1980, fade(2), BELL), 0.42)
    save("ultimate", mix((1.0, 0, tone(0.7, 220, 880, swell(0.6), ((1, 1), (1.5, 0.5), (2, 0.4)))), (0.6, 0, noise(0.7, 500, 6000, swell(0.6), 18, lambda t: 0.4 + t))), 0.65)
    save("slam", mix((1.0, 0, noise(0.7, 60, 1500, fade(3), 20)), (1.6, 0, tone(0.6, 110, 28, fade(2))),
                     (0.4, 0.02, noise(0.35, 1200, 6000, fade(5), 21))), 0.95)
    save("hurt", mix((1.0, 0, noise(0.16, 250, 2400, fade(3), 19)), (1.0, 0, tone(0.2, 190, 65, fade(2.4)))), 0.7)
    save("stone_chip", mix((1.0, 0, noise(0.09, 1400, 7500, fade(5), 22)), (0.7, 0, tone(0.07, 1250, 700, fade(4))),
                           (0.5, 0.05, noise(0.1, 2200, 8000, fade(4), 23)), (0.3, 0.11, noise(0.05, 1800, 7000, fade(4), 24))), 0.55)
    save("stone_break", mix((1.0, 0, noise(0.5, 120, 2600, fade(4), 25)), (1.2, 0, tone(0.32, 150, 40, fade(2.5))),
                            (0.8, 0, noise(0.08, 1500, 8000, fade(4), 26)), (0.5, 0.12, noise(0.09, 700, 4200, fade(4), 27)),
                            (0.42, 0.21, noise(0.08, 900, 5000, fade(4), 28)), (0.34, 0.33, noise(0.07, 1100, 5500, fade(4), 29)),
                            (0.25, 0.47, noise(0.06, 1300, 6000, fade(4), 30))), 0.85)
    save("wood_chop", mix((1.0, 0, noise(0.1, 300, 2600, fade(5), 32)), (1.1, 0, tone(0.13, 330, 150, fade(4), ((1, 1), (2.3, 0.5)))),
                          (0.4, 0.04, noise(0.07, 1200, 5000, fade(4), 33))), 0.62)
    cracks = [(0.9 - i * 0.05, 0.09 * i + 0.03 * (i % 3), noise(0.06, 500 + 150 * (i % 4), 4200, fade(5), 40 + i)) for i in range(9)]
    save("tree_crack", mix((0.5, 0, tone(0.95, 120, 70, swell(0.5), ((1, 1), (2.7, 0.4), (4.1, 0.25)))), *cracks), 0.7)
    save("tree_fall", mix((1.0, 0, noise(0.8, 80, 1400, fade(3), 50)), (1.4, 0, tone(0.45, 105, 32, fade(2.2))),
                          (0.6, 0.03, noise(1.1, 1800, 7000, fade(2.5), 51)), (0.4, 0.2, noise(0.1, 500, 3500, fade(4), 52))), 0.9)
    save("ui_move", tone(0.045, 1500, 1150, fade(3), ((1, 1), (2, 0.3))), 0.3)
    save("ui_accept", mix((1.0, 0, tone(0.12, 640, 1280, fade(3), ((1, 1), (2, 0.4)))), (0.5, 0, noise(0.05, 1800, 7000, fade(4), 31))), 0.45)
    print("Built %d sounds" % len(list(OUTPUT.glob("*.wav"))))


if __name__ == "__main__":
    main()
