"""The cast in the round: what a character is modelled from, and the clay it is modelled in.

A character is a list of volumes. Each is one of the pencil's flat shapes blown up into a solid, with
grooves carved into it and colour painted on it, made of one material, standing at a depth of its
own and riding the joint of the flat run it lies over, so the rig that moves the outline moves the
sculpture. `solid` gives a volume's skin, `Paint` its colours and its fine relief.
"""
import io
import subprocess
import sys
from dataclasses import dataclass, field, replace

import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.spatial import cKDTree
from skimage.measure import marching_cubes

from pencil import drawn, line, oval

PAD = 1.5
SPAN = 24 + 2 * PAD
COARSE = 336
FINE = 864


def rgb(h):
    """A hex colour as linear light."""
    c = np.array([int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)])
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def mix(a, b, t):
    t = np.clip(t, 0, 1)
    return a + (b - a) * (t[..., None] if np.ndim(t) == 2 else t)


def smooth(t, a=0.0, b=1.0):
    t = np.clip((t - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def raster(shape, n, over=3):
    """Whether each point of an `n` by `n` grid, `over` times finer, lies in the shape."""
    px = n * over
    d = " ".join(drawn(shape))
    svg = f'<svg xmlns="http://www.w3.org/2000/svg" width="{px}" height="{px}" viewBox="{-PAD} {-PAD} {SPAN} {SPAN}"><path d="{d}" fill="#fff" fill-rule="evenodd"/></svg>'
    png = subprocess.run(["rsvg-convert"], input=svg.encode(), capture_output=True, check=True).stdout
    return np.asarray(Image.open(io.BytesIO(png)).convert("RGBA"))[..., 3] > 127


_far = {}


def far(shape, n):
    """How far inside the shape each point of the grid is, in the drawing's units; negative outside."""
    key = (" ".join(drawn(shape)), n)
    if key not in _far:
        over = 3 if n == COARSE else 1
        m = raster(shape, n, over)
        d = ndimage.distance_transform_edt(m) - ndimage.distance_transform_edt(~m)
        d = ndimage.gaussian_filter(d.astype(np.float32), over * 0.5)
        _far[key] = d[over // 2::over, over // 2::over] * SPAN / (n * over)
    return _far[key]


def grid(n):
    at = (np.arange(n) + 0.5) * SPAN / n - PAD
    return np.meshgrid(at, at)


def noise(n, cell, seed, stretch=(1, 1), octaves=4):
    """Soft noise about nothing, its largest lumps `cell` units across."""
    rng = np.random.default_rng(seed)
    out, weight = np.zeros((n, n), np.float32), 1.0
    for _ in range(octaves):
        w, h = max(4, int(SPAN / (cell * stretch[0])) + 4), max(4, int(SPAN / (cell * stretch[1])) + 4)
        small = rng.standard_normal((h, w)).astype(np.float32)
        y = np.linspace(1, h - 2, n)
        x = np.linspace(1, w - 2, n)
        out += weight * ndimage.map_coordinates(ndimage.spline_filter(small), np.meshgrid(y, x, indexing="ij"), prefilter=False).astype(np.float32)
        weight *= 0.5
        cell /= 2
        if cell < 2.2 * SPAN / n:
            break
    return out / 1.4


def cells(n, size, seed, jitter=0.8, stretch=(1, 1)):
    """A field of seeds about `size` apart: how near the nearest is, how much nearer than the next, and which it is."""
    rng = np.random.default_rng(seed)
    sx, sy = size * stretch[0], size * stretch[1]
    gx, gy = np.meshgrid(np.arange(-PAD - sx, 24 + PAD + sx, sx), np.arange(-PAD - sy, 24 + PAD + sy, sy * 0.866))
    gx = gx + (np.arange(gx.shape[0]) % 2)[:, None] * sx / 2
    pts = np.stack([gx.ravel(), gy.ravel()], 1) + (rng.random((gx.size, 2)) - 0.5) * [sx * jitter, sy * jitter]
    X, Y = grid(n)
    d, i = cKDTree(pts / [stretch[0], stretch[1]]).query(np.stack([X.ravel() / stretch[0], Y.ravel() / stretch[1]], 1), k=2)
    return (d[:, 0] / size).reshape(n, n), ((d[:, 1] - d[:, 0]) / size).reshape(n, n), i[:, 0].reshape(n, n)


@dataclass
class Mat:
    """What a volume is made of: a material the kiln knows, its colour from foot to crown, and its grain. `haze` is how
    soft what is mirrored in its coat comes out."""
    kind: str
    col: str
    lo: str = None
    hi: str = None
    mottle: float = 0.25
    cell: float = 3.0
    grain: tuple = ()
    rough: float = 0.45
    metal: float = 0.0
    coat: float = 0.0
    haze: float = 0.06
    sheen: float = 0.0
    sss: float = 0.0
    film: float = 0.0
    emit: float = 0.0
    fur: float = 0.0
    dense: float = 1.0
    comb: float = 0.35
    curl: float = 0.0
    clump: float = 0.4
    thick: float = 1.0
    clear: float = 1.0
    fade: tuple = ()

    def __call__(self, **kw): return replace(self, **kw)


def shade(h, k):
    """The colour `h` lighter (`k` above nothing) or deeper, its hue kept."""
    c = rgb(h)
    out = c + (1 - c) * k if k > 0 else c ** (1 - k * 0.55) * (1 + k * 0.55)
    s = np.where(out <= 0.0031308, out * 12.92, 1.055 * out ** (1 / 2.4) - 0.055)
    return "#" + "".join("%02x" % int(round(float(v) * 255)) for v in np.clip(s, 0, 1))


def fur(col, length=0.42, **kw): return Mat("fur", shade(col, 0.12), **{**dict(hi=shade(col, 0.5), rough=0.62, sheen=0.6, fur=length, mottle=0.35, cell=2.4), **kw})
def plush(col, **kw): return fur(col, 0.2, **{**dict(dense=1.5, comb=0.2, sheen=1.0), **kw})
def fluff(col, **kw): return fur(col, 0.62, **{**dict(dense=0.9, curl=0.6, sheen=0.8), **kw})
def skin(col, **kw): return Mat("skin", col, **{**dict(rough=0.46, sss=0.28, coat=0.12, mottle=0.22, grain=(("pores", 0.016),)), **kw})
def slick(col, **kw): return Mat("slick", col, **{**dict(rough=0.26, sss=0.25, coat=0.85, mottle=0.22, cell=2.2, grain=(("bumps", 0.5, 0.05),)), **kw})
def hide(col, **kw): return Mat("hide", col, **{**dict(rough=0.6, sss=0.12, mottle=0.3, grain=(("crackle", 0.75, 0.075),)), **kw})
def scales(col, size=1.0, **kw): return Mat("scales", col, **{**dict(rough=0.32, coat=0.5, sss=0.1, grain=(("scales", size, 0.12),)), **kw})
def feather(col, size=1.5, **kw): return Mat("feather", col, **{**dict(rough=0.55, sheen=0.9, grain=(("plumes", size, 0.16),)), **kw})
def shell(col, **kw): return Mat("shell", col, **{**dict(rough=0.24, coat=0.8, sss=0.12, mottle=0.2), **kw})
def chitin(col, **kw): return Mat("chitin", col, **{**dict(rough=0.2, metal=0.3, coat=0.7, film=380, mottle=0.14, grain=(("pores", 0.012),)), **kw})
def horn(col="#efe3d0", **kw): return Mat("horn", col, **{**dict(rough=0.36, coat=0.35, sss=0.15, mottle=0.3, lo="#8d7561", grain=(("rings", 0.75, 0.11),)), **kw})
def bone(col="#fff6e6", **kw): return Mat("bone", col, **{**dict(rough=0.28, coat=0.6, sss=0.3, mottle=0.12, lo="#dcc6a6"), **kw})
def steel(col="#c9d3e6", **kw): return Mat("steel", col, **{**dict(rough=0.27, metal=1.0, mottle=0.16, grain=(("brushed", 0.004),)), **kw})
def brass(col="#f2c069", **kw): return Mat("brass", col, **{**dict(rough=0.24, metal=1.0, mottle=0.2, grain=(("hammer", 1.1, 0.05),)), **kw})
def iron(col="#5b6170", **kw): return Mat("iron", col, **{**dict(rough=0.42, metal=0.9, mottle=0.35, cell=1.2, grain=(("hammer", 0.8, 0.05),)), **kw})
def enamel(col, **kw): return Mat("enamel", col, **{**dict(rough=0.2, coat=1.0, mottle=0.07), **kw})
def plastic(col, **kw): return Mat("plastic", col, **{**dict(rough=0.34, coat=0.3, sss=0.1, mottle=0.06), **kw})
def rubber(col, **kw): return Mat("rubber", col, **{**dict(rough=0.5, coat=0.15, mottle=0.12, grain=(("pores", 0.012),)), **kw})
def wet(col="#1c1720", **kw): return Mat("wet", col, **{**dict(rough=0.2, coat=1.0, mottle=0.1, hi=shade(col, 0.12), grain=(("bumps", 0.35, 0.045),)), **kw})
def cloth(col, **kw): return Mat("cloth", col, **{**dict(rough=0.75, sheen=0.7, mottle=0.18, grain=(("weave", 0.34, 0.05),)), **kw})
def felt(col, **kw): return Mat("felt", col, **{**dict(rough=0.85, sheen=1.0, mottle=0.2, cell=1.0, grain=(("fibre", 0.03),)), **kw})
def leather(col, **kw): return Mat("leather", col, **{**dict(rough=0.48, coat=0.25, mottle=0.35, grain=(("crackle", 0.45, 0.04),)), **kw})
def wood(col, **kw): return Mat("wood", col, **{**dict(rough=0.42, coat=0.35, mottle=0.2, lo=shade(col, -0.5), grain=(("timber", 0.0, 0.07),)), **kw})
def stone(col, **kw): return Mat("stone", col, **{**dict(rough=0.8, mottle=0.35, cell=1.6, grain=(("rock", 0.10),)), **kw})
def brick(col, size=(2.4, 1.15), **kw): return Mat("brick", col, **{**dict(rough=0.75, mottle=0.25, cell=1.2, grain=(("bricks", size, 0.16), ("rock", 0.045))), **kw})
def snow(col="#f2fbff", **kw): return Mat("snow", col, **{**dict(rough=0.55, sss=0.5, sheen=0.5, mottle=0.1, lo="#9fd4ee", grain=(("rock", 0.05),)), **kw})
def ice(col="#bdf0ff", **kw): return Mat("ice", col, **{**dict(rough=0.14, coat=1.0, sss=0.5, mottle=0.3, grain=(("rock", 0.06),)), **kw})
def glass(col, **kw): return Mat("glass", col, **{**dict(rough=0.05, coat=1.0, mottle=0.05, clear=0.55), **kw})
def jelly(col, **kw): return Mat("jelly", col, **{**dict(rough=0.1, coat=1.0, sss=0.9, emit=0.25, mottle=0.35, cell=4, clear=0.86), **kw})
def cloud(col="#efeaf6", **kw): return Mat("cloud", col, **{**dict(rough=0.95, sss=0.9, mottle=0.25, grain=(("rock", 0.12),)), **kw})
def straw(col="#f3ead0", **kw): return Mat("straw", col, **{**dict(rough=0.6, sheen=0.4, mottle=0.25, lo="#b99a68", grain=(("plait", 0.6, 0.10),)), **kw})
def lamp(col, power=0.6, **kw): return Mat("lamp", col, **{**dict(rough=0.2, coat=1.0, emit=power, mottle=0.0), **kw})


@dataclass
class Vol:
    """One solid. `puff` is how round it is blown, `thick` and `bevel` how thick a slab it is besides and how
    its edge turns, `z` how far toward the eye its middle lies (or nothing, to lie `sink` deep on what is already
    there, following it by `drape`), `tier` which of the layers it is baked in, `run` the flat run whose joint it rides."""
    shape: object
    mat: Mat
    z: float = None
    puff: float = 1.0
    thick: float = 0.0
    bevel: float = 0.6
    tier: int = 0
    run: int = None
    depth: float = 1.0
    sink: float = 0.35
    carve: tuple = ()
    paint: tuple = ()
    bald: float = 0.0
    kind: str = "body"
    lean: tuple = (0.0, 0.0)
    drape: float = 0.85


def paint(shape, col, soft=0.12, alpha=1.0, glow=0.0, bump=0.0, rough=None):
    """Colour laid on a volume inside `shape`, its edge `soft` units wide, raised by `bump`."""
    return dict(shape=shape, col=col, soft=soft, alpha=alpha, glow=glow, bump=bump, rough=rough)


def groove(shape, deep=0.35, soft=0.3):
    """A hollow pressed into a volume inside `shape`; a ridge where `deep` is negative."""
    return dict(shape=shape, deep=deep, soft=soft)


def poisson(inside, step):
    """The height of a soap film blown over `inside`: a hemisphere over a disc."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.linalg import splu
    idx = -np.ones(inside.shape, int)
    ys, xs = np.nonzero(inside)
    k = len(ys)
    idx[ys, xs] = np.arange(k)
    rows, cols, vals = [np.arange(k)], [np.arange(k)], [np.full(k, 4.0)]
    for dy, dx in ((0, 1), (1, 0), (0, -1), (-1, 0)):
        j = idx[ys + dy, xs + dx]
        q = j >= 0
        rows.append(np.arange(k)[q])
        cols.append(j[q])
        vals.append(np.full(q.sum(), -1.0))
    a = coo_matrix((np.concatenate(vals), (np.concatenate(rows), np.concatenate(cols)))).tocsc()
    out = np.zeros(inside.shape)
    out[ys, xs] = splu(a).solve(np.full(k, step * step))
    return out


def height(vol):
    """How far a volume bulges toward the eye at each point of the coarse grid, and how far inside it that is."""
    d = far(vol.shape, COARSE)
    inside = d > 0
    inside[[0, -1]] = False
    inside[:, [0, -1]] = False
    step = SPAN / COARSE
    film = poisson(inside, step) if inside.any() and vol.puff else np.zeros_like(d)
    dome = 2 * vol.puff * np.sqrt(np.maximum(ndimage.gaussian_filter(film, 0.7), 0))
    t = np.clip(d / vol.bevel, 0, 1)
    slab = vol.thick * np.sqrt(np.maximum(1 - (1 - t) ** 2, 0))
    h = np.where(inside, np.maximum(dome, 0) * (1 if not vol.thick else smooth(t)) + slab, 0)
    x, y = grid(COARSE)
    tilt = np.zeros_like(h)
    if any(vol.lean) and inside.any():
        tilt = (x - x[inside].mean()) * vol.lean[0] + (y - y[inside].mean()) * vol.lean[1]
    cut = np.zeros_like(h)
    for g in vol.carve:
        cut = cut - g["deep"] * smooth(far(g["shape"], COARSE), -g["soft"] / 2, g["soft"] / 2)
    return h, d, cut, tilt


def solid(vol, z, bed):
    """The volume's skin as corners (right, away, up) and triangles, lying on `bed`."""
    h, d, cut, tilt = height(vol)
    tilt = tilt + bed
    inside = h > 0
    if not inside.any():
        return None
    step = SPAN / COARSE
    ys, xs = np.nonzero(inside)
    y0, y1, x0, x1 = max(ys.min() - 3, 0), ys.max() + 4, max(xs.min() - 3, 0), xs.max() + 4
    h, d, cut, tilt = (a[y0:y1, x0:x1] for a in (h, d, cut, tilt))
    slope = max(0.5, float(np.percentile(h[h > 0], 60)))
    u = np.where(h > 0, h * h, 2 * slope * d)
    zs = np.arange(-h.max() - 3 * step, h.max() + max(cut.max(), 0) + 3 * step, step)
    push = cut[..., None] * smooth(zs[None, None] / np.maximum(h, 0.3)[..., None], 0.0, 0.7)
    skin_ = u[..., None] - (zs[None, None] - push) ** 2
    v, f, _, _ = marching_cubes(skin_.astype(np.float32), 0)
    px, py = v[:, 1] + x0, v[:, 0] + y0
    lift = ndimage.map_coordinates(tilt, [v[:, 0], v[:, 1]], order=1)
    toward = (zs[0] + v[:, 2] * step) * vol.depth + lift + z
    pts = np.stack([(px + 0.5) * step - PAD - 12, -toward, 12 - ((py + 0.5) * step - PAD)], 1)
    return pts.astype(np.float32), f.astype(np.int32)


def _pores(n, seed, amount): return 0, noise(n, 0.35, seed, octaves=2) * amount
def _bumps(n, seed, size, amount):
    near, _, which = cells(n, size, seed, 1.0)
    big = np.random.default_rng(seed).random(which.max() + 1)[which]
    return (big - 0.5) * 0.5, smooth(0.55 - near, 0, 0.4) * amount * big
def _crackle(n, seed, size, amount):
    _, edge, _ = cells(n, size, seed, 0.9)
    return -0.5 * smooth(0.16 - edge, 0, 0.16), smooth(edge, 0, 0.35) * amount
def _hammer(n, seed, size, amount):
    near, _, _ = cells(n, size, seed, 0.9)
    return 0, -np.exp(-(near / 0.42) ** 2) * amount
def _brushed(n, seed, amount):
    g = noise(n, 0.22, seed, (18, 1), 2)
    return g * 0.10, g * amount
def _fibre(n, seed, amount):
    g = noise(n, 0.2, seed, (3, 1), 2) + noise(n, 0.2, seed + 1, (1, 3), 2)
    return g * 0.2, g * amount
def _rock(n, seed, amount):
    g = noise(n, 1.4, seed, octaves=6)
    return g * 0.3, g * amount


def _veins(n, seed, size, amount):
    """The veins of a polished stone: thin, branching, deeper than it is, or paler where `amount` is negative."""
    broad, fine = noise(n, size, seed, octaves=4), noise(n, size * 0.6, seed + 1, octaves=3)
    vein = (1 - smooth(np.abs(broad), 0, 0.09)) + 0.5 * (1 - smooth(np.abs(fine), 0, 0.05))
    return -amount * vein * smooth(noise(n, size * 1.6, seed + 2, octaves=2), -0.5, 0.6), 0 * vein


def _rows(n, size, seed):
    """Overlapping rows of tiles, each lying over the row beneath: how far down its tile a point is, how far across, and which tile."""
    x, y = grid(n)
    row = np.floor(y / (size * 0.55))
    best = None
    for k in (1, 0):
        r = row - k
        off = np.where(r % 2 == 0, 0, 0.5)
        col = np.floor(x / size + off)
        cx, cy = (col + 0.5 - off) * size, r * size * 0.55
        u, v = (x - cx) / (size * 0.5), (y - cy) / size
        on = (v >= 0) & (np.abs(u) ** 2.2 + np.clip((v - 0.35) / 0.75, 0, None) ** 2.0 < 1)
        tag = (r * 131 + col).astype(int)
        if best is None:
            best = [np.where(on, u, 0), np.where(on, v, 1.2), np.where(on, tag, 0), on]
        else:
            new = on & ~best[3]
            for a, b in zip(best[:3], (u, v, tag)):
                a[new] = b[new]
            best[3] = best[3] | on
    return best


def _scales(n, seed, size, amount):
    u, v, tag, _ = _rows(n, size, seed)
    tone = np.random.default_rng(seed).random(4096)[tag % 4096] - 0.5
    edge = np.abs(u) ** 2.2 + np.clip((v - 0.35) / 0.75, 0, None) ** 2.0
    return tone * 0.5 - 0.7 * smooth(edge, 0.72, 1.0) - 0.4 * smooth(0.45 - v, 0, 0.45), (v * 0.8 + (1 - u * u) * 0.35) * amount
def _plumes(n, seed, size, amount):
    u, v, tag, _ = _rows(n, size, seed)
    tone = np.random.default_rng(seed).random(4096)[tag % 4096] - 0.5
    barb = np.sin((v * 2.2 + np.abs(u) * 1.4) * 26)
    shaft = smooth(0.1 - np.abs(u), 0, 0.1)
    edge = np.abs(u) ** 2.2 + np.clip((v - 0.35) / 0.75, 0, None) ** 2.0
    return tone * 0.45 + 0.10 * barb + 0.35 * shaft - 0.75 * smooth(0.5 - v, 0, 0.5) + 0.35 * smooth(edge, 0.6, 1.0), (v * 0.9 + (1 - u * u) * 0.4 + 0.05 * barb + 0.2 * shaft) * amount
def _rings(n, seed, size, amount, about=None):
    x, y = grid(n)
    at = np.hypot(x - about[0], y - about[1]) if about else y + 0.25 * np.abs(x - 12)
    at = at + noise(n, 3, seed, octaves=2) * 0.25
    w = 0.5 + 0.5 * np.cos(2 * np.pi * at / size)
    return -0.45 * (1 - w) ** 3, w ** 0.6 * amount
def _spokes(n, seed, count, amount, about):
    x, y = grid(n)
    x = 12 + np.abs(x - 12)
    a = np.arctan2(y - about[1], x - about[0]) + noise(n, 3, seed, octaves=2) * 0.05
    w = 0.5 + 0.5 * np.cos(a * count)
    return -0.5 * (1 - w) ** 3, w ** 0.6 * amount
def _weave(n, seed, size, amount):
    x, y = grid(n)
    p, q = (x + y) / size, (x - y) / size
    over_ = (np.floor(p) + np.floor(q)) % 2 == 0
    a = np.where(over_, np.sin(np.pi * (p % 1)), np.sin(np.pi * (q % 1)))
    return 0.35 * (a - 0.7), a * amount
def _knit(n, seed, size, amount):
    x, y = grid(n)
    u = (x / size) % 1 - 0.5
    v = (y / size * 1.1 + np.abs(u) * 1.1) % 1
    a = np.sin(np.pi * v) * np.sqrt(np.clip(1 - (np.abs(np.abs(u) - 0.25) / 0.27) ** 2, 0, 1))
    return 0.7 * (a - 0.6), a * amount
def _timber(n, seed, turn, amount):
    x, y = grid(n)
    c, s = np.cos(np.radians(turn)), np.sin(np.radians(turn))
    along, across = x * c + y * s, -x * s + y * c
    bend = noise(n, 5, seed, octaves=2)
    lines = 0.5 + 0.5 * np.sin(across * 7.5 + bend * 4.5 + 0.25 * along)
    if abs(c) > 0.7: fine = noise(n, 0.12, seed + 1, (26, 1), 2)
    else: fine = noise(n, 0.12, seed + 1, (1, 26), 2)
    return -0.55 * (1 - lines) ** 2 + 0.25 * fine, (lines * 0.5 + fine * 0.22) * amount
def _bricks(n, seed, size, amount):
    x, y = grid(n)
    w, h = size
    row = np.floor(y / h)
    at = x / w + (row % 2) * 0.5
    col = np.floor(at)
    u, v = (at - col) * w, y - row * h
    edge = np.minimum(np.minimum(u, w - u), np.minimum(v, h - v))
    tone = np.random.default_rng(seed).random(4096)[(row * 57 + col).astype(int) % 4096] - 0.5
    face = smooth(edge, 0.03, 0.17)
    return tone * 0.7 - 1.1 * (1 - face), face * amount + tone * 0.04
def _plait(n, seed, size, amount):
    x, y = grid(n)
    row = np.floor((y + 0.06 * (x - 12) ** 2 * 0.25) / size)
    v = ((y + 0.06 * (x - 12) ** 2 * 0.25) / size) % 1
    u = (x / size * 0.9 + (row % 2) * 0.5 + (v - 0.5) * 0.7 * np.where(row % 2 == 0, 1, -1)) % 1
    a = np.sin(np.pi * v) ** 0.5 * np.sin(np.pi * u) ** 0.5
    return 0.8 * (a - 0.62), a * amount


GRAINS = dict(
    pores=_pores, bumps=_bumps, crackle=_crackle, hammer=_hammer, brushed=_brushed, fibre=_fibre, rock=_rock, veins=_veins, scales=_scales,
    plumes=_plumes, rings=_rings, spokes=_spokes, weave=_weave, knit=_knit, timber=_timber, bricks=_bricks, plait=_plait)


def coloured(vol, seed):
    """What is painted on a volume: its colour in linear light, its fine relief in units, and how much of it glows."""
    m, n = vol.mat, FINE
    x, y = grid(n)
    d = far(vol.shape, n)
    inside = d > -0.2
    ys = y[inside]
    t = (y - ys.min()) / max(0.5, np.ptp(ys))
    col, lo, hi = rgb(m.col), rgb(m.lo or shade(m.col, -0.55)), rgb(m.hi or shade(m.col, 0.28))
    tone = 0.42 - t * 0.85 + noise(n, m.cell, seed) * m.mottle * 1.4
    relief = np.zeros((n, n), np.float32)
    for g in m.grain:
        a, b = GRAINS[g[0]](n, seed + 7, *g[1:])
        tone = tone + a
        relief = relief + b
    out = mix(np.broadcast_to(col, (n, n, 3)), np.broadcast_to(hi, (n, n, 3)), np.clip(tone, 0, 1))
    out = mix(out, np.broadcast_to(lo, (n, n, 3)), np.clip(-tone, 0, 1))
    glow = np.full((n, n), float(m.emit > 0), np.float32)
    for g in vol.carve:
        if g["deep"] > 0:
            w = smooth(far(g["shape"], n), -g["soft"] / 2, g["soft"] / 2 + 0.05)
            out = mix(out, out * lo ** 0.35 * 0.5, w * 0.75)
    for p in vol.paint:
        w = smooth(far(p["shape"], n) + noise(n, 0.5, seed + 3, octaves=3) * p["soft"] * 0.35, -p["soft"], p["soft"]) * p["alpha"]
        c = rgb(p["col"])
        c = c * (1 + 0.16 * np.clip(tone, -1, 1))[..., None]
        out = mix(out, c, w)
        relief = relief + p["bump"] * w
        if p["glow"]:
            glow = np.maximum(glow, w * p["glow"])
        elif m.emit:
            glow = glow * (1 - w)
    return np.clip(out, 0, 1).astype(np.float32), relief.astype(np.float32), glow


def seen(make):
    """What a character's flat drawing is made of: every shape it was put together from, by its name, and its eyes."""
    kept = {}

    def watch(frame, event, _):
        if event == "return" and frame.f_code is make.__code__:
            kept.update(frame.f_locals)

    sys.setprofile(watch)
    try:
        parts, eyes = make()
    finally:
        sys.setprofile(None)
    return type("Parts", (), {**kept, "parts": parts, "eyes": eyes})
