"""The star metal chess set as numbers: the outlines a lathe turns, the plates a knight is cut from and the channels
the light runs in. The flat drawings (`starmetal.py`) and the forge (`sculpt/forge.py`) are both made of these and of
nothing else, so a piece in one ink is the piece in the round.

Heights are measured up from the board in the drawing's units, and a piece stands on its axis at `AXIS`, seen from
`TILT` degrees above, with the board at `BOARD` of the 24-unit box.
"""
import math

AXIS, BOARD, TILT = 12.0, 22.15, 9.0
PIECES = ("King", "Queen", "Rook", "Bishop", "Knight", "Pawn")
ARMIES = ("starBlack", "starWhite", "starRed", "starGreen")
# What the light in each looks like, as Core's `ChessArmy.light` has it.
LIGHT = {"starBlack": "#9a6bff", "starWhite": "#35c4ff", "starRed": "#ff5470", "starGreen": "#35f59a"}

LEAN = math.sin(math.radians(TILT))
RISE = math.cos(math.radians(TILT))


def down(z, y=0.0):
    """Where a point `z` above the board and `y` nearer than the axis is in the box, from its top."""
    return BOARD - z * RISE + y * LEAN


def bow(a, b, belly=0.0, n=14):
    """Points along a curve from one (radius, height) to another, bellied out or, below nothing, hollowed."""
    out = []
    for i in range(n + 1):
        t = i / n
        r = a[0] + (b[0] - a[0]) * t + belly * 4 * t * (1 - t)
        out.append((r, a[1] + (b[1] - a[1]) * t))
    return out


def flare(a, b, sharp=2.0, n=16):
    """A stem's hollow: from (radius, height) `a`, falling quickly at first, to `b`."""
    return [(b[0] + (a[0] - b[0]) * (1 - i / n) ** sharp, a[1] + (b[1] - a[1]) * i / n) for i in range(n + 1)]


def ball(r, z, low=-90, high=90, n=24):
    """A sphere's outline from one latitude to another."""
    turns = [math.radians(low + (high - low) * i / n) for i in range(n + 1)]
    return [(max(0.001, r * math.cos(a)), z + r * math.sin(a)) for a in turns]


def disc(r, low, high, edge=0.3):
    """A plate with its two edges cut."""
    return [(r - edge * 1.4, low), (r, low + edge), (r, high - edge), (r - edge * 1.4, high)]


# What each piece stands on: how wide, how high its collar is and how slender its neck.
FEET = {
    "King": (7.5, 11.0, 2.7), "Queen": (7.2, 10.4, 2.5), "Bishop": (6.9, 9.6, 2.3), "Pawn": (6.7, 8.2, 2.3),
    "Rook": (7.3, 5.2, 4.9), "Knight": (7.4, 5.2, 5.2),
}
# How high the parts above it are, bottom and top, which is where one lifts off another.
HEADS = {"King": (11.5, 18.3), "Queen": (10.9, 18.4), "Bishop": (10.1, 18.6), "Pawn": (8.7, 17.4), "Rook": (5.7, 12.4), "Knight": (5.6, 21.6)}

# The king's star in the box: its middle, and how far it reaches up and down, and to the sides.
STAR = (12.0, 2.15, 1.95, 1.6)

# The knight from the side, in the box itself: its outline, how thick it is at its edge, and the ridges between.
STEED = [
    (12.3, 0.7), (13.5, 3.4), (15.3, 4.3), (16.9, 6.6), (17.7, 9.4), (17.6, 12.3), (16.9, 14.9), (16.6, 16.9), (7.4, 16.9), (7.5, 15.4),
    (9.0, 13.4), (10.5, 11.7), (9.5, 11.0), (7.6, 11.7), (5.7, 13.1), (4.0, 13.2), (2.9, 11.9), (2.7, 10.3), (4.0, 8.3), (6.3, 5.7), (8.3, 3.7), (10.4, 2.7), (11.0, 2.1)]
RIDGES = [
    (12.3, 2.9, 0.9), (10.2, 4.3, 1.6), (8.6, 5.6, 2.0), (11.6, 5.4, 2.2), (6.6, 7.6, 1.5), (9.6, 7.9, 3.0), (11.7, 8.6, 2.7), (10.4, 10.2, 2.3), (4.7, 9.7, 1.5), (4.3, 11.5, 1.3), (6.8, 10.0, 1.9),
    (14.3, 6.4, 1.9), (14.0, 9.3, 2.7), (15.7, 9.6, 1.9), (12.4, 11.8, 2.9), (10.2, 14.4, 2.9), (13.0, 14.6, 4.0), (15.4, 13.8, 2.7), (12.0, 16.9, 4.5), (9.4, 16.9, 3.0), (14.8, 16.9, 3.0)]
EYE = [(8.0, 6.5), (9.9, 5.7), (10.2, 6.1), (8.5, 7.0)]
# Its mane: plates standing off the crest one behind another, each by its root and its tip.
MANE = [
    [(13.9, 2.9), (15.6, 1.7), (18.0, 3.4), (16.0, 4.6)], [(16.0, 5.1), (18.5, 4.1), (20.3, 6.7), (17.4, 7.2)],
    [(17.6, 7.8), (20.6, 7.4), (21.4, 10.4), (18.1, 9.9)], [(18.2, 10.6), (21.4, 11.2), (21.0, 14.1), (18.0, 12.7)], [(17.9, 13.4), (20.6, 14.9), (19.2, 17.3), (17.2, 15.6)]]
