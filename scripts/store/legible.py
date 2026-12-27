"""Measures how well the panels' words are read against the sky behind them, and names every row that is too faint.

    python3 scripts/store/legible.py --shots DIR --lakes DIR [--lang en-US]… [DEVICE[/PANEL]…]

SHOTS and LAKES are what `compose.py` takes. Each panel is set without its devices, once with its words and once without
them, and every row is held against what stands behind it. What counts is the contrast that the worst twentieth of that
background leaves the row, by the sums of WCAG 2: small type needs 4.5, and here the headline does too, since a store
shows a panel at a fifth of its size. A language takes about twenty seconds, and two of them run well side by side.
"""

import argparse
import io
import pathlib
import sys
import tempfile

import numpy
from compose import STORE, Panel, said, setting
from layout import merged, panels
from PIL import Image

LEAST, WORST = 4.5, 5

ROWS = """() => [...document.querySelectorAll('.words h1, .words p, .sign')].flatMap((block) => {
  const range = document.createRange(), rows = [];
  range.selectNodeContents(block);
  for (const { left, right, top, bottom, width, height } of range.getClientRects()) {
    const row = rows.find((one) => Math.abs(one.top - top) < height / 2);
    if (row) Object.assign(row, { left: Math.min(row.left, left), right: Math.max(row.right, right) });
    else if (width > 4) rows.push({ left, right, top, bottom, ink: getComputedStyle(block).color, words: block.textContent.slice(0, 40) });
  }
  return rows;
})"""
HIDE = "() => document.querySelectorAll('.words, .sign').forEach((block) => { block.style.opacity = 0; })"


def light(colours: numpy.ndarray) -> numpy.ndarray:
    """How much light the colours of a display give, from none to one."""
    part = colours / 255
    return numpy.where(part <= 0.04045, part / 12.92, ((part + 0.055) / 1.055) ** 2.4) @ [0.2126, 0.7152, 0.0722]


def contrast(ink: str, behind: numpy.ndarray) -> float:
    """What the worst part of a background leaves to words in this ink."""
    words, sky = light(numpy.array([float(part) for part in ink[4:-1].split(",")])), light(behind.reshape(-1, 3).astype(float))
    return float(numpy.percentile((numpy.maximum(words, sky) + 0.05) / (numpy.minimum(words, sky) + 0.05), WORST))


def measured(setter, lang: str, panel: Panel, told: dict) -> list[tuple[float, str]]:
    """The contrast of every row of words on a panel, with how the row begins."""
    laid = setter.laid(lang, Panel(panel.device, panel.id, merged(panel.told, {"devices": []})), told)
    if not laid["headline"]:
        return []
    width, height = laid["size"]
    setter.page.set_viewport_size({"width": width, "height": height})
    setter.page.evaluate("(told) => window.compose(told)", laid)
    rows = setter.page.evaluate(ROWS)
    setter.page.evaluate(HIDE)
    low = min(height, int(max(row["bottom"] for row in rows)) + 1)
    sky = numpy.asarray(Image.open(io.BytesIO(setter.page.screenshot(clip={"x": 0, "y": 0, "width": width, "height": low}))).convert("RGB"))
    return [
        (contrast(row["ink"], sky[int(row["top"]):int(row["bottom"]), max(0, int(row["left"])):int(row["right"])]), row["words"])
        for row in rows]


def main():
    """Measures one language after another, and says what is too faint."""
    ask = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ask.add_argument("--shots", type=pathlib.Path, required=True)
    ask.add_argument("--lakes", type=pathlib.Path, required=True)
    ask.add_argument("--lang", action="append")
    ask.add_argument("names", nargs="*")
    told = ask.parse_args()
    found = []
    with tempfile.TemporaryDirectory() as folder, setting(told.shots, told.lakes, pathlib.Path(folder) / "out") as setter:
        for lang in told.lang or sorted(p.stem for p in (STORE / "captions").glob("*.json")):
            words = said(lang)
            for panel in panels():
                if panel.among(told.names):
                    found += [(least, f"{lang}/{panel.name}", row) for least, row in measured(setter, lang, panel, words)]
    faint = sorted(one for one in found if one[0] < LEAST)
    for least, where, row in faint:
        print(f"{least:.2f}  {where}  {row}")
    print(f"{len(found)} rows of words, {len(faint)} too faint, the faintest {min(found)[0]:.2f}")
    sys.exit(1 if faint else 0)


if __name__ == "__main__":
    main()
