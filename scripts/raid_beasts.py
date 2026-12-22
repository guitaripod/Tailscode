"""How each family of boss steps, strikes and calls, for `scripts/raid-effects.py`."""

from raid_dsp import *

FAMILIES = ("stone", "slime", "straw", "ogre", "machine", "demon", "sorcerer", "serpent", "knight", "titan", "dragon", "porcelain", "duck")
STEP, SLAM, ROAR = {}, {}, {}
STEP_LEVEL = {"slime": -21, "straw": -23, "sorcerer": -24, "serpent": -22, "porcelain": -22, "duck": -22, "dragon": -17, "stone": -18, "titan": -18}

A = "100-CC0-SFX_0/files/"
WM = "100-CC0-wood-metal-SFX/files/"
CR = "80-CC0-creature-SFX_0/files/"
RPG = "80-CC0-RPG-SFX_0/files/"
KSCI = "sci-fi-sounds/files/Audio/"
V2 = "sfx_100_v2/files/sfx100v2_"
BF = "sfx_breaking_and_falling/files/bfh1_"
KRPG = "50-rpg-sound-effects/files/OGG/"
NPC = "rpg-sound-pack/files/RPG Sound Pack/NPC/"
MON = "monster-sound-pack-volume-1/files/Monster-Sounds-Volume-2/"
WET = "water-splash-slime-sfx/files/"
LOOP = "sfx_loops/files/"


def step(family):
    return lambda make: STEP.setdefault(family, make)


def slam(family):
    return lambda make: SLAM.setdefault(family, make)


def roar(family):
    return lambda make: ROAR.setdefault(family, make)


def ground(start, end, seconds, fall, seed=0, push=2.2):
    """A weight coming down: the drop itself, and the knock above it that a small speaker has to say
    it with."""
    return mix((drive(thump(start, end, seconds, fall, click=0.5, seed=seed), push), 0, 0.9),
               (drive(thump(start * 3.1, end * 4.4, min(seconds, 0.3), min(fall, 0.3) * 0.55, seed=seed), 2.0), 0, 0.5))


def blast(name, down, start, end, seed, fall=0.8):
    """What every heavy blow stands on: the ground giving way under a weight."""
    return mix((ground(start, end, 1.1, fall, seed, 2.8), 0, 1.0), (taken(KSCI + name + ".ogg", down), 0, 0.7))


def swell(seconds, rise, hold, *more):
    """A call's breath: up over `rise`, held to `hold`, gone at the end, all in seconds."""
    return line(seconds, (0, 0), (rise / seconds, 1), (hold / seconds, 0.85), (1, 0)) ** 1.2


def beast(name, down, longer, gain_=1.0, seed=0):
    """A real call made longer and lower. It leads and the made throat stands under it."""
    y = stretched(taken(name, down), longer, 0.09, seed)
    return 3 * gain_ * y / np.abs(y).max()


def scraps(seconds, rate, names, down, seed, density=None):
    """Bits of something falling."""
    held = [taken(n, down, 0.3) for n in names]
    return grains(seconds, rate, lambda r: placed(held[int(r.integers(len(held)))] * r.uniform(0.2, 1) ** 1.5, r.uniform(-0.8, 0.8)), seed, density)


def hiss(seconds, bottom, top, seed, shake=0):
    y = band(noise(seconds, seed, 0.2), bottom, top)
    if shake:
        y = y * (0.6 + 0.4 * np.sin(2 * math.pi * shake * clock(seconds)))
    return y / np.abs(y).max()


ROCKS = [BF + f"rock_falling_0{n}.ogg" for n in (4, 5, 6, 7, 8, 9)]


@step("stone")
def _(k):
    return mix((ground(105, 42, 0.45, 0.32, k), 0, 0.9), (taken(BF + f"rock_breaking_0{[1, 3, 1][k]}.ogg", [-8, -9, -6][k]), 0, 0.75),
               (taken(RPG + f"stones_0{k + 1}.ogg", -5), 0.03, 0.4))


@slam("stone")
def _(k):
    return reverb(mix((stereo(blast("explosionCrunch_003", -3, 120, 30, 600 + k)), 0, 1), (stereo(taken(BF + "rock_breaking_02.ogg", -7 + k, None, 0.25)), 0, 0.7),
                      (stereo(taken(BF + f"rock_breaking_0{[1, 3][k]}.ogg", -6)), 0, 0.7), (scraps(0.9, 17, ROCKS, -5, 602 + k, [1, 0.7, 0.4, 0.2]), 0.08, 0.5)), 1.1, 0.12, 0.6)


@roar("stone")
def _():
    s = 2.0
    call = growl(line(s, (0, 44), (0.25, 62), (0.7, 54), (1, 36)), "uoou", 610, 0.9, 0.35, 1.7, 21) * swell(s, 0.25, 1.4)
    grind = stretched(low(taken(BF + "rock_falling_03.ogg", -9), 2400), 2.2, 0.06, 1)
    return reverb(mix((wide(call, 0.012), 0, 1), (stereo(beast(RPG + "creature_roar_03.ogg", -7, 1.9)), 0.05, 0.5), (wide(grind / np.abs(grind).max(), 0.009), 0.1, 0.5),
                      (scraps(1.4, 9, ROCKS, -4, 611), 0.4, 0.25)), 1.7, 0.2, 0.6)


@step("slime")
def _(k):
    return mix((taken(V2 + f"footstep_wet_0{k + 1}.ogg", -7), 0, 0.7), (taken(WET + f"slime_{['09', '10', '15'][k]}.ogg", -5), 0, 0.8),
               (ground(120, 58, 0.22, 0.16, k), 0, 0.5), (taken(WET + "bubble_02.ogg", [0, 3, -3][k]), 0.16, 0.25))


@slam("slime")
def _(k):
    drops = scraps(0.8, 16, [WET + f"slime_{n}.ogg" for n in ("04", "07", "12", "13")], -2, 620 + k, [1, 0.6, 0.3])
    return reverb(mix((stereo(taken(WET + f"splash_{['04', '11'][k]}.ogg", -7)), 0, 0.8), (stereo(taken(WET + f"slime_0{[3, 6][k]}.ogg", -8)), 0, 0.8),
                      (stereo(ground(150, 44, 0.8, 0.55, 621 + k, 2.4)), 0, 0.9), (drops, 0.08, 0.4)), 0.8, 0.1, 0.6)


@roar("slime")
def _():
    s = 1.7
    t = clock(s)
    call = growl(line(s, (0, 66), (0.3, 118), (0.6, 82), (1, 58)) * (1 + 0.12 * np.sin(2 * math.pi * 6 * t)), "uauoau", 630, 0.45, 0.12, 1.5, 11) * swell(s, 0.15, 1.2)
    return reverb(mix((wide(call, 0.01), 0, 0.9), (stereo(beast(CR + "burble_01.ogg", -8, 1.2)), 0.05, 0.8), (placed(beast(CR + "burble_02.ogg", -10, 1.6), 0.5), 0.3, 0.5),
                      (placed(taken(WET + "loop_bubbles_02.ogg", -3, 1.5, 1.0), -0.4), 0.05, 0.4)), 1.0, 0.16, 0.6)


def rustle(seconds, seed, rate=70):
    y = grains(seconds, rate, lambda r: high(r.standard_normal(frames(r.uniform(0.004, 0.03))), 2200) * r.uniform(0.2, 1) ** 2 * 1.0, seed, [0.6, 1, 0.5, 0.2])
    return y / np.abs(y).max()


@step("straw")
def _(k):
    return mix((rustle(0.32, 640 + k), 0, 0.55), (taken(KRPG + f"creak{k + 1}.ogg", 2, 0.3), 0.02, 0.45), (taken(WM + f"wood_hit_0{[3, 6, 9][k]}.ogg", -3), 0, 0.8), (ground(140, 74, 0.16, 0.12, k), 0, 0.4))


@slam("straw")
def _(k):
    return reverb(mix((stereo(taken(BF + f"wood_breaking_0{[1, 3][k]}.ogg", -5)), 0, 0.85), (stereo(taken(WM + f"wood_breaking_0{[2, 1][k]}.ogg", -4)), 0.01, 0.6),
                      (stereo(ground(140, 46, 0.8, 0.5, 650 + k)), 0, 0.9), (wide(rustle(0.7, 652 + k, 110), 0.006), 0.02, 0.5),
                      (scraps(0.7, 9, [WM + f"wood_falling_0{n}.ogg" for n in (1, 2, 4)], -2, 654 + k), 0.12, 0.35)), 0.8, 0.1, 0.5)


@roar("straw")
def _():
    s = 1.9
    laugh = np.zeros(frames(s))
    at, pitch = 0.0, 205.0
    for i in range(8):
        long = 0.17 + 0.012 * i
        ha = growl(line(long, (0, pitch * 1.12), (1, pitch * 0.86)), "ae" if i % 2 else "aa", 660 + i, 0.75, 0.5, 1.12, 33) * bump(long, 0.2, 0.7)
        start = frames(at)
        laugh[start:start + len(ha)] += ha[: len(laugh) - start]
        at += long + 0.028
        pitch *= 0.93
    return reverb(mix((wide(laugh, 0.013), 0, 0.9), (stereo(beast(NPC + "shade/shade8.wav", -3, 1.5)), 0, 0.5), (wide(rustle(1.7, 670, 45), 0.006), 0, 0.2),
                      (stereo(taken(KRPG + "creak2.ogg", -5)), 0.2, 0.3)), 1.6, 0.24, 0.4)


@step("ogre")
def _(k):
    return mix((ground(98, 45, 0.4, 0.26, k), 0, 1), (taken(KRPG + f"footstep0{[4, 6, 9][k]}.ogg", -3), 0, 0.8), (taken(KRPG + f"cloth{k + 1}.ogg", -5), 0.04, 0.2),
               (taken(V2 + f"footstep_0{1 + k % 2}.ogg", -4), 0.01, 0.6))


@slam("ogre")
def _(k):
    return reverb(mix((stereo(blast("explosionCrunch_000", -4, 128, 34, 680 + k, 0.7)), 0, 0.9), (stereo(taken(WM + f"wood_slam_0{[1, 3][k]}.ogg", -6)), 0, 0.85),
                      (stereo(taken(BF + f"hit_{['08', '12'][k]}.ogg", -6)), 0, 0.7), (scraps(0.7, 12, ROCKS, -4, 682 + k, [1, 0.5, 0.2]), 0.07, 0.4)), 0.9, 0.1, 0.6)


@roar("ogre")
def _():
    s = 1.8
    one = growl(line(s, (0, 78), (0.2, 112), (0.7, 92), (1, 66)), "oaao", 690, 0.8, 0.3, 1.32, 27) * swell(s, 0.12, 1.3)
    two = growl(line(s, (0, 60), (0.3, 84), (0.75, 74), (1, 50)), "uoau", 691, 0.9, 0.35, 1.5, 22) * swell(s, 0.3, 1.45)
    return reverb(mix((placed(one, -0.65), 0, 0.85), (placed(two, 0.65), 0.05, 0.85), (placed(beast(NPC + "ogre/ogre3.wav", -5, 2.1), -0.5), 0.02, 0.6),
                      (placed(beast(NPC + "giant/giant2.wav", -5, 1.9), 0.5), 0.12, 0.6)), 1.4, 0.18, 0.5)


@step("machine")
def _(k):
    servo = low(tone(line(0.22, (0, 260 + 40 * k), (0.7, 520 + 60 * k), (1, 470)), "square"), 2600) * bump(0.22, 0.5, 0.8)
    return mix((taken(WM + "metal_slam_01.ogg", [-6, -8, -5][k]), 0.1, 0.8), (servo, 0, 0.13), (ground(112, 46, 0.35, 0.24, k), 0.1, 0.8),
               (taken(BF + f"metal_hit_0{[2, 4, 5][k]}.ogg", -5), 0.1, 0.5), (taken(V2 + "air_02.ogg", 4, 0.24), 0.2, 0.2))


@slam("machine")
def _(k):
    return reverb(mix((stereo(blast("explosionCrunch_003", -2, 118, 33, 700 + k)), 0, 0.9), (stereo(struck(plate([176, 158][k], 20, 702 + k, 1.0, 0.9), 1.1, k)), 0, 0.45),
                      (stereo(taken(BF + f"metal_falling_0{[1, 2][k]}.ogg", -6)), 0, 0.6), (stereo(taken(BF + "metal_hit_05.ogg", -7)), 0, 0.8), (stereo(taken(V2 + "air_02.ogg", -1)), 0.22, 0.2)), 1.0, 0.12, 0.45)


@roar("machine")
def _():
    s = 1.9
    pitch = line(s, (0, 0.86), (0.12, 1), (0.8, 1), (1, 0.7))
    horn = sum(tone(f * pitch, "saw", p) for f, p in ((98, 0), (98.8, 0.4), (138.6, 0.2), (147.4, 0.7), (196, 0.5)))
    horn = drive(swept(horn, line(s, (0, 500), (0.2, 2600), (0.7, 1700), (1, 300)), 0.9, "low") * swell(s, 0.09, 1.5), 1.6)
    ring = horn * (0.75 + 0.25 * np.sign(np.sin(2 * math.pi * 31 * clock(s))))
    return reverb(mix((wide(ring / np.abs(ring).max(), 0.011), 0, 0.9), (stereo(stretched(taken("sci-fi-sfx/files/loop_machine_02.ogg", -4, 1.7), 1.0)), 0.05, 0.4),
                      (stereo(taken(V2 + "air_01.ogg", -2, 0.7)), 1.2, 0.25), (stereo(zapped(0.5, 712)), 0, 0.2)), 1.3, 0.16, 0.4)


def zapped(seconds, seed):
    r = dice(seed)
    n = frames(seconds)
    f = 98 * (1 + 0.6 * np.interp(np.arange(n), np.linspace(0, n, 24), r.uniform(-1, 1, 24)))
    y = high(tone(f, "saw") * np.sign(np.sin(2 * math.pi * np.cumsum(f * 9.1) / RATE)), 1200)
    y = y * (np.interp(np.arange(n), np.linspace(0, n, int(seconds * 60) + 2), r.uniform(0, 1, int(seconds * 60) + 2)) > 0.4)
    return y / np.abs(y).max()


def embers(seconds, seed, rate=60):
    y = grains(seconds, rate, lambda r: band(r.standard_normal(frames(r.uniform(0.002, 0.008))), 1800, 8000) * r.uniform(0.2, 1) ** 2, seed, [1, 0.6, 0.3])
    return y / np.abs(y).max()


def fire(seconds, seed, body=700):
    y = swept(noise(seconds, seed, -1.1), body * (1 + 0.6 * np.interp(np.arange(frames(seconds)), np.linspace(0, frames(seconds), int(20 * seconds) + 2), dice(seed).uniform(-1, 1, int(20 * seconds) + 2))), 0.6, "low")
    return y / np.abs(y).max()


@step("demon")
def _(k):
    return mix((taken(WM + f"wood_hit_0{[2, 4, 8][k]}.ogg", -10), 0, 0.8), (ground(104, 44, 0.4, 0.28, k), 0, 0.9), (embers(0.3, 720 + k), 0.03, 0.22), (fire(0.35, 723 + k) * rise_fall(0.35, 0.01, 0.3), 0, 0.25))


@slam("demon")
def _(k):
    burn = fire(1.1, 730 + k, 900) * rise_fall(1.1, 0.01, 0.9)
    return reverb(mix((stereo(blast("explosionCrunch_002", -4, 122, 30, 732 + k)), 0, 0.8), (wide(burn, 0.012), 0, 1.1), (wide(embers(0.9, 734 + k, 45), 0.007), 0.05, 0.25),
                      (stereo(taken(RPG + f"spell_fire_0{[1, 3][k]}.ogg", -6)), 0, 1.0)), 1.2, 0.14, 0.6)


@roar("demon")
def _():
    s = 2.1
    call = growl(line(s, (0, 62), (0.22, 104), (0.6, 88), (1, 48)), "oaaeo", 740, 1.0, 0.4, 1.5, 30) * swell(s, 0.2, 1.5)
    under = growl(line(s, (0, 41), (0.3, 62), (0.7, 54), (1, 34)), "uoou", 741, 0.9, 0.2, 1.9, 24) * swell(s, 0.25, 1.6)
    return reverb(mix((wide(call, 0.013), 0, 0.9), (stereo(under), 0, 0.6), (placed(beast(NPC + "gutteral beast/mnstr5.wav", -9, 1.6), -0.4), 0.05, 0.6), (placed(beast(NPC + "gutteral beast/mnstr14.wav", -7, 1.9), 0.4), 0.12, 0.55),
                      (wide(fire(s, 742, 800) * swell(s, 0.4, 1.5), 0.01), 0, 0.35)), 2.0, 0.22, 0.6)


@step("sorcerer")
def _(k):
    s = 0.5
    robe = swept(noise(s, 750 + k, -0.4), line(s, (0, 500), (0.5, 1900 + 200 * k), (1, 600)), 1.0) * bump(s, 0.45, 1.5)
    hum = tone(line(s, (0, 98), (1, 92))) + 0.5 * tone(line(s, (0, 147), (1, 138)))
    return mix((robe / np.abs(robe).max(), 0, 0.6), (hum * bump(s, 0.4, 1.2), 0, 0.35), (taken(KRPG + f"cloth{k + 2}.ogg", -3), 0.1, 0.3))


@slam("sorcerer")
def _(k):
    s = 1.2
    return reverb(mix((stereo(ground([112, 100][k], 28, 1.2, 0.9, 760 + k, 3)), 0, 0.95), (voices([98, 103.8, 138.6, 207.7], s, "a", 762 + k, 4, 0.2, 2) * rise_fall(s, 0.008, 1.0)[:, None], 0, 0.7),
                      (wide(swept(noise(s, 764 + k, -0.3), slide(s, 4800, 150, 0.6), 1.4) * rise_fall(s, 0.002, 0.9), 0.01), 0, 0.5), (stereo(taken(KSCI + "forceField_002.ogg", -5, 1.0)), 0, 0.3)), 1.6, 0.18, 0.6)


@roar("sorcerer")
def _():
    s = 2.1
    bend = lambda f: f
    crowd = voices([98, 103.8, 146.8, 155.6, 220], s, "a", 770, 5, 0.25, 2.4) * swell(s, 0.35, 1.4)[:, None]
    whisper = growl(line(s, (0, 120), (0.3, 165), (1, 92)), "eaoeau", 771, 0.5, 1.6, 1.15, 9) * swell(s, 0.2, 1.5)
    return reverb(mix((crowd, 0, 0.8), (wide(whisper, 0.014), 0, 0.6), (placed(beast(NPC + "shade/shade7.wav", -4, 2.0), -0.5), 0.1, 0.55), (placed(beast(NPC + "shade/shade9.wav", -7, 1.3), 0.5), 0.25, 0.45),
                      (stereo(tone(line(s, (0, 55), (1, 41))) * swell(s, 0.3, 1.5)), 0, 0.35)), 2.4, 0.3, 0.55)


def scales(seconds, seed, rate=110):
    y = grains(seconds, rate, lambda r: band(r.standard_normal(frames(r.uniform(0.001, 0.005))), 2200, 7500) * r.uniform(0.3, 1), seed, [0.4, 1, 0.8, 0.3])
    return y / np.abs(y).max()


@step("serpent")
def _(k):
    s = 0.55
    slide_ = band(noise(s, 780 + k, -0.4), 900, 5000) * bump(s, [0.4, 0.55, 0.3][k], 1.2)
    return mix((slide_ / np.abs(slide_).max(), 0, 0.5), (scales(s, 783 + k), 0, 0.35), (ground(86, 48, 0.4, 0.3, k, 1.8), 0.08, 0.7), (taken(BF + f"rock_falling_0{[5, 6, 4][k]}.ogg", -3), 0.2, 0.15))


@slam("serpent")
def _(k):
    crack = high(noise(0.05, 790 + k), 1200) * rise_fall(0.05, 0.0005, 0.03)
    return reverb(mix((stereo(crack / np.abs(crack).max()), 0, 1.3), (stereo(blast("explosionCrunch_000", -2, 130, 36, 792 + k, 0.6)), 0, 0.95), (stereo(taken(BF + f"rock_breaking_0{[3, 1][k]}.ogg", -4)), 0.01, 0.6),
                      (wide(scales(0.7, 794 + k, 90), 0.006), 0.05, 0.3), (scraps(0.6, 11, ROCKS, -2, 796 + k), 0.1, 0.35)), 0.9, 0.12, 0.5)


@roar("serpent")
def _():
    s = 2.0
    breath = hiss(s, 3200, 11000, 800, 0) * swell(s, 0.18, 1.5)
    rattle = grains(s, 30, lambda r: taken(CR + "bug_01.ogg", -3) * r.uniform(0.6, 1), 801, [0.2, 1, 1, 0.8, 0.3])
    call = growl(line(s, (0, 58), (0.3, 86), (1, 44)), "eaeo", 802, 0.9, 0.7, 1.4, 34) * swell(s, 0.3, 1.4)
    return reverb(mix((wide(breath, 0.008), 0, 0.6), (stereo(rattle / np.abs(rattle).max()), 0.05, 0.3), (wide(call, 0.012), 0, 0.8), (placed(beast(CR + "scream_02.ogg", -12, 1.1), -0.3), 0.1, 0.55),
                      (placed(beast(MON + "monster-11.wav", -9, 1.9), 0.4), 0.05, 0.4)), 1.5, 0.18, 0.4)


@step("knight")
def _(k):
    return mix((taken("rpg-sound-pack/files/RPG Sound Pack/inventory/chainmail1.wav", [-3, -1, -4][k]), 0.02, 0.5), (taken(BF + f"metal_falling_0{[4, 3, 5][k]}.ogg", -5), 0.01, 0.5),
               (ground(118, 52, 0.3, 0.2, k), 0, 0.9), (taken(KRPG + f"footstep0{[1, 5, 7][k]}.ogg", -7), 0, 0.6), (struck(plate(360 + 30 * k, 10, 810 + k, 0.35), 0.35, k), 0.012, 0.16))


@slam("knight")
def _(k):
    return reverb(mix((stereo(taken(RPG + f"metal_0{[2, 1][k]}.ogg", -4)), 0, 0.3), (stereo(taken(BF + f"metal_hit_0{[3, 5][k]}.ogg", -6)), 0, 0.8), (stereo(struck(plate([262, 236][k], 18, 820 + k, 1.0, 0.88), 1.1, k)), 0, 0.5),
                      (stereo(blast("explosionCrunch_000", -1, 126, 38, 822 + k, 0.6)), 0, 0.9), (stereo(taken(BF + "rock_breaking_01.ogg", -5)), 0.01, 0.5)), 1.1, 0.14, 0.45)


@roar("knight")
def _():
    s = 2.0
    call = growl(line(s, (0, 74), (0.25, 98), (0.7, 84), (1, 58)), "uoou", 830, 0.55, 0.45, 1.25, 19) * swell(s, 0.3, 1.4)
    helmet = struck(plate(310, 14, 831, 0.22, 0.9), 0.25)
    inside = sg.fftconvolve(call, helmet)[: len(call)]
    inside = inside / np.abs(inside).max()
    return reverb(mix((wide(call, 0.012), 0, 0.6), (stereo(inside), 0, 0.6), (stereo(beast(NPC + "shade/shade13.wav", -5, 1.9)), 0.05, 0.6),
                      (stereo(taken("rpg-sound-pack/files/RPG Sound Pack/inventory/chainmail2.wav", -3)), 0.0, 0.25)), 2.4, 0.3, 0.45)


@step("titan")
def _(k):
    return mix((ground(100, 40, 0.45, 0.32, k), 0, 1), (taken(WM + "metal_slam_01.ogg", [-9, -7, -10][k]), 0, 0.6), (zapped(0.28, 840 + k) * rise_fall(0.28, 0.002, 0.25), 0.01, 0.25), (taken(BF + f"metal_hit_0{[5, 2, 4][k]}.ogg", -8), 0, 0.5))


@slam("titan")
def _(k):
    crack = high(noise(0.08, 850 + k, -0.2), 400) * rise_fall(0.08, 0.0004, 0.06)
    return reverb(mix((stereo(crack / np.abs(crack).max()), 0, 0.7), (stereo(blast("explosionCrunch_003", -2, 124, 29, 852 + k)), 0, 1), (stereo(taken(V2 + "thunder_01.ogg", 3, 1.0, 0.24)), 0.02, 0.6),
                      (stereo(taken(BF + "metal_hit_05.ogg", -8)), 0, 0.6), (wide(zapped(0.6, 854 + k) * rise_fall(0.6, 0.002, 0.5), 0.007), 0.02, 0.3)), 1.4, 0.15, 0.5)


@roar("titan")
def _():
    s = 1.9
    call = growl(line(s, (0, 96), (0.18, 148), (0.65, 136), (1, 82)), "aaao", 860, 0.7, 0.3, 1.22, 29) * swell(s, 0.1, 1.45)
    under = growl(line(s, (0, 52), (0.2, 74), (1, 44)), "ooau", 861, 0.8, 0.2, 1.7, 23) * swell(s, 0.15, 1.4)
    return reverb(mix((wide(call, 0.012), 0, 0.9), (stereo(under), 0, 0.45), (placed(beast(NPC + "giant/giant5.wav", -5, 2.2), 0.3), 0.02, 0.55), (placed(beast(NPC + "ogre/ogre4.wav", -4, 2.2), -0.3), 0.06, 0.5),
                      (wide(zapped(1.6, 862), 0.008) * swell(1.6, 0.2, 1.0)[:, None], 0.1, 0.2)), 1.7, 0.2, 0.5)


@step("dragon")
def _(k):
    claw = band(noise(0.2, 870 + k, -0.2), 1400, 6000) * bump(0.2, 0.3, 1.2)
    return mix((ground(92, 33, 0.65, 0.48, k, 2.6), 0, 1), (taken(KSCI + "lowFrequency_explosion_001.ogg", [1, -1, 2][k], None, 0.04), 0, 0.5), (taken(BF + f"rock_breaking_0{[1, 3, 1][k]}.ogg", [-5, -6, -4][k]), 0.01, 1.0), (claw / np.abs(claw).max(), 0.1, 0.14))


@slam("dragon")
def _(k):
    return reverb(mix((stereo(blast("explosionCrunch_004", 1, 116, 26, 880 + k, 1.0)), 0, 1), (stereo(taken(KSCI + "explosionCrunch_002.ogg", -5)), 0, 0.6), (stereo(taken(BF + f"rock_breaking_0{[1, 3][k]}.ogg", -8)), 0, 0.8),
                      (scraps(1.1, 15, ROCKS, -6, 882 + k, [1, 0.8, 0.5, 0.2]), 0.08, 0.5)), 1.5, 0.15, 0.6)


@roar("dragon")
def _():
    s = 2.4
    call = growl(line(s, (0, 58), (0.2, 108), (0.5, 96), (0.8, 74), (1, 40)), "oaaeao", 890, 1.0, 0.45, 1.6, 32) * swell(s, 0.22, 1.7)
    under = growl(line(s, (0, 34), (0.3, 52), (0.7, 45), (1, 30)), "uoou", 891, 0.9, 0.2, 2.1, 25) * swell(s, 0.3, 1.8)
    return reverb(mix((wide(call, 0.014), 0, 0.85), (stereo(under), 0, 0.6), (placed(beast(CR + "scream_01.ogg", -13, 1.2), 0.2), 0.08, 0.6), (placed(beast(NPC + "gutteral beast/mnstr9.wav", -10, 1.8), -0.5), 0.02, 0.6),
                      (placed(beast(RPG + "creature_roar_02.ogg", -3, 2.6), 0.5), 0.05, 0.5), (wide(band(noise(s, 892, -0.4), 700, 6000) * swell(s, 0.5, 1.7), 0.009), 0, 0.1)), 2.4, 0.24, 0.55)


@step("porcelain")
def _(k):
    return mix((taken(A + f"dishes_0{[4, 2, 1][k]}.ogg", [-3, -1, -4][k], 0.3), 0, 0.7), (struck(plate([1480, 1320, 1660][k], 7, 900 + k, 0.3, 0.8), 0.3, k), 0, 0.35), (ground(170, 84, 0.18, 0.13, k), 0, 0.7), (taken(KRPG + f"cloth{k + 1}.ogg", -2), 0.05, 0.2))


@slam("porcelain")
def _(k):
    ring = struck(plate([830, 760][k], 12, 910 + k, 0.9, 0.85), 1.0, k)
    return reverb(mix((stereo(taken(BF + f"glass_breaking_0{[4, 3][k]}.ogg", -7)), 0, 0.8), (stereo(taken(A + f"dishes_0{[1, 3][k]}.ogg", -5)), 0, 0.7), (wide(ring, 0.008), 0, 0.35), (stereo(ground(150, 44, 0.8, 0.55, 912 + k)), 0, 0.95),
                      (stereo(taken(BF + "glass_falling_03.ogg", -3)), 0.14, 0.35)), 1.2, 0.15, 0.4)


@roar("porcelain")
def _():
    s = 2.0
    bend = 1 + 0.012 * np.sin(2 * math.pi * 5.2 * clock(s))
    crowd = voices([392, 415.3, 587.3, 622.3], s, "u", 920, 4, 0.1, 2.6) * swell(s, 0.35, 1.3)[:, None]
    ring = sum(tone(np.full(frames(s), f) * bend) * g for f, g in ((831, 1), (1174, 0.7), (1760, 0.5), (2489, 0.3)))
    return reverb(mix((crowd, 0, 0.9), (wide(ring * swell(s, 0.5, 1.2), 0.012), 0, 0.09), (stereo(beast(NPC + "shade/shade6.wav", 1, 2.2)), 0.05, 0.6), (stereo(beast(CR + "scream_02.ogg", -7, 1.4)), 0.12, 0.35),
                      (stereo(taken(A + "dishes_03.ogg", -3)), 0, 0.3)), 2.4, 0.3, 0.3)


def quack(seconds, pitch, seed, size=1.25):
    y = growl(line(seconds, (0, pitch * 0.9), (0.2, pitch * 1.12), (1, pitch * 0.74)), "qqa", seed, 0.55, 0.12, size, 48) * line(seconds, (0, 0), (0.06, 1), (0.7, 0.8), (1, 0))
    return y


def squeak(seconds, start, top, end, seed):
    t = clock(seconds)
    f = np.exp(line(seconds, (0, math.log(start)), (0.35, math.log(top)), (1, math.log(end)))) * (1 + 0.02 * np.sin(2 * math.pi * 38 * t))
    y = tone(f) + 0.5 * tone(2 * f) + 0.25 * tone(3 * f) + 0.12 * dice(seed).standard_normal(len(t))
    return y / np.abs(y).max() * bump(seconds, 0.4, 0.6)


@step("duck")
def _(k):
    return mix((taken(V2 + f"footstep_wet_0{k + 1}.ogg", -3), 0, 0.8), (ground(150, 70, 0.2, 0.14, k), 0, 0.7), (squeak(0.13, 620 + 60 * k, 1150 + 90 * k, 700, 930 + k), 0.05, 0.3))


@slam("duck")
def _(k):
    return reverb(mix((stereo(squeak([0.42, 0.36][k], 480, [1350, 1180][k], 380, 940 + k)), 0, 0.42), (stereo(taken(WET + f"splash_{['02', '12'][k]}.ogg", -5)), 0, 0.7), (stereo(ground(155, 45, 0.8, 0.5, 942 + k)), 0, 1),
                      (stereo(taken(A + f"spring_0{[5, 7][k]}.ogg", -3)), 0.05, 0.4), (stereo(taken(KSCI + "explosionCrunch_000.ogg", -1)), 0, 0.5)), 0.8, 0.1, 0.5)


@roar("duck")
def _():
    layers = []
    for at, long, pitch, seed in ((0, 0.42, 196, 950), (0.5, 0.36, 208, 951), (0.92, 0.8, 185, 952)):
        layers += [(wide(quack(long, pitch, seed), 0.011), at, 0.9), (stereo(quack(long, pitch / 2, seed + 10, 1.9)), at, 0.5)]
    return reverb(mix(*layers, *[(stereo(squeak(long, 640 * k, 1500 * k, 560 * k, 960 + int(100 * at))), at, g) for at, long, k, g in ((0.02, 0.3, 1, 0.5), (0.52, 0.24, 1.12, 0.5), (0.95, 0.42, 0.9, 0.6), (1.42, 0.3, 1.06, 0.35))]), 1.9, 0.26, 0.45)
