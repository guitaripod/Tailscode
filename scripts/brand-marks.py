#!/usr/bin/env python3
"""Writes TailscodeCore's BrandMark+Outlines.swift: each company's own mark as one flat outline.

The marks are the companies' own, taken as the single-colour 24 x 24 drawings of
@lobehub/icons-static-svg (MIT; the marks stay their owners' trademarks), plus Oh My Pi's from its
repository (assets/icon.svg). A client draws an outline with moves, lines and cubic curves and
nothing else, so every path is flattened here: relative commands made absolute, smooth and
quadratic curves and arcs turned into cubics, numbers kept to a hundredth of the 24-unit box. A
drawing that needs more than one ink, or whose parts overlap (Google's, Azure's, LM Studio's), has
no single outline and is left out: `--sheet` says when one strays.

  npm pack @lobehub/icons-static-svg && tar xzf lobehub-icons-static-svg-*.tgz
  scripts/brand-marks.py package/icons                 write the Swift file
  scripts/brand-marks.py package/icons --sheet DIR     also write DIR/<mark>.svg, original beside flattened,
                                                       and print how far each flattened mark strays (needs
                                                       rsvg-convert and Pillow)
"""
import math
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "TailscodeCore/Sources/TailscodeCore/BrandMark+Outlines.swift")
BOX = 24.0

MARKS = {
    "claude": "claude", "anthropic": "anthropic", "claudeCode": "claudecode", "openAI": "openai", "codex": "codex",
    "gemini": "gemini", "gemma": "gemma", "grok": "grok", "xAI": "xai",
    "deepSeek": "deepseek", "qwen": "qwen", "kimi": "kimi", "moonshot": "moonshot", "zai": "zai",
    "meta": "meta", "mistral": "mistral", "cohere": "cohere", "microsoft": "microsoft", "nova": "nova",
    "miniMax": "minimax", "hunyuan": "hunyuan", "nvidia": "nvidia", "perplexity": "perplexity",
    "liquid": "liquid", "xiaomi": "xiaomimimo", "aionLabs": "aionlabs", "sakana": "sakana",
    "stepFun": "stepfun", "upstage": "upstage", "baidu": "baidu", "byteDance": "bytedance",
    "morph": "morph", "relace": "relace", "ibm": "ibm", "nous": "nousresearch", "inception": "inception",
    "ai21": "ai21", "reka": "reka", "perceptron": "perceptron", "reflection": "reflection", "ling": "ling",
    "fireworks": "fireworks", "openRouter": "openrouter", "ollama": "ollama", "openCode": "opencode",
    "hermes": "hermesagent", "goose": "goose", "copilot": "githubcopilot", "antigravity": "antigravity",
    "cursor": "cursor", "kiro": "kiro", "groq": "groq",
    "cerebras": "cerebras", "together": "together", "deepInfra": "deepinfra", "huggingFace": "huggingface",
    "github": "github", "cloudflare": "cloudflare", "vercel": "vercel", "bedrock": "bedrock",
    "vertexAI": "vertexai", "novita": "novita", "nebius": "nebius",
}

NUMBER = re.compile(r"[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?")
COUNTS = {"M": 2, "L": 2, "H": 1, "V": 1, "C": 6, "S": 4, "Q": 4, "T": 2, "A": 7, "Z": 0}


def commands(d):
    """The path as (letter, numbers) pairs, one per repetition, with an arc's two flags read as single
    digits the way the grammar allows them to be written without a separator."""
    position = 0
    letter = None
    while position < len(d):
        ch = d[position]
        if ch.isspace() or ch == ",":
            position += 1
            continue
        if ch.isalpha():
            letter = ch
            position += 1
            if letter in "Zz":
                yield letter, []
            continue
        if letter is None:
            sys.exit(f"path starts with a number: {d[:40]}")
        values = []
        for index in range(COUNTS[letter.upper()]):
            while position < len(d) and (d[position].isspace() or d[position] == ","):
                position += 1
            if letter in "Aa" and index in (3, 4):
                values.append(float(d[position]))
                position += 1
                continue
            match = NUMBER.match(d, position)
            if not match:
                sys.exit(f"expected a number at {position}: {d[position:position + 30]}")
            values.append(float(match.group()))
            position = match.end()
        yield letter, values
        if letter == "M":
            letter = "L"
        elif letter == "m":
            letter = "l"


def arc(x0, y0, rx, ry, turn, large, sweep, x, y):
    """An elliptical arc as cubic curves, each a quarter turn or less."""
    if rx == 0 or ry == 0 or (x0 == x and y0 == y):
        return [("L", [x, y])]
    rx, ry, phi = abs(rx), abs(ry), math.radians(turn)
    cos, sin = math.cos(phi), math.sin(phi)
    dx, dy = (x0 - x) / 2, (y0 - y) / 2
    px, py = cos * dx + sin * dy, -sin * dx + cos * dy
    grow = px * px / (rx * rx) + py * py / (ry * ry)
    if grow > 1:
        rx, ry = rx * math.sqrt(grow), ry * math.sqrt(grow)
    top = rx * rx * ry * ry - rx * rx * py * py - ry * ry * px * px
    root = math.sqrt(max(0, top) / (rx * rx * py * py + ry * ry * px * px))
    if large == sweep:
        root = -root
    cxp, cyp = root * rx * py / ry, -root * ry * px / rx
    cx, cy = cos * cxp - sin * cyp + (x0 + x) / 2, sin * cxp + cos * cyp + (y0 + y) / 2
    start = math.atan2((py - cyp) / ry, (px - cxp) / rx)
    sweep_angle = math.atan2((-py - cyp) / ry, (-px - cxp) / rx) - start
    if sweep and sweep_angle < 0:
        sweep_angle += 2 * math.pi
    if not sweep and sweep_angle > 0:
        sweep_angle -= 2 * math.pi
    pieces = max(1, math.ceil(abs(sweep_angle) / (math.pi / 2) - 1e-9))
    step = sweep_angle / pieces
    handle = 4 / 3 * math.tan(step / 4)
    out = []

    def point(angle):
        ex, ey = rx * math.cos(angle), ry * math.sin(angle)
        return cos * ex - sin * ey + cx, sin * ex + cos * ey + cy

    def tangent(angle):
        ex, ey = -rx * math.sin(angle), ry * math.cos(angle)
        return cos * ex - sin * ey, sin * ex + cos * ey

    for index in range(pieces):
        a, b = start + index * step, start + (index + 1) * step
        (ax, ay), (bx, by) = point(a), point(b)
        (tax, tay), (tbx, tby) = tangent(a), tangent(b)
        out.append(("C", [ax + handle * tax, ay + handle * tay, bx - handle * tbx, by - handle * tby, bx, by]))
    out[-1][1][4:] = [x, y]
    return out


def flatten(d):
    """The path with nothing in it but absolute M, L, C and Z."""
    out = []
    x = y = sx = sy = 0.0
    last = None
    cubic = quad = (0.0, 0.0)
    for letter, v in commands(d):
        up, rel = letter.upper(), letter.islower()
        ox, oy = (x, y) if rel else (0.0, 0.0)
        if up == "Z":
            out.append(("Z", []))
            x, y = sx, sy
        elif up == "M":
            x, y = v[0] + ox, v[1] + oy
            sx, sy = x, y
            out.append(("M", [x, y]))
        elif up == "L":
            x, y = v[0] + ox, v[1] + oy
            out.append(("L", [x, y]))
        elif up == "H":
            x = v[0] + ox
            out.append(("L", [x, y]))
        elif up == "V":
            y = v[0] + oy
            out.append(("L", [x, y]))
        elif up in "CS":
            if up == "C":
                x1, y1, x2, y2, ex, ey = v[0] + ox, v[1] + oy, v[2] + ox, v[3] + oy, v[4] + ox, v[5] + oy
            else:
                x1, y1 = (2 * x - cubic[0], 2 * y - cubic[1]) if last in ("C", "S") else (x, y)
                x2, y2, ex, ey = v[0] + ox, v[1] + oy, v[2] + ox, v[3] + oy
            out.append(("C", [x1, y1, x2, y2, ex, ey]))
            cubic = (x2, y2)
            x, y = ex, ey
        elif up in "QT":
            if up == "Q":
                qx, qy, ex, ey = v[0] + ox, v[1] + oy, v[2] + ox, v[3] + oy
            else:
                qx, qy = (2 * x - quad[0], 2 * y - quad[1]) if last in ("Q", "T") else (x, y)
                ex, ey = v[0] + ox, v[1] + oy
            out.append(("C", [x + 2 / 3 * (qx - x), y + 2 / 3 * (qy - y), ex + 2 / 3 * (qx - ex),
                              ey + 2 / 3 * (qy - ey), ex, ey]))
            quad = (qx, qy)
            x, y = ex, ey
        elif up == "A":
            ex, ey = v[5] + ox, v[6] + oy
            out.extend(arc(x, y, v[0], v[1], v[2], v[3] != 0, v[4] != 0, ex, ey))
            x, y = ex, ey
        last = up
    return closed(out)


def closed(steps):
    """Every part ended with a Z: a fill closes an open part by itself, and a drawer that strokes or
    counts parts should not have to know that."""
    out = []
    for letter, values in steps:
        if letter == "M" and out and out[-1][0] != "Z":
            out.append(("Z", []))
        out.append((letter, values))
    if out and out[-1][0] != "Z":
        out.append(("Z", []))
    return out


def rounded(x, y, w, h, r):
    """A rounded rectangle as a path."""
    return (f"M{x + r} {y}H{x + w - r}A{r} {r} 0 0 1 {x + w} {y + r}V{y + h - r}A{r} {r} 0 0 1 {x + w - r} {y + h}"
            f"H{x + r}A{r} {r} 0 0 1 {x} {y + h - r}V{y + r}A{r} {r} 0 0 1 {x + r} {y}Z")


def oh_my_pi():
    """Oh My Pi's icon (its repository's assets/icon.svg, 120 x 90) as one outline in the 24-unit box:
    the pi with the connector on its right leg, the leg ending where the connector begins so the two
    stay one shape, and the connector's two pins left open."""
    parts = [rounded(10, 8, 100, 12, 2), rounded(25, 20, 12, 62, 2), rounded(75, 20, 12, 35, 0.01),
             rounded(71, 55, 20, 16, 3), rounded(76, 59, 3, 8, 1), rounded(82, 59, 3, 8, 1)]
    scale = BOX / 120
    return [(letter, [value * scale + (3 if index % 2 else 0) for index, value in enumerate(values)])
            for letter, values in flatten("".join(parts))]


def number(value):
    text = f"{value:.2f}".rstrip("0").rstrip(".")
    return "0" if text in ("-0", "") else text


def written(steps):
    return " ".join(" ".join([letter] + [number(v) for v in values]) for letter, values in steps)


def source(folder, name):
    text = open(os.path.join(folder, name + ".svg")).read()
    view = re.search(r'viewBox="0 0 (\d+) (\d+)"', text)
    if not view or view.groups() != ("24", "24"):
        sys.exit(f"{name}: not a 24 x 24 drawing")
    if re.search(r"<(circle|rect|ellipse|polygon|polyline|line|g)\b|transform=|opacity", text):
        sys.exit(f"{name}: holds more than plain paths in one ink")
    return "".join(re.findall(r'<path[^>]*\sd="([^"]+)"', text))


def stray(folder, name, steps, sheet):
    """How far the flattened mark strays from the drawing it came from, as the share of a 256-pixel
    rendering that differs, with both written side by side into `sheet`."""
    from PIL import Image, ImageChops
    flat = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill-rule="evenodd">'
            f'<path d="{written(steps)}"/></svg>')
    flat_path = os.path.join(sheet, name + ".svg")
    open(flat_path, "w").write(flat)
    if folder is None:
        return 0.0
    pictures = []
    for path in (os.path.join(folder, name + ".svg"), flat_path):
        png = os.path.join(sheet, "render.png")
        subprocess.run(["rsvg-convert", "-w", "256", "-h", "256", "-o", png, path], check=True)
        pictures.append(Image.open(png).convert("RGBA").split()[3])
    os.remove(os.path.join(sheet, "render.png"))
    difference = ImageChops.difference(*pictures).histogram()
    return sum(count for value, count in enumerate(difference) if value > 48) / (256 * 256)


def main():
    args = sys.argv[1:]
    if not args:
        sys.exit(__doc__)
    folder = args[0]
    sheet = args[args.index("--sheet") + 1] if "--sheet" in args else None
    if sheet:
        os.makedirs(sheet, exist_ok=True)
    drawn = {}
    for case, name in MARKS.items():
        steps = flatten(source(folder, name))
        drawn[case] = written(steps)
        if sheet:
            share = stray(folder, name, steps, sheet)
            print(f"{case:14} {share:.4%}" + ("  STRAYS" if share > 0.002 else ""))
    pi = oh_my_pi()
    drawn["ohMyPi"] = written(pi)
    if sheet:
        stray(None, "ohmypi", pi, sheet)
    lines = [
        "extension BrandMark {",
        "    /// Every mark's outline as moves, lines, cubic curves and closes in a 24-unit box, filled by",
        "    /// the even-odd rule. Written by `scripts/brand-marks.py` from the companies' own drawings and",
        "    /// never by hand.",
        "    static let drawn: [BrandMark: String] = [",
    ]
    for case in sorted(drawn):
        lines.append(f'        .{case}: "{drawn[case]}",')
    lines += ["    ]", "}", ""]
    open(OUT, "w").write("\n".join(lines))
    print(f"wrote {len(drawn)} marks, {os.path.getsize(OUT) // 1024} KB")


if __name__ == "__main__":
    main()
