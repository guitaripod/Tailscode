#!/usr/bin/env python3
"""Compose the iOS 27 creative assets for the App Store product page, from the iPhone masters.

Apple's specification (developer.apple.com/help/app-store-connect/reference/app-information/
creative-assets-specifications) lists, for images without an alpha channel:

  product page header   21:9   3840 x 1646         .png .jpg      and a 16:9 5244 x 2950 .png
  search results        3:2    1920x1280-3840x2560 .png .jpg      and the same 16:9 5244 x 2950 .png

The page says nothing about text or overlays. What is public beyond it: Apple's asset best practices
ask for a short phrase that enhances the visual rather than describes it, focal art in the centre of
the composition so nothing clips, and no pricing, discounts, URLs or copyright marks. The 16:9 entry
is one universal PNG accepted by both placements, so it is made text-free here: one real piece of the
app, centred above the middle where the art-safe area of the template sits.

The header and search compositions keep every word and every focal element inside the middle of the
canvas, and let only the devices' edges and the ground run to the borders, so a crop at the sides or
an icon and title laid over the lower left take nothing that matters.

The people in all three are out of every set of avatars, the sculptures of marketing/cast as scripts/cast_stage.py
stands them on the set's amber line: all sixty-four of the app's own cast with some of each pack among them in the
text-free one, as for a photograph.

Words come from marketing/captions/<locale>.json, the `header` and `search` keys. Type, ground, accent
and the framing are market-compose.py's.

  scripts/market-compose-creative.py                  # every locale
  scripts/market-compose-creative.py --locale ja      # one locale
"""
import importlib.util
import os
import sys

import numpy
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("compose", os.path.join(HERE, "market-compose.py"))
compose = importlib.util.module_from_spec(spec)
spec.loader.exec_module(compose)
cast_stage = compose.cast_stage

OUT = os.path.join(compose.ROOT, "marketing/appstore/creative")
HEADER = (3840, 1646)
SEARCH = (3840, 2560)
UNIVERSAL = (5244, 2950)
PANEL_LIFTS = {slug: tuple(spec["lift"]["box"]) for slug, spec in compose.layout()["iphone"].items() if "lift" in spec}
SENTENCE = ("01-live", PANEL_LIFTS["01-one-sentence"])
FINISHED = ("07-home", PANEL_LIFTS["02-finished-work"])
SEARCH_COLUMN = 420
SEARCH_HEAD_MIDDLE = 620
SEARCH_CARD_WIDTH = 1560
SEARCH_CARD_TOP = 1330
SEARCH_PHONE_X = 2740
UNIVERSAL_CARD_WIDTH = 1560
HEADER_LINE = 1080
HEADER_BACK = ((("castle", "jadeRook", "robot", "starWhiteQueen"), 150, 1290), (("lighthouse", "onyxKing", "indigoWolf", "giraffe"), 2550, 3690))
HEADER_FRONT = ((("hedgehog", "starRedKnight", "wizard", "roseDragon"), 250, 1230), (("ivoryQueen", "koala", "starBlackKing", "chick"), 2610, 3590))
SEARCH_BACK = ("jadeRook", "robot", "starWhiteQueen", "lion")
SEARCH_FRONT = ("frog", "ivoryQueen", "roseDragon", "starBlackKing", "koala")


def master(locale, name):
    return os.path.join(compose.masters_dir(locale, "iphone"), name + ".png")


def fitted_headline(text, highlight, column, ceiling, align):
    """The headline at the largest size up to `ceiling` whose longest line holds within `column`."""
    size = ceiling
    while size > 40:
        kern = compose.HEADLINE_KERN * size / 100
        if max(compose.line_widths(text, size, compose.HEADLINE_WEIGHT, kern)) <= column:
            break
        size = round(size * 0.97)
    image = compose.render_text(text, size, compose.HEADLINE_WEIGHT, compose.HEADLINE_INK, column, align,
                                compose.HEADLINE_LEADING, highlight, compose.ACCENT,
                                compose.HEADLINE_KERN * size / 100)
    return size, image


def hairline(canvas, y, node_x=None):
    """The set's tailnet line across the canvas, with a node where it starts to mean something."""
    draw = ImageDraw.Draw(canvas)
    draw.line([(0, y), (canvas.width, y)], fill=compose.ACCENT + (110,), width=3)
    if node_x is not None:
        draw.ellipse([node_x - 22, y - 22, node_x + 22, y + 22], fill=compose.GROUND + (255,),
                     outline=compose.ACCENT + (170,), width=3)
        draw.ellipse([node_x - 9, y - 9, node_x + 9, y + 9], fill=compose.ACCENT + (255,))


def card_height(locale, moment, width):
    name, box = moment
    with Image.open(master(locale, name)) as shot:
        return width * (box[3] - box[1]) * shot.height / ((box[2] - box[0]) * shot.width)


def phone(canvas, path, width, center_x, top):
    """A framed phone of `width` whose middle is `center_x`, running off the bottom of the canvas."""
    return compose.place_device(canvas, path, top, 0, canvas.width, width, center_x - width // 2)


def on_screen(device, corner, scale, path):
    """The top-left corner of the screen inside a placed device, and its scale, for a lift laid `over`."""
    shot = Image.open(path)
    left, top = corner
    return (left + (device.width - shot.width * scale) / 2, top + (device.height - shot.height * scale) / 2), scale


def lifted_over(canvas, locale, moment, width, center_x, phone_width, top):
    """A phone showing `moment` (its master and the box of its proof object), with that object lifted
    off the screen at `width` exactly where the screen shows it."""
    name, box = moment
    path = master(locale, name)
    device, corner, scale = phone(canvas, path, phone_width, center_x, top)
    compose.lifted(canvas, path, {"box": list(box), "width": width, "over": True, "dx": center_x - canvas.width // 2,
                                  "radius": round(width / 22), "edge": 5}, on_screen(device, corner, scale, path))


def card(canvas, locale, moment, width, center_x, center_y):
    """The proof object of `moment` on its own card, `width` wide, centred on (`center_x`, `center_y`)."""
    name, box = moment
    compose.lifted(canvas, master(locale, name), {"box": list(box), "width": width, "dx": center_x - canvas.width // 2,
                                                  "center_y": center_y / canvas.height, "radius": round(width / 22),
                                                  "edge": 5}, None)


def compose_header(locale, book):
    """The claim over one phone, with the cast in line on either side of it: Home in the middle saying
    nothing needs you and how much finished today. The line they stand on is high enough to keep every
    one of them clear of the lower left, where the App Store lays the icon and the title."""
    W, H = HEADER
    canvas = compose.ground(W, H, lift_at=(0.5, 0.8), lift_radius=0.42)
    size, head = fitted_headline(book["header"]["headline"], book["header"].get("highlight"), 1700, 160, "center")
    canvas.paste(head, ((W - head.width) // 2, 90), head)
    top = 90 + head.height + 40
    hairline(canvas, HEADER_LINE)
    for names, left, right in HEADER_BACK:
        cast_stage.stand(canvas, cast_stage.spread(names, left, right, 3), 15.5, HEADER_LINE - 165, 0.62)
    for names, left, right in HEADER_FRONT:
        cast_stage.stand(canvas, cast_stage.spread(names, left, right, 2.5), 18, HEADER_LINE, mirror=60)
    lifted_over(canvas, locale, FINISHED, 1120, W // 2, 960, top)
    return canvas.convert("RGB")


def compose_search(locale, book):
    """One claim, the cast it is about, and the two moments that prove it, large enough to read at the
    size a search result is drawn: they stand on the sentence sent with the agent at work on it, beside
    Home saying nothing needs you and how much finished today."""
    W, H = SEARCH
    canvas = compose.ground(W, H, lift_at=(0.72, 0.7), lift_radius=0.4)
    hairline(canvas, 150, 560)
    size, head = fitted_headline(book["search"]["headline"], book["search"].get("highlight"), 1560, 180, "left")
    canvas.paste(head, (SEARCH_COLUMN, SEARCH_HEAD_MIDDLE - head.height // 2), head)
    height = card_height(locale, SENTENCE, SEARCH_CARD_WIDTH)
    right = SEARCH_COLUMN + SEARCH_CARD_WIDTH
    cast_stage.stand(canvas, cast_stage.spread(SEARCH_BACK, SEARCH_COLUMN + 300, right - 300, 3), 12.5, SEARCH_CARD_TOP - 130, 0.62)
    cast_stage.stand(canvas, cast_stage.spread(SEARCH_FRONT, SEARCH_COLUMN + 160, right - 160, 2.5), 15.5, SEARCH_CARD_TOP + 6)
    card(canvas, locale, SENTENCE, SEARCH_CARD_WIDTH, SEARCH_COLUMN + SEARCH_CARD_WIDTH // 2,
         round(SEARCH_CARD_TOP + height / 2))
    lifted_over(canvas, locale, FINISHED, 1380, SEARCH_PHONE_X, 1120, 420)
    return canvas.convert("RGB")


def compose_universal(locale, book):
    """Text-free: the cast on the set's line, and under it the sentence sent with the agent at work, cut
    from the master at its pixels and enlarged."""
    W, H = UNIVERSAL
    canvas = compose.ground(W, H, lift_at=(0.5, 0.42), lift_radius=0.3, lift_alpha=18)
    line = round(H * 0.61)
    hairline(canvas, line)
    cast_stage.family(canvas, line, 18.0)
    height = card_height(locale, SENTENCE, UNIVERSAL_CARD_WIDTH)
    card(canvas, locale, SENTENCE, UNIVERSAL_CARD_WIDTH, W // 2, round(line + 110 + height / 2))
    return canvas.convert("RGB")


def lightened(picture):
    """`picture` with whatever is lit rounded to every third value, a step nobody sees that takes a fifth off a file
    the store wants under 8 MB. The dark ground keeps every value, since a step shows in its slow fall of light."""
    values = numpy.asarray(picture.convert("RGB"))
    lit = values.max(axis=2, keepdims=True) > 56
    thirds = numpy.minimum((values.astype("uint16") + 1) // 3 * 3, 255)
    return Image.fromarray(numpy.where(lit, thirds, values).astype("uint8"))


def emit(locale):
    book = compose.captions(locale)
    folder = os.path.join(OUT, locale)
    os.makedirs(folder, exist_ok=True)
    for name, make in (("header-3840x1646", compose_header), ("search-3840x2560", compose_search),
                       ("universal-5244x2950", compose_universal)):
        lightened(make(locale, book)).save(os.path.join(folder, name + ".png"), optimize=True)
        print(f"  {locale}/{name}.png")


def main():
    args = sys.argv[1:]
    wanted = [args[args.index("--locale") + 1]] if "--locale" in args else compose.locales()
    for locale in wanted:
        emit(locale)


if __name__ == "__main__":
    main()
