#!/usr/bin/env python3
"""Writes tiger/small: every film once more at half the size, for a window in which the tiger is as large as a fingertip.
Reading a picture costs what it measures, and that window is up for as long as Home is. Everything that is said about a
picture stays in the measure of the large one, and its rectangle is in that of its own canvas. A gallop is shown there
with every fourth of its pictures, so the others are not kept twice. Run it after trim.py, then scripts/embed-art.py."""

import io
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image

from trim import HEAD, TIGER, WIDER, box, grey, jpeg, write

QUALITY = 80
EVERY = {"gallop": 4}


def half(picture):
    """The mean of every four of its pixels."""
    picture = picture.astype(np.uint16)
    return ((picture[::2, ::2] + picture[1::2, ::2] + picture[::2, 1::2] + picture[1::2, 1::2] + 2) >> 2).astype(np.uint8)


def widened(picture, place, wide, tall):
    """The picture back on its canvas, its edges carried on to all of it."""
    x, y, w, h = place
    around = ((y, tall - y - h), (x, wide - x - w)) + ((0, 0),) * (picture.ndim - 2)
    return np.pad(picture, around, "edge")


def shrink(path):
    film = path.read_bytes()
    version, count, wide, tall = struct.unpack_from("<4H", film, 4)
    assert version == 2, f"{path.name} is not trimmed"
    head, every, rows, blobs, places = bytearray(film[:HEAD]), EVERY.get(path.stem, 1), [], {}, {}
    struct.pack_into("<2H", head, 8, wide // 2, tall // 2)
    for index in range(count):
        at, kept = HEAD + index * WIDER, min(index // every * every, count - 1)
        if kept not in blobs:
            spans = struct.unpack_from("<4I4H", film, HEAD + kept * WIDER + 24)
            place, colour = spans[4:], np.asarray(Image.open(io.BytesIO(film[spans[0]:spans[0] + spans[1]])))
            under = grey(film[spans[2]:spans[2] + spans[3]])
            w, h = place[2:]
            alpha = np.zeros((tall, wide), np.uint8)
            alpha[place[1]:place[1] + h, place[0]:place[0] + w] = under[:h]
            alpha, skin = half(alpha), half(widened(colour, place, wide, tall))
            small = box(alpha, room=4)
            x, y, a, b = small
            out = np.full((b + b // 2 + b // 4, a), 128, np.uint8)
            out[:b] = alpha[y:y + b, x:x + a]
            for part, (into, over) in enumerate(((b, h), (b + b // 2, h + h // 2))):
                k = 2 << part
                for side in (0, 1):
                    one = tuple(v // k for v in place)
                    way = half(widened(under[over:over + h // k, side * (w // k):(side + 1) * (w // k)], one, wide // k, tall // k))
                    out[into:into + b // k, side * (a // k):(side + 1) * (a // k)] = way[y // k:y // k + b // k, x // k:x // k + a // k]
            blobs[kept], places[kept] = (jpeg(skin[y:y + b, x:x + a], QUALITY), jpeg(out, QUALITY)), small
        rows.append((film[at:at + 24], kept, places[kept]))
    out = path.parent / "small" / path.name
    out.parent.mkdir(exist_ok=True)
    return len(film), write(out, head, rows, blobs)


if __name__ == "__main__":
    sizes = [shrink(path) for path in sorted((Path(sys.argv[1]) if len(sys.argv) > 1 else TIGER).glob("*.reel"))]
    print(f"{len(sizes)} films, {sum(a for a, _ in sizes) / 1e6:.1f} MB at full size, {sum(b for _, b in sizes) / 1e6:.1f} MB small")
