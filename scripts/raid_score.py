"""What `scripts/raid-score.py` hears in a take: where its beats truly fall, which of them opens a
bar, and which two bars it can go round between without anybody noticing."""

import math

import numpy as np
import scipy.signal as sg
import soundfile as sf
from scipy.ndimage import gaussian_filter1d, maximum_filter1d

RATE = 48000
HOP = 96


def load(path):
    y, rate = sf.read(path, dtype="float32", always_2d=True)
    if rate != RATE:
        y = sg.resample_poly(y, RATE // math.gcd(RATE, rate), rate // math.gcd(RATE, rate), axis=0).astype(np.float32)
    return y if y.shape[1] == 2 else np.repeat(y[:, :1], 2, axis=1)


def melted(bands, bottom, top, size):
    """Triangles on the mel scale over the bins of a transform of `size`."""
    mel = lambda f: 2595 * np.log10(1 + f / 700)
    edges = 700 * (10 ** (np.linspace(mel(bottom), mel(top), bands + 2) / 2595) - 1)
    f = np.fft.rfftfreq(size, 1 / RATE)
    out = np.zeros((bands, len(f)), dtype=np.float32)
    for k in range(bands):
        low, mid, high = edges[k:k + 3]
        out[k] = np.clip(np.minimum((f - low) / (mid - low), (high - f) / (high - mid)), 0, None)
    return out


def pieces(mono, size, hop):
    """Windowed transforms of a sound, a few seconds at a time so a track never fills memory."""
    window = np.hanning(size).astype(np.float32)
    padded = np.pad(mono, (size // 2, size))
    count = len(mono) // hop
    for start in range(0, count, 4096):
        index = np.arange(start, min(count, start + 4096)) * hop
        view = np.lib.stride_tricks.sliding_window_view(padded, size)[index]
        yield np.abs(np.fft.rfft(view * window, axis=1)).astype(np.float32)


def attacks(mono):
    """How much begins at every 2 ms, over the whole range and in the bass alone."""
    bank = melted(40, 40, 14000, 1024)
    held = np.concatenate([np.log1p(200 * (p @ bank.T)) for p in pieces(mono, 1024, HOP)])
    rise = np.maximum(0, held[4:] - held[:-4])
    rise = np.pad(rise, ((2, 2), (0, 0)))
    whole = rise.mean(axis=1)
    bass = rise[:, :6].mean(axis=1)
    tidy = lambda e: np.clip(e - gaussian_filter1d(e, 250), 0, None) / (e.std() + 1e-9)
    return tidy(whole), tidy(bass)


def pulse(env, bpm, times, parts=(1, 2, 4)):
    """How strongly `env` beats at `bpm`, and at its halves and quarters."""
    total = 0.0
    for k in parts:
        total += abs((env * np.exp(-2j * np.pi * k * bpm / 60 * times)).sum()) / k ** 0.5
    return total


def tempo(env, asked):
    """The tempo nearest `asked` that the attacks agree on best, to a thousandth of a beat a minute."""
    times = np.arange(len(env)) * HOP / RATE
    best = asked
    for span, step in [(asked * 0.02, 0.05), (0.08, 0.004), (0.006, 0.0005)]:
        tries = np.arange(best - span, best + span, step)
        best = float(tries[np.argmax([pulse(env, b, times) for b in tries])])
    return best


def grid(env, bass, bpm, heard):
    """Where beat 0 falls and how far the playing strays from an even beat: a curve of late and early
    along the piece. `heard` are the beats a tracker found, which only say which of the beat's
    quarters is the beat."""
    times = np.arange(len(env)) * HOP / RATE
    beat = 60 / bpm
    both = env + 0.6 * bass
    quarter = np.angle((both * np.exp(-2j * np.pi * 4 / beat * times)).sum()) / (2 * np.pi) * beat / 4 % (beat / 4)
    smooth = maximum_filter1d(both, 9)
    scores = []
    for part in range(4):
        at = np.arange(quarter + part * beat / 4, times[-1], beat)
        level = smooth[np.round(at * RATE / HOP).astype(int).clip(0, len(env) - 1)].mean()
        near = np.abs((heard - at[0] + beat / 2) % beat - beat / 2) if len(heard) else np.array([1.0])
        scores.append(level / smooth.mean() + 4 * float((near < beat / 8).mean()))
    start = quarter + int(np.argmax(scores)) * beat / 4
    strays, where = [], []
    span = 8 * beat
    for centre in np.arange(span / 2, times[-1] - span / 2, span / 2):
        inside = np.abs(times - centre) < span / 2
        turn = (both[inside] * np.exp(-2j * np.pi * 2 / beat * (times[inside] - start))).sum()
        if abs(turn) > 0.06 * both[inside].sum():
            where.append(centre)
            strays.append(np.angle(turn) / (2 * np.pi) * beat / 2)
    return start % beat, np.array(where), np.array(strays), scores


def downbeat(start, bpm, downs, seconds):
    """Which beat of four opens the bar, how many of the tracker's downbeats say so, and how it reads
    in each quarter of the piece."""
    beat = 60 / bpm
    index = np.round((np.asarray(downs) - start) / beat).astype(int)
    fits = np.abs((np.asarray(downs) - start) / beat - index) < 0.2
    votes = np.bincount(index[fits] % 4, minlength=4)
    quarters = []
    for part in range(4):
        inside = fits & (np.asarray(downs) >= seconds * part / 4) & (np.asarray(downs) < seconds * (part + 1) / 4)
        quarters.append(int(np.argmax(np.bincount(index[inside] % 4, minlength=4))) if inside.any() else -1)
    return int(np.argmax(votes)), float(votes.max() / max(1, votes.sum())), quarters


def beats_heard(mono, beats):
    """What every beat sounds like: its harmony, its colour and its loudness."""
    size, hop = 4096, 1024
    f = np.fft.rfftfreq(size, 1 / RATE)
    pitch = np.zeros((12, len(f)), dtype=np.float32)
    for k, freq in enumerate(f):
        if 90 < freq < 3000:
            note = 12 * np.log2(freq / 440) + 9
            pitch[int(round(note)) % 12, k] = max(0, 1 - 2 * abs(note - round(note))) * freq ** -0.5
    bank = melted(36, 40, 14000, size)
    chroma, colour = [], []
    for p in pieces(mono, size, hop):
        chroma.append(p @ pitch.T)
        colour.append(np.log1p(60 * (p @ bank.T)))
    chroma, colour = np.concatenate(chroma), np.concatenate(colour)
    level = np.concatenate([[0], np.cumsum(mono.astype(np.float64) ** 2)])
    rows = []
    for a, b in zip(beats[:-1], beats[1:]):
        one = slice(int(a * RATE / hop), max(int(a * RATE / hop) + 1, int(b * RATE / hop)))
        c = chroma[one].mean(axis=0)
        power = (level[min(len(mono), int(b * RATE))] - level[int(a * RATE)]) / max(1, int((b - a) * RATE))
        rows.append(np.concatenate([c / (np.linalg.norm(c) + 1e-9), colour[one].mean(axis=0), [10 * math.log10(power + 1e-9)]]))
    return np.array(rows)


def alike(rows, a, b, count):
    """How alike `count` beats from `a` and from `b` are, -1 to 1: half harmony, half colour."""
    if a < 0 or b < 0 or a + count > len(rows) or b + count > len(rows):
        return None
    one, two = rows[a:a + count], rows[b:b + count]
    harmony = float((one[:, :12] * two[:, :12]).sum(axis=1).mean())
    x, y = one[:, 12:48], two[:, 12:48]
    x, y = x - x.mean(axis=1, keepdims=True), y - y.mean(axis=1, keepdims=True)
    colour = float(((x * y).sum(axis=1) / (np.linalg.norm(x, axis=1) * np.linalg.norm(y, axis=1) + 1e-9)).mean())
    loud = float(np.abs(one[:, 48] - two[:, 48]).mean())
    return 0.5 * harmony + 0.5 * colour - 0.02 * loud


def novelty(rows, first):
    """How much changes at every bar line, for telling where a section begins."""
    bars = (len(rows) - first) // 4
    out = np.zeros(bars)
    for bar in range(4, bars - 4):
        at = first + 4 * bar
        before, after = rows[at - 16:at].mean(axis=0), rows[at:at + 16].mean(axis=0)
        out[bar] = 1 - float(before[:12] @ after[:12]) / (np.linalg.norm(before[:12]) * np.linalg.norm(after[:12])) \
            + 0.12 * float(np.abs(before[12:48] - after[12:48]).mean()) + 0.02 * abs(before[48] - after[48])
    return out


def rounds(rows, first, bar_seconds, shortest, longest, lengths=(16, 20, 24, 28, 32, 36, 40, 44, 48, 52, 56, 64, 72)):
    """Every pair of bars it could go round between, best first: (score, first bar, bars long, how
    alike what leads into each is, how alike what follows is). What is heard over the seam is what
    led to the end and then what followed the start."""
    change = novelty(rows, first)
    bars = len(change)
    loud = np.array([rows[first + 4 * b:first + 4 * b + 4, 48].mean() for b in range(bars)])
    typical = np.median(loud)
    found = []
    for length in lengths:
        if not shortest <= length * bar_seconds <= longest:
            continue
        for start in range(1, bars - length + 1):
            a, b = first + 4 * start, first + 4 * (start + length)
            before = alike(rows, a - 4, b - 4, 4)
            closer = alike(rows, a - 2, b - 2, 2)
            after = alike(rows, a, b, 8) if b + 8 <= len(rows) else None
            if before is None or closer is None:
                continue
            quiet = max(0.0, float((typical - loud[start:start + length]).max()) - 9)
            score = 0.45 * before + 0.35 * closer + 0.35 * (after if after is not None else 0.62)
            score += 0.10 * min(1, 6 * change[start]) + 0.03 * (length % 8 == 0) + 0.02 * (length % 16 == 0) - 0.01 * quiet
            found.append((score, start, length, before, closer, after))
    return sorted(found, reverse=True)
