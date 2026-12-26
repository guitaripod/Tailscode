"""The chess set: six pieces turned on a lathe, each with a face, standing in four armies."""
from pencil import *


def skirt(top, wide, waist):
    """The hollow curve a lathe leaves between a collar and a foot."""
    side = [(MID + waist, top), (MID + waist + 0.3, top + 1.6), (MID + wide - 2.4, 20.2), (MID + wide - 1.0, 21.6)]
    return blob(side + [(2 * MID - x, y) for x, y in reversed(side)], 0.14)


def foot(top=17.4, wide=8.4, waist=4.4, collar=5.8):
    """What every piece stands on: a collar, a hollow skirt and a heavy round foot."""
    return box(MID - collar, top, 2 * collar, 1.9, 0.95) + skirt(top + 0.8, wide, waist) + box(MID - wide, 20.4, 2 * wide, 3.1, 1.5)


def king():
    """A bearded head under a flared crown with its cross."""
    cross = box(11, 0.1, 2, 4.8, 0.45) + box(9.5, 1.1, 5, 1.9, 0.45)
    crown = blob([(5.2, 8.6), (3.5, 5.6), (6.2, 3.7), (12, 4.9), (17.8, 3.7), (20.5, 5.6), (18.8, 8.6), (12, 9.2)], 0.16)
    band = line([(5.4, 8.8), (12, 9.4), (18.6, 8.8)], 1.7, soft=True)
    gems = oval(12, 6.8, 1.0) + sym(oval(16.4, 6.2, 0.75))
    face = blob([(6.4, 10.3), (12, 10.7), (17.6, 10.3), (18.8, 13.6), (17.2, 17.6), (12, 20.8), (6.8, 17.6), (5.2, 13.6)], 0.2)
    tache = sym(blob([(12.2, 15.7), (13.6, 14.9), (15.8, 15.9), (18.2, 15.5), (17, 17.3), (14.2, 17.3), (12.2, 16.7)]))
    base = foot(18.6, 8.8, 5.4, 6.8)
    head = over(crown + band - gems, face, 0.55) - (rim(tache, 0.4) - tache)
    return [cross - rim(crown, 0.45), head, base - rim(face, 0.7)], [(9.0, 12.7, 1.35), (15.0, 12.7, 1.35)]


def queen():
    """A slender head in a coronet of five pearls."""
    tips = [(3, 4.4), (7.3, 2.9), (12, 2.4), (16.7, 2.9), (21, 4.4)]
    dips = [(6.3, 6.6), (9.8, 6.0), (14.2, 6.0), (17.7, 6.6)]
    ring = [(5.4, 10.2, 0.6)] + [p for pair in zip(tips, dips + [None]) for p in pair if p] + [(18.6, 10.2, 0.6)]
    coronet = poly(ring, 0.35)
    pearls = sum([oval(x, y - 0.4, 1.25 if x != 12 else 1.6) for x, y in tips], Shape())
    band = line([(5.6, 9.4), (12, 9.9), (18.4, 9.4)], 1.6, soft=True)
    gem = poly([(12, 6.6), (13.1, 8), (12, 9.4), (10.9, 8)], 0.15)
    face = blob([(6.3, 11), (12, 11.4), (17.7, 11), (18.1, 14), (16, 17.1), (12, 18.8), (8, 17.1), (5.9, 14)], 0.2)
    lips = blob([(12, 16.0), (12.8, 15.7), (13.5, 16.2), (12, 17.3), (10.5, 16.2), (11.2, 15.7)])
    base = foot(18.0, 8.4, 4.2, 6.0)
    crown = (coronet + band) - gem
    return [over(crown + pearls, face, 0.55) - lips, base - rim(face, 0.7)], [(9.3, 13.6, 1.4, 1.5), (14.7, 13.6, 1.4, 1.5)]


def rook():
    """A tower that looks out from under its battlements."""
    wall = box(3.4, 1.4, 17.2, 6.4, 0.7) - box(7.3, 0, 2.3, 4.2, 0.3) - box(14.4, 0, 2.3, 4.2, 0.3)
    drum = poly([(5.4, 8.5, 0.6), (18.6, 8.5, 0.6), (17.8, 18, 0.8), (6.2, 18, 0.8)])
    gate = poly([(9.7, 19), (9.7, 15.8, 2), (12, 14, 1.6), (14.3, 15.8, 2), (14.3, 19)], 0.1)
    bars = box(11.55, 13, 0.9, 6)
    base = box(5, 18.7, 14, 2.4, 0.8) + box(3.2, 20.4, 17.6, 3.1, 1.5)
    return [wall, drum - (gate - bars), base], [(8.9, 11.7, 1.5), (15.1, 11.7, 1.5)]


def bishop():
    """A mitre with its slanting cut and a bead on top."""
    bead = oval(12, 2, 1.75)
    mitre = blob([(12, 3.9), (15.8, 6.6), (18.5, 11), (17.6, 15.4), (12, 17.2), (6.4, 15.4), (5.5, 11), (8.2, 6.6)], 0.19)
    cut = line([(19.4, 4.6), (14.3, 8.4)], 1.15)
    mouth = line([(10.6, 14.6), (12, 15.1), (13.4, 14.6)], 0.8, soft=True)
    base = foot(17.5, 8.3, 4.2, 6.2)
    return [bead - rim(mitre, 0.45), mitre - cut - mouth, base - rim(mitre, 0.7)], [(9.2, 11.6, 1.5), (14.8, 11.6, 1.5)]


def knight():
    """A horse's head from the side, its mane blown back."""
    head = blob([(12.8, 1.2), (13.9, 4.2), (17.2, 6.6), (18.8, 11), (18.9, 15.4), (18.2, 19.4), (12, 19.8), (7.6, 19.4), (8.4, 17.2), (11.2, 14.8), (9.2, 14.4), (6.4, 16), (3.4, 16.4), (1.7, 14.2), (2.6, 11.4), (6, 7.8), (8.6, 4.6), (11.2, 3.6)], 0.17)
    mane = poly([(14.4, 1.6, 0.6), (18.4, 2.4, 1), (17.8, 4, 0.5), (21.4, 6, 1), (20.6, 7.8, 0.5), (23, 10.8, 1), (21.6, 12.2, 0.5), (22.8, 16, 1), (20, 18.6, 0.8), (19.4, 11, 2), (17, 5.8, 2)], 0.5)
    nostril = oval(3.9, 13.2, 0.62, 0.5)
    mouth = line([(2.4, 15.4), (5, 14.9), (6.8, 13.8)], 0.7, soft=True)
    base = box(5.4, 19.2, 14.2, 2.2, 0.9) + box(3.6, 20.4, 17.2, 3.1, 1.5)
    return [head - nostril - mouth - rim(base, 0.6), mane - rim(head, 0.6), base], [(9.7, 8.8, 1.65)]


def pawn():
    """The smallest: a round head on a short skirt."""
    head = oval(12, 9.2, 6.9)
    smile = line([(10.2, 12.4), (12, 13.2), (13.8, 12.4)], 0.8, soft=True)
    base = foot(16.4, 8.0, 4.0, 5.6)
    return [head - smile, base - rim(head, 0.7)], [(9.2, 9.0, 1.6), (14.8, 9.0, 1.6)]


PIECES = {"King": king, "Queen": queen, "Rook": rook, "Bishop": bishop, "Knight": knight, "Pawn": pawn}
ARMIES = ("ivory", "onyx", "jade", "ruby")
CHESS = {army + piece: make for army in ARMIES for piece, make in PIECES.items()}
