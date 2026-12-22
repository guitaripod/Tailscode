"""The tools `scripts/raid-effects.py` makes the raid's sounds with: oscillators, noise, struck
metal and glass, plucked strings, voices, rooms, and the measuring that ends every one of them.
Everything is 48 kHz floating point, mono as (n,) and stereo as (n, 2)."""

import math
import os
import subprocess
from functools import lru_cache

import numpy as np
import scipy.signal as sg
import soundfile as sf
from numba import njit
from scipy.ndimage import minimum_filter1d, uniform_filter1d

RATE = 48000


def frames(seconds):
    return int(round(seconds * RATE))


def clock(seconds):
    return np.arange(frames(seconds)) / RATE


def dice(seed):
    return np.random.default_rng(seed)


def stereo(y):
    return y if y.ndim == 2 else np.stack([y, y], axis=1)


def mono(y):
    return y if y.ndim == 1 else y.mean(axis=1)


def mix(*layers):
    """Lays (sound, at, gain) over one another, stereo when any of them is."""
    wide = any(layer[0].ndim == 2 for layer in layers)
    length = max(frames(at) + len(y) for y, at, _ in layers)
    out = np.zeros((length, 2) if wide else length)
    for y, at, gain in layers:
        start = frames(at)
        out[start:start + len(y)] += (stereo(y) if wide else y) * gain
    return out


def shape(y, curve):
    return y * (curve[:, None] if y.ndim == 2 else curve)


def rise_fall(seconds, attack, decay, power=1.0):
    """Up over `attack`, then down by 60 dB every `decay` seconds."""
    t = clock(seconds)
    up = np.clip(t / max(attack, 1e-5), 0, 1) ** power
    return up * np.exp(-6.9 * np.clip(t - attack, 0, None) / decay)


def bump(seconds, peak, sharp=2.0):
    """A swell and a fall with its top at `peak`, a share of the whole."""
    t = np.linspace(0, 1, frames(seconds))
    return np.where(t < peak, (t / peak) ** sharp, ((1 - t) / (1 - peak)) ** sharp)


def line(seconds, *points):
    """Straight between (share, value) points."""
    t = np.linspace(0, 1, frames(seconds))
    return np.interp(t, [p[0] for p in points], [p[1] for p in points])


def slide(seconds, start, end, bend=1.0):
    """From one frequency to another, evenly to an ear; `bend` above 1 leaves the start late."""
    t = np.linspace(0, 1, frames(seconds)) ** bend
    return start * (end / start) ** t


def tone(freq, wave="sine", phase=0.0):
    """An oscillator along a curve of frequencies; the sharp waves are built of what fits under the
    top of the band."""
    turns = np.cumsum(freq) / RATE + phase
    if wave == "sine":
        return np.sin(2 * math.pi * turns)
    out = np.zeros(len(freq))
    top = float(np.max(freq))
    for k in range(1, min(80, int(18000 / top)) + 1):
        if wave == "square" and k % 2 == 0:
            continue
        out += np.sin(2 * math.pi * k * turns) / k
    return out * (2 / math.pi)


def noise(seconds, seed, colour=0.0):
    """White at 0, pink at -1, brown at -2: how the power falls, in 3 dB an octave steps."""
    n = frames(seconds)
    spectrum = np.fft.rfft(dice(seed).standard_normal(n))
    f = np.fft.rfftfreq(n, 1 / RATE)
    f[0] = f[1] if n > 1 else 1
    spectrum *= (np.maximum(f, 20) / 1000) ** (colour / 2)
    y = np.fft.irfft(spectrum, n)
    return y / (np.sqrt(np.mean(y ** 2)) + 1e-12)


@njit(cache=True)
def _svf(y, g, k, kind):
    s1 = s2 = 0.0
    out = np.empty_like(y)
    for i in range(len(y)):
        a1 = 1 / (1 + g[i] * (g[i] + k))
        v3 = y[i] - s2
        v1 = a1 * s1 + g[i] * a1 * v3
        v2 = s2 + g[i] * a1 * s1 + g[i] * g[i] * a1 * v3
        s1, s2 = 2 * v1 - s1, 2 * v2 - s2
        out[i] = v2 if kind == 0 else (v1 * k if kind == 1 else y[i] - k * v1 - v2)
    return out


def swept(y, freq, q=1.0, kind="band"):
    """A filter that moves: low, band or high, along a curve of frequencies."""
    if y.ndim == 2:
        return np.stack([swept(y[:, c], freq, q, kind) for c in range(2)], axis=1)
    curve = np.broadcast_to(np.asarray(freq, dtype=float), (len(y),))
    g = np.tan(math.pi * np.clip(curve, 10, 21000) / RATE)
    return _svf(y.astype(float), g, 1 / q, {"low": 0, "band": 1, "high": 2}[kind])


def low(y, freq, order=2):
    return sg.sosfilt(sg.butter(order, freq, "low", fs=RATE, output="sos"), y, axis=0)


def high(y, freq, order=2):
    return sg.sosfilt(sg.butter(order, freq, "high", fs=RATE, output="sos"), y, axis=0)


def band(y, bottom, top, order=2):
    return sg.sosfilt(sg.butter(order, [bottom, top], "band", fs=RATE, output="sos"), y, axis=0)


def drive(y, amount):
    """Pushes into a soft ceiling."""
    return np.tanh(y * amount) / math.tanh(amount)


def crush(y, bits):
    steps = 2 ** bits
    return np.round(y * steps) / steps


def struck(partials, seconds, seed=0, hit=0.0005):
    """Something struck: (frequency, level, seconds to fall 60 dB) for each way it rings."""
    t = clock(seconds)
    turn = dice(seed).uniform(0, 1, len(partials))
    out = np.zeros(len(t))
    for (freq, level, fall), phase in zip(partials, turn):
        if freq < 20000:
            out += level * np.sin(2 * math.pi * (freq * t + phase)) * np.exp(-6.9 * t / fall)
    return out * np.clip(t / hit, 0, 1)


def plate(base, count, seed, fall, bright=0.8, spread=0.35):
    """How a sheet of metal rings: partials that agree on nothing."""
    r = dice(seed)
    out = []
    for k in range(count):
        ratio = (1 + 1.27 * k + 0.09 * k * k) * (1 + spread * r.uniform(-0.5, 0.5))
        out.append((base * ratio, bright ** k * r.uniform(0.6, 1), fall * r.uniform(0.5, 1.2) / (1 + 0.12 * k)))
    return out


BELL = [(0.5, 0.35, 1.0), (1, 1, 0.9), (1.19, 0.45, 0.7), (1.5, 0.4, 0.6), (2, 0.7, 0.55), (2.51, 0.3, 0.4), (3.01, 0.35, 0.35), (4.1, 0.25, 0.25), (5.43, 0.16, 0.18), (6.8, 0.1, 0.14)]
GLASS = [(1, 1, 1), (2.32, 0.6, 0.7), (4.25, 0.45, 0.5), (6.63, 0.3, 0.32), (9.38, 0.2, 0.2), (12.2, 0.12, 0.14)]


def rung(model, freq, seconds, fall, seed=0, level=1.0):
    return struck([(freq * r, a * level, fall * d) for r, a, d in model], seconds, seed)


@njit(cache=True)
def _string(noise_in, period, damp, bright, n):
    line_ = np.zeros(int(period) + 2)
    line_[: len(noise_in)] = noise_in[: len(line_)]
    size = int(period)
    share = period - size
    out = np.empty(n)
    held = 0.0
    at = 0
    for i in range(n):
        a = line_[at]
        b = line_[(at + 1) % (size + 1)]
        y = a + (b - a) * share
        held = held + bright * (y - held)
        out[i] = y
        line_[at] = held * damp
        at = (at + 1) % (size + 1)
    return out


def plucked(freq, seconds, fall, bright=0.5, seed=0):
    """A string let go."""
    period = RATE / freq
    start = dice(seed).uniform(-1, 1, int(period) + 2)
    damp = 10 ** (-3 / (fall * freq))
    return _string(start, period, damp, bright, frames(seconds))


VOWELS = {
    "a": [(800, 1, 80), (1150, 0.6, 90), (2900, 0.25, 120), (3900, 0.15, 130)],
    "o": [(450, 1, 70), (800, 0.4, 80), (2830, 0.12, 100), (3500, 0.1, 130)],
    "u": [(325, 1, 50), (700, 0.2, 60), (2530, 0.05, 170), (3500, 0.03, 180)],
    "e": [(400, 1, 60), (1700, 0.35, 80), (2600, 0.3, 100), (3200, 0.15, 120)],
}


def voices(freqs, seconds, vowel="a", seed=0, count=4, breath=0.04, depth=1.0):
    """A choir on a chord: every note is `count` throats a few cents apart, each wavering its own
    way, through the shape of a vowel."""
    r = dice(seed)
    t = clock(seconds)
    left, right = np.zeros(len(t)), np.zeros(len(t))
    for freq in freqs:
        for _ in range(count):
            cents = r.normal(0, 9)
            sway = 0.004 * depth * np.sin(2 * math.pi * (r.uniform(4.6, 5.8) * t + r.uniform())) * np.clip(t / 0.4, 0, 1)
            drift = np.interp(t, np.linspace(0, seconds + 0.01, 8), r.normal(0, 0.0015, 8))
            source = tone(freq * 2 ** (cents / 1200) * (1 + sway + drift), "saw", r.uniform())
            source += breath * r.standard_normal(len(t))
            side = r.uniform(0.2, 0.8)
            left += source * math.cos(side * math.pi / 2)
            right += source * math.sin(side * math.pi / 2)
    out = []
    for channel in (left, right):
        shaped = np.zeros(len(t))
        for centre, level, width in VOWELS[vowel]:
            shaped += level * sg.sosfilt(sg.butter(2, [centre - width, centre + width], "band", fs=RATE, output="sos"), channel)
        out.append(shaped)
    y = np.stack(out, axis=1)
    return y / (np.abs(y).max() + 1e-9)


@lru_cache(maxsize=16)
def room(seconds, dark=0.5, seed=5, early=0.012):
    """What a hall gives back: `seconds` to fall 60 dB at the bottom, faster at the top the darker it
    is, and never the same in both ears."""
    n = frames(seconds * 1.1)
    r = dice(seed)
    out = np.zeros((n, 2))
    edges = [60, 250, 1000, 3000, 7000, 15000]
    t = np.arange(n) / RATE
    for index, (bottom, top) in enumerate(zip(edges[:-1], edges[1:])):
        fall = seconds * (1 - dark * index / (len(edges) - 1) * 0.85)
        for c in range(2):
            out[:, c] += band(r.standard_normal(n), bottom, top) * np.exp(-6.9 * t / fall)
    out *= np.clip((t - early * 0.4) / early, 0, 1)[:, None]
    for _ in range(9):
        at = frames(r.uniform(0.004, 0.05))
        out[at] += r.normal(0, 3, 2)
    return out / np.sqrt((out ** 2).sum(axis=0).mean())


def reverb(y, seconds=1.6, wet=0.25, dark=0.5, seed=5, before=0.0):
    """The sound in a hall, stereo, with the hall's tail left on."""
    hall = room(seconds, dark, seed)
    dry = stereo(y)
    tail = np.stack([sg.fftconvolve(dry[:, c], hall[:, c]) for c in range(2)], axis=1)
    out = np.zeros((len(tail) + frames(before), 2))
    out[: len(dry)] += dry
    out[frames(before):frames(before) + len(tail)] += tail * wet
    return out


def wide(y, seconds=0.011, amount=0.5):
    """A mono sound given two sides without losing its middle."""
    n = frames(seconds)
    late = np.concatenate([np.zeros(n), y])[: len(y)]
    return np.stack([y + amount * late, y - amount * late], axis=1) / math.sqrt(1 + amount ** 2)


def placed(y, pan):
    """A mono sound at `pan`, -1 left to 1 right."""
    angle = (pan + 1) * math.pi / 4
    return np.stack([y * math.cos(angle), y * math.sin(angle)], axis=1) * math.sqrt(2)


def chorus(y, seed=1, depth=0.0025, count=3):
    r = dice(seed)
    n = len(y)
    t = np.arange(n)
    out = np.zeros((n, 2))
    source = mono(y)
    for k in range(count):
        delay = frames(0.012 + 0.004 * k) + depth * RATE * (1 + np.sin(2 * math.pi * (r.uniform(0.3, 0.9) * t / RATE + r.uniform())))
        late = np.interp(t - delay, t, source, left=0)
        out += placed(late, r.uniform(-0.9, 0.9))
    return stereo(y) * 0.7 + out * 0.5


def pitched(y, semitones):
    """Slowed or hurried like a tape, which is what makes a small beast a large one."""
    ratio = 2 ** (semitones / 12)
    n = int(len(y) / ratio)
    at = np.arange(n) * ratio
    index = np.arange(len(y))
    if y.ndim == 2:
        return np.stack([np.interp(at, index, y[:, c]) for c in range(2)], axis=1)
    if ratio > 1:
        y = low(y, min(20000, 21000 / ratio), 4)
    return sg.resample(y, n) if n > 16 else y[:n]


def stretched(y, factor, grain=0.07, seed=0):
    """Longer or shorter at the pitch it has: windows of the sound laid nearer or further apart, each
    slid a little to where it agrees with the one before."""
    size = frames(grain) // 2 * 2
    hop = size // 2
    if len(y) < size + hop + 4:
        return y
    look = frames(0.008)
    window = np.hanning(size)
    count = max(2, int((len(y) - size) * factor / hop) + 1)
    out = np.zeros(count * hop + size)
    padded = np.concatenate([np.zeros(look), y, np.zeros(look + size)])
    r = dice(seed)
    follow = padded[look:look + hop]
    for k in range(count):
        want = int(min(k * hop / factor + r.uniform(-0.004, 0.004) * RATE * (k > 0), len(y) - size))
        want = max(0, want)
        around = padded[want:want + 2 * look + hop]
        slid = int(np.argmax(np.correlate(around, follow, "valid"))) if k and np.any(follow) else look
        start = want + slid
        out[k * hop:k * hop + size] += padded[start:start + size] * window
        follow = padded[start + hop:start + size]
    return out


@njit(cache=True)
def _throat(freq, jitter, shimmer, sub, sharp, dice_in):
    n = len(freq)
    out = np.empty(n)
    phase, bent, loud, turn, at = 0.0, 1.0, 1.0, 0, 0
    for i in range(n):
        phase += freq[i] * bent / 48000
        if phase >= 1:
            phase -= 1
            turn += 1
            bent = 1 + jitter * dice_in[at % len(dice_in)]
            loud = (1 + shimmer * dice_in[(at + 1) % len(dice_in)]) * (1 - sub if turn % 2 else 1.0)
            at += 2
        out[i] = loud * ((1 - phase) ** sharp - 1 / (sharp + 1))
    return out


THROATS = {
    "a": (730, 1150, 2500), "o": (480, 850, 2400), "u": (330, 700, 2200), "e": (480, 1700, 2550),
    "ae": (800, 1550, 2450), "i": (300, 2100, 2900), "q": (950, 1800, 2700),
}


def growl(freq, vowels, seed=0, rough=0.5, breath=0.25, size=1.0, gravel=26.0):
    """A throat no recording has: pulses that never come evenly, through a mouth that moves from one
    vowel to the next. `size` above 1 is a longer throat, `gravel` how fast it rattles."""
    n = len(freq)
    r = dice(seed)
    pulses = _throat(freq.astype(float), 0.09 * rough, 0.5 * rough, 0.55 * rough, 3.0, r.standard_normal(4096))
    rattle = 1 - 0.6 * rough * (0.5 + 0.5 * np.sin(2 * math.pi * np.cumsum(gravel * (1 + 0.25 * np.interp(np.arange(n), np.linspace(0, n, 40), r.standard_normal(40)))) / RATE))
    air = r.standard_normal(n) * (0.35 + 0.65 * np.clip(pulses, 0, 1))
    source = pulses * rattle + 0.4 * breath * air
    where = np.linspace(0, len(vowels) - 1, n)
    out = low(source, 420 / size, 1) * 0.35
    for index, (level, q) in enumerate([(1.0, 5.0), (0.7, 7.0), (0.38, 8.0)]):
        centre = np.interp(where, np.arange(len(vowels)), [THROATS[v][index] / size for v in vowels])
        out += level * swept(source, centre, q)
    out = drive(out / (np.abs(out).max() + 1e-9), 1.2 + 2.2 * rough)
    return out / np.abs(out).max()


def backwards(y):
    return y[::-1].copy()


def grains(seconds, rate, make, seed, density=None):
    """`rate` small sounds a second, each made by `make(random)`, thrown over the time where
    `density` is high."""
    r = dice(seed)
    count = max(1, int(seconds * rate))
    where = np.linspace(0, 1, 400)
    weight = np.ones(400) if density is None else np.interp(where, np.linspace(0, 1, len(density)), density)
    weight = weight / weight.sum()
    layers = []
    for at in np.sort(r.choice(where, count, p=weight)):
        layers.append((make(r), at * seconds, 1.0))
    return mix(*layers)


PACKS = os.environ.get("RAID_PACKS", "/mnt/nvme8tb/dev/raid-sound-work/sfx/packs")
USED = set()


@lru_cache(maxsize=512)
def _held(name):
    y, rate = sf.read(os.path.join(PACKS, name), dtype="float64", always_2d=True)
    if rate != RATE:
        y = sg.resample_poly(y, RATE // math.gcd(RATE, rate), rate // math.gcd(RATE, rate), axis=0)
    y = y.mean(axis=1)
    peak = np.abs(y).max()
    heard = np.where(np.abs(y) > 0.01 * peak)[0]
    y = y[heard[0]:heard[-1] + 1] / peak
    return high(y, 25)


def taken(name, semitones=0.0, seconds=None, at=0.0):
    """A recording, trimmed and brought to full level, slowed or hurried; `seconds` of it from
    `at`."""
    USED.add(name)
    y = _held(name)
    if semitones:
        y = pitched(y, semitones)
    y = y[frames(at):]
    if seconds is not None and len(y) > frames(seconds):
        y = y[: frames(seconds)]
        fade = min(len(y), frames(0.03))
        y = y.copy()
        y[-fade:] *= np.linspace(1, 0, fade)
    peak = np.abs(y).max()
    return y / peak if peak > 0 else y


def thump(start, end, seconds, fall, bend=0.35, click=0.0, seed=0):
    """The body of a blow: a tone that falls fast and then lingers."""
    y = tone(slide(seconds, start, end, bend)) * rise_fall(seconds, 0.002, fall)
    if click:
        y[: frames(0.004)] += click * dice(seed).standard_normal(frames(0.004)) * np.linspace(1, 0, frames(0.004))
    return y


def _k(y):
    shelf = sg.tf2sos([1.53512485958697, -2.69169618940638, 1.19839281085285], [1, -1.69065929318241, 0.73248077421585])
    cut = sg.tf2sos([1.0, -2.0, 1.0], [1, -1.99004745483398, 0.99007225036621])
    return sg.sosfilt(cut, sg.sosfilt(shelf, y, axis=0), axis=0)


def _loudest(heard, window):
    power = (heard ** 2).sum(axis=1)
    n = frames(window)
    if len(power) < n:
        power = np.pad(power, (0, n - len(power)))
    total = np.concatenate([[0.0], np.cumsum(power)])
    return -0.691 + 10 * math.log10((total[n:] - total[:-n]).max() / n + 1e-12)


def loudness(y, window=0.1):
    """The loudest tenth of a second, in LUFS, halfway between what headphones give and what is left
    of it above 250 Hz, where a phone's own speaker begins."""
    heard = _k(stereo(y))
    return (_loudest(heard, window) + _loudest(high(heard, 250, 3), window)) / 2


def small(y, window=0.1):
    """How much of a sound's loudness a phone's own speaker keeps, in dB."""
    heard = _k(stereo(y))
    return _loudest(high(heard, 250, 3), window) - _loudest(heard, window)


def finish(y, level, ceiling=-1.2, tail=-58, lead=0.0008, most=None):
    """The last step of every sound: no rumble under what a speaker gives, no silence before it, a tail
    that ends where nothing is left, as loud as its kind is, and nothing over the ceiling."""
    y = high(y, 28)
    peak = np.abs(y).max()
    power = np.abs(y).max(axis=1) if y.ndim == 2 else np.abs(y)
    start = int(np.argmax(power > 0.012 * peak))
    y = y[max(0, start - frames(lead)):]
    if most is not None:
        y = y[: frames(most)]
    power = np.abs(y).max(axis=1) if y.ndim == 2 else np.abs(y)
    smooth = np.convolve(power, np.ones(960) / 960, "same")
    heard = np.where(smooth > smooth.max() * 10 ** (tail / 20))[0]
    y = y[: heard[-1] + 1].copy()
    ease = frames(lead)
    y[:ease] = shape(y[:ease], np.linspace(0, 1, ease))
    fade = min(len(y) // 3, frames(0.25))
    y[-fade:] = shape(y[-fade:], np.cos(np.linspace(0, math.pi / 2, fade)) ** 2)
    top = 10 ** (ceiling / 20)
    for _ in range(4):
        y = y * 10 ** ((level - loudness(y)) / 20)
        if np.abs(y).max() <= top:
            break
        y = tamed(y, top)
    return y


def tamed(y, top):
    """Turns a peak down around itself instead of cutting its head off."""
    power = np.abs(y).max(axis=1) if y.ndim == 2 else np.abs(y)
    need = np.minimum(1, top / np.maximum(power, 1e-9))
    n = frames(0.0025) | 1
    gain = uniform_filter1d(minimum_filter1d(need, n), n)
    return np.clip(shape(y, gain), -top, top)


GAP = 2048


def write(path, takes, quality):
    """All the takes of one cue in one file, each in an equal share of it that ends in quiet, so that
    nothing of the next one is smeared into it."""
    share = max(len(t) for t in takes) + GAP
    wide_ = any(t.ndim == 2 for t in takes)
    out = np.zeros((share * len(takes), 2) if wide_ else share * len(takes))
    for index, take in enumerate(takes):
        out[index * share:index * share + len(take)] = stereo(take) if wide_ else take
    raw = np.clip(out, -1, 1).astype(np.float32)
    subprocess.run(
        ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "f32le", "-ar", str(RATE), "-ac", "2" if wide_ else "1", "-i", "-",
         "-c:a", "libvorbis", "-q:a", str(quality), "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact", path],
        input=raw.tobytes(), check=True)
    return out
