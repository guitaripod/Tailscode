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

Words come from marketing/captions/<locale>.json, the `header` and `search` keys. Type, ground, accent
and the framing are market-compose.py's.

  scripts/market-compose-creative.py                  # every locale
  scripts/market-compose-creative.py --locale ja      # one locale
"""
import importlib.util
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("compose", os.path.join(HERE, "market-compose.py"))
compose = importlib.util.module_from_spec(spec)
spec.loader.exec_module(compose)

OUT = os.path.join(compose.ROOT, "marketing/appstore/creative")
HEADER = (3840, 1646)
SEARCH = (3840, 2560)
UNIVERSAL = (5244, 2950)
PANEL_LIFTS = {slug: tuple(spec["lift"]["box"]) for slug, spec in compose.layout()["iphone"].items() if "lift" in spec}
APPROVAL_BOX = PANEL_LIFTS["02-it-asks"]
ACTIVITY_BOX = PANEL_LIFTS["01-leave-your-desk"]
APPROVAL_PROBE = 0.70
APPROVAL_BORDER = 5
APPROVAL_ROOM = 26
UNIVERSAL_CARD_WIDTH = 1760
SEARCH_COLUMN = 420
SEARCH_HEAD_MIDDLE = 780
SEARCH_CARD_WIDTH = 1560
SEARCH_CARD_TOP = 1280


def master(locale, name):
    return os.path.join(compose.masters_dir(locale, "iphone"), name + ".png")


def lock_master(locale):
    """The Lock Screen master of a locale, or the English one where a locale has none: it is photographed
    from Device Hub at the Mac, one locale at a time, and the clock and the wallpaper say the same in
    every language."""
    path = master(locale, "lock")
    return path if os.path.exists(path) else master("en-US", "lock")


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


def phone(canvas, path, width, center_x, top):
    """A framed phone of `width` whose middle is `center_x`, running off the bottom of the canvas."""
    return compose.place_device(canvas, path, top, 0, canvas.width, width, center_x - width // 2)


def compose_header(locale, book):
    W, H = HEADER
    canvas = compose.ground(W, H, lift_at=(0.5, 0.8), lift_radius=0.42)
    hairline(canvas, 70, W // 2)
    size, head = fitted_headline(book["header"]["headline"], book["header"].get("highlight"), 1500, 150, "center")
    canvas.paste(head, ((W - head.width) // 2, 104), head)
    top = 104 + head.height + 12
    phone(canvas, master(locale, "03-approval"), 640, W // 2 - 720, top + 150)
    phone(canvas, master(locale, "07-home"), 640, W // 2 + 720, top + 150)
    phone(canvas, lock_master(locale), 860, W // 2, top)
    compose.lifted(canvas, lock_master(locale), {"box": list(ACTIVITY_BOX), "width": 940, "center_y": 0.80,
                                                 "radius": 54, "edge": 4}, None)
    return canvas.convert("RGB")


def approval_bounds(shot):
    """The approval card's own pixels in a master, inside its border: walked outward from a point on
    its first button to the black page around it, so a language whose card stands a line taller or a
    master taken on a later build is cut where its card is. APPROVAL_BOX answers where the walk finds
    no card."""
    W, H = shot.size
    lit = lambda x, y: sum(shot.getpixel((x, y))) > 24
    middle = round(H * APPROVAL_PROBE)
    left = next((x for x in range(W // 2, 0, -1) if not lit(x, middle)), 0) + 1
    right = next((x for x in range(W // 2, W) if not lit(x, middle)), W) - 1
    column = left + APPROVAL_BORDER * 3
    top = next((y for y in range(middle, 0, -1) if not lit(column, y)), 0) + 1
    bottom = next((y for y in range(middle, H) if not lit(column, y)), H) - 1
    if right - left < W * 0.8 or bottom - top < H * 0.1 or bottom - top > H * 0.5:
        x0, y0, x1, y1 = APPROVAL_BOX
        return (round(x0 * W), round(y0 * H), round(x1 * W), round(y1 * H))
    return (left + APPROVAL_BORDER, top + APPROVAL_BORDER, right - APPROVAL_BORDER + 1, bottom - APPROVAL_BORDER + 1)


def approval_cut(locale):
    """The approval card of a locale's master with the room above and below its words that the app
    gives them at the sides, which a card standing alone needs and one inside a chat does not."""
    shot = Image.open(master(locale, "03-approval")).convert("RGB")
    cut = shot.crop(approval_bounds(shot))
    roomy = Image.new("RGB", (cut.width, cut.height + 2 * APPROVAL_ROOM), cut.getpixel((2, cut.height // 2)))
    roomy.paste(cut, (0, APPROVAL_ROOM))
    return roomy


def approval_card(canvas, locale, width, left, top, radius):
    """The approval a chat asks for, with its three answers, cut from the master at its pixels and set
    on the canvas `width` wide with its shadow and the set's edge. Returns its height."""
    cut = approval_cut(locale)
    scale = width / cut.width
    cut = cut.resize((round(cut.width * scale), round(cut.height * scale)), Image.LANCZOS)
    mask = Image.new("L", cut.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, cut.width - 1, cut.height - 1], radius=radius, fill=255)
    shadow = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(shadow).rounded_rectangle([left, top + 24, left + cut.width, top + cut.height + 24],
                                             radius=radius, fill=170)
    shadow = shadow.filter(ImageFilter.GaussianBlur(50))
    canvas.paste(Image.new("RGB", canvas.size, (0, 0, 0)), (0, 0), shadow)
    canvas.paste(cut, (left, top), mask)
    ImageDraw.Draw(canvas).rounded_rectangle([left, top, left + cut.width, top + cut.height], radius=radius,
                                             outline=compose.ACCENT + (150,), width=4)
    return cut.height


def compose_search(locale, book):
    """One claim and the two moments that prove it: the agent's question on the Lock Screen, and the
    answer it waits for, large enough to read at the size a search result is drawn."""
    W, H = SEARCH
    canvas = compose.ground(W, H, lift_at=(0.72, 0.7), lift_radius=0.4)
    hairline(canvas, 150, 560)
    size, head = fitted_headline(book["search"]["headline"], book["search"].get("highlight"), 1440, 168, "left")
    canvas.paste(head, (SEARCH_COLUMN, SEARCH_HEAD_MIDDLE - head.height // 2), head)
    approval_card(canvas, locale, SEARCH_CARD_WIDTH, SEARCH_COLUMN, SEARCH_CARD_TOP, 72)
    path = lock_master(locale)
    device, (left, top), scale = phone(canvas, path, 1120, 2740, 420)
    shot = Image.open(path)
    screen = ((left + (device.width - shot.width * scale) / 2, top + (device.height - shot.height * scale) / 2), scale)
    compose.lifted(canvas, path, {"box": list(ACTIVITY_BOX), "width": 1380, "over": True, "dx": 2740 - W // 2,
                                  "radius": 78, "edge": 6}, screen)
    return canvas.convert("RGB")


def compose_universal(locale, book):
    """Text-free: the approval a chat asks for, with its three answers, cut from the master at its
    pixels and enlarged, on the ground with the tailnet line through it, set above the middle of the
    canvas."""
    W, H = UNIVERSAL
    canvas = compose.ground(W, H, lift_at=(0.5, 0.42), lift_radius=0.3, lift_alpha=18)
    cut = approval_cut(locale)
    height = round(UNIVERSAL_CARD_WIDTH * cut.height / cut.width)
    y = round(H * 0.40)
    hairline(canvas, y)
    approval_card(canvas, locale, UNIVERSAL_CARD_WIDTH, (W - UNIVERSAL_CARD_WIDTH) // 2, y - height // 2, 96)
    return canvas.convert("RGB")


def emit(locale):
    book = compose.captions(locale)
    folder = os.path.join(OUT, locale)
    os.makedirs(folder, exist_ok=True)
    for name, make in (("header-3840x1646", compose_header), ("search-3840x2560", compose_search),
                       ("universal-5244x2950", compose_universal)):
        make(locale, book).save(os.path.join(folder, name + ".png"), optimize=True)
        print(f"  {locale}/{name}.png")


def main():
    args = sys.argv[1:]
    wanted = [args[args.index("--locale") + 1]] if "--locale" in args else compose.locales()
    for locale in wanted:
        emit(locale)


if __name__ == "__main__":
    main()
