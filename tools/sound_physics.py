"""The parts that build_sounds.py makes its layered sounds from: moving air, struck bodies,
many small collisions, blasts, saturation, and the answer of a land.

Everything is stereo, (2, samples), at 96 kHz. Three rules keep a sound from being flat. No layer
has one envelope for all its frequencies: each band rises and falls on its own, and high ones die
first. Nothing is even: every band wavers, and no two takes share their numbers. And the two
sides differ, little in the lows and much in the highs, as they do for two real ears.
"""

from __future__ import annotations

import numpy as np

RATE = 96000
TAU = 2 * np.pi
SOUND_SPEED = 343.0


def seconds_of(count):
    return np.arange(count) / RATE


def peak_of(x):
    return x / (np.abs(x).max() + 1e-12)


def shaped(x, response):
    """Filters by a function of frequency, without wrapping the end onto the start."""
    count = x.shape[-1]
    f = np.fft.rfftfreq(2 * count, 1 / RATE)
    return np.fft.irfft(np.fft.rfft(x, 2 * count) * response(f), 2 * count)[..., :count]


def between(low, high, slope=2):
    def response(f):
        f = np.maximum(f, 1e-3)
        return 1 / np.sqrt((1 + (low / f) ** (2 * slope)) * (1 + (f / high) ** (2 * slope)))
    return response


def convolved(x, y):
    count = x.shape[-1] + y.shape[-1] - 1
    size = 1 << int(np.ceil(np.log2(count)))
    return np.fft.irfft(np.fft.rfft(x, size) * np.fft.rfft(y, size), size)[..., :count]


def sides(count, width, rng):
    """Noise for two ears. A width of 0 is the same in both, 1 is unrelated."""
    shared, own = rng.standard_normal(count), rng.standard_normal((2, count))
    return np.sqrt(1 - width) * shared + np.sqrt(width) * own


def waver(count, pace, depth, rng):
    """Chance changes of level, about `pace` a second and `depth` dB strong."""
    points = max(int(count / RATE * pace * 2), 2) + 3
    slow = rng.standard_normal(points)
    return 10 ** (depth * np.interp(np.linspace(0, points - 1, count), np.arange(points), slow) / 20)


def cloud(seconds, low, high, fall, rng, attack=0.0006, tilt=0.0, slope=0.5, width=0.5, unrest=2.5, bands=12, start=0.0):
    """Noise in bands that each live a life of their own. `fall` is the time to fall by 60 dB at
    1 kHz; it shrinks with frequency to the power of `slope`. `tilt` is in dB an octave."""
    count = int(seconds * RATE)
    t = seconds_of(count)
    edges = np.geomspace(low, high, bands + 1)
    spectrum = np.fft.rfft(sides(count, 1.0, rng))
    twin = np.fft.rfft(rng.standard_normal(count))
    f = np.maximum(np.fft.rfftfreq(count, 1 / RATE), 1e-3)
    out = np.zeros((2, count))
    for under, over in zip(edges[:-1], edges[1:]):
        middle = np.sqrt(under * over)
        window = between(under, over, 4)(f)
        apart = width * np.clip(np.log2(middle / 150) / 5, 0, 1)
        noise = np.fft.irfft((np.sqrt(apart) * spectrum + np.sqrt(1 - apart) * twin) * window, count)
        noise /= noise.std() + 1e-12
        rise = attack * (1 + 300 / middle) * rng.uniform(0.7, 1.4)
        life = fall * (1000 / middle) ** slope * rng.uniform(0.8, 1.25)
        late = np.maximum(t - start * rng.uniform(0, 1), 0)
        shape = (1 - np.exp(-late / rise)) * 10 ** (-3 * late / life)
        shape = shape * np.stack([waver(count, 18 + middle / 60, unrest, rng) for _ in range(2)])
        out += noise * shape * 10 ** (tilt * np.log2(middle / 1000) / 20) * 10 ** (rng.normal(0, 1.2) / 20)
    return peak_of(out)


def push(seconds, length, rng, chatter=0, spread=0.004):
    """The force of a contact: a rounded push of `length` seconds, and weaker bounces after it. A
    long, soft contact cannot wake high modes."""
    count = int(seconds * RATE)
    out = np.zeros(count)
    moments = [0.0] + list(np.cumsum(rng.exponential(spread, chatter)))
    for index, moment in enumerate(moments):
        size = max(int(length * rng.uniform(0.7, 1.2) * RATE), 3)
        place = int(moment * RATE)
        if place + size < count:
            out[place:place + size] += np.sin(np.pi * np.arange(size) / size) ** 1.5 * (rng.uniform(0.15, 0.55) * 0.8 ** index if index else 1)
    return out


def struck(seconds, pitches, lives, force, rng, tilt=0.0, width=0.6):
    """A body that rings after a push: one decaying sine for each mode. Each side of the body
    radiates a mode differently, so the ears hear it at other levels and phases."""
    count = int(seconds * RATE)
    t = seconds_of(count)
    out = np.zeros((2, count))
    for pitch, life in zip(pitches, lives):
        if not 20 < pitch < 20000:
            continue
        apart = width * np.clip(np.log2(pitch / 120) / 5, 0, 1)
        fade = 10 ** (-3 * t / life)
        phase = rng.uniform(0, TAU)
        size = rng.normal() * (pitch / 1000) ** (tilt / 6.02)
        for side in range(2):
            out[side] += size * (1 + apart * rng.uniform(-0.8, 0.8)) * fade * np.sin(TAU * pitch * t + phase + apart * rng.uniform(-1.5, 1.5))
    return peak_of(convolved(out, force[None, : int(0.08 * RATE)])[:, :count])


def lives_of(pitches, hold, loss):
    """How long modes ring: `hold` is what the hand or the ground takes from all of them, a second,
    and `loss` is the inner friction of the matter, which takes more from high ones."""
    return 6.91 / (hold + np.pi * np.asarray(pitches) * loss)


def blade_modes(first, twist, rng, top=15000):
    """A blade: bending modes grow with the square of their number, and twisting ones evenly."""
    bend = first * (np.arange(3, 90) + 0.5) ** 2
    turn = twist * np.arange(1, 40) * rng.uniform(0.98, 1.02, 39)
    found = np.concatenate([bend * rng.uniform(0.985, 1.015, len(bend)), turn])
    return np.sort(found[(found > 180) & (found < top)])


def lump_modes(low, high, count, rng):
    """A thick, uneven body: modes anywhere, closer together the higher they are."""
    return np.sort(np.exp(np.log(low) + (np.log(high) - np.log(low)) * rng.uniform(0, 1, count) ** 0.8))


def debris(seconds, count, low, high, rng, when, life=0.004, loudest=2.2, width=0.9, wet=0.0):
    """Many small collisions. Each is a tiny body with two or three modes; few are loud."""
    size = int(seconds * RATE)
    out = np.zeros((2, size))
    for place in when(count):
        first = int(np.clip(place, 0, 0.98) * size)
        long = life * rng.uniform(0.4, 2.5)
        t = seconds_of(min(int(long * 1.5 * RATE) + 32, size - first))
        base = np.exp(rng.uniform(np.log(low), np.log(high)))
        one = rng.standard_normal(len(t)) * 0.7
        for ratio in (1, rng.uniform(1.3, 1.9), rng.uniform(2.1, 3.4)):
            if base * ratio < 20000:
                one += rng.uniform(0.3, 1) * np.sin(TAU * base * ratio * t * (1 + wet * t / long) + rng.uniform(0, TAU))
        one *= 10 ** (-3 * t / long) * np.minimum(t / 0.00012, 1) * rng.pareto(loudest) * min((2000 / base) ** 0.3, 1.5)
        side = rng.uniform(-width, width)
        out[0, first:first + len(t)] += one * np.cos(np.pi / 4 * (1 + side))
        out[1, first:first + len(t)] += one * np.sin(np.pi / 4 * (1 + side))
    # One stray grain must not stand far above the rest.
    ceiling = np.percentile(np.abs(out), 99.7) + 1e-12
    return peak_of(np.tanh(out / ceiling / 1.6))


def painted(seconds, picture, rng, width=0.6, size=1024):
    """Noise that follows a picture of its loudness: `picture(t, f)` gives (left, right) amplitudes."""
    hop = size // 4
    count = int(seconds * RATE) + 2 * size
    noise = sides(count, 1.0, rng)
    twin = rng.standard_normal(count)
    window = np.hanning(size + 1)[:-1]
    f = np.fft.rfftfreq(size, 1 / RATE)
    apart = width * np.clip(np.log2(np.maximum(f, 1) / 150) / 5, 0, 1)
    starts = np.arange(0, count - size, hop)
    t = (starts - size // 2) / RATE
    pictures = picture(t[:, None], np.maximum(f, 1)[None])
    out = np.zeros((2, count))
    pieces = np.stack([twin[s:s + size] for s in starts]) * window
    shared = np.fft.rfft(pieces) * np.sqrt(1 - apart)
    for side in range(2):
        own = np.fft.rfft(np.stack([noise[side, s:s + size] for s in starts]) * window) * np.sqrt(apart)
        lines = np.fft.irfft((shared + own) * pictures[side], size) * window
        for s, line in zip(starts, lines):
            out[side, s:s + size] += line
    return peak_of(out[:, size:size + int(seconds * RATE)])


def swung(seconds, speed, edge, reach, rng, peak=0.45, tear=0.5, turn=1.0, sharp=2.4, near=0.9):
    """An object swung past the ear. Ten places along it each move at their own speed and shed
    whirls at 0.2 * speed / thickness, louder with the third power of speed. The turbulent `tear`
    lies above. It passes from one side to the other, `turn`, bent in pitch by its own movement."""
    places = np.linspace(0.3, 1.0, 10)
    thickness = edge * (1.25 - 0.5 * places) * rng.uniform(0.85, 1.15, 10)
    start = rng.uniform(-0.03, 0.03)
    gusts = [rng.standard_normal(int(seconds * 70) + 4) for _ in range(12)]

    def picture(t, f):
        x = np.clip(t / seconds, 0, 1)
        middle = peak + start
        swing = np.where(x < middle, np.sin(np.pi / 2 * np.minimum(x / middle, 1)) ** sharp,
                         np.maximum(np.cos(np.pi / 2 * np.clip((x - middle) / (1 - middle), 0, 1)), 0) ** (sharp * 0.62))
        angle = turn * 1.15 * np.tanh(2.6 * (x - middle) / 0.5)
        both = [0.0, 0.0]
        for index, (place, thick) in enumerate(zip(places, thickness)):
            flow = speed * place * swing
            along = angle * place
            away = np.sqrt(near ** 2 + (reach * place) ** 2 * (1 - 0.75 * np.cos(along)))
            # What comes nearer sounds higher, and what leaves sounds lower.
            bend = 1 / (1 + np.clip(np.sin(along) * flow / SOUND_SPEED, -0.3, 0.3))
            tone = np.maximum(0.2 * flow / thick * bend, 25)
            gust = 10 ** (4.0 * np.interp(np.clip(t, 0, None) * 70, np.arange(len(gusts[index])), gusts[index]) / 20)
            whirl = np.exp(-0.5 * (np.log2(f / tone) / 0.42) ** 2)
            torn = tear * (flow / speed) * (f > tone) * (np.maximum(f / tone, 1)) ** -0.75 / (1 + (f / 13000) ** 4)
            size = (flow / speed) ** 3 * gust * (whirl + torn) / away
            for side, ear in enumerate((-1, 1)):
                lean = 0.5 + 0.5 * ear * np.sin(along) * np.clip(0.35 + np.log2(f / 200) / 6, 0.1, 0.95)
                both[side] = both[side] + (size * lean) ** 2
        return [np.sqrt(one) for one in both]

    return painted(seconds, picture, rng, 0.75)


def cloth(seconds, flaps, rng, low=250, high=7000, size=0.5, width=0.8):
    """Cloth in a fast movement: rubbing noise that comes in flaps, at (moment, length, level)."""
    count = int(seconds * RATE)
    t = seconds_of(count)
    out = np.zeros((2, count))
    for moment, length, level in flaps:
        x = np.maximum(t - moment, 0) / length
        shape = np.where(t > moment, x ** 0.7 * np.exp(1 - 1.6 * x) * 1.6, 0) * waver(count, 55, 4, rng)
        body = shaped(sides(count, width, rng), between(low * rng.uniform(0.8, 1.2), high * rng.uniform(0.6, 1.1), 1))
        out += level * shape * body / body.std() * 0.3
    return peak_of(out + size * 0.1 * out * waver(count, 160, 6, rng))


def blast(seconds, length, rng, echo=0.35):
    """The pressure of a blast: a jump, a fall through zero, and a slow return, then a rough rest."""
    count = int(seconds * RATE)
    t = seconds_of(count)
    x = t / length
    wave = (1 - x) * np.exp(-1.1 * x)
    rest = shaped(rng.standard_normal(count), between(90, 9000, 1))
    wave = wave + echo * rest / rest.std() * np.minimum(x, 1) * np.exp(-t / (length * 5))
    out = np.stack([np.roll(wave, k) for k in (0, int(rng.integers(3, 14)))])
    return peak_of(out)


def weight(seconds, pitches, life, rng, length=0.004, sink=0.35):
    """What is felt in the chest: a few low, damped modes that sink a little as they fade."""
    count = int(seconds * RATE)
    t = seconds_of(count)
    out = np.zeros(count)
    for index, pitch in enumerate(pitches):
        own = life * rng.uniform(0.75, 1.2) * (pitches[0] / pitch) ** 0.6
        bent = pitch * (1 + sink * np.exp(-t / (own * 0.09)))
        out += np.sin(TAU * np.cumsum(bent) / RATE + rng.uniform(-0.3, 0.3)) * 10 ** (-3 * t / own) * (1 - np.exp(-t / length)) * 0.75 ** index
    return peak_of(np.stack([out, out]))


def engine(seconds, course, rng, teeth=5.0, load=None):
    """A motor and its chain: a push for each firing, never quite on time, that shakes a housing,
    and steel teeth that click between them. `course` is (moment, firings a second)."""
    count = int(seconds * RATE)
    force, clicks = np.zeros(count), np.zeros(count)
    moment = 0.0
    while moment < seconds - 0.01:
        pace = np.interp(moment, *zip(*course))
        first = int(moment * RATE)
        size = int(rng.uniform(0.0011, 0.0019) * RATE)
        strength = rng.uniform(0.6, 1.0) * (1.25 if rng.random() < 0.12 else 1)
        force[first:first + size] += strength * np.sin(np.pi * np.arange(size) / size)[: count - first]
        for _ in range(int(teeth)):
            at = first + int(rng.uniform(0, 1) / pace * RATE)
            if at < count:
                clicks[at] += rng.uniform(0.2, 1)
        moment += rng.normal(1, 0.035) / pace
    housing = lump_modes(120, 3200, 34, rng)
    steel = lump_modes(1800, 9500, 34, rng)
    body = struck_by(force, housing, lives_of(housing, 45, 0.02), rng, -2, 0.6)
    chain = struck_by(clicks, steel, lives_of(steel, 260, 0.01), rng, -1, 0.9)
    breath = shaped(sides(count, 0.7, rng), between(300, 4500, 1)) * np.sqrt(np.convolve(force, np.ones(400) / 400, "same") + 1e-9)
    shape = np.ones(count) if load is None else np.interp(seconds_of(count), *zip(*load))
    return peak_of((body + 0.35 * chain + 0.35 * peak_of(breath)) * shape)


def struck_by(force, pitches, lives, rng, tilt, width):
    """Modes driven by a long force."""
    longest = min(max(lives), 0.6)
    pulse = np.zeros(int(0.08 * RATE))
    pulse[0] = 1
    return peak_of(convolved(struck(longest, pitches, lives, pulse, rng, tilt, width), force[None])[:, : len(force)])


def driven(x, drive, lean=0.12):
    """Overload, as of a microphone or an amplifier. Done at four times the rate, so that new
    overtones do not fold back, and leaning to one side, which brings even ones."""
    count = x.shape[-1]
    fine = np.fft.irfft(np.fft.rfft(x, 2 * count), 8 * count) * 4
    push_ = 10 ** (drive / 20) * fine / (np.abs(x).max() + 1e-12)
    bent = np.tanh(push_ + lean) - np.tanh(lean)
    spectrum = np.fft.rfft(bent)[..., : count + 1] / 4
    f = np.fft.rfftfreq(2 * count, 1 / RATE)
    return peak_of(np.fft.irfft(spectrum * (f > 15), 2 * count)[..., :count])


def grounded(x, rng, height=1.5, away=3.5, share=0.45, dull=3500):
    """The ground under a sound gives it back within some milliseconds, duller, and later on one
    side than on the other."""
    direct = np.hypot(height - 1.6, away)
    late = (np.hypot(height + 1.6, away) - direct) / SOUND_SPEED
    back = shaped(x, lambda f: share / np.sqrt(1 + (f / dull) ** 2))
    out = np.pad(x, ((0, 0), (0, int(0.02 * RATE))))
    for side in range(2):
        first = int((late + rng.uniform(0, 0.0005)) * RATE)
        out[side, first:first + x.shape[1]] += back[side]
    return out


def layered(*layers):
    """Layers are (level in dB, start in seconds, samples)."""
    out = np.zeros((2, max(int(start * RATE) + x.shape[1] for _, start, x in layers)))
    for level, start, x in layers:
        first = int(start * RATE)
        out[:, first:first + x.shape[1]] += x * 10 ** (level / 20)
    return out


def let_go(x, start, life):
    """From `start` on the sound dies away, 60 dB in `life` seconds. Nothing real stops at once."""
    late = np.maximum(seconds_of(x.shape[1]) - start, 0)
    return x * 10 ** (-3 * late / life)


def widened(x, share, low=250):
    """Raises or lowers what differs between the ears, and keeps the lows in the middle."""
    middle, side = x.mean(0), (x[0] - x[1]) / 2
    side = shaped(side, between(low, 30000, 2)) * share
    return np.stack([middle + side, middle - side])


def halved(x):
    """From 96 to 48 kHz."""
    count = x.shape[-1] // 2 * 2
    spectrum = np.fft.rfft(x[..., :count])
    f = np.fft.rfftfreq(count, 1 / RATE)
    spectrum = spectrum * np.clip((23500 - f) / 2000, 0, 1)
    return np.fft.irfft(spectrum[..., : count // 4 + 1], count // 2) / 2


# --- lands --------------------------------------------------------------------------------

# For each land: how long it rings at 250, 1000, and 4000 Hz in seconds, when the first and the
# densest answers come back, how sparse they are, and how strong the first ones are against the rest.
LANDS = {
    "open": ((0.7, 1.0, 0.45), (0.045, 0.32), 60, 2.0),
    "snow": ((0.9, 1.3, 0.5), (0.05, 0.3), 90, 1.5),
    "wood": ((1.1, 1.6, 0.7), (0.012, 0.09), 900, 0.6),
    "street": ((1.5, 1.4, 0.9), (0.018, 0.05), 500, 1.6),
    "canyon": ((2.6, 2.3, 1.1), (0.09, 0.22), 160, 2.5),
    "indoors": ((1.1, 0.9, 0.55), (0.006, 0.02), 2500, 0.9),
}


def answer(land, rng):
    """The impulse response of a land without the direct sound: single returns that grow denser,
    each one coloured by what threw it back, from its own side, falling faster the higher it is."""
    falls, (first, crowd), density, early = LANDS[land]
    longest = max(falls) * 1.05
    count = int(longest * RATE)
    t = seconds_of(count)
    out = np.zeros((2, count))
    edges = (60, 180, 420, 900, 1900, 3900, 7500, 14000)
    lives = np.interp(np.log2([np.sqrt(a * b) for a, b in zip(edges[:-1], edges[1:])]), np.log2([250, 1000, 4000]), falls)
    lives[-1] *= 0.6
    returns = np.zeros((2, count))
    expected = density * longest
    moments = first + (longest - first) * rng.uniform(0, 1, int(expected)) ** 1.15
    build = 1 - np.exp(-np.maximum(moments - first, 0) / crowd)
    for moment, size in zip(moments, build * rng.normal(0, 1, len(moments))):
        side = rng.uniform(-1, 1)
        place = int(moment * RATE)
        for ear in range(2):
            at = place + int(rng.uniform(0, 0.0006) * RATE)
            if at < count:
                returns[ear, at] += size * (1 + (side if ear else -side) * 0.8)
    returns /= np.sqrt((returns ** 2).sum() / count) + 1e-9
    single = np.zeros((2, count))
    for index in range(5):
        at = int(first * (1 + index * rng.uniform(0.5, 0.9)) * RATE)
        side = 1 if index % 2 else -1
        for ear in range(2):
            single[ear, min(at + int(rng.uniform(0, 0.0005) * RATE), count - 1)] += early * 40 * 0.72 ** index * (1 + side * (0.5 if ear else -0.5))
    for (low, high), life in zip(zip(edges[:-1], edges[1:]), lives):
        out += shaped(returns + single, between(low, high, 3)) * 10 ** (-3 * t / life)
    # What throws sound back smears it a little.
    smear = np.zeros((2, int(0.012 * RATE)))
    smear[:] = rng.standard_normal(smear.shape) * np.exp(-seconds_of(smear.shape[1]) / 0.0022)
    smear[:, 0] += 3
    out = convolved(out, smear)
    return peak_of(out * np.minimum(1, (len(out[0]) - np.arange(len(out[0]))) / (0.1 * RATE)))


OCTAVES = np.array([31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000], float)


def toned(x, curve, share=0.75, most=12.0):
    """Leads the balance of the octaves from 31 Hz to 16 kHz towards `curve`, in dB, by `share` of
    the way. What is measured is corrected, in every take, and nothing is lifted by more than
    `most` dB, so that no noise is brought up that was never meant to be heard."""
    count = 2 * x.shape[-1]
    power = (np.abs(np.fft.rfft(x, count)) ** 2).sum(0)
    f = np.fft.rfftfreq(count, 1 / RATE)
    found = np.array([10 * np.log10(power[(f >= o / 1.414) & (f < o * 1.414)].sum() + 1e-12) for o in OCTAVES])
    wrong = np.array(curve, float) - found
    wrong -= np.average(wrong, weights=10 ** (np.array(curve, float) / 20))
    gain = np.clip(wrong * share, -most, most)
    return shaped(x, lambda f: 10 ** (np.interp(np.log2(np.maximum(f, 20)), np.log2(OCTAVES), gain) / 20))
