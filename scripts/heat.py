#!/usr/bin/env python3
"""Weighs what the app costs a real iPhone or iPad, by the device's own power meter.

    scripts/heat.py <udid> [--label NAME] [--settle 16] [--window 28] [--rounds 1] [--bundle ID] [--shots DIR] SCENE...

A scene is `name=KEY:VALUE,KEY:VALUE;--argument;--argument`, the environment and the arguments a debug build is launched
with; `rest` is a still screen of Settings instead, and `name@BUNDLE=…` is another copy of the app, so that two builds
installed side by side are weighed in turns. `HeatBench` keeps the screen lit and leaves parts out, so

    scripts/heat.py $UDID 'home=TAILSCODE_HEAT:nothing;--demo' 'home-nofaces=TAILSCODE_HEAT:faces;--demo'

says what the faces cost. One line of JSON comes out per scene and round, and a table of the median round at the end:

    mW          what the whole device drew, from the battery gauge's running sum
    temp        how warm the battery was at the end, in degrees Celsius
    gpu, fps    how busy the graphics chip was, in percent, and how often the screen was put together anew each second
    app         how much of one core the app took, in percent, and `backboardd`, which puts the screen together
    others      every other process, which has to be low and alike before two readings of mW may be compared

Scenes are taken in turns, round after round, so a device that warms up does not favour whichever came first. It needs
`pymobiledevice3` (named by PYMOBILEDEVICE3 where it is not on the path) and the phone unlocked; `--native` reaches one on
Wi-Fi that usbmux does not list, through the tunnel Xcode keeps. Let nothing else use the device meanwhile.
"""

import argparse
import json
import os
import statistics
import subprocess
import sys
import tempfile
import time

TOOL = os.environ.get("PYMOBILEDEVICE3", "pymobiledevice3")
QUIET = dict(os.environ, PYTHONWARNINGS="ignore")


class Device:
    def __init__(self, udid, bundle, native):
        self.udid, self.bundle = udid, bundle
        self.way = (["--native"] if native else []) + ["--udid", udid]

    def ask(self, *words):
        for _ in range(3):
            out = subprocess.run([TOOL, *words, *self.way], capture_output=True, text=True, env=QUIET, timeout=90).stdout
            start = min((at for at in (out.find("{"), out.find("[\n")) if at >= 0), default=-1)
            if start >= 0:
                return json.JSONDecoder().raw_decode(out[start:])[0]
            time.sleep(2)
        sys.exit(f"{self.udid} does not answer: {' '.join(words)}")

    def battery(self):
        gauge = self.ask("diagnostics", "battery", "single")
        power = gauge["PowerTelemetryData"]
        return power["AccumulatedSystemLoad"], power["SystemLoadAccumulatorCount"], gauge["Temperature"] / 100

    def processes(self):
        return {one["pid"]: one for one in self.ask("developer", "dvt", "sysmon", "process", "single")}

    def launch(self, bundle, env=None, arguments=()):
        with tempfile.NamedTemporaryFile(suffix=".json") as told:
            words = ["xcrun", "devicectl", "device", "process", "launch", "--device", self.udid, "--terminate-existing", "--json-output", told.name]
            if env:
                words += ["-e", json.dumps(env)]
            out = subprocess.run([*words, bundle, *arguments], capture_output=True, text=True, timeout=90)
            if out.returncode:
                sys.exit(f"{bundle} did not launch: {out.stderr[-400:]}")
            return json.load(open(told.name))["result"]["process"]["processIdentifier"]

    def stop(self, bundle):
        subprocess.run([TOOL, "developer", "dvt", "pkill", "--bundle", bundle, *self.way], capture_output=True, env=QUIET, timeout=60)

    def picture(self, path):
        subprocess.run(["xcrun", "devicectl", "device", "capture", "screenshot", "--device", self.udid, "--destination", path], capture_output=True, timeout=60)

    def frames(self, seconds):
        meter = subprocess.Popen([TOOL, "developer", "dvt", "graphics", *self.way], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, env=QUIET)
        time.sleep(seconds)
        meter.terminate()
        lines = [json.loads(line) for line in meter.communicate()[0].splitlines() if line.startswith("{")][1:]
        mean = lambda key: round(statistics.mean(line[key] for line in lines), 1) if lines else None
        return mean("Device Utilization %"), mean("CoreAnimationFramesPerSecond")


def shares(before, after, app):
    """Each process's share of one core between two looks, in percent, the app's under `APP`."""
    found = {}
    for pid, now in after.items():
        was = before.get(pid)
        if not was or was["name"] != now["name"] or now["procAge"] <= was["procAge"]:
            continue
        spent = sum(now[key] - was[key] for key in ("cpuTotalUser", "cpuTotalSystem"))
        name = "APP" if pid == app else now["name"]
        found[name] = found.get(name, 0) + 100 * spent / (now["procAge"] - was["procAge"])
    return found


def weigh(device, seconds, app):
    (load, count, _), before = device.battery(), device.processes()
    gpu, fps = device.frames(seconds)
    after, (loaded, counted, warm) = device.processes(), device.battery()
    if app and app not in after:
        sys.exit("the app ended while it was weighed")
    cpu = shares(before, after, app)
    own, screen = cpu.pop("APP", 0), cpu.pop("backboardd", 0)
    others = sorted(cpu.items(), key=lambda one: -one[1])
    return {
        "mW": round((loaded - load) / (counted - count)) if counted > count else None, "temp": warm, "gpu": gpu, "fps": fps, "app": round(own, 1),
        "backboardd": round(screen, 1), "others": round(sum(cpu.values()), 1), "busiest": [[name, round(share, 1)] for name, share in others[:4]],
    }


def scene(words):
    name, _, rest = words.partition("=")
    name, _, bundle = name.partition("@")
    env, *arguments = rest.split(";")
    return name, bundle, dict(pair.split(":", 1) for pair in env.split(",") if pair), [word for word in arguments if word]


def table(readings):
    columns = ["mW", "temp", "gpu", "fps", "app", "backboardd", "others"]
    print(f"{'scene':18}" + "".join(f"{column:>12}" for column in columns))
    for name in dict.fromkeys(one["scene"] for one in readings):
        own = [one for one in readings if one["scene"] == name]
        middle = [statistics.median(one[column] for one in own if one[column] is not None) if any(one[column] is not None for one in own) else "-" for column in columns]
        print(f"{name:18}" + "".join(f"{value:>12}" for value in middle))


def main():
    ask = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ask.add_argument("udid")
    ask.add_argument("scenes", nargs="+")
    ask.add_argument("--label", default="")
    ask.add_argument("--settle", type=float, default=16)
    ask.add_argument("--window", type=float, default=28)
    ask.add_argument("--rounds", type=int, default=1)
    ask.add_argument("--bundle", default="com.guitaripod.tailscode")
    ask.add_argument("--shots")
    ask.add_argument("--native", action="store_true")
    told = ask.parse_args()
    device, readings, last = Device(told.udid, told.bundle, told.native), [], None
    for turn in range(told.rounds):
        for name, bundle, env, arguments in map(scene, told.scenes):
            app, bundle = None, bundle or device.bundle
            if last and last != bundle:
                device.stop(last)
            if name == "rest":
                device.launch("com.apple.Preferences")
            else:
                app, last = device.launch(bundle, env, arguments), bundle
            time.sleep(told.settle)
            readings.append({"label": told.label, "scene": name, "round": turn + 1, **weigh(device, told.window, app)})
            print(json.dumps(readings[-1]), flush=True)
            if told.shots and app:
                device.picture(os.path.join(told.shots, f"{told.label}-{name}-{turn + 1}.png"))
    if last:
        device.stop(last)
    table(readings)


if __name__ == "__main__":
    main()
