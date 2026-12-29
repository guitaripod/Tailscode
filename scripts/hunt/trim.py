#!/usr/bin/env python3
"""Cuts the empty canvas off every picture of the tiger: six tenths of one is nothing at all, which every reading of it
paid for. Reads the reels as `pack.py` writes them (version 1) and writes version 2: a picture's own rectangle of the
canvas, its colours cut out of the JPEG without being read (`jpegtran`), and under how much each covers, the way its fur
faces and where it goes next. Run it on what pack.py wrote, then shrink.py, then scripts/embed-art.py."""

import io
import struct
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image

TIGER = Path(__file__).resolve().parents[2] / "TailscodeCore/Sources/CCastArt/tiger"
HEAD, ROW, WIDER = 32, 40, 48
"""How many pixels are left round the tiger, and what a rectangle's edges are multiples of: a colour JPEG is cut at every
sixteenth."""
ROOM, STEP, QUALITY = 6, 16, 78


def grey(blob):
    return np.asarray(Image.open(io.BytesIO(blob)).convert("L"))


def box(alpha, step=STEP, room=ROOM):
    """The rectangle of the canvas that holds all that covers anything, `room` wider and on whole steps."""
    rows, columns = np.where(alpha > 6)
    tall, wide = alpha.shape
    left, top = max(0, columns.min() - room) // step * step, max(0, rows.min() - room) // step * step
    right, foot = min(wide, -(-(columns.max() + 1 + room) // step) * step), min(tall, -(-(rows.max() + 1 + room) // step) * step)
    return int(left), int(top), int(right - left), int(foot - top)


def under(cover, wide, tall, place):
    """The grey picture that goes under one: how much it covers, the way it faces and where it goes, of its rectangle."""
    x, y, w, h = place
    out = np.full((h + h // 2 + h // 4, w), 128, np.uint8)
    out[:h] = cover[y:y + h, x:x + w]
    for part, (into, over) in enumerate(((h, tall), (h + h // 2, tall + tall // 2))):
        k = 2 << part
        for side in (0, 1):
            at = over + y // k, side * (wide // k) + x // k
            out[into:into + h // k, side * (w // k):(side + 1) * (w // k)] = cover[at[0]:at[0] + h // k, at[1]:at[1] + w // k]
    return out


def jpeg(picture, quality=QUALITY):
    out = io.BytesIO()
    Image.fromarray(picture).save(out, "JPEG", quality=quality, optimize=True)
    return out.getvalue()


def cut(blob, place):
    x, y, w, h = place
    return subprocess.run(["jpegtran", "-copy", "none", "-optimize", "-crop", f"{w}x{h}+{x}+{y}"], input=blob, capture_output=True, check=True).stdout


def write(path, head, rows, blobs):
    """A reel of version 2: every row is what is known of a picture, where its two JPEGs lie and its rectangle."""
    table, body, begins = bytearray(), bytearray(), HEAD + len(rows) * WIDER
    kept = {}
    for facts, key, place in rows:
        if key not in kept:
            kept[key] = []
            for blob in blobs[key]:
                kept[key] += [begins + len(body), len(blob)]
                body += blob
        table += facts + struct.pack("<4I4H", *kept[key], *place)
    path.write_bytes(bytes(head[:4]) + struct.pack("<H", 2) + bytes(head[6:HEAD]) + bytes(table) + bytes(body))
    return begins + len(body)


def trim(path):
    film = path.read_bytes()
    version, count, wide, tall = struct.unpack_from("<4H", film, 4)
    if version != 1:
        return None
    rows, blobs, area = [], {}, 0
    for index in range(count):
        at = HEAD + index * ROW
        spans = struct.unpack_from("<4I", film, at + 24)
        colour, cover = film[spans[0]:spans[0] + spans[1]], grey(film[spans[2]:spans[2] + spans[3]])
        place = box(cover[:tall])
        blobs[index] = cut(colour, place), jpeg(under(cover, wide, tall, place))
        rows.append((film[at:at + 24], index, place))
        area += place[2] * place[3]
    size = write(path, film[:HEAD], rows, blobs)
    return f"{path.name}: {count} pictures, {area / count / wide / tall:.0%} of the canvas, {len(film) / 1e6:.2f} to {size / 1e6:.2f} MB"


if __name__ == "__main__":
    for path in sorted((Path(sys.argv[1]) if len(sys.argv) > 1 else TIGER).glob("*.reel")):
        print(trim(path) or f"{path.name} is trimmed already")
