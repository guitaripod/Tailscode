"""Takes the page's own pictures of one hour: the land as one long strip with nothing where the sky and the water are, the
same strip with every lamp on, and the sky alone.

  LAKE=FOLDER blender -b FOLDER/world.blend -P plates.py -- OUTDIR WIDTH SAMPLES HOUR…

The page's are 5120 wide with 96 samples; `pack.py` beside the page's stage makes the files it is served from.
"""
import json
import math
import os
import sys

import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cabin
import light

LEFT, RIGHT, LOW, HIGH, SKY = -25.0, 45.0, -1.4, 15.0, 44.0
LAMPLIT = ("night", "dawn", "sunrise", "sunset", "dusk", "rain")


def prepare(hour, samples, neighbours):
    scene = bpy.context.scene
    light.cycles(scene, samples, 0.012)
    cabin.glow(json.load(open(f"{HERE}/desk.json"))["wide"])
    light.world(scene, hour)
    light.lamps(hour, neighbours)
    light.aired(hour)
    light.water(hour)
    scene.view_settings.view_transform, scene.view_settings.look = "AgX", "AgX - Medium High Contrast"
    scene.render.image_settings.file_format, scene.render.image_settings.color_mode = "PNG", "RGBA"
    return scene


def take(scene, path):
    scene.render.filepath = os.path.abspath(path)
    bpy.ops.render.render(write_still=True)
    print("PLATE", path, flush=True)


def main():
    out, width, samples, *names = sys.argv[sys.argv.index("--") + 1:]
    width, samples = int(width), int(samples)
    os.makedirs(out, exist_ok=True)
    whole = bpy.data.filepath
    for name in names:
        name, _, only = name.partition(":")
        hour = light.Hour(name)
        for part in [p for p in ("land", "lit", "sky") if (not only or p == only) and (p != "lit" or name in LAMPLIT)]:
            bpy.ops.wm.open_mainfile(filepath=whole)
            if part == "sky":
                for o in list(bpy.data.objects): bpy.data.objects.remove(o)
                scene = bpy.context.scene
                light.cycles(scene, 16, 0.05)
                light.world(scene, hour)
                scene.view_settings.view_transform, scene.view_settings.look = "AgX", "AgX - Medium High Contrast"
                scene.render.image_settings.file_format, scene.render.image_settings.color_mode, scene.render.image_settings.color_depth = "PNG", "RGB", "16"
                light.eye(scene, "ring", LEFT, RIGHT, -2.0, SKY, 1680)
            else:
                scene = prepare(hour, samples, part == "lit")
                bpy.data.objects["water"].is_holdout = True
                scene.render.film_transparent = True
                light.eye(scene, "ring", LEFT, RIGHT, LOW, HIGH, width)
            take(scene, f"{out}/{name}-{part}.png")


main()
