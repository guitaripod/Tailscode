"""Flies over the lake at night, through the cabin's window and up to the desk, as the frames of a film.

  LAKE=FOLDER blender -b FOLDER/world.blend -P flight.py -- OUTDIR WIDTH SAMPLES FRAMES [FIRST:LAST:STEP]

The first frame looks where the page's live lake does when the film takes over from it, and the last one is the picture the
page keeps.
"""
import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cabin
import light
import slim

ASPECT = 1.6
HALF = math.tan(math.radians(41.8 / 2))
WINDOW = (1.15, 0.0, 1.98)
GLASS = (1.15, 0.05, 1.86)
END = (1.17, 2.344, 1.54)
RISE = (0.56, 0.4992)
SCREENS = (7.0, 1.0)
LAMPS = {"room lamp": (9.0, 0.8), "desk lamp": (9.0, 0.7), "halo": (3.0, 3.0)}
LAMP = (9.0, 2.6)
LOW, HIGH = 0.62, 0.17


def tidy():
    """Takes out of the cabin what the lake's edge left in it: boulders, grass through the floor and the trunks of trees that
    stand behind the house."""
    base = bpy.data.objects["cabin"]
    bpy.context.view_layer.update()
    out = base.matrix_world.to_3x3() @ Vector((0, 6.5, 0))
    for o in base.children_recursive:
        if o.name.startswith(("rock_", "grass_")): o.hide_render = True
        elif o.name.startswith(("fir_", "pine_")): o.matrix_world = Matrix.Translation(out) @ o.matrix_world
    blades = bpy.data.objects["grass on the bank"].data
    places = np.empty(len(blades.vertices) * 3, np.float32)
    blades.vertices.foreach_get("co", places)
    places = places.reshape(-1, 3)
    home = np.array(base.matrix_world.inverted())
    at = places @ home[:3, :3].T + home[:3, 3]
    places[(np.abs(at[:, 0]) < 3.6) & (at[:, 1] > -2.2) & (at[:, 1] < 8.4), 2] -= 60
    blades.vertices.foreach_set("co", places.ravel())
    blades.update()


def furnish():
    """Sets the room for a late evening: a soft light behind the display, and what stands beside it closer together."""
    shop = cabin.Shop.__new__(cabin.Shop)
    shop.base = bpy.data.objects["cabin"]
    shop.lamp("halo", (1.17, cabin.ROOM - 0.09, cabin.FLOOR + 0.74 + 0.27), 1.6, (1.0, 0.56, 0.26), 0.1)
    for name, x, y in (("potted_plant_04", 1.83, 0.16), ("Camera_01", 0.53, 0.26)):
        holder = next(o for o in shop.base.children if o.name.split(".")[0] == name and o.type == "EMPTY")
        holder.location.x, holder.location.y = x, cabin.ROOM - y


def night(world):
    """Darkens the sky to what the page's live one is and hangs stars in it, for the eye and the water's mirror alone."""
    tree = world.node_tree
    make, join = tree.nodes.new, tree.links.new
    shine = next(n for n in tree.nodes if n.type == "BACKGROUND")
    way = next(n for n in tree.nodes if n.type == "TEX_COORD").outputs["Generated"]

    def maths(how, *values):
        node = make("ShaderNodeMath")
        node.operation = how
        for socket, value in zip(node.inputs, values):
            if isinstance(value, (int, float)): socket.default_value = value
            else: join(value, socket)
        return node.outputs[0]

    split = make("ShaderNodeSeparateXYZ")
    join(way, split.inputs[0])
    up = maths("MULTIPLY", maths("ARCSINE", split.outputs["Z"]), 57.2958)
    ease = make("ShaderNodeMapRange")
    ease.interpolation_type = "SMOOTHSTEP"
    for socket, value in zip(ease.inputs[1:5], (2.0, 24.0, LOW, HIGH)): socket.default_value = value
    join(up, ease.inputs[0])
    path = make("ShaderNodeLightPath")
    seen = maths("MAXIMUM", path.outputs["Is Camera Ray"], path.outputs["Is Glossy Ray"])
    left = maths("ADD", 1.0, maths("MULTIPLY", seen, maths("SUBTRACT", ease.outputs[0], 1.0)))
    cells = make("ShaderNodeTexVoronoi")
    cells.inputs["Scale"].default_value = 210
    join(way, cells.inputs["Vector"])
    hue = make("ShaderNodeSeparateColor")
    join(cells.outputs["Color"], hue.inputs[0])
    size = maths("ADD", 0.024, maths("MULTIPLY", maths("POWER", hue.outputs[1], 3.0), 0.075))
    star = maths("MULTIPLY", maths("LESS_THAN", cells.outputs["Distance"], size), maths("POWER", hue.outputs[0], 7.0))
    high = make("ShaderNodeMapRange")
    for socket, value in zip(high.inputs[1:5], (2.0, 12.0, 0.0, 7.0)): socket.default_value = value
    join(up, high.inputs[0])
    star = maths("MULTIPLY", maths("MULTIPLY", star, high.outputs[0]), path.outputs["Is Camera Ray"])
    dark, sum_ = make("ShaderNodeVectorMath"), make("ShaderNodeVectorMath")
    dark.operation, sum_.operation = "SCALE", "ADD"
    join(shine.inputs[0].links[0].from_socket, dark.inputs[0]), join(left, dark.inputs["Scale"])
    tint = make("ShaderNodeCombineXYZ")
    for socket, much in zip(tint.inputs, (0.82, 0.9, 1.0)): join(maths("MULTIPLY", star, much), socket)
    join(dark.outputs[0], sum_.inputs[0]), join(tint.outputs[0], sum_.inputs[1]), join(sum_.outputs[0], shine.inputs[0])


def gone(part):
    """How much of the way is behind the eye, each second taking it as many times closer as the one before."""
    return 1 - (1 - part ** 1.7) ** 2.4


def way(part):
    """Where the eye is, `part` of the time gone, and how much of the way that is."""
    k = gone(part)
    start, glass, end = Vector((0, 0, light.EYE)), light.inside(*GLASS), light.inside(*END)
    screen = light.inside(1.17, cabin.ROOM - 0.3, END[2])
    long, short = (start - screen).length, (end - screen).length
    left = long * (short / long) ** k
    indoors = (glass - screen).length
    if left > indoors: return start.lerp(glass, (long - left) / (long - indoors)), k
    at = (indoors - left) / (indoors - short)
    return glass.lerp(end, at * at * (3 - 2 * at)), k


def room(samples, stood):
    """The night, the room and what stands on its desk, ready for a camera. The desk is `desk.json`'s `stood`: the devices
    side by side on a wide page, and one before another on an upright one."""
    scene = bpy.context.scene
    hour = light.Hour("night")
    slim.whole()
    light.cycles(scene, samples, 0.03)
    tidy()
    furnish()
    cabin.glow(json.load(open(f"{HERE}/desk.json"))[stood])
    light.world(scene, hour)
    night(scene.world)
    hour.look = {**hour.look, "lamps": 1.0, "screens": 1.0}
    light.lamps(hour, True)
    light.aired(hour)
    light.water(hour)
    scene.view_settings.view_transform, scene.view_settings.look = "AgX", "AgX - Medium High Contrast"
    return scene


def burning():
    """Everything that gives light: its holder, the field to turn, what that is now, and how strong it is far off and at the
    desk."""
    found = []
    for o in bpy.data.objects:
        screens = o.type == "MESH" or o.get("screenlight")
        if o.get("neighbour"): screens = False
        elif not o.get("lamp"): continue
        far, near = SCREENS if screens else LAMPS.get(o.name.split(".")[0], LAMP)
        if o.get("neighbour"): near = far
        if o.type == "LIGHT": found.append((o.data, "energy", o.data.energy, far, near))
        else:
            for m in o.data.materials:
                for node in m.node_tree.nodes:
                    if node.type == "EMISSION": found.append((node.inputs[1], "default_value", node.inputs[1].default_value, far, near))
    return found


def main():
    out, width, samples, frames, *some = sys.argv[sys.argv.index("--") + 1:]
    width, samples, frames = int(width), int(samples), int(frames)
    os.makedirs(out, exist_ok=True)
    scene = room(samples, "wide")
    scene.render.image_settings.file_format, scene.render.image_settings.quality = "JPEG", 96
    scene.render.use_persistent_data, scene.render.use_motion_blur, scene.render.motion_blur_shutter = True, True, 0.5
    scene.render.fps, scene.frame_start, scene.frame_end = 60, 0, frames - 1
    eye = light.eye(scene, "window", 13.5 - 20.9, 13.5 + 20.9, -10, 10, width)
    scene.render.resolution_y = round(width / ASPECT)
    lens, lit = eye.data, burning()
    target = light.inside(1.17, cabin.ROOM - 0.3, END[2])
    for frame in range(-1, frames + 1):
        part = min(max(frame / (frames - 1), 0), 1)
        place, k = way(part)
        aim = light.inside(*WINDOW).lerp(target, min(1, k * 1.15) ** 2)
        eye.location = place
        flat = aim - place
        settled = min(max((k - 0.55) / 0.3, 0), 1)
        turn = -math.atan2(flat.x, flat.y) * (1 - settled) + -math.radians(13.5) * settled
        eye.rotation_euler = (math.pi / 2, 0, turn)
        lens.shift_y = (2 * (RISE[0] + (RISE[1] - RISE[0]) * k) - 1) / 2 / ASPECT
        eye.keyframe_insert("location", frame=frame), eye.keyframe_insert("rotation_euler", frame=frame), lens.keyframe_insert("shift_y", frame=frame)
        for holder, field, whole, far, near in lit:
            setattr(holder, field, whole * far * (near / far) ** k)
            holder.keyframe_insert(field, frame=frame)
    first, last, step = map(int, some[0].split(":")) if some else (0, frames - 1, 1)
    for frame in range(first, last + 1, step):
        scene.frame_set(frame)
        scene.render.filepath = os.path.abspath(f"{out}/{frame:04d}.jpg")
        bpy.ops.render.render(write_still=True)
        print("FRAME", frame, tuple(round(c, 2) for c in eye.location), flush=True)


if __name__ == "__main__":
    main()
