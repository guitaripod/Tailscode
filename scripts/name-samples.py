#!/usr/bin/env python3
"""name-samples.py <sample.txt> <Symbols dir> [app binary] [depth] [least %]: the tree of a
TAILSCODE_SAMPLE_RAW file, outermost first, every system frame named from the symbols Xcode copied
off the phone (~/Library/Developer/Xcode/iOS DeviceSupport/<phone>/Symbols). Runs on a Mac."""
import collections
import os
import subprocess
import sys

path, symbols = sys.argv[1], sys.argv[2]
app = sys.argv[3] if len(sys.argv) > 3 else ""
depth = int(sys.argv[4]) if len(sys.argv) > 4 else 40
least = float(sys.argv[5]) if len(sys.argv) > 5 else 2.0

stacks = [
    [tuple(frame.rsplit("+", 1)) for frame in line.split("\t")][::-1]
    for line in open(path)
    if line.strip()
]
wanted = collections.defaultdict(set)
for stack in stacks:
    for image, offset in stack:
        wanted[image].add(offset)


def binary(image):
    found = symbols + image
    if os.path.exists(found):
        return found
    return app if app and os.path.basename(image) == os.path.basename(app) else None


names = {}
for image, offsets in wanted.items():
    source = binary(image)
    if not source:
        continue
    ordered = sorted(offsets)
    out = subprocess.run(
        ["atos", "-o", source, "-arch", "arm64e" if source != app else "arm64", "-offset"]
        + ["0x" + o for o in ordered],
        capture_output=True, text=True,
    ).stdout.splitlines()
    for offset, name in zip(ordered, out):
        names[(image, offset)] = name.split(" (in ")[0]


def said(frame):
    return names.get(frame) or f"{os.path.basename(frame[0])}+{frame[1]}"


def tree(rows, level, whole):
    if level >= depth:
        return
    parts = collections.defaultdict(list)
    for row in rows:
        if len(row) > level:
            parts[row[level]].append(row)
    for name, inside in sorted(parts.items(), key=lambda p: -len(p[1])):
        share = 100 * len(inside) / whole
        if share < least:
            continue
        print(f"{share:5.1f} {'  ' * min(level, 40)}{name}")
        tree(inside, level + 1, whole)


tree([[said(f) for f in s] for s in stacks], 0, len(stacks))
