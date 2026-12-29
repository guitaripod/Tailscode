#!/usr/bin/env python3
"""Writes tiger/small: every film once more at half the size, for a window in which the tiger is as large as a fingertip.
Reading a picture costs what it measures, and that window is up for as long as Home is. Everything that is said about a
picture stays in the measure of the large one. A gallop is shown there with every fourth of its pictures, so the others
are not kept twice. Run it after a film changed, then scripts/embed-art.py."""

import io
import struct
from pathlib import Path

import numpy as np
from PIL import Image

TIGER = Path(__file__).resolve().parents[2] / "TailscodeCore/Sources/CCastArt/tiger"
HEAD, ROW, QUALITY = 32, 40, 80
EVERY = {"gallop": 4}


def half(blob):
    """The JPEG in `blob` with the mean of every four of its pixels."""
    picture = np.asarray(Image.open(io.BytesIO(blob))).astype(np.uint16)
    small = (picture[::2, ::2] + picture[1::2, ::2] + picture[::2, 1::2] + picture[1::2, 1::2] + 2) >> 2
    out = io.BytesIO()
    Image.fromarray(small.astype(np.uint8)).save(out, "JPEG", quality=QUALITY, optimize=True)
    return out.getvalue()


def shrink(path):
    film = path.read_bytes()
    count, wide, tall = struct.unpack_from("<3H", film, 6)
    head = bytearray(film[:HEAD])
    struct.pack_into("<2H", head, 8, wide // 2, tall // 2)
    table, blobs, where, every = bytearray(), bytearray(), {}, EVERY.get(path.stem, 1)
    for index in range(count):
        at, kept = HEAD + index * ROW, min(index // every * every, count - 1)
        if kept not in where:
            spans = struct.unpack_from("<4I", film, HEAD + kept * ROW + 24)
            where[kept] = []
            for start, length in (spans[:2], spans[2:]):
                small = half(film[start:start + length])
                where[kept] += [HEAD + count * ROW + len(blobs), len(small)]
                blobs += small
        table += film[at:at + 24] + struct.pack("<4I", *where[kept])
    out = path.parent / "small" / path.name
    out.parent.mkdir(exist_ok=True)
    out.write_bytes(bytes(head) + bytes(table) + bytes(blobs))
    return len(film), out.stat().st_size


if __name__ == "__main__":
    sizes = [shrink(path) for path in sorted(TIGER.glob("*.reel"))]
    print(f"{len(sizes)} films, {sum(a for a, _ in sizes) / 1e6:.1f} MB at full size, {sum(b for _, b in sizes) / 1e6:.1f} MB small")
