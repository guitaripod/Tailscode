"""The chess set: four armies, each cut from a stone of its own, bound in a metal and lit from inside by a gem."""
from dataclasses import dataclass

from chess import ARMIES, skirt
from clay import *
from dress import chalk, dress
from pencil import *


@dataclass
class Army:
    """What an army is cut from. `stone` is its body, `metal` its bands and crowns, `gem` what glows in them, `hair`
    its beards and manes, `cloth` the velvet in a crown, `flush` what is painted on a cheek, `lips` on a mouth and `line` what is inlaid."""
    stone: object
    metal: object
    gem: object
    hair: object
    cloth: object
    flush: str
    lips: str
    line: str
    glow: float
    eyes: dict


def polished(col, **kw):
    return Mat("polished", col, **{**dict(rough=0.2, coat=0.8, haze=0.24, sss=0.3, mottle=0.16, cell=4.0, grain=(("veins", 2.6, 0.5),)), **kw})


STONES = {
    "ivory": Army(
        polished("#f4eefc", lo="#a897cc", hi="#ffffff", sss=0.4), brass("#ffbfae", lo="#a9566a", hi="#fff2ea", rough=0.2),
        lamp("#b56bff", 0.9, lo="#7a2fe0", hi="#efd9ff"), fur("#efe6ff", 0.75, lo="#9a86c8", hi="#ffffff", comb=0.8, clump=0.7),
        felt("#7d47e8", lo="#35128a", hi="#c6a6ff"), "#ff8fc4", "#ff7ab8", "#b06cff", 0.3, dict(iris="#8f4bff", big=1.28)),
    "onyx": Army(
        polished("#4a389c", lo="#130b33", hi="#a893ff", rough=0.24, sss=0.0, metal=0.3, film=430, mottle=0.3, grain=(("veins", 2.2, -0.75),)),
        steel("#e2e4ff", lo="#7276b4", hi="#ffffff"), lamp("#a07dff", 1.3, lo="#6a3cff", hi="#efe6ff"),
        fur("#7a5cff", 0.75, lo="#2a1480", hi="#d8ccff", comb=0.8, clump=0.7), felt("#2b1d6e", lo="#0d0730", hi="#7f66ff"),
        "#b493ff", "#e08cff", "#8f63ff", 0.7, dict(iris="#c9b2ff", big=1.3, pupil=0.4, mood=chalk("#e6dcff"))),
    "jade": Army(
        polished("#2fce8c", lo="#07664a", hi="#c2ffe2", sss=0.6), brass("#ffe0b4", lo="#a8743a", hi="#fffaf0", rough=0.22),
        lamp("#5dffb0", 0.9, lo="#12c07a", hi="#e6fff2"), fur("#17b884", 0.75, lo="#056048", hi="#a4ffd4", comb=0.8, clump=0.7),
        felt("#0c7a58", lo="#033528", hi="#66e8b4"), "#a6ffd8", "#ff9c86", "#8dffc6", 0.2, dict(iris="#0fae74", big=1.28)),
    "ruby": Army(
        polished("#f02a5c", lo="#6e0428", hi="#ffb3c6", rough=0.2, sss=0.45), steel("#c9b4d2", lo="#5f4870", hi="#ffffff", rough=0.24),
        lamp("#ff9ab4", 1.1, lo="#ff3f78", hi="#fff0f4"), fur("#a3204f", 0.75, lo="#4a0a22", hi="#ff9ab6", comb=0.8, clump=0.7),
        felt("#6a1240", lo="#2a0618", hi="#e0689a"), "#ff9fb6", "#ffd0dc", "#ff86a4", 0.3, dict(iris="#ff8fae", big=1.3, pupil=0.42, mood=chalk("#ffe0e8"))),
}


def inlaid(a, shape, inlay, z, run=None, tier=0):
    """A foot of stone with a line let into it that glows a little."""
    return Vol(shape, a.stone, z=z, puff=0.9, thick=0.9, bevel=1.3, tier=tier, run=run, paint=[paint(inlay, a.line, 0.06, 1, glow=a.glow)], carve=(groove(rim(inlay, 0.14), 0.22, 0.2),))


def base(a, top, wide, waist, collar):
    """The foot every piece stands on: stone, with a metal collar and a gem on its front."""
    inlay = line([(MID - wide + 0.7, 21.75), (MID, 22.3), (MID + wide - 0.7, 21.75)], 0.5, soft=True)
    return [
        Vol(skirt(top + 0.4, wide, waist), a.stone, z=-0.6, puff=0.9, tier=0),
        inlaid(a, box(MID - wide, 20.4, 2 * wide, 3.1, 1.5), inlay, 0.2),
        Vol(box(MID - collar, top, 2 * collar, 1.9, 0.95), a.metal, z=0.4, puff=0.9, thick=0.4, bevel=0.7, tier=0),
    ]


def cheeks(a, x, y, r=1.3):
    return paint(sym(oval(x, y, r, r * 0.7)), a.flush, 0.7, 0.5)


def king(o, a):
    beard = blob([(5.4, 13.6), (7.4, 15.6), (12, 15), (16.6, 15.6), (18.6, 13.6), (18.2, 17), (15.4, 19.6), (12, 21.6), (8.6, 19.6), (5.8, 17)], 0.18)
    tache = blob([(12.1, 15.7), (13.6, 14.8), (15.8, 15.8), (18.4, 15.2), (17, 17.3), (14.2, 17.3), (12.1, 16.7)])
    points = sym(line([(12.9, 5.2), (17.8, 4.2), (20, 5.8)], 0.8, soft=True))
    arches = line([(12, 4.4), (12, 9)], 1.5) + sym(line([(17.6, 3.9), (16.2, 8.8)], 1.1, soft=True))
    return base(a, 18.6, 8.8, 5.4, 6.8) + [
        Vol(o.face, a.stone, z=1.4, puff=0.85, tier=1, run=2, paint=[cheeks(a, 16.6, 14.3)]),
        Vol(oval(12, 14.2, 1.15, 0.95), a.stone, puff=1.1, sink=0.2, tier=1, run=2),
        Vol(beard, a.hair, z=2.0, puff=0.75, tier=1.2, run=4),
        Vol(sym(tache), a.hair(col=a.hair.hi, lo=a.hair.col, fur=0.4), z=4.2, puff=1.0, tier=1.4, run=3),
        Vol(o.crown, a.cloth, z=2.2, puff=0.85, tier=2, run=1),
        Vol(arches & rim(o.crown, 0.2), a.metal, puff=0.6, thick=0.3, bevel=0.4, sink=0.2, tier=2, run=1),
        Vol(points, a.metal, puff=0.8, sink=0.3, tier=2, run=1),
        Vol(line([(5.4, 8.8), (12, 9.5), (18.6, 8.8)], 1.9, soft=True), a.metal, puff=0.5, thick=0.5, bevel=0.5, sink=0.1, tier=2, run=1),
        Vol(oval(12, 6.8, 1.05), a.gem, puff=1, sink=0.1, tier=2, run=1),
        Vol(sym(oval(16.7, 6.3, 0.7)), a.gem, puff=1, sink=0.1, tier=2, run=1),
        Vol(sum([oval(x, 9.2 - abs(x - 12) * 0.06, 0.42) for x in (7.2, 9.6, 12, 14.4, 16.8)], Shape()), a.gem, puff=1, sink=0.02, tier=2, run=1),
        Vol(o.cross, a.metal, z=3.0, puff=0.5, thick=0.7, bevel=0.5, tier=2, run=0),
        Vol(oval(12, 2.05, 0.62), a.gem, puff=1, sink=0.05, tier=2, run=0),
    ]


def queen(o, a):
    pearl = bone("#fff4fb", lo="#c9a8d8", hi="#ffffff", rough=0.12, coat=1.0, film=360)
    hair = blob([(6.4, 9.4), (12, 8.6), (17.6, 9.4), (20, 13), (20.4, 17.2), (18.2, 19.4), (15.6, 17.6), (8.4, 17.6), (5.8, 19.4), (3.6, 17.2), (4, 13)], 0.2)
    return base(a, 18.0, 8.4, 4.2, 6.0) + [
        Vol(hair, a.hair, z=-0.4, puff=0.6, tier=1, run=1),
        Vol(o.face, a.stone, z=1.2, puff=0.8, tier=2, paint=[cheeks(a, 16.0, 15.2, 1.2)]),
        Vol(oval(12, 14.9, 0.7, 0.6), a.stone, puff=1.1, sink=0.15, tier=2),
        Vol(o.lips, wet(a.lips, hi="#ffffff", grain=()), puff=0.7, sink=0.08, tier=2),
        Vol(o.coronet, a.metal, z=1.8, puff=0.45, thick=0.7, bevel=0.5, tier=3, run=1),
        Vol(line([(5.6, 9.4), (12, 10), (18.4, 9.4)], 1.7, soft=True), a.metal, puff=0.5, thick=0.5, bevel=0.5, sink=0.1, tier=3),
        Vol(o.gem, a.gem, puff=0.8, thick=0.2, bevel=0.3, sink=0.05, tier=3),
        Vol(sym(oval(16.4, 7.6, 0.6)), a.gem, puff=1, sink=0.05, tier=3),
        Vol(sum([oval(x, 9.7 - abs(x - 12) * 0.07, 0.4) for x in (7.2, 9.6, 12, 14.4, 16.8)], Shape()), pearl, puff=1, sink=0.02, tier=3),
        Vol(o.pearls, pearl, z=2.4, puff=1, tier=3),
    ]


def rook(o, a):
    joints = line([(5, 11), (19, 11)], 0.3) + line([(5, 14.6), (19, 14.6)], 0.3) + sum([line([(x, p), (x, q)], 0.3) for x, p, q in ((12, 8, 11), (7, 11, 14.6), (17, 11, 14.6), (8.6, 14.6, 18), (15.4, 14.6, 18))], Shape())
    blocks = line([(3, 4.9), (21, 4.9)], 0.3) + sum([line([(x, 4.9), (x, 8)], 0.3) for x in (6.6, 12, 17.4)], Shape())
    gate = poly([(9.8, 18), (9.8, 15.8, 2), (12, 14.2, 1.6), (14.2, 15.8, 2), (14.2, 18)], 0.1)
    bars = sum([box(x, 13.6, 0.5, 5) for x in (10.5, 11.75, 13.0)], Shape()) + box(9.6, 15.9, 4.8, 0.45)
    inlay = line([(4, 21.75), (12, 22.3), (20, 21.75)], 0.5, soft=True)
    slots = sum([box(x, 2.9, 0.75, 1.5, 0.35) for x in (5.0, 11.63, 18.25)], Shape())
    return [
        Vol(box(5, 18.2, 14, 2.9, 0.8), a.stone, z=-0.2, puff=0.35, thick=1.2, bevel=0.7, tier=0),
        inlaid(a, box(3.2, 20.4, 17.6, 3.1, 1.5), inlay, 0.4),
        Vol(box(4.8, 18.0, 14.4, 1.3, 0.6), a.metal, z=1.2, puff=0.6, thick=0.6, bevel=0.5, tier=0),
        Vol(o.drum, a.stone, z=0.4, puff=0.75, thick=0.5, bevel=0.8, tier=1, carve=(groove(joints, 0.22, 0.3),), paint=[cheeks(a, 16.6, 13.6, 1.1)]),
        Vol(gate, a.gem, puff=0.2, sink=0.12, tier=1),
        Vol(rim(gate, 0.45) - gate, a.metal, puff=0.6, thick=0.3, bevel=0.3, sink=0.05, tier=1),
        Vol(bars & gate, a.metal, puff=0.6, thick=0.2, bevel=0.2, sink=0.0, tier=1),
        Vol(o.wall, a.stone, z=1.6, puff=0.4, thick=1.3, bevel=0.6, tier=2, carve=(groove(blocks, 0.25, 0.3),)),
        Vol(slots, a.gem, puff=0.3, sink=0.08, tier=2),
        Vol(box(3.7, 6.7, 16.6, 1.2, 0.5), a.metal, puff=0.5, thick=0.5, bevel=0.4, sink=0.1, tier=2),
    ]


def bishop(o, a):
    spine = line([(12, 3.6), (12, 9.4)], 1.5)
    hem = line([(5.8, 13.6), (12, 15.9), (18.2, 13.6)], 1.2, soft=True) & o.mitre
    return base(a, 17.5, 8.3, 4.2, 6.2) + [
        Vol(o.mitre - o.cut, a.stone, z=1.0, puff=0.95, tier=1, paint=[cheeks(a, 16.4, 13.5)], carve=(groove(line([(10.6, 14.4), (12, 14.9), (13.4, 14.4)], 0.5, soft=True), 0.3, 0.3),)),
        Vol(line([(18.4, 5.4), (14.4, 8.4)], 0.9) & rim(o.mitre, 0.1), a.gem, z=2.2, puff=0.4, tier=1),
        Vol((rim(o.cut, 0.5) - o.cut) & o.mitre, a.metal, puff=0.6, thick=0.3, bevel=0.3, sink=0.1, tier=1),
        Vol(poly([(12, 5.8), (13.2, 7.4), (12, 9), (10.8, 7.4)], 0.2), a.gem, puff=0.8, thick=0.2, bevel=0.3, sink=0.05, tier=1),
        Vol(poly([(12, 5.1), (13.8, 7.4), (12, 9.7), (10.2, 7.4)], 0.2) - poly([(12, 5.8), (13.2, 7.4), (12, 9), (10.8, 7.4)], 0.2), a.metal, puff=0.6, thick=0.3, bevel=0.3, sink=0.1, tier=1),
        Vol(o.bead, a.metal, z=1.6, puff=1, tier=2, run=0),
        Vol(oval(12, 2, 0.75), a.gem, puff=1, sink=0.05, tier=2, run=0),
    ]


def knight(o, a):
    strap = line([(6.2, 7.6), (6.6, 11), (8.6, 14.6)], 0.9, soft=True) + line([(6.6, 10.6), (13, 11.6), (16.8, 8)], 0.8, soft=True)
    brow = line([(8.8, 4.8), (12.6, 7), (14.4, 11.6)], 0.8, soft=True)
    inlay = line([(4.4, 21.75), (12, 22.3), (20.1, 21.75)], 0.5, soft=True)
    lock = blob([(12.6, 2.6), (13.8, 5), (12, 7.2), (9.8, 7.4), (10.6, 5)], 0.18)
    return [
        Vol(o.mane, a.hair, z=-0.6, puff=0.9, tier=0, run=3),
        Vol(box(5.4, 18.8, 14.2, 2.6, 0.9), a.metal, z=-0.2, puff=0.5, thick=0.9, bevel=0.7, tier=1),
        inlaid(a, box(3.6, 20.4, 17.2, 3.1, 1.5), inlay, 0.4, tier=1),
        Vol(o.head, a.stone, z=0.2, puff=0.8, thick=0.3, bevel=0.8, tier=2, run=0, paint=[paint(oval(8.4, 12.2, 1.3, 0.9), a.flush, 0.7, 0.45)], carve=(
            groove(o.nostril, 0.6, 0.3), groove(line([(2.4, 15.2), (5, 14.7), (6.8, 13.6)], 0.45, soft=True), 0.4, 0.25), groove(line([(12.8, 2.6), (12.4, 4.6)], 0.7), 0.4, 0.5))),
        Vol(strap & o.head, a.metal, puff=0.6, thick=0.25, bevel=0.35, sink=0.12, tier=2, run=0),
        Vol(oval(6.7, 10.8, 0.75) + oval(13.4, 11.6, 0.75), a.gem, puff=1, sink=0.0, tier=2, run=0),
        Vol(lock, a.hair, z=2.4, puff=0.8, tier=2, run=0),
    ]


def pawn(o, a):
    brow = poly([(0, 0), (24, 0), (24, 6.2), (18, 6.4, 6), (12, 5.6, 8), (6, 6.4, 6), (0, 6.2)], 0.1)
    rim_ = line([(5.6, 6.7), (12, 5.7), (18.4, 6.7)], 1.15, soft=True)
    return base(a, 16.4, 8.0, 4.0, 5.6) + [
        Vol(oval(12, 17.35, 1.15), a.metal, z=2.2, puff=0.8, tier=0),
        Vol(oval(12, 17.35, 0.72), a.gem, puff=1, sink=0.05, tier=0),
        Vol(o.head, a.stone, z=1.2, puff=1.0, tier=1, paint=[cheeks(a, 16.4, 11.7, 1.35)], carve=(groove(line([(10.2, 12.3), (12, 13.1), (13.8, 12.3)], 0.5, soft=True), 0.35, 0.3),)),
        Vol(rim(o.head, 0.15) & brow, a.metal, puff=0.25, thick=0.35, bevel=0.5, sink=0.1, drape=1.0, tier=1),
        Vol(rim_ & rim(o.head, 0.5), a.metal, puff=0.7, thick=0.3, bevel=0.4, sink=0.1, drape=1.0, tier=1),
        Vol(oval(12, 6.0, 0.8), a.gem, puff=1, sink=0.0, tier=1),
    ]


def enlist(army, piece, make):
    dress(army + piece)(lambda o: (make(o, STONES[army]), STONES[army].eyes))


for _army in ARMIES:
    for _piece, _make in (("King", king), ("Queen", queen), ("Rook", rook), ("Bishop", bishop), ("Knight", knight), ("Pawn", pawn)):
        enlist(_army, _piece, _make)
