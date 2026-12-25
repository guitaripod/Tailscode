"""A contact sheet of fired characters on a dark and a light canvas, large and as small as a list shows them.

  sheet.py OUT picture.png name…
"""
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image

import glaze


def main():
    out, to, names = sys.argv[1], sys.argv[2], sys.argv[3:]
    big, across = 360, min(6, len(names))
    rows = (len(names) + across - 1) // across
    page = np.zeros((rows * (big + 110), across * big, 3), np.float32)
    dark, light = np.array([14, 15, 22]) / 255, np.array([250, 250, 252]) / 255
    with ProcessPoolExecutor(12) as pool:
        made = list(pool.map(glaze.whole, [f"{out}/{n}" for n in names]))
    for i, (colour, a) in enumerate(made):
        rgba = Image.fromarray((np.dstack([colour, a]) * 255).round().astype("u1"), "RGBA")
        y, x = i // across * (big + 110), i % across * big
        def lay(size, at, ground):
            """Lays the character at one size on one canvas."""
            p = np.asarray(rgba.resize((size, size), Image.LANCZOS), np.float32) / 255
            q = page[at[0]:at[0] + size, at[1]:at[1] + size]
            q[:] = p[..., :3] * p[..., 3:] + ground * (1 - p[..., 3:])
        page[y:y + big, x:x + big] = dark
        page[y + big:y + big + 110, x:x + big // 2] = dark
        page[y + big:y + big + 110, x + big // 2:x + big] = light
        lay(big, (y, x), dark)
        for k, ground in enumerate((dark, light)):
            at = x + k * big // 2
            lay(100, (y + big + 5, at + 2), ground)
            lay(56, (y + big + 27, at + 103), ground)
            lay(18, (y + big + 45, at + 161), ground)
    Image.fromarray((page.clip(0, 1) * 255).round().astype("u1")).save(to)


main()
