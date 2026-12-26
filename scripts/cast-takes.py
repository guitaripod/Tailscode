#!/usr/bin/env python3
"""Cut the cast's takes for the site: a character acting out one thing, over and over, with nothing behind it.

    scripts/cast-takes.py <takes folder> <output folder>

The takes are what the Linux app films (docs/sculpted-icons.md): <character>-<pose>/0001.png and on, thirty to a
second. Each becomes <name>-<pose>.webp, a loop that ends where it began, and <name>-<pose>-still.webp for
whoever asked their system for less movement, both by the name the picker gives the character in English
(marketing/cast's file names). family.webp is all sixty-four as scripts/cast_stage.py stands them, on nothing.
"""
import os
import sys

import numpy
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cast_stage

SIDE = 320
RATE = 15
SHORTEST, LONGEST = 1.6, 4.0
FADE = 4
ASIDE, BELOW = 90, 140


def frames(folder):
    """A take's pictures, weighed by their cover so that they can be laid over one another."""
    out = []
    for name in sorted(os.listdir(folder)):
        picture = numpy.asarray(Image.open(os.path.join(folder, name)).convert("RGBA"), dtype=numpy.float32) / 255
        out.append(numpy.concatenate([picture[..., :3] * picture[..., 3:], picture[..., 3:]], axis=2))
    return out


def framed(take):
    """Where the character is over the whole take: its left, top, width and height."""
    cover = numpy.max([picture[..., 3] for picture in take], axis=0) > 0.02
    rows, columns = numpy.where(cover.any(axis=1))[0], numpy.where(cover.any(axis=0))[0]
    return columns[0], rows[0], columns[-1] - columns[0], rows[-1] - rows[0]


def squared(place, side):
    """The square `side` across that everybody is shown in, so that they keep their sizes and stand on one line."""
    left, top, width, height = place
    return left + width // 2 - side // 2, top + height - side, side


def loop(take):
    """Where the take comes back to itself most nearly: its first and last picture."""
    small = numpy.stack([picture[::8, ::8] for picture in take])
    least, best = float("inf"), None
    for first in range(FADE, len(take) - round(SHORTEST * 30)):
        for last in range(first + round(SHORTEST * 30), min(len(take), first + round(LONGEST * 30))):
            apart = numpy.abs(small[first - FADE:first] - small[last - FADE:last]).mean()
            if apart < least:
                least, best = apart, (first, last)
    return best


def pictured(array, box):
    """One weighed picture as an image of the box, at the size the site shows."""
    cover = numpy.clip(array[..., 3:], 0, 1)
    colour = numpy.where(cover > 0, array[..., :3] / numpy.maximum(cover, 1e-4), 0)
    whole = Image.fromarray((numpy.clip(numpy.concatenate([colour, cover], axis=2), 0, 1) * 255).round().astype("uint8"))
    left, top, side = box
    return whole.crop((left, top, left + side, top + side)).resize((SIDE, SIDE), Image.Resampling.LANCZOS)


def cut(take, box, out):
    first, last = loop(take)
    whole = []
    for number in range(first, last):
        left = last - number
        if left <= FADE:
            share = 1 - left / (FADE + 1)
            whole.append(take[number] * (1 - share) + take[first - left] * share)
        else:
            whole.append(take[number])
    count = round(len(whole) / 30 * RATE)
    shown = [pictured(whole[min(len(whole) - 1, round(step * len(whole) / count))], box) for step in range(count)]
    shown[0].save(out + ".webp", save_all=True, append_images=shown[1:], duration=round(len(whole) / 30 * 1000 / count), loop=0,
                  quality=58, alpha_quality=60, method=6, minimize_size=True)
    pictured(take[(first + last) // 2], box).save(out + "-still.webp", quality=88, method=6)
    print(f"  {os.path.basename(out)}  {count} pictures, {os.path.getsize(out + '.webp') // 1024} KB")


def family(out):
    """The group photograph on nothing, cut to what stands in it and the air its shadow needs to end in: a page
    lets that much of it hang out at either side, so the group itself keeps the page's own width."""
    canvas = Image.new("RGBA", (4800 + 2 * ASIDE, 2000), (0, 0, 0, 0))
    cast_stage.family(canvas, 1700, 18.4, mirror=0, air=ASIDE)
    canvas = canvas.crop((0, canvas.getbbox()[1], canvas.width, 1700 + BELOW))
    for name, width in (("family.webp", 2400), ("family@1200.webp", 1200)):
        canvas.resize((width, round(canvas.height * width / canvas.width)), Image.Resampling.LANCZOS).save(
            os.path.join(out, name), quality=86, method=6)
    print("  family", canvas.size)


def main():
    takes, out = sys.argv[1:3]
    os.makedirs(out, exist_ok=True)
    family(out)
    names = sorted(os.listdir(takes))
    filmed = {name: frames(os.path.join(takes, name)) for name in names}
    places = {name: framed(filmed[name]) for name in names}
    side = round(max(max(place[2:]) for place in places.values()) * 1.02)
    for name in names:
        cut(filmed[name], squared(places[name], side), os.path.join(out, name))


if __name__ == "__main__":
    main()
