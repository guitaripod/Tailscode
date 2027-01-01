#!/usr/bin/env python3
"""Puts the raid's art and score into the one file the iPhone and iPad app fetches.

  scripts/raid-pack.py FOLDER     writes raid-<digest>.pack.gz into FOLDER and RaidPack+Published.swift beside RaidPack
  scripts/raid-pack.py --upload   the same, then puts the file into the R2 bucket it is fetched from (needs wrangler's login)
  scripts/raid-pack.py --check    fails when CRaidArt holds anything else than what was published

The pack is a header (`TSPK`, 1, how many files), for each file where it begins, its length, its name's length and its
name, then the files, each on a boundary of sixteen bytes, every number four bytes, the lowest first. Its name carries the
digest of its contents, so a published one is never written over and an older app goes on finding its own.
"""
import argparse
import gzip
import hashlib
import re
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ART = ROOT / "TailscodeCore" / "Sources" / "CRaidArt"
FOLDERS = ("army", "boss", "effects", "music")
WRITTEN = ROOT / "TailscodeCore" / "Sources" / "TailscodeCore" / "Raid" / "RaidPack+Published.swift"
BUCKET, HOME = "tailscode-art", "https://tailscode-art.midgarcorp.cc"
WRANGLER = ["npx", "-y", "wrangler@4.149.0"]


def packed() -> bytes:
    """The pack itself, the same bytes for the same files."""
    files = [(f"{folder}/{file.name}", file.read_bytes()) for folder in FOLDERS for file in sorted((ART / folder).iterdir()) if file.suffix in (".jpg", ".rbm", ".ogg")]
    at = 12 + sum(12 + len(name.encode()) for name, _ in files)
    head, body = [struct.pack("<4sII", b"TSPK", 1, len(files))], []
    for name, data in files:
        gap = -at % 16
        body += [bytes(gap), data]
        at += gap
        head.append(struct.pack("<III", at, len(data), len(name.encode())) + name.encode())
        at += len(data)
    return b"".join(head + body)


def publish(contents: bytes, folder: Path) -> Path:
    """Writes the file as it travels and what the app knows of it."""
    digest = hashlib.sha256(contents).hexdigest()
    file = folder / f"raid-{digest[:8]}.pack.gz"
    file.write_bytes(gzip.compress(contents, 9, mtime=0))
    travels = file.read_bytes()
    WRITTEN.write_text(f'''import Foundation

/// Written by `scripts/raid-pack.py`.
extension RaidPack {{
    /// The digest of the pack once it is open.
    static let contents = "{digest}"

    static let published = PackFile(
        name: "{file.stem}", bytes: {len(travels):_}, sha256: "{hashlib.sha256(travels).hexdigest()}",
        url: URL(string: "{HOME}/{file.name}")!, installedName: "{file.stem}")
}}
''')
    return file


def main():
    ask = argparse.ArgumentParser()
    ask.add_argument("folder", type=Path, nargs="?")
    ask.add_argument("--upload", action="store_true")
    ask.add_argument("--check", action="store_true")
    given = ask.parse_args()
    contents = packed()
    if given.check:
        known = re.search(r'contents = "(\w+)"', WRITTEN.read_text()).group(1)
        if known != hashlib.sha256(contents).hexdigest():
            sys.exit("the raid's art is not what the phone fetches: run scripts/raid-pack.py --upload and commit RaidPack+Published.swift")
        return
    with tempfile.TemporaryDirectory() as scratch:
        file = publish(contents, given.folder or Path(scratch))
        print(f"{file.name}: {file.stat().st_size:,} bytes, {len(contents):,} open")
        if given.upload:
            subprocess.run(
                [*WRANGLER, "r2", "object", "put", f"{BUCKET}/{file.name}", "--remote", "--file", str(file), "--content-type", "application/gzip",
                 "--cache-control", "public, max-age=31536000, immutable"], check=True)


if __name__ == "__main__":
    main()
