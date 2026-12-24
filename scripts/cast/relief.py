#!/usr/bin/env python3
"""Carve a flat character of the cast into the relief the Colosseum's stage gives it.

The app lights its characters on the GPU, so a picture made outside it (the store header, the search
creative) starts from the flat silhouette of BrandMark. This rounds that silhouette's edges by the
distance to them, lights it from above and to the left, and lays the character's own glow under it.

  scripts/cast/relief.py <flat.png>... <folder>
"""
import os
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image
from scipy import ndimage

MARGIN = 90
BEVEL = 0.019
GLOW = 0.05
LIGHT = np.array([-0.42, -0.62, 0.66])


def height_field(alpha, reach):
    depth = np.clip(ndimage.distance_transform_edt(alpha > 0.5) / reach, 0, 1)
    return ndimage.gaussian_filter(np.sqrt(1 - (1 - depth) ** 2), reach * 0.12) * reach


def normals(height):
    dy, dx = np.gradient(height)
    field = np.dstack([-dx, -dy, np.ones_like(height)])
    return field / np.linalg.norm(field, axis=2, keepdims=True)


def carve(flat):
    pixels = np.pad(np.asarray(flat.convert("RGBA"), dtype=np.float32) / 255, ((MARGIN, MARGIN), (MARGIN, MARGIN), (0, 0)))
    colour, alpha = pixels[..., :3], pixels[..., 3]
    size = alpha.shape[0]
    facing = normals(height_field(alpha, size * BEVEL))
    light = LIGHT / np.linalg.norm(LIGHT)
    half = light + np.array([0, 0, 1])
    half /= np.linalg.norm(half)
    lit = np.clip(facing @ light, 0, 1)[..., None]
    shine = np.clip(facing @ half, 0, 1)[..., None] ** 42
    fall = np.linspace(1.08, 0.84, size)[:, None, None]
    face = np.clip(colour * (0.34 + 0.98 * lit) * fall + shine * 0.3 * (colour * 0.5 + 0.5), 0, 1)
    spread = size * GLOW
    halo = ndimage.gaussian_filter(alpha, spread) * np.where(ndimage.binary_fill_holes(alpha > 0.5), 0.1, 0.42)
    tint = np.dstack([ndimage.gaussian_filter(colour[..., i] * alpha, spread) for i in range(3)])
    tint /= np.maximum(ndimage.gaussian_filter(alpha, spread), 1e-4)[..., None]
    whole = alpha + halo * (1 - alpha)
    blend = (face * alpha[..., None] + tint * (halo * (1 - alpha))[..., None]) / np.maximum(whole, 1e-4)[..., None]
    return Image.fromarray((np.dstack([np.clip(blend, 0, 1), whole]) * 255).round().astype(np.uint8), "RGBA")


def save(path, folder):
    carve(Image.open(path)).save(os.path.join(folder, os.path.basename(path)))


def main():
    *flats, folder = sys.argv[1:]
    os.makedirs(folder, exist_ok=True)
    with ProcessPoolExecutor(8) as pool:
        list(pool.map(save, flats, [folder] * len(flats)))


if __name__ == "__main__":
    main()
