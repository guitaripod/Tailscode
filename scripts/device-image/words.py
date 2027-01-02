#!/usr/bin/env python3
"""Write a tokenizer.json as the sorted tables PaintWords maps: words.py <tokenizer.json> <out>"""
import json
import struct
import sys


def byte_names():
    shown = [*range(33, 127), *range(161, 173), *range(174, 256)]
    names = {byte: chr(byte) for byte in shown}
    spare = 256
    for byte in range(256):
        if byte not in names:
            names[byte] = chr(spare)
            spare += 1
    return names


def main(source, target, text=None):
    """With a text, only the merges that could ever apply to it are kept, for a test to carry."""
    with open(source, encoding="utf-8") as file:
        model = json.load(file)["model"]
    vocabulary = model["vocab"]
    names = byte_names()
    seeds = [vocabulary[names[byte]] for byte in range(256)]
    shown = None if text is None else "".join(names[byte] for byte in text.encode())
    merges = {}
    for rank, pair in enumerate(model["merges"]):
        left, right = pair if isinstance(pair, list) else pair.split(" ")
        if shown is not None and left + right not in shown:
            continue
        key = vocabulary[left] << 32 | vocabulary[right]
        merges.setdefault(key, (rank, vocabulary[left + right]))
    keys = sorted(merges)
    with open(target, "wb") as file:
        file.write(struct.pack("<4I", 0x31575054, len(keys), 0, 0))
        file.write(struct.pack(f"<{len(keys)}Q", *keys))
        file.write(struct.pack(f"<{len(keys)}I", *(merges[key][0] for key in keys)))
        file.write(struct.pack(f"<{len(keys)}I", *(merges[key][1] for key in keys)))
        file.write(struct.pack("<256I", *seeds))


if __name__ == "__main__":
    main(*sys.argv[1:3])
