#!/usr/bin/env python3
"""Gives an extension the words it can say, and none of the app's others.

Every bundle looks its words up in its own catalog, so each of the four extensions used to carry all nine
thousand of the app's in sixteen languages: fourteen megabytes apiece, for the few hundred an extension says.
This is the build phase that writes an extension's `Localizable.strings` in their place. It reads the Swift
files the target compiles, keeps the keys of `Resources/Localizable.xcstrings` that one of their literals can
be, and has Apple's own tool compile those.

  scripts/extension-strings.py                            as a build phase, from Xcode's environment
  scripts/extension-strings.py --files LIST --out FOLDER  the same by hand; LIST names one Swift file a line
  scripts/extension-strings.py --files LIST --keys        only print the keys

A literal counts wherever it stands, so a key chosen by a condition or kept in a table is found, and one with
an interpolation matches the key whose format it becomes. Keeping a word too many costs a few bytes; what
would cost a translation is a key put together from a value no file of the target spells, and no extension
has one.
"""
import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "Resources" / "Localizable.xcstrings"
SPECIFIER = r"%(?:\d+\$)?(?:ll|l|hh|h|\.\d+)?[@dDfsSuUxXcC]"
HOLE = "\0"
ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "0": "\0", '"': '"', "'": "'", "\\": "\\"}


def literals(text: str):
    """Every string literal of a Swift file, those joined by `+` also as one, an interpolation as HOLE."""
    at, size = 0, len(text)
    run, joins = None, False
    while at < size:
        two = text[at : at + 2]
        if two == "//":
            at = text.find("\n", at)
            at = size if at < 0 else at
            continue
        if two == "/*":
            at = text.find("*/", at)
            at = size if at < 0 else at + 2
            continue
        opening = re.compile(r'(#*)("""|")').match(text, at)
        if not opening:
            if not text[at].isspace():
                joins = text[at] == "+" and run is not None
                if not joins:
                    run = None
            at += 1
            continue
        said, inner, at = literal(text, opening)
        yield said
        yield from inner
        if joins and run is not None:
            run += said
            yield run
        else:
            run = said
        joins = False


def literal(text: str, opening):
    """One literal from its opening quotes: its words, the literals inside its interpolations, where it ends."""
    hashes, quotes = opening.group(1), opening.group(2)
    closing, escape = quotes + hashes, "\\" + hashes
    at, said, inner = opening.end(), [], []
    while at < len(text) and not text.startswith(closing, at):
        if not text.startswith(escape, at):
            said.append(text[at])
            at += 1
            continue
        at += len(escape)
        if text[at] == "(":
            end = closed(text, at)
            inner += list(literals(text[at + 1 : end - 1]))
            said.append(HOLE)
            at = end
        elif text.startswith("u{", at):
            end = text.index("}", at)
            said.append(chr(int(text[at + 2 : end], 16)))
            at = end + 1
        elif text[at] == "\n":
            said.append("\\\n")
            at += 1
        else:
            said.append(ESCAPES.get(text[at], text[at]))
            at += 1
    words = "".join(said)
    return (block(words) if quotes == '"""' else words), inner, at + len(closing)


def closed(text: str, at: int) -> int:
    """Where the parenthesis that opens at `at` has closed, past any literal inside it."""
    depth = 0
    while at < len(text):
        opening = re.compile(r'(#*)("""|")').match(text, at)
        if opening:
            at = literal(text, opening)[2]
            continue
        depth += {"(": 1, ")": -1}.get(text[at], 0)
        at += 1
        if depth == 0:
            return at
    return at


def block(words: str) -> str:
    """A multi-line literal without the indentation of its closing quotes and the line breaks it escapes."""
    lines = words.split("\n")[1:]
    margin = len(lines[-1]) if lines and not lines[-1].strip() else 0
    return "\n".join(line[margin:] for line in lines[:-1]).replace("\\\n", "")


def keys(files, catalog):
    """The catalog's keys that the files can ask for."""
    whole, holed = set(), set()
    for file in files:
        for said in literals(Path(file).read_text(encoding="utf-8")):
            (holed if HOLE in said else whole).add(said)
    found = {key for key in catalog if key in whole}
    shapes = {}
    for key in catalog:
        if "%" in key:
            shapes.setdefault(re.sub(SPECIFIER, HOLE, key).replace("%%", "%"), []).append(key)
    for said in holed:
        found.update(shapes.get(said, []))
    return found


def compiled(catalog, kept, out: Path):
    """Has xcstringstool write the kept keys' strings into `out`, one folder a language."""
    part = dict(catalog, strings={key: catalog["strings"][key] for key in sorted(kept)})
    with tempfile.TemporaryDirectory() as scratch:
        source = Path(scratch) / CATALOG.name
        source.write_text(json.dumps(part, ensure_ascii=False), encoding="utf-8")
        subprocess.run(
            ["xcrun", "xcstringstool", "compile", str(source), "--output-directory", str(out),
             "--serialization-format", "binary"],
            check=True, stdout=subprocess.DEVNULL)


def phase():
    """The Swift files and the folder of the target Xcode is building."""
    env = os.environ
    arch = env["ARCHS"].split()[0]
    files = Path(env["OBJECT_FILE_DIR_normal"]) / arch / (env["PRODUCT_MODULE_NAME"] + ".SwiftFileList")
    return files, Path(env["TARGET_BUILD_DIR"]) / env["UNLOCALIZED_RESOURCES_FOLDER_PATH"], Path(env["DERIVED_FILE_DIR"])


def main():
    ask = argparse.ArgumentParser()
    ask.add_argument("--files", type=Path)
    ask.add_argument("--out", type=Path)
    ask.add_argument("--keys", action="store_true")
    given = ask.parse_args()
    files, out, notes = (given.files, given.out, None) if given.files else phase()
    names = [name.replace("\\ ", " ") for name in files.read_text().splitlines() if name.strip()]
    text = CATALOG.read_bytes()
    catalog = json.loads(text)
    kept = keys(names, catalog["strings"])
    if given.keys:
        print(json.dumps(sorted(kept), ensure_ascii=False, indent=1))
        return
    if not kept:
        sys.exit("error: no word of the catalog is in the files of %s" % files)
    made = hashlib.sha256(text + "\0".join(sorted(kept)).encode()).hexdigest()
    note = notes / "extension-strings" if notes else None
    if note and note.exists() and note.read_text() == made and (out / "de.lproj" / "Localizable.strings").exists():
        return
    compiled(catalog, kept, out)
    if note:
        note.parent.mkdir(parents=True, exist_ok=True)
        note.write_text(made)
    print("%d of %d words" % (len(kept), len(catalog["strings"])))


if __name__ == "__main__":
    main()
