#!/usr/bin/env python3
"""Photographs the Mac app's screens for the store's panels, at the size of a MacBook Pro's display.

    scripts/store/shoot-mac.py --app Tailscode.app --out DIR [--lang en-US]… [NAME…]

Runs on the Mac, through the machinery of `scripts/shots-mac-panels.py`: the store build under a bundle id of its own,
on a virtual display that nobody sees. APP is a Debug build of the scheme `TailscodeMacStore`. Which screens, in which
theme and at what time is the `mac` part of `marketing/store/scenes.json`. Pictures go to OUT/LANG/mac/NAME.png at
3024x1986, the screen of a 14-inch MacBook Pro. A run opens one display and keeps it, so name every language in one run.
"""

import argparse
import importlib.util
import json
import os
import pathlib
import shutil
import signal
import subprocess

from PIL import Image, ImageDraw

from clocks import zone_at
from languages import LANGUAGES

ROOT = pathlib.Path(__file__).resolve().parents[2]
SCREEN = (1512, 993)
WINDOW = "10,40,1492,945"
NIGHT = (5, 6, 10)
FILES = (("pulse-server", 0), ("Sources", 1), ("Socket", 2), ("Backoff.swift", 3), ("Jitter.swift", 3), ("Reconnect.swift", 3), ("Tests", 1), ("Package.swift", 1))
PAPER = {0xC678DD: 0x8B3DB8, 0xABB2BF: 0x2C303A, 0xE5C07B: 0x8F6200, 0xE06C75: 0xB3303B, 0x61AFEF: 0x0B5CC0, 0xD19A66: 0xAD5200}

spec = importlib.util.spec_from_file_location("panels", ROOT / "scripts/shots-mac-panels.py")
panels = importlib.util.module_from_spec(spec)
spec.loader.exec_module(panels)


def dress(scene: dict):
    """Writes the theme and its face over the preferences the panels start from, and has them read afresh."""
    path = os.path.join(panels.CONTAINER, "Library/Preferences", panels.BUNDLE + ".plist")
    for command in (f"Set :tailscode.appearance {scene['look']}", f"Add :tailscode.theme string {scene['theme']}"):
        subprocess.run(["/usr/libexec/PlistBuddy", "-c", command, path], check=True)
    reread()


def reread():
    """Ends this login's preferences daemon, which starts again and reads the files afresh. A simulator that is running
    has one of its own under the same name, child of its own launchd, and that one is left alone."""
    rows = subprocess.run(["/bin/ps", "-axo", "pid=,ppid=,user=,comm="], capture_output=True, text=True, check=True)
    for pid, parent, user, name in (row.split(None, 3) for row in rows.stdout.splitlines()):
        if parent == "1" and user == os.environ["USER"] and name.endswith("/cfprefsd"):
            os.kill(int(pid), signal.SIGTERM)


def ink(value: int) -> tuple[int, int, int]:
    """A colour written as one number."""
    return value >> 16 & 255, value >> 8 & 255, value & 255


def editor(desk: Image.Image) -> Image.Image:
    """Somebody's code editor by daylight, as wide as the chat window is in the other pictures."""
    left, top, wide, high = (2 * int(side) for side in WINDOW.split(","))
    right, bottom, side = left + wide, top + high, left + 430
    draw = ImageDraw.Draw(desk)
    draw.rounded_rectangle([left, top, right, bottom], radius=36, fill=(253, 253, 254))
    draw.rounded_rectangle([left, top, side, bottom], radius=36, fill=(238, 240, 245))
    draw.rectangle([side - 40, top, side, bottom], fill=(238, 240, 245))
    draw.rounded_rectangle([left, top, right, top + 92], radius=36, fill=(230, 232, 238))
    draw.rectangle([left, top + 46, right, top + 92], fill=(230, 232, 238))
    for spot, color in enumerate(((255, 95, 87), (254, 188, 46), (40, 200, 64))):
        draw.ellipse([left + 34 + spot * 44, top + 32, left + 62 + spot * 44, top + 60], fill=color)
    face = panels.font("/System/Library/Fonts/SFNS.ttf", 29)
    draw.text(((left + right) / 2, top + 46), "Reconnect.swift", font=face, fill=(70, 75, 88), anchor="mm")
    for row, (name, deep) in enumerate(FILES):
        y = top + 138 + row * 58
        if name == "Reconnect.swift":
            draw.rounded_rectangle([left + 16, y - 26, side - 16, y + 26], radius=12, fill=(211, 217, 229))
        draw.text((left + 40 + deep * 30, y), name, font=face, fill=(52, 57, 70), anchor="lm")
    mono = panels.font("/System/Library/Fonts/Menlo.ttc", 36)
    for row, line in enumerate(panels.CODE):
        y = top + 138 + row * 58
        draw.text((side + 86, y), str(row + 1), font=mono, fill=(170, 175, 187), anchor="rm")
        x = side + 124
        for text, color in line:
            draw.text((x, y), text, font=mono, fill=ink(PAPER.get(color, color)), anchor="lm")
            x += draw.textlength(text, font=mono)
    return desk


def backdrop(kind: str | None) -> Image.Image:
    """What stands behind the windows: nothing, or somebody's editor."""
    desk = Image.new("RGB", panels.PIXELS, NIGHT)
    return editor(desk) if kind == "editor" else desk


def words(lang: str, said: str) -> str:
    """A question of the filmed chats in `lang`, in its own words where they are written."""
    book = ROOT / f"marketing/store/talk/{lang}.json"
    return json.loads(book.read_text()).get(said, said) if book.exists() else said


def surface(scene: dict, lang: str) -> list[str]:
    """The arguments that open what the scene shows over the chat window, and what is written in it."""
    return ["--open", scene["open"].format(say=words(lang, scene.get("say", "")))] if "open" in scene else []


def stage(app: pathlib.Path) -> str:
    """The app under a bundle id of its own, signed for its sandbox."""
    product = pathlib.Path(panels.DERIVED) / "Build/Products/Debug/Tailscode.app"
    if app.resolve() != product.resolve():
        shutil.rmtree(product, ignore_errors=True)
        shutil.copytree(app, product, symlinks=True)
    return panels.stage()


def main():
    """Every language, and every screen in it."""
    ask = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ask.add_argument("--app", type=pathlib.Path, required=True)
    ask.add_argument("--out", type=pathlib.Path, required=True)
    ask.add_argument("--lang", action="append")
    ask.add_argument("--missing", action="store_true", help="only what is not there yet")
    ask.add_argument("names", nargs="*")
    told = ask.parse_args()
    scenes = [s for s in json.loads((ROOT / "marketing/store/scenes.json").read_text())["mac"] if not told.names or s["name"] in told.names]
    panels.POINTS, panels.PIXELS = SCREEN, (SCREEN[0] * 2, SCREEN[1] * 2)
    panels.OUT = os.path.join(panels.SCRATCH, "out")
    panels.wallpaper = lambda: backdrop(None)
    panels.backdrop_for = backdrop
    panels.LANGUAGES = {lang: tongue.language for lang, tongue in LANGUAGES.items() if lang != "en-US"}
    seed, guards = panels.seed_defaults, panels.REQUIRED_GUARDS
    os.makedirs(os.path.join(panels.SCRATCH, "home"), exist_ok=True)
    app = stage(told.app)
    panels.write_wallpaper()
    display = panels.VirtualDisplay()
    for lang in told.lang or LANGUAGES:
        for scene in scenes:
            made = told.out / lang / "mac" / f"{scene['name']}.png"
            if told.missing and made.exists():
                continue
            panels.zone_at_nine_forty_one = lambda clock=scene["clock"]: zone_at(clock)
            panels.seed_defaults = lambda *given, scene=scene: (seed(*given), dress(scene))
            panels.REQUIRED_GUARDS = guards - ({"first run"} if scene.get("open", "").startswith(("welcome", "first-run")) else set())
            master = {"window": WINDOW, "scale": 1.3, "args": surface(scene, lang), **scene}
            made.parent.mkdir(parents=True, exist_ok=True)
            shutil.move(panels.shoot(app, master, lang, display), made)
            print(made, flush=True)
    display.release()


if __name__ == "__main__":
    main()
