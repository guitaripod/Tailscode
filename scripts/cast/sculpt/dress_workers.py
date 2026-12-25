"""The programs: cloth, steel and clay."""
import math

import numpy as np

from clay import *
from dress import dress, lit
from pencil import *


@dress("codex")
def knight(o):
    st = steel("#d5dcf2", lo="#7f8bb4")
    trim = brass("#f4cf8a", lo="#a9763a")
    dark = Vol(blob([(5.6, 9.6), (12, 8.6), (18.4, 9.6), (18, 13.4), (12, 15), (6, 13.4)]), Mat("dark", "#0c0a18", rough=0.8, mottle=0.0), z=0.2, puff=0.3, tier=0)
    slits = sym(line([(14.8, 17.2), (14.8, 19.8)], 0.8) + line([(16.7, 16.6), (16.7, 18.2)], 0.8))
    crown = o.helm - blob([(5.9, 9.4), (12, 8.7), (18.1, 9.4), (17.6, 12.6), (12, 14.2), (6.4, 12.6)]) - poly([(0, 13.4), (12, 15.4), (24, 13.4), (24, 26), (0, 26)])
    jaw = o.helm & poly([(0, 12.9), (12, 14.9), (24, 12.9), (24, 26), (0, 26)])
    rivets = sym(oval(17.7, 15.1, 0.42) + oval(14.6, 15.8, 0.42) + oval(18.2, 8.4, 0.38))
    plume = fur("#b9a6ff", 0.75, lo="#5a3bd6", hi="#efe8ff", dense=0.9, comb=0.5)
    return [
        Vol(o.plume, plume, z=1.4, puff=0.8, tier=1),
        dark,
        Vol(crown, st, z=0, puff=0.75, thick=0.6, bevel=0.5, tier=0),
        Vol(jaw, st, z=0.5, puff=0.7, thick=0.7, bevel=0.5, tier=0, carve=(groove(slits, 1.6, 0.2),)),
        Vol(line([(5, 13.5), (12, 15.3), (19, 13.5)], 1.0) & o.helm, trim, puff=0.5, thick=0.3, bevel=0.3, sink=0.1, tier=0),
        Vol(line([(12, 4.4), (12, 22.4)], 0.9) & (o.helm - dark.shape), trim, puff=0.6, thick=0.2, bevel=0.3, sink=0.15, tier=0),
        Vol(rivets, trim, puff=1, sink=0.05, tier=0),
    ], lit("#c9b8ff")


@dress("cursor")
def robot(o):
    e = enamel("#36d6c3", lo="#128a86", hi="#a8fff0")
    white = enamel("#f4f8ff", lo="#b9c6dd")
    gun = steel("#aab6cc", lo="#5b6783")
    amber = lamp("#ff5a3a", 0.5)
    screen = box(5.6, 8.6, 12.8, 5.4, 2.2)
    teeth = box(7.8, 15.6, 8.4, 2.5, 0.9)
    bolts = sym(oval(18.9, 8, 0.42) + oval(18.9, 18.2, 0.42))
    return [
        Vol(o.neck, gun, z=-0.6, puff=0.3, thick=0.8, bevel=0.5, tier=0, carve=(groove(box(8, 21.6, 8, 0.3), 0.25, 0.15),)),
        Vol(o.ears, gun, z=-0.4, puff=0.4, thick=1.0, bevel=0.6, tier=0),
        Vol(sym(box(21.7, 11.6, 1.1, 3, 0.5)), amber, puff=0.4, sink=0.05, tier=0),
        Vol(line([(12, 7), (12, 3.4)], 1.0), gun, z=-0.2, puff=1, tier=0),
        Vol(oval(12, 2.7, 1.75), amber, z=0, puff=1, tier=0),
        Vol(o.head, e, z=0, puff=0.22, thick=1.7, bevel=1.7, tier=0),
        Vol(rim(screen, 0.45), white, puff=0.05, thick=0.4, bevel=0.4, sink=0.1, tier=0),
        Vol(screen, wet("#0b1420", grain=()), puff=0.15, thick=0.2, bevel=0.6, sink=0.16, tier=0),
        Vol(teeth, wet("#0b1420", grain=()), puff=0.05, thick=0.15, bevel=0.3, sink=0.05, tier=0),
        Vol(teeth - box(9.75, 14, 0.5, 5) - box(11.75, 14, 0.5, 5) - box(13.75, 14, 0.5, 5) - box(7, 16.65, 10, 0.4), lamp("#ffd9a8", 0.35), puff=0.1, thick=0.2, bevel=0.2, sink=0.05, tier=0),
        Vol(bolts, gun, puff=1, sink=0.1, tier=0),
    ], lit("#7dfff0")


@dress("copilot")
def ninja(o):
    c = cloth("#4b49c9", lo="#1d1b6a", hi="#8f8cff")
    folds = arc(11, 26, 12.6, 236, 304, 0.4) + arc(11, 26.6, 10.4, 232, 308, 0.4) + arc(11, -6, 12.6, 62, 118, 0.35)
    band = Vol(o.band & o.head, cloth("#ff3d6e", lo="#a3123f", hi="#ff90ab"), puff=0.3, thick=0.35, bevel=0.35, sink=0.12, tier=0)
    plate = Vol(box(8.6, 3.9, 4.8, 2.5, 0.6), steel("#dfe6f5"), puff=0.1, thick=0.35, bevel=0.25, sink=0.05, tier=0, carve=(groove(oval(11, 5.15, 0.7) - oval(11, 5.15, 0.4), 0.2, 0.12),))
    tails = cloth("#ff3d6e", lo="#a3123f", hi="#ff90ab")
    low = blob([(18.6, 7.2), (20.6, 9), (22.6, 13), (21, 13.8), (19, 10.4)])
    high = blob([(18, 5.6), (20.4, 5.2), (23.4, 7.6), (22.8, 9.4), (20, 7.8)])
    return [
        Vol(low, tails, z=-0.6, puff=0.5, thick=0.2, bevel=0.3, tier=-1, run=4),
        Vol(high, tails, z=-0.3, puff=0.5, thick=0.2, bevel=0.3, tier=-1, run=3),
        Vol(o.head, c, z=0, puff=0.72, thick=0.3, bevel=1.0, tier=0, carve=(groove(folds, 0.18, 0.4),)),
        Vol(o.slit, skin("#f0b594", lo="#c07a5c", hi="#ffd9bf"), puff=0.35, sink=0.12, tier=0),
        Vol(o.slit.at(0, 0) - o.slit.at(0, 1.5), cloth("#3a38ad", lo="#1d1b6a"), puff=0.5, thick=0.2, bevel=0.3, sink=0.1, tier=0),
        band, plate,
    ], dict(iris="#5a5cff", big=1.05)


@dress("claudeCode")
def miner(o):
    f = plush("#b45ce6", lo="#5c1f8f", hi="#eab8ff", fur=0.3)
    hat = enamel("#f2a8ff", lo="#a83fd0", hi="#fff0ff")
    paw = skin("#ffb0c8", lo="#d9688f", hi="#ffe4ec")
    nails = line([(21, 18.6), (21.4, 20.2)], 0.62) + line([(22.2, 18), (22.8, 19.5)], 0.62) + line([(19.8, 18.8), (19.9, 20.3)], 0.62)
    vols = [
        Vol(o.body, f, z=0, puff=0.6, thick=0.5, bevel=1.4, tier=0, paint=[paint(blob([(9, 17), (15, 17), (15.6, 21), (12, 22.4), (8.4, 21)]), "#f4d0ff", 0.7, 0.8)]),
        Vol(o.snout, skin("#ffc4dc", lo="#d97aa8", hi="#fff0f6"), z=2.2, puff=1.0, tier=1),
        Vol(o.nose, wet("#c2306a"), puff=1, sink=0.1, tier=1),
        Vol(o.hat, hat, z=0.6, puff=0.8, thick=0.3, tier=1, run=1, carve=(groove(sym(line([(15.4, 1.4), (15.8, 6)], 0.4, soft=True)), -0.3, 0.4),)),
        Vol(o.brim, hat, z=2.0, puff=0.6, thick=0.5, bevel=0.5, tier=1, run=1),
        Vol(rim(o.lamp, 0.55), steel("#e6dcf4"), z=3.0, puff=0.4, thick=0.6, bevel=0.4, tier=1, run=1),
        Vol(oval(12, 4.4, 1.75), lamp("#fff2c8", 1.0, hi="#ffffff", lo="#ffd98a"), puff=0.8, sink=0.1, tier=1, run=1),
    ]
    for t, hand, foot in ((lambda s: s, 8, 10), (lambda s: s.flip(), 7, 9)):
        vols += [
            Vol(t(o.foot), paw, z=1.0, puff=0.9, tier=1, run=foot),
            Vol(t(nails), bone(), z=1.7, puff=1, tier=1, run=hand), Vol(t(o.claw), paw, z=1.4, puff=0.9, tier=1, run=hand),
        ]
    return vols, dict(iris="#e06bff", big=1.3)


@dress("openCode")
def diver(o):
    c = brass("#5fc4ae", lo="#1f6a66", hi="#e6fff0", metal=0.75, rough=0.32, mottle=0.28, cell=2.6)
    b = brass("#ffc9a0", lo="#a85a3a", hi="#fff0dc")
    ring = rim(o.window, 1.5)
    ringbolts = sum([oval(x, y, 0.46) for x, y in ((12, 5.1), (12, 16.1), (5.1, 10.6), (18.9, 10.6), (6.6, 6.6), (17.4, 6.6), (6.6, 14.6), (17.4, 14.6))], Shape())
    return [
        Vol(sym(box(19.4, 8.4, 3.6, 4.6, 0.9)), b, z=-0.4, puff=0.5, thick=0.8, bevel=0.6, tier=0, run=0, carve=(groove(sym(box(20.9, 7, 0.3, 8) + box(21.9, 7, 0.3, 8)), 0.25, 0.2),)),
        Vol(box(10.4, 0.6, 3.2, 3, 0.8), b, z=-0.2, puff=0.6, thick=0.4, tier=0, run=0),
        Vol(o.collar, c, z=0.2, puff=0.4, thick=1.0, bevel=0.9, tier=0),
        Vol(o.bolts, b, puff=1.2, sink=0.05, tier=0),
        Vol(o.dome, c, z=0.2, puff=0.75, thick=0.4, tier=1),
        Vol(ring, b, puff=0.15, thick=0.9, bevel=0.7, sink=0.3, drape=0.5, tier=1),
        Vol(o.window, Mat("deep", "#0a2030", lo="#04101c", hi="#1f5a6a", rough=0.08, coat=1.0, mottle=0.3), puff=0.25, thick=0.1, sink=0.0, drape=0.4, tier=1),
        Vol(ringbolts, c, puff=1.2, sink=0.05, tier=1),
    ], lit("#a8fff0", big=1.15)


@dress("ohMyPi")
def viking(o):
    st = steel("#d3c4f0", lo="#6f5aa8")
    trim = brass("#ffcf9f", lo="#a8623a")
    beard = fur("#b878ff", 0.75, lo="#5a1fb0", hi="#ecd0ff", comb=0.8, clump=0.7)
    skin_ = skin("#ffc4a8", lo="#d98a78", hi="#ffe8dc")
    lower = blob([(5.8, 14.6), (8.4, 16.2), (12, 15.4), (15.6, 16.2), (18.2, 14.6), (17.8, 17.4), (16.2, 19.6), (13.4, 21), (12, 23.6), (10.6, 21), (7.8, 19.6), (6.2, 17.4)])
    lip = blob([(12, 16.2), (13.6, 15.4), (15.8, 16.2), (18.4, 19.2), (15.6, 18.8), (13.2, 17.8), (12, 17.3)])
    return [
        Vol(o.horns, horn("#fff4e2", lo="#a08478", grain=(("fibre", 0.04),)), z=-0.4, puff=1.1, tier=0, run=0),
        Vol(o.face, skin_, z=0, puff=0.7, tier=0),
        Vol(lower, beard, z=0.8, puff=0.8, tier=0),
        Vol(sym(line([(9.2, 20), (8.9, 21.6)], 0.7)), trim, z=2.4, puff=1, tier=0),
        Vol(o.helm, st, z=0.6, puff=0.8, thick=0.3, tier=1, run=0),
        Vol(line([(4.6, 9.4), (19.4, 9.4)], 1.7), trim, puff=0.4, thick=0.5, bevel=0.5, sink=0.2, tier=1, run=0),
        Vol(line([(12, 3.4), (12, 8.6)], 1.2), trim, puff=0.5, thick=0.3, bevel=0.4, sink=0.15, tier=1, run=0),
        Vol(sum([oval(x, 9.4, 0.45) for x in (6, 9, 15, 18)], Shape()), st, puff=1.2, sink=0.05, tier=1, run=0),
        Vol(o.guard, trim, z=2.6, puff=0.7, thick=0.3, bevel=0.4, tier=1, run=0),
        Vol(sym(lip), beard, z=2.4, puff=0.9, tier=1, run=0),
    ], dict(iris="#8f4bff", big=1.35)


@dress("hermes")
def wizard(o):
    f = felt("#5a4ad0", lo="#241a78", hi="#a89cff")
    band = brass("#ffd9a0", lo="#b0703a")
    star = lambda x, y, r: poly([(x + (r if i % 2 == 0 else r * 0.42) * math.sin(i * math.pi / 5), y - (r if i % 2 == 0 else r * 0.42) * math.cos(i * math.pi / 5)) for i in range(10)], 0.05)
    stars = star(12, 6.6, 1.15) + star(15, 3.2, 0.7) + star(9.2, 7.6, 0.5)
    beard = fur("#eef0ff", 0.8, lo="#8f94c4", hi="#ffffff", comb=0.9, clump=0.7)
    lip = blob([(12, 16.8), (13.8, 16.2), (16, 17.2), (17.6, 19.4), (14.8, 19), (12.4, 18.4)])
    return [
        Vol(blob([(7, 12.4), (12, 11.6), (17, 12.4), (17.4, 16), (12, 18), (6.6, 16)]), skin("#ffcdb4", lo="#cf8a78", hi="#ffeade"), z=0, puff=0.6, tier=0, run=3),
        Vol(o.beard - blob([(7.4, 12), (12, 13), (16.6, 12), (16.4, 16), (12, 17), (7.6, 16)]), beard, z=0.6, puff=0.8, tier=0, run=3),
        Vol(oval(12, 16.4, 1.1, 0.9), skin("#ff9f8a", lo="#d0604f"), z=2.0, puff=1, tier=0, run=3),
        Vol(sym(lip), beard, z=2.0, puff=0.9, tier=0, run=3),
        Vol(o.brim, f, z=0.8, puff=0.7, thick=0.4, bevel=0.5, tier=1, run=0),
        Vol(o.hat, f, z=1.2, puff=0.85, tier=1, run=0, paint=[paint(stars, "#ffeec4", 0.05, glow=0.5, bump=0.06)], carve=(groove(line([(13.4, 4.6), (15.6, 4.2)], 0.4) + line([(8.6, 6.4), (10.6, 6.8)], 0.35), 0.3, 0.4),)),
        Vol(line([(6.4, 9.6), (12, 10.4), (17.6, 9.6)], 1.2, soft=True), band, puff=0.4, thick=0.3, bevel=0.4, sink=0.1, tier=1, run=0),
        Vol(box(11, 9.1, 2, 2, 0.3) - box(11.6, 9.7, 0.8, 0.8, 0.1), band, puff=0.4, thick=0.4, bevel=0.2, sink=0.0, tier=1, run=0),
    ], dict(iris="#4a6bff", big=1.45)


@dress("goose")
def chef(o):
    c = cloth("#ffffff", lo="#b4bcd8", hi="#ffffff", grain=(("weave", 0.26, 0.03),))
    face = skin("#c98a68", lo="#8a4a36", hi="#f0c0a0")
    hair = fur("#3a2430", 0.45, lo="#180a14", hi="#8a6a78", comb=0.1, clump=0.6)
    tops = [oval(6.6, 5.8, 4), oval(17.4, 5.8, 4), oval(12, 4.6, 4.1)]
    pleats = sum([line([(x, 7.6), (x, 10.2)], 0.4) for x in (7.4, 9.6, 12, 14.4, 16.6)], Shape())
    return [
        Vol(sym(oval(18.6, 14.8, 1.2, 1.6)), face, z=-0.2, puff=0.9, tier=0, run=3),
        Vol(o.face, face, z=0, puff=0.65, thick=0.4, bevel=1.2, tier=0, run=3, paint=[paint(sym(oval(16, 16.4, 1.4, 1)), "#e8604f", 0.7, 0.55)]),
        Vol(oval(12, 16.2, 1.5, 1.2), face, puff=1.1, sink=0.2, tier=0, run=3),
        Vol(sym(o.half), hair, z=2.4, puff=1.0, tier=1),
        Vol(line([(11, 21), (12, 21.4), (13, 21)], 0.4, soft=True), wet("#6a2020", grain=()), puff=0.5, sink=0.05, tier=0, run=3),
        *[Vol(s, c, z=0.5 + n * 0.3, puff=0.95, tier=1, run=0) for n, s in enumerate(tops)],
        Vol(box(5.6, 6.6, 12.8, 4.6, 0.7), c, z=1.2, puff=0.5, thick=0.7, bevel=0.6, tier=1, run=0, carve=(groove(pleats, 0.35, 0.4),)),
        Vol(box(5.2, 9.8, 13.6, 1.6, 0.6), cloth("#ff5a5f", lo="#b01f34"), puff=0.3, thick=0.4, bevel=0.4, sink=0.15, tier=1, run=0),
    ], dict(iris="#7a4a30", big=1.3)


@dress("antigravity")
def farmer(o):
    hat = straw("#f6efdc", lo="#c4a890", hi="#ffffff")
    face = skin("#ffc8a4", lo="#d98f78", hi="#ffe8d8")
    freckles = sum([oval(x, y, 0.2) for x, y in ((7.8, 16.6), (8.7, 17.1), (9, 16.3), (15, 16.3), (15.3, 17.1), (16.2, 16.6))], Shape())
    x, y = 1.15, 1.15
    checks = sum([box(4 + i * 2 * x, 16 + j * 2 * y, x, y) for i in range(9) for j in range(4)], Shape())
    return [
        Vol(o.face + sym(oval(17.4, 14.6, 1.1, 1.4)), face, z=0, puff=0.75, thick=0.2, tier=0, run=1, paint=[paint(freckles, "#c4624a", 0.06, 0.8), paint(sym(oval(15.6, 16.8, 1.1, 0.8)), "#ff7a6a", 0.6, 0.5)]),
        Vol(sym(blob([(16, 12), (18, 12.2), (18, 15.4), (16.9, 15.6)])), fluff("#a8503a", lo="#5a2018", fur=0.4), z=0.5, puff=0.8, tier=0, run=1),
        Vol(oval(12, 16.2, 0.95, 0.75), face, puff=1.2, sink=0.1, tier=0, run=1),
        Vol(line([(10, 17.7), (12, 18.6), (14, 17.7)], 0.38, soft=True), wet("#8a2a2a", grain=()), puff=0.5, sink=0.05, tier=0, run=1),
        Vol(o.scarf, cloth("#ff4f5e", lo="#a81a34", hi="#ff9aa0"), z=0.8, puff=0.6, thick=0.5, tier=1, paint=[paint(checks, "#fff0ea", 0.05, 0.85)]),
        Vol(o.brim, hat, z=1.4, puff=0.55, thick=0.35, bevel=0.4, tier=1, run=0),
        Vol(o.crown, hat, z=1.6, puff=0.8, thick=0.2, tier=1, run=0, carve=(groove(line([(12, 3), (12, 6)], 0.9), 0.5, 1.0),)),
        Vol(line([(6.7, 8.4), (12, 8.0), (17.3, 8.4)], 1.5, soft=True), cloth("#2fc4a0", lo="#12806f"), puff=0.35, thick=0.3, bevel=0.35, sink=0.12, tier=1, run=0),
    ], dict(iris="#2f9f7a", big=1.35)


@dress("kiro")
def jester(o):
    pink, violet = felt("#ff5fc8", lo="#b01a80", hi="#ffc0ea"), felt("#6a4ae0", lo="#2f1a90", hi="#b8a8ff")
    right = box(12, 0, 12, 24)
    seams = line([(12, 2.4), (12, 12)], 0.3)
    face = Mat("porcelain", "#fff4f8", lo="#e0b8d0", hi="#ffffff", rough=0.16, coat=1.0, sss=0.3, mottle=0.04)
    diamonds = poly([(9.6, 16.8), (10.3, 18.4), (9.6, 20.2), (8.9, 18.4)])
    b = brass("#ffd8a8", lo="#b0703a")
    slot = lambda x, y: groove(line([(x - 0.8, y + 0.4), (x + 0.8, y + 0.4)], 0.3) + oval(x, y + 0.4, 0.35), 0.6, 0.2)
    return [
        Vol(o.face, face, z=0, puff=0.75, thick=0.3, tier=0, carve=(groove(line([(8.8, 18.8), (12, 20.7), (15.2, 18.8)], 0.5, soft=True), 0.4, 0.3),), paint=[
            paint(diamonds, "#ff3fb0", 0.05), paint(diamonds.flip(), "#6a4ae0", 0.05), paint(line([(8.8, 18.8), (12, 20.7), (15.2, 18.8)], 0.7, soft=True), "#e0247f", 0.12), paint(sym(oval(16.2, 18.2, 0.9)), "#ff8fc0", 0.4, 0.6)]),
        Vol(o.cap, pink, z=0.8, puff=0.9, tier=1, carve=(groove(seams, 0.3, 0.3),), paint=[paint(o.cap & right, "#6a4ae0", 0.06)]),
        Vol(line([(5.6, 12.8), (12, 11.8), (18.4, 12.8)], 1.3, soft=True), cloth("#ffe0f4", lo="#e08ac4"), puff=0.5, thick=0.3, bevel=0.4, sink=0.1, tier=1, run=0),
        Vol(oval(21.8, 13.8, 1.55), b, z=1, puff=1, tier=1, run=4, carve=(slot(21.8, 13.8),)), Vol(oval(2.2, 13.8, 1.55), b, z=1, puff=1, tier=1, run=3, carve=(slot(2.2, 13.8),)),
        Vol(oval(12, 1.9, 1.55), b, z=1, puff=1, tier=1, run=5, carve=(slot(12, 1.9),)),
    ], dict(iris="#ff4fc3", big=1.4)
