"""The origami lanterns as numbers: six animals folded out of paper, every sheet of them a handful of corners and the
triangles between. The flat drawings (`lantern.py`) and the folding in the round (`sculpt/fold.py`) are both made of
these and of nothing else, so an animal in one ink is the animal itself seen from where the camera stands.

A corner is (along, high, deep): along the animal, which looks to the left, above the ground, and away from the plane
it is the same on both sides of. The owl alone looks out of the picture: hers are (aside, high, toward the eye).
"""
import math

GROUND, TILT = 22.3, 9.0
SPAN = 27.0
ANIMALS = ("Dragon", "Crane", "Wolf", "Owl", "Hare", "Koi")
PAPERS = ("indigo", "snow", "rose", "fern")
# The light through each paper, as Core's `LanternPaper.light` has it.
LIGHT = {"indigo": "#5b6bff", "snow": "#ffb04a", "rose": "#ff3f73", "fern": "#2fd673"}

LEAN = math.sin(math.radians(TILT))
RISE = math.cos(math.radians(TILT))


class Sheet:
    """One folded part: its corners in the round, the triangles between them, and which of those show the paper's pale
    reverse side."""

    def __init__(self, corners=(), faces=(), pale=None):
        self.corners, self.faces = list(corners), list(faces)
        self.pale = [False] * len(self.faces) if pale is None else list(pale)

    def __add__(self, other):
        n = len(self.corners)
        return Sheet(self.corners + other.corners, self.faces + [tuple(i + n for i in f) for f in other.faces], self.pale + other.pale)

    def moved(self, to): return Sheet([to(p) for p in self.corners], self.faces, self.pale)

    def mirrored(self, to=lambda p: (p[0], -p[1], p[2])):
        """The same on the other side of the animal."""
        return Sheet([to(p) for p in self.corners], [f[::-1] for f in self.faces], self.pale)

    def reverse(self): return Sheet(self.corners, self.faces, [True] * len(self.faces))


def _placed(p): return (float(p[0]), -float(p[2]) if len(p) > 2 else 0.0, float(p[1]))


def folded(*triangles):
    """A sheet given triangle by triangle, or polygon by polygon, each a fan from its first corner."""
    corners, faces, seen = [], [], {}
    for t in triangles:
        ids = []
        for p in t:
            q = _placed(p)
            if q not in seen:
                seen[q] = len(corners)
                corners.append(q)
            ids.append(seen[q])
        faces += [(ids[0], a, b) for a, b in zip(ids[1:], ids[2:]) if len({ids[0], a, b}) == 3]
    return Sheet(corners, faces)


def shell(*lines, pale=()):
    """The near side of a body: lines of corners from its back round to its belly, folded between one and the next, the
    fold of every other square the other way. The rows named in `pale` show the reverse."""
    whole = Sheet()
    for row, (upper, lower) in enumerate(zip(lines, lines[1:])):
        out = []
        for i in range(len(upper) - 1):
            a, b, c, d = upper[i], upper[i + 1], lower[i + 1], lower[i]
            out += [(a, b, c), (a, c, d)] if (i + row) % 2 else [(a, b, d), (b, c, d)]
        whole = whole + (folded(*out).reverse() if row in pale else folded(*out))
    return whole


def both(sheet): return sheet + sheet.mirrored()


def limb(*steps):
    """A leg or a horn: at each step where it is, and how far it reaches forward, back and to its sides."""
    rings = [[(x - f, z, y), (x, z, y + w), (x + b, z, y), (x, z, y - w)] for x, z, y, f, b, w in steps]
    return folded(*[t for a, b in zip(rings, rings[1:]) for i in range(4) for t in (
        (a[i], a[(i + 1) % 4], b[i]), (a[(i + 1) % 4], b[(i + 1) % 4], b[i]))])


def pleated(root, tips, deep=0.5, dip=0.12):
    """A wing or a fin: ribs from the corners of its root to its tips, and a fold the other way between every two, its
    edge drawn in by `dip` there. A root of one corner is a hand the ribs all leave from."""
    n = len(tips)
    root, tips = [[(*p, 0.0)[:3] for p in points] for points in (root, tips)]
    at = lambda t: root[0] if len(root) == 1 else tuple(a + (b - a) * t for a, b in zip(root[0], root[1]))
    out = []
    for i in range(n - 1):
        a, b = tips[i], tips[i + 1]
        p, q, m = at(i / (n - 1)), at((i + 1) / (n - 1)), at((i + 0.5) / (n - 1))
        low = tuple((u + v) / 2 + (w - (u + v) / 2) * dip for u, v, w in zip(a, b, m))
        low = (low[0], low[1], low[2] - deep)
        out += [(p, a, low), (p, low, m), (m, low, q), (q, low, b)] if len(root) > 1 else [(p, a, low), (p, low, b)]
    return folded(*out)


def dragon():
    neck = shell(
        [(-5.2, 19.5), (-2.6, 17.9), (-1.0, 14.4), (0.8, 11.0), (4.0, 7.6), (6.6, 4.2), (9.2, 3.0), (10.4, 4.8), (10.7, 7.4)],
        [(-5.9, 18.3, 1.2), (-3.9, 16.7, 1.4), (-3.0, 13.7, 1.8), (-2.2, 9.9, 3.1), (0.8, 5.9, 3.7), (4.0, 2.9, 3.0), (8.6, 1.6, 1.2), (11.2, 4.2, 0.8), (11.0, 7.4, 0.2)],
        [(-6.4, 17.0), (-5.4, 15.5), (-5.2, 12.9), (-5.9, 9.0), (-3.4, 4.8), (0.8, 1.6), (8.2, 0.5), (12.1, 3.6), (11.3, 7.4)])
    skull = shell(
        [(-4.9, 19.7), (-7.2, 20.5), (-9.5, 19.3), (-11.4, 18.6)],
        [(-5.5, 18.5, 1.3), (-7.4, 19.0, 1.7), (-9.5, 18.4, 1.0), (-11.4, 18.6)],
        [(-6.0, 17.5, 1.0), (-7.6, 17.7, 1.1), (-9.6, 17.3, 0.7), (-11.2, 17.6)],
        [(-6.0, 17.5), (-7.6, 17.9), (-9.6, 17.6), (-11.2, 17.6)])
    jaw = shell(
        [(-6.0, 17.4), (-8.0, 16.7), (-10.2, 15.9)], [(-5.9, 16.8, 1.0), (-8.0, 16.1, 0.8), (-10.2, 15.9)], [(-6.0, 16.3), (-7.8, 15.3), (-10.2, 15.9)])
    spines = folded(
        ((-3.4, 18.6), (-1.2, 19.6), (-2.2, 16.9)), ((-2.0, 16.6), (0.8, 16.8), (-1.0, 14.3)), ((-0.8, 14.0), (2.4, 13.4), (0.4, 11.6)),
        ((6.0, 5.0), (8.8, 5.6), (7.8, 3.6)))
    spade = both(folded(((10.9, 6.9), (9.0, 9.4), (11.0, 8.6, 0.5)), ((9.0, 9.4), (11.3, 12.4), (11.0, 8.6, 0.5)), ((11.3, 12.4), (13.0, 9.2), (11.0, 8.6, 0.5)), ((13.0, 9.2), (10.9, 6.9), (11.0, 8.6, 0.5))))
    horn = limb((-5.9, 19.5, 0.9, 0.7, 0.6, 0.5), (-3.8, 21.6, 1.6, 0.5, 0.4, 0.35), (-0.9, 22.6, 2.2, 0.05, 0.05, 0.05))
    front = limb((-2.6, 9.0, 2.6, 1.6, 1.7, 0.9), (-4.0, 4.8, 3.3, 0.9, 1.1, 0.8), (-4.6, 0.9, 3.2, 0.8, 0.8, 0.8), (-5.4, 0.0, 3.2, 1.7, 1.3, 1.0))
    thigh = folded(
        ((2.6, 7.4, 3.4), (-0.6, 4.6, 4.4), (3.0, 4.0, 5.0)), ((2.6, 7.4, 3.4), (3.0, 4.0, 5.0), (6.2, 4.6, 3.0)), ((6.2, 4.6, 3.0), (3.0, 4.0, 5.0), (5.0, 0.9, 3.6)),
        ((3.0, 4.0, 5.0), (-0.6, 4.6, 4.4), (1.4, 1.2, 4.6)), ((3.0, 4.0, 5.0), (1.4, 1.2, 4.6), (5.0, 0.9, 3.6)))
    foot = limb((3.2, 1.6, 4.0, 1.8, 1.7, 0.7), (1.0, 0.0, 4.2, 3.0, 3.8, 1.0))
    s, w = (0.4, 10.4, 2.0), (3.4, 19.4, 4.6)
    tips = [(9.4, 21.2, 7.6), (12.2, 16.6, 7.8), (11.6, 12.0, 7.0), (8.2, 8.6, 5.2)]
    wing = pleated([w], tips, 0.9, 0.24) + folded((w, tips[-1], (4.4, 8.6, 2.6)), (w, (4.4, 8.6, 2.6), s)) + limb((0.2, 10.6, 2.0, 0.9, 0.8, 0.5), (3.2, 19.8, 4.6, 0.5, 0.6, 0.45), (3.0, 21.4, 4.8, 0.05, 0.05, 0.05))
    return [("near wing", wing), ("body", both(neck + skull + jaw + horn.reverse() + front + thigh + foot) + spines.reverse() + spade.reverse()), ("far wing", wing.mirrored())]


def crane():
    body = shell(
        [(-15.4, 10.0), (-11.6, 17.0), (-6.4, 10.2), (-2.6, 8.4), (0, 10.4), (2.6, 8.4), (6.8, 11.8), (13.8, 18.0)],
        [(-15.4, 10.0), (-12.0, 13.4, 1.4), (-7.3, 8.9, 1.5), (-3.4, 6.2, 2.4), (0, 6.4, 3.4), (3.4, 6.2, 2.4), (7.6, 9.8, 1.3), (13.8, 18.0)],
        [(-15.4, 10.0), (-13.4, 11.3), (-8.4, 7.4), (-4.2, 3.6), (0, 1.0), (4.2, 3.6), (8.8, 8.0), (13.8, 18.0)])
    wing = folded(
        ((-3.0, 6.6, 2.4), (-3.4, 14.2, 5.4), (-0.4, 13.2, 4.0)), ((-3.4, 14.2, 5.4), (3.4, 25.0, 7.6), (-0.4, 13.2, 4.0)), ((-3.0, 6.6, 2.4), (-0.4, 13.2, 4.0), (0.2, 6.6, 3.2)),
        ((-0.4, 13.2, 4.0), (3.4, 25.0, 7.6), (2.4, 13.8, 5.6)), ((-0.4, 13.2, 4.0), (2.4, 13.8, 5.6), (0.2, 6.6, 3.2)),
        ((2.4, 13.8, 5.6), (3.4, 25.0, 7.6), (5.6, 13.6, 4.8)), ((2.4, 13.8, 5.6), (5.6, 13.6, 4.8), (3.2, 6.6, 2.4)), ((2.4, 13.8, 5.6), (3.2, 6.6, 2.4), (0.2, 6.6, 3.2)))
    body.pale = [max(body.corners[i][0] for i in f) < -11 for f in body.faces]
    return [("near wing", wing), ("body", both(body)), ("far wing", wing.mirrored())]


def wolf():
    body = shell(
        [(-0.4, 17.0), (1.7, 13.4), (3.6, 9.6), (5.8, 5.6), (6.6, 2.2), (5.4, 0.2)],
        [(-2.2, 15.8, 1.9), (-1.2, 11.9, 2.9), (0.0, 8.2, 3.3), (2.2, 4.8, 3.7), (4.4, 1.8, 3.0), (5.4, 0.2)],
        [(-4.3, 14.2), (-5.5, 10.8), (-4.6, 7.0), (-2.2, 3.6), (1.0, 0.6), (5.4, 0.2)])
    head = shell(
        [(-0.4, 17.0), (-1.7, 19.3), (-4.1, 20.7), (-6.4, 22.5)], [(-2.2, 15.9, 1.9), (-3.0, 18.0, 1.9), (-4.9, 19.6, 0.9), (-6.4, 22.5)],
        [(-4.2, 14.6), (-4.7, 17.0, 0.9), (-5.7, 19.0, 0.6), (-7.0, 21.9)], [(-4.2, 14.6), (-4.7, 17.0), (-5.7, 19.0), (-7.0, 21.9)])
    jaw = shell([(-4.6, 17.0), (-6.4, 18.6), (-7.9, 20.1)], [(-4.5, 16.2, 1.0), (-6.4, 17.9, 0.6), (-7.9, 20.1)], [(-4.5, 15.2), (-6.7, 17.2), (-7.9, 20.1)])
    ruff = folded(
        ((-4.2, 14.6), (-6.3, 12.4), (-3.2, 12.2, 2.3)), ((-5.2, 12.6), (-6.7, 9.8), (-3.0, 10.0, 2.7)), ((-5.3, 10.2), (-6.1, 7.0), (-2.6, 7.8, 2.8)),
        ((-3.0, 15.0, 1.9), (-3.4, 11.8, 3.2), (-1.4, 13.6, 2.7)), ((-1.9, 14.2, 2.5), (-1.5, 10.8, 3.6), (0.3, 13.0, 2.6)))
    ear = folded(((-1.9, 18.9, 0.7), (1.9, 21.0, 1.5), (-1.7, 17.8, 1.9)), ((-1.7, 17.8, 1.9), (1.9, 21.0, 1.5), (-0.4, 17.2, 0.9)), ((-1.9, 18.9, 0.7), (-0.4, 17.2, 0.9), (1.9, 21.0, 1.5)))
    front = limb((-2.4, 8.4, 2.2, 1.7, 1.9, 0.9), (-3.0, 4.2, 2.3, 0.9, 1.0, 0.8), (-3.2, 0.9, 2.3, 0.8, 0.8, 0.8), (-3.8, 0.0, 2.3, 1.7, 1.2, 1.0))
    thigh = folded(
        ((3.0, 7.4, 3.2), (-0.8, 4.6, 4.2), (2.6, 3.8, 5.0)), ((3.0, 7.4, 3.2), (2.6, 3.8, 5.0), (6.2, 4.0, 2.8)), ((6.2, 4.0, 2.8), (2.6, 3.8, 5.0), (5.4, 0.6, 3.4)),
        ((2.6, 3.8, 5.0), (-0.8, 4.6, 4.2), (0.8, 1.2, 4.6)), ((2.6, 3.8, 5.0), (0.8, 1.2, 4.6), (5.4, 0.6, 3.4)))
    foot = limb((2.6, 1.6, 4.0, 2.0, 2.4, 0.7), (0.6, 0.0, 4.2, 2.8, 4.4, 1.0))
    tail = shell(
        [(4.6, 2.4), (7.6, 3.2), (9.6, 5.2), (10.4, 8.0), (9.8, 11.4)], [(4.8, 1.2, 1.0), (8.6, 1.7, 1.7), (11.0, 4.6, 1.6), (11.6, 7.8, 1.1), (9.8, 11.4)],
        [(5.0, 0.1), (9.6, 0.4), (12.4, 3.8), (12.6, 7.6), (9.8, 11.4)])
    return [("body", both(body + head + jaw + ruff.reverse() + ear + front + thigh + foot)), ("tail", both(tail))]


def owl():
    belly = shell(
        [(0, 0.8, 2.4), (0, 4.6, 4.5), (0, 8.6, 5.2), (0, 12.6, 4.6)], [(1.9, 0.7, 2.2), (3.2, 4.4, 3.9), (3.5, 8.6, 4.3), (3.0, 12.6, 3.8)],
        [(3.1, 1.3, 0.5), (5.5, 4.6, 1.4), (6.2, 8.8, 1.6), (5.6, 12.6, 1.4)], [(3.0, 1.4, -1.5), (5.2, 4.8, -2.2), (5.8, 8.8, -2.4), (5.0, 12.6, -2.0)])
    hub, rim = (2.9, 15.0, 2.3), [(0, 15.6, 5.6), (0, 17.9, 4.8), (2.6, 18.6, 5.0), (5.4, 17.6, 3.2), (6.4, 15.2, 2.6), (5.2, 12.8, 3.4), (2.5, 11.6, 4.7), (0, 12.6, 5.0)]
    face = folded(*[(a, b, hub) for a, b in zip(rim, rim[1:] + rim[:1])])
    beak = folded(((0, 15.8, 5.4), (0.95, 14.6, 5.0), (0, 14.4, 6.7)), ((0.95, 14.6, 5.0), (0, 12.6, 6.0), (0, 14.4, 6.7)))
    crown = folded(
        ((0, 17.9, 4.8), (0, 19.2, 0.8), (2.6, 18.6, 5.0)), ((2.6, 18.6, 5.0), (0, 19.2, 0.8), (4.6, 18.4, 0.4)), ((2.6, 18.6, 5.0), (4.6, 18.4, 0.4), (5.4, 17.6, 3.2)),
        ((5.4, 17.6, 3.2), (4.6, 18.4, 0.4), (6.3, 15.4, -0.4)), ((5.4, 17.6, 3.2), (6.3, 15.4, -0.4), (6.4, 15.2, 2.6)), ((6.4, 15.2, 2.6), (6.3, 15.4, -0.4), (5.4, 12.6, -0.4)), ((6.4, 15.2, 2.6), (5.4, 12.6, -0.4), (5.2, 12.8, 3.4)))
    tuft = folded(((2.4, 18.5, 4.9), (7.0, 22.2, 2.8), (4.6, 17.9, 4.2)), ((4.6, 17.9, 4.2), (7.0, 22.2, 2.8), (5.7, 17.2, 2.9)), ((2.4, 18.5, 4.9), (4.4, 18.6, 1.0), (7.0, 22.2, 2.8)), ((5.7, 17.2, 2.9), (7.0, 22.2, 2.8), (4.4, 18.6, 1.0)))
    foot = limb((1.9, 1.4, 3.2, 1.1, 1.1, 0.9), (1.9, 0.0, 4.0, 1.5, 1.5, 1.3))
    tail = folded(((0, 3.0, 1.0), (2.6, 2.6, 0.6), (0, -0.3, 0.2)), ((2.6, 2.6, 0.6), (2.2, -0.1, 0.0), (0, -0.3, 0.2)))
    wing = pleated([(5.2, 13.0, 2.8)], [(3.9, 3.0, 4.2), (5.4, 1.4, 3.6), (7.2, 1.9, 2.8), (8.7, 3.9, 1.8), (9.4, 6.8, 0.8), (7.6, 12.2, -0.2)], 0.7, 0.12)
    other = lambda sheet: sheet.mirrored(lambda p: (-p[0], p[1], p[2]))
    whole = lambda sheet: sheet + other(sheet)
    return [("left wing", other(wing)), ("right wing", wing), ("head", whole(face.reverse() + beak + crown + tuft)), ("body", whole(belly + foot + tail))]


def hare():
    body = shell(
        [(-1.2, 12.6), (1.0, 10.6), (4.2, 9.6), (7.6, 7.0), (9.0, 3.4), (8.2, 0.8)],
        [(-2.8, 11.6, 1.7), (-1.6, 8.8, 2.6), (1.0, 6.6, 3.3), (4.4, 4.6, 3.8), (6.8, 2.0, 2.8), (8.2, 0.8)],
        [(-4.6, 10.4), (-5.0, 7.8), (-3.4, 4.6), (0.4, 2.0), (4.4, 0.4), (8.2, 0.8)])
    head = shell(
        [(-1.4, 13.4), (-3.6, 15.4), (-6.4, 14.6), (-9.2, 11.9)], [(-2.7, 12.0, 1.8), (-4.4, 13.1, 2.2), (-6.9, 12.4, 1.5), (-9.2, 11.9)], [(-4.6, 10.2), (-5.6, 10.3), (-7.6, 10.3), (-8.9, 11.0)])
    ear = folded(
        ((-4.6, 14.8, 0.6), (-3.8, 18.6, 1.4), (-2.6, 14.4, 1.7)), ((-3.8, 18.6, 1.4), (-1.6, 18.4, 2.5), (-2.6, 14.4, 1.7)), ((-3.8, 18.6, 1.4), (0.2, 22.8, 1.9), (-1.6, 18.4, 2.5))) + folded(
        ((-2.6, 14.4, 1.7), (-1.6, 18.4, 2.5), (0.4, 17.6, 1.5)), ((-2.6, 14.4, 1.7), (0.4, 17.6, 1.5), (-1.7, 13.6, 0.7)), ((-1.6, 18.4, 2.5), (0.2, 22.8, 1.9), (0.4, 17.6, 1.5))).reverse()
    front = limb((-3.0, 8.0, 1.9, 1.5, 1.7, 0.8), (-3.9, 3.8, 1.9, 0.8, 0.9, 0.7), (-4.2, 0.9, 1.9, 0.7, 0.7, 0.7), (-4.9, 0.0, 1.9, 1.6, 1.1, 0.9))
    thigh = folded(
        ((4.2, 8.4, 3.0), (-0.4, 5.0, 4.0), (3.6, 4.4, 5.0)), ((4.2, 8.4, 3.0), (3.6, 4.4, 5.0), (7.8, 5.0, 2.8)), ((7.8, 5.0, 2.8), (3.6, 4.4, 5.0), (6.8, 0.6, 3.4)),
        ((3.6, 4.4, 5.0), (-0.4, 5.0, 4.0), (0.6, 1.3, 4.6)), ((3.6, 4.4, 5.0), (0.6, 1.3, 4.6), (6.8, 0.6, 3.4)))
    foot = limb((3.2, 1.6, 4.0, 2.8, 3.0, 0.7), (1.0, 0.0, 4.2, 4.0, 5.2, 1.0))
    tail = folded(
        ((8.2, 4.4), (9.6, 6.6), (9.8, 4.4, 1.5)), ((9.6, 6.6), (11.8, 5.6), (9.8, 4.4, 1.5)), ((11.8, 5.6), (11.6, 3.0), (9.8, 4.4, 1.5)), ((11.6, 3.0), (9.4, 2.0), (9.8, 4.4, 1.5)), ((9.4, 2.0), (8.2, 4.4), (9.8, 4.4, 1.5)))
    return [("near ear", ear), ("body", both(body + head + front + thigh + foot + tail.reverse())), ("far ear", ear.mirrored())]


def koi():
    body = shell(
        [(-11.2, 8.4), (-9.0, 11.2), (-5.6, 13.6), (-1.4, 14.4), (2.8, 13.0), (6.4, 11.8)], [(-11.2, 8.4), (-9.2, 9.2, 1.8), (-5.8, 10.4, 3.1), (-1.4, 10.6, 3.3), (2.8, 10.4, 2.3), (6.4, 10.8, 0.8)],
        [(-11.2, 8.4), (-9.0, 7.0), (-5.6, 6.4), (-1.6, 6.6), (2.6, 7.8), (6.2, 9.6)], pale=(1,))
    dorsal = pleated([(-5.0, 13.4), (3.0, 12.8)], [(-2.8, 18.6), (-0.4, 18.6), (1.8, 17.4), (3.8, 15.8), (5.6, 14.2)], 0.6, 0.12)
    fin = pleated([(-5.4, 8.4, 2.6), (-3.4, 7.8, 2.8)], [(-4.4, 2.6, 6.2), (-2.0, 2.4, 6.6), (0.2, 3.6, 6.6), (1.4, 5.6, 6.0)], 0.5, 0.12)
    small = pleated([(1.2, 8.0, 1.6), (2.6, 8.4, 1.4)], [(2.0, 4.6, 3.0), (3.8, 4.8, 3.2), (5.0, 6.2, 2.8)], 0.35, 0.12)
    beard = limb((-10.4, 7.8, 0.7, 0.25, 0.25, 0.2), (-11.2, 5.8, 1.6, 0.05, 0.05, 0.05))
    tail = pleated([(5.9, 11.9, 0.2), (5.9, 9.5, 0.2)], [(11.4, 19.4, 0.8), (13.2, 16.4, 0.4), (12.8, 13.4, 0.2), (10.6, 11.2, 0.2), (12.6, 8.6, 0.2), (12.6, 5.6, 0.4), (10.6, 3.4, 0.8)], 0.8, 0.12)
    return [("near fin", fin + small + beard), ("body", both(body) + dorsal), ("tail", tail), ("far fin", (fin + small + beard).mirrored())]


# How each stands: which way it is turned toward the eye, and how much of the box it fills.
STANCE = {"Dragon": (24, 1.0), "Crane": (10, 1.0), "Wolf": (26, 0.98), "Owl": (12, 0.98), "Hare": (26, 0.97), "Koi": (24, 0.96)}
MAKE = {"Dragon": dragon, "Crane": crane, "Wolf": wolf, "Owl": owl, "Hare": hare, "Koi": koi}
ROOM = (0.9, 23.1, 0.9)


def _ribs(root, *tips): return [[root, t] for t in tips]


# The folds that say what an animal is where it is drawn in one ink, part by part: lines through its own corners. A
# line that ends where it began is a sheet of its own and is cut out whole.
CREASES = {
    "Dragon": {
        "near wing": _ribs((3.8, 18.6, 4.8), (12.2, 16.6, 7.8), (11.6, 12.0, 7.0), (8.2, 8.6, 5.2)) + [[(1.7, 9.9, 2.2), (4.0, 17.4, 4.6)]],
        "body": [[(2.6, 7.6, 3.4), (-0.8, 4.6, 4.4), (1.2, 1.4, 4.6)], [(-3.9, 16.4, 1.4), (-3.0, 13.7, 1.8), (-2.4, 10.4, 3.0)], [(-6.2, 18.6, 1.6), (-9.6, 18.4, 1.0)]],
        "far wing": [[(4.6, 19.2, -4.8), (9.0, 20.6, -7.4)]]},
    "Crane": {
        "near wing": [[(3.2, 23.6, 7.3), (-0.4, 13.2, 4.0), (0.1, 6.8, 3.3)], [(3.3, 23.6, 7.3), (2.4, 13.8, 5.6)]], "far wing": [[(3.0, 23.6, -7.3), (-0.4, 13.2, -4.0)]],
        "body": [[(-11.6, 12.8, 1.4), (-7.3, 8.9, 1.5), (-3.4, 6.2, 2.4), (0, 5.6, 3.4), (0.0, 2.0, 0.6)], [(0, 5.6, 3.4), (3.4, 6.0, 2.4)], [(-11.7, 16.0, 0.3), (-13.2, 11.8, 0.3)]]},
    "Wolf": {
        "body": [[(3.0, 7.6, 3.2), (-1.0, 4.6, 4.2), (0.6, 1.4, 4.6)], [(-2.0, 15.0, 2.0), (-1.2, 11.9, 2.9), (0.0, 8.8, 3.3)]],
        "tail": [[(7.4, 1.5, 1.6), (8.6, 1.7, 1.7), (11.0, 4.6, 1.6), (11.4, 8.4, 1.0)]]},
    "Owl": {
        "left wing": _ribs((-5.5, 11.8, 2.8), (-5.4, 2.0, 3.6), (-7.1, 2.4, 2.8), (-8.5, 4.3, 1.8)), "right wing": _ribs((5.5, 11.8, 2.8), (5.4, 2.0, 3.6), (7.1, 2.4, 2.8), (8.5, 4.3, 1.8)),
        "head": [[(-5.6, 16.6, 3.2), (-2.6, 17.4, 4.8), (0, 16.4, 5.4), (2.6, 17.4, 4.8), (5.6, 16.6, 3.2)], [(0, 15.4, 5.6), (1.1, 14.5, 5.0), (0, 12.9, 6.0), (-1.1, 14.5, 5.0), (0, 15.4, 5.6)]],
        "body": [[(-2.6, 9.9, 4.5), (0, 8.8, 5.1), (2.6, 9.9, 4.5)], [(-2.9, 7.1, 4.2), (0, 6.0, 4.9), (2.9, 7.1, 4.2)], [(-2.1, 4.2, 4.2), (0, 3.3, 4.4), (2.1, 4.2, 4.2)]]},
    "Hare": {
        "near ear": [[(-2.5, 15.2, 1.8), (-1.6, 18.4, 2.5), (-0.2, 21.6, 1.9)]],
        "body": [[(4.2, 8.4, 3.0), (-0.6, 5.0, 4.0), (0.4, 1.5, 4.6)], [(-3.0, 12.4, 1.9), (-4.4, 13.1, 2.2), (-7.9, 12.2, 0.8)], [(8.7, 6.2, 1.0), (8.8, 2.6, 1.0)]]},
    "Koi": {
        "near fin": _ribs((-4.7, 7.6, 2.9), (-3.4, 3.0, 6.2), (-0.6, 3.6, 6.4)),
        "body": [[(-10.0, 8.9, 1.2), (-5.8, 10.4, 3.1), (-1.4, 10.6, 3.3), (2.8, 10.4, 2.3), (5.2, 10.7, 1.2)], [(-6.2, 12.6, 1.0), (-5.8, 10.4, 3.1)], [(-5.2, 13.9), (-1.4, 14.8), (3.2, 13.2)]] + _ribs((-1.8, 15.6), (-1.6, 18.0)) + _ribs((0.6, 15.2), (1.6, 16.8)),
        "tail": _ribs((7.2, 11.5, 0.2), (12.2, 17.2, 0.6), (12.4, 13.6, 0.2)) + _ribs((7.2, 10.2, 0.2), (12.0, 8.4, 0.2), (11.4, 5.0, 0.6))},
}


def creased(name):
    """The folds of `CREASES` as they are seen, by part."""
    put = _put(name)
    return {part: [[seen(put(_placed(p))) for p in fold] for fold in folds] for part, folds in CREASES[name].items()}


def turned(p, degrees):
    a = math.radians(degrees)
    x, y, z = p
    return x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a), z


def seen(p):
    """Where a corner is in the box."""
    x, y, z = p
    return 12 + x, GROUND - z * RISE - y * LEAN


# The lamps in each: where one hangs, how strong it is and how far it reaches. The first is the heart, from which the
# light spreads as the level rises (Core's `MarkCharacter.heart`).
LAMPS = {
    "Dragon": [((-2.6, 9.0), 1.0, 5.2), ((-7.4, 18.6), 0.5, 3.0), ((3.2, 14.6, 4.4), 0.45, 5.0), ((3.2, 14.6, -4.4), 0.45, 5.0), ((3.4, 3.8), 0.5, 4.0)],
    "Crane": [((0.0, 5.2), 1.0, 4.8), ((-10.4, 12.2), 0.4, 3.2), ((0.0, 13.6, 6.2), 0.42, 5.4), ((0.0, 13.6, -6.2), 0.42, 5.4)],
    "Wolf": [((-1.8, 9.6), 1.0, 5.2), ((-3.6, 17.4), 0.6, 3.4), ((2.6, 3.6), 0.6, 4.2), ((10.4, 4.4), 0.35, 3.0)],
    "Owl": [((0.0, 8.0, 0.6), 1.0, 5.6), ((0.0, 15.6, 1.2), 0.75, 4.6)],
    "Hare": [((1.4, 5.6), 1.0, 5.6), ((-4.8, 12.6), 0.6, 3.6), ((-1.8, 17.0, 1.6), 0.25, 3.6), ((-1.8, 17.0, -1.6), 0.25, 3.6)],
    "Koi": [((-3.8, 10.2), 1.1, 5.2), ((6.4, 10.8), 0.55, 4.6)],
}


def _put(name):
    """What moves an animal's corners from its own plan to where it stands: turned, and sized so that it fills the box
    and touches the ground. The koi, who swims, hangs in the middle."""
    way, share = STANCE[name]
    every = [turned(p, way) for _, sheet in MAKE[name]() for p in sheet.corners]
    flat = [(x, z * RISE + y * LEAN) for x, y, z in every]
    left, right, low, high = min(p[0] for p in flat), max(p[0] for p in flat), min(p[1] for p in flat), max(p[1] for p in flat)
    size = min((ROOM[1] - ROOM[0]) / (right - left), (GROUND - ROOM[2]) / (high - low)) * share
    down = ((GROUND - ROOM[2]) / size - (high - low)) / 2 if name == "Koi" else 0.0
    along = -(left + right) / 2

    def put(p):
        x, y, z = turned(p, way)
        return (x + along) * size, y * size, (z - (low - down) / RISE) * size

    put.size = size
    return put


def stood(name):
    """An animal as it stands before the eye, front to back: every part's name and its sheet."""
    put = _put(name)
    return [(part, sheet.moved(put)) for part, sheet in MAKE[name]()]


def lit(name):
    """Its lamps, where they hang then: each its place, its power and its reach."""
    put = _put(name)
    return [(put(_placed(p)), power, reach * put.size) for p, power, reach in LAMPS[name]]
