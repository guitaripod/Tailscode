"""Packs fired characters for the app: every layer cut out and laid side by side on one sheet, with a net of corners
the rig pulls about, a small copy for lists and a large one for close by.

  pack.py OUT SHELF name…      writes SHELF/small/<name>.cast and SHELF/large/<name>.{color,alpha,normal}.jpg
"""
import io
import os
import struct
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image
from scipy import ndimage

import glaze

UNIT = glaze.UNIT
WIDE, PAD, STEP, CELL = 1024, 8, 8, 3.0
KINDS = {"body": 0, "eye0": 1, "eye1": 2, "arch": 3, "cross": 4, "lid": 5, "vein": 6}


def depths(s, l):
    """How far toward the eye the front of a layer stands over every unit of the drawing."""
    n = round(s["span"])
    near = np.full((n, n), -np.inf)
    for v in s["vols"]:
        if v["id"] in l["vols"]:
            p = np.load(v["file"])["v"]
            at = np.clip(np.floor(np.stack([12 - p[:, 2], p[:, 0] + 12], 1) + (s["span"] - 24) / 2).astype(int), 0, n - 1)
            np.maximum.at(near, (at[:, 0], at[:, 1]), -p[:, 1])
    known = np.isfinite(near)
    if not known.any():
        return np.zeros((n, n))
    fill = ndimage.distance_transform_edt(~known, return_distances=False, return_indices=True)
    return ndimage.gaussian_filter(near[tuple(fill)], 1.0)


def bled(colour, a):
    """The colour carried on past the edge of what it covers, so no other shows through when it is drawn smaller."""
    solid = a > 0.35
    if not solid.any():
        solid = a > 0
    near = ndimage.distance_transform_edt(~solid, return_distances=False, return_indices=True)
    return colour[tuple(near)]


def shelves(sizes):
    """Where each crop goes on a sheet `WIDE` across, the tallest first and each as high up as there is room, and how
    tall the sheet comes out."""
    at, floor = [None] * len(sizes), np.zeros(WIDE // STEP, int)
    for i in sorted(range(len(sizes)), key=lambda i: (-sizes[i][1], -sizes[i][0])):
        w, h = -(-sizes[i][0] // STEP), sizes[i][1]
        x = min(range(len(floor) - w + 1), key=lambda x: (floor[x:x + w].max(), x))
        at[i] = x * STEP, int(floor[x:x + w].max())
        floor[x:x + w] = at[i][1] + h
    return at, int(floor.max())


def net(crop, a, at, near, off, lone):
    """The corners and the squares of one crop: about three units a square, and none where there is nothing."""
    x0, y0, x1, y1 = crop
    nx, ny = (1, 1) if lone else (max(1, round((x1 - x0) / UNIT / CELL)), max(1, round((y1 - y0) / UNIT / CELL)))
    xs, ys = np.linspace(x0, x1, nx + 1).round().astype(int), np.linspace(y0, y1, ny + 1).round().astype(int)
    known, corners, cells = {}, [], []

    def corner(i, j):
        if (i, j) not in known:
            known[i, j] = off + len(corners)
            x, y = xs[i] / UNIT, ys[j] / UNIT
            z = ndimage.map_coordinates(near, [[y - 0.5], [x - 0.5]], order=1, mode="nearest")[0]
            corners.append((x - (near.shape[0] - 24) / 2, y - (near.shape[0] - 24) / 2, xs[i] - x0 + at[0], ys[j] - y0 + at[1], z))
        return known[i, j]

    for j in range(ny):
        for i in range(nx):
            if a[ys[j]:ys[j + 1], xs[i]:xs[i + 1]].max(initial=0) > 0.012:
                cells.append((corner(i, j), corner(i + 1, j), corner(i, j + 1), corner(i + 1, j + 1)))
    return corners, cells


def jpeg(pixels, quality, sub=0):
    b = io.BytesIO()
    Image.fromarray((np.clip(pixels, 0, 1) * 255).round().astype("u1")).save(b, "JPEG", quality=quality, subsampling=sub, optimize=True, progressive=False)
    return b.getvalue()


def shrunk(pixels, by):
    h, w = pixels.shape[:2]
    return pixels.reshape(h // by, by, w // by, by, -1).mean((1, 3))


def pack(job):
    out, shelf, name = job
    s, layers = glaze.fired(f"{out}/{name}")
    cuts = []
    for l, (colour, a, facing) in zip(s["layers"], layers):
        a = a * glaze.clearness(s, l)
        a = np.where(a < 0.012, 0, a)
        ys, xs = np.nonzero(a)
        if not len(ys):
            continue
        lo = lambda v: max(0, (v.min() - 8) // STEP * STEP)
        hi = lambda v: min(a.shape[0], -(-(v.max() + 9) // STEP) * STEP)
        crop = lo(xs), lo(ys), hi(xs), hi(ys)
        cuts.append((l, colour, a, facing, crop))
    at, tall = shelves([(c[4][2] - c[4][0] + PAD, c[4][3] - c[4][1] + PAD) for c in cuts])
    tall = -(-tall // 32) * 32
    sheet, cover, faces = np.zeros((tall, WIDE, 3), np.float32), np.zeros((tall, WIDE), np.float32), np.zeros((tall, WIDE, 3), np.float32)
    faces[...] = (0, 0, 1)
    corners, cells, rows = [], [], []
    for (l, colour, a, facing, crop), p in zip(cuts, at):
        x0, y0, x1, y1 = crop
        here = np.s_[p[1]:p[1] + y1 - y0 + PAD, p[0]:p[0] + x1 - x0 + PAD]
        w, h = sheet[here].shape[1], sheet[here].shape[0]
        inside = lambda m: np.pad(m[y0:y1, x0:x1], ((0, h - y1 + y0), (0, w - x1 + x0)) + ((0, 0),) * (m.ndim - 2), mode="edge")
        sheet[here], faces[here] = inside(bled(colour, a) if l["kind"] == "body" else colour), inside(bled(facing, a))
        cover[p[1]:p[1] + y1 - y0, p[0]:p[0] + x1 - x0] = a[y0:y1, x0:x1]
        mine, squares = net(crop, a, p, depths(s, l), len(corners), l["kind"] not in ("body", "vein"))
        rows.append((l["run"], KINDS[l["kind"]], len(cells), len(squares)))
        corners += mine
        cells += squares
    small = shrunk(np.dstack([sheet * cover[..., None], cover]), 4)
    flat = np.where(small[..., 3:] > 0.02, small[..., :3] / np.maximum(small[..., 3:], 1e-3), shrunk(sheet, 4))
    parts = [jpeg(flat, 93), jpeg(small[..., 3], 92)]
    facing = shrunk(faces, 2)
    facing = facing / np.maximum(np.linalg.norm(facing, axis=-1, keepdims=True), 1e-3)
    deep = max(1.0, max(c[4] for c in corners))
    lit = small[..., :3].sum((0, 1)) / small[..., 3].sum()
    head = struct.pack("<4sHHHHHHfII", b"CAST", 1, tall, len(rows), len(corners), len(cells), 0, deep, *map(len, parts))
    body = b"".join(struct.pack("<BBHH", *r) for r in rows)
    body += b"".join(struct.pack("<hhHHh", *(round(v) for v in (x * 256, y * 256, u * 8, v * 8, z / deep * 4096))) for x, y, u, v, z in corners)
    body += b"".join(struct.pack("<HHHH", *c) for c in cells)
    os.makedirs(f"{shelf}/small", exist_ok=True)
    os.makedirs(f"{shelf}/large", exist_ok=True)
    big = [jpeg(sheet, 80, 2), jpeg(cover, 78), jpeg(facing * 0.5 + 0.5, 80)]
    open(f"{shelf}/small/{name}.cast", "wb").write(head + body + b"".join(parts))
    for kind, data in zip(("color", "alpha", "normal"), big):
        open(f"{shelf}/large/{name}.{kind}.jpg", "wb").write(data)
    return name, tall, len(rows), len(corners), len(cells), sum(map(len, parts)), *map(len, big), "#" + "".join("%02x" % round(v * 255) for v in lit)


def main():
    out, shelf, names = sys.argv[1], sys.argv[2], sys.argv[3:]
    total = np.zeros(2)
    with ProcessPoolExecutor(12) as pool:
        for r in pool.map(pack, [(out, shelf, n) for n in names]):
            print(*r)
            total += (r[5], sum(r[6:9]))
    print("bytes, small and large:", *total.astype(int))


if __name__ == "__main__":
    main()
