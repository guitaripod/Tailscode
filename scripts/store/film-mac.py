#!/usr/bin/env python3
"""Films the Mac's App Preview, one language after another: the app plays each scene itself, a frame at a time.

    scripts/store/film-mac.py --app Tailscode.app --lakes DIR --kit ~/Dev/preview-kit --takes DIR --out DIR [--lang en-US]… [--only] [SCENE…]

Runs on the Mac, through the machinery of `shoot-mac.py`: the store build under a bundle id of its own, on a virtual display
that nobody sees. There the app films itself (`FilmScenes` and `LiveFilm` in TailscodeMac), its window on a desktop that shows the lake at the
scene's hour: LAKES holds the pictures `lake.py mac` drew. `marketing/store/preview-mac.json` says which scenes there are,
how each looks and between which of its moments it is cut, as `preview.json` does for the iPhone, and so do the takes in
TAKES/LANG and the cuts in OUT. A scene that is named is filmed anew, and `--only` leaves the others and the cut alone.
APP is a Debug build of the scheme `TailscodeMacStore`, optimized as a release is. A run opens one display and keeps it, so
name every language in one run. The app's time goes on only when a frame is written (`FilmClock` and `LiveFilm`), and the time
of day with it (`film-wall.c`), so other work on the Mac makes a take longer and leaves no holes in it. The kit takes a rest
between two motions for a hole, so the cut is told that these are the app's own.
"""

import argparse
import importlib.util
import json
import pathlib
import shutil
import subprocess
import sys
import time

import numpy
from PIL import Image

from clocks import zone_at
from film import RATE, cut, day_clock, ends_in_order, is_whole, poster
from languages import LANGUAGES
from shoot import STORE

HERE = pathlib.Path(__file__).resolve().parent
FILMED = (1280, 720)
BAR = 38
WINDOW = "26,60,1228,676"
PATIENCE = 900
TRIES = 6

spec = importlib.util.spec_from_file_location("mac", HERE / "shoot-mac.py")
mac = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mac)
panels = mac.panels


def desktop(lakes: pathlib.Path, scene: dict) -> Image.Image:
    """The lake at the scene's hour, under the menu bar that is not filmed, and somebody's editor on it where the scene wants one."""
    wide, high = (2 * side for side in FILMED)
    lake = Image.open(lakes / f"{scene['lake']}.png").convert("RGB")
    low = round(lake.width * high / wide)
    lake = lake.crop((0, lake.height - low, lake.width, lake.height)).resize((wide, high), Image.LANCZOS)
    desk = Image.new("RGB", panels.PIXELS, mac.NIGHT)
    desk.paste(lake, (0, 2 * BAR))
    return mac.editor(desk) if scene.get("editor") else desk


def props(lang: str) -> dict:
    """What the filmed chats say in a language and what they show, where a sandboxed app may read it."""
    home, env = pathlib.Path(panels.CONTAINER) / "tmp", {}
    home.mkdir(parents=True, exist_ok=True)
    for name, file in (("WORDS", STORE / f"talk/{lang}.json"), ("PICTURE", STORE / f"props/dialog/{lang}.jpg")):
        if file.exists():
            shutil.copy(file, home / file.name)
            env[f"TAILSCODE_FILM_{name}"] = str(home / file.name)
    return env


def is_lit(still: pathlib.Path) -> bool:
    """Whether the button that sends is as blue as in a window somebody works in. An app that loses the front to another one while it
    starts has drawn it grey, and it stays so when the windows are drawn anew for the film."""
    seen = numpy.asarray(Image.open(still).convert("RGB")).astype(int)
    red, green, blue = numpy.moveaxis(seen[seen.shape[0] // 3:, -seen.shape[1] // 7:], 2, 0)
    return ((red < 40) & (green > 95) & (green < 160) & (blue > 225)).sum() > 1500


def filmed(speedup, app: str, display, lakes: pathlib.Path, day: dict, lang: str, scene: dict, take: pathlib.Path) -> bool:
    """One scene launched, set, filmed and kept with its moments, and whether it has a frame for every frame of the cut and shows
    the app as one that is in front."""
    made = pathlib.Path(panels.CONTAINER) / "tmp/take.mov"
    for old in (made, made.with_suffix(".json")):
        old.unlink(missing_ok=True)
    panels.zone_at_nine_forty_one = lambda: zone_at(scene["clock"])
    panels.seed_defaults = lambda *given: (mac.seed(*given), mac.dress(scene))
    panels.backdrop_for = lambda _: desktop(lakes, scene)
    master = {
        "name": scene["film"], "args": [], "delay": 1, "patience": PATIENCE, "session": "demo-c1", "window": WINDOW,
        "strings": {"tailscode.liveBudget": "all"}, **scene,
        "env": {
            **props(lang), **day, "TAILSCODE_FILM": scene["film"], "TAILSCODE_FILM_TAKE": str(made),
            "TAILSCODE_FILM_BOUNDS": f"0,{BAR},{FILMED[0]},{FILMED[1]}"}}
    still = panels.shoot(app, master, lang, display)
    take.parent.mkdir(parents=True, exist_ok=True)
    shutil.move(still, take.with_suffix(".png"))
    if not made.with_suffix(".json").exists():
        return False
    shutil.move(made, take)
    shutil.move(made.with_suffix(".json"), take.with_suffix(".json"))
    if scene.get("sends") and not is_lit(take.with_suffix(".png")):
        print(f"    {scene['film']}: the button is grey", flush=True)
    elif is_whole(speedup, scene, take, 2 * RATE):
        return True
    take.with_suffix(".json").unlink()
    return False


def main():
    """Goes through the languages, films what is not there yet, and cuts each language's preview."""
    ask = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    for name in ("app", "lakes", "kit", "takes", "out"):
        ask.add_argument(f"--{name}", type=lambda path: pathlib.Path(path).expanduser().resolve(), required=True)
    ask.add_argument("--lang", action="append")
    ask.add_argument("--only", action="store_true", help="film the named scenes and cut nothing")
    ask.add_argument("again", nargs="*", metavar="SCENE", help="scenes to film anew")
    told = ask.parse_args()
    sys.path.insert(0, str(told.kit))
    import speedup

    ends_in_order()
    plan = json.loads((STORE / "preview-mac.json").read_text())
    scenes = plan["scenes"]
    panels.POINTS = (FILMED[0], FILMED[1] + BAR)
    panels.PIXELS = tuple(2 * side for side in panels.POINTS)
    mac.WINDOW = WINDOW
    panels.OUT = str(pathlib.Path(panels.SCRATCH) / "out")
    panels.LANGUAGES = {lang: tongue.language for lang, tongue in LANGUAGES.items() if lang != "en-US"}
    panels.scrub = lambda picture: picture
    mac.seed = panels.seed_defaults
    (pathlib.Path(panels.SCRATCH) / "home").mkdir(parents=True, exist_ok=True)
    told.out.mkdir(parents=True, exist_ok=True)
    app, day, display, failed = mac.stage(told.app), day_clock(pathlib.Path(panels.SCRATCH)), panels.VirtualDisplay(), []
    for lang in told.lang or LANGUAGES:
        takes, began = told.takes / lang, time.time()
        for scene in scenes:
            take = takes / f"{scene['film']}.mov"
            if scene["film"] not in told.again and (told.only or take.with_suffix(".json").exists()):
                continue
            fine = any(filmed(speedup, app, display, told.lakes, day, lang, scene, take) for _ in range(TRIES))
            print(f"{lang}/{scene['film']}{'' if fine else '  FAILED'}", flush=True)
            failed += [] if fine else [f"{lang}/{scene['film']}"]
        if told.only or any(name.startswith(f"{lang}/") for name in failed):
            continue
        made = {
            "out": str(told.out / f"{lang}.mp4"), "size": plan["size"], "chord": plan["chord"], "allow_stalls": True,
            "segments": [
                {"clip": str(takes / f"{scene['film']}.mov"), "slow": slow, "t0": first, "dur": round(last - first, 3)}
                for scene in scenes for first, last, slow in [cut(scene, takes / f"{scene['film']}.mov")]]}
        (takes / "spec.json").write_text(json.dumps(made, indent=1))
        (told.out / "poster.txt").write_text(poster(plan, scenes, takes) + "\n")
        done = subprocess.run([sys.executable, str(told.kit / "preview.py"), str(takes / "spec.json")], capture_output=True, text=True)
        print(done.stdout + done.stderr, end="", flush=True)
        failed += [f"{lang} cut"] if done.returncode else []
        print(f"== {lang} Mac film in {time.time() - began:.0f} s", flush=True)
    display.release()
    sys.exit(f"failed: {' '.join(failed)}" if failed else 0)


if __name__ == "__main__":
    main()
