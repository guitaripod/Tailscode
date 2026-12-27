#!/usr/bin/env python3
"""Films the App Preview, one language after another: the app plays each scene itself, slowed, and it is cut to life speed.

    scripts/store/film.py --app Tailscode.app --kit ~/Dev/preview-kit --takes DIR --out DIR [--lang en-US]… [--simulator NAME] [SCENE…]

Runs on the Mac, on the simulator `shoot.py` photographs the iPhone with, or on one of another name, so that two runs
can share the languages. `marketing/store/preview.json` says which scenes of `FilmScenes` there are, how each looks and
between which of its moments it is cut: `["sent", -1.1]` is 1.1 seconds before the sentence was sent. A take goes to
TAKES/LANG/SCENE.mov with its moments beside it in SCENE.json, and stays until it is named again; without a frame for
every frame of the cut it is taken anew, slower than before, and it is not kept when the last try leaves one out too.
A run that is stopped (SIGTERM) ends its recording and drops the take it was on, so the next one goes on from there.
The kit's `preview.py` makes OUT/LANG.mp4 out of them, with its own check that nothing stalls, and OUT/poster.txt says
which frame stands for it. The app is a debug build, for only that one plays scenes, optimized as a release is:
`xcodebuild … -configuration Debug SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule`.
"""

import argparse
import json
import os
import pathlib
import signal
import subprocess
import sys
import tempfile
import time
from collections.abc import Callable

from languages import LANGUAGES, Language
from shoot import STORE, Simulator, said, simctl, waited

RATE = 30
DISSOLVE = 0.3
SLOWER, SLOWEST = 1.6, 16
BUSY = 5
TRIES = 4


def recorded(sim: Simulator, scene: dict, cues: pathlib.Path, take: pathlib.Path) -> dict[str, float] | None:
    """The scene in one recording, and at which second of it each moment came. The app tells them by its own time of day, which
    goes as slowly as the scene does from the moment it is set."""
    take.parent.mkdir(parents=True, exist_ok=True)
    camera = subprocess.Popen(
        ["xcrun", "simctl", "io", sim.id, "recordVideo", "--codec=hevc", "--mask=ignored", "--force", str(take)],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    try:
        told = ""
        while "Recording started" not in told:
            if not (line := camera.stdout.readline()):
                sys.exit(f"{sim.id} cannot be recorded, start it anew: {told.strip().splitlines()[-1:]}")
            told += line
        began = time.time()
        time.sleep(0.5)
        (cues / "roll").write_text(str(time.time()))
        done = waited(cues / "cut", 45 * scene["slow"])
        time.sleep(0.4 * scene["slow"])
    finally:
        camera.send_signal(signal.SIGINT)
        camera.wait(60)
    if not done:
        return None
    moments = {cue.name: float(cue.read_text()) for cue in cues.iterdir()}
    ready, roll = moments.pop("set"), moments.pop("roll")
    return {"roll": roll - began, **{name: ready + (told - ready) * scene["slow"] - began for name, told in moments.items()}}


def paces(scene: dict) -> list[dict]:
    """The scene as slow as the plan has it, and slower for each time a take misses a frame: what the simulator needs for one
    of its longer moments does not grow with the scene, so it falls between two frames in the end. The app takes a whole
    number of times up to sixteen, and plays at life speed when it is told anything else; at sixteen it is only tried again."""
    return [{**scene, "slow": min(SLOWEST, round(scene["slow"] * SLOWER ** time))} for time in range(TRIES)]


def day_clock(folder: pathlib.Path, *sdk: str) -> dict[str, str]:
    """What has an app keep the time of day of its film (`film-wall.c`), built for the Mac or for the SDK that is named."""
    folder.mkdir(parents=True, exist_ok=True)
    built = folder / "film-wall.dylib"
    subprocess.run(["xcrun", *sdk, "clang", "-O2", "-dynamiclib", "-o", built, pathlib.Path(__file__).with_name("film-wall.c")], check=True)
    return {"DYLD_INSERT_LIBRARIES": str(built)}


def filmed(sim: Simulator, day: dict, tongue: Language, scene: dict, told: dict, take: pathlib.Path) -> bool:
    """One scene launched, set, recorded and kept with its moments and with how slowly it was played."""
    env = {**day, "MIDGAR_FILM_SLOW": str(scene["slow"]), **({"TAILSCODE_FILM_END": scene["end"]} if "end" in scene else {})}
    with tempfile.TemporaryDirectory(prefix="film-cues.") as folder:
        cues = pathlib.Path(folder)
        sim.dress(scene["clock"], scene["size"], scene["look"])
        sim.launch(tongue, {**scene, "env": env}, cues, told)
        moments = None
        if waited(cues / "set", 60 * scene["slow"]):
            time.sleep(0.6)
            moments = recorded(sim, scene, cues, take)
        simctl("terminate", sim.id, "com.guitaripod.tailscode")
    if moments:
        take.with_suffix(".json").write_text(json.dumps({"slow": scene["slow"], **moments}, indent=1))
    return bool(moments)


def second(take: pathlib.Path, moment: str) -> float:
    """At which second of life one of a take's moments came."""
    moments = json.loads(take.with_suffix(".json").read_text())
    return moments[moment] / moments.get("slow", 1)


def cut(scene: dict, take: pathlib.Path) -> tuple[float, float, float]:
    """From which second to which the scene is shown, in seconds of life, and how slowly it was played."""
    first, last = (round(second(take, moment) + more, 3) for moment, more in (scene["from"], scene["until"]))
    return first, last, json.loads(take.with_suffix(".json").read_text()).get("slow", 1)


def is_whole(speedup, scene: dict, take: pathlib.Path, rate: int) -> bool:
    """Whether the take holds a frame for every frame of the cut at so many a second, and where it does not."""
    first, last, slow = cut(scene, take)
    gaps = speedup.repeats(speedup.frame_times(str(take)), slow, rate, first, last - first)
    if gaps:
        print(f"    {take.stem}{f' {slow} times slower' if slow > 1 else ''}: {len(gaps)} gaps, the worst " + ", ".join(f"{ms:.0f} ms at {at:.2f} s" for at, ms in sorted(gaps, key=lambda gap: -gap[1])[:4]), flush=True)
    return not gaps


def calm():
    """Waits until others leave enough of the Mac to a take: under more than BUSY for each core none comes out whole, and each that is
    tried is more of that work."""
    looks = 0
    while os.getloadavg()[0] > BUSY * os.cpu_count():
        if looks % 30 == 0:
            print(f"    waiting for a calmer Mac, its load is {os.getloadavg()[0]:.0f}", flush=True)
        time.sleep(10)
        looks += 1


def kept(speedup, scene: dict, take: pathlib.Path, shot: Callable[[dict], bool], rate: int = 2 * RATE) -> bool:
    """Films the scene with `shot` until a take is whole at `rate`: twice that of the film, where motion is as even as it can be,
    if nothing else is asked for. On a Mac that others keep busy that may never come, so the last try is good when it is whole
    at the film's own rate, which no frame repeats in either. Without one, and when the run ends on the way, nothing says that
    there is a take."""
    whole = False
    try:
        whole = any(
            shot(slowed) and is_whole(speedup, slowed, take, RATE if left == 0 else rate)
            for left, slowed in zip(reversed(range(TRIES)), paces(scene)))
    finally:
        if not whole:
            take.with_suffix(".json").unlink(missing_ok=True)
    return whole


def ends_in_order():
    """Has a run that is told to stop leave through its `finally` clauses, for a recording that outlives it spoils every later take."""
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(128 + signal.SIGTERM))


def poster(plan: dict, scenes: list[dict], takes: pathlib.Path) -> str:
    """Which frame of the cut stands for it, as the store writes a time."""
    film, name, more = plan["poster"]
    passed = 0.0
    for scene in scenes:
        first, last, _ = cut(scene, takes / f"{scene['film']}.mov")
        if scene["film"] == film:
            frames = round((passed + second(takes / f"{film}.mov", name) + more - first) * RATE)
            return f"00:00:{frames // RATE:02d}:{frames % RATE:02d}"
        passed += last - first - DISSOLVE
    raise KeyError(film)


def main():
    """Goes through the languages, films what is not there yet, and cuts each language's preview."""
    ask = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    for name in ("app", "kit", "takes", "out"):
        ask.add_argument(f"--{name}", type=lambda path: pathlib.Path(path).expanduser().resolve(), required=True)
    ask.add_argument("--lang", action="append")
    ask.add_argument("--simulator", metavar="NAME", help="film on a simulator of this name, so that two runs can share the languages")
    ask.add_argument("--busy", action="store_true", help="wait for no calm Mac, and keep the first take that is whole at the film's own rate")
    ask.add_argument("again", nargs="*", metavar="SCENE", help="scenes to film anew")
    told = ask.parse_args()
    sys.path.insert(0, str(told.kit))
    import speedup

    ends_in_order()
    plan = json.loads((STORE / "preview.json").read_text())
    scenes = [{"slow": plan["slow"], **scene} for scene in plan["scenes"]]
    sim, failed = Simulator("iphone", told.app, told.simulator), []
    told.out.mkdir(parents=True, exist_ok=True)
    day = day_clock(told.takes, "-sdk", "iphonesimulator")
    for lang in told.lang or LANGUAGES:
        takes, words, began = told.takes / lang, said(lang), time.time()
        due = [scene for scene in scenes if scene["film"] in told.again or not (takes / f"{scene['film']}.json").exists()]
        if due:
            sim.speak(LANGUAGES[lang])
            sim.install()
        for scene in due:
            take = takes / f"{scene['film']}.mov"

            def shot(slowed: dict) -> bool:
                if not told.busy:
                    calm()
                return filmed(sim, day, LANGUAGES[lang], slowed, words, take)

            fine = kept(speedup, scene, take, shot, RATE if told.busy else 2 * RATE)
            print(f"{lang}/{scene['film']}{'' if fine else '  FAILED'}", flush=True)
            failed += [] if fine else [f"{lang}/{scene['film']}"]
        if any(name.startswith(f"{lang}/") for name in failed):
            print(f"== {lang} not cut, {time.time() - began:.0f} s", flush=True)
            continue
        spec = {
            "out": str(told.out / f"{lang}.mp4"), "size": plan["size"], "chord": plan["chord"], "allow_stalls": told.busy,
            "segments": [
                {"clip": str(takes / f"{scene['film']}.mov"), "slow": slow, "t0": first, "dur": round(last - first, 3)}
                for scene in scenes for first, last, slow in [cut(scene, takes / f"{scene['film']}.mov")]]}
        (takes / "spec.json").write_text(json.dumps(spec, indent=1))
        (told.out / "poster.txt").write_text(poster(plan, scenes, takes) + "\n")
        made = subprocess.run([sys.executable, str(told.kit / "preview.py"), str(takes / "spec.json")], capture_output=True, text=True)
        print(made.stdout + made.stderr, end="", flush=True)
        failed += [f"{lang} cut"] if made.returncode else []
        print(f"== {lang} film in {time.time() - began:.0f} s", flush=True)
    simctl("shutdown", sim.id)
    sys.exit(f"failed: {' '.join(failed)}" if failed else 0)


if __name__ == "__main__":
    main()
