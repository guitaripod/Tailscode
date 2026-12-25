#!/usr/bin/env python3
"""Writes the C that carries the app's art: for the raid (CRaidArt) and the cast (CCastArt) one file for every folder
in it, and the list of them. Run it after a file is added, renamed or taken away; a file whose bytes changed needs
nothing, because the compiler follows what it embeds. `--check` says whether what is there is what it would write."""

import re
import sys
from pathlib import Path

SOURCES = Path(__file__).resolve().parent.parent / "TailscodeCore" / "Sources"
HOMES = {"CRaidArt": "Raid", "CCastArt": "Cast"}


def shelf(home, tag, folder):
    files = sorted(p for p in folder.rglob("*") if p.is_file() and not p.name.startswith("."))
    names = [p.relative_to(home).as_posix() for p in files]
    symbols = [re.sub(r"[^a-z0-9_]", "_", name.lower().replace("/", "__")) for name in names]
    lines = ['#include "shelf.h"', "", '#pragma clang diagnostic ignored "-Wc23-extensions"', ""]
    for name, mark in zip(names, symbols):
        lines += [f"static const _Alignas(16) uint8_t {mark}[] = {{", f'#embed "{name}"', "};"]
    lines += ["", f"static const TS{tag}File files[] = {{"]
    lines += [f'    {{"{name}", {mark}, sizeof {mark}}},' for name, mark in zip(names, symbols)]
    lines += ["};", "", f"const TS{tag}Shelf ts_{tag.lower()}_{folder.name} = {{files, sizeof files / sizeof *files}};", ""]
    return "\n".join(lines)


def wanted(home, tag):
    folders = [p for p in sorted(home.iterdir()) if p.is_dir() and p.name != "include" and any(q.is_file() for q in p.rglob("*"))]
    made = {home / f"{folder.name}.c": shelf(home, tag, folder) for folder in folders}
    listing = ['#include "shelf.h"', ""]
    listing += [f"extern const TS{tag}Shelf ts_{tag.lower()}_{folder.name};" for folder in folders]
    listing += ["", f"static const TS{tag}Shelf *const shelves[] = {{"]
    listing += [f"    &ts_{tag.lower()}_{folder.name}," for folder in folders]
    listing += ["};", ""]
    made[home / "shelves.h"] = "\n".join(listing)
    return made


def main():
    made = {path: text for name, tag in HOMES.items() for path, text in wanted(SOURCES / name, tag).items()}
    stale = [path for path, text in made.items() if not path.exists() or path.read_text() != text]
    named = ", ".join(path.relative_to(SOURCES).as_posix() for path in stale)
    if "--check" in sys.argv:
        if stale:
            sys.exit(f"embed-art: {named} not as the folders are; run scripts/embed-art.py")
        print(f"embed-art: {len(made) - len(HOMES)} shelves as the folders are")
        return
    for path in stale:
        path.write_text(made[path])
    print("embed-art: wrote " + (named or "nothing"))


main()
