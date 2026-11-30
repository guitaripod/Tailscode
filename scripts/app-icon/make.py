"""Builds Tailscode's icon from source: the Icon Composer document every Apple target compiles
(`Resources/AppIcon.icon`), and the Linux desktop's ramp, scalable and symbolic icons, and the copy
`DesktopIntegration` writes for a self-built binary. Run from the repository root on a Mac with
Xcode: `python3 scripts/app-icon/make.py`.

The picture is a prompt, `›_`, in Liquid Glass over a night sky with an aurora curtain rising
behind it: the chevron is the command, the amber cursor is the agent waiting on the person, and
the aurora is the stream of its work coming in from far away.
"""

import base64
import glob
import io
import json
import os
import shutil
import subprocess
import tempfile

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
ROOT = os.getcwd()
DOCUMENT = os.path.join(ROOT, "Resources", "AppIcon.icon")
LINUX = os.path.join(ROOT, "packaging", "linux")
APP_ID = "io.github.guitaripod.Tailscode"
LINUX_SOURCES = os.path.join(ROOT, "TailscodeLinux", "Sources", "TailscodeLinux")
ICTOOL = sorted(glob.glob("/Applications/Xcode*.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"))

CHEVRON = ((300, 318), (528, 512), (300, 706))
CHEVRON_WIDTH = 132
CURSOR = (584, 668, 796, 772)
AMBER = "srgb:1.00000,0.67059,0.21569,1.00000"
SKY_FILL = "srgb:0.04314,0.06275,0.20000,1.00000"
AURORA = ("#5CFFB8", "#22D3EE", "#8B5CF6", "#F472B6")
EDGE_LIFT = 660
EDGE_SLOPE = 0.42
RISE = 300
LINUX_SCALE = 0.88
LINUX_SIZES = (16, 24, 32, 48, 64, 128, 256, 512)


def hex_rgb(value):
    value = value.lstrip("#")
    return np.array([int(value[i:i + 2], 16) / 255 for i in (0, 2, 4)])


def vertical(top, bottom):
    t = np.linspace(0, 1, SIZE)[:, None, None]
    return np.broadcast_to(hex_rgb(top) * (1 - t) + hex_rgb(bottom) * t, (SIZE, SIZE, 3)).copy()


def screen(*layers):
    result = np.zeros((SIZE, SIZE, 3))
    for layer in layers:
        result = 1 - (1 - result) * (1 - np.clip(layer, 0, 1))
    return result


def edge_at(x):
    return EDGE_LIFT - EDGE_SLOPE * (x - 512) + 60 * np.sin(x / SIZE * 2 * np.pi * 0.9 + 0.4)


def smooth_noise(count, seed, scales):
    rng = np.random.default_rng(seed)
    x = np.arange(count)
    total = np.zeros(count)
    for scale, weight in scales:
        knots = rng.random(count // scale + 3)
        total += weight * np.interp(x / scale, np.arange(len(knots)), knots)
    return total / sum(weight for _, weight in scales)


def star_positions():
    rng = np.random.default_rng(11)
    placed = []
    while len(placed) < 16:
        x, y = rng.uniform(90, 934), rng.uniform(80, 560)
        if y > edge_at(x) - 260:
            continue
        placed.append((x, y, rng.uniform(2.2, 4.2), rng.uniform(120, 230) / 255))
    return placed


def stars(gain):
    field = Image.new("L", (SIZE, SIZE), 0)
    draw = ImageDraw.Draw(field)
    for x, y, r, level in star_positions():
        draw.ellipse([x - r, y - r, x + r, y + r], fill=int(level * 255))
    soft = np.asarray(field.filter(ImageFilter.GaussianBlur(1.2)), dtype=float)[..., None] / 255
    return soft * gain


def sky(dark):
    base = vertical("#0A1033", "#02040D") if dark else vertical("#18206E", "#070B26")
    xs = np.arange(SIZE)[None, :].astype(float)
    ys = np.arange(SIZE)[:, None].astype(float)
    d = ys - edge_at(xs)
    above = np.exp(-np.clip(-d, 0, None) / RISE)
    below = np.exp(-(np.clip(d, 0, None) ** 2) / (2 * 48 ** 2)) * 0.85 + 0.15 * np.exp(-np.clip(d, 0, None) / 140)
    rays = 0.45 + 0.55 * smooth_noise(SIZE, 7, [(9, 0.5), (23, 0.8), (61, 1.0)])[None, :]
    intensity = np.where(d < 0, above, below) * rays
    palette = np.array([hex_rgb(c) for c in AURORA])
    position = np.clip(-d / 520, 0, 1) * (len(palette) - 1)
    low = np.clip(position.astype(int), 0, len(palette) - 2)
    mix = (position - low)[..., None]
    color = palette[low] * (1 - mix) + palette[low + 1] * mix
    light = color * intensity[..., None] * (0.7 if dark else 1.0)
    curtain = np.asarray(
        Image.fromarray((np.clip(light, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(6)),
        dtype=float) / 255
    image = screen(base, curtain, stars(0.55 if dark else 0.75))
    return Image.fromarray((np.clip(image, 0, 1) * 255).astype(np.uint8))


def svg(body):
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{SIZE}" height="{SIZE}" '
        f'viewBox="0 0 {SIZE} {SIZE}">{body}</svg>\n'
    )


def chevron_outline():
    """The chevron as the outline of its round-capped, round-joined stroke, one closed shape: Liquid
    Glass reads an open stroke as a closed path and draws a seam across the chevron's mouth."""
    (ax, ay), (bx, by), (cx, cy) = CHEVRON
    r = CHEVRON_WIDTH / 2
    length = np.hypot(bx - ax, by - ay)
    ux, uy = (bx - ax) / length, (by - ay) / length
    m1 = (uy * r, -ux * r)
    m2 = (uy * r, ux * r)
    inner_x = ax - m1[0] + ux * ((by - (ay - m1[1])) / uy)
    points = {
        "a_out": (ax + m1[0], ay + m1[1]), "b_out1": (bx + m1[0], by + m1[1]),
        "b_out2": (bx + m2[0], by + m2[1]), "c_out": (cx + m2[0], cy + m2[1]),
        "c_in": (cx - m2[0], cy - m2[1]), "inner": (inner_x, by), "a_in": (ax - m1[0], ay - m1[1]),
    }
    p = {key: f"{x:.2f} {y:.2f}" for key, (x, y) in points.items()}
    return (
        f"M {p['a_out']} L {p['b_out1']} A {r} {r} 0 0 1 {p['b_out2']} L {p['c_out']} "
        f"A {r} {r} 0 0 1 {p['c_in']} L {p['inner']} L {p['a_in']} A {r} {r} 0 0 1 {p['a_out']} Z"
    )


def chevron_svg():
    return svg(f'<path d="{chevron_outline()}" fill="#FFFFFF"/>')


def cursor_svg():
    x0, y0, x1, y1 = CURSOR
    return svg(f'<rect x="{x0}" y="{y0}" width="{x1 - x0}" height="{y1 - y0}" rx="{(y1 - y0) / 2}" fill="#FFFFFF"/>')


def sky_layer(name, image, shown_in):
    return {
        "name": name,
        "image-name": image,
        "glass": False,
        "hidden-specializations": [
            {"value": shown_in != "light"},
            {"appearance": "dark", "value": shown_in != "dark"},
            {"appearance": "tinted", "value": True},
        ],
    }


def document():
    return {
        "fill": {"solid": SKY_FILL},
        "groups": [
            {
                "name": "Cursor",
                "layers": [
                    {
                        "name": "cursor",
                        "image-name": "cursor.svg",
                        "glass": True,
                        "fill-specializations": [
                            {"value": {"solid": AMBER}},
                            {"appearance": "tinted", "value": {"solid": "srgb:1.00000,1.00000,1.00000,1.00000"}},
                        ],
                    }
                ],
                "shadow": {"kind": "neutral", "opacity": 0.5},
                "translucency": {"enabled": True, "value": 0.3},
            },
            {
                "name": "Chevron",
                "layers": [{"name": "chevron", "image-name": "chevron.svg", "glass": True}],
                "shadow": {"kind": "neutral", "opacity": 0.5},
                "translucency": {"enabled": True, "value": 0.4},
            },
            {
                "name": "Aurora",
                "layers": [sky_layer("aurora", "aurora.png", "light"), sky_layer("aurora-dark", "aurora-dark.png", "dark")],
                "shadow": {"kind": "none", "opacity": 0},
                "translucency": {"enabled": False, "value": 0},
            },
        ],
        "supported-platforms": {"squares": "shared"},
    }


def write_document():
    if os.path.isdir(DOCUMENT):
        shutil.rmtree(DOCUMENT)
    assets = os.path.join(DOCUMENT, "Assets")
    os.makedirs(assets)
    sky(False).save(os.path.join(assets, "aurora.png"), optimize=True)
    sky(True).save(os.path.join(assets, "aurora-dark.png"), optimize=True)
    with open(os.path.join(assets, "chevron.svg"), "w") as handle:
        handle.write(chevron_svg())
    with open(os.path.join(assets, "cursor.svg"), "w") as handle:
        handle.write(cursor_svg())
    with open(os.path.join(DOCUMENT, "icon.json"), "w") as handle:
        json.dump(document(), handle, indent=2)
        handle.write("\n")


def ictool_render(platform, rendition, path):
    subprocess.run(
        [ICTOOL[-1], DOCUMENT, "--export-image", "--output-file", path, "--platform", platform,
         "--rendition", rendition, "--width", str(SIZE), "--height", str(SIZE), "--scale", "1"],
        check=True, stdout=subprocess.DEVNULL)
    return Image.open(path).convert("RGBA")


def desktop_tile(art):
    """The Mac rendition, inset and lifted on a soft shadow, the way a desktop's own icons sit."""
    inner = int(SIZE * LINUX_SCALE)
    shrunk = art.resize((inner, inner), Image.Resampling.LANCZOS)
    offset = (SIZE - inner) // 2
    shadow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    alpha = Image.new("L", (SIZE, SIZE), 0)
    alpha.paste(shrunk.getchannel("A"), (offset, offset + 14))
    shadow.putalpha(alpha.filter(ImageFilter.GaussianBlur(18)).point(lambda v: int(v * 0.35)))
    tile = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    tile.alpha_composite(shadow)
    tile.alpha_composite(shrunk, (offset, offset))
    return tile


def edge_path(lift):
    points = [(x, edge_at(x) - lift) for x in range(-40, SIZE + 41, 32)]
    return "M " + " L ".join(f"{x:.0f} {y:.1f}" for x, y in points)


def linux_svg():
    """A vector cousin of the glass icon for desktops that draw the scalable one: the same sky,
    curtain, stars, prompt and cursor, inset like the raster ramp."""
    x0, y0, x1, y1 = CURSOR
    folds = []
    for step in range(5):
        t = step / 4
        position = t * (len(AURORA) - 1)
        low = min(int(position), len(AURORA) - 2)
        mix = position - low
        color = hex_rgb(AURORA[low]) * (1 - mix) + hex_rgb(AURORA[low + 1]) * mix
        rgb = "#" + "".join(f"{int(round(c * 255)):02X}" for c in color)
        folds.append(
            f'<path d="{edge_path(30 + step * 60)}" fill="none" stroke="{rgb}" stroke-width="90" '
            f'stroke-opacity="{0.32 * (1 - t) ** 1.2 + 0.04:.3f}" filter="url(#soft)"/>')
    noise = smooth_noise(SIZE, 7, [(9, 0.5), (23, 0.8), (61, 1.0)])
    rays = []
    for x in range(-12, SIZE + 12, 12):
        strength = noise[min(max(x, 0), SIZE - 1)]
        height = RISE * (0.9 + 1.1 * strength)
        top = edge_at(x) - height
        rays.append(
            f'<rect x="{x}" y="{top:.0f}" width="13" height="{height + 24:.0f}" fill="url(#ray)" '
            f'fill-opacity="{0.25 + 0.75 * strength:.2f}"/>')
    folds.append('<g filter="url(#rays)">' + "".join(rays) + "</g>")
    stars_markup = "".join(
        f'<circle cx="{x:.0f}" cy="{y:.0f}" r="{r:.1f}" fill="#FFFFFF" fill-opacity="{level * 0.75:.2f}"/>'
        for x, y, r, level in star_positions())
    inset = (SIZE - SIZE * LINUX_SCALE) / 2
    body = (
        '<defs>'
        '<linearGradient id="sky" x1="0" y1="0" x2="0" y2="1024" gradientUnits="userSpaceOnUse">'
        '<stop offset="0" stop-color="#18206E"/><stop offset="1" stop-color="#070B26"/></linearGradient>'
        '<linearGradient id="glass" x1="0" y1="300" x2="0" y2="780" gradientUnits="userSpaceOnUse">'
        '<stop offset="0" stop-color="#FFFFFF"/><stop offset="1" stop-color="#D6E4EE"/></linearGradient>'
        '<linearGradient id="amber" x1="0" y1="668" x2="0" y2="772" gradientUnits="userSpaceOnUse">'
        '<stop offset="0" stop-color="#FFC45E"/><stop offset="1" stop-color="#E8962A"/></linearGradient>'
        '<linearGradient id="ray" x1="0" y1="1" x2="0" y2="0">'
        f'<stop offset="0" stop-color="{AURORA[0]}" stop-opacity="0.95"/>'
        f'<stop offset="0.3" stop-color="{AURORA[1]}" stop-opacity="0.6"/>'
        f'<stop offset="0.65" stop-color="{AURORA[2]}" stop-opacity="0.28"/>'
        f'<stop offset="1" stop-color="{AURORA[3]}" stop-opacity="0"/></linearGradient>'
        '<filter id="soft" x="-10%" y="-30%" width="120%" height="160%"><feGaussianBlur stdDeviation="16"/></filter>'
        '<filter id="rays" x="-5%" y="-10%" width="110%" height="120%"><feGaussianBlur stdDeviation="5"/></filter>'
        '<filter id="lift" x="-20%" y="-20%" width="140%" height="140%">'
        '<feDropShadow dx="0" dy="14" stdDeviation="18" flood-color="#000000" flood-opacity="0.35"/></filter>'
        '<clipPath id="tile"><rect width="1024" height="1024" rx="232"/></clipPath>'
        '</defs>'
        f'<g transform="translate({inset:.2f} {inset:.2f}) scale({LINUX_SCALE})">'
        '<g filter="url(#lift)"><rect width="1024" height="1024" rx="232" fill="url(#sky)"/></g>'
        '<g clip-path="url(#tile)">'
        + "".join(folds)
        + f'<path d="{edge_path(0)}" fill="none" stroke="#7DFFC8" stroke-width="26" stroke-opacity="0.8" filter="url(#soft)"/>'
        + stars_markup
        + f'<path d="{chevron_outline()}" fill="url(#glass)"/>'
        f'<rect x="{x0}" y="{y0}" width="{x1 - x0}" height="{y1 - y0}" rx="{(y1 - y0) / 2}" fill="url(#amber)"/>'
        '</g></g>'
    )
    return svg(body)


def symbolic_svg():
    return (
        '<svg width="16" height="16" viewBox="0 0 16 16" xmlns="http://www.w3.org/2000/svg">\n'
        '  <path d="M 2.6 2.9 L 7.4 7 L 2.6 11.1" fill="none" stroke="currentColor" stroke-width="2.3" '
        'stroke-linecap="round" stroke-linejoin="round"/>\n'
        '  <rect x="8.6" y="10.2" width="5.6" height="2.4" rx="1.2" fill="currentColor"/>\n'
        '</svg>\n'
    )


def write_linux(mac_art):
    tile = desktop_tile(mac_art)
    for size in LINUX_SIZES:
        path = os.path.join(LINUX, "icons", "hicolor", f"{size}x{size}", "apps", f"{APP_ID}.png")
        tile.resize((size, size), Image.Resampling.LANCZOS).save(path, optimize=True)
    scalable = linux_svg()
    for path in (
        os.path.join(LINUX, f"{APP_ID}.svg"),
        os.path.join(LINUX, "icons", "hicolor", "scalable", "apps", f"{APP_ID}.svg"),
    ):
        with open(path, "w") as handle:
            handle.write(scalable)
    symbolic = symbolic_svg()
    for path in (
        os.path.join(LINUX, f"{APP_ID}-symbolic.svg"),
        os.path.join(LINUX, "icons", "hicolor", "symbolic", "apps", f"{APP_ID}-symbolic.svg"),
    ):
        with open(path, "w") as handle:
            handle.write(symbolic)
    return tile, scalable


def embed_linux(tile, scalable):
    """The icon `DesktopIntegration` writes for a self-built binary, generated into two Swift files
    of its own so neither holds more than the architecture check's thousand lines."""
    raster = io.BytesIO()
    tile.resize((256, 256), Image.Resampling.LANCZOS).save(raster, format="PNG", optimize=True)
    encoded = base64.b64encode(raster.getvalue()).decode()
    lines = "\n".join("        " + encoded[i:i + 76] for i in range(0, len(encoded), 76))
    markup = "\n".join("        " + line for line in scalable.strip().replace("><", ">\n<").split("\n"))
    with open(os.path.join(LINUX_SOURCES, "DesktopIcon.swift"), "w") as handle:
        handle.write(
            "/// The app's icon as `DesktopIntegration` installs it for a binary the person built, written by\n"
            "/// `scripts/app-icon/make.py` from the same source as every other client's icon.\n"
            "enum DesktopIcon {\n"
            "    static let svg = \"\"\"\n" + markup + "\n        \"\"\"\n}\n")
    with open(os.path.join(LINUX_SOURCES, "DesktopIcon+Raster.swift"), "w") as handle:
        handle.write(
            "extension DesktopIcon {\n"
            "    /// A 256px PNG of the same icon: KDE's launcher and taskbar resolve fixed-size PNGs reliably\n"
            "    /// where an SVG depends on which gdk-pixbuf/Qt loaders the machine happens to have.\n"
            "    static let pngBase64 = \"\"\"\n" + lines + "\n        \"\"\"\n}\n")


def main():
    if not ICTOOL:
        raise SystemExit("Icon Composer's ictool was not found in any /Applications/Xcode*.app")
    write_document()
    with tempfile.TemporaryDirectory() as scratch:
        mac_art = ictool_render("macOS", "Default", os.path.join(scratch, "mac.png"))
    tile, scalable = write_linux(mac_art)
    embed_linux(tile, scalable)
    print(DOCUMENT)


main()
