#!/usr/bin/env python3
"""Writes the C that carries the raid's art: one file for every folder in CRaidArt, and the list of
them. Run it after a file is added, renamed or taken away; a file whose bytes changed needs nothing,
because the compiler follows what it embeds. `--check` says whether what is there is what it would
write."""

import re
import sys
from pathlib import Path

HOME = Path(__file__).resolve().parent.parent / "TailscodeCore" / "Sources" / "CRaidArt"


def shelf(folder):
    files = sorted(p for p in folder.rglob("*") if p.is_file() and not p.name.startswith("."))
    names = [p.relative_to(HOME).as_posix() for p in files]
    symbols = [re.sub(r"[^a-z0-9_]", "_", name.lower().replace("/", "__")) for name in names]
    lines = ['#include "shelf.h"', "", '#pragma clang diagnostic ignored "-Wc23-extensions"', ""]
    for name, mark in zip(names, symbols):
        lines += [f"static const _Alignas(16) uint8_t {mark}[] = {{", f'#embed "{name}"', "};"]
    lines += ["", "static const TSRaidFile files[] = {"]
    lines += [f'    {{"{name}", {mark}, sizeof {mark}}},' for name, mark in zip(names, symbols)]
    lines += ["};", "", f"const TSRaidShelf ts_raid_{folder.name} = {{files, sizeof files / sizeof *files}};", ""]
    return "\n".join(lines)


def wanted():
    folders = [p for p in sorted(HOME.iterdir()) if p.is_dir() and p.name != "include" and any(q.is_file() for q in p.rglob("*"))]
    made = {f"{folder.name}.c": shelf(folder) for folder in folders}
    listing = ['#include "shelf.h"', ""]
    listing += [f"extern const TSRaidShelf ts_raid_{folder.name};" for folder in folders]
    listing += ["", "static const TSRaidShelf *const shelves[] = {"]
    listing += [f"    &ts_raid_{folder.name}," for folder in folders]
    listing += ["};", ""]
    made["shelves.h"] = "\n".join(listing)
    return made


def main():
    made = wanted()
    stale = [name for name, text in made.items() if not (HOME / name).exists() or (HOME / name).read_text() != text]
    if "--check" in sys.argv:
        if stale:
            sys.exit(f"raid-art: {', '.join(stale)} not as the folders are; run scripts/raid-art.py")
        print(f"raid-art: {len(made) - 1} shelves as the folders are")
        return
    for name in stale:
        (HOME / name).write_text(made[name])
    print("raid-art: wrote " + (", ".join(stale) or "nothing"))


main()
