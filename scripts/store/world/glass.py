"""Writes where the display's glass lies in every picture of the flight, as parts of the picture: left, top, right and foot.

  LAKE=FOLDER blender -b FOLDER/world.blend -P glass.py -- OUT.json FRAMES
"""
import json
import math
import os
import sys

import bpy
from bpy_extras.object_utils import world_to_camera_view

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cabin
import flight
import light

GLASS = (119 / 5357, 118 / 4115, 5239 / 5357, 2998 / 4115)


def main():
    out, frames = sys.argv[sys.argv.index("--") + 1:]
    frames = int(frames)
    scene = bpy.context.scene
    display = json.load(open(f"{HERE}/desk.json"))["wide"][0]
    wide = display["wide"]
    tall = wide * 4115 / 5357
    top = cabin.FLOOR + 0.74 + 0.002 + tall
    left = display["x"] - wide / 2
    near = light.inside(left + GLASS[0] * wide, cabin.ROOM - 0.3, top - GLASS[1] * tall)
    far = light.inside(left + GLASS[2] * wide, cabin.ROOM - 0.3, top - GLASS[3] * tall)
    eye = light.eye(scene, "window", 13.5 - 20.9, 13.5 + 20.9, -10, 10, 1920)
    scene.render.resolution_y = round(1920 / flight.ASPECT)
    target = light.inside(1.17, cabin.ROOM - 0.3, flight.END[2])
    table = []
    for frame in range(frames):
        place, k = flight.way(frame / (frames - 1))
        aim = light.inside(*flight.WINDOW).lerp(target, min(1, k * 1.15) ** 2)
        flat = aim - place
        settled = min(max((k - 0.55) / 0.3, 0), 1)
        eye.location = place
        eye.rotation_euler = (math.pi / 2, 0, -math.atan2(flat.x, flat.y) * (1 - settled) - math.radians(13.5) * settled)
        eye.data.shift_y = (2 * (flight.RISE[0] + (flight.RISE[1] - flight.RISE[0]) * k) - 1) / 2 / flight.ASPECT
        bpy.context.view_layer.update()
        a, b = (world_to_camera_view(scene, eye, corner) for corner in (near, far))
        table.append([round(a.x, 5), round(1 - a.y, 5), round(b.x, 5), round(1 - b.y, 5)])
    json.dump(table, open(out, "w"))
    print("TABLE", table[0], table[96], table[140], table[-1])


main()
