"""The makers: fur, feather, scale and shell."""
from clay import *
from dress import chalk, dress, lit
import math

import numpy as np

from pencil import *


@dress("claude")
def moth(o):
    wing = shell("#c65cff", lo="#7a1fd0", hi="#f0a8ff", rough=0.4, sheen=1.0, coat=0.4, grain=(("fibre", 0.03),))
    veins = line([(15, 11.4), (18.4, 9.6), (22.4, 7)], 0.22) + line([(15, 12), (19, 12), (22, 11.6)], 0.22) + line([(15.4, 16), (19.6, 18.6)], 0.2)
    marks = [paint(rim(o.spot, 0.95), "#5b14a8", 0.12), paint(rim(o.spot, 0.42), "#ffd9f7", 0.1), paint(oval(20, 9, 0.62), "#2a0a55", 0.08)]
    edge = lambda s: [paint(s - rim(Shape() + s, 0) + (s - s.turn(0)), "#ffffff", 0.1)]
    band = paint(line([(17.6, 5.6), (22.9, 5), (23.4, 9), (21.2, 14)], 1.1, soft=True), "#8a2be8", 0.35)
    band2 = paint(line([(20.8, 16.6), (19.4, 21.2), (15.8, 20.4)], 1.0, soft=True), "#8a2be8", 0.35)
    vein = paint(veins, "#ffd2ff", 0.05, 0.5, bump=0.05)
    vols = []
    for side in (1, 0):
        t = (lambda s: s) if side else (lambda s: s.flip())
        f = lambda p: dict(p, shape=t(p["shape"]))
        vols += [
            Vol(t(o.lower), wing, z=-1.6, puff=0.25, thick=0.35, tier=-1, paint=(f(band2), f(vein))),
            Vol(t(o.upper), wing, z=-1.1, puff=0.28, thick=0.4, tier=-1, paint=(f(band), f(vein), *[f(m) for m in marks])),
        ]
    fluffy = fluff("#fbe9ff", lo="#d9a6f2",)
    vols += [
        Vol(o.feelers, plush("#e6a8ff", lo="#a24be0"), z=-0.2, puff=0.9, tier=0),
        Vol(oval(12, 14.6, 2.6, 7.0), fluffy, z=0.2, puff=0.95, tier=0, paint=[paint(box(8, y, 8, 0.8), "#c77df0", 0.4, 0.8) for y in (13.6, 16.0, 18.4)]),
        Vol(oval(12, 8.4, 3.9, 3.5), fluffy, z=0.9, puff=0.9, tier=0, bald=0.1),
        Vol(oval(12, 11.9, 3.1, 1.6), fluff("#ffffff", lo="#e8c6fa"), z=1.5, puff=0.8, tier=0),
    ]
    return vols, dict(iris="#b14bff")


@dress("gemini")
def koala(o):
    f = fur("#8ff2dc", lo="#3fae9c", hi="#d8fff6", length=0.45)
    inner = fluff("#fff2f6", lo="#f3b9cb")
    vols = [
        Vol(sym(o.ear), f, z=-1.2, puff=0.55, thick=0.5, tier=-1),
        Vol(sym(blob([(18.6, 4.6), (21.2, 5), (21.9, 7.4), (20.6, 9.4), (18.4, 9), (17, 6.6)])), inner, puff=0.5, sink=0.4, tier=-1),
        Vol(o.head, f, z=0, puff=0.62, thick=0.6, bevel=1.4, tier=0, paint=[paint(blob([(12, 16.6), (16, 17.4), (14.6, 20.6), (12, 21.2), (9.4, 20.6), (8, 17.4)]), "#f4fffb", 0.7)]),
        Vol(o.nose, wet("#2b2230"), puff=0.95, sink=0.5, tier=1),
        Vol(line([(10.4, 17.9), (12, 18.6), (13.6, 17.9)], 0.42, soft=True), wet("#3a2b38"), puff=0.5, sink=0.02, tier=0),
    ]
    return vols, dict(iris="#0fae92")


@dress("kimi")
def frog(o):
    s = slick("#8fe52a", lo="#3f9a12", hi="#d6ff6a")
    belly = paint(blob([(3.4, 16.4), (7.6, 18.4), (12, 18.9), (16.4, 18.4), (20.6, 16.4), (19, 21), (12, 22.6), (5, 21)]), "#f1ffd0", 0.35)
    spots = [paint(oval(x, y, r, r * 0.8), "#2f8a10", 0.14, 0.85, bump=0.05) for x, y, r in ((4.6, 11, 0.9), (19.4, 11, 0.9), (12, 8.6, 0.8), (9.4, 9.4, 0.5), (14.8, 9.2, 0.45), (3.4, 13.4, 0.5), (20.8, 13.2, 0.55))]
    cheeks = [paint(sym(oval(18.6, 13.4, 1.3, 0.9)), "#ff9c8a", 0.5, 0.65)]
    vols = [
        Vol(o.bumps, s, z=0.9, puff=0.85, tier=0),
        Vol(o.head, s, z=0, puff=0.6, thick=0.6, bevel=1.6, tier=0, carve=(groove(line([(4.6, 14.2), (8, 16.8), (12, 17.5), (16, 16.8), (19.4, 14.2)], 0.6, soft=True), 0.6, 0.3), groove(sym(oval(13.1, 11.6, 0.5)), 0.5, 0.25)), paint=[belly, *spots, *cheeks]),
    ]
    return vols, dict(iris="#ffb21a", pupil=0.42, big=1.2)


def grin(points, w=0.42, col="#2a1622"): return Vol(line(points, w, soft=True), wet(col, grain=()), puff=0.6, sink=0.08, tier=0)
def snout(x, y, rx, ry, col="#2b2230", **kw): return Vol(oval(x, y, rx, ry), wet(col), puff=0.95, sink=kw.pop("sink", 0.35), **kw)


@dress("anthropic")
def badger(o):
    f = fur("#d57bff", lo="#8a2fc4", hi="#f3c8ff", length=0.5)
    bands = sym(line([(15.4, 1.6), (16.8, 6), (16.2, 11), (14.4, 16.4), (13.2, 20)], 3.5, soft=True))
    blaze = o.streak + poly([(10.4, 0), (13.6, 0), (13.3, 14), (14.6, 20), (12, 23), (9.4, 20), (10.7, 14)], 0.8)
    return [
        Vol(o.ears, f, z=-1, puff=0.8, tier=-1),
        Vol(sym(oval(19.4, 4.8, 1.5)), fluff("#fff0fb", lo="#e6b2ee"), puff=0.6, tier=-1),
        Vol(o.head, f, z=0, puff=0.6, thick=0.6, bevel=1.5, tier=0, paint=[paint(bands, "#3a1457", 0.35), paint(blaze, "#fff6ff", 0.3), paint(sym(line([(20.4, 12.6), (17.8, 15.8), (15.4, 19.4)], 1.4, soft=True)), "#fff6ff", 0.4)]),
        snout(12, 20.7, 1.75, 1.2, tier=1),
    ], dict(iris="#ff9df5", big=1.2, mood=chalk("#ffd6fb"))


@dress("openAI")
def stag(o):
    f = fur("#d9cffa", lo="#8c7cc8", hi="#ffffff", length=0.3)
    antler = horn("#f4e6da", lo="#a07d78", grain=(("fibre", 0.05),))
    return [
        Vol(sym(o.antler), antler, z=-0.6, puff=1.0, tier=-1),
        Vol(o.ears, f, z=-0.7, puff=0.6, thick=0.2, tier=-1),
        Vol(sym(blob([(17, 12), (18.9, 10.8), (20.2, 10.9), (18.9, 12.2)])), skin("#ffc4d6"), puff=0.5, sink=0.15, tier=-1),
        Vol(o.head, f, z=0, puff=0.85, thick=0.3, tier=0, paint=[
            paint(poly([(12, 9), (14, 11), (12.7, 17), (11.3, 17), (10, 11)], 0.6), "#7461bd", 0.5, 0.8), paint(blob([(10, 17.6), (14, 17.6), (14.4, 21.4), (12, 23), (9.6, 21.4)]), "#ffffff", 0.45)]),
        snout(12, 20.6, 1.5, 1.0, tier=1),
    ], dict(iris="#7a63e6", big=1.22)


@dress("gemma")
def mouse(o):
    f = plush("#ffc0ca", lo="#d9788f", hi="#fff0f2")
    pink = skin("#ff9db0", lo="#d95f7d", hi="#ffd2da")
    sides = []
    for n, p in enumerate(([(16.4, 17.3), (19, 16.4), (22, 16)], [(15.6, 18.8), (18.2, 19.2), (20.8, 20.2)])):
        one = line(p, 0.36, soft=True)
        sides += [Vol(one, plastic("#fff4f6"), z=0.8, puff=1, tier=1, run=3 + 2 * n), Vol(one.flip(), plastic("#fff4f6"), z=0.8, puff=1, tier=1, run=4 + 2 * n)]
    return [
        Vol(sym(o.ear), f, z=-1.2, puff=0.35, thick=0.5, tier=-1),
        Vol(sym(oval(18.3, 6.8, 3.5)), pink, puff=0.2, sink=0.5, tier=-1),
        Vol(o.face, f, z=0, puff=0.9, tier=0, paint=[paint(blob([(9.4, 17.2), (14.6, 17.2), (14, 20.4), (12, 22), (10, 20.4)]), "#ffffff", 0.5), paint(sym(oval(16, 16, 1.2, 0.8)), "#ff7f9a", 0.6, 0.6)]),
        snout(12, 19.3, 1.25, 0.95, "#e0436b", tier=1), *sides,
    ], dict(iris="#c2486f", big=1.25)


@dress("grok")
def raven(o):
    f = feather("#cfeeff", 1.9, lo="#5f86b8", hi="#ffffff")
    dark = feather("#8fb8e0", 1.6, lo="#3c5b91", hi="#d9f0ff")
    mask = paint(sym(blob([(13.4, 9.4), (17.4, 8.4), (19.6, 10.6), (18, 13.4), (14.6, 13.2)])), "#5a7fb5", 0.5, 0.85)
    return [
        Vol(o.crest, dark, z=-0.7, puff=0.8, thick=0.2, tier=-1),
        Vol(o.head, f, z=0, puff=0.55, thick=0.6, bevel=1.5, tier=0, paint=[mask]),
        Vol(o.beak, horn("#3d4a70", lo="#161c36", hi="#9db4e0", rough=0.2, coat=1.0, grain=(("fibre", 0.02),)), puff=1.25, sink=0.3, tier=1, carve=(groove(line([(12, 14.2), (12, 21.4)], 0.36), 0.5, 0.3), groove(sym(oval(13.1, 12.6, 0.42, 0.3, 30)), 0.4, 0.2))),
    ], dict(iris="#49c8ff", big=1.25)


@dress("xAI")
def bat(o):
    f = plush("#d9f1ff", lo="#7f9ccc", hi="#ffffff")
    skin_ = leather("#8fa9e0", lo="#42538f", hi="#c9dcff")
    bones = line([(14.6, 12.4), (18, 9.6), (21.2, 5)], 0.75, soft=True) + line([(17.6, 10), (23, 11.2)], 0.5) + line([(17.4, 10.2), (22.6, 17.8)], 0.5) + line([(16.8, 10.8), (18.4, 18.8)], 0.5) + line([(15.6, 11.6), (13.8, 18.8)], 0.5)
    wing = lambda t, r: Vol(t(o.wing), skin_, z=-1.2, puff=0.25, thick=0.35, bevel=0.35, tier=-1, run=r, carve=(groove(t(bones), -0.3, 0.45),), paint=[paint(t(bones), "#e6f4ff", 0.12, 0.85)])
    return [
        wing(lambda s: s.flip(), 1), wing(lambda s: s, 2),
        Vol(o.ears, f, z=-0.3, puff=0.8, tier=0),
        Vol(sym(poly([(13.9, 7), (15.3, 3.4), (16.2, 8)], 0.5)), skin("#ff9fc0"), puff=0.5, sink=0.2, tier=0),
        Vol(o.head, fluff("#e6f6ff", lo="#8aa5d2", hi="#ffffff"), z=0, puff=0.95, tier=0),
        Vol(sym(poly([(12.4, 12.8), (13.7, 12.8), (13.05, 15)], 0.15)), bone(), puff=0.9, sink=0.0, z=2.9, tier=1),
        snout(12, 11.9, 0.85, 0.62, "#5a3a66", tier=1),
    ], dict(iris="#ff5fa8", big=1.3)


@dress("deepSeek")
def snail(o):
    swirl = line([(14, 11.8), (13, 12.6), (12.4, 11.2), (13.6, 9.6), (16, 10), (16.8, 12.4), (15, 14.8), (12, 14.8), (10.2, 12.2), (10.8, 8.8), (13.8, 6.8), (17.6, 7.6), (19.4, 11), (18.6, 14.8), (15.4, 17.4)], 0.5, soft=True)
    sh = shell("#5fd8a8", lo="#1f8f7f", hi="#e6ffd6", grain=(("fibre", 0.05),))
    body = slick("#d5ffb0", lo="#7fc25a", hi="#fbffe8")
    stripes = [paint(oval(14.2, 11.4, r + 0.42) - oval(14.2, 11.4, r - 0.42), c, 0.3, 0.85) for r, c in ((6.4, "#f7ffe0"), (4.4, "#2aa394"), (2.6, "#f7ffe0"))]
    return [
        Vol(o.shell, sh, z=0, puff=0.75, thick=0.3, tier=0, carve=(groove(swirl, 0.55, 0.5),), paint=stripes),
        Vol(o.foot, body, z=0.6, puff=0.8, thick=0.2, tier=1, carve=(groove(line([(8.4, 20.8), (14, 21.2), (20.6, 20.8)], 0.4, soft=True), 0.25, 0.4),), paint=[paint(oval(5.4, 16.6, 1.2, 0.7), "#ff9f9a", 0.5, 0.6)]),
        Vol(o.stalks, body, z=0.8, puff=1, tier=1),
        Vol(o.balls, body, z=1.0, puff=1, tier=1),
        Vol(line([(2.9, 17.2), (4.2, 18), (5.8, 17.6)], 0.36, soft=True), wet("#2f5a30", grain=()), puff=0.6, sink=0.05, tier=1),
    ], dict(iris="#18a07a", big=1.45, sunk=0.5)


@dress("qwen")
def beetle(o):
    red = chitin("#ff2227", lo="#8c0414", hi="#ff9a7a", metal=0.15)
    dark = chitin("#5a2440", lo="#210a1c", hi="#b86a90")
    dots = sym(oval(15.4, 14.2, 1.25, 1.1) + oval(15.2, 18.4, 1.15, 1.05) + oval(17.6, 16.6, 0.7))
    return [
        Vol(o.legs, dark, z=-0.9, puff=1, tier=-1),
        Vol(o.back, red, z=0, puff=0.85, thick=0.3, tier=0, carve=(groove(line([(12, 10), (12, 23)], 0.34, flat=True), 0.5, 0.3),), paint=[paint(dots, "#3a0c1e", 0.09)]),
        Vol(o.head, dark, z=0.4, puff=0.9, thick=0.2, tier=0),
        Vol(o.horn, dark, z=1.4, puff=1.1, tier=0),
    ], dict(iris="#ffb03a", big=1.35, mood=chalk("#ffc9a6"))


@dress("moonshot")
def hedgehog(o):
    quill = fur("#9be830", 1.05, lo="#2f6a16", hi="#f0ffb8", dense=0.55, comb=0.0, clump=0.96, thick=1.7, rough=0.4, sheen=0.1)
    face = fluff("#fbf6d8", lo="#cdbf86", hi="#ffffff", fur=0.4)
    return [
        Vol(o.spines, quill, z=0, puff=0.7, thick=0.5, tier=-1, bald=-0.1),
        Vol(sym(oval(17.4, 9.4, 1.9)), plush("#d9b98a", lo="#8c6a42"), z=0.8, puff=0.8, tier=0),
        Vol(o.face, face, z=0.6, puff=0.85, tier=0, paint=[paint(sym(oval(16.6, 16.6, 1.3, 0.9)), "#ff9f9a", 0.5, 0.6)]),
        snout(12, 20, 1.7, 1.3, tier=1),
    ], dict(iris="#5aa81c", big=1.25)


@dress("zai")
def walrus(o):
    h = hide("#9a62ff", lo="#4a1fb0", hi="#d3b5ff", rough=0.45, coat=0.25)
    pad = skin("#dcc4ff", lo="#9a74e0", hi="#ffffff", coat=0.3)
    hairs = sym(line([(16.6, 13.8), (19.4, 13.4), (21.8, 14.6)], 0.24, soft=True) + line([(16.2, 14.8), (18.6, 15.4), (20.6, 17.2)], 0.24, soft=True) + line([(16.8, 12.6), (19.8, 11.6), (22, 11.8)], 0.24, soft=True))
    return [
        Vol(o.head, h, z=0, puff=0.6, thick=0.7, bevel=1.6, tier=0),
        Vol(o.tusks, bone(), z=1.6, puff=1.1, tier=1),
        Vol(o.pads, pad, z=2.4, puff=1.0, tier=2, carve=(groove(sym(oval(14.6, 13.8, 0.34) + oval(16.5, 12.6, 0.34) + oval(16, 14.6, 0.3)), 0.3, 0.2),)),
        Vol(hairs, plastic("#f6efff"), z=3.2, puff=1, tier=2),
        snout(12, 10.2, 1.9, 1.35, "#3a1f5c", tier=2),
    ], dict(iris="#c9a0ff", big=1.3)


@dress("meta")
def turtle(o):
    seams = (o.plates - (o.plates & o.plates.moved(0.88, 0, 0, 0.88, 1.44, 0.85))) + o.ribs + line([(9.6, 9.4), (8.8, 12.4)], 0.5) + line([(14.4, 9.4), (15.2, 12.4)], 0.5)
    carapace = shell("#2a9a4a", lo="#0f4a2a", hi="#a8e05a", mottle=0.34, cell=3, grain=(("rock", 0.04),))
    body = slick("#6fdc5a", lo="#1f8a30", hi="#d8ffa0", grain=(("scales", 0.9, 0.05),))
    return [
        Vol(o.feet, body, z=-0.4, puff=0.9, tier=0),
        Vol(o.shell, carapace, z=0, puff=0.7, thick=0.6, tier=0, carve=(groove(seams, 0.55, 0.5),), paint=[paint(o.shell - (o.shell & o.shell.moved(0.88, 0, 0, 0.84, 1.44, 1.2)), "#c9ef8a", 0.3, 0.8)]),
        Vol(o.head, body, z=1.2, puff=0.9, tier=1, carve=(groove(line([(9.8, 18.6), (12, 19.7), (14.2, 18.6)], 0.4, soft=True), 0.4, 0.3),), paint=[paint(sym(oval(15, 17.8, 0.9, 0.6)), "#ff9f7a", 0.4, 0.6)]),
    ], dict(iris="#ffa62a", big=1.35)


@dress("mistral")
def ram(o):
    curl = Mat("horn", "#d8b8b4", lo="#7a5560", hi="#fff0e6", rough=0.34, coat=0.4, mottle=0.3, grain=(("spokes", 26, 0.16, (18.6, 9.2)),))
    wool = fur("#fff6d8", 0.5, lo="#d8c09a", hi="#ffffff", curl=1.6, clump=0.8, dense=1.2)
    return [
        Vol(o.horn, curl, z=0.2, puff=1.1, tier=0, run=2), Vol(o.horn.flip(), curl, z=0.2, puff=1.1, tier=0, run=1),
        Vol(o.head, plush("#f6e9d6", lo="#b99f8c", hi="#ffffff"), z=0.2, puff=0.95, tier=1, paint=[paint(blob([(10.2, 17.4), (13.8, 17.4), (13.8, 21), (12, 22.4), (10.2, 21)]), "#d9a8a4", 0.5, 0.8)]),
        Vol(o.wool + oval(12, 6.2, 3.4, 2.2), wool, z=1.4, puff=0.9, tier=1),
        snout(12, 19.4, 1.5, 0.95, "#5a3440", tier=1),
    ], dict(iris="#c98a3a", big=1.25)


@dress("cohere")
def hippo(o):
    h = hide("#ff9ad6", lo="#c2478f", hi="#ffe0f2", rough=0.42, coat=0.3)
    muz = skin("#ffb8e2", lo="#d95fa8", hi="#fff0f8", coat=0.35)
    lips = line([(6.4, 17.8), (9, 18.9), (12, 19.3), (15, 18.9), (17.6, 17.8)], 0.5, soft=True)
    return [
        Vol(o.ears, h, z=-0.6, puff=0.8, tier=0),
        Vol(sym(oval(17.9, 4.4, 1.2, 1.0)), skin("#e85fa8"), puff=0.5, sink=0.2, tier=0),
        Vol(o.top, h, z=0, puff=0.75, thick=0.4, tier=0),
        Vol(o.muzzle, muz, z=1.4, puff=0.8, thick=0.4, tier=1, carve=(groove(lips, 0.5, 0.35), groove(sym(oval(17.4, 14.5, 1.0, 0.7, 20)), 0.7, 0.4)), paint=[paint(sym(oval(20, 17.4, 1.3, 1)), "#ff6fae", 0.6, 0.5)]),
        Vol(sym(box(8.3, 18.7, 1.5, 1.7, 0.5)), bone(), puff=0.7, sink=0.2, tier=1),
    ], dict(iris="#d1408f", big=1.3)


@dress("microsoft")
def beaver(o):
    f = fur("#ff6a9f", lo="#a8204f", hi="#ffc4d6", length=0.42)
    cheek = fluff("#ffe6ee", lo="#f09ab8", fur=0.35)
    tooth = enamel("#fffaf0", lo="#e6d6c0", sss=0.2)
    return [
        Vol(o.ears, f, z=-0.8, puff=0.9, tier=-1),
        Vol(sym(oval(18.7, 4.4, 1.3)), skin("#8f1c48"), puff=0.5, sink=0.2, tier=-1),
        Vol(o.tooth, tooth, z=1.4, puff=0.5, thick=0.6, bevel=0.4, tier=1, run=4), Vol(o.tooth.flip(), tooth, z=1.4, puff=0.5, thick=0.6, bevel=0.4, tier=1, run=3),
        Vol(o.head, f, z=0, puff=0.65, thick=0.6, bevel=1.5, tier=0),
        Vol(sym(oval(14.7, 14.2, 3.0, 2.7)), cheek, z=1.6, puff=0.85, tier=2),
        snout(12, 11.2, 2.3, 1.6, "#4a1530", tier=2),
    ], dict(iris="#c22a5f", big=1.3)


@dress("nova")
def dragonfly(o):
    body = chitin("#2fe0e0", lo="#0b6f8f", hi="#d0fff6")
    veins = line([(14.8, 9.4), (18.6, 7.4), (22.6, 7)], 0.2, soft=True) + line([(16, 9.8), (19, 9.2), (21.8, 8.6)], 0.16) + line([(17, 6.8), (17.4, 10)], 0.14) + line([(19.6, 6), (19.8, 9.6)], 0.14) + line([(14.8, 12.2), (18.4, 12.8), (21.6, 14.8)], 0.2, soft=True) + line([(17, 11.8), (17, 14.4)], 0.14) + line([(19.2, 12.2), (19.2, 15.2)], 0.14)
    pane = glass("#b8fff6", lo="#5ad0ff", hi="#ffffff", film=420, clear=0.72, sheen=0.3)
    up = blob([(14.6, 8.6), (18.4, 5.8), (22.8, 5.8), (22.6, 8.6), (18.6, 10.4), (14.8, 10.4)])
    down = blob([(14.6, 11.6), (18.4, 11.6), (22, 14), (21, 16.2), (17.8, 15), (14.6, 13)])
    vols = []
    for t, r in ((lambda s: s.flip(), 1), (lambda s: s, 2)):
        tips = paint(t(oval(22, 6.6, 1.1, 0.7) + oval(21, 15.2, 0.9, 0.6)), "#0e8fb0", 0.3)
        for s in (down, up):
            vols.append(Vol(t(s), pane, z=-0.8, puff=0.2, thick=0.2, bevel=0.25, tier=-1, run=r, paint=[paint(t(veins), "#0b6f8f", 0.05, bump=0.06), tips]))
    return vols + [
        Vol(o.tail, body, z=0, puff=1, tier=0, carve=(groove(sum([box(8, y, 8, 0.32) for y in (12.4, 14.2, 16, 17.8, 19.6)], Shape()), 0.35, 0.3),)),
        Vol(o.chest, body, z=0.3, puff=1, tier=0),
        Vol(o.head, chitin("#5ff5e0", lo="#128fa0", hi="#ffffff"), z=0.5, puff=1, tier=0),
    ], dict(iris="#0fc0d0", big=1.35)


@dress("miniMax")
def caterpillar(o):
    a, b = fluff("#ff7a1f", lo="#b8360a", hi="#ffc48a"), fluff("#ffd2b0", lo="#e07a4a", hi="#fff4ea")
    boot = rubber("#7a2a5a", lo="#3a0f30", hi="#d070a8", coat=0.5)
    vols = []
    for n, (x, y, r) in enumerate(o.beads):
        vols += [Vol(line([(x, y + 1.6), (x, 21.3)], 1.5), boot, z=-0.4 + n * 0.5, puff=1, tier=-1, run=None), Vol(oval(x, y, r), a if n % 2 == 0 else b, z=n * 0.6, puff=1, tier=0)]
    return vols + [
        Vol(line([(16.6, 15), (16.6, 21.3)], 1.5), boot, z=1, puff=1, tier=-1),
        Vol(line([(15.4, 8), (13.8, 3.8)], 0.75) + line([(19, 7.6), (20.4, 3.4)], 0.75), boot, z=1.4, puff=1, tier=0),
        Vol(oval(13.6, 3, 1.4) + oval(20.8, 2.8, 1.4), lamp("#ffb45a", 0.35, lo="#ff6a1a"), z=1.6, puff=1, tier=0),
        Vol(o.head, slick("#ff8a30", lo="#cf4408", hi="#ffd0a0", grain=()), z=1.8, puff=0.9, tier=1, carve=(groove(line([(15.8, 14), (17.7, 14.9), (19.6, 14)], 0.4, soft=True), 0.5, 0.3),), paint=[paint(oval(14.2, 13.6, 0.9, 0.6) + oval(20.8, 13.6, 0.7, 0.6), "#ff4a5a", 0.4, 0.6)]),
    ], dict(iris="#a83a7a", big=1.4)


@dress("hunyuan")
def lion(o):
    mane = fur("#f2682a", 1.0, lo="#8a2410", hi="#ffb27a", comb=0.1, dense=0.8, clump=0.7, thick=1.3)
    f = plush("#ffd9b8", lo="#e09a6a", hi="#fff6ea")
    return [
        Vol(o.mane, mane, z=0, puff=0.55, thick=0.6, bevel=1.4, tier=-1, bald=-0.1),
        Vol(sym(oval(16.9, 6.6, 1.9)), f, z=1.8, puff=0.8, tier=0),
        Vol(sym(oval(17, 6.6, 1.0)), skin("#c2502a"), puff=0.5, sink=0.2, tier=0),
        Vol(o.face, f, z=1.2, puff=0.8, thick=0.2, tier=0),
        Vol(sym(oval(13.6, 15.4, 1.9, 1.6)), fluff("#fffaf2", lo="#f0c49a", fur=0.22), puff=0.8, sink=0.6, tier=0),
        Vol(poly([(10, 12.4), (14, 12.4), (12, 15)], 0.7), wet("#5a1f1a"), puff=1, sink=0.05, tier=1),
    ], dict(iris="#c2541a", big=1.35)


@dress("nvidia")
def rhino(o):
    h = hide("#dfe6f4", lo="#8090b0", hi="#ffffff", grain=(("crackle", 1.5, 0.10), ("pores", 0.02)))
    tusk = horn("#fff4ea", lo="#a89aa8", grain=(("rings", 0.7, 0.10),))
    folds = sym(line([(17.8, 13.4), (15.4, 14.8), (13.8, 13.8)], 0.4, soft=True)) + line([(9.6, 8.6), (12, 9.2), (14.4, 8.6)], 0.35, soft=True)
    return [
        Vol(o.ears, h, z=-0.8, puff=0.8, tier=-1),
        Vol(sym(blob([(16.8, 7), (18.2, 4), (19.8, 3.2), (19.8, 5.4), (18.2, 7.8)])), skin("#e8a8c0"), puff=0.5, sink=0.25, tier=-1),
        Vol(o.stub, tusk, z=0.6, puff=1.1, tier=0),
        Vol(o.head, h, z=0, puff=0.75, thick=0.4, tier=0, carve=(groove(folds, 0.4, 0.4), groove(o.holes, 0.6, 0.35))),
        Vol(o.horn, tusk, z=1.8, puff=1.3, tier=1),
    ], dict(iris="#5f7fd0", big=1.3)


@dress("perplexity")
def raccoon(o):
    f = fur("#dccbf8", lo="#7f6cae", hi="#ffffff", length=0.45)
    mask = sym(blob([(13.2, 11.6), (15.4, 9.8), (18.6, 10.6), (21.6, 14), (18, 15.4), (14.4, 14.4)]))
    return [
        Vol(o.ears, f, z=-0.7, puff=0.7, thick=0.3, tier=-1, paint=[paint(sym(poly([(16.4, 5.2), (19, 3), (19.6, 7.6)], 0.8)), "#3a2a5c", 0.4)]),
        Vol(o.head, f, z=0, puff=0.65, thick=0.5, bevel=1.4, tier=0, paint=[
            paint(mask, "#2d1f4d", 0.3), paint(sym(line([(13.6, 9), (16.4, 7.6), (20.4, 10.2)], 1.3, soft=True)), "#ffffff", 0.3),
            paint(blob([(10, 14.4), (14, 14.4), (16, 17.4), (12, 21.8), (8, 17.4)]), "#ffffff", 0.45), paint(line([(12, 5), (12, 13)], 1.5), "#6a569c", 0.4, 0.8)]),
        snout(12, 18.5, 1.6, 1.15, tier=1),
    ], dict(iris="#a57cff", big=1.3, mood=chalk("#e2d4ff"))


@dress("liquid")
def jellyfish(o):
    bell = jelly("#ff9df0", lo="#7a5cff", hi="#fff0ff", film=300)
    arm = jelly("#b89aff", lo="#5a4ae0", hi="#ffd0ff", clear=0.82)
    glowing = sym(oval(15.6, 5.8, 0.6) + oval(18.4, 8, 0.5) + oval(18.8, 10.8, 0.4)) + oval(12, 4, 0.6)
    vols = [Vol(a, arm, z=-0.6, puff=0.9, tier=-1, run=2 + n) for n, a in enumerate(o.arms)]
    return vols + [
        Vol(o.bell, bell, z=0, puff=0.8, thick=0.3, tier=0, paint=[paint(glowing, "#fffbff", 0.2, glow=0.8), paint(line([(3, 12.6), (5.4, 13), (7.6, 12), (9.8, 13.2), (12, 12), (14.2, 13.2), (16.4, 12), (18.6, 13), (21, 12.6)], 0.7, soft=True), "#ffe0fb", 0.3, 0.8, glow=0.3)]),
        Vol(line([(10.4, 11.2), (12, 11.9), (13.6, 11.2)], 0.4, soft=True), wet("#6a2a9a", grain=()), puff=0.6, sink=0.05, tier=0),
    ], dict(iris="#7a4cff", big=1.35)


@dress("xiaomi")
def boar(o):
    f = fur("#b8808f", 0.6, lo="#5c2f45", hi="#ecc4cc", comb=0.5, thick=1.2, clump=0.6)
    left, right = o.tusks & box(0, 0, 12, 24), o.tusks & box(12, 0, 12, 24)
    return [
        Vol(o.mane, fur("#6a3450", 0.9, lo="#341428", hi="#b0708c", comb=-0.4, thick=1.4, clump=0.8), z=0.2, puff=0.8, tier=-1),
        Vol(o.ears, f, z=-0.6, puff=0.6, thick=0.3, tier=-1),
        Vol(sym(poly([(16.2, 6), (19.6, 3.2), (20.2, 8)], 0.8)), skin("#ff9fb0"), puff=0.4, sink=0.3, tier=-1),
        Vol(o.head, f, z=0, puff=0.65, thick=0.5, bevel=1.4, tier=0),
        Vol(left, bone(), z=1.6, puff=1.1, tier=1, run=4), Vol(right, bone(), z=1.6, puff=1.1, tier=1, run=5),
        Vol(o.snout, skin("#ffa8b4", lo="#c25f78", hi="#ffdce0", coat=0.5), z=1.8, puff=0.55, thick=0.9, bevel=0.9, tier=2, carve=(groove(sym(oval(13.6, 16.8, 0.7, 1.05)), 0.9, 0.35),)),
    ], dict(iris="#d0506a", big=1.3, mood=chalk("#ffcbc4"))


@dress("aionLabs")
def sloth(o):
    f = fur("#cbbfc4", 0.75, lo="#6f5f6c", hi="#fffaf6", comb=0.5)
    face = plush("#fff6ee", lo="#d9bdb4", hi="#ffffff")
    return [
        Vol(o.head, f, z=0, puff=0.55, thick=0.5, bevel=1.4, tier=-1),
        Vol(o.mask, face, z=1.0, puff=0.65, thick=0.3, tier=0, paint=[paint(o.patches + sym(line([(17, 12), (19.4, 14.6)], 1.8)), "#6a4a5c", 0.3)]),
        Vol(line([(9.4, 16.3), (12, 17.4), (14.6, 16.3)], 0.4, soft=True), wet("#4a2a38", grain=()), puff=0.6, sink=0.05, tier=0),
        snout(12, 14.2, 1.8, 1.25, "#4a2a38", tier=1),
    ], dict(iris="#c98a6a", big=1.45)


@dress("sakana")
def toucan(o):
    f = feather("#7a3a78", 1.6, lo="#351238", hi="#c882c0")
    bib = blob([(4.6, 10.4), (8.4, 11.8), (12, 10), (12.2, 13.4), (10.4, 16), (6.4, 16), (4, 13.6)])
    beak = shell("#ff5e2a", lo="#d01f1a", hi="#ffc46a", rough=0.18, coat=1)
    return [
        Vol(o.beak, beak, z=0.2, puff=0.95, thick=0.2, tier=0, run=1, carve=(groove(line([(12.4, 8.2), (17, 7.6), (20.6, 9.6), (22.4, 13.6)], 0.32, soft=True), 0.5, 0.3),), paint=[
            paint(blob([(20.4, 4.4), (24.4, 8), (23.6, 15), (21, 14.6), (20.4, 9)]), "#35103a", 0.25), paint(line([(14.2, 3.4), (14, 11.4)], 0.5), "#fff0d0", 0.15, 0.9)]),
        Vol(o.body, f, z=0.8, puff=0.8, thick=0.2, tier=1, paint=[paint(bib, "#fff4e6", 0.4), paint(oval(8.4, 7.4, 2.5), "#22c9b8", 0.2), paint(poly([(4, 19), (12, 19), (11, 24), (5, 23)], 1), "#ff4a3a", 0.6, 0.9)]),
    ], dict(iris="#ff8a2a", big=1.05)


@dress("stepFun")
def squirrel(o):
    f = fur("#ff6b3c", lo="#a82a10", hi="#ffc09a", length=0.38)
    tail = fur("#ff7a48", 0.9, lo="#a82a10", hi="#ffe0c8", comb=-0.3, dense=0.9)
    cream = "#fff2e4"
    cap = o.nut & box(0, 12, 8, 2.9)
    return [
        Vol(o.tail, tail, z=-0.6, puff=0.8, tier=-1, paint=[paint(line([(17.6, 20), (18.4, 13), (17.2, 8), (19, 5.4)], 2.0, soft=True), cream, 0.8, 0.75)]),
        Vol(o.ear, f, z=0.2, puff=0.9, tier=0),
        Vol(o.body, f, z=0, puff=0.85, tier=0, paint=[paint(blob([(6.6, 13), (9.4, 14), (9.6, 19), (7.4, 21.6), (5.4, 20.4), (6.8, 17.4)]), cream, 0.5)]),
        Vol(o.head, f, z=0.8, puff=0.9, tier=0, paint=[paint(blob([(1.4, 8.6), (5, 8.6), (7, 10.4), (6, 12), (2.6, 11)]), cream, 0.4)]),
        Vol(oval(4, 15.6, 1.9, 2.1), wood("#c98a5a", lo="#6a3a20"), z=1.0, puff=1, tier=0),
        Vol(oval(4, 14.3, 2.2, 1.25), straw("#8a5a40", lo="#3a2018"), z=1.2, puff=1, tier=0),
        Vol(line([(5, 16.6), (7.8, 15.4)], 1.3), f, z=1.8, puff=1, tier=0),
        snout(1.9, 8.8, 0.75, 0.65, tier=0, sink=0.1),
    ], dict(iris="#7a2a1a", big=1.35)


@dress("upstage")
def giraffe(o):
    spots = [paint(blob([(x - r, y), (x, y - r), (x + r, y + 0.1), (x + 0.2, y + r)]), "#b8604a", 0.18, 0.95) for x, y, r in ((12, 8.6, 1.1), (9.8, 8, 0.6), (14.2, 7.9, 0.6), (9.5, 13.2, 0.7), (14.5, 13.2, 0.7), (12, 12.2, 0.8), (11, 20.2, 1.0), (13.6, 21.4, 1.0), (10, 22.2, 0.7))]
    f = plush("#fff0d8", lo="#d9ad8a", hi="#ffffff")
    return [
        Vol(o.neck, f, z=-0.6, puff=0.9, tier=0, paint=spots),
        Vol(o.ears, f, z=-0.4, puff=0.7, thick=0.2, tier=0),
        Vol(sym(line([(13.8, 7), (14.6, 3)], 1.3)), f, z=0, puff=1, tier=0),
        Vol(sym(oval(14.7, 2.6, 1.5)), fluff("#8a4a48", lo="#4a1f28", fur=0.3), z=0, puff=1, tier=0),
        Vol(o.head, f, z=0.6, puff=0.95, tier=0, paint=spots),
        Vol(blob([(9.2, 14.8), (14.8, 14.8), (15.7, 17.4), (12, 19.3), (8.3, 17.4)]), skin("#e8b8a0", lo="#b0786a", hi="#fff0e0"), puff=0.8, sink=0.9, tier=0, carve=(groove(sym(oval(13.5, 16.4, 0.42, 0.55)), 0.4, 0.25), groove(line([(10.4, 17.9), (12, 18.4), (13.6, 17.9)], 0.3, soft=True), 0.3, 0.25))),
    ], dict(iris="#a8583a", big=1.4)


@dress("baidu")
def manta(o):
    s = slick("#8fe0f2", lo="#2f7fa8", hi="#e6ffff", mottle=0.28, cell=2.6)
    pale = sym(blob([(13, 8.8), (16.4, 9.4), (19.4, 12.4), (15.6, 13), (13, 11.4)]))
    dots = [paint(oval(x, y, r), "#ffffff", 0.12, 0.9) for x, y, r in ((9.4, 14.6, 0.35), (14.8, 15, 0.4), (12, 15.8, 0.4), (17.6, 13.8, 0.35), (6.6, 13.4, 0.35), (12.2, 5.8, 0.3))]
    return [
        Vol(o.tail, s, z=-0.4, puff=1, tier=0),
        Vol(o.body, s, z=0, puff=0.6, thick=0.35, tier=0, carve=(groove(sym(line([(13.8, 12.8), (15.6, 12)], 0.36) + line([(13.8, 14.4), (15.2, 13.8)], 0.36)), 0.35, 0.25),), paint=[paint(pale, "#f0ffff", 0.5, 0.85), *dots]),
        Vol(line([(10.6, 9.6), (12, 10.4), (13.4, 9.6)], 0.4, soft=True), wet("#1f4a6a", grain=()), puff=0.6, sink=0.06, tier=0),
    ], dict(iris="#1f8fc0", big=1.4)


@dress("byteDance")
def chick(o):
    f = fluff("#fff6bf", lo="#e8c46a", hi="#ffffff")
    egg = Mat("egg", "#f2f7fb", lo="#b9c6dc", hi="#ffffff", rough=0.4, coat=0.35, sss=0.2, mottle=0.1, grain=(("pores", 0.012),))
    specks = [paint(oval(x, y, r, r * 0.8), "#b49ae0", 0.08, 0.8) for x, y, r in ((6.4, 18, 0.5), (9.2, 20.6, 0.4), (14.6, 18.6, 0.55), (17.8, 17.8, 0.35), (12, 18.2, 0.3), (16.6, 21, 0.4), (7.8, 20, 0.25), (11.4, 21.8, 0.3))]
    return [
        Vol(o.tuft, f, z=0, puff=1, tier=0),
        Vol(o.head, f, z=0, puff=0.8, thick=0.2, tier=0, paint=[paint(sym(oval(16.8, 11.6, 1.2, 0.8)), "#ff9f7a", 0.5, 0.75)]),
        Vol(poly([(9.7, 10.2), (14.3, 10.2), (12, 13.2)], 0.6), shell("#ff8a3a", lo="#d9540f", hi="#ffc08a"), puff=1.3, sink=0.1, tier=0),
        Vol(o.shell, egg, z=0.9, puff=0.8, thick=0.35, bevel=0.35, tier=1, paint=specks),
    ], dict(iris="#7a4a2a", big=1.35)


@dress("morph")
def nautilus(o):
    pearl = shell("#ffe6ea", lo="#e08aa4", hi="#ffffff", film=350, rough=0.2)
    rays = [paint(line([(14.8, 9.6), (14.8 + 9.5 * math.cos(a), 9.6 + 9.5 * math.sin(a))], 1.1), "#ff5f8a", 0.35, 0.85) for a in np.radians(np.arange(-170, 80, 26))]
    keep = oval(15, 9.6, 3.4)
    arm = slick("#ff9db8", lo="#c2486a", hi="#ffe0e8")
    swirl = line([(15.4, 9.8), (14.4, 10.4), (13.6, 9.2), (15, 7.8), (17.2, 8.6), (17.6, 11), (15.4, 13), (12.4, 12), (11, 9), (12.6, 5.6)], 0.42, soft=True)
    return [
        Vol(o.shell, pearl, z=0, puff=0.75, thick=0.3, tier=0, paint=[*rays, paint(keep, "#fff2f4", 0.5)], carve=(groove(swirl, 0.45, 0.45),)),
        Vol(o.arms, arm, z=0.4, puff=1, tier=1),
        Vol(o.hood, arm, z=0.9, puff=0.9, tier=1, paint=[paint(oval(9.6, 14.6, 0.5) + oval(11, 16.4, 0.4) + oval(8.6, 11, 0.4), "#d1406a", 0.15, 0.8)]),
        Vol(line([(3.2, 14.6), (4.4, 15.6), (6, 15.6)], 0.38, soft=True), wet("#6a1f3a", grain=()), puff=0.6, sink=0.05, tier=1),
    ], dict(iris="#c2305f", big=1.3)


@dress("relace")
def spider(o):
    f = plush("#7a68b0", lo="#33265c", hi="#c4b4f0", fur=0.32)
    bands = [paint(sym(oval(x, y, 1.15)), "#ff5f9f", 0.2) for x, y in ((18.8, 6.8), (20.4, 11.1), (20.7, 15.8), (18.2, 19.5))]
    return [
        Vol(o.thread, plastic("#e6e0ff"), z=-0.4, puff=1, tier=-1),
        Vol(o.legs, f, z=-0.3, puff=1, tier=-1, paint=bands),
        Vol(o.body, f, z=0, puff=0.9, tier=0, paint=[paint(sym(oval(15.8, 15.2, 0.9, 0.6)), "#ff7fae", 0.4, 0.7), paint(poly([(12, 7.6), (13.4, 9.2), (12, 10.6), (10.6, 9.2)], 0.3), "#ff5f9f", 0.15)]),
        grin([(10.2, 15.9), (12, 16.9), (13.8, 15.9)]),
        Vol(sym(poly([(12.5, 16.5), (13.2, 16.3), (12.95, 17.4)], 0.1)), bone(), puff=0.8, sink=0.0, tier=0),
        Vol(sym(oval(13.2, 9.9, 0.42) + oval(16.2, 10.6, 0.42)), Mat("bead", "#140d1f", rough=0.12, coat=1), puff=1, sink=0.05, tier=0),
    ], dict(iris="#ff6fb0", big=1.3, mood=chalk("#ffc2e4"))


@dress("ibm")
def bison(o):
    shag = fur("#7a4038", 0.95, lo="#34141a", hi="#c98a76", curl=1.0, clump=0.8, dense=0.9)
    f = fur("#a8604c", lo="#5a2622", hi="#e6b09a", length=0.4)
    return [
        Vol(o.horn, horn("#fff0dc", lo="#8a6a62", grain=(("spokes", 22, 0.08, (18, 5)),)), z=0, puff=1.1, tier=-1, run=4), Vol(o.horn.flip(), horn("#fff0dc", lo="#8a6a62", grain=(("spokes", 22, 0.08, (18, 5)),)), z=0, puff=1.1, tier=-1, run=3),
        Vol(o.face, f, z=0.4, puff=0.85, tier=0, paint=[paint(blob([(9.4, 16.4), (14.6, 16.4), (14.6, 20), (12, 21), (9.4, 20)]), "#e6bfae", 0.5, 0.85)]),
        Vol(blob([(10, 19.8), (14, 19.8), (12, 23.4)]), shag, z=0.6, puff=0.9, tier=0),
        Vol(o.tuft, shag, z=1.0, puff=0.75, tier=1),
        snout(12, 18.2, 1.9, 1.1, tier=1),
    ], dict(iris="#c97a4a", big=1.4, mood=chalk("#ffd2b4"))


@dress("nous")
def goat(o):
    f = fur("#f4f0f8", lo="#a89ab8", hi="#ffffff", length=0.36)
    return [
        Vol(o.horns, horn("#cdb8c4", lo="#6a5268", grain=(("rings", 0.62, 0.13),)), z=-0.2, puff=1.1, tier=-1),
        Vol(o.ears, f, z=-0.4, puff=0.6, thick=0.2, tier=-1),
        Vol(sym(blob([(16.8, 11), (19.2, 11), (20.8, 12.6), (18.4, 12.8), (16.6, 12)])), skin("#ffb4c8"), puff=0.5, sink=0.15, tier=-1),
        Vol(o.beard, fur("#ffffff", 0.7, lo="#b8a8c4", comb=0.9), z=0.2, puff=0.9, tier=-1),
        Vol(o.head, f, z=0.2, puff=0.95, tier=0, paint=[paint(blob([(10.4, 15.4), (13.6, 15.4), (13.8, 18), (12, 19), (10.2, 18)]), "#ffc4cf", 0.5, 0.85)]),
        Vol(sym(oval(12.9, 16.4, 0.36, 0.5)), wet("#7a3a52", grain=()), puff=0.4, sink=0.12, tier=0),
        Vol(oval(12, 7.4, 1.8, 1.4), fluff("#ffffff", lo="#c4b6d0"), puff=0.9, sink=0.3, tier=0),
    ], dict(iris="#ff9a3a", big=1.35)


@dress("inception")
def pufferfish(o):
    s = slick("#35d0bf", lo="#0f7f86", hi="#c8fff0")
    fin = jelly("#ff8a6a", lo="#e0405a", hi="#ffd8b8", clear=0.92, grain=(("spokes", 40, 0.05, (17, 12.4)),))
    belly = blob([(5.4, 13), (12, 14.4), (18.6, 13), (17, 18.4), (12, 20.4), (7, 18.4)])
    dots = [paint(oval(x, y, r), "#0c6a78", 0.12, 0.85) for x, y, r in ((12, 7, 0.8), (9.6, 6.6, 0.45), (14.6, 6.4, 0.5), (12, 9.6, 0.4), (17.4, 8.6, 0.45), (6.6, 8.8, 0.45))]
    return [
        Vol(o.fin, fin, z=-0.4, puff=0.5, thick=0.2, tier=-1, run=5), Vol(o.fin.flip(), fin, z=-0.4, puff=0.5, thick=0.2, tier=-1, run=4),
        Vol(o.spikes, bone("#fff0e6", lo="#e0a890"), z=-0.2, puff=1.1, tier=0),
        Vol(o.body, s, z=0, puff=0.95, tier=0, paint=[paint(belly, "#fffbef", 0.6), *dots]),
        Vol(sum([oval(x, y, 0.42) for x, y in ((8, 17), (16, 17), (9.6, 18.6), (14.4, 18.6), (12, 19.2), (6.6, 14.6), (17.4, 14.6))], Shape()), bone("#fff0e6"), puff=1.8, sink=0.05, tier=0),
        Vol(oval(12, 16, 1.7, 1.25), rubber("#ff8fa4", lo="#d0486a", coat=0.6), puff=0.9, sink=0.2, tier=0, carve=(groove(oval(12, 16.1, 0.75, 0.42), 0.7, 0.4),)),
    ], dict(iris="#ff9a2a", big=1.25)


@dress("ai21")
def mantis(o):
    c = shell("#ffc2e0", lo="#d9609f", hi="#ffffff", sheen=0.4)
    green = shell("#a8f0b8", lo="#3fae7a", hi="#f0fff0")
    return [
        Vol(o.neck, green, z=-0.4, puff=0.9, tier=-1, carve=(groove(sum([box(8, y, 8, 0.24) for y in (17, 19, 21)], Shape()), 0.25, 0.25),)),
        Vol(o.arms, c, z=0, puff=1, tier=-1, paint=[paint(sym(oval(20.6, 13.8, 1.5, 2)), "#ff6fb0", 0.6, 0.8)]),
        Vol(o.feelers, plastic("#d9609f"), z=0, puff=1, tier=0),
        Vol(o.head, c, z=0, puff=0.95, tier=0, paint=[paint(poly([(12, 8), (13.4, 10), (12, 13.8), (10.6, 10)], 0.5), "#a8f0b8", 0.4, 0.9)]),
        grin([(11, 12.4), (12, 12.9), (13, 12.4)], 0.32, "#a02a6a"),
    ], dict(iris="#ff4f9f", big=1.55)


@dress("reka")
def anglerfish(o):
    s = slick("#2f8f9f", lo="#123f5c", hi="#8fe6dc", mottle=0.32, cell=2.6)
    fin = jelly("#3fb8b8", lo="#1a5a7a", clear=0.95, grain=(("fibre", 0.05),))
    fangs = poly([(2.4, 13), (5.4, 13), (4.2, 16.4)], 0.2) + poly([(5.5, 13), (8.9, 13), (7.4, 16.8)], 0.2) + poly([(9.1, 13), (12.2, 13.4), (10.8, 16.5)], 0.2) + poly([(4.8, 19), (6.8, 19.2), (5.8, 16.7)], 0.2) + poly([(8.2, 19), (10.2, 18.8), (9.2, 16.6)], 0.2)
    return [
        Vol(o.tail, fin, z=-0.4, puff=0.5, thick=0.3, tier=0),
        Vol(o.body, s, z=0, puff=0.8, thick=0.2, tier=0, paint=[paint(blob([(3, 18.6), (9, 19.6), (15, 18.4), (12, 22), (5, 22)]), "#bff0dc", 0.6, 0.7), paint(oval(15, 9.6, 0.5) + oval(16.4, 12, 0.4) + oval(15.4, 16.6, 0.5), "#6ffff0", 0.12, 0.9, glow=0.7)]),
        Vol(blob([(1.6, 13.4), (6, 12.9), (12.6, 13.4), (13, 16), (10, 18.6), (4, 18.8), (1.6, 17)]) & o.body, wet("#1c0a24", grain=()), puff=0.25, thick=0.2, sink=0.12, tier=0),
        Vol(fangs, bone(), puff=0.9, sink=0.0, tier=0),
        Vol(blob([(12.6, 15.6), (15.6, 14.8), (17, 16.4), (14.6, 18)]), fin, puff=0.5, sink=0.1, tier=0),
        Vol(o.rod, s, z=0.8, puff=1, tier=0),
        Vol(o.bulb + oval(3.7, 4.4, 2), lamp("#a8fff0", 1.0, lo="#3fe0d0", hi="#ffffff"), z=1, puff=1, tier=1, run=1),
    ], dict(iris="#6ffff0", big=1.4)


@dress("perceptron")
def ant(o):
    c = chitin("#35c49a", lo="#0a5a5c", hi="#d8ffd0", film=420)
    dark = chitin("#1f7a78", lo="#07323e", hi="#8fe6d0")
    return [
        Vol(o.feelers, dark, z=-0.2, puff=1, tier=0),
        Vol(o.jaws, dark, z=0.4, puff=1.1, tier=0),
        Vol(o.head, c, z=0, puff=0.8, thick=0.3, tier=0, carve=(groove(line([(9.4, 14.8), (12, 15.6), (14.6, 14.8)], 0.42, soft=True), 0.45, 0.35), groove(line([(12, 6.2), (12, 9.4)], 0.3), 0.25, 0.3))),
    ], dict(iris="#ff7a5a", big=1.2)


@dress("reflection")
def seal(o):
    s = slick("#c4cfe6", lo="#6f7fa8", hi="#ffffff", grain=())
    dots = [paint(oval(x, y, r, r * 0.85), "#6a7aa4", 0.15, 0.75) for x, y, r in ((9.6, 3.6, 0.5), (14.4, 3.4, 0.45), (12.2, 2.8, 0.35), (8, 14.6, 0.55), (16.2, 14, 0.5), (15.4, 16.8, 0.4), (8.6, 17.6, 0.45), (16.4, 19.6, 0.5), (7.4, 20.4, 0.4))]
    hairs = sym(line([(14.8, 10), (17.4, 9.6), (19.6, 10.4)], 0.22, soft=True) + line([(14.6, 10.8), (17, 11.2), (18.8, 12.6)], 0.22, soft=True))
    f1 = Vol(o.fin, s, z=0.4, puff=0.8, tier=1, run=4)
    return [
        Vol(o.body, s, z=0, puff=0.8, thick=0.2, tier=0, paint=[*dots, paint(blob([(9.6, 14), (14.4, 14), (15, 20), (12, 22.4), (9, 20)]), "#ffffff", 0.8, 0.85)]),
        f1, Vol(o.fin.flip(), s, z=0.4, puff=0.8, tier=1, run=3),
        Vol(sym(oval(13.7, 10.3, 1.9, 1.5)), plush("#ffffff", lo="#c4cde4"), puff=0.85, sink=0.3, tier=0),
        Vol(hairs, plastic("#ffffff"), z=3.0, puff=1, tier=0),
        snout(12, 8.6, 1.7, 1.1, "#2a2f4a", tier=1),
    ], dict(iris="#4a6fd0", big=1.4)


@dress("ling")
def rooster(o):
    red = skin("#ff3040", lo="#a80a26", hi="#ff9a8a", coat=0.4, rough=0.35)
    f = feather("#ff7a5a", 1.8, lo="#c42f22", hi="#ffd8c0")
    ruff = paint(poly([(0, 18.6), (24, 18.6), (24, 25), (0, 25)], 1), "#fff0dc", 0.9, 0.8)
    return [
        Vol(o.comb, red, z=0, puff=0.9, thick=0.2, tier=-1),
        Vol(o.head, f, z=0, puff=0.6, thick=0.5, bevel=1.4, tier=0, paint=[ruff, paint(sym(oval(15.7, 11, 2.3)), "#fff4e8", 0.4, 0.9)]),
        Vol(o.wattle, red, puff=1.1, sink=0.3, tier=1),
        Vol(poly([(9.6, 11.8), (14.4, 11.8), (12, 15.8)], 0.6), shell("#ffb86a", lo="#e0702a", hi="#fff0c8"), puff=1.4, sink=0.2, tier=1),
    ], dict(iris="#a8202a", big=1.25)


@dress("appleIntelligence")
def joey(o):
    f = fur("#f0a868", lo="#a8602c", hi="#ffe2bd", length=0.32)
    denim = cloth("#4f7bea", lo="#23408f", hi="#a9c4ff", grain=(("weave", 0.26, 0.05),))
    dash = lambda y: [paint(box(x, y, 0.95, 0.3, 0.12), "#ffd98a", 0.05, bump=0.07) for x in np.arange(3.4, 20, 1.62)]
    left, right = o.paws & box(0, 0, 12, 24), o.paws & box(12, 0, 12, 24)
    return [
        Vol(o.ears, f, z=-0.9, puff=0.6, thick=0.4, tier=-1),
        Vol(sym(blob([(16.2, 6), (17, 3.6), (19.1, 1.9), (19.8, 2.6), (19.3, 4.7), (17.6, 6.6)])), skin("#ffb6a6", lo="#d9705f"), puff=0.4, sink=0.35, tier=-1),
        Vol(o.head, f, z=0, puff=0.8, thick=0.3, bevel=1.2, tier=0, paint=[paint(blob([(9.7, 11.6), (12, 10.6), (14.3, 11.6), (14.6, 16), (12, 18), (9.4, 16)]), "#fff3e2", 0.7), paint(sym(oval(16.2, 11.4, 1.1, 0.8)), "#ff9a7a", 0.6, 0.6)]),
        snout(12, 12.4, 1.65, 1.1, tier=0),
        Vol(line([(10.7, 14.5), (12, 15), (13.3, 14.5)], 0.34, soft=True), wet("#3a2430"), puff=0.5, sink=0.02, tier=0),
        Vol(o.pocket, denim, z=1.0, puff=0.4, thick=0.7, bevel=0.6, tier=1, run=4, carve=(groove(o.hem, 0.3, 0.35),), paint=[*dash(17.35), *dash(19.55)]),
        Vol(left, f, z=1.7, puff=1, thick=0.2, tier=2, run=6), Vol(right, f, z=1.7, puff=1, thick=0.2, tier=2, run=7),
    ], dict(iris="#8a4a1e", big=1.25)
