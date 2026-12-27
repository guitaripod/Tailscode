"""Takes the picture the flight ends in, for a wide page or an upright one, and the devices alone in their true colours.

  LAKE=FOLDER blender -b FOLDER/world.blend -P still.py -- wide|tall OUTDIR WIDTH SAMPLES

The page's are 2880 wide and 2112 upright, with 256 samples.
"""
import json
import math
import os
import sys

import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cabin
import flight
import light

GLASS = (119 / 5357, 118 / 4115, 5239 / 5357, 2998 / 4115)
VIEWS = {
    "wide": {"aspect": 1.6, "across": 1.494, "far": 1.956, "at": (1.17, 1.54), "rise": 0.4992},
    "tall": {"aspect": 0.75, "across": 1.235, "far": 3.0, "at": (1.17, 2.06), "rise": 0.19},
}


def corners(view):
    """Where the display's glass lies in the picture: left, top, right and foot as parts of its width and height."""
    display = json.load(open(f"{HERE}/desk.json"))["wide"][0]
    wide = display["wide"]
    tall = wide * 4115 / 5357
    high = view["across"] / view["aspect"]
    top = cabin.FLOOR + 0.74 + 0.002 + tall
    left = 0.5 + (display["x"] - view["at"][0] - wide / 2) / view["across"]
    head = view["rise"] - (top - view["at"][1]) / high
    return [left + GLASS[0] * wide / view["across"], head + GLASS[1] * tall / high, left + GLASS[2] * wide / view["across"], head + GLASS[3] * tall / high]


def camera(scene, view, width):
    """Stands the eye `far` from the display, looking straight at the wall, with the horizon where the view wants it."""
    half = math.degrees(math.atan(view["across"] / 2 / view["far"]))
    eye = light.eye(scene, "window", 13.5 - half, 13.5 + half, -10, 10, width)
    eye.location = light.inside(view["at"][0], cabin.ROOM - 0.3 - view["far"], view["at"][1])
    scene.render.resolution_y = round(width / view["aspect"])
    eye.data.shift_y = (view["rise"] - 0.5) / view["aspect"]


def main():
    kind, out, width, samples = sys.argv[sys.argv.index("--") + 1:]
    view = VIEWS[kind]
    os.makedirs(out, exist_ok=True)
    print("GLASS", kind, [round(c, 5) for c in corners(view)], flush=True)
    scene = flight.room(int(samples), kind)
    for holder, field, whole, far, near in flight.burning(): setattr(holder, field, whole * near)
    camera(scene, view, int(width))
    scene.render.image_settings.file_format, scene.render.image_settings.color_mode = "PNG", "RGB"
    scene.render.filepath = os.path.abspath(f"{out}/{kind}.png")
    bpy.ops.render.render(write_still=True)

    for o in bpy.data.objects: o.hide_render = not o.name.startswith("screen ") or o.type != "MESH"
    scene.render.film_transparent, scene.cycles.samples, scene.cycles.use_denoising = True, 64, False
    scene.view_settings.view_transform, scene.view_settings.look = "Standard", "None"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.filepath = os.path.abspath(f"{out}/{kind}-devices.png")
    bpy.ops.render.render(write_still=True)
    bpy.data.objects["screen display"].hide_render = True
    scene.render.filepath = os.path.abspath(f"{out}/{kind}-front.png")
    bpy.ops.render.render(write_still=True)


main()
