#!/usr/bin/env python3
"""Builds the music of the opening and the ending film from sine waves and noise.

python tools/build_film_music.py [film_opening] [film_ending]

Needs numpy. Writes 32 kHz stereo files in assets/audio/music/. Nothing is sampled or quoted.

Both pieces grow from one lullaby in D major. Its head is three notes: a step down, then a fall of
a fifth (F# E A). The masked commander gets the head in the low strings, in minor (D C# F#). The
great tree gets it upside down, a step up and a leap of a fifth (D E B). The opening ends on the
first two notes of the head, without the third; the ending gives the third and comes home to D.
"""

from __future__ import annotations

import argparse
import itertools
import wave
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

RATE = 32000
MUSIC = Path(__file__).resolve().parents[1] / "assets" / "audio" / "music"
PEAK = 10 ** (-3 / 20)
TAU = 2 * np.pi
NAMES = ("C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B")

# Name: bass, notes of the pad, further notes the melody may rest on.
CHORDS = {
    "D": ("D", "D F# A", "E B"),
    "D/F#": ("F#", "D F# A", "E B"),
    "Bm7": ("B", "B D F# A", "E C#"),
    "Bm": ("B", "B D F#", ""),
    "Gmaj7": ("G", "G B D F#", "A E"),
    "G": ("G", "G A B D", "E F#"),
    "A": ("A", "A C# E", "B"),
    "A/G": ("G", "A C# E", "B"),
    "Asus": ("A", "A B E", "D"),
    "A7sus": ("A", "A B E G", "D"),
    "A7": ("A", "A C# E G", "B"),
    "Em7": ("E", "E G B D", "F# A"),
    "C": ("C", "C E G", "F# D B"),
    "Gm/A#": ("A#", "G A# D", "F F#"),
    "F#": ("F#", "F# A# C#", "E"),
}


def midi(name):
    return NAMES.index(name[:-1]) + 12 * (int(name[-1]) + 1)


def pitch_classes(text):
    return [NAMES.index(name) for name in text.split()]


def hertz(note):
    return 440.0 * 2 ** ((note - 69) / 12)


# --- the score ----------------------------------------------------------------------------
# A line is a list of bars; a bar is "note:beats" separated by spaces, and "-" is a rest.
# Every bar has three beats.

LULLABY = [
    "F#5:1.5 E5:.5 A4:1", "D5:1.5 C#5:.5 B4:1", "G4:1 B4:.5 F#5:1.5", "E5:3",
    "F#5:1.5 E5:.5 A5:1", "G5:1.5 F#5:.5 D5:1", "E5:1.5 D5:.5 B4:1",
]
LULLABY_CHORDS = ["D", "Bm7", "G", "A", "D/F#", "G", "Em7"]
# The left hand of the lullaby, one note a beat.
LEFT = {
    "D": "D3 A3 D4", "D/F#": "F#3 A3 D4", "Bm7": "B2 F#3 D4", "G": "G2 D3 B3",
    "A": "A2 E3 C#4", "Em7": "E3 G3 D4", "A7sus": "A2 G3 B3", "A7": "A2 E3 G3",
}


def higher(bar, octaves):
    out = []
    for item in bar.split():
        name, beats = item.split(":")
        out.append(item if name == "-" else "%s%d:%s" % (name[:-1], int(name[-1]) + octaves, beats))
    return " ".join(out)


class Score:
    """Bars with their times and chords, and the notes of each instrument in seconds."""

    def __init__(self, title, seconds, seed):
        self.title, self.seconds = title, seconds
        self.rng = np.random.default_rng(seed)
        self.bars = []  # start, length, chord
        self.notes = {"piano": [], "strings": [], "harp": [], "bells": []}
        self.written = []  # instrument, bar, beat, beats, note: what check() reads
        self.pads = []

    def section(self, start, chords, lengths):
        """Adds bars. `lengths` is one length or one for each bar. Returns the first bar's number."""
        first = len(self.bars)
        if np.isscalar(lengths):
            lengths = [lengths] * len(chords)
        for chord, length in zip(chords, lengths, strict=True):
            self.bars.append((start, length, chord))
            start += length
        return first

    def at(self, bar, beat):
        start, length, _ = self.bars[bar]
        return start + length * beat / 3

    def play(self, instrument, bar, note, beat, beats, force, ring=0.0, loose=0.012):
        begin = self.at(bar, beat) + float(np.clip(self.rng.normal(0, loose), -2 * loose, 2 * loose))
        length = self.bars[bar][1] * beats / 3 + ring
        force = float(np.clip(force * (1 + self.rng.normal(0, 0.06)), 0.03, 1))
        self.notes[instrument].append((max(begin, 0), note, length, force))
        self.written.append((instrument, bar, beat, beats, note))

    def line(self, instrument, bar, bars, force, ring=0.35, octave=0):
        """`force` is one strength, or a first and a last one for a rise or a fall."""
        first, last = (force, force) if np.isscalar(force) else force
        for index, text in enumerate(bars):
            beat = 0.0
            strength = first + (last - first) * index / max(len(bars) - 1, 1)
            for item in text.split():
                name, beats = item.split(":")
                beats = float(beats)
                if name != "-":
                    # Long notes carry the phrase, short ones pass.
                    accent = 0.82 if beats < 1 else 1.0 if beat == 0 else 0.92
                    self.play(instrument, bar + index, midi(name) + 12 * octave, beat, beats, strength * accent,
                              ring if beats >= 1 else 0.05)
                beat += beats

    def left_hand(self, bar, count, force):
        for index in range(bar, bar + count):
            for beat, name in enumerate(LEFT[self.bars[index][2]].split()):
                self.play("piano", index, midi(name), beat, 3 - beat, force * (1.0, 0.72, 0.8)[beat], 0.25)

    def arpeggio(self, bar, count, low, high, first, last):
        """Two plucked notes a beat, up through the chord and part of the way back."""
        for index in range(bar, bar + count):
            tones = pitch_classes(CHORDS[self.bars[index][2]][1])
            ladder = [note for note in range(low, high + 1) if note % 12 in tones]
            path = [0, 2, 3, 4, 3, 2] if index % 2 else [0, 1, 2, 4, 3, 1]
            force = first + (last - first) * (index - bar) / max(count - 1, 1)
            for step, rung in enumerate(path):
                self.play("harp", index, ladder[min(rung, len(ladder) - 1)], step / 2, 1.5,
                          force * (1 if step == 0 else 0.75 + 0.1 * (step % 2)), 0.6, 0.014)

    def pad(self, bar, count, voices=4, low=50, high=69, bass=True, tail=0.0):
        """Holds the chords. Each voice moves as little as it can, and keeps a note that stays."""
        chosen, before = [], None
        for index in range(bar, bar + count):
            before = lead(before, pitch_classes(CHORDS[self.bars[index][2]][1]), voices, low, high)
            chosen.append(before)
        lines = [[chord[voice] for chord in chosen] for voice in range(voices)]
        if bass:
            lines.append([36 + (NAMES.index(CHORDS[self.bars[index][2]][0]) - 4) % 12 + 4
                          for index in range(bar, bar + count)])
        for voice in lines:
            start = 0
            for index in range(1, count + 1):
                if index == count or voice[index] != voice[start]:
                    begin = self.at(bar + start, 0)
                    end = self.at(bar + index - 1, 3) + (tail if index == count else 0)
                    self.pads.append((begin, voice[start], end - begin, 1.0))
                    start = index

    def sprinkle(self, begin, end, count, top, bottom, force, chord=None):
        """Small bells. They come down from `top` to `bottom`, on notes of the chord of the moment."""
        for place in np.sort(self.rng.uniform(0, 1, count)):
            time = begin + (end - begin) * place
            name = chord or next(c for start, length, c in reversed(self.bars) if start <= time)
            goal = top + (bottom - top) * place + self.rng.normal(0, 3)
            tones = pitch_classes(CHORDS[name][1])
            note = min((n for n in range(72, 104) if n % 12 in tones), key=lambda n: abs(n - goal))
            self.notes["bells"].append((time, note, 3.0, force * float(self.rng.uniform(0.4, 1.0))))

    def check(self):
        """Every note must belong to its chord, or be short and come or leave by a step."""
        wrong = []
        for number, (instrument, bar, beat, beats, note) in enumerate(self.written):
            if note % 12 in pitch_classes(" ".join(CHORDS[self.bars[bar][2]])):
                continue
            beside = self.written[max(number - 1, 0):number] + self.written[number + 1:number + 2]
            if beats > 0.5 or not any(abs(other[4] - note) <= 2 for other in beside):
                wrong.append((instrument, bar, beat, NAMES[note % 12], self.bars[bar][2]))
        assert not wrong, wrong


def lead(before, tones, voices, low, high):
    """The voicing nearest to the last one that has every note of the chord and no semitone rub."""
    best, price = None, 1e9
    choice = [note for note in range(low, high + 1) if note % 12 in tones]
    for chord in itertools.combinations(choice, voices):
        if {note % 12 for note in chord} != set(tones) and len(tones) <= voices:
            continue
        gaps = [b - a for a, b in itertools.combinations(chord, 2)]
        if min(gaps) < 2 or 13 in gaps:
            continue
        cost = sum(max(b - a - 7, 0) for a, b in zip(chord, chord[1:]))
        cost += abs(np.mean(chord) - (low + high) / 2) * (0.4 if before else 2)
        if before:
            cost += sum(abs(a - b) for a, b in zip(chord, before))
        if cost < price:
            best, price = chord, cost
    return best


# --- the instruments ----------------------------------------------------------------------


def smooth(x):
    x = np.clip(x, 0, 1)
    return x * x * (3 - 2 * x)


def panned(mono, place):
    """`place` from -1, left, to 1, right."""
    angle = (place + 1) * np.pi / 4
    return np.stack([mono * np.cos(angle), mono * np.sin(angle)])


def soft_noise(count, low, high, rng):
    spectrum = np.fft.rfft(rng.standard_normal(count))
    f = np.maximum(np.fft.rfftfreq(count, 1 / RATE), 1e-3)
    out = np.fft.irfft(spectrum / np.sqrt((1 + (low / f) ** 4) * (1 + (f / high) ** 4)), count)
    return out / (np.std(out) + 1e-9)


def piano(note, length, force, rng):
    """A piano with felt before its strings: a soft, dark hammer. The stiff strings sharpen the high
    partials, the pair of strings of each key beats slowly, and the tone falls fast, then slowly."""
    release = 0.5
    t = np.arange(int((length + release) * RATE)) / RATE
    f0 = hertz(note)
    stiff = 0.00016 * 2 ** ((note - 48) / 14)
    long = 9.0 * 2 ** (-(note - 48) / 17)
    out = np.zeros((2, len(t)))
    for n in range(1, 25):
        f = f0 * n * np.sqrt(1 + stiff * n * n) / np.sqrt(1 + stiff)
        if f > 7000:
            break
        # The hammer hits at an eighth of the string, so every eighth partial is missing.
        size = abs(np.sin(np.pi * n / 8.3)) / np.sin(np.pi / 8.3) * n ** -1.25 * np.exp(-(f - f0) / (420 + 1500 * force))
        if size < 2e-4:
            continue
        life = long / (1 + 0.22 * (n - 1) + (f / 3800) ** 2)
        fall = 0.62 * np.exp(-6.9 * t / (life * 0.38)) + 0.38 * np.exp(-6.9 * t / (life * 1.25))
        for side, cents in enumerate((-0.55, 0.55)):
            tone = size * np.sin(TAU * f * 2 ** (cents / 1200) * t + rng.uniform(-0.4, 0.4)) * fall
            out += panned(tone, 0.3 * (side * 2 - 1))
    out *= smooth(t / (0.011 - 0.005 * force))
    knock = soft_noise(len(t), 60, 260, rng) * np.exp(-t / 0.022) * smooth(t / 0.004)
    felt = soft_noise(len(t), 500, 1600, rng) * np.exp(-t / 0.012) * smooth(t / 0.003)
    out += 0.05 * knock + 0.006 * felt
    out *= smooth((length + release - t) / release)
    return panned(0.5 * out.sum(0), np.clip((note - 64) / 60, -0.4, 0.4)) * 0.6 * force + out * 0.4 * force


def drone(note, length, rng, cut, attack, release, twins, slope, vibrato):
    """Many slightly detuned players on one note, spread from left to right."""
    t = np.arange(int((length + release) * RATE)) / RATE
    f0 = hertz(note)
    out = np.zeros((2, len(t)))
    for twin in range(twins):
        place = (twin / (twins - 1) * 2 - 1) * 0.75
        cents = np.linspace(-6, 6, twins)[twin] + rng.normal(0, 0.8)
        drift = 2.2 * np.sin(TAU * rng.uniform(0.07, 0.19) * t + rng.uniform(0, TAU))
        shake = vibrato * np.sin(TAU * rng.uniform(4.7, 5.5) * t + rng.uniform(0, TAU)) * smooth((t - 0.4) / 0.9)
        phase = TAU * f0 * np.cumsum(2 ** ((cents + drift + shake) / 1200)) / RATE
        swell = 1 + 0.16 * np.sin(TAU * rng.uniform(0.08, 0.2) * t + rng.uniform(0, TAU))
        voice = np.zeros_like(t)
        for n in range(1, 15):
            if f0 * n > 6500:
                break
            size = n ** -slope * np.exp(-f0 * n / cut)
            voice += size * np.sin(n * phase + rng.uniform(0, TAU))
        out += panned(voice * swell, place)
    out *= smooth(t / attack) * smooth((length + release - t) / release)
    # Low notes must not weigh more than high ones.
    return out / np.sqrt(twins)


def pad(note, length, force, rng):
    return drone(note, length, rng, 900, 1.3, 1.5, 5, 1.25, 0) * force


def strings(note, length, force, rng):
    out = drone(note, length, rng, 1300, 0.38, 0.75, 6, 0.95, 7)
    t = np.arange(out.shape[1]) / RATE
    bow = soft_noise(len(t), 700, 2200, rng) * 0.012 * np.abs(out).max()
    return (out + bow * smooth(t / 0.4) * smooth((t[-1] - t) / 0.7)) * force


def harp(note, length, force, rng):
    release = 0.4
    t = np.arange(int((length + release) * RATE)) / RATE
    f0 = hertz(note)
    out = np.zeros_like(t)
    for n in range(1, 16):
        if f0 * n > 7000:
            break
        # Plucked near the middle, by a fingertip.
        size = abs(np.sin(np.pi * n * 0.41)) * n ** -1.7 * np.exp(-f0 * n / (900 + 2200 * force))
        out += size * np.sin(TAU * f0 * n * (1 + 4e-5 * n * n) * t) * np.exp(-6.9 * t / (3.6 * 2 ** (-(note - 55) / 20) / n ** 0.6))
    out *= smooth(t / 0.004) * smooth((length + release - t) / release)
    return panned(out * force, np.clip((note - 66) / 22, -0.6, 0.6))


def bells(note, length, force, rng):
    """A small glass bell, far away: only its softest partials arrive."""
    t = np.arange(int((length + 1.0) * RATE)) / RATE
    f0 = hertz(note)
    out = np.zeros_like(t)
    for ratio, size, life in ((1, 1, 3.4), (2.0, 0.16, 2.2), (2.76, 0.1, 0.9), (5.4, 0.03, 0.35)):
        if f0 * ratio < 12000:
            out += size * np.sin(TAU * f0 * ratio * t + rng.uniform(0, TAU)) * np.exp(-6.9 * t / life)
    out *= smooth(t / 0.006) * smooth((length + 1.0 - t) / 1.0)
    return panned(out * force, rng.uniform(-0.85, 0.85))


PLAYERS = {"piano": piano, "strings": strings, "harp": harp, "bells": bells, "pad": pad}


def curve(seconds, *points):
    """The loudness of a group over time, through (second, decibel) points, rounded at each."""
    times, levels = zip(*points)
    t = np.arange(0, seconds, 0.05)
    line = np.interp(t, times, levels)
    window = np.hanning(25)
    line = np.convolve(np.pad(line, 12, "edge"), window / window.sum(), "valid")
    return 10 ** (np.interp(np.arange(int(seconds * RATE)) / RATE, t, line) / 20)


def perform(player, notes, seconds, rng):
    out = np.zeros((2, int(seconds * RATE)))
    with ThreadPoolExecutor(6) as pool:
        # Each note has its own dice, so the order of the work changes nothing.
        sounds = pool.map(lambda job: player(*job[0][1:], job[1]), zip(notes, rng.spawn(len(notes))))
        for (begin, *_), sound in zip(notes, sounds):
            start = int(begin * RATE)
            sound = sound[:, : max(out.shape[1] - start, 0)]
            out[:, start:start + sound.shape[1]] += sound
    return out


def convolve(x, y):
    count = x.shape[1] + y.shape[1] - 1
    size = 1 << (count - 1).bit_length()
    return np.fft.irfft(np.fft.rfft(x, size) * np.fft.rfft(y, size), size)[:, : x.shape[1]]


def hall(rng):
    """The answer of a wide, soft room: noise that fades, the high part first. It has no single
    echoes, so nothing in it can ring or flutter."""
    count = int(5.0 * RATE)
    t = np.arange(count) / RATE
    out = np.zeros((2, count))
    for low, high, life in ((90, 300, 3.4), (300, 900, 3.8), (900, 2400, 3.0), (2400, 6000, 1.8)):
        for side in range(2):
            out[side] += soft_noise(count, low, high, rng) * np.sqrt(high - low) * high ** -0.35 * np.exp(-6.9 * t / life)
    out *= smooth((t - 0.018) / 0.05) * smooth((t[-1] - t) / 0.5)
    return out / np.sqrt((out ** 2).sum(1, keepdims=True))


def wind(seconds, begin, top, end, rng):
    """The breath of the falling star."""
    count = int(seconds * RATE)
    t = np.arange(count) / RATE
    shape = smooth((t - begin) / (top - begin)) ** 2 * smooth((end - t) / (end - top))
    return np.stack([soft_noise(count, 900, 3200, rng) for _ in range(2)]) * shape


# --- the two pieces -----------------------------------------------------------------------


def film_opening():
    score = Score("film_opening", 114.0, 20)
    # 14 s: the empty city. The head of the lullaby, broken into pieces.
    a = score.section(14.2, ["Bm7", "Gmaj7", "D/F#", "Asus", "Gmaj7", "Em7"], 2.8)
    # 31 s: Sovra at the gate, and from 40 s the seven masks.
    b = score.section(31.0, ["Bm", "C", "F#", "Bm", "C", "Gm/A#", "F#"], [3.0] * 3 + [2.75] * 4)
    # 51 s: the World Tree. 62 s: the islands at night.
    c = score.section(51.0, ["G", "A/G", "D/F#", "Bm7", "Em7", "G", "Asus"], [2.7, 2.7, 2.75, 2.85, 3.0, 3.0, 3.0])
    # 71 s: the house. 100 s: the wide view. 107 s: the title.
    d = score.section(71.0, LULLABY_CHORDS + ["A7sus", "Em7", "D/F#", "G", "G"],
                      [3.1, 3.1, 3.1, 3.2, 3.1, 3.1, 3.15, 3.3, 3.85, 3.4, 3.6, 4.2])

    score.line("piano", a, ["F#5:1.5 E5:1.5", "B4:3", "-:1 A4:1 D5:1", "E5:3", "-:1 F#5:2", "D5:1 B4:2"], (0.42, 0.48), ring=1.2)
    for index, name in enumerate(["B2", "G2", "F#2", "A2", "G2", "E2"]):
        score.play("piano", a + index, midi(name), 0, 3, 0.3, 0.2)

    score.line("strings", b, ["D3:1.5 C#3:.5 F#2:1", "E3:1.5 D3:.5 G2:1", "F#3:1.5 E3:.5 C#3:1", "D3:1.5 C#3:.5 F#2:1",
                              "E3:1.5 D3:.5 G2:1", "G3:1.5 F3:.5 A#2:1", "F#3:2 C#3:1"], (0.95, 0.85), ring=0.1)
    score.line("strings", b, ["B1:3", "C2:3", "F#1:3", "B1:3", "C2:3", "A#1:3", "F#1:3"], (0.9, 0.75), ring=0.1)
    # One far key, struck seven times for seven masks, stays while the harmony below it turns.
    score.line("piano", b + 3, ["F#5:1.5 F#5:1.5"] * 3 + ["F#5:3"], (0.24, 0.32), ring=0.6)

    tree = ["D5:1.5 E5:.5 B5:1", "A5:2 E5:1", "F#5:1.5 G5:.5 D6:1", "B5:1 A5:2"]
    score.line("piano", c, tree, (0.52, 0.56), ring=0.9)
    score.line("piano", c, tree, (0.3, 0.34), ring=0.6, octave=-1)
    for index, name in enumerate(["G2", "G2", "F#2", "B2"]):
        score.play("piano", c + index, midi(name), 0, 3, 0.4, 0.3)
    score.line("strings", c, ["B3:2 D4:1", "C#4:3", "D4:2 F#4:1", "F#4:2 D4:1"], (0.45, 0.55), ring=0.2)
    score.arpeggio(c, 4, 55, 76, 0.4, 0.45)
    score.line("piano", c + 4, ["-:1 B5:2", "-:1 F#5:2", "E5:3"], 0.3, ring=1.0)

    score.line("piano", d, LULLABY + ["E5:3", "D5:1.5 E5:.5 B5:1"], (0.42, 0.44), ring=0.4)
    score.left_hand(d, 9, 0.24)
    wide = ["F#5:1.5 E5:.5 A5:1", "B5:2 A5:1"]
    score.line("piano", d + 9, wide, (0.6, 0.55), ring=0.8)
    score.line("piano", d + 9, wide, 0.36, ring=0.5, octave=-1)
    for index, name in enumerate(["F#2", "G2"]):
        score.play("piano", d + 9 + index, midi(name), 0, 3, 0.42, 0.3)
    score.line("strings", d + 9, ["D4:2 F#4:1", "G4:2 D4:1"], (0.5, 0.45), ring=0.2)
    score.arpeggio(d + 8, 3, 55, 76, 0.25, 0.45)
    score.play("piano", d + 11, midi("G2"), 0, 3, 0.22, 3.0)
    score.play("piano", d + 11, midi("D3"), 0.75, 2, 0.16, 3.0)
    # The head again, without its last note.
    score.play("piano", d + 11, midi("F#5"), 0.3, 1.2, 0.36, 0.5)
    score.play("piano", d + 11, midi("E5"), 1.6, 1.4, 0.32, 4.0)

    score.pads.append((0.0, midi("D2"), 14.0, 1.3))
    score.pads.append((4.0, midi("A3"), 6.0, 0.35))
    score.pads += [(7.5, midi(name), 5.9, 0.8) for name in ("D3", "A3", "E4", "F#4", "A4")]
    score.pad(a, 6, low=50, high=68)
    score.pad(b, 7, voices=3, low=48, high=64, bass=False)
    score.pad(c, 4, voices=5, low=52, high=76)
    score.pad(c + 4, 3, voices=4, low=55, high=74, bass=False)
    score.pad(d, 9, voices=4, low=52, high=69, bass=False)
    score.pad(d + 9, 3, voices=5, low=52, high=76, tail=3.0)

    score.sprinkle(1.0, 7.8, 9, 94, 92, 0.35, "D")
    # The star itself: bells that run down, then its far landing.
    ladder = [midi(name) for name in "D7 B6 A6 F#6 E6 D6 B5 A5 F#5 E5 D5".split()]
    for step, note in enumerate(ladder):
        score.notes["bells"].append((8.2 + 0.42 * step - 0.004 * step ** 2, note, 3.0, 0.6 + 0.04 * step))
    for name, force in (("D2", 0.4), ("A2", 0.26), ("D3", 0.24), ("A3", 0.18)):
        score.notes["piano"].append((12.45, midi(name), 2.0, force))
    score.sprinkle(15.0, 30.0, 8, 92, 86, 0.3)
    score.sprinkle(51.0, 61.5, 26, 84, 93, 0.6)
    score.sprinkle(62.5, 70.0, 5, 92, 90, 0.35)
    score.sprinkle(73.0, 98.0, 6, 90, 88, 0.2)
    score.sprinkle(99.5, 109.0, 18, 82, 93, 0.5)

    return score, {
        "piano": (0.0, 0.30, curve(114, (0, 0), (69, 0), (71, -6), (76, 0), (98, 0), (100, -4), (103, 0))),
        "pad": (-19.0, 0.55, curve(114, (0, -24), (3, -14), (7.5, -9), (12.4, 2), (15.5, -5), (22, -2.5), (30, -3),
                                  (33, -2), (49, -1), (52, 0), (58, 2.5), (61, 0), (64, -8), (69, -8), (73, -9),
                                  (94, -7), (98, -2), (102, 1), (105, 1.5), (110, -6), (114, -12))),
        "strings": (-12.0, 0.42, curve(114, (0, 0), (31, 0), (39, 1.5), (42, -2), (50, 0), (52, -2), (114, -2))),
        "harp": (-4.0, 0.45, curve(114, (0, 0), (114, 0))),
        "bells": (-19.0, 0.8, curve(114, (0, -5), (7, -3), (9, 6), (12.5, 8), (15, -1), (51, 0), (114, 0))),
        "wind": (-35.0, 0.6, (7.8, 12.4, 16.0)),
    }


def film_ending():
    score = Score("film_ending", 103.0, 21)
    # 0.6 s: Vela before the tree. The lullaby alone.
    a = score.section(0.6, LULLABY_CHORDS + ["A7sus"], [2.4, 2.4, 2.4, 2.45, 2.4, 2.4, 2.4, 2.55])
    # 20 s: lights leave the tree, and from 30 s lamps wake on the islands.
    b = score.section(20.0, ["D", "Bm7", "G", "A", "Bm7", "Em7", "G", "A"], [2.5] * 4 + [2.7, 2.7, 2.7, 2.9])
    # 41 s: all the land is full of lights.
    c = score.section(41.0, ["D", "Bm7", "G", "A"], [2.45, 2.45, 2.5, 2.6])
    # 51 s: Sovra alone. 60 s: the city street.
    s = score.section(51.0, ["Bm7", "Em7", "A", "D/F#", "G", "Asus"], [3.0, 3.0, 3.0, 2.9, 2.95, 3.15])
    # 69 s: Vela's face. 84 s: the house, and home. 94 s: the title.
    d = score.section(69.0, ["D", "Bm7", "G", "Em7", "A7", "D", "D", "G", "D"],
                      [2.9, 2.9, 2.9, 3.0, 3.3, 3.3, 3.2, 3.5, 5.0])

    score.line("piano", a, LULLABY + ["E5:3"], (0.42, 0.46), ring=0.4)
    score.left_hand(a, 8, 0.24)

    again = LULLABY[:6] + ["D5:1.5 E5:.5 B5:1", "A5:1 B5:1 C#6:1"]
    score.line("piano", b, again, (0.46, 0.7), ring=0.4)
    score.line("piano", b + 4, again[4:], (0.26, 0.42), ring=0.3, octave=-1)
    for index, name in enumerate(["D3", "B2", "G2", "A2", "B2", "E2", "G2", "A2"]):
        score.play("piano", b + index, midi(name), 0, 3, 0.3 + 0.03 * index, 0.3)
    score.line("strings", b, ["A3:2 D4:1", "F#4:2 E4:1", "D4:2 B3:1", "C#4:1 E4:2", "D4:2 F#4:1",
                              "B4:2 G4:1", "B3:1 D4:1 G4:1", "A4:2 E4:1"], (0.5, 1.0), ring=0.2)
    score.arpeggio(b, 8, 50, 74, 0.36, 0.66)

    high = [higher(bar, 1) for bar in LULLABY[:3]] + ["E6:3"]
    score.line("piano", c, high, (0.76, 0.56), ring=0.7)
    score.line("piano", c, high, (0.6, 0.44), ring=0.5, octave=-1)
    for index, name in enumerate(["D2", "B1", "G2", "A2"]):
        score.play("piano", c + index, midi(name), 0, 3, 0.6 - 0.07 * index, 0.4)
        score.play("piano", c + index, midi(name) + 12, 0, 3, 0.48 - 0.07 * index, 0.4)
    score.line("strings", c, ["D5:2 A4:1", "F#4:1 B4:2", "D5:2 B4:1", "A4:1 C#5:1 E5:1"], (1.0, 0.7), ring=0.2)
    score.arpeggio(c, 4, 55, 81, 0.7, 0.5)

    # Sovra's own line, small now, and for the first time it climbs out.
    score.line("strings", s, ["D3:1.5 C#3:.5 F#2:1", "E3:1.5 D3:.5 G2:1", "A2:1 C#3:1 E3:1"], 0.46, ring=0.2)
    score.line("piano", s, ["-:2 F#5:1", "-:2 G5:1", "-:1 E5:2"], 0.22, ring=0.8)
    street = ["F#5:1.5 G5:.5 D6:1", "B5:2 A5:1", "E5:3"]
    score.line("piano", s + 3, street, (0.42, 0.38), ring=0.6)
    for index, name in enumerate(["F#2", "G2", "A2"]):
        score.play("piano", s + 3 + index, midi(name), 0, 3, 0.3, 0.3)
    score.line("strings", s + 3, ["D4:2 A3:1", "B3:2 D4:1", "E4:2 A3:1"], (0.45, 0.35), ring=0.2)
    score.arpeggio(s + 3, 3, 54, 74, 0.42, 0.34)

    score.line("piano", d, LULLABY[:2] + LULLABY[5:7] + ["B4:1 C#5:2", "D5:3", "F#5:1.5 E5:.5 A4:1", "B4:3"],
               (0.4, 0.3), ring=0.6)
    score.left_hand(d, 5, 0.21)
    for bar, notes in ((d + 5, "D2 A3 F#4"), (d + 7, "G2 D3 G3")):
        for beat, name in enumerate(notes.split()):
            score.play("piano", bar, midi(name), beat * 0.5, 3 - beat * 0.5, 0.2, 3.0 if bar == d + 5 else 0.3)
    for name, beat, force in (("D3", 0, 0.2), ("A3", 0.08, 0.16), ("F#4", 0.16, 0.18), ("D5", 0.25, 0.27)):
        score.play("piano", d + 8, midi(name), beat, 3, force, 5.0)

    score.pad(a + 6, 2, voices=4, low=52, high=69, bass=False)
    score.pad(b, 8, voices=5, low=50, high=74)
    score.pad(c, 4, voices=6, low=50, high=76)
    score.pad(s, 3, voices=3, low=52, high=67, bass=False)
    score.pad(s + 3, 3, voices=5, low=50, high=71)
    score.pad(d, 9, voices=4, low=50, high=69, bass=False, tail=5.0)

    score.sprinkle(20.5, 40.5, 26, 82, 97, 0.5)
    score.sprinkle(41.0, 54.0, 90, 99, 80, 0.7)
    score.sprinkle(61.0, 68.0, 7, 90, 86, 0.35)
    score.sprinkle(70.0, 98.0, 8, 88, 86, 0.25)

    return score, {
        "piano": (0.0, 0.30, curve(103, (0, 0), (58, 0), (60, -5), (64, 0), (103, 0))),
        "pad": (-19.5, 0.55, curve(103, (0, -14), (15, -14), (22, -5), (31, -2), (39, 1), (42, 3.5), (48, 2.5), (52.5, -10),
                                  (57, -8), (61, -3), (67, -4), (71, -13), (82, -12), (86, -8), (94, -7), (103, -14))),
        "strings": (-13.0, 0.45, curve(103, (0, 0), (20, -4), (31, 0), (41, 2), (49, 0), (52, 0), (103, 0))),
        "harp": (-3.0, 0.45, curve(103, (0, 0), (20, -3), (31, 0), (103, 0))),
        "bells": (-17.0, 0.8, curve(103, (0, 0), (38, 0), (42, 2), (50, 1), (54, -4), (103, -3))),
    }


PIECES = {"film_opening": film_opening, "film_ending": film_ending}


def mix(score, plan):
    """Returns the finished piece, and each group alone and dry."""
    rng = np.random.default_rng([ord(letter) for letter in score.title])
    parts = {}
    for name, (level, _, shape) in plan.items():
        if name == "wind":
            part = wind(score.seconds, *shape, rng)
        else:
            notes = score.pads if name == "pad" else score.notes[name]
            part = perform(PLAYERS[name], notes, score.seconds, rng) * shape
        parts[name] = part * 10 ** (level / 20)
    dry = sum(parts.values())
    wet = convolve(sum(part * plan[name][1] for name, part in parts.items()), hall(rng))
    out = dry + 1.1 * wet
    # What lies below hearing goes; the silence at the end keeps the filter from wrapping around.
    padded = np.pad(out, ((0, 0), (RATE, RATE)))
    f = np.maximum(np.fft.rfftfreq(padded.shape[1], 1 / RATE), 1e-3)
    out = np.fft.irfft(np.fft.rfft(padded) / np.sqrt(1 + (30 / f) ** 6), padded.shape[1])[:, RATE:-RATE]
    t = np.arange(out.shape[1]) / RATE
    out *= smooth(t / 0.25) * smooth((score.seconds - 0.05 - t) / 5.0)
    return out * PEAK / np.abs(out).max(), parts


def build(name):
    score, plan = PIECES[name]()
    score.check()
    out, _ = mix(score, plan)
    # Two dice of dither turn the rounding of the quiet start into even, inaudible noise.
    rng = np.random.default_rng(1)
    steps = np.round(out * 32767 + rng.random(out.shape) - rng.random(out.shape)).astype("<i2")
    steps[:, -int(0.05 * RATE):] = 0
    MUSIC.mkdir(parents=True, exist_ok=True)
    with wave.open(str(MUSIC / (name + ".wav")), "wb") as file:
        file.setnchannels(2)
        file.setsampwidth(2)
        file.setframerate(RATE)
        file.writeframes(steps.T.tobytes())


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("names", nargs="*", help="film_opening, film_ending, or nothing for both")
    names = parser.parse_args().names or list(PIECES)
    if set(names) - set(PIECES):
        parser.error("unknown pieces: " + ", ".join(sorted(set(names) - set(PIECES))))
    for name in names:
        build(name)
        print("Built", name)


if __name__ == "__main__":
    main()
