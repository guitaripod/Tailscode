"""Lights the metal of framed devices like the room they stand in, and leaves what their screens show alone.

  python3 dim.py FOLDER/desk

Turns NAME.png, as the `frames` CLI made it, into NAME_dim.png, which is what `desk.json` names.
"""
import sys

import numpy as np
from PIL import Image

GLASS = {"book": (190, 10, 1810, 1121), "pad": (12, 12, 1788, 1367), "phone": (26, 21, 874, 1844), "display": (119, 118, 5239, 2998)}
WARM = np.array([0.50, 0.42, 0.35])


def main():
    for name, (left, top, right, foot) in GLASS.items():
        path = f"{sys.argv[1]}/{name}.png"
        picture = np.asarray(Image.open(path).convert("RGBA")).astype(np.float32)
        metal = np.ones(picture.shape[:2], bool)
        metal[top:foot, left:right] = False
        picture[metal, :3] *= WARM
        Image.fromarray(np.clip(picture + 0.5, 0, 255).astype(np.uint8)).save(f"{sys.argv[1]}/{name}_dim.png")


main()
