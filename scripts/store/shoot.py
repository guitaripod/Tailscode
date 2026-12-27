#!/usr/bin/env python3
"""Photographs the app's screens for the store's panels, one language after another, on simulators of its own.

    scripts/store/shoot.py --app Tailscode.app --out DIR [--lang en-US]… [DEVICE[/NAME]…]

Runs on the Mac. `marketing/store/scenes.json` says which screens each device shows, in which theme, at what time and how
large the text is. Every scene is one of `FilmScenes`, a debug build's scripted screens: the app is launched, says when
the scene is set, plays it to the moment that is wanted and stops there, so no picture depends on how busy the Mac is.
What the chats say comes from `marketing/store/talk/LANG.json`. Pictures go to OUT/LANG/DEVICE/NAME.png.

The iPad lies on its side by laying the window out that way and turning the picture. The iPhone Duo is folded with
`duoctl`. The Lock Screen's cards are real Live Activities and need `axe`; they are photographed on black, and
`lockstill.py` puts the wallpaper under them. The Mac's own screens are `shoot-mac.py`'s.
"""

import argparse
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time

from clocks import zone_at
from languages import LANGUAGES, Language

ROOT = pathlib.Path(__file__).resolve().parents[2]
STORE = ROOT / "marketing/store"
BUNDLE = "com.guitaripod.tailscode"
DEVICES = pathlib.Path.home() / "Library/Developer/CoreSimulator/Devices"
KINDS = {
    "iphone": ("TailscodeShots", "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max", "iOS 26"),
    "ipad": ("TailscodeShotsPad", "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB", "iOS 26"),
    "duo": ("TailscodeShotsDuo", "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo", "iOS 27.3"),
}
POSES = {
    "outer-portrait": ("close", "portrait", (1398, 2034)),
    "outer-landscape": ("close", "landscape-flipped", (2034, 1398)),
    "inner-portrait": ("open", "portrait", (2007, 2853)),
    "laptop": ("half", "portrait", (2007, 2853)),
    "inner-landscape": ("open", "landscape", (2853, 2007)),
}


def run(*command, env: dict | None = None, check: bool = False, timeout: float = 180) -> str:
    """A command's words, or nothing when it fails and may."""
    told = subprocess.run([str(c) for c in command], capture_output=True, text=True, env={**os.environ, **(env or {})}, timeout=timeout)
    if check and told.returncode:
        sys.exit(f"{' '.join(map(str, command))}\n{told.stderr[-800:]}")
    return told.stdout


def simctl(*command, **more) -> str:
    """One `simctl` command."""
    return run("xcrun", "simctl", *command, **more)


class Simulator:
    """One simulator of this script's own, set up to be photographed."""

    def __init__(self, kind: str, app: pathlib.Path, name: str | None = None):
        self.kind, self.app = kind, app
        own, self.model, self.system = KINDS[kind]
        self.id = self.find(name or own) or self.make(name or own)
        self.fresh = False

    @staticmethod
    def find(name: str) -> str | None:
        """The simulator of this name."""
        for devices in json.loads(simctl("list", "devices", "-j"))["devices"].values():
            for device in devices:
                if device["name"] == name and device.get("isAvailable"):
                    return device["udid"]
        return None

    def make(self, name: str) -> str:
        """A new simulator of this name, on the newest system it is meant for."""
        known = [r for r in json.loads(simctl("list", "runtimes", "-j"))["runtimes"] if r["name"].startswith(self.system) and r["isAvailable"]]
        return simctl("create", name, self.model, known[-1]["identifier"], check=True).strip()

    def speak(self, tongue: Language):
        """Boots in this language, starting over when it spoke another or an iPad's apps wore the handle of a window."""
        simctl("boot", self.id)
        simctl("bootstatus", self.id, timeout=600)
        simctl("spawn", self.id, "defaults", "write", "com.apple.keyboard.preferences", "DidShowContinuousPathIntroduction", "-bool", "true")
        windowed = self.kind == "ipad" and simctl("spawn", self.id, "defaults", "read", "com.apple.springboard", "SBChamoisWindowingEnabled").strip() != "0"
        if windowed:
            for key in ("SBChamoisWindowingEnabled", "SBMedusaMultitaskingEnabled"):
                simctl("spawn", self.id, "defaults", "write", "com.apple.springboard", key, "-bool", "false")
        if windowed or simctl("spawn", self.id, "defaults", "read", "-g", "AppleLocale").strip() != tongue.system:
            simctl("spawn", self.id, "defaults", "write", "-g", "AppleLanguages", "-array", tongue.language)
            simctl("spawn", self.id, "defaults", "write", "-g", "AppleLocale", "-string", tongue.system)
            simctl("shutdown", self.id)
            simctl("boot", self.id)
            simctl("bootstatus", self.id, timeout=600)

    def install(self):
        """The app as if it had never been here."""
        simctl("terminate", self.id, BUNDLE)
        simctl("uninstall", self.id, BUNDLE)
        simctl("install", self.id, self.app, check=True)

    def dress(self, clock: str | None, size: str, look: str):
        """The status bar, the size of the text and the face of everything that is not the app. Told no time, the status
        bar and the Lock Screen show the real one."""
        simctl("ui", self.id, "appearance", look)
        simctl("ui", self.id, "content_size", size)
        simctl("status_bar", self.id, "clear")
        simctl("status_bar", self.id, "override", *(["--time", clock] if clock else []), "--operatorName", "", "--batteryState", "charged",
               "--batteryLevel", "100", "--cellularBars", "4", "--wifiBars", "3", "--dataNetwork", "wifi")

    def launch(self, tongue: Language, scene: dict, cues: pathlib.Path, said: dict):
        """Starts the app on a scene, which stops at the moment to be photographed unless it is slowed to be filmed."""
        told = {
            "TAILSCODE_THEME": scene["theme"], "TAILSCODE_APPEARANCE": scene["look"], "TAILSCODE_CUE_DIR": str(cues), "TZ": zone_at(scene["clock"]),
            "TAILSCODE_HIDE_DEMO_BADGE": "1", "TAILSCODE_WEAR_PACK": "local", **said, **scene.get("env", {}),
        }
        if "film" in scene:
            told["TAILSCODE_FILM"] = scene["film"]
        if "slow" not in scene:
            told["TAILSCODE_FILM_STILL"] = scene.get("still", "end")
        if self.kind == "ipad" and scene.get("turn") != "portrait":
            told["TAILSCODE_WINDOW"] = "1376x1032"
        simctl("terminate", self.id, BUNDLE)
        simctl("launch", self.id, BUNDLE, *(["--demo"] if "film" in scene else []), "-AppleLanguages", f"({tongue.language})", "-AppleLocale", tongue.region,
               "-tailscode.theme.welcomed", "YES", "-tailscode.agentNews.seen", '("demo-claude·goose")', "-tailscode.neural.listStart", "everything",
               env={f"SIMCTL_CHILD_{k}": v for k, v in told.items()}, check=True)

    def photograph(self, scene: dict, out: pathlib.Path):
        """What the screen shows now."""
        out.parent.mkdir(parents=True, exist_ok=True)
        if self.kind == "duo":
            run("duoctl", "-d", self.id, "screenshot", out, check=True)
        else:
            simctl("io", self.id, "screenshot", "--type=png", "--mask=ignored", out, check=True)
        if self.kind == "ipad" and scene.get("turn") != "portrait":
            run("sips", "-r", "270", out, check=True)

    def pose(self, name: str):
        """Folds and turns an iPhone Duo, and says so when it will not."""
        fold, turn, _ = POSES[name]
        run("duoctl", "-d", self.id, fold)
        time.sleep(2)
        for way in (turn, {"landscape": "landscape-flipped", "landscape-flipped": "landscape"}.get(turn, turn)):
            run("duoctl", "-d", self.id, "rotate", way)
            time.sleep(1.5)
            state = json.loads(run("duoctl", "-d", self.id, "state") or "{}")
            if ("landscape" in str(state.get("orientation"))) == ("landscape" in name):
                return
        print(f"  the Duo would not turn to {name}: {state}", file=sys.stderr)


def waited(path: pathlib.Path, seconds: float) -> bool:
    """Whether a file came to be in time."""
    until = time.time() + seconds
    while time.time() < until:
        if path.exists():
            return True
        time.sleep(0.1)
    return False


def brightest(picture: pathlib.Path, box: tuple[int, int, int, int]) -> int:
    """The brightest value there is in one part of a picture."""
    with tempfile.NamedTemporaryFile(suffix=".bmp") as raw:
        run("sips", "-s", "format", "bmp", picture, "--out", raw.name, check=True)
        told = pathlib.Path(raw.name).read_bytes()
    start, wide, high, deep = (int.from_bytes(told[at:at + size], "little", signed=at == 22) for at, size in ((10, 4), (18, 4), (22, 4), (28, 2)))
    left, top, right, bottom = box
    pixel, row = deep // 8, (wide * deep // 8 + 3) // 4 * 4
    lines = (line if high < 0 else high - 1 - line for line in range(top, bottom))
    return max(told[start + line * row + x * pixel + part] for line in lines for x in range(left, right) for part in range(3))


def said(lang: str) -> dict:
    """What the filmed chats say in a language, the question that is dictated in it, and the picture one of them sends."""
    book, picture = STORE / f"talk/{lang}.json", STORE / f"props/dialog/{lang}.jpg"
    asked = "Why are my two displays mirrored now?"
    words = json.loads(book.read_text()) if book.exists() else {}
    return {
        "TAILSCODE_DICTATION_SCRIPT": words.get(asked, asked), "TAILSCODE_FILM_PICTURE": str(picture),
        **({"TAILSCODE_FILM_WORDS": str(book)} if words else {}),
    }


def take(sim: Simulator, tongue: Language, scene: dict, told: dict, out: pathlib.Path) -> bool:
    """One scene, played to its moment and photographed."""
    with tempfile.TemporaryDirectory(prefix="film-cues.") as folder:
        cues = pathlib.Path(folder)
        sim.dress(scene["clock"], scene.get("size", "large"), scene["look"])
        sim.launch(tongue, scene, cues, told)
        if "pose" in scene:
            sim.pose(scene["pose"])
        if "film" not in scene:
            time.sleep(scene.get("wait", 10))
        else:
            if not waited(cues / "set", 90):
                return False
            time.sleep(0.6)
            (cues / "roll").touch()
            if not waited(cues / "cut", 90):
                return False
            time.sleep(scene.get("wait", 0.9))
        sim.photograph(scene, out)
        simctl("terminate", sim.id, BUNDLE)
    return True


class LockScreen:
    """The Lock Screen of the iPhone simulator, with the app's own cards on it."""

    HINT = (1030, 160, 1110, 215)
    BATTERY = (1100, 70, 1200, 125)

    def __init__(self, sim: Simulator, tongue: Language):
        self.sim, self.tongue = sim, tongue

    def axe(self, *command) -> str:
        """One `axe` command on this simulator."""
        return run("axe", *command, "--udid", self.sim.id)

    def seen(self) -> str:
        """What is on the screen, as the accessibility tree has it."""
        return self.axe("describe-ui")

    def shown(self, name: str, tries: int = 20) -> bool:
        """Waits for something of this name to be on the screen."""
        for _ in range(tries):
            if name in self.seen():
                return True
            time.sleep(0.3)
        return False

    def is_locked(self) -> bool:
        """Whether the screen is locked."""
        return simctl("spawn", self.sim.id, "notifyutil", "-g", "com.apple.springboard.lockstate").split()[-1:] == ["1"]

    def unlock(self):
        """Back to the Home Screen."""
        for _ in range(4):
            if not self.is_locked():
                return
            self.axe("button", "home")
            time.sleep(2)

    def lock(self) -> bool:
        """Locks the screen."""
        for _ in range(4):
            self.axe("button", "lock")
            time.sleep(3)
            if self.is_locked():
                return True
        return False

    def bare(self, zone: str):
        """Starts what draws cards, puts away what draws the wallpaper with all it drew, and starts the Lock Screen
        afresh in this time zone. Told the time as the status bar is, it shows it on the first of January, and in Korean
        and Chinese not at all: only of a real clock does it know the day."""
        simctl("terminate", self.sim.id, BUNDLE)
        run("simslim", "enable", self.sim.id, "com.apple.liveactivitiesd", "com.apple.chronod")
        run("simslim", "disable", self.sim.id, "com.apple.PosterBoard")
        shutil.rmtree(DEVICES / self.sim.id / "data/Library/Application Support/PRBPosterExtensionDataStore", ignore_errors=True)
        simctl("spawn", self.sim.id, "launchctl", "setenv", "TZ", zone)
        simctl("spawn", self.sim.id, "launchctl", "stop", "com.apple.SpringBoard")
        time.sleep(12)

    def allow(self):
        """Answers iOS's question whether the app may show cards."""
        for label in (self.tongue.allow, "Allow"):
            for _ in range(3):
                if f'"{label}"' not in self.seen():
                    break
                self.axe("tap", "--element-type", "Button", "--label", label, "--wait-timeout", "3")
                time.sleep(1.5)

    def clear(self):
        """Ends whatever cards an earlier scene left."""
        simctl("launch", self.sim.id, BUNDLE, "--demo", "-tailscode.theme.welcomed", "YES", env={"SIMCTL_CHILD_TAILSCODE_LOCKSCREEN": "end"})
        time.sleep(4.5)
        simctl("terminate", self.sim.id, BUNDLE)

    def night(self, scene: dict, told: dict, out: pathlib.Path) -> bool:
        """Three turns that end one after another, photographed when the last one has, and the same screen before."""
        due = (int(time.time() + 75) // 60 + 1) * 60
        with tempfile.TemporaryDirectory(prefix="film-cues.") as folder:
            cues = pathlib.Path(folder)
            self.sim.dress(None, "large", "dark")
            self.bare(zone_at(scene["clock"], due))
            self.unlock()
            self.clear()
            self.sim.launch(self.tongue, scene, cues, told)
            if not waited(cues / "set", 90) or not self.lock() or not self.shown("activity-content-view"):
                return False
            self.axe("button", "home")
            time.sleep(1)
            self.allow()
            self.calm(scene, out.with_name("lock-raw.png"))
            (cues / "roll").touch()
            for name in ("1", "late", "2", "dawn", "3"):
                time.sleep(1.2)
                (cues / name).touch()
            time.sleep(max(4, due + 1 - time.time()))
            if not self.lit(scene, out):
                self.axe("button", "home")
                time.sleep(2)
            calm = self.calm(scene, out)
            (cues / "end").touch()
            self.unlock()
        return calm and time.time() < due + 60

    def calm(self, scene: dict, out: pathlib.Path) -> bool:
        """Photographs the screen while iOS's hint that Control Center is up there, which comes and goes, is gone."""
        for _ in range(16):
            self.sim.photograph(scene, out)
            if brightest(out, self.HINT) < 60:
                return True
            time.sleep(0.4)
        return False

    def lit(self, scene: dict, out: pathlib.Path) -> bool:
        """Whether the screen is awake: asleep it shows no battery. Told to wake a second time, it would open."""
        self.sim.photograph(scene, out)
        return brightest(out, self.BATTERY) > 120

    def ask(self, scene: dict, told: dict, out: pathlib.Path) -> bool:
        """The notice that asks, pulled open over the Home Screen."""
        with tempfile.TemporaryDirectory(prefix="film-cues.") as folder:
            cues = pathlib.Path(folder)
            self.bare(zone_at(scene["clock"]))
            self.unlock()
            self.sim.dress("23:32", "large", "dark")
            self.sim.launch(self.tongue, scene, cues, told)
            for _ in range(20):
                if waited(cues / "set", 3):
                    break
                self.allow()
            else:
                return False
            (cues / "roll").touch()
            self.axe("button", "home")
            time.sleep(1.5)
            (cues / "ask").touch()
            if not self.shown("ShortLook.Platter"):
                return False
            self.axe("swipe", "--start-x", "220", "--start-y", "224", "--end-x", "220", "--end-y", "520", "--duration", "0.5", "--delta", "8")
            if not self.shown("notification-expanded-view", 6):
                return False
            time.sleep(1)
            self.sim.photograph(scene, out)
            for name in ("go", "done"):
                (cues / name).touch()
            self.axe("button", "home")
        return True


def main():
    """Goes through the languages, and through the devices in each."""
    ask = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ask.add_argument("--app", type=pathlib.Path, required=True)
    ask.add_argument("--out", type=pathlib.Path, required=True)
    ask.add_argument("--lang", action="append")
    ask.add_argument("--missing", action="store_true", help="only what is not there yet")
    ask.add_argument("names", nargs="*")
    told = ask.parse_args()
    scenes = json.loads((STORE / "scenes.json").read_text())
    failed = []
    for kind, table in scenes.items():
        if kind not in KINDS:
            continue
        wanted = [s for s in table if not told.names or any(n in (kind, f"{kind}/{s['name']}") for n in told.names)]
        if not wanted:
            continue
        sim = Simulator(kind, told.app)
        for lang in told.lang or LANGUAGES:
            tongue = LANGUAGES[lang]
            words = said(lang)
            due = [s for s in wanted if not (told.missing and (told.out / lang / kind / f"{s['name']}.png").exists())]
            if not due:
                continue
            began = time.time()
            sim.speak(tongue)
            sim.install()
            for scene in sorted(due, key=lambda s: "film" in s):
                out = told.out / lang / kind / f"{scene['name']}.png"
                for attempt in range(3):
                    if scene.get("film") in ("night", "ask"):
                        done = getattr(LockScreen(sim, tongue), scene["film"])(scene, words, out)
                    else:
                        done = take(sim, tongue, scene, words, out)
                    if done:
                        break
                    sim.install()
                else:
                    failed.append(f"{lang}/{kind}/{scene['name']}")
                print(f"{lang}/{kind}/{scene['name']}{'' if done else '  FAILED'}", flush=True)
            print(f"== {lang} {kind} in {time.time() - began:.0f} s", flush=True)
        simctl("shutdown", sim.id)
    sys.exit(f"failed: {' '.join(failed)}" if failed else 0)


if __name__ == "__main__":
    main()
