"""The cast as it stands in the marketing: the sculptures of `marketing/cast`, set on a line in rows.

The pictures are `scripts/cast/sculpt/portrait.py`'s, one a character, 36 units square with the character's own
24 about the middle: the app's own cast under the names it is drawn by, and some of every pack under theirs. A row says who stands where; the one behind it is a little smaller, a little higher and
darker, which is all the depth a flat ground needs. Nothing here needs a Mac.
"""
import functools
import os

from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter

CAST = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "marketing/cast")
SIDE = 36
AIRBORNE = {"moth": 3.0, "bat": 3.5, "dragonfly": 3.0, "balloon": 4.5, "flying-saucer": 4.0, "jellyfish": 3.0,
            "manta-ray": 3.0, "spider": 1.5, "snowCrane": 2.0}


@functools.lru_cache(maxsize=128)
def portrait(name):
    return Image.open(os.path.join(CAST, name + ".webp")).convert("RGBA")


def figure(name, unit, lean=0.0):
    """`name` at `unit` pixels to one of its 24, leaning by `lean` degrees, cut to what is there of it."""
    side = round(SIDE * unit)
    picture = portrait(name)
    if lean:
        picture = picture.rotate(-lean, Image.BICUBIC, center=(picture.width / 2, picture.height * 0.8))
    picture = picture.resize((side, side), Image.LANCZOS)
    box = picture.getchannel("A").point(lambda a: 255 if a > 40 else 0).getbbox()
    return picture.crop(box), box[0] - side / 2


def shaded(picture, light):
    """`picture` as somebody further back is lit: `light` of its brightness, and a little less of its colour."""
    alpha = picture.getchannel("A")
    dim = ImageEnhance.Brightness(ImageEnhance.Color(picture.convert("RGB")).enhance(0.55 + 0.45 * light)).enhance(light)
    dim.putalpha(alpha)
    return dim


def cast_shadow(canvas, picture, at, alpha=150):
    """The dark a figure throws on whoever stands behind it: its own outline, blurred and let down a little."""
    blur = max(4, picture.width // 14)
    pad = blur * 3
    layer = Image.new("L", (picture.width + 2 * pad, picture.height + 2 * pad), 0)
    layer.paste(picture.getchannel("A").point(lambda a: a * alpha // 255), (pad, pad))
    layer = layer.filter(ImageFilter.GaussianBlur(blur))
    dark = Image.new("RGBA", layer.size, (6, 7, 10, 255))
    dark.putalpha(layer)
    composite(canvas, dark, (at[0] - pad, at[1] - pad + blur))


def composite(canvas, picture, at):
    """`alpha_composite` that lets a picture run off any edge."""
    x, y = at
    left, top = max(0, -x), max(0, -y)
    right, bottom = min(picture.width, canvas.width - x), min(picture.height, canvas.height - y)
    if right > left and bottom > top:
        canvas.alpha_composite(picture.crop((left, top, right, bottom)), (x + left, y + top))


def mirrored(canvas, picture, at, floor, alpha):
    """What the ground gives back of a figure: the foot of it turned over, gone within a few units."""
    depth = min(picture.height, round(picture.height * 0.42))
    foot = picture.crop((0, picture.height - depth, picture.width, picture.height)).transpose(Image.FLIP_TOP_BOTTOM)
    fade = Image.linear_gradient("L").resize(foot.size).transpose(Image.FLIP_TOP_BOTTOM).point(lambda v: v * alpha // 255)
    foot.putalpha(ImageChops.multiply(foot.getchannel("A"), fade))
    foot = foot.filter(ImageFilter.GaussianBlur(max(1, picture.width // 90)))
    composite(canvas, foot, (at[0], floor + (floor - at[1] - picture.height)))


def stand(canvas, row, unit, floor, light=1.0, mirror=0, shadow=150):
    """Everybody of `row`, `(name, x)` or `(name, x, scale)` or `(name, x, scale, lean)`, with their feet on
    `floor` and about their own x; whoever flies stays off it. The first named stands furthest back."""
    for name, x, *more in row:
        scale = more[0] if more else 1.0
        lean = more[1] if len(more) > 1 else 0.0
        picture, left = figure(name, unit * scale, lean)
        if light < 1:
            picture = shaded(picture, light)
        at = (round(x + left), round(floor - picture.height - AIRBORNE.get(name, 0) * unit * scale))
        if mirror:
            mirrored(canvas, picture, at, floor, mirror)
        if shadow:
            cast_shadow(canvas, picture, at, shadow)
        composite(canvas, picture, at)


def spread(names, left, right, lean=0.0):
    """`names` at even steps from `left` to `right`, leaning by turns so a row does not look stamped."""
    step = (right - left) / max(1, len(names) - 1)
    return [(name, left + step * i, 1.0, lean * (1 if i % 2 else -1)) for i, name in enumerate(names)]


def people(canvas, rows, floor, behind):
    """The rows a panel's layout gives it, on the top edge of its device: `names` from `from` to `to` across the
    panel, `unit` to a unit of a character (both as shares of the panel's width) and `up` units off the edge. The
    rows marked `behind` are drawn before the device, which then hides their feet, and the others after it."""
    for row in rows:
        if row.get("behind", False) != behind:
            continue
        unit = row["unit"] * canvas.width
        folk = spread(row["names"], row["from"] * canvas.width, row["to"] * canvas.width, row.get("lean", 2.5))
        stand(canvas, folk, unit, round(floor - row.get("up", 0) * unit), row.get("light", 1.0))


FAMILY = [
    (["castle", "volcano", "jadeRook", "giraffe", "lighthouse", "balloon", "stag", "flying-saucer", "starWhiteQueen",
      "wishing-well", "igloo"], 0.20, 0.80, 52),
    (["submarine", "bat", "barrel", "onyxKing", "lion", "ant", "indigoWolf", "jellyfish", "ram", "spider", "lantern", "fernOwl",
      "mailbox", "bison", "anglerfish"], 0.12, 0.86, 39.5),
    (["manta-ray", "toucan", "sloth", "robot", "rubyKnight", "mantis", "walrus", "starGreenRook", "nautilus", "ninja", "dragonfly",
      "boar", "indigoDragon", "goat", "treasure-chest", "bell"], 0.08, 0.92, 27),
    (["alarm-clock", "squirrel", "caterpillar", "jester", "rhino", "turtle", "roseKoi", "rooster", "mouse", "moth", "raven",
      "pufferfish", "chef", "beaver", "kettle", "badger", "seal", "farmer"], 0.05, 0.96, 13.8),
    (["hippo", "viking", "starRedKnight", "hedgehog", "miner", "ivoryQueen", "frog", "wizard", "roseDragon", "koala", "knight",
      "starBlackKing", "beetle", "diver", "chick", "snowCrane", "raccoon", "snail"], 0.045, 1.0, 0),
]


def family(canvas, floor, unit, mirror=70, air=0):
    """All sixty-four of the cast and some of every pack, as for one photograph: the front row on `floor`, four more
    climbing behind it, each a little smaller, narrower and further from the light. `unit` is the front row's pixels
    to one of a character's 24, and `air` how many the group leaves free at either side for its shadow to end in."""
    last, across = len(FAMILY) - 1, canvas.width - 2 * air
    for i, (names, margin, scale, up) in enumerate(FAMILY):
        row = spread(names, air + across * margin, air + across * (1 - margin), 2.2)
        stand(canvas, row, unit * scale, round(floor - up * unit), 0.72 + 0.28 * (i / last) ** 1.2,
              mirror=mirror if i == last else 0, shadow=170)
