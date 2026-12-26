"""The origami lanterns in one ink: the sheets of `lantern_plan.py` seen from where the camera stands, a part held apart
from the one before it, with the folds that show most cut out as lines. Nobody here has a face."""
import math

from pencil import Shape, _area, _cubics, line, poly, rim
from lantern_plan import ANIMALS, PAPERS, creased, seen, stood

def _apart(shape):
    """The one run a part is, and what else there is of it that is large enough to see."""
    runs = sorted(_cubics(shape), key=_area, reverse=True)
    return runs[0], [r for r in runs[1:] if _area(r) > 0.5]


def _shape(run):
    """A run as a shape of straight lines, with no corner too near the next to be one."""
    points = []
    for p in [run[0]] + [s[-1] for s in run[1]]:
        if not points or math.dist(p, points[-1]) > 0.09: points.append(p)
    while len(points) > 3 and math.dist(points[0], points[-1]) < 0.09: points.pop()
    return poly(points)


def _cut(fold):
    """A fold as what is cut out for it: a line along it, or a sheet of its own."""
    return poly(fold[:-1]) if math.dist(fold[0], fold[-1]) < 0.01 else line(fold, 0.46, flat=True)


def animal(name):
    """Every part as one run, front to back, and after them the gaps in them and the folds."""
    parts, holes, before, creases = [], [], Shape(), creased(name)
    for part, sheet in stood(name):
        whole = Shape()
        for f in sheet.faces:
            t = [seen(sheet.corners[i]) for i in f]
            if abs((t[1][0] - t[0][0]) * (t[2][1] - t[0][1]) - (t[2][0] - t[0][0]) * (t[1][1] - t[0][1])) > 0.01: whole = whole + poly(t)
        main, rest = _apart(whole - rim(before, 0.38) if parts else whole)
        before = before + whole
        body = _shape(main)
        cuts = Shape()
        for r in rest:
            if _cubics(_shape(r) & body): cuts = cuts + _shape(r)
        for fold in creases.get(part, []): cuts = cuts + _cut(fold)
        parts.append(body)
        inner = body - rim(poly([(-9, -9), (33, -9), (33, 33), (-9, 33)]) - body, 0.24)
        holes += [_shape(r) for r in _cubics(cuts & inner) if _area(r) > 0.3]
    return parts + holes, []


LANTERNS = {paper + name: (lambda name=name: animal(name)) for paper in PAPERS for name in ANIMALS}
