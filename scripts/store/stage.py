#!/usr/bin/env python3
"""Puts the finished panels where the store's uploads take them from, and says what is wrong with what is there.

    scripts/store/stage.py --made DIR     fills the folders from what compose.py wrote under DIR, then checks them
    scripts/store/stage.py --films DIR    puts moving.py's films from DIR beside their pictures, then checks everything
    scripts/store/stage.py --preview ios DIR    puts film.py's previews from DIR where they are uploaded from, then checks
    scripts/store/stage.py --preview macos DIR  the same with film-mac.py's
    scripts/store/stage.py                only checks

`store/shots/<device>/<locale>/NN-name.jpg` is what `midgar shots` uploads: ten panels for every device in each of the
eighteen locales the store page has. Fifteen of them are written; British, Australian and Mexican readers get the copy
nearest to them. A panel is a photograph with an app on it, so it is a JPEG at quality 92 with its colours at full
resolution, a quarter of what the same picture weighs as a PNG. `marketing/appstore/creative/<locale>/` is what
`scripts/asc-creative.py` uploads: the search result of iOS 27 and the header, which Apple takes only as a PNG. The
picture that has no words in it is there once, in English. A film stands in for the picture beside it.
`store/previews/<platform>/<kind>.mp4` is the App Preview that `~/Dev/preview-kit/upload.sh` sends, in English, and a
language that was filmed too has its own in a folder of its name beside it.

The check is for what an upload would refuse or a reader would trip over: a size the panel was not laid out for, a
transparent picture, a file too many or too few, an iPhone Duo set that leaves out one of the four shapes, a copy that
is not its original's, a film that does not begin as its picture or is missing in one language, a preview that is
longer or shorter than the store takes, or silent.
"""

import argparse
import json
import pathlib
import shutil
import subprocess
import sys

import numpy
from PIL import Image

from languages import COPIES, LANGUAGES
from layout import STORE, panels

ROOT = pathlib.Path(__file__).resolve().parents[2]
SHOTS, CREATIVE, PREVIEWS = ROOT / "store/shots", ROOT / "marketing/appstore/creative", ROOT / "store/previews"
DEVICES = ("iphone", "ipad", "duo", "mac")
QUALITY, FAITHFUL, HEAVIEST = 92, 40.0, 8 * 1024 * 1024
FILMS = json.loads((STORE / "moving.json").read_text())
BEGINS_AS, SHORTEST, LONGEST = 28.0, {"search": 15, "header": 10}, 30
PREVIEWED = {"ios": ("IPHONE_67.mp4", (886, 1920)), "macos": ("DESKTOP.mp4", (1920, 1080))}
DUO_SHAPES = {(1398, 2034), (2034, 1398), (2007, 2853), (2853, 2007)}


def laid_out() -> dict[str, dict[str, tuple[int, int]]]:
    """The panels of every device by name, each with the size it was laid out for."""
    out: dict = {}
    for panel in panels():
        out.setdefault(panel.device, {})[panel.id] = tuple(panel.told["size"])
    return out


def worded(name: str) -> bool:
    """Whether a creative picture has words in it, and so one of its own in every language."""
    return next(p for p in panels() if p.name == f"creative/{name}").told.get("says") is not None


def file(device: str, name: str) -> tuple[str, str]:
    """What a picture is called where it is uploaded from, and what kind it is."""
    return (f"{name}.png", "PNG") if device == "creative" and not name.startswith("search") else (f"{name}.jpg", "JPEG")


def likeness(made: Image.Image, kept: Image.Image) -> float:
    """How near one picture is to another, as a peak signal-to-noise ratio in decibels."""
    apart = numpy.asarray(made, numpy.float32) - numpy.asarray(kept.convert("RGB"), numpy.float32)
    return 10 * numpy.log10(255 ** 2 / max(float(numpy.square(apart).mean()), 1e-9))


def fill(made: pathlib.Path) -> list[str]:
    """Replaces what the folders hold, one device and language at a time, with what was composed."""
    wrong = []
    for device, names in laid_out().items():
        for lang in LANGUAGES:
            here = made / device / lang
            due = [n for n in names if device != "creative" or worded(n) or lang == "en-US"]
            absent = [n for n in due if not (here / f"{n}.png").exists()]
            if absent:
                wrong.append(f"{device}/{lang}: not composed: {', '.join(absent)}")
                continue
            folder = (CREATIVE if device == "creative" else SHOTS / device) / lang
            folder.mkdir(parents=True, exist_ok=True)
            for old in folder.iterdir():
                if old.suffix != ".mp4":
                    old.unlink()
            for name in due:
                picture, kept = Image.open(here / f"{name}.png").convert("RGB"), folder / file(device, name)[0]
                picture.save(kept, quality=QUALITY, subsampling=0, optimize=True)
                if (near := likeness(picture, Image.open(kept))) < FAITHFUL:
                    wrong.append(f"{device}/{lang}/{name}: {near:.1f} dB from what was composed")
            print(f"{device}/{lang}", flush=True)
    for copy, source in COPIES.items():
        for device in DEVICES:
            shutil.rmtree(SHOTS / device / copy, ignore_errors=True)
            shutil.copytree(SHOTS / device / source, SHOTS / device / copy)
    return wrong


def bring(films: pathlib.Path) -> list[str]:
    """Replaces the films with those that were made."""
    wrong = []
    for name in FILMS:
        for lang in LANGUAGES:
            made = films / lang / f"{name}.mp4"
            if made.exists():
                shutil.copyfile(made, CREATIVE / lang / made.name)
            else:
                wrong.append(f"creative/{lang}: no film {name} was made")
    return wrong


def previewed(platform: str, locale: str) -> pathlib.Path:
    """Where a localization's preview is uploaded from: the English one stands for every language without its own."""
    kind = PREVIEWED[platform][0]
    return PREVIEWS / platform / kind if locale == "en-US" else PREVIEWS / platform / locale / kind


def preview(platform: str, films: pathlib.Path) -> list[str]:
    """Replaces the previews of a platform with those that were filmed, and says which frame stands for them."""
    wrong = []
    shutil.rmtree(PREVIEWS / platform, ignore_errors=True)
    for locale, lang in ({lang: lang for lang in LANGUAGES} | {copy: source for copy, source in COPIES.items() if source != "en-US"}).items():
        made, kept = films / f"{lang}.mp4", previewed(platform, locale)
        if made.exists():
            kept.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(made, kept)
        else:
            wrong.append(f"{platform}/{locale}: no preview was made")
    shutil.copyfile(films / "poster.txt", PREVIEWS / platform / "poster.txt")
    return wrong


def probed(path: pathlib.Path) -> tuple[dict, float, bool]:
    """A film's picture as it is stored, how long it is, and whether there is any sound with it."""
    told = json.loads(subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "stream=codec_type,codec_name,width,height,r_frame_rate,pix_fmt:format=duration", "-of", "json", str(path)],
        check=True, capture_output=True, text=True).stdout)
    (picture,) = [stream for stream in told["streams"] if stream["codec_type"] == "video"]
    return picture, float(told["format"]["duration"]), any(stream["codec_type"] == "audio" for stream in told["streams"])


def shown(platform: str) -> list[str]:
    """What an upload would refuse in a platform's previews, and which language has none."""
    wrong, (_, size) = [], PREVIEWED[platform]
    for locale in (*LANGUAGES, *(copy for copy, source in COPIES.items() if source != "en-US")):
        path = previewed(platform, locale)
        if not path.exists():
            wrong.append(f"{path.relative_to(ROOT)} is not there")
            continue
        picture, length, heard = probed(path)
        if ((picture["width"], picture["height"]), picture["r_frame_rate"], picture["pix_fmt"], picture["codec_name"]) != (size, "30/1", "yuv420p", "h264"):
            wrong.append(f"{path.relative_to(ROOT)}: {picture}")
        if not 15 <= length <= LONGEST or not heard:
            wrong.append(f"{path.relative_to(ROOT)}: {length:.1f} s, {'with' if heard else 'without'} sound")
    if not (PREVIEWS / platform / "poster.txt").exists():
        wrong.append(f"store/previews/{platform}: poster.txt does not say which frame stands for them")
    return wrong


def played(path: pathlib.Path, told: dict) -> list[str]:
    """What an upload would refuse in one film, and whether it begins as the picture it stands in for."""
    label, wrong = path.relative_to(ROOT), []
    stream, length, _ = probed(path)
    if [stream["width"], stream["height"]] != told["size"] or stream["r_frame_rate"] != f"{told['rate']}/1" or stream["pix_fmt"] != "yuv420p":
        wrong.append(f"{label}: {stream}")
    if not SHORTEST[path.stem.split("-")[0]] <= length <= LONGEST or abs(length - told["length"]) > 0.1:
        wrong.append(f"{label}: {length:.1f} s")
    first = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], check=True, capture_output=True).stdout
    still = Image.open(path.with_name(file("creative", told["panel"].split("/")[1])[0])).convert("RGB").resize(tuple(told["size"]), Image.LANCZOS)
    if (near := likeness(Image.frombytes("RGB", tuple(told["size"]), first), still)) < BEGINS_AS:
        wrong.append(f"{label}: it begins {near:.1f} dB from the picture beside it")
    return wrong


def look(path: pathlib.Path, size: tuple[int, int], kind: str) -> list[str]:
    """What an upload would refuse in one picture."""
    label, wrong = path.relative_to(ROOT), []
    with Image.open(path) as picture:
        if picture.format != kind:
            wrong.append(f"{label}: {picture.format}, not {kind}")
        if picture.size != size:
            wrong.append(f"{label}: {picture.size[0]}x{picture.size[1]}, laid out for {size[0]}x{size[1]}")
        if picture.mode != "RGB" or "transparency" in picture.info:
            wrong.append(f"{label}: {picture.mode}, not plain RGB")
        picture.load()
    if kind == "JPEG" and path.stat().st_size > HEAVIEST:
        wrong.append(f"{label}: {path.stat().st_size / 1e6:.1f} MB")
    return wrong


def held(folder: pathlib.Path, names: list[str]) -> list[str]:
    """What is missing from a folder and what does not belong in it."""
    there = {p.name for p in folder.iterdir()} if folder.is_dir() else set()
    return [f"{folder.relative_to(ROOT)}: no {n}" for n in names if n not in there] + [f"{folder.relative_to(ROOT)}: {n} is not of the set" for n in sorted(there - set(names))]


def checked(folder: pathlib.Path, device: str, sizes: dict[str, tuple[int, int]]) -> list[str]:
    """What is wrong with one folder of pictures, and with each of them."""
    files = {file(device, name): size for name, size in sizes.items()}
    films = [f"{name}.mp4" for name in FILMS] if device == "creative" else []
    wrong = held(folder, [name for name, _ in files] + films)
    for (name, kind), size in files.items():
        if (folder / name).exists():
            wrong += look(folder / name, size, kind)
    return wrong


def check() -> list[str]:
    """Everything that is wrong with the folders."""
    wrong, layout = [], laid_out()
    for device in DEVICES:
        if len(layout[device]) != 10:
            wrong.append(f"{device}: {len(layout[device])} panels are laid out, not ten")
        for locale in (*LANGUAGES, *COPIES):
            wrong += checked(SHOTS / device / locale, device, layout[device])
        for extra in sorted({p.name for p in (SHOTS / device).iterdir()} - {*LANGUAGES, *COPIES}):
            wrong.append(f"{device}: {extra} is no locale of the store page")
    if left := DUO_SHAPES - set(layout["duo"].values()):
        wrong.append(f"duo: no panel for {sorted(left)}")
    for copy, source in COPIES.items():
        for device in DEVICES:
            for path in (SHOTS / device / source).glob("*.jpg"):
                twin = SHOTS / device / copy / path.name
                if twin.exists() and twin.read_bytes() != path.read_bytes():
                    wrong.append(f"{twin.relative_to(ROOT)}: not what {source} has")
    for lang in LANGUAGES:
        wrong += checked(CREATIVE / lang, "creative", {n: s for n, s in layout["creative"].items() if worded(n) or lang == "en-US"})
        for name, told in FILMS.items():
            if (path := CREATIVE / lang / f"{name}.mp4").exists():
                wrong += played(path, told)
    return wrong + [line for platform in PREVIEWED for line in shown(platform)]


def main():
    """Fills the folders when told where from, and checks them."""
    ask = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ask.add_argument("--made", type=pathlib.Path)
    ask.add_argument("--films", type=pathlib.Path)
    ask.add_argument("--preview", nargs=2, metavar=("PLATFORM", "DIR"), action="append", default=[])
    told = ask.parse_args()
    wrong = (fill(told.made) if told.made else []) + (bring(told.films) if told.films else [])
    for platform, films in told.preview:
        wrong += preview(platform, pathlib.Path(films))
    wrong += check()
    print("\n".join(wrong) or "every device, size and language is there and right")
    sys.exit(1 if wrong else 0)


if __name__ == "__main__":
    main()
