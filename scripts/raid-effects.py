#!/usr/bin/env python3
"""Makes every effect of the raid (`RaidCue`) out of public-domain recordings and arithmetic, and
writes them to CRaidArt/effects.

  RAID_PACKS=<folder of packs> python3 scripts/raid-effects.py [name…] [--out folder]

Where each recording comes from is in docs/raid-sound.md. The same recipes and packs give the same
files. Notes are only ever C, G and D, so the mixer can lay them in any key (`RaidCue.isTuned`)."""

import argparse
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import raid_beasts as beasts
from raid_dsp import *

HOME = Path(__file__).resolve().parent.parent / "TailscodeCore" / "Sources" / "CRaidArt" / "effects"
CUES = {}

A = "100-CC0-SFX_0/files/"
WM = "100-CC0-wood-metal-SFX/files/"
BANG = "25-CC0-bang-sfx/files/"
RPG = "80-CC0-RPG-SFX_0/files/"
SCI = "sci-fi-sfx/files/"
KSCI = "sci-fi-sounds/files/Audio/"
V2 = "sfx_100_v2/files/sfx100v2_"
BF = "sfx_breaking_and_falling/files/bfh1_"
KRPG = "50-rpg-sound-effects/files/OGG/"
HITS = "37-hitspunches/files/hits/"
SWISH = "swishes-sound-pack/files/swishes/"
MAGIC = "magic-spell-sfx/files/"
UI = "interface-sounds/files/Audio/"

C2, G2, C3, D3, G3, C4, D4, G4, C5, D5, G5, C6, D6, G6, C7, D7, G7 = (
    440 * 2 ** ((n - 69) / 12) for n in (36, 43, 48, 50, 55, 60, 62, 67, 72, 74, 79, 84, 86, 91, 96, 98, 103))


def cue(name, takes=1, level=-20, quality=2, most=None, tail=-52):
    def keep(make):
        CUES[name] = (make, takes, level, quality, most, tail)
        return make
    return keep


def whoosh(seconds, low_, top, last, seed, peak=0.45, q=1.1, sharp=2.2):
    """Air parted by something: noise whose brightness rises to its nearest point and falls away."""
    curve = np.exp(line(seconds, (0, math.log(low_)), (peak, math.log(top)), (1, math.log(last))))
    y = swept(noise(seconds, seed, -0.6), curve, q) * bump(seconds, peak, sharp)
    return y / np.abs(y).max()


def crackle(seconds, rate, seed, bottom=1500, top=7000, density=None):
    def one(r):
        y = band(r.standard_normal(frames(r.uniform(0.002, 0.009))), bottom, top) * r.uniform(0.2, 1) ** 2
        return y * np.linspace(1, 0, len(y))
    y = grains(seconds, rate, one, seed, density)
    return y / np.abs(y).max()


def sparkle(seconds, rate, seed, notes, fall=0.5, density=None, model=GLASS):
    """Small bells thrown over the time, in both ears."""
    def one(r):
        return placed(rung(model, r.choice(notes), fall * 1.2, fall * r.uniform(0.5, 1), int(r.integers(1e6))), r.uniform(-0.8, 0.8)) * r.uniform(0.25, 1)
    y = grains(seconds, rate, one, seed, density)
    return y / np.abs(y).max()


def flames(seconds, seed, body=380):
    """Burning: a roar that flutters, and wood giving way in it."""
    n = frames(seconds)
    steps = int(seconds * 22) + 2
    flutter = 0.65 + 0.35 * np.interp(np.arange(n), np.linspace(0, n, steps), dice(seed + 1).uniform(-1, 1, steps))
    roar = swept(band(noise(seconds, seed, -1.2), 60, 5000), body * (1 + 1.2 * flutter), 0.6, "low") * flutter
    return mix((roar / np.abs(roar).max(), 0, 1), (crackle(seconds, 55, seed + 2), 0, 0.3))[:n]


def zap(seconds, seed, rate=70):
    """Current jumping: a torn buzz with arcs in it."""
    r = dice(seed)
    n = frames(seconds)
    steps = int(seconds * rate) + 2
    f = 95 * (1 + 0.5 * np.interp(np.arange(n), np.linspace(0, n, 30), r.uniform(-1, 1, 30)))
    buzz = tone(f, "saw") * np.sign(np.sin(2 * math.pi * np.cumsum(f * 7.13) / RATE))
    gate = np.interp(np.arange(n), np.linspace(0, n, steps), (r.uniform(0, 1, steps) > 0.35).astype(float))
    torn = high(buzz * gate, 900)
    return mix((torn / np.abs(torn).max(), 0, 0.7), (crackle(seconds, 120, seed + 1, 2500, 12000), 0, 0.8))[:n]


def boom(seed, start=130, end=31, seconds=1.6, fall=1.1, crunch="explosionCrunch_003", down=-2, body=2.4):
    """A blow with weight under it that a small speaker still says: the drop is pushed until it has
    overtones."""
    return mix(
        (drive(thump(start, end, seconds, fall, click=0.6, seed=seed), body), 0, 0.95),
        (drive(thump(start * 2.9, end * 5, 0.3, 0.16, seed=seed), 2), 0, 0.28),
        (taken(KSCI + crunch + ".ogg", down), 0, 0.75),
        (band(noise(0.35, seed + 3, -0.5), 150, 2600) * rise_fall(0.35, 0.001, 0.22), 0, 0.16))


# Steel, wood and arrows.

@cue("swing-light", takes=3, level=-27, quality=0)
def swing_light(k):
    return mix(
        (whoosh(0.24, 700, [4200, 3500, 4900][k], 1300, 40 + k, 0.5, 1.3), 0, 1),
        (high(taken(SWISH + f"swish-{[2, 5, 9][k]}.wav", [2, 0, 3][k], 0.26), 900), 0, 0.5),
        (struck([(5200 + 310 * k, 1, 0.3), (7350 + 200 * k, 0.6, 0.25)], 0.2) * bump(0.2, 0.5), 0.02, 0.06))


@cue("swing-heavy", takes=3, level=-24, quality=0)
def swing_heavy(k):
    return mix(
        (whoosh(0.42, 180, [1500, 1250, 1800][k], 320, 50 + k, 0.52, 0.9), 0, 1),
        (taken(SWISH + f"swish-{[1, 7, 12][k]}.wav", [-7, -6, -8][k], 0.45), 0.02, 0.6),
        (tone(slide(0.4, 75, 125)) * bump(0.4, 0.55), 0, 0.45))


@cue("hit-light", takes=4, level=-22, quality=0)
def hit_light(k):
    return mix(
        (taken(HITS + f"hit{['20', '22', '23', '32'][k]}.mp3.flac", [0, 1, 0, 1][k], 0.24), 0, 0.9),
        (thump([190, 175, 205, 165][k], 78, 0.16, 0.12, click=0.5, seed=k), 0, 0.7),
        (taken(RPG + f"blade_0{[1, 3, 2, 3][k]}.ogg", [-1, 0, 1, 3][k], 0.12), 0, 0.28),
        (struck(plate(2100 + 170 * k, 7, 60 + k, 0.16), 0.2, k), 0, 0.09))


@cue("hit-heavy", takes=3, level=-17.5, quality=1)
def hit_heavy(k):
    y = mix(
        (taken(HITS + f"hit{['35', '20', '17'][k]}.mp3.flac", [-4, -5, -4][k], 0.4), 0, 0.85),
        (drive(thump([165, 150, 178][k], 46, 0.42, 0.32, click=0.7, seed=70 + k), 2.2), 0, 0.85),
        (taken(BF + f"hit_{['03', '07', '10'][k]}.ogg", -3, 0.3), 0, 0.5),
        (struck(plate(720 + 60 * k, 11, 80 + k, 0.42), 0.5, k), 0, 0.12),
        (band(noise(0.12, 90 + k), 1500, 9000) * rise_fall(0.12, 0.0008, 0.07), 0, 0.22))
    return mono(reverb(drive(y, 1.5), 0.55, 0.10, 0.6, 5))


@cue("hit-critical", takes=2, level=-14.5, quality=2)
def hit_critical(k):
    y = mix(
        (taken(HITS + f"hit{['35', '17'][k]}.mp3.flac", -5, 0.45), 0, 0.8),
        (boom(100 + k, 185, 36, 0.9, 0.6, "explosionCrunch_002", 3), 0, 0.8),
        (taken(BF + f"metal_hit_{['05', '02'][k]}.ogg", -2), 0, 0.5),
        (band(noise(0.16, 110 + k), 2500, 14000) * rise_fall(0.16, 0.0005, 0.09), 0, 0.42))
    ring = mix((rung(BELL, G6, 1.0, 0.75, k), 0, 0.5), (rung(BELL, C7, 0.9, 0.6, k + 4), 0.004, 0.36), (rung(GLASS, D7, 0.7, 0.4, k + 8), 0.008, 0.2))
    return reverb(mix((stereo(drive(y, 1.6)), 0, 1), (wide(ring, 0.009), 0, 0.42)), 1.3, 0.16, 0.45, 7)


@cue("block", takes=3, level=-19.5, quality=1)
def block(k):
    y = mix(
        (struck(plate([430, 395, 470][k], 16, 120 + k, 0.62, 0.86), 0.7, k), 0, 0.62),
        (taken(WM + f"metal_sheet_0{[1, 2, 5][k]}.ogg", [-3, -4, -1][k]), 0, 0.55),
        (taken(WM + f"wood_hit_0{[2, 5, 8][k]}.ogg", -4), 0, 0.6),
        (thump(230, 105, 0.16, 0.12, click=0.5, seed=k), 0, 0.7))
    return mono(reverb(y, 0.6, 0.08, 0.5, 6))


@cue("arrow-loose", takes=3, level=-25, quality=0)
def arrow_loose(k):
    return mix(
        (plucked([118, 131, 109][k], 0.22, 0.13, 0.62, k), 0, 0.7),
        (taken(KRPG + f"cloth{k + 1}.ogg", 5, 0.1), 0, 0.2),
        (whoosh(0.26, 1200, [4600, 5200, 4100][k], 2200, 130 + k, 0.3, 1.6), 0.012, 0.8))


@cue("arrow-land", takes=3, level=-23, quality=0)
def arrow_land(k):
    t = clock(0.24)
    shiver = tone(np.full(len(t), [172.0, 188, 160][k]), "saw") * (0.5 + 0.5 * np.sin(2 * math.pi * 41 * t)) * np.exp(-6.9 * t / 0.2)
    return mix(
        (taken(WM + f"wood_hit_0{[1, 4, 7][k]}.ogg", [2, 0, 3][k], 0.14), 0, 0.9),
        (thump(310, 135, 0.08, 0.06, click=0.8, seed=k), 0, 0.6),
        (low(shiver, 1800), 0.004, 0.2))


# Spells: what is cast gathers, what lands breaks.

@cue("cast-fire", level=-21, quality=0)
def cast_fire(_):
    s = 0.95
    return reverb(mix(
        (flames(s, 200, 300) * bump(s, 0.78, 1.6), 0, 0.8),
        (whoosh(s, 120, 1500, 700, 203, 0.8, 0.8, 2.5), 0, 0.8),
        (taken(RPG + "spell_fire_04.ogg", -2), 0.12, 0.5),
        (tone(slide(s, 55, 118)) * bump(s, 0.8, 2), 0, 0.4)), 0.8, 0.1, 0.6)


@cue("impact-fire", takes=2, level=-17, quality=1)
def impact_fire(k):
    s = 1.35
    burn = flames(s, 210 + k, 620) * rise_fall(s, 0.004, 1.05)
    side = mix((placed(burn, -0.35), 0, 1), (placed(flames(s, 216 + k, 520) * rise_fall(s, 0.02, 1.2), 0.4), 0, 0.8))
    return reverb(mix(
        (stereo(drive(boom(220 + k, 125, 34, 0.9, 0.6, ["explosionCrunch_002", "explosionCrunch_001"][k], 1), 1.5)), 0, 0.9),
        (side, 0, 0.75),
        (stereo(taken(RPG + f"spell_fire_0{[2, 6][k]}.ogg", -3)), 0, 0.45)), 1.1, 0.12, 0.65)


@cue("cast-ice", level=-22, quality=0)
def cast_ice(_):
    s = 0.95
    return reverb(mix(
        (sparkle(s, 26, 230, [C6, D6, G6, C7, D7, G7], 0.28, [0.1, 0.4, 0.9, 1]), 0, 0.6),
        (wide(high(noise(s, 231, 0.4), 5200) * bump(s, 0.8, 2.2)), 0, 0.16),
        (stereo(backwards(taken(BF + "glass_falling_02.ogg", -2))), 0.12, 0.4),
        (stereo(tone(slide(s, G4, G5)) * bump(s, 0.82, 2.5)), 0, 0.12)), 1.2, 0.2, 0.25)


@cue("impact-ice", takes=2, level=-17, quality=1)
def impact_ice(k):
    ring = mix(*[(placed(rung(GLASS, f, 1.1, fall, i + 9 * k), pan), at, g) for i, (f, fall, pan, at, g) in enumerate(
        [(C6, 0.9, -0.3, 0, 0.5), (G6, 0.8, 0.4, 0.006, 0.42), (D7, 0.6, -0.6, 0.012, 0.3), (C7, 0.7, 0.2, 0.018, 0.34)])])
    return reverb(mix(
        (stereo(drive(taken(BF + f"glass_breaking_0{[3, 4][k]}.ogg", [-3, -2][k]), 3.5)), 0, 0.9),
        (stereo(taken(BF + f"rock_breaking_0{[1, 3][k]}.ogg", 1)), 0, 0.5),
        (ring, 0, 0.36),
        (stereo(drive(thump(190, 58, 0.4, 0.26, click=0.8, seed=k), 2)), 0, 0.5),
        (stereo(drive(taken(BF + f"glass_falling_0{[2, 3][k]}.ogg", 1), 3)), 0.09, 0.5)), 1.3, 0.16, 0.3)


@cue("cast-thunder", level=-21, quality=0)
def cast_thunder(_):
    s = 0.85
    hum = drive(tone(slide(s, 50, 108), "saw"), 2)
    return reverb(mix(
        (zap(s, 240) * line(s, (0, 0.1), (0.9, 1), (1, 0.4)), 0, 0.8),
        (low(hum, 700) * bump(s, 0.86, 1.8), 0, 0.5),
        (swept(noise(s, 243), slide(s, 900, 6500), 5) * bump(s, 0.88, 2.2), 0, 0.12)), 0.7, 0.1, 0.4)


@cue("impact-thunder", takes=2, level=-16, quality=2)
def impact_thunder(k):
    crack = mix(*[(high(noise(0.09, 250 + 7 * k + i, -0.3), 300) * rise_fall(0.09, 0.0004, fall), at, g) for i, (at, g, fall) in enumerate(
        [(0, 1, 0.06), ([0.021, 0.034][k], 0.75, 0.05), ([0.055, 0.07][k], 0.6, 0.07), ([0.098, 0.13][k], 0.4, 0.08)])])
    crack /= np.abs(crack).max()
    roll = taken(V2 + "thunder_01.ogg", [2, 0][k], 1.7, [0.2, 0.3][k])
    return reverb(mix(
        (wide(crack, 0.007, 0.4), 0, 0.9),
        (stereo(boom(260 + k, 120, 30, 1.2, 0.8, "explosionCrunch_000", 0)), 0, 0.7),
        (wide(drive(roll, 1.8), 0.013) * line(len(roll) / RATE, (0, 1), (0.6, 0.7), (1, 0))[:len(roll), None], 0.02, 0.6),
        (stereo(zap(0.35, 263 + k) * rise_fall(0.35, 0.001, 0.3)), 0.01, 0.35)), 1.4, 0.14, 0.6)


@cue("cast-light", level=-22, quality=0)
def cast_light(_):
    s = 0.95
    climb = mix(*[(placed(rung(BELL, f, 0.8, 0.5, i), pan), 0.07 + 0.105 * i, 0.4 + 0.09 * i) for i, (f, pan) in enumerate(
        [(C5, -0.5), (G5, 0.3), (C6, -0.2), (D6, 0.5), (G6, -0.4), (C7, 0.1)])])
    pad = voices([C4, G4, C5], s, "a", 270, 3, 0.05) * bump(s, 0.8, 1.6)[:, None]
    return reverb(mix((climb, 0, 0.5), (pad, 0, 0.35), (wide(high(noise(s, 272), 6000) * bump(s, 0.85, 2.5)), 0, 0.06)), 1.4, 0.25, 0.3)


@cue("impact-light", takes=2, level=-17, quality=1)
def impact_light(k):
    chord = mix(*[(placed(rung(BELL, f, 1.4, fall, i + 20 * k), pan), at, g) for i, (f, fall, pan, at, g) in enumerate(
        [(C5, 1.4, 0, 0, 0.8), (G5, 1.2, -0.4, 0.003, 0.6), (C6, 1.1, 0.4, 0.006, 0.6), ([D6, G6][k], 0.9, -0.6, 0.01, 0.45), (C7, 0.7, 0.6, 0.014, 0.3)])])
    bloom = voices([C4, G4, C5, [G5, D5][k]], 1.2, "a", 280 + k, 3, 0.05) * rise_fall(1.2, 0.03, 1.0)[:, None]
    return reverb(mix(
        (chord, 0, 0.42), (bloom, 0, 0.5),
        (stereo(whoosh(0.5, 900, 6500, 1500, 283 + k, 0.12, 0.7, 1.4)), 0, 0.5),
        (stereo(drive(thump(180, 62, 0.4, 0.28, click=0.4, seed=k), 1.8)), 0, 0.7),
        (sparkle(0.9, 22, 285 + k, [C7, D7, G7], 0.3, [1, 0.6, 0.2, 0.1]), 0.05, 0.22)), 1.7, 0.2, 0.3)


@cue("cast-dark", level=-21, quality=0)
def cast_dark(_):
    s = 1.0
    murmur = voices([65.4, 69.3, 98, 103.8], s, "u", 290, 4, 0.2, 2) * bump(s, 0.82, 1.6)[:, None]
    return reverb(mix(
        (murmur, 0, 0.8),
        (stereo(swept(noise(s, 291, -0.8), slide(s, 2600, 240, 0.7), 1.6) * bump(s, 0.7, 1.4)), 0, 0.4),
        (stereo(backwards(taken("ghost/files/ghost.wav", -5, 1.0, 0.3))[: frames(s)] * bump(s, 0.8, 1.2)), 0, 0.5),
        (stereo(tone(slide(s, 88, 44)) * bump(s, 0.8, 1.5)), 0, 0.5)), 1.4, 0.2, 0.7)


@cue("impact-dark", takes=2, level=-16.5, quality=1)
def impact_dark(k):
    howl = pitched(taken(f"rpg-sound-pack/files/RPG Sound Pack/NPC/shade/shade{[12, 13][k]}.wav"), -7)
    return reverb(mix(
        (stereo(drive(thump([105, 96][k], 29, 1.3, 1.0, click=0.5, seed=300 + k), 3)), 0, 0.62),
        (stereo(taken(KSCI + "lowFrequency_explosion_001.ogg", 2)), 0, 0.5),
        (voices([65.4, 92.5, 98, 138.6, 261.6, 277.2], 1.1, "o", 301 + k, 3, 0.2, 2) * rise_fall(1.1, 0.02, 0.9)[:, None], 0, 0.8),
        (wide(swept(noise(0.9, 303 + k, -0.4), slide(0.9, 3200, 260, 0.6), 1.8) * rise_fall(0.9, 0.002, 0.8)), 0, 0.7),
        (stereo(howl), 0.03, 0.6)), 1.5, 0.18, 0.75)


@cue("cast-wind", level=-23, quality=0)
def cast_wind(_):
    s = 0.85
    t = clock(s)
    turn = np.exp(np.interp(t, [0, s], [math.log(380), math.log(2300)]) + 0.35 * np.sin(2 * math.pi * (3 + 4 * t) * t))
    y = noise(s, 310, -0.5)
    return mix(
        (placed(swept(y, turn, 2.2) * (0.5 + 0.5 * np.sin(2 * math.pi * (3 + 4 * t) * t)) * bump(s, 0.8, 1.3), -0.7), 0, 0.9),
        (placed(swept(noise(s, 311, -0.5), turn, 2.2) * (0.5 - 0.5 * np.sin(2 * math.pi * (3 + 4 * t) * t)) * bump(s, 0.8, 1.3), 0.7), 0, 0.9),
        (stereo(low(noise(s, 312, -1), 500) * bump(s, 0.8, 1.6)), 0, 0.3))


@cue("impact-wind", takes=2, level=-18, quality=1)
def impact_wind(k):
    cuts = mix(*[(placed(mix((whoosh(0.3, 500, top, 900, 320 + 5 * k + i, 0.22, 1.2, 1.6), 0, 1), (high(taken(SWISH + f"swish-{n}.wav", 0, 0.3), 600), 0, 0.5)), pan), at, g) for i, (top, n, pan, at, g) in enumerate(
        [(5200, 3, -0.6, 0, 1), (4300, 6, 0.6, [0.075, 0.09][k], 0.85), (6000, 10, 0, [0.15, 0.17][k], 0.9)])])
    return reverb(mix(
        (cuts, 0, 0.8),
        (stereo(thump(150, 70, 0.25, 0.18, click=0.6, seed=k)), 0, 0.7),
        (placed(swept(noise(1.1, 334 + k, -0.4), line(1.1, (0, 420), (0.2, 1250), (0.55, 760), (1, 380)), 5) * bump(1.1, 0.22, 1.2), -0.3), 0, 0.8),
        (wide(band(noise(1.1, 330 + k, -0.8), 200, 3500) * rise_fall(1.1, 0.03, 0.9)), 0, 0.6)), 0.8, 0.12, 0.45)


# What helps.

@cue("heal", level=-22, quality=1)
def heal(_):
    climb = mix(*[(placed(mix((plucked(f, 1.0, 0.9, 0.5, i), 0, 0.5), (rung(BELL, f * 2, 0.9, 0.6, i), 0, 0.3)), pan), 0.075 * i, 0.8) for i, (f, pan) in enumerate(
        [(C4, -0.5), (G4, -0.2), (C5, 0.1), (D5, 0.3), (G5, 0.5), (C6, 0)])])
    pad = voices([C4, G4, C5, D5], 1.5, "a", 340, 3, 0.03) * bump(1.5, 0.35, 1.2)[:, None]
    return reverb(mix((climb, 0, 0.7), (pad, 0, 0.4), (sparkle(1.0, 14, 341, [C7, D7, G7], 0.4, [0.1, 0.5, 1, 0.5]), 0.2, 0.14)), 1.8, 0.28, 0.35)


@cue("buff", level=-21, quality=1)
def buff(_):
    def horn(f, s, seed):
        y = sum(tone(np.full(frames(s), f * d), "saw", p) for d, p in ((0.996, 0.1), (1, 0.4), (1.004, 0.8)))
        return swept(y, line(s, (0, 500), (0.25, 3400), (1, 900)), 0.8, "low") * rise_fall(s, 0.02, s * 1.1)
    call = mix((horn(C4, 0.5, 1), 0, 0.3), (horn(G4, 0.95, 2), 0.13, 0.3), (horn(C5, 0.95, 3), 0.13, 0.26), (horn(D5, 0.8, 4), 0.26, 0.12))
    return reverb(mix(
        (chorus(call, 350), 0, 0.8), (sparkle(0.7, 20, 351, [C6, G6, C7, D7], 0.4, [0.2, 1, 0.6]), 0.1, 0.25),
        (stereo(whoosh(0.7, 200, 2600, 900, 352, 0.4, 0.7)), 0, 0.3), (stereo(thump(120, 66, 0.4, 0.3, seed=2)), 0.13, 0.5)), 1.1, 0.16, 0.5)


@cue("volley", takes=4, level=-24, quality=0)
def volley(k):
    r = dice(360 + k)
    stones = [taken(HITS + f"hit{n}.mp3.flac", 5, 0.09) for n in ("22", "23", "32", "09", "17")]
    wood = [taken(WM + f"wood_hit_0{n}.ogg", 5, 0.08) for n in (1, 3, 6, 9)]
    steel = [taken(BF + f"metal_hit_0{n}.ogg", 3, 0.09) for n in (1, 3, 6)]
    layers = []
    for i in range(9):
        at = 0 if i == 0 else float(r.uniform(0.0, 0.34)) ** 1.1
        kind = [stones, wood, stones, steel][int(r.integers(4))]
        layers.append((placed(kind[int(r.integers(len(kind)))] * r.uniform(0.4, 1), float(r.uniform(-0.75, 0.75))), at, 1.0))
    layers.append((stereo(band(noise(0.4, 370 + k, -0.8), 150, 1200) * bump(0.4, 0.3)), 0, 0.12))
    return mix(*layers)


@cue("summon", level=-19, quality=1)
def summon(_):
    rise = 0.5
    gate = voices([C3, G3, C4, D4], 1.7, "a", 380, 3, 0.05) * np.concatenate([bump(1.0, 0.5, 1.6)[: frames(0.5)], rise_fall(1.2, 0.001, 1.2)])[:, None]
    land = mix((placed(rung(BELL, C5, 1.2, 1.0, 1), -0.3), 0, 0.6), (placed(rung(BELL, G5, 1.2, 0.9, 2), 0.3), 0.004, 0.5), (rung(BELL, C6, 1, 0.8, 3), 0.008, 0.35))
    return reverb(mix(
        (gate, 0, 0.5), (stereo(whoosh(rise + 0.06, 150, 3600, 2400, 381, 0.94, 0.8, 2)), 0, 0.5),
        (land, rise, 0.45), (stereo(drive(thump(150, 52, 0.5, 0.35, click=0.6, seed=3), 2)), rise, 0.75),
        (sparkle(0.8, 18, 382, [C6, D6, G6, C7], 0.4, [1, 0.5, 0.2]), rise, 0.2)), 1.5, 0.2, 0.4)


# The boss's great moments.

@cue("stagger-break", level=-12, quality=3)
def stagger_break(_):
    glass = mix(
        (placed(taken(BF + "glass_breaking_03.ogg", -3), -0.5), 0, 0.9), (placed(taken(BF + "glass_breaking_04.ogg", -5), 0.5), 0.004, 0.9),
        (placed(taken(BF + "glass_breaking_01.ogg", 0), 0.1), 0, 0.8), (placed(taken(BF + "glass_breaking_06.ogg", -2), -0.2), 0.05, 0.6),
        (placed(taken(BF + "glass_falling_02.ogg", 0), 0.6), 0.28, 0.42), (placed(taken(BF + "glass_falling_03.ogg", 2), -0.6), 0.46, 0.34),
        (placed(taken(BF + "glass_falling_04.ogg", 4), 0.3), 0.7, 0.22))
    ring = mix(*[(placed(rung(GLASS, f, 2.0, fall, i), pan), at, g) for i, (f, fall, pan, at, g) in enumerate(
        [(C6, 1.8, -0.4, 0, 0.5), (G6, 1.5, 0.4, 0.004, 0.4), (D7, 1.0, 0, 0.01, 0.3), (C5, 1.8, 0, 0, 0.5)])])
    return reverb(mix(
        (drive(glass, 3), 0, 0.95), (ring, 0, 0.3),
        (stereo(drive(boom(400, 170, 27, 2.0, 1.5, "explosionCrunch_004", 2, 3), 1.6)), 0, 1.0),
        (stereo(taken(BF + "metal_hit_05.ogg", -7)), 0, 0.5),
        (wide(band(noise(0.3, 401), 1800, 15000) * rise_fall(0.3, 0.0005, 0.16)), 0, 0.4),
        (wide(swept(noise(1.8, 402, -0.6), slide(1.8, 5000, 160, 0.5), 0.8) * rise_fall(1.8, 0.004, 1.5)), 0.02, 0.24)), 2.4, 0.16, 0.45)


@cue("boss-charge", level=-19, quality=1)
def boss_charge(_):
    s = 2.0
    t = clock(s)
    strain = sum(tone(slide(s, f, f * 4, 1.5), "saw", p) for f, p in ((55, 0), (55.6, 0.3), (82.6, 0.6)))
    shake = 0.55 + 0.45 * np.sin(2 * math.pi * np.cumsum(line(s, (0, 4), (1, 26))) / RATE)
    y = mix(
        (swept(strain, slide(s, 220, 3800, 1.3), 1.4, "low") * shake * line(s, (0, 0.05), (0.96, 1), (1, 0.7)) ** 1.6, 0, 0.35),
        (swept(noise(s, 410, -0.5), slide(s, 180, 5200, 1.4), 1.5) * line(s, (0, 0.02), (0.97, 1), (1, 0.5)) ** 2, 0, 0.4),
        (tone(slide(s, 36, 92, 1.6)) * line(s, (0, 0.2), (1, 1)), 0, 0.5))
    return reverb(wide(y, 0.013, 0.45), 0.7, 0.1, 0.4)


@cue("boss-death", level=-13, quality=2)
def boss_death(_):
    blasts = [(0, "explosionCrunch_000", 0, -0.3, 0.7), (0.34, "explosionCrunch_002", -1, 0.4, 0.65), (0.62, "explosionCrunch_003", -2, -0.5, 0.75), (0.98, "explosionCrunch_004", 1, 0, 1)]
    layers = [(placed(taken(KSCI + n + ".ogg", d), pan), at, g * 0.8) for at, n, d, pan, g in blasts]
    layers += [(stereo(drive(thump(130 - 14 * i, 40 - 3 * i, 0.6, 0.4, click=0.5, seed=420 + i), 2.4)), at, 0.55) for i, (at, *_) in enumerate(blasts[:3])]
    ash = sparkle(1.9, 26, 421, [C6, D6, G6, C7, D7], 0.6, [0.4, 1, 0.8, 0.4, 0.1])
    return reverb(mix(
        *layers,
        (stereo(drive(thump(150, 25, 2.0, 1.6, click=0.6, seed=424), 3)), 0.98, 0.95),
        (wide(swept(noise(2.4, 425, -0.7), slide(2.4, 4200, 140, 0.6), 0.8) * rise_fall(2.4, 0.01, 1.9)), 0.98, 0.35),
        (voices([C3, G3, C4], 2.2, "o", 426, 3, 0.1) * bump(2.2, 0.2, 1.3)[:, None], 1.0, 0.35),
        (ash, 1.15, 0.2)), 2.2, 0.16, 0.5)


@cue("phase-change", level=-13.5, quality=2)
def phase_change(_):
    at = 0.55
    pull = backwards(taken(KSCI + "explosionCrunch_001.ogg", -2, at))
    groan = mix((stretched(taken(V2 + "metal_hit_01.ogg", -14), 2.2, 0.12), 0, 0.8), (struck(plate(98, 18, 430, 1.9, 0.9), 2.0), 0, 0.6))
    crowd = voices([C3, 138.6, G3, 207.7], 1.9, "a", 431, 4, 0.12, 1.6) * rise_fall(1.9, 0.02, 1.8)[:, None]
    return reverb(mix(
        (stereo(pull), 0, 0.5), (stereo(whoosh(at, 120, 3200, 2600, 432, 0.96, 0.7, 2)), 0, 0.45),
        (stereo(drive(boom(433, 140, 26, 1.9, 1.5, "explosionCrunch_004", 0, 3), 1.7)), at, 1.0),
        (stereo(groan), at, 0.42), (crowd, at, 0.42),
        (wide(band(noise(0.3, 434), 900, 12000) * rise_fall(0.3, 0.0006, 0.18)), at, 0.4)), 2.2, 0.18, 0.6)


# The bomb.

@cue("bomb-plant", level=-21, quality=0)
def bomb_plant(_):
    chirp = lambda f, s: tone(np.full(frames(s), f), "square") * rise_fall(s, 0.002, s * 1.6)
    return mix(
        (taken(KRPG + "metalLatch.ogg"), 0, 0.8), (taken(WM + "lock_open_01.ogg", -1), 0.13, 0.7), (taken(BF + "metal_hit_05.ogg", -1), 0.02, 0.5),
        (low(chirp(1046.5, 0.07), 5000), 0.42, 0.22), (low(chirp(1396.9, 0.1), 5000), 0.52, 0.22))


@cue("bomb-beep", level=-24, quality=0)
def bomb_beep(_):
    s = 0.13
    y = tone(np.full(frames(s), 1975.5), "square") * 0.6 + tone(np.full(frames(s), 3951.0)) * 0.25
    return low(y, 7000) * line(s, (0, 0), (0.02, 1), (0.6, 0.9), (1, 0))


@cue("bomb-defused", level=-20, quality=1)
def bomb_defused(_):
    up = mix(*[(rung(BELL, f, 0.7, 0.45, i), 0.09 * i, 0.6) for i, f in enumerate([C5, G5, C6, G6])])
    return reverb(mix(
        (stereo(taken(KRPG + "metalClick.ogg")), 0, 0.6), (stereo(tone(slide(0.5, 900, 60, 0.6), "saw") * rise_fall(0.5, 0.003, 0.45)), 0, 0.14),
        (wide(up, 0.008), 0.12, 0.6)), 0.9, 0.18, 0.4)


@cue("bomb-blast", level=-10, quality=3)
def bomb_blast(_):
    burn = mix((placed(flames(2.6, 440, 900) * rise_fall(2.6, 0.01, 2.0), -0.5), 0, 0.8), (placed(flames(2.6, 444, 700) * rise_fall(2.6, 0.03, 2.2), 0.5), 0, 0.8))
    rubble = mix(*[(placed(taken(BF + f"rock_falling_0{n}.ogg", d), pan), at, g) for n, d, pan, at, g in
                   [(1, -4, -0.6, 0.5, 0.5), (3, -5, 0.5, 0.72, 0.5), (8, -3, -0.2, 1.05, 0.4), (7, -2, 0.7, 1.3, 0.35), (4, -3, -0.5, 1.6, 0.3)]])
    return reverb(mix(
        (stereo(drive(boom(450, 190, 24, 2.6, 2.0, "explosionCrunch_004", -1, 3.4), 2.0)), 0, 1.0),
        (stereo(drive(taken(KSCI + "explosionCrunch_002.ogg", -4), 2)), 0, 0.8), (stereo(taken(BANG + "bang_03.ogg", -4)), 0.012, 0.7),
        (wide(band(noise(0.5, 451), 700, 14000) * rise_fall(0.5, 0.0005, 0.28)), 0, 0.55),
        (burn, 0.02, 0.5), (rubble, 0, 0.35)), 2.6, 0.2, 0.55)


# The limit, the crystal, the portal.

@cue("limit-charge", level=-18, quality=1)
def limit_charge(_):
    s = 1.6
    rise = sum(tone(slide(s, f, f * 2, 1.2), "saw", p) for f, p in ((C3, 0), (C3 * 1.004, 0.4), (G3, 0.7)))
    return reverb(mix(
        (wide(swept(rise, slide(s, 260, 5200, 1.2), 1.1, "low") * line(s, (0, 0.05), (0.97, 1), (1, 0.6)) ** 1.7, 0.012), 0, 0.26),
        (voices([C4, G4, C5, D5], s, "a", 460, 3, 0.05) * line(s, (0, 0), (0.97, 1), (1, 0.5))[:, None] ** 2, 0, 0.5),
        (sparkle(s, 26, 461, [C6, D6, G6, C7, D7, G7], 0.3, [0.05, 0.3, 0.8, 1]), 0, 0.25),
        (stereo(whoosh(s, 150, 5200, 3600, 462, 0.96, 0.8, 2.6)), 0, 0.45),
        (stereo(tone(slide(s, 41, 82)) * line(s, (0, 0.1), (1, 1))), 0, 0.4)), 1.1, 0.15, 0.4)


@cue("limit-release", level=-11.5, quality=3)
def limit_release(_):
    chord = mix(*[(placed(rung(BELL, f, 1.7, fall, i), pan), 0.003 * i, g) for i, (f, fall, pan, g) in enumerate(
        [(C4, 1.7, 0, 0.7), (C5, 1.6, -0.4, 0.6), (G5, 1.4, 0.4, 0.5), (C6, 1.2, -0.6, 0.4), (D6, 1.0, 0.6, 0.3), (G6, 0.9, 0, 0.25)])])
    shout = voices([C3, G3, C4, G4, C5], 1.6, "a", 470, 4, 0.08) * rise_fall(1.6, 0.01, 1.5)[:, None]
    return reverb(mix(
        (stereo(drive(boom(471, 175, 29, 1.7, 1.2, "explosionCrunch_002", -2, 3), 1.7)), 0, 1.0),
        (chord, 0, 0.36), (shout, 0, 0.55),
        (wide(whoosh(1.3, 500, 9000, 700, 472, 0.06, 0.6, 1.2)), 0, 0.6),
        (stereo(taken(SWISH + "swish-7.wav", -5)), 0, 0.4),
        (sparkle(1.2, 26, 473, [C6, D6, G6, C7, D7], 0.4, [1, 0.6, 0.2]), 0.06, 0.18)), 2.0, 0.18, 0.4)


@cue("freeze", level=-19, quality=1)
def freeze(_):
    crack = mix(*[(placed(taken(BF + f"glass_hit_0{1 + i % 2}.ogg", 3 - i), (-1) ** i * 0.5), at, g) for i, (at, g) in enumerate([(0, 0.8), (0.07, 0.5), (0.13, 0.6), (0.2, 0.4)])])
    ting = mix((rung(GLASS, C6, 1.5, 1.4, 1), 0, 0.6), (rung(GLASS, G6, 1.4, 1.1, 2), 0.01, 0.45), (rung(GLASS, D7, 1.2, 0.9, 3), 0.02, 0.3))
    return reverb(mix(
        (crack, 0, 0.6), (stereo(crackle(0.5, 90, 480, 3000, 12000, [1, 0.6, 0.2])), 0, 0.4),
        (wide(high(noise(0.7, 481, 0.3), 4500) * rise_fall(0.7, 0.05, 0.5)), 0, 0.12), (wide(ting, 0.01), 0.16, 0.42),
        (stereo(tone(slide(0.6, C5, C4, 0.5)) * rise_fall(0.6, 0.01, 0.5)), 0, 0.18)), 2.0, 0.3, 0.25)


@cue("shatter", takes=2, level=-16, quality=2)
def shatter(k):
    ring = mix(*[(placed(rung(GLASS, f, 0.9, 0.7, i + 7 * k), pan), 0.012 * i, 0.4) for i, (f, pan) in enumerate([([G6, C7][k], -0.4), ([D7, G6][k], 0.4), (G7, 0)])])
    return reverb(mix(
        (placed(drive(taken(BF + f"glass_breaking_0{[4, 3][k]}.ogg", 1), 3.5), -0.35), 0, 0.9), (placed(drive(taken(BF + f"glass_breaking_0{[2, 5][k]}.ogg", -1), 3), 0.4), 0.003, 0.8),
        (stereo(drive(taken(BF + f"glass_falling_0{[3, 2][k]}.ogg", 3), 3)), 0.12, 0.6), (ring, 0, 0.34),
        (stereo(drive(thump(210, 80, 0.3, 0.2, click=0.7, seed=k), 2)), 0, 0.38)), 1.4, 0.16, 0.3)


@cue("portal", level=-17, quality=2)
def portal(_):
    s = 2.2
    t = clock(s)
    open_ = line(s, (0, 0.05), (0.42, 1), (0.6, 0.8), (1, 0)) ** 1.3
    swirl = [swept(noise(s, 490 + c, -0.7), np.exp(np.interp(t, [0, 0.9, s], [math.log(180), math.log(2600), math.log(300)]) + 0.4 * np.sin(2 * math.pi * 3.2 * t + c * math.pi)), 2.0) for c in range(2)]
    return reverb(mix(
        (np.stack(swirl, 1) * open_[:, None], 0, 0.7),
        (voices([C3, G3, C4, D4], s, "o", 492, 4, 0.08) * open_[:, None], 0, 0.6),
        (stereo(drive(tone(slide(s, 44, 66, 0.5)), 2) * open_), 0, 0.6),
        (sparkle(1.4, 22, 493, [C6, D6, G6, C7], 0.5, [0.1, 0.7, 1, 0.4]), 0.4, 0.2),
        (stereo(drive(thump(125, 38, 0.9, 0.7, click=0.3, seed=5), 2.2)), 0.9, 0.7), (stereo(rung(BELL, C5, 1.2, 1.1, 6)), 0.9, 0.2)), 1.8, 0.2, 0.5)


# The rally, and the hand on the controller.

@cue("rally-perfect", level=-18, quality=1)
def rally_perfect(_):
    return reverb(mix(
        (wide(mix((rung(BELL, C6, 0.8, 0.55, 1), 0, 0.5), (rung(BELL, G6, 0.9, 0.65, 2), 0.055, 0.6), (rung(GLASS, D7, 0.6, 0.35, 3), 0.055, 0.15)), 0.007), 0, 0.8),
        (stereo(taken(UI + "pluck_001.ogg", 3)), 0, 0.4), (sparkle(0.35, 26, 500, [C7, D7, G7], 0.25, [1, 0.5]), 0.06, 0.14),
        (stereo(thump(260, 130, 0.09, 0.07, click=0.4, seed=1)), 0, 0.5)), 0.9, 0.16, 0.35)


@cue("rally-good", level=-21, quality=0)
def rally_good(_):
    return mix((rung(BELL, C6, 0.5, 0.32, 4), 0, 0.6), (taken(UI + "pluck_002.ogg", 0), 0, 0.4), (thump(240, 130, 0.08, 0.06, seed=2), 0, 0.4))


@cue("rally-miss", level=-24, quality=0)
def rally_miss(_):
    return mix((thump(150, 84, 0.16, 0.12, click=0.5, seed=3), 0, 0.9), (taken(WM + "wood_hit_05.ogg", -6, 0.12), 0, 0.5), (low(noise(0.1, 510), 900) * rise_fall(0.1, 0.002, 0.07), 0, 0.12))


@cue("ui-move", level=-29, quality=0)
def ui_move(_):
    return mix((taken(UI + "tick_002.ogg"), 0, 0.6), (tone(np.full(frames(0.04), 1568.0)) * rise_fall(0.04, 0.001, 0.03), 0, 0.35))


@cue("ui-accept", level=-25, quality=0)
def ui_accept(_):
    return mix((taken(UI + "click_003.ogg"), 0, 0.35), (rung(BELL, G5, 0.3, 0.18, 1), 0, 0.5), (rung(BELL, C6, 0.45, 0.3, 2), 0.06, 0.6))


@cue("ui-back", level=-26, quality=0)
def ui_back(_):
    return mix((taken(UI + "click_004.ogg", -2), 0, 0.35), (rung(BELL, C6, 0.25, 0.15, 3), 0, 0.45), (rung(BELL, G5, 0.4, 0.26, 4), 0.06, 0.55))


for family in beasts.FAMILIES:
    CUES[f"step-{family}"] = (beasts.STEP[family], 3, beasts.STEP_LEVEL.get(family, -20), 0, 0.7, -46)
    CUES[f"slam-{family}"] = (beasts.SLAM[family], 2, -14, 1, 1.5, -46)
    CUES[f"roar-{family}"] = (beasts.ROAR[family], 1, -14, 0, 2.5, -46)


NARROW = ("step-", "swing-", "hit-light", "arrow-", "volley", "bomb-plant", "ui-", "rally-miss")


def narrowed(name, y):
    """A small sound comes from one place, which is where the fight puts it: one channel holds it."""
    return y.mean(axis=1) if name.startswith(NARROW) and y.ndim == 2 else y


def main():
    asked = argparse.ArgumentParser(description=__doc__)
    asked.add_argument("names", nargs="*")
    asked.add_argument("--out", default=str(HOME))
    asked.add_argument("--sources", help="where to list the recordings that were used")
    given = asked.parse_args()
    out = Path(given.out)
    out.mkdir(parents=True, exist_ok=True)
    total = 0
    for name, (make, takes, level, quality, most, tail) in CUES.items():
        if given.names and not any(name.startswith(n) for n in given.names):
            continue
        made = [finish(narrowed(name, make(*([k] if takes > 1 or make.__code__.co_argcount else []))), level, tail=tail, most=most) for k in range(takes)]
        path = out / f"{name}.ogg"
        write(str(path), made, quality)
        size = path.stat().st_size
        total += size
        print(f"{name:16s} {size / 1000:6.1f} kB  " + "  ".join(
            f"{len(t) / RATE:.2f}s {loudness(t):.1f} LUFS peak {20 * math.log10(np.abs(t).max()):.1f} phone {small(t):.1f}" for t in made), flush=True)
    print(f"{total / 1e6:.2f} MB")
    if given.sources:
        Path(given.sources).write_text("\n".join(sorted(USED)) + "\n")


if __name__ == "__main__":
    main()
