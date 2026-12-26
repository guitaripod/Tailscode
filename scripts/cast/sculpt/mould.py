"""Moulds characters: every volume's skin and colours, and the scene the kiln fires them in.

  mould.py OUT name…      into OUT/<name>/, a folder for each
"""
import json
import os
import re
import sys
import zlib
from concurrent.futures import ProcessPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.dirname(HERE)]

import numpy as np
from scipy import ndimage

from clay import COARSE, SPAN, Mat, Vol, coloured, far, grid, height, raster, seen, solid
from creatures import CREATURES
from dress import EYE, dressed
from pencil import Shape, drawn, line, oval
from places import PLACES
from workers import WORKERS

CAST = {**CREATURES, **WORKERS, **PLACES}
CHARACTERS = os.path.join(HERE, "../../../TailscodeCore/Sources/TailscodeCore/Face/MarkCharacter.swift")


def joints(name):
    """The groups of runs that move together about a joint, read from where the app says so."""
    text = open(CHARACTERS).read()
    at = re.search(rf"case \.{name}:(.*?)(?=\n        case |\n        default)", text, re.S)
    said = at.group(1) if at else ""
    groups = [[int(n) for n in m.split(",")] for m in re.findall(r"runs: \[([\d, ]+)\]", said)]
    groups += [[int(n)] for m in re.findall(r"(?:arms|feet)\((\d+), (\d+)", said) for n in m]
    if "runs: [2 + rank]" in said:
        groups += [[2 + n] for n in range(4)]
    groups += [[int(n)] for m in re.findall(r"\.(?:hop|levels|ripple|breathe|spread)\(\[([\d, ]+)\]\)", said) for n in m.split(",")]
    return groups


def runs(parts, eyes):
    """Every run of the flat drawing as what it encloses, and which run holds it."""
    out = []
    for word in [w for p in parts for w in drawn(p)] + [w for e in eyes for w in drawn(oval(*e))]:
        out.append(filled(word))
    holder = []
    for i, a in enumerate(out):
        inside = [j for j, b in enumerate(out) if j != i and b.sum() > a.sum() and (a & ~b).sum() < 0.02 * a.sum()]
        holder.append(min(inside, key=lambda j: out[j].sum()) if inside else None)
    return out, holder


def filled(word):
    import io
    import subprocess
    from PIL import Image
    from clay import PAD
    svg = f'<svg xmlns="http://www.w3.org/2000/svg" width="{COARSE}" height="{COARSE}" viewBox="{-PAD} {-PAD} {SPAN} {SPAN}"><path d="{word}" fill="#fff"/></svg>'
    png = subprocess.run(["rsvg-convert"], input=svg.encode(), capture_output=True, check=True).stdout
    return np.asarray(Image.open(io.BytesIO(png)).convert("RGBA"))[..., 3] > 127


def laid(top):
    """The lie of what is there so far, smoothed, and carried on past its edges."""
    known = np.isfinite(top)
    near = ndimage.distance_transform_edt(~known, return_distances=False, return_indices=True)
    return ndimage.gaussian_filter(top[tuple(near)], 3.0)


def lid(ex, ey, q, hang):
    """An eye shut in sleep: one slender line hanging low and shallow, wider than the eye was and round at its ends.
    `hang` is how far below the eye's middle its ends are, in halves of the eye."""
    across = np.linspace(-1, 1, 11)
    return line([(ex + 1.12 * q * u, ey + hang * q + 0.62 * q * (1 - u * u)) for u in across], max(0.4 * q, 0.5), soft=True)


def mould(job):
    out, name = job
    o = seen(CAST[name])
    dress = dressed(name)(o)
    vols, look = list(dress[0]), dict(EYE, **dress[1])
    flat, holder = runs(o.parts, o.eyes)
    first_eye = len(flat) - len(o.eyes)

    def root(i):
        while holder[i] is not None:
            i = holder[i]
        return i

    groups = joints(name)
    moving = {}
    for g, group in enumerate(groups):
        for r in group:
            if root(r) == r or root(r) not in group:
                moving[r] = g
    roots = [i for i in range(first_eye) if holder[i] is None]

    def rides(vol):
        if vol.run is not None:
            assert vol.run < first_eye, f"{name}: a part of the body rides an eye"
            return vol.run
        mask = far(vol.shape, COARSE) > 0
        return max(roots, key=lambda i: (flat[i] & mask).sum() + 1e-6 * flat[i].sum())

    top = np.full((COARSE, COARSE), -np.inf)
    whose = np.zeros((COARSE, COARSE), int)
    x, y = grid(COARSE)
    made, layers = [], {}

    def add(vol, z, key, tier, run, bed=0.0):
        i = len(made)
        h, d, cut, tilt = height(vol)
        face = np.where(h > 0, z + (h + cut) * vol.depth + tilt + bed, -np.inf)
        if vol.kind == "body":
            whose[face > top] = i
            np.maximum(top, face, out=top)
        layers.setdefault(key, dict(tier=tier, run=run, kind=vol.kind, vols=[], z=[]))
        layers[key]["vols"].append(i)
        layers[key]["z"].append(float(face.max()) if np.isfinite(face.max()) else 0)
        made.append((vol, z, bed))

    for vol in vols:
        z, bed = vol.z, 0.0
        if z is None:
            under = top[far(vol.shape, COARSE) > 0]
            under = under[np.isfinite(under)]
            z = float(np.percentile(under, 55)) if len(under) else 0.0
            if len(under):
                bed = (laid(top) - z) * vol.drape
            z -= vol.sink
        run = rides(vol)
        add(vol, z, (vol.tier, moving.get(run, -1)), vol.tier, run, bed)
    for n, (ex, ey, *r) in enumerate(o.eyes):
        rx, ry = r[0], r[1] if len(r) > 1 else r[0]
        near = np.hypot(x - ex, y - ey) < 0.4
        host = int(np.bincount(whose[near]).argmax())
        z = float(np.median(top[near])) + made[host][0].mat.fur * 0.55 * (made[host][0].bald <= 0)
        big = look["big"]
        ball = Vol(oval(ex, ey, rx * big, ry * big), look["mat"], puff=look["round"], kind=f"eye{n}")
        base = z - min(rx, ry) * big * look["sunk"]
        tier = max([v.tier for v, _, _ in made if v.kind == "body" and (far(v.shape, COARSE)[near] > 0).all()] or [made[host][0].tier]) + 0.5
        run = first_eye + n
        add(ball, base, (tier, f"eye{n}"), tier, run)
        if n == 0:
            q = max(rx, ry)
            s = 0.8 * q
            bow = np.radians(np.linspace(180, 360, 9))
            arch = line([(ex + q * np.cos(a), ey + 0.5 * q + 1.05 * q * np.sin(a)) for a in bow], 0.72 * q, soft=True)
            cross = line([(ex - s, ey - s), (ex + s, ey + s)], 0.62 * q) + line([(ex + s, ey - s), (ex - s, ey + s)], 0.62 * q)
            for kind, shape in (("arch", arch), ("cross", cross), ("lid", lid(ex, ey, q, look["hang"]))):
                add(Vol(shape, look["mood"], puff=0.9, kind=kind), z - 0.05, (tier, kind), tier, run)
    home = os.path.join(out, name)
    os.makedirs(home, exist_ok=True)
    scene = dict(name=name, eyes=[list(map(float, e)) for e in o.eyes], span=SPAN, vols=[], layers=[], light=look.get("light", 1.0))
    seed = zlib.crc32(name.encode()) % 9973
    for i, (vol, z, bed) in enumerate(made):
        skin = solid(vol, z, bed)
        if skin is None:
            print(f"{name}: volume {i} has no body")
            continue
        colour, relief, glow = coloured(vol, seed + i * 17)
        if vol.kind.startswith("eye"):
            colour, glow = look["paint"](vol, o.eyes[int(vol.kind[3:])], look)
        np.savez(f"{home}/{i}.npz", v=skin[0], f=skin[1], colour=colour.astype(np.float16), relief=relief.astype(np.float16), glow=glow.astype(np.float16))
        m = vol.mat
        scene["vols"].append(dict(
            file=f"{home}/{i}.npz", kind=m.kind, rough=m.rough, metal=m.metal, coat=m.coat, sheen=m.sheen, sss=m.sss, film=m.film, emit=m.emit,
            fur=m.fur, dense=m.dense, comb=m.comb, curl=m.curl, clump=m.clump, thick=m.thick, bald=vol.bald, id=i, body=vol.kind == "body", clear=m.clear, fade=m.fade,
            area=float((far(vol.shape, COARSE) > 0).sum() * (SPAN / COARSE) ** 2)))
    ids = {v["id"] for v in scene["vols"]}
    for (tier, joint), layer in sorted(layers.items(), key=lambda kv: (kv[1]["tier"], max(kv[1]["z"]))):
        scene["layers"].append(dict(tier=layer["tier"], run=int(layer["run"]), kind=layer["kind"], vols=[v for v in layer["vols"] if v in ids]))
    json.dump(scene, open(f"{home}/scene.json", "w"), indent=1)
    return name, len(made), [(l["tier"], l["run"], l["kind"], len(l["vols"])) for l in scene["layers"]]


def main():
    out, names = sys.argv[1], sys.argv[2:] or sorted(CAST)
    with ProcessPoolExecutor(min(14, len(names))) as pool:
        for r in pool.map(mould, [(out, n) for n in names]):
            print(*r)


if __name__ == "__main__":
    main()
