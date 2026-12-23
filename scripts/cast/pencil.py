"""The pencil the cast is drawn with: solid shapes in a 24-unit box, joined, cut and mirrored.

A shape is a filled region. `+` joins, `-` cuts, `&` keeps the overlap, `sym` adds the mirror image
about the middle. Curves stay curves all the way to the outline.
"""
import math
import pathops
from pathops import LineCap, LineJoin, PathVerb

MID = 12.0
KAPPA = 0.5523


class Shape:
    def __init__(self, path=None):
        self.path = path or pathops.Path()

    def __add__(self, other): return Shape(pathops.op(self.path, other.path, pathops.PathOp.UNION))
    def __sub__(self, other): return Shape(pathops.op(self.path, other.path, pathops.PathOp.DIFFERENCE))
    def __and__(self, other): return Shape(pathops.op(self.path, other.path, pathops.PathOp.INTERSECTION))

    def moved(self, a, b, c, d, e, f):
        out = pathops.Path()
        at = lambda p: (a * p[0] + c * p[1] + e, b * p[0] + d * p[1] + f)
        for verb, points in self.path:
            out.add(verb, *[at(p) for p in points])
        return Shape(out)

    def flip(self): return self.moved(-1, 0, 0, 1, 2 * MID, 0)
    def at(self, dx, dy): return self.moved(1, 0, 0, 1, dx, dy)

    def turn(self, degrees, x=MID, y=MID):
        r = math.radians(degrees)
        c, s = math.cos(r), math.sin(r)
        return self.moved(c, s, -s, c, x - c * x + s * y, y - s * x - c * y)


def sym(shape): return shape + shape.flip()


def oval(x, y, rx, ry=None, turn=0):
    ry = rx if ry is None else ry
    path = pathops.Path()
    pen = path.getPen()
    ox, oy = rx * KAPPA, ry * KAPPA
    pen.moveTo((x + rx, y))
    pen.curveTo((x + rx, y + oy), (x + ox, y + ry), (x, y + ry))
    pen.curveTo((x - ox, y + ry), (x - rx, y + oy), (x - rx, y))
    pen.curveTo((x - rx, y - oy), (x - ox, y - ry), (x, y - ry))
    pen.curveTo((x + ox, y - ry), (x + rx, y - oy), (x + rx, y))
    pen.closePath()
    shape = Shape(path)
    return shape.turn(turn, x, y) if turn else shape


def poly(points, r=0.0):
    """A polygon with its corners rounded by `r`, or by a corner's own third number."""
    path = pathops.Path()
    pen = path.getPen()
    n = len(points)
    first = True
    for i, corner in enumerate(points):
        x, y = corner[0], corner[1]
        radius = corner[2] if len(corner) > 2 else r
        px, py = points[i - 1][:2]
        nx, ny = points[(i + 1) % n][:2]
        la, lb = math.hypot(px - x, py - y), math.hypot(nx - x, ny - y)
        k = min(radius, la / 2, lb / 2)
        a = (x + (px - x) / la * k, y + (py - y) / la * k)
        b = (x + (nx - x) / lb * k, y + (ny - y) / lb * k)
        (pen.moveTo if first else pen.lineTo)(a)
        first = False
        if k > 0:
            ease = lambda p: (p[0] + (x - p[0]) * KAPPA * 1.15, p[1] + (y - p[1]) * KAPPA * 1.15)
            pen.curveTo(ease(a), ease(b), b)
    pen.closePath()
    return Shape(path)


def box(x, y, w, h, r=0.0): return poly([(x, y), (x + w, y), (x + w, y + h), (x, y + h)], r)


def _spline(pen, points, closed, tension):
    n = len(points)
    pick = (lambda i: points[i % n]) if closed else (lambda i: points[max(0, min(n - 1, i))])
    pen.moveTo(points[0])
    for i in range(n if closed else n - 1):
        p0, p1, p2, p3 = pick(i - 1), pick(i), pick(i + 1), pick(i + 2)
        pen.curveTo(
            (p1[0] + (p2[0] - p0[0]) * tension, p1[1] + (p2[1] - p0[1]) * tension),
            (p2[0] - (p3[0] - p1[0]) * tension, p2[1] - (p3[1] - p1[1]) * tension), p2)


def blob(points, tension=0.2):
    """A closed soft curve through every point."""
    path = pathops.Path()
    pen = path.getPen()
    _spline(pen, points, True, tension)
    pen.closePath()
    path.simplify()
    return Shape(path)


def line(points, w, soft=False, flat=False):
    """A stroke through the points, straight or soft, with round ends unless `flat`."""
    path = pathops.Path()
    pen = path.getPen()
    if soft:
        _spline(pen, points, False, 0.22)
    else:
        pen.moveTo(points[0])
        for p in points[1:]:
            pen.lineTo(p)
    pen.endPath()
    path.stroke(w, LineCap.BUTT_CAP if flat else LineCap.ROUND_CAP, LineJoin.ROUND_JOIN, 4)
    path.convertConicsToQuads(0.05)
    path.simplify()
    return Shape(path)


def arc(x, y, r, start, end, w, flat=False, ry=None):
    """A stroke along a circle from one clock angle to another, degrees clockwise from the right."""
    ry = r if ry is None else ry
    n = max(3, int(abs(end - start) / 30) + 1)
    ring = [math.radians(start + (end - start) * i / n) for i in range(n + 1)]
    step = math.radians((end - start) / n)
    k = 4 / 3 * math.tan(step / 4)
    path = pathops.Path()
    pen = path.getPen()
    at = lambda a: (x + r * math.cos(a), y + ry * math.sin(a))
    pen.moveTo(at(ring[0]))
    for a, b in zip(ring, ring[1:]):
        p, q = at(a), at(b)
        pen.curveTo(
            (p[0] - k * r * math.sin(a), p[1] + k * ry * math.cos(a)),
            (q[0] + k * r * math.sin(b), q[1] - k * ry * math.cos(b)), q)
    pen.endPath()
    path.stroke(w, LineCap.BUTT_CAP if flat else LineCap.ROUND_CAP, LineJoin.ROUND_JOIN, 4)
    path.convertConicsToQuads(0.05)
    path.simplify()
    return Shape(path)


def rim(shape, w):
    """The shape grown by `w`, for the gap one part keeps from the part behind it."""
    path = pathops.Path(shape.path)
    path.stroke(2 * w, LineCap.ROUND_CAP, LineJoin.ROUND_JOIN, 4)
    path.convertConicsToQuads(0.05)
    path.simplify()
    return Shape(path) + shape


def over(front, back, gap=0.9):
    """`front` standing before `back`, held apart by a clean gap."""
    return front + (back - rim(front, gap))


def _cubics(shape):
    """Every run of the shape as (start, [steps]), curves as cubics, straight bits merged."""
    runs, pen, steps, start = [], None, [], None
    for verb, pts in shape.path:
        if verb == PathVerb.MOVE:
            start = pen = pts[0]
            steps = []
        elif verb == PathVerb.CLOSE:
            if steps:
                runs.append((start, steps))
        elif math.dist(pen, pts[-1]) > 0.02:
            if verb == PathVerb.LINE:
                steps.append(("L", pts[0]))
            elif verb == PathVerb.CUBIC:
                steps.append(("C", *pts))
            else:
                (cx, cy), e = pts[0], pts[1]
                a = (pen[0] + 2 / 3 * (cx - pen[0]), pen[1] + 2 / 3 * (cy - pen[1]))
                b = (e[0] + 2 / 3 * (cx - e[0]), e[1] + 2 / 3 * (cy - e[1]))
                steps.append(("C", a, b, e))
            pen = pts[-1]
    return runs


def _area(run):
    pts = [run[0]] + [s[-1] for s in run[1]]
    return abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:] + pts[:1]))) / 2


def drawn(shape):
    """The shape's runs in the words Core reads, specks left out."""
    word = lambda v: ("%.2f" % v).rstrip("0").rstrip(".").replace("-0", "-0") or "0"
    out = []
    for run in _cubics(shape):
        if _area(run) < 0.12:
            continue
        said = ["M " + " ".join(word(v) for v in run[0])]
        said += [s[0] + " " + " ".join(word(v) for p in s[1:] for v in p) for s in run[1]]
        out.append(" ".join(said) + " Z")
    return out
