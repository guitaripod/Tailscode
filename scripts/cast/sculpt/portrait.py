"""Fired characters as pictures to stand in the store's art: at rest, on nothing, 36 units square about the middle.

  CAST_UNIT=48 [CAST_LEVEL=4] portrait.py OUT FOLDER name…      writes FOLDER/<name>.webp

Fire them that large first, with the same CAST_UNIT, into an OUT of their own: the pages the app carries are 21⅓.
CAST_LEVEL is the level of power the light in one that has any stands at, none unless it says so.
"""
import os
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image

import glaze

SIDE = 36
LEVEL = int(os.environ.get("CAST_LEVEL", 0))


def save(job):
    home, to = job
    colour, cover = glaze.whole(home, LEVEL)
    have, want = cover.shape[0], round(SIDE * glaze.UNIT)
    page = np.zeros((want, want, 4), np.float32)
    cut = max(0, (have - want) // 2)
    seen = np.dstack([colour, cover])[cut:cut + want, cut:cut + want]
    at = (want - seen.shape[0]) // 2
    page[at:at + seen.shape[0], at:at + seen.shape[1]] = seen
    Image.fromarray((page.clip(0, 1) * 255).round().astype("u1"), "RGBA").save(to, quality=92, method=6)


def main():
    out, folder, names = sys.argv[1], sys.argv[2], sys.argv[3:] or sorted(os.listdir(sys.argv[1]))
    os.makedirs(folder, exist_ok=True)
    jobs = [(f"{out}/{n}", f"{folder}/{n}.webp") for n in names if os.path.exists(f"{out}/{n}/layer0.exr")]
    with ProcessPoolExecutor(8) as pool:
        list(pool.map(save, jobs))
    print(f"{len(jobs)} portraits in {folder}")


main()
