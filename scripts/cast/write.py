"""Writes Core's BrandMark+Outlines.swift from the cast: every maker a creature, every program a
worker, every service a place, and the pieces of the packs, all drawn in the files `roll.py` names
and in nothing else. No company's logo, letter or mascot is an input, and none may be drawn here: a
character is chosen so that it does not recall the mark, the name or the nickname of the company
it stands beside.

  uv run --with skia-pathops scripts/cast/write.py            write the Swift file
  uv run --with skia-pathops scripts/cast/write.py --runs     also list each character's runs, for MarkCharacter
"""
import os
import re
import sys

from pencil import drawn, oval
from roll import CAST

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "TailscodeCore/Sources/TailscodeCore/BrandMark+Outlines.swift")

HEAD = '''extension BrandMark {
    /// Every character's outline as moves, lines, cubic curves and closes in a 24-unit box, filled by
    /// the even-odd rule, its eyes the last runs of all. Written by `scripts/cast/write.py` from the
    /// app's own drawings and never by hand.
    static let drawn: [BrandMark: String] = [
'''


def runs(make):
    """The character's runs, body first, and how many of the last are eyes."""
    parts, eyes = make()
    body = [run for part in parts for run in drawn(part)]
    return body + [run for eye in eyes for run in drawn(oval(*eye))], len(eyes)


def main():
    lines, single, none = [], [], []
    for name, make in sorted(CAST.items(), key=lambda kv: kv[0].lower()):
        all_runs, eyes = runs(make)
        lines.append(f'        .{name}: "{" ".join(all_runs)}",')
        if eyes == 1:
            single.append(name)
        if eyes == 0:
            none.append(name)
        if "--runs" in sys.argv:
            print(f"{name} ({make.__name__}), {eyes} eyes")
            for i, run in enumerate(all_runs):
                n = [float(v) for v in re.findall(r"-?\d+\.?\d*", run)]
                print(f"   {i}: x {min(n[0::2]):.1f}..{max(n[0::2]):.1f}  y {min(n[1::2]):.1f}..{max(n[1::2]):.1f}")
    body = HEAD + "\n".join(lines) + "\n    ]\n\n"
    body += "    /// The characters drawn from the side, who show one eye.\n"
    body += "    static let inProfile: Set<BrandMark> = [" + ", ".join("." + n for n in single) + "]\n\n"
    body += "    /// The ones with no face at all, who say what they do with the light in them.\n"
    body += "    static let faceless: Set<BrandMark> = [" + ", ".join("." + n for n in none) + "]\n}\n"
    with open(OUT, "w") as f:
        f.write(body)


main()
