"""The services: stone, wood and brass."""
import math

import numpy as np

from clay import *
from dress import chalk, dress, lit
from pencil import *


@dress("ollama")
def kettle(o):
    c = brass("#ffb596", lo="#c25a3a", hi="#ffe2d2", rough=0.17)
    grip = wood("#8a4a3a", lo="#4a1f1a")
    ring = box(2, 17.6, 20, 0.9)
    return [
        Vol(o.handle, steel("#e6ddea"), z=-0.6, puff=0.9, tier=0),
        Vol(arc(12, 9.8, 6.8, 232, 308, 2.1), grip, z=-0.4, puff=0.9, tier=0),
        Vol(o.spout, c, z=-0.2, puff=0.9, tier=0),
        Vol(line([(0.9, 9.9), (3.9, 8.7)], 1.0), c, z=0.3, puff=1, tier=0),
        Vol(o.pot, c, z=0, puff=0.78, thick=0.4, bevel=1.2, tier=0, carve=(groove(ring, -0.25, 0.5),)),
        Vol(oval(12, 8.9, 4.4, 1.7), c, z=0.3, puff=0.8, thick=0.3, bevel=0.6, tier=1, run=1),
        Vol(oval(12, 6.8, 1.25), grip, z=0.6, puff=1, tier=1, run=1),
        Vol(sym(oval(18.6, 10.8, 0.5)), steel(), z=0.6, puff=1, tier=0),
    ], dict(iris="#ff7a4a")


@dress("groq")
def volcano(o):
    rock = stone("#6b5a86", lo="#2c2140", hi="#a593c4", grain=(("rock", 0.22), ("crackle", 1.5, 0.12)))
    lava = lamp("#ff5a1a", 0.8, hi="#ffd06a", lo="#e0240e", mottle=0.9, cell=0.8)
    flows = line([(9.6, 10.4), (8.6, 14.6)], 1.15) + line([(14.5, 10.4), (15.7, 15.4)], 1.15) + line([(12, 10.6), (12.3, 12.6)], 0.9) + poly([(8.4, 9.2, 0.5), (10, 10.4, 0.6), (12, 9.6, 0.6), (14, 10.4, 0.6), (15.6, 9.2, 0.5), (15.4, 11.2, 0.5), (8.6, 11.2, 0.5)])
    cracks = line([(5, 21), (6.4, 18.8), (5.8, 17)], 0.22) + line([(18.6, 21.6), (17.6, 19.4), (18.8, 17.6)], 0.22) + line([(11, 22), (12, 20.6), (11.8, 19.6)], 0.2)
    puffs = cloud("#f3dfe6", lo="#b98aa6")
    vols = [
        Vol(o.cone, rock, z=0, puff=0.55, thick=0.6, bevel=1.4, tier=0, paint=[paint(rim(flows, 0.5), "#3a1420", 0.4, 0.9), paint(cracks, "#ff7a30", 0.06, 1, glow=1.6), paint(sym(poly([(15, 23), (19, 20.6), (24, 23)], 0.6)), "#4f8a5a", 0.5, 0.8)]),
        Vol(flows, lava, puff=0.6, sink=0.12, tier=0),
    ]
    for n, s in enumerate(o.smoke):
        vols.append(Vol(s, puffs, z=0, puff=1, tier=0, run=n + 1))
    return vols, dict(iris="#ff5a2a", mood=chalk("#ffc9a0"))


@dress("openRouter")
def lighthouse(o):
    wall = brick("#fff6f2", (1.7, 0.95), lo="#c9a8b4", hi="#ffffff", grain=(("bricks", (1.7, 0.95), 0.05),), rough=0.5)
    red = enamel("#ff5148", lo="#a8122a", hi="#ffb4a4")
    bands = poly([(5, 17.6), (19, 16), (19, 18.2), (5, 19.8)]) + poly([(5, 21.6), (19, 20), (19, 24), (5, 24)]) + poly([(5, 9), (19, 9), (19, 10.8), (5, 11.4)])
    ray = Mat("ray", "#ffe0a0", lo="#ffc070", hi="#fff4d0", rough=1.0, emit=1.0, mottle=0.0, clear=0.95, fade=(12, 6.6, 12.8))
    beam = poly([(17, 5.4, 0.3), (23, 3.2, 0.5), (23, 9.4, 0.5), (17, 7.6, 0.3)])
    return [
        Vol(beam, ray, z=-0.8, puff=0.6, tier=-1, run=8), Vol(beam.flip(), ray, z=-0.8, puff=0.6, tier=-1, run=7),
        Vol(o.tower, wall, z=0, puff=0.8, thick=0.3, tier=0, paint=[paint(bands, "#ff4a44", 0.05, 0.95)]),
        Vol(poly([(10.6, 24), (10.6, 20.8, 1.3), (12, 19.6, 1), (13.4, 20.8, 1.3), (13.4, 24)]) & o.tower, wood("#8a3f4a"), puff=0.3, thick=0.2, sink=0.05, tier=0),
        Vol(box(7.4, 8.6, 9.2, 1.3, 0.5), red, z=1.0, puff=0.4, thick=0.8, bevel=0.5, tier=0),
        Vol(box(8.8, 4.2, 6.4, 4.8, 0.6), lamp("#fff0c4", 1.1, lo="#ffb87a", hi="#ffffff"), z=0.4, puff=0.6, tier=0, run=5),
        Vol(sum([box(x, 4.2, 0.45, 4.8) for x in (8.8, 11.77, 14.75)], Shape()), red, z=1.4, puff=0.5, thick=0.3, bevel=0.2, tier=0, run=5),
        Vol(o.roof, red, z=0.8, puff=1.0, tier=0, run=5),
    ], dict(iris="#ff5d55", big=1.35)


@dress("cerebras")
def castle(o):
    s = brick("#dcdcf6", (2.1, 1.15), lo="#7f7fae", hi="#ffffff")
    win = Mat("window", "#ffd8a0", emit=0.7, mottle=0)
    door = wood("#9a5a5f", lo="#4a1f30", grain=(("timber", 90, 0.10),))
    flag = poly([(12, 0.2), (15.2, 1), (12, 1.9)], 0.15)
    return [
        Vol(o.side, s, z=-0.6, puff=0.5, thick=0.8, bevel=0.35, tier=-1),
        Vol(sym(poly([(18.4, 14.8), (20.8, 11.2), (23.2, 14.8)], 0.4)), scales("#a86cff", 0.9, lo="#5a1fb0"), z=0.3, puff=0.8, tier=-1, run=None),
        Vol(sym(box(20.25, 17.4, 1.1, 2.2, 0.5)), win, puff=0.3, sink=0.1, tier=-1),
        Vol(o.wall, s, z=0, puff=0.35, thick=1.0, bevel=0.35, tier=0),
        Vol(o.keep, s, z=0.8, puff=0.3, thick=1.1, bevel=0.35, tier=1),
        Vol(sym(box(14.2, 5.9, 1.0, 1.7, 0.45)), win, puff=0.3, sink=0.1, tier=1),
        Vol(o.gate & box(0, 0, 24, 22.6), door, z=0.7, puff=0.3, thick=0.2, bevel=0.2, tier=0, run=1),
        Vol(oval(13.6, 20.6, 0.3), brass(), puff=1, sink=0, tier=0, run=1),
    ], dict(iris="#7a6cff", big=1.3)


@dress("together")
def igloo(o):
    lines = line([(3, 7.4), (21, 7.4)], 0.42) + line([(0, 11.8), (24, 11.8)], 0.42) + line([(0, 16.4), (24, 16.4)], 0.42) + sum([line([(x, a), (x, b)], 0.42) for x, a, b in ((12, 2, 7.4), (7.4, 7.4, 11.8), (16.6, 7.4, 11.8), (4.6, 11.8, 16.4), (12, 11.8, 14), (19.4, 11.8, 16.4), (3, 16.4, 22), (21, 16.4, 22))], Shape())
    s = snow("#e6faff", lo="#7fc4e6")
    return [
        Vol(o.dome, s, z=0, puff=0.7, thick=0.5, bevel=1.0, tier=0, carve=(groove(lines, 0.5, 0.5),), run=0),
        Vol(o.porch, s, z=2.2, puff=0.45, thick=1.0, bevel=0.8, tier=1, run=0, carve=(groove(line([(12, 13), (12, 16)], 0.36) + line([(7, 17.4), (9.8, 18.4)], 0.36) + line([(17, 17.4), (14.2, 18.4)], 0.36), 0.4, 0.4),)),
        Vol(o.door & box(0, 0, 24, 21.6), Mat("warm", "#ffb070", lo="#ff6a3a", hi="#ffe6b0", emit=0.6, rough=0.8, mottle=0.4), z=3.9, puff=0.2, tier=1, run=0),
        Vol(blob([(0.6, 21.8), (5, 20.2), (12, 21.2), (19, 20.2), (23.4, 21.8), (19, 22.8), (5, 22.8)]) & box(0, 0, 24, 22.4), snow(), z=3.4, puff=0.8, tier=1, run=0),
    ], dict(iris="#3fb8e6", big=1.3)


@dress("deepInfra")
def submarine(o):
    e = enamel("#ff6a35", lo="#b52a12", hi="#ffc49a")
    b = brass("#ffd4a8", lo="#a8623a")
    seams = line([(4.6, 10), (4.6, 20)], 0.24) + line([(16.8, 9), (16.8, 20)], 0.24)
    rivets = sum([oval(x, y, 0.24) for y in (11.8, 17.6) for x in (5.8, 7.8, 9.8, 11.8, 13.8, 15.8)], Shape())
    rings = oval(7.8, 14.6, 2.5) + oval(13.4, 14.6, 2.5)
    return [
        Vol(o.screw, b, z=-0.2, puff=0.9, tier=0),
        Vol(o.scope, steel("#e6e0f0"), z=0, puff=1, tier=0),
        Vol(oval(15.6, 2.4, 0.9, 1.05), Mat("lens", "#2fd8ff", emit=0.5, coat=1, rough=0.1), z=0.4, puff=1, tier=0),
        Vol(o.tower, e, z=-0.1, puff=0.6, thick=0.4, tier=0),
        Vol(box(8.8, 5.2, 6, 1.1, 0.5), b, z=0.6, puff=0.6, thick=0.4, bevel=0.4, tier=0),
        Vol(o.hull, e, z=0, puff=0.95, tier=0, carve=(groove(seams, 0.25, 0.25),), paint=[paint(box(0, 16.2, 24, 1.0), "#fff4ea", 0.06), paint(box(0, 17.2, 24, 6), "#8a1f2a", 0.06, 0.85)]),
        Vol(rivets, b, puff=1.2, sink=0.05, tier=0),
        Vol(rings, b, puff=0.3, thick=0.6, bevel=0.6, sink=0.2, tier=0),
        Vol(oval(7.8, 14.6, 1.9) + oval(13.4, 14.6, 1.9), Mat("port", "#e6fbff", lo="#8fd8f0", rough=0.08, coat=1, mottle=0.1), puff=0.4, sink=0.02, tier=0),
    ], dict(iris="#ff7a3a", big=1.0, sunk=0.6, hang=-0.5)


@dress("huggingFace")
def mailbox(o):
    e = enamel("#ff4a3a", lo="#a81222", hi="#ffb0a0")
    letter = Mat("paper", "#fffaf4", lo="#d9ccd8", rough=0.8, mottle=0.05)
    return [
        Vol(o.post, wood("#a8685a", lo="#54262a", grain=(("timber", 90, 0.10),)), z=-0.8, puff=0.4, thick=0.9, bevel=0.5, tier=-1),
        Vol(o.case, e, z=0, puff=0.45, thick=0.9, bevel=0.9, tier=0, carve=(groove(rim(o.case, -0.0) - o.case.moved(0.9, 0, 0, 0.9, 1.2, 1.1), 0.18, 0.25),)),
        Vol(box(6.9, 11.4, 10.2, 2.7, 1.1), steel("#f0e0e6"), puff=0.2, thick=0.35, bevel=0.35, sink=0.1, tier=0),
        Vol(o.slot, wet("#2a0a14", grain=()), puff=0.2, sink=0.05, tier=0),
        Vol(poly([(8.6, 12.9), (15.4, 12.9), (15, 16.6), (9, 16.6)], 0.25), letter, puff=0.05, thick=0.2, bevel=0.15, sink=0.0, tier=0, paint=[paint(line([(9, 13.2), (12, 15.4), (15, 13.2)], 0.24), "#c9a8b8", 0.05), paint(oval(12, 15.4, 0.6), "#ff4a3a", 0.05)]),
        Vol(o.flag, enamel("#ffe6d8", lo="#e0907a"), z=0.9, puff=0.2, thick=0.5, bevel=0.3, tier=1),
        Vol(oval(22.5, 11.8, 0.75), steel(), z=1.3, puff=1, tier=1, run=2),
    ], dict(iris="#ff5a4a", big=1.35)


@dress("github")
def chest(o):
    w = wood("#a8624a", lo="#4a1c1c", hi="#e8a888", grain=(("timber", 0, 0.10),))
    s = steel("#c9cfe6", lo="#5a6490")
    b = brass("#ffd0a0", lo="#a8602f")
    planks = line([(2, 5.4), (22, 5.4)], 0.26) + line([(2, 8), (22, 8)], 0.26)
    planks2 = line([(2, 17.6), (22, 17.6)], 0.26) + line([(2, 20.2), (22, 20.2)], 0.26)
    strap = lambda y, h: sym(box(16.7, y, 1.7, h, 0.2) + box(20.6, y, 1.2, h, 0.2))
    rivets = lambda ys: sym(sum([oval(17.55, y, 0.34) for y in ys], Shape()))
    gems = oval(9.8, 13.8, 0.9) + oval(14.6, 13.9, 0.8)
    return [
        Vol(rim(o.dark, 0.5), Mat("deep", "#2a0f2c", lo="#12051a", hi="#5a2a5a", rough=0.7, mottle=0.3), z=0, puff=0.15, thick=0.2, tier=0),
        Vol(blob([(5, 14.8), (8, 13), (12, 12.6), (16, 13), (19, 14.8), (12, 15.6)]), brass("#ffc890", lo="#b8662f", grain=(("bumps", 0.9, 0.35),)), z=0.3, puff=0.7, tier=0),
        Vol(o.base, w, z=0.6, puff=0.25, thick=1.2, bevel=0.6, tier=0, carve=(groove(planks2, 0.35, 0.3),)),
        Vol(strap(14.8, 8), s, puff=0.1, thick=0.35, bevel=0.25, sink=0.08, tier=0),
        Vol(rivets((16.4, 21.2)), b, puff=1.2, sink=0.05, tier=0),
        Vol(o.lid, w, z=0.8, puff=0.55, thick=0.9, bevel=0.7, tier=1, run=0, carve=(groove(planks, 0.35, 0.3),)),
        Vol(strap(2.2, 7.8), s, puff=0.1, thick=0.35, bevel=0.25, sink=0.08, tier=1, run=0),
        Vol(rivets((4.4, 8.6)), b, puff=1.2, sink=0.05, tier=1, run=0),
        Vol(o.lock, b, z=2.0, puff=0.4, thick=0.6, bevel=0.4, tier=1, run=None, carve=(groove(oval(12, 15.2, 0.6) + poly([(11.7, 15.4), (12.3, 15.4), (12.6, 17), (11.4, 17)]), 0.6, 0.2),)),
    ], lit("#ffd8f0", big=1.25)


@dress("cloudflare")
def balloon(o):
    c = cloth("#ff6cf2", lo="#a81fa8", hi="#ffd0fb", grain=(("weave", 0.24, 0.02),), sheen=0.9, coat=0.2, rough=0.45)
    mid = blob([(12, 0), (13.6, 1.4), (15.2, 8), (13.4, 17.4), (10.6, 17.4), (8.8, 8), (10.4, 1.4)])
    outer = sym(blob([(16.4, 2), (18.6, 4.4), (19, 8.6), (16.6, 15), (15.6, 15.8), (17.4, 9), (16.4, 4.4)]))
    rows = [groove(sym(line([(12.9, 1.4), (15.3, 7.6), (13.4, 16.6)], 0.28, soft=True) + line([(14.6, 1.8), (18.4, 7.6), (14.8, 16)], 0.28, soft=True)), 0.35, 0.4)]
    return [
        Vol(o.ropes, straw("#ffe6d8", lo="#b87a6a"), z=0, puff=1, tier=-1, run=None),
        Vol(o.bag, c, z=0, puff=0.95, tier=0, carve=rows, paint=[paint(mid, "#fff0fb", 0.06), paint(outer, "#7a3fe6", 0.06, 0.95), paint(box(0, 11.2, 24, 1.3), "#ffcf9a", 0.06, 0.95)]),
        Vol(box(9.2, 19.2, 5.6, 4.0, 1.0), straw("#c98468", lo="#6a2f2a", grain=(("plait", 0.7, 0.16),)), z=0.2, puff=0.6, thick=0.4, tier=0, run=None),
        Vol(box(8.9, 18.7, 6.2, 1.1, 0.5), leather("#8a3a4a"), z=0.9, puff=0.7, thick=0.3, bevel=0.4, tier=0, run=None),
    ], dict(iris="#e03fe0", big=1.35)


@dress("vercel")
def alarm(o):
    e = enamel("#52e8a8", lo="#128a68", hi="#d8fff0")
    chrome = steel("#eafff6", lo="#7fa89c")
    dial = Mat("dial", "#fffffa", lo="#d0e6e0", rough=0.3, coat=0.8, mottle=0.04)
    ticks = sum([line([(12 + 5.6 * math.sin(a), 13.4 - 5.6 * math.cos(a)), (12 + 6.3 * math.sin(a), 13.4 - 6.3 * math.cos(a))], 0.45) for a in np.radians(np.arange(0, 360, 30))], Shape())
    bell = oval(18.2, 5, 3.9) - oval(12, 13.4, 9.0)
    return [
        Vol(o.feet, e, z=-0.6, puff=1, tier=-1, run=5), Vol(o.feet.flip(), e, z=-0.6, puff=1, tier=-1, run=4),
        Vol(bell, chrome, z=-0.2, puff=0.95, tier=-1, run=3), Vol(bell.flip(), chrome, z=-0.2, puff=0.95, tier=-1, run=2),
        Vol(o.knob, chrome, z=0, puff=0.7, thick=0.3, bevel=0.5, tier=-1, run=6),
        Vol(o.case, e, z=0, puff=0.3, thick=1.2, bevel=1.2, tier=0),
        Vol(oval(12, 13.4, 7.1), dial, puff=0.12, thick=0.1, sink=0.25, drape=0.3, tier=0, paint=[paint(ticks, "#2a4a5a", 0.05), paint(sym(oval(17, 15.4, 1, 0.7)), "#ff9f9a", 0.5, 0.7)]),
        Vol(o.hands, enamel("#ff5a6a", lo="#b01f3f"), puff=0.9, sink=0.0, tier=0),
        Vol(oval(12, 17.6, 0.7), chrome, puff=1.2, sink=0.0, tier=0),
    ], dict(iris="#18a878", big=1.2)


@dress("bedrock")
def well(o):
    tiles = scales("#8fe6b0", 1.7, lo="#2f8a68", hi="#e6fff0", coat=0.25, rough=0.5)
    st = brick("#dcefe0", (2.6, 1.7), lo="#7fa08f", hi="#ffffff", grain=(("bricks", (2.6, 1.7), 0.3), ("rock", 0.08)))
    w = wood("#b8705c", lo="#5a2a2a", grain=(("timber", 90, 0.10),))
    hoops = steel("#d8e0e6")
    return [
        Vol(o.posts, w, z=-0.6, puff=0.6, thick=0.4, bevel=0.4, tier=-1),
        Vol(line([(4.6, 9.4), (19.4, 9.4)], 1.0), w, z=-0.4, puff=1, tier=-1),
        Vol(line([(12, 8), (12, 10.4)], 0.6), straw("#fff0e0"), z=0.2, puff=1, tier=-1, run=None),
        Vol(o.roof, tiles, z=0.4, puff=0.5, thick=0.7, bevel=0.6, tier=0),
        Vol(box(3, 16, 18, 6.8, 1), st, z=0.4, puff=0.5, thick=0.9, bevel=0.7, tier=0, run=None),
        Vol(box(2.4, 15.4, 19.2, 1.8, 0.7), stone("#e6f6ea", lo="#8fb0a0"), z=1.4, puff=0.6, thick=0.6, bevel=0.5, tier=0),
        Vol(o.bucket, w, z=2.0, puff=0.75, thick=0.2, tier=1, run=8, carve=(groove(sum([line([(x, 9), (x + (x - 12) * -0.08, 16)], 0.24) for x in (9.6, 12, 14.4)], Shape()), 0.25, 0.25),)),
        Vol(box(7.7, 9.9, 8.6, 0.85, 0.3) + box(8.6, 13.8, 6.8, 0.8, 0.3), hoops, puff=0.3, thick=0.3, bevel=0.3, sink=0.08, tier=1, run=8),
    ], dict(iris="#3fae7a", big=1.4)


@dress("vertexAI")
def saucer(o):
    st = steel("#d5e6d8", lo="#5f8a78")
    dome = glass("#a8ff8a", lo="#2f9a4a", hi="#f0ffe0", clear=1.0, rough=0.08, sss=0.3, emit=0.12)
    ray = Mat("ray", "#b0ff8a", lo="#5ef23a", hi="#eaffd8", rough=1, emit=1.0, clear=0.95, mottle=0.0, fade=(12, 13, 12.6))
    bulbs = [oval(x, y, 0.95) for x, y in ((3.6, 13.6), (7.6, 14.9), (12, 15.3), (16.4, 14.9), (20.4, 13.6))]
    left, right = o.ray & box(0, 0, 11.8, 26), o.ray & box(12.2, 0, 12, 26)
    return [
        Vol(left, ray, z=-0.6, puff=0.5, tier=-1, run=4), Vol(right, ray, z=-0.6, puff=0.5, tier=-1, run=3),
        Vol(o.dome, dome, z=0, puff=0.95, tier=0, run=None),
        Vol(o.disc, st, z=0.8, puff=0.75, thick=0.4, tier=0, run=0, carve=(groove(line([(2, 12.2), (7, 14), (12, 14.4), (17, 14), (22, 12.2)], 0.3, soft=True), 0.3, 0.3),)),
        Vol(line([(5.6, 11), (12, 12), (18.4, 11)], 0.9, soft=True), enamel("#5fd84a", lo="#1f7f3a"), z=2.2, puff=0.9, tier=0, run=0),
        Vol(sum(bulbs, Shape()), lamp("#d8ff8a", 0.7, lo="#7ef25a"), puff=1.1, sink=0.15, tier=0, run=0),
    ], dict(iris="#3fd05a", big=1.5)


@dress("novita")
def lantern(o):
    e = enamel("#ff4a3c", lo="#a01024", hi="#ffb4a0")
    b = brass("#ffcf9a", lo="#a8602f")
    paper = Mat("glow", "#ffb48a", lo="#ff5a3a", hi="#fff0c8", rough=0.6, emit=0.5, sss=0.4, mottle=0.25, cell=5, grain=(("fibre", 0.02),))
    ribs = sum([arc(12, y - 9, 12, 45, 135, 0.3) for y in (7.4, 9.6, 11.8, 14, 16.2)], Shape())
    return [
        Vol(o.ring, b, z=-0.4, puff=1, tier=0),
        Vol(o.glass, paper, z=0, puff=0.95, tier=0, carve=(groove(ribs, 0.3, 0.45),), paint=[paint(oval(12, 13.6, 4, 4.4), "#fff0c8", 1.8, 0.8, glow=0.7)]),
        Vol(o.cap, e, z=0.6, puff=0.8, thick=0.3, tier=0),
        Vol(box(6.2, 6.5, 11.6, 1.1, 0.5), b, z=1.6, puff=0.6, thick=0.4, bevel=0.4, tier=0, run=None),
        Vol(o.base, e, z=0.6, puff=0.6, thick=0.5, tier=0),
        Vol(box(6.2, 18.8, 11.6, 1.0, 0.5), b, z=1.6, puff=0.6, thick=0.4, bevel=0.4, tier=0, run=None),
        Vol(o.bars & o.glass, b, puff=0.7, thick=0.1, bevel=0.3, sink=0.1, tier=0, run=1),
    ], dict(iris="#ff5a3a", big=1.35)


@dress("nebius")
def barrel(o):
    w = wood("#b56a52", lo="#54202a", hi="#f0b498", grain=(("timber", 90, 0.10),))
    s = steel("#d5d8ee", lo="#666f98")
    seams = sum([line([(x * 0.62 + 12 * 0.38, 1), (x, 12), (x * 0.62 + 12 * 0.38, 23)], 0.26, soft=True) for x in (4.6, 8.0, 12, 16, 19.4)], Shape())
    hoop = lambda y, sag, w_: Vol(line([(2, y - sag * 0.4), (7, y + sag * 0.75), (12, y + sag), (17, y + sag * 0.75), (22, y - sag * 0.4)], w_, soft=True) & o.cask, s, puff=0.1, thick=0.4, bevel=0.3, sink=0.1, tier=0, run=1)
    return [
        Vol(o.cask, w, z=0, puff=0.8, thick=0.3, tier=0, carve=(groove(seams, 0.35, 0.3),), run=1),
        hoop(3.2, 0.7, 1.3), hoop(6.6, 0.8, 1.1), hoop(16.2, 0.9, 1.1), hoop(19.6, 0.8, 1.3),
        Vol(oval(12, 14.6, 1.0), wood("#e6b89a"), puff=0.9, sink=0.1, tier=0, run=1),
    ], dict(iris="#e0705a", big=1.3)


@dress("fireworks")
def bell(o):
    c = brass("#7fe8c0", lo="#1f8a78", hi="#f0fff4", metal=0.8, rough=0.26, mottle=0.26, cell=3)
    b = brass("#ffd4a8", lo="#a8623a")
    wave = Mat("wave", "#c8fff0", emit=0.8, rough=1, mottle=0, clear=0.8)
    arcs = [r & box(12 * s, 0, 12, 24) for s, r in ((0, o.rings), (1, o.rings))]
    return [
        Vol(arcs[0], wave, z=-0.6, puff=1, tier=-1, run=3), Vol(arcs[1], wave, z=-0.6, puff=1, tier=-1, run=4),
        Vol(oval(12, 20.8, 2.3, 2.1), steel("#d8f0ea"), z=-0.4, puff=1, tier=-1, run=2),
        Vol(o.crown - oval(12, 2.8, 0.7), b, z=0, puff=0.9, tier=0),
        Vol(o.cup, c, z=0, puff=0.85, thick=0.3, tier=0, carve=(groove(line([(5, 15.4), (19, 15.4)], 0.4) + line([(6.6, 7.4), (17.4, 7.4)], 0.36), 0.3, 0.3),)),
        Vol(line([(3.6, 18.9), (20.4, 18.9)], 1.3), b, puff=0.6, thick=0.3, bevel=0.4, sink=0.2, tier=0, run=0),
    ], dict(iris="#12a084", big=1.35)
