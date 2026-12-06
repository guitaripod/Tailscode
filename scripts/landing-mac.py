#!/usr/bin/env python3
"""The Mac figures of midgarcorp.cc/tailscode: the store build in Outer Rim on a virtual 1512x982
display, night and day, through the store-panel script's own machinery.

    scripts/landing-mac.py <shots>/mac [mac-switcher mac-megatron mac-split mac-terminal]

Writes <name>.png and <name>-day.png at 3024x1964, the names scripts/landing-figures.py reads from
<shots>/mac. Build and stage the store app first with scripts/shots-mac-panels.py (any master does);
this reuses that staged copy from TAILSCODE_PANELS_SCRATCH. Preferences are written into the copy's
own container and cfprefsd is restarted before each launch, or it serves the last launch's values and
a day face comes back dark.
"""
import importlib.util
import os
import subprocess
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("panels", os.path.join(ROOT, "scripts/shots-mac-panels.py"))
panels = importlib.util.module_from_spec(spec)
spec.loader.exec_module(panels)

panels.POINTS = (1512, 982)
panels.PIXELS = (3024, 1964)
panels.OUT = sys.argv[1]
WINDOW = "10,40,1492,934"
SPLIT = next(m for m in panels.MASTERS if m["name"] == "02-split")
SCENES = {
    "mac-switcher": {"session": "demo-c1", "args": ["--open", "party"], "delay": 20, "open_delay": 5},
    "mac-megatron": {"session": "demo-c1", "args": [], "delay": 18},
    "mac-split": {"session": "demo-c1", "args": SPLIT["args"], "delay": SPLIT["delay"], "drive": SPLIT["drive"],
                  "strings": dict(SPLIT.get("strings", {}))},
    "mac-terminal": {"session": "demo-c3", "args": [], "delay": 22, "reals": {"tailscode.divider.terminal": 660}, "drive": (
        "7000:term=show;9000:term=type=git status;9300:term=enter;10500:term=type=swift test;10800:term=enter;"
        "13500:term=type=git log --oneline -3;13800:term=enter")},
}
panels.backdrop_for = lambda kind: Image.new("RGB", panels.PIXELS, (5, 6, 10))
panels.wallpaper = lambda: Image.new("RGB", panels.PIXELS, (5, 6, 10))
seed = panels.seed_defaults
face = {"value": "dark", "bools": {}}


def seeded(scale=1.0, reals=None, strings=None):
    """The panel script's preferences, then Outer Rim in the face being shot."""
    seed(scale, reals, strings)
    path = os.path.join(panels.CONTAINER, "Library/Preferences", panels.BUNDLE + ".plist")
    buddy = ["/usr/libexec/PlistBuddy", "-c"]
    subprocess.run(buddy + [f"Set :tailscode.appearance {face['value']}", path], check=True)
    subprocess.run(buddy + ["Add :tailscode.theme string outerrim", path], check=True)
    for key, value in face["bools"].items():
        subprocess.run(buddy + [f"Add :{key} bool {value}", path], check=True)
    subprocess.run(["/usr/bin/killall", "-u", os.environ["USER"], "cfprefsd"], check=False)


panels.seed_defaults = seeded
wanted = sys.argv[2:] or list(SCENES)
os.makedirs(os.path.join(panels.SCRATCH, "home"), exist_ok=True)
app = os.path.join(panels.STAGE, "Tailscode.app")
panels.write_wallpaper()
display = panels.VirtualDisplay()
for name in wanted:
    scene = SCENES[name]
    for appearance, suffix in (("dark", ""), ("light", "-day")):
        face["value"] = appearance
        face["bools"] = scene.get("bools", {})
        master = {"name": name + suffix, "window": WINDOW, "scale": 1.25, **{k: v for k, v in scene.items() if k != "bools"}}
        panels.shoot(app, master, "", display)
display.release()
