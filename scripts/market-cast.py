#!/usr/bin/env python3
"""Compose the group photograph of the cast: all sixty-four characters and fourteen out of the packs on
the set's amber line.

  marketing/social/cast.webp           2560 x 1060   no words, for the README
  marketing/social/cast-poster.jpg     5244 x 2950   under the panel's own headline, for a post or a wall

The people are the sculptures of marketing/cast as scripts/cast_stage.py stands them; the ground, the line and the type
are market-compose.py's, and the words are the `04-the-cast` panel's in marketing/captions/en-US.json, so
the poster and the store say one thing. Needs a Mac, for the type.

  scripts/market-cast.py [output folder]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("creative", os.path.join(HERE, "market-compose-creative.py"))
creative = importlib.util.module_from_spec(spec)
spec.loader.exec_module(creative)
compose, cast_stage = creative.compose, creative.cast_stage

BANNER = (2560, 1060)
POSTER = (5244, 2950)
SLUG = "04-the-cast"


def banner():
    """The photograph alone, drawn at twice its size and brought down, with the same air over the tallest as beside
    the outermost."""
    width, height = (2 * side for side in BANNER)
    canvas = compose.ground(width, height, lift_at=(0.5, 0.62), lift_radius=0.42, lift_alpha=22)
    line = round(height * 0.86)
    creative.hairline(canvas, line)
    cast_stage.family(canvas, line, 19.6)
    return canvas.convert("RGB").resize(BANNER, compose.Image.Resampling.LANCZOS)


def poster():
    """The photograph under the headline and the sentence it has in the store."""
    width, height = POSTER
    entry = next(item for item in compose.manifest(compose.captions("en-US")["iphone"]) if item["slug"] == SLUG)
    canvas = compose.ground(width, height, lift_at=(0.5, 0.66), lift_radius=0.4, lift_alpha=20)
    _, head = creative.fitted_headline(entry["headline"].replace("\n", " "), entry.get("highlight"), 4200, 330, "center")
    canvas.paste(head, ((width - head.width) // 2, 210), head)
    line = compose.render_text(entry["subline"].replace("\n", " "), 104, compose.SUBLINE_WEIGHT, compose.SUBLINE_INK, 4400, "center",
                               compose.SUBLINE_LEADING)
    canvas.paste(line, ((width - line.width) // 2, 210 + head.height + 40), line)
    floor = round(height * 0.905)
    creative.hairline(canvas, floor)
    cast_stage.family(canvas, floor, 20.2)
    return canvas.convert("RGB")


def main():
    folder = sys.argv[1] if len(sys.argv) > 1 else os.path.join(compose.ROOT, "marketing/social")
    os.makedirs(folder, exist_ok=True)
    banner().save(os.path.join(folder, "cast.webp"), quality=90, method=6)
    poster().save(os.path.join(folder, "cast-poster.jpg"), quality=93, subsampling=0)
    print("->", folder)


if __name__ == "__main__":
    main()
