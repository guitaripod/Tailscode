#!/usr/bin/env python3
"""The short film of the cast for a post: five characters act out what an agent does, then all sixty-four turn up.

    scripts/cast-film.py <takes folder> <out.mp4> [WIDTHxHEIGHT]

The takes are the Linux app's (`facefilm`, docs/sculpted-icons.md), three seconds each at 1600 a side:
hermes-thinking, codex-working, claudeCode-waiting, kimi-done and cohere-asleep. No sound, sixteen seconds,
the same ground, line and amber as the store's panels (docs/marketing-2026-10.md).
"""
import functools
import os
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cast_stage

FONT = "/usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf"
INK, WARM, AMBER, DIM = (11, 13, 17), (245, 241, 232), (255, 181, 71), (148, 153, 168)
RATE = 30
ACT = 60
ACTS = [("hermes-thinking", "It thinks."), ("codex-working", "It works."), ("claudeCode-waiting", "It needs you."),
        ("kimi-done", "It’s done."), ("cohere-asleep", "It rests.")]
FINALE = 180


def ease(x):
    x = min(1.0, max(0.0, x))
    return 1 - (1 - x) ** 3


@functools.lru_cache(maxsize=32)
def words(text, size, weight, colour):
    """A line of type on nothing."""
    font = ImageFont.truetype(FONT, size)
    font.set_variation_by_axes([14, weight] if len(font.get_variation_axes()) == 2 else [weight])
    left, top, right, bottom = font.getbbox(text)
    picture = Image.new("RGBA", (right - left + 8, round(size * 1.3)), (0, 0, 0, 0))
    ImageDraw.Draw(picture).text((4 - left, 0), text, font=font, fill=colour + (255,))
    return picture


def faded(picture, share):
    if share >= 1:
        return picture
    out = picture.copy()
    out.putalpha(picture.getchannel("A").point(lambda a: round(a * max(0, share))))
    return out


def ground(width, height, floor):
    canvas = Image.new("RGBA", (width, height), INK + (255,))
    ImageDraw.Draw(canvas).line([(0, floor), (width, floor)], fill=(111, 82, 40, 255), width=max(2, width // 700))
    return canvas


def act(takes, name, text, number, width, height):
    """One picture of one character at its task, its word over it."""
    wide = width > height
    floor = round(height * (0.90 if wide else 0.82))
    canvas = ground(width, height, floor)
    side = round(min(width * 1.3, height * 1.08))
    folder = os.path.join(takes, name)
    take = Image.open(os.path.join(folder, f"{number + 1:04d}.png")).convert("RGBA")
    take = take.resize((side, side), Image.Resampling.LANCZOS)
    came, left = ease(number / 9), ease((ACT - 1 - number) / 5)
    x = (width - side) // 2 + round((1 - came) * width * 0.22)
    cast_stage.composite(canvas, faded(take, came * left), (x, floor - round(side * feet(folder))))
    size = round(min(width * 0.115, height * 0.12))
    line = faded(words(text, size, 800, AMBER if "needs" in text else WARM), came * left)
    canvas.alpha_composite(line, ((width - line.width) // 2, round(height * (0.045 if wide else 0.04))))
    return canvas


@functools.lru_cache(maxsize=8)
def feet(folder):
    """How far down its square a character's lowest point is, over the whole take."""
    names = sorted(os.listdir(folder))[::10]
    return max(Image.open(os.path.join(folder, name)).getbbox()[3] / 1600 for name in names)


@functools.lru_cache(maxsize=2)
def crowd(width, unit):
    """Everybody in the photograph as a layer of their own, with where each stands."""
    layers = []
    last = len(cast_stage.FAMILY) - 1
    for i, (names, margin, scale, up) in enumerate(cast_stage.FAMILY):
        light = 0.72 + 0.28 * (i / last) ** 1.2
        for j, (name, x, _, lean) in enumerate(cast_stage.spread(names, width * margin, width * (1 - margin), 2.2)):
            picture, left = cast_stage.figure(name, unit * scale, lean)
            if light < 1:
                picture = cast_stage.shaded(picture, light)
            pad = Image.new("RGBA", (picture.width * 2, picture.height * 2), (0, 0, 0, 0))
            at = (picture.width // 2, picture.height // 2)
            cast_stage.cast_shadow(pad, picture, at, 170)
            cast_stage.composite(pad, picture, at)
            y = -up * unit - picture.height - cast_stage.AIRBORNE.get(name, 0) * unit * scale
            layers.append((pad, round(x + left) - at[0], y - at[1], i, j / len(names)))
    return layers


def finale(number, width, height):
    """All sixty-four climb into place, the front row first, and a ripple of hops runs through them."""
    wide = width > height
    floor = round(height * (0.90 if wide else 0.80))
    canvas = ground(width, height, floor)
    across = round(width * (1 if wide else 1.24))
    unit = across / 4800 * 18.4
    for picture, x, y, row, along in crowd(across, unit):
        came = ease((number - (4 - row) * 5 - along * 8) / 14)
        if came <= 0:
            continue
        beat = (number - 62 - along * 26 - row * 3) / 14
        hop = 4 * beat * (1 - beat) * unit * 4 if 0 < beat < 1 else 0
        cast_stage.composite(canvas, faded(picture, came), (x - (across - width) // 2, round(floor + y + (1 - came) * unit * 14 - hop)))
    size = round(width * (0.062 if wide else 0.108))
    top = round(height * (0.075 if wide else 0.155))
    share = ease((number - 14) / 14)
    first, second = words("Every agent", size, 800, WARM), words("has a face.", size, 800, AMBER)
    if wide:
        gap = round(size * 0.24)
        x = (width - first.width - second.width - gap) // 2
        canvas.alpha_composite(faded(first, share), (x, top))
        canvas.alpha_composite(faded(second, share), (x + first.width + gap, top))
        under = top + round(size * 1.4)
    else:
        canvas.alpha_composite(faded(first, share), ((width - first.width) // 2, top))
        canvas.alpha_composite(faded(second, share), ((width - second.width) // 2, top + round(size * 1.16)))
        under = top + round(size * 2.55)
    line = faded(words("Tailscode for iPhone, iPad, Mac and Linux", round(size * (0.40 if wide else 0.33)), 500, DIM), ease((number - 34) / 14))
    canvas.alpha_composite(line, ((width - line.width) // 2, under))
    return canvas


def main():
    takes, out = sys.argv[1:3]
    width, height = (int(side) for side in (sys.argv[3] if len(sys.argv) > 3 else "1600x2000").split("x"))
    film = subprocess.Popen(
        ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{width}x{height}", "-r", str(RATE),
         "-i", "-", "-c:v", "libx264", "-preset", "slow", "-crf", "15", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out],
        stdin=subprocess.PIPE)
    for name, text in ACTS:
        for number in range(ACT):
            film.stdin.write(act(takes, name, text, number, width, height).convert("RGB").tobytes())
    for number in range(FINALE):
        film.stdin.write(finale(number, width, height).convert("RGB").tobytes())
    film.stdin.close()
    sys.exit(film.wait())


if __name__ == "__main__":
    main()
