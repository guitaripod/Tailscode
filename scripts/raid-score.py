#!/usr/bin/env python3
"""Cuts the raid's score out of its takes: finds where every beat falls, joins each track to itself on
a bar line so nobody hears it go round, brings them all to one loudness and writes the Ogg files and
the numbers the fight keeps time by.

  RAID_TAKES=<folder of FLAC takes> python3 scripts/raid-score.py [track…] [--masters folder]

How each take was made, with its prompt and seeds, is in docs/raid-sound.md."""

import argparse
import math
import os
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import numpy as np
import scipy.signal as sg
import soundfile as sf
from scipy.ndimage import median_filter, minimum_filter1d, uniform_filter1d

import raid_dsp
from raid_score import HOP, RATE, attacks, beats_heard, downbeat, grid, load, novelty, tempo
from raid_score_takes import TAKES

ROOT = Path(__file__).resolve().parent.parent / "TailscodeCore"
MUSIC = ROOT / "Sources" / "CRaidArt" / "music"
SWIFT = ROOT / "Sources" / "TailscodeCore" / "Raid" / "Sound" / "RaidScore+Beats.swift"
LOUD = -16.0
CEILING = 10 ** (-2.0 / 20)
AFTER = RATE * 7 // 10
LEAD = 0.004


def integrated(y):
    """Programme loudness in LUFS, gated as the standard says."""
    heard = raid_dsp._k(y.astype(np.float64))
    power = np.concatenate([[0], np.cumsum((heard ** 2).sum(axis=1))])
    size, hop = RATE * 4 // 10, RATE // 10
    at = np.arange(0, len(heard) - size, hop)
    block = (power[at + size] - power[at]) / size
    kept = block[block > 10 ** ((-70 + 0.691) / 10)]
    kept = kept[kept > kept.mean() * 0.1]
    return -0.691 + 10 * math.log10(kept.mean())


def true_peak(y):
    return max(float(np.abs(sg.resample_poly(y[a:a + RATE * 10], 4, 1, axis=0)).max()) for a in range(0, len(y), RATE * 10))


def measured(env, bass, start, beat, count):
    """Every beat where its own attack is, drawn through its neighbours so one late drummer or one
    missing blow moves nothing."""
    both = env + 0.6 * bass
    index = np.arange(count)
    at = start + index * beat
    reach = int(0.028 * RATE / HOP)
    window = np.hanning(2 * reach + 3)[1:-1]
    off = np.zeros(count)
    sure = np.zeros(count)
    for i, t in enumerate(at):
        centre = int(round(t * RATE / HOP))
        if centre - reach < 0 or centre + reach + 1 > len(both):
            continue
        near = both[centre - reach:centre + reach + 1] * window
        if near.max() > 0.5:
            off[i] = (int(np.argmax(near)) - reach) * HOP / RATE + centre * HOP / RATE - t
            sure[i] = near.max()
    known = sure > 0
    if known.sum() < 8:
        return at
    filled = np.interp(index, index[known], off[known])
    calm = median_filter(filled, 17, mode="nearest")
    return at + uniform_filter1d(calm, 17, mode="nearest")


def slid(y, start, end, reach=0.02, span=0.35):
    """How far the end has to move for what leads into it to lie on what leads into the start, and how
    alike they then are."""
    low = lambda x: sg.sosfiltfilt(sg.butter(2, [60, 5000], "band", fs=RATE, output="sos"), x)
    half, look = int(span * RATE), int(reach * RATE)
    one = low(y[start - half:start + half // 2].mean(axis=1))
    two = low(y[end - half - look:end + half // 2 + look].mean(axis=1))
    level = np.sqrt(np.convolve(two ** 2, np.ones(len(one)), "valid")) * np.linalg.norm(one) + 1e-9
    match = sg.fftconvolve(two, one[::-1], "valid") / level
    away = np.abs(np.arange(len(match)) - look)
    best = int(np.argmax(match - 0.15 * away / look))
    if match[best] < 0.6:
        best = int(np.argmax(np.where(away <= RATE // 500, match, -1)))
    return best - look, float(match[best])


def joined(y, start, end, seconds, match):
    """The loop with its own beginning's lead-in laid under its last moments, so the frame after the
    last is the frame that always followed it."""
    size = min(int(seconds * RATE), start)
    turn = np.linspace(0, math.pi / 2, size)
    out, into = np.cos(turn), np.sin(turn)
    even = 1 / np.sqrt(1 + 2 * max(0.0, match) * out * into)
    body = y[start:end].copy()
    body[-size:] = y[end - size:end] * (out * even)[:, None] + y[start - size:start] * (into * even)[:, None]
    return body


WHINES = (1749, 2648, 2950, 3536, 4400, 5291, 5935, 6291, 8886, 10590, 11450, 12000, 12583)


def quieted(y):
    """Takes out what the model's own decoder hums: thin lines at the same few places whatever key a take
    is in, each turned down by as much as it stands out of what is around it and no more."""
    size = 16384
    spec = np.abs(sg.stft(y.mean(axis=1), RATE, nperseg=size, noverlap=size // 2)[2]) + 1e-9
    floor = 20 * np.log10(np.percentile(spec, 25, axis=1))
    over = floor - median_filter(floor, 61)
    freq = np.arange(len(floor)) * RATE / size
    cut = np.zeros(len(floor))
    for whine in WHINES:
        near = np.where(np.abs(freq - whine) < 12)[0]
        peak = near[int(np.argmax(over[near]))]
        if over[peak] < 7:
            continue
        for k in range(peak - 3, peak + 4):
            cut[k] = min(0, max(-14, 3 - over[k])) if over[k] > 3 else 0
    shape = np.fft.irfft(10 ** (cut / 20))
    taps = np.roll(shape, size // 2) * np.hanning(size)
    print("           whines turned down: " + " ".join(f"{freq[k]:.0f} Hz {cut[k]:.0f} dB" for k in range(1, len(cut) - 1) if cut[k] < 0 and cut[k] == cut[k - 1:k + 2].min()))
    return np.stack([sg.fftconvolve(y[:, side], taps, "full")[size // 2:size // 2 + len(y)] for side in (0, 1)], axis=1)


def mastered(y, loop, take):
    """One loudness for the whole score, and nothing over the ceiling between two samples either."""
    y = sg.sosfilt(sg.butter(2, 26, "high", fs=RATE, output="sos"), y.astype(np.float64), axis=0)
    y = quieted(y)
    for _ in range(3):
        y = y * 10 ** ((LOUD + take.get("lift", 0) - integrated(y[loop[0]:loop[1]])) / 20)
        wide = np.abs(sg.resample_poly(y, 4, 1, axis=0)).max(axis=1)
        need = np.minimum(1, CEILING / np.maximum(wide[: len(y) * 4].reshape(-1, 4).max(axis=1), 1e-9))
        if need.min() >= 1:
            break
        n = RATE // 400 | 1
        y = y * uniform_filter1d(minimum_filter1d(need, n), n)[:, None]
    return y


def largest(rows, bars, intro):
    """The bars at which it is at its height: where a section begins that is as loud and as bright as it
    gets."""
    change = novelty(rows, 0)
    level = np.array([rows[4 * b:4 * b + 4, 48].mean() + 0.7 * rows[4 * b:4 * b + 4, 30:48].mean() for b in range(bars)])
    height = np.array([level[b:b + 4].mean() for b in range(bars)])
    scale = (height - np.median(height)) / (height.std() + 1e-9) + 0.8 * change[:bars] / (change.max() + 1e-9)
    picks = []
    for bar in np.argsort(-scale):
        bar = int(bar)
        if bar >= bars - 2 or (bar - intro) % 4 or any(abs(bar - p) < 8 for p in picks):
            continue
        picks.append(bar)
        if len(picks) == 3:
            break
    return sorted(picks)


def cut(track, takes, masters):
    take = TAKES[track]
    y = load(f"{takes}/{take['take']}.flac")
    y = np.concatenate([np.zeros((RATE, 2), y.dtype), y])
    mono = y.mean(axis=1)
    env, bass = attacks(mono)
    bpm = tempo(env + 0.6 * bass, take["bpm"])
    beat = 60 / bpm
    near = 1 + take["downbeat"]
    start, _, stray, _ = grid(env, bass, bpm, np.arange(near % beat, len(mono) / RATE, beat))
    count = int((len(mono) / RATE - start) / beat)
    beats = measured(env, bass, start, beat, count) - LEAD
    first = int(np.argmin(np.abs(beats - near)))
    bar = lambda b: first + 4 * b
    opening, loop, length = take["opening"], take["loop"], take["bars"]
    a, s, e = (int(round(beats[bar(b)] * RATE)) for b in (opening, loop, loop + length))
    move, match = slid(y, s, e)
    e += move
    body = joined(y, s, e, take.get("fade", 0.3), match)
    whole = np.concatenate([y[a:s], body, y[s:s + AFTER]])
    ease = RATE // 500
    whole[:ease] *= np.linspace(0, 1, ease)[:, None]
    whole[-RATE // 5:] *= np.linspace(1, 0, RATE // 5)[:, None]
    intro, end = s - a, s - a + len(body)
    whole = mastered(whole, (intro, end), take)
    marks = [int(round(b * RATE)) - a for b in beats[bar(opening):bar(loop + length)]]
    marks[0] = 0
    marks[4 * (loop - opening)] = intro
    rows = beats_heard(whole[:end + RATE // 2].mean(axis=1).astype(np.float32), np.append(marks, end) / RATE)
    peaks = take.get("peaks") or largest(rows, len(marks) // 4, loop - opening)
    path = MUSIC / f"{track}.ogg"
    MUSIC.mkdir(parents=True, exist_ok=True)
    raw = np.clip(whole, -1, 1).astype(np.float32)
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "f32le", "-ar", str(RATE), "-ac", "2", "-i", "-", "-c:a", "libvorbis",
                    "-q:a", str(take.get("quality", 5)), "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact", str(path)], input=raw.tobytes(), check=True)
    if masters:
        sf.write(f"{masters}/{track}.flac", raw, RATE, subtype="PCM_24")
    back, _ = sf.read(path, dtype="float64", always_2d=True)
    seam = np.abs(np.diff(np.concatenate([back[end - RATE:end], back[intro:intro + RATE]]), axis=0))
    typical = np.percentile(seam, 99, axis=0)
    gaps = np.diff(np.append(marks, end))
    print(f"{track:10s} {take['take']:16s} {bpm:.3f} BPM  intro {loop - opening} bars {intro / RATE:.2f} s  loop {length} bars {(end - intro) / RATE:.2f} s  {path.stat().st_size / 1e6:.2f} MB")
    print(f"           {integrated(back[intro:end]):.2f} LUFS  true peak {20 * math.log10(true_peak(back)):.2f} dB  seam moved {move / 48:.1f} ms alike {match:.2f}, step {float((seam[RATE - 1] / typical).max()):.2f} of a loud one"
          f"  beats {gaps.min() / 48:.1f}…{gaps.max() / 48:.1f} ms, strays {1000 * float(np.std(stray)) if len(stray) else 0:.1f} ms  largest at {peaks}", flush=True)
    return dict(bpm=round(60 * RATE * len(gaps) / float(np.sum(gaps)), 3), key=take["key"], intro=intro, end=end, marks=marks, peaks=peaks)


def swift(tracks):
    lines = ["/// Written by `scripts/raid-score.py` out of the same takes as the files in `CRaidArt/music`.", "extension RaidScore {",
             "    static let measured: [RaidTrack: RaidPiece] = [" + ", ".join(f".{t}: {t}" for t in tracks) + "]", ""]
    for name, piece in tracks.items():
        lines += [f"    private static let {name} = RaidPiece(", f"        bpm: {piece['bpm']}, key: \"{piece['key']}\", loopStart: {piece['intro']}, loopEnd: {piece['end']},", "        beats: ["]
        row = "           "
        for mark in piece["marks"]:
            word = f" {mark},"
            if len(row) + len(word) > 118:
                lines.append(row)
                row = "           "
            row += word
        lines += [row, f"        ], peaks: {piece['peaks']})", ""]
    return "\n".join(lines[:-1] + ["}", ""])


def main():
    asked = argparse.ArgumentParser(description=__doc__)
    asked.add_argument("tracks", nargs="*")
    asked.add_argument("--masters", help="where to keep each track as FLAC too")
    given = asked.parse_args()
    takes = os.environ.get("RAID_TAKES", ".")
    made = {track: cut(track, takes, given.masters) for track in TAKES if not given.tracks or track in given.tracks}
    if not given.tracks:
        SWIFT.write_text(swift(made))
        print(f"{sum(p.stat().st_size for p in MUSIC.glob('*.ogg')) / 1e6:.2f} MB of music")


if __name__ == "__main__":
    main()
