"""Renders the icon as a square to share online: the real Liquid Glass icon from
`Resources/AppIcon.icon`, lifted over a wider, softer stretch of the same aurora night.
Run from the repository root on a Mac with Xcode: `python3 scripts/app-icon/social.py [size]`
(default 2160). Writes `marketing/social/tailscode-icon-<size>.png`.
"""

import glob
import os
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.getcwd()
DOCUMENT = os.path.join(ROOT, "Resources", "AppIcon.icon")
SKY = os.path.join(DOCUMENT, "Assets", "aurora.png")
OUT_DIR = os.path.join(ROOT, "marketing", "social")
ICTOOL = sorted(glob.glob("/Applications/Xcode*.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"))
SIZE = int(sys.argv[1]) if len(sys.argv) > 1 else 2160
ICON_SHARE = 0.62
LIFT = 0.035


def render_icon(side):
    with tempfile.TemporaryDirectory() as scratch:
        path = os.path.join(scratch, "icon.png")
        subprocess.run(
            [ICTOOL[-1], DOCUMENT, "--export-image", "--output-file", path, "--platform", "iOS",
             "--rendition", "Default", "--width", str(side), "--height", str(side), "--scale", "1"],
            check=True, stdout=subprocess.DEVNULL)
        return Image.open(path).convert("RGBA")


def backdrop():
    """The icon's own sky, widened past the frame, blurred and dimmed so the glass is the subject,
    with a few sharp stars so the field still reads as night at full size."""
    sky = Image.open(SKY).convert("RGB")
    wide = sky.resize((int(SIZE * 1.25), int(SIZE * 1.25)), Image.Resampling.LANCZOS)
    offset = (wide.width - SIZE) // 2
    field = wide.crop((offset, offset - int(SIZE * 0.06), offset + SIZE, offset + SIZE - int(SIZE * 0.06)))
    field = field.filter(ImageFilter.GaussianBlur(SIZE * 0.016))
    pixels = np.asarray(field, dtype=float) / 255
    y = np.linspace(0, 1, SIZE)[:, None, None]
    x = np.linspace(-1, 1, SIZE)[None, :, None]
    vignette = 1 - 0.55 * np.clip(np.sqrt(x ** 2 + (y * 2 - 1) ** 2) - 0.35, 0, 1)
    pixels = pixels * 0.36 * vignette
    rng = np.random.default_rng(23)
    stars = Image.new("L", (SIZE, SIZE), 0)
    draw = ImageDraw.Draw(stars)
    for _ in range(70):
        sx, sy = rng.uniform(0, SIZE), rng.uniform(0, SIZE * 0.55)
        r = rng.uniform(1.2, 3.4) * SIZE / 2160
        draw.ellipse([sx - r, sy - r, sx + r, sy + r], fill=int(rng.uniform(70, 200)))
    glow = np.asarray(stars.filter(ImageFilter.GaussianBlur(0.8 * SIZE / 2160)), dtype=float)[..., None] / 255
    pixels = 1 - (1 - pixels) * (1 - glow * 0.8)
    return Image.fromarray((np.clip(pixels, 0, 1) * 255).astype(np.uint8)).convert("RGBA")


def shadow(icon, at, blur, opacity, color, spread=1.0):
    layer = Image.new("RGBA", (SIZE, SIZE), color + (0,))
    alpha = Image.new("L", (SIZE, SIZE), 0)
    mask = icon.getchannel("A")
    if spread != 1.0:
        side = int(icon.width * spread)
        mask = mask.resize((side, side), Image.Resampling.LANCZOS)
        at = (at[0] - (side - icon.width) // 2, at[1] - (side - icon.height) // 2)
    alpha.paste(mask, at)
    layer.putalpha(alpha.filter(ImageFilter.GaussianBlur(blur)).point(lambda v: int(v * opacity)))
    return layer


def main():
    if not ICTOOL:
        raise SystemExit("Icon Composer's ictool was not found in any /Applications/Xcode*.app")
    side = int(SIZE * ICON_SHARE)
    icon = render_icon(side)
    left = (SIZE - side) // 2
    top = (SIZE - side) // 2 - int(SIZE * LIFT)
    canvas = backdrop()
    canvas.alpha_composite(shadow(icon, (left, top + int(SIZE * 0.06)), SIZE * 0.05, 0.22, (60, 230, 180), 1.02))
    canvas.alpha_composite(shadow(icon, (left, top + int(SIZE * 0.028)), SIZE * 0.022, 0.6, (0, 0, 0)))
    canvas.alpha_composite(icon, (left, top))
    os.makedirs(OUT_DIR, exist_ok=True)
    path = os.path.join(OUT_DIR, f"tailscode-icon-{SIZE}.png")
    canvas.convert("RGB").save(path, optimize=True)
    print(path)


main()
