"""Fired layers as pictures: tone mapped, and laid over one another as the app lays them."""
import json
import os
import sys

import numpy as np
import OpenEXR
from scipy import ndimage

sys.path.append(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import lantern_plan  # noqa: E402
import starmetal_plan  # noqa: E402

UNIT = float(os.environ.get("CAST_UNIT", 512 / 24))
REST = 0.30


def neutral(c):
    """Khronos PBR Neutral: a colour kept as it is until it nears white, and let go of its hue only there."""
    start, desat = 0.8 - 0.04, 0.15
    x = c.min(-1, keepdims=True)
    c = c - np.where(x < 0.08, x - 6.25 * x * x, 0.04)
    peak = c.max(-1, keepdims=True)
    d = 1 - start
    low = 1 - d * d / (peak + d - start)
    pressed = c * low / np.maximum(peak, 1e-6)
    g = 1 - 1 / (desat * (peak - low) + 1)
    return np.where(peak < start, c, pressed + (low - pressed) * g)


def screen(c):
    c = np.clip(neutral(np.maximum(c, 0)), 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


def layer(home, n):
    """A fired layer: its colour as shown and how much it covers, and which way it faces: right, up, toward the eye."""
    parts = {}
    for p in OpenEXR.File(f"{home}/layer{n}.exr").parts:
        for k, v in p.channels.items():
            parts[k] = np.asarray(v.pixels, np.float32)
    light = parts["ViewLayer.Combined"]
    a = np.clip(light[..., 3], 0, 1)
    colour = light[..., :3] / np.maximum(a, 1e-3)[..., None]
    facing = np.stack([parts["ViewLayer.Normal.X"], parts["ViewLayer.Normal.Z"], -parts["ViewLayer.Normal.Y"]], -1)
    facing = facing / np.maximum(np.linalg.norm(facing, axis=-1, keepdims=True), 1e-3)
    return screen(colour), a, facing


def scene(home): return json.load(open(f"{home}/scene.json"))


def shine(home, n):
    """A layer that is nothing but light: how bright each bit of it is, with the glow that light has round it. What
    colour it is and how strongly it burns are the app's to say."""
    colour, a, facing = layer(home, n)
    raw = colour.max(-1) * a
    return np.ones_like(colour), np.clip(raw + 0.35 * ndimage.gaussian_filter(raw, 0.45 * UNIT), 0, 1), np.zeros_like(facing) + (0, 0, 1)


def climbed(home, level):
    """How strongly the light burns over every part of the picture at a level, as Core's SculptGlow has it: up a forged
    piece from its foot, and out from the heart of a lantern."""
    name = os.path.basename(home)
    animal = next((a for a in lantern_plan.LAMPS if name.endswith(a)), None)
    top, low = (0, 0.24, 0.44, 0.64, 0.84, 1.3)[level], 0.30 - (0.06 if animal else 0.11) * min(level, 1)
    if not level: return REST
    n = round(scene(home)["span"] * UNIT)
    at = (np.arange(n) + 0.5) / UNIT - (n / UNIT / 2 - 12)
    if animal:
        x, y = lantern_plan.seen(lantern_plan.lit(animal)[0][0])
        along, soft = np.hypot(at[None] - x, at[:, None] - y) / 17, 0.40
    else:
        along, soft = np.repeat((23.3 - at)[:, None] / 23, n, 1), 0.14
    k = np.clip((top - along) / soft + 0.5, 0, 1)
    return low + (0.86 + 0.05 * level - low) * k * k * (3 - 2 * k)


def burning(home, bright, power):
    """What `Core`'s SculptGlow makes of a layer of light as strong as `power` says, all over or place by place: the
    colour of the army or of the paper, and where it is hottest white, or in a lantern a candle's."""
    v, name = bright * power, os.path.basename(home)
    lamp = any(name.startswith(k) for k in lantern_plan.LIGHT)
    tint = next(np.array([int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)]) for k, h in {**starmetal_plan.LIGHT, **lantern_plan.LIGHT}.items() if name.startswith(k))
    core, start, over, share = (np.array([1, 0.94, 0.80]), 0.56, 0.46, 0.85) if lamp else (np.ones(3), 0.80, 0.30, 0.7)
    return tint + (core - tint) * (np.clip((v - start) / over, 0, 1) * share)[..., None], np.clip(v * 1.15, 0, 1)


def clearness(s, l):
    """How much of a layer covers what is behind it: glass and jelly let some through, and a beam thins out with
    its distance from where it is thrown."""
    mine = [v for v in s["vols"] if v["id"] in l["vols"]]
    clear = min([v["clear"] for v in mine] or [1.0])
    for x, y, reach in [v["fade"] for v in mine if v.get("fade")][:1]:
        n = round(s["span"] * UNIT)
        at = (np.arange(n) + 0.5) / UNIT - (s["span"] / 2 - 12)
        clear = clear * np.clip(1 - np.hypot(at[None] - x, at[:, None] - y) / reach, 0, 1) ** 0.6
    return clear


def thrown(above):
    """What is left of the light beside something that stands out by its own thickness: its shadow falls down and to the right."""
    cast = ndimage.gaussian_filter(ndimage.shift(above, (0.42 * UNIT, 0.2 * UNIT), order=1), 0.62 * UNIT)
    close = ndimage.gaussian_filter(above, 0.22 * UNIT)
    return np.clip(1 - 0.62 * cast - 0.30 * close, 0.2, 1)


def shaded(s, fired):
    """Every layer with the soft shadow of what stands before it. An eye, which shuts and turns into other things,
    carries its shadow with it round its edge and leaves none on the face."""
    out = []
    for n, (colour, a, facing) in enumerate(fired):
        l = s["layers"][n]
        if l["kind"] == "vein":
            out.append((colour, a, facing))
            continue
        if l["kind"] != "body":
            face = np.max([fired[m][1] for m in range(n) if s["layers"][m]["kind"] == "body"], 0)
            halo = (1 - thrown(a)) * 0.72 * face * (1 - a)
            whole = a + halo
            out.append((colour * (a / np.maximum(whole, 1e-3))[..., None], whole, facing))
            continue
        above = np.zeros_like(a)
        for m in range(n + 1, len(fired)):
            if s["layers"][m]["kind"] == "body" and s["layers"][m]["tier"] > l["tier"]:
                above = np.maximum(above, fired[m][1])
        out.append((colour * thrown(above)[..., None] ** np.array([1.0, 1.06, 0.92]), a, facing))
    return out


def fired(home):
    """All of a character's layers, back to front, each as it is seen among the others."""
    s = scene(home)
    return s, shaded(s, [(shine if l["kind"] == "vein" else layer)(home, n) for n, l in enumerate(s["layers"])])


def whole(home, level=0):
    """The character at rest, as a straight-alpha picture, the light in one that has any standing at `level`."""
    s, layers = fired(home)
    out, cover = None, None
    for l, (c, a, _) in zip(s["layers"], layers):
        if l["kind"] in ("arch", "cross", "lid"):
            continue
        a = a * clearness(s, l)
        if l["kind"] == "vein":
            c, a = burning(home, a, climbed(home, level))
        if out is None:
            out, cover = np.zeros_like(c), np.zeros_like(a)
        out = c * a[..., None] + out * (1 - a[..., None])
        cover = a + cover * (1 - a)
    return out / np.maximum(cover, 1e-3)[..., None], cover
