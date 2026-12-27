"""Fetches what the lake is made of into the folder `$LAKE` names: 3 GB the first time, only what is missing after that.

  LAKE=FOLDER python3 parts.py

Trees, stones, furniture, surfaces and skies are Poly Haven's, all CC0. The mountains are the Sawtooth Range in Idaho, out of
the open terrain tiles. Every sky is kept a second time as air spreads it, soft and with no sun in it: that is the light of
the haze over the water.
"""

import concurrent.futures
import hashlib
import io
import json
import math
import os
import pathlib
import urllib.request

import numpy as np
import OpenEXR
from PIL import Image
from scipy.ndimage import gaussian_filter

LAKE = pathlib.Path(os.environ["LAKE"]).resolve()
HERE = pathlib.Path(__file__).resolve().parent
SHOP, TERRAIN = "https://api.polyhaven.com/files", "https://s3.amazonaws.com/elevation-tiles-prod/terrarium"
SURFACES = ("dark_wooden_planks", "grey_roof_01", "old_wooden_floor_02", "rustic_stone_wall_02", "wood_planks")
MODELS = {
    "fir_tree_01": "2k", "pine_tree_01": "1k", "fir_sapling_medium": "2k", "grass_medium_01": "1k", "rock_moss_set_02": "2k", "Camera_01": "2k",
    "Shelf_01": "2k", "decorative_book_set_01": "2k", "mantel_clock_01": "2k", "modern_arm_chair_01": "2k", "potted_plant_02": "2k", "potted_plant_04": "2k",
    "wooden_lantern_01": "2k",
}
RANGE = {"lat": 44.10, "lon": -114.97, "across": 24_000, "zoom": 14}


def got(url: str, most: int = 50_000_000) -> bytes:
    """What an address answers with."""
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "asset-fetch/1.0"}), timeout=120) as answer:
        return answer.read(most)


def fetched(url: str, path: pathlib.Path, md5: str) -> str | None:
    """Puts one file in its place unless it is there already, and names it when it was fetched."""
    if path.exists() and hashlib.file_digest(path.open("rb"), "md5").hexdigest() == md5:
        return None
    path.parent.mkdir(parents=True, exist_ok=True)
    part, seen = path.with_suffix(path.suffix + ".part"), hashlib.md5()
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "asset-fetch/1.0"}), timeout=120) as answer, part.open("wb") as out:
        while block := answer.read(1 << 20):
            out.write(block)
            seen.update(block)
    if seen.hexdigest() != md5:
        raise ValueError(f"{url} is not what it was said to be")
    part.replace(path)
    return path.name


def wanted() -> list[tuple[str, pathlib.Path, str]]:
    """Every file the world opens: where it is had, where it goes and what it should be."""
    files, jobs = LAKE / "files", []
    for name in SURFACES:
        there = json.loads(got(f"{SHOP}/{name}"))
        jobs += [((one := there[part]["2k"]["jpg"])["url"], files / name / f"{part}.jpg", one["md5"]) for part in ("Diffuse", "nor_gl", "Rough")]
    for name, size in MODELS.items():
        whole, home = json.loads(got(f"{SHOP}/{name}"))["blend"][size]["blend"], (files / name).resolve()
        jobs.append((whole["url"], files / name / f"{name}_{size}.blend", whole["md5"]))
        for inside, one in whole.get("include", {}).items():
            place = (home / inside).resolve()
            if not place.is_relative_to(home):
                raise ValueError(f"{name} wants to be written to {inside}")
            jobs.append((one["url"], place, one["md5"]))
    for name in sorted({hour["sky"] for hour in json.loads((HERE / "hours.json").read_text()).values()}):
        one = json.loads(got(f"{SHOP}/{name}"))["hdri"]["8k"]["exr"]
        jobs.append((one["url"], files / name / f"{name}_8k.exr", one["md5"]))
    return jobs


def softened(sky: pathlib.Path) -> str | None:
    """Keeps a sky beside itself with its sun taken down and everything run together, the lower half a mirror of the upper."""
    soft = sky.with_name(sky.name.replace("_8k", "_soft"))
    if soft.exists():
        return None
    with OpenEXR.File(str(sky)) as kept:
        channels = kept.channels()
        light = (channels["RGB"] if "RGB" in channels else channels["RGBA"]).pixels[..., :3].astype(np.float32)
    high, wide, _ = light.shape
    light = np.minimum(light, np.percentile(light[:high // 2], 99.0) * 1.6)
    k = wide // 256
    small = light[:high // k * k, :wide // k * k].reshape(high // k, k, wide // k, k, 3).mean((1, 3))
    over = small[:64]
    whole = gaussian_filter(np.concatenate([over, over[::-1]]), (2.2, 7, 0), mode=("nearest", "wrap", "nearest"))
    OpenEXR.File({"compression": OpenEXR.ZIP_COMPRESSION, "type": OpenEXR.scanlineimage}, {"RGB": whole.astype(np.float32)}).write(str(soft))
    return soft.name


def height(at: tuple[int, int, int]) -> np.ndarray:
    """One terrain tile in metres."""
    zoom, x, y = at
    red, green, blue = np.moveaxis(np.asarray(Image.open(io.BytesIO(got(f"{TERRAIN}/{zoom}/{x}/{y}.png", 2_000_000))).convert("RGB")).astype(np.float64), -1, 0)
    return red * 256 + green + blue / 256 - 32768


def measured(lat: float, lon: float, across: float, zoom: int) -> np.ndarray:
    """The height of a square of the earth, `across` metres wide round a place."""
    many = 2 ** zoom
    x, y = (lon + 180) / 360 * many, (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * many
    step = 40075016.686 * math.cos(math.radians(lat)) / many / 256
    half = across / 2 / step / 256
    xs, ys = (range(math.floor(c - half), math.floor(c + half) + 1) for c in (x, y))
    with concurrent.futures.ThreadPoolExecutor(12) as pool:
        tiles = list(pool.map(height, [(zoom, i, j) for j in ys for i in xs]))
    whole = np.block([[tiles[row * len(xs) + column] for column in range(len(xs))] for row in range(len(ys))])
    middle, reach = ((x - xs[0]) * 256, (y - ys[0]) * 256), across / 2 / step
    return whole[round(middle[1] - reach):round(middle[1] + reach), round(middle[0] - reach):round(middle[0] + reach)].astype(np.float32)


def main():
    """Fetches the files, softens the skies and measures the mountains."""
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        for name in pool.map(lambda job: fetched(*job), wanted()):
            if name:
                print(name, flush=True)
    for sky in sorted((LAKE / "files").glob("*/*_8k.exr")):
        if name := softened(sky):
            print(name, flush=True)
    if not (LAKE / "range.npy").exists():
        np.save(LAKE / "range.npy", measured(**RANGE))
        print("range.npy", flush=True)
    print("everything the lake is made of is in", LAKE)


if __name__ == "__main__":
    main()
