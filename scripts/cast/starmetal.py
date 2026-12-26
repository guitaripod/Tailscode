"""The star metal chess set in one ink: the outlines of `starmetal_plan.py` seen from where the forge's camera stands,
held apart where the pieces float apart, with a slit for the light. Nobody here has a face."""
from pencil import *
from starmetal_plan import ARMIES, AXIS, FEET, HEADS, LEAN, MANE, PIECES, STAR, STEED, ball, bow, down, flare


def lathe(profile):
    """What a turned part covers, its outline given from the bottom up as (radius, height): the outline itself and the
    rounds of it that stand toward the eye."""
    side = [(AXIS + r, down(z)) for r, z in profile]
    solid = poly(side + [(2 * AXIS - x, y) for x, y in reversed(side)])
    for r, z in (profile[0], profile[-1], max(profile)):
        solid = solid + oval(AXIS, down(z), max(0.2, r), max(0.05, r * LEAN))
    return solid


def slit(z, y, wide, tall): return box(AXIS - wide, down(z, y) - tall / 2, 2 * wide, tall, tall / 2)


def foot(name):
    """The plinth, its step, and a hollow stem up to a collar or a low seat."""
    wide, top, neck = FEET[name]
    plinth = lathe([(wide - 0.3, 0), (wide, 0.4), (wide, 1.6), (wide - 0.3, 1.95)])
    step = lathe([(wide - 0.6, 1.9), (wide - 0.5, 2.9), (wide - 1.9, 3.7)])
    if top > 7:
        high = top - 0.95
        stem = lathe(flare((wide - 1.8, 3.4), (neck, high), 2.1, 7) + [(neck, high + 0.2)]) + lathe([(neck + 1.6, high + 0.2), (neck + 1.75, high + 0.75), (neck + 0.8, high + 1.0)])
    else:
        stem = lathe([(wide - 1.9, 3.5), (neck + 0.35, 4.3), (neck + 0.35, top - 0.25), (neck, top)])
    return plinth + step + stem, slit(0.98, wide * 0.5, wide - 2.0, 0.8)


def king():
    """A domed crown under a star of four points."""
    low, high = HEADS["King"]
    x, y, tall, wide = STAR
    points = []
    for k in range(4):
        far, t = (tall, wide)[k % 2] * 1.1, k * math.pi / 2
        points += [(x + far * math.sin(t), y - far * math.cos(t)), (x + 0.86 * math.sin(t + math.pi / 4), y - 0.86 * math.cos(t + math.pi / 4))]
    spring = low + 4.4
    shell = lathe([(2.6, low), (3.4, low + 0.6)] + bow((3.3, low + 1.1), (5.2, low + 3.8), -0.3, 6) + [(5.8, low + 4.0), (5.8, spring)])
    dome = lathe([(4.95, spring - 0.2)] + [(max(0.9, 4.85 * math.cos(t / 6 * 1.38)), spring + (high - spring) * math.sin(t / 6 * 1.38)) for t in range(7)])
    crown, (base, ring) = shell + dome, foot("King")
    return [poly(points, 0.08) - rim(crown, 0.35), crown, base - rim(crown, 0.45), slit(spring - 0.55, 5.0, 3.4, 0.75), ring], []


def queen():
    """An open coronet and the star that stands over it."""
    low, high = HEADS["Queen"]
    top = down(high) - 0.35
    cup = lathe([(2.4, low), (3.75, low + 1.0), (3.6, low + 1.5)] + bow((3.3, low + 1.7), (5.2, high - 2.7), -0.4, 6))
    points = [(5.8, top + 1.0), (8.0, top + 3.5), (9.6, top + 0.7), (10.6, top + 2.9), (12, top), (13.4, top + 2.9), (14.4, top + 0.7), (16.0, top + 3.5), (18.2, top + 1.0), (17.2, top + 5.0), (6.8, top + 5.0)]
    coronet, (base, ring) = cup + poly(points, 0.12), foot("Queen")
    orb = oval(12, down(high + 2.05), 1.35) + oval(12, down(high + 2.05), 2.2, 0.42)
    heart = poly([(12, top + 2.7), (13.1, top + 5.3), (12, top + 7.1), (10.9, top + 5.3)], 0.15)
    return [orb - rim(coronet, 0.3), coronet, base - rim(coronet, 0.45), heart, ring], []


def bishop():
    """A mitre with its slanting cut."""
    low, high = HEADS["Bishop"]
    body = [(2.2, low), (3.0, low + 0.6)] + [
        (4.6 * math.sin(math.pi * (0.205 + 0.795 * t / 9)) ** 0.92 * (1 - 0.16 * t / 9) + 0.12, low + 0.9 + (high - low - 0.9) * t / 9) for t in range(9)] + [(0.5, high)]
    mitre, (base, ring) = lathe(body), foot("Bishop")
    cut = line([(17.6, down(high - 1.0)), (13.3, down(low + 4.0))], 1.0)
    return [oval(12, down(high + 1.35), 1.45) - rim(mitre, 0.3), mitre - cut, base - rim(mitre, 0.45), ring], []


def pawn():
    """A sphere with a belt of light."""
    low, high = HEADS["Pawn"]
    r = (high - low) / 2
    head, (base, ring) = lathe(ball(r, low + r, -62, 90, 12)), foot("Pawn")
    return [head, base - rim(head, 0.45), slit(low + r, r, 3.2, 0.85), ring], []


def rook():
    """A tower with its battlements standing clear of it."""
    low, high = HEADS["Rook"]
    bottom, top = high + 0.35, high + 6.1
    drum = lathe([(4.7, low), (4.95, low + 0.4)] + bow((4.8, low + 0.6), (4.2, high - 0.3), -0.25, 6) + [(4.3, high)])
    wall = lathe([(4.0, bottom), (4.8, bottom + 0.6), (5.95, bottom + 1.9), (6.05, bottom + 2.1), (6.05, top)])
    gap = down(top) - 2
    wall = wall - box(8.0, gap, 2.0, 4.0, 0.2) - box(14.0, gap, 2.0, 4.0, 0.2)
    base, ring = foot("Rook")
    wall, drum = wall, drum - rim(wall, 0.4)
    return [wall, drum, base - rim(drum, 0.45), slit(bottom + 2.5, 6, 4.0, 0.75), box(11.5, down(low + 3.9), 1.0, 2.5, 0.5), ring], []


def knight():
    """A stallion cut from plate, its mane a row of blades."""
    head = poly(STEED, 0.18)
    base, ring = foot("Knight")
    eye = poly([(7.9, 7.1), (10.2, 5.7), (10.5, 6.6), (8.6, 7.7)], 0.15)
    return [head - rim(base, 0.4), *[poly(blade, 0.2) - rim(head, 0.35) for blade in MANE], base, eye, ring], []


MAKE = {"King": king, "Queen": queen, "Rook": rook, "Bishop": bishop, "Knight": knight, "Pawn": pawn}
STARMETAL = {army + piece: MAKE[piece] for army in ARMIES for piece in PIECES}
