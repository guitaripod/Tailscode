"""One hour of the day over the lake: its sky, the air between the eye and everything, the lamps and the water."""
import json
import math
import os

import bpy
from mathutils import Vector

EYE = 1.7


class Hour:
    """What `hours.json` says about one of its hours, with `DEFAULTS` for what it leaves out."""

    def __init__(self, name):
        here = os.path.dirname(os.path.abspath(__file__))
        self.look, self.skies = json.load(open(os.path.join(here, "hours.json")))[name], os.path.join(os.path.abspath(os.environ["LAKE"]), "files")

    def __getattr__(self, name): return self.look.get(name, DEFAULTS.get(name))


DEFAULTS = {"stops": 0.0, "rich": 1.0, "tint": (1, 1, 1), "air": 30000.0, "fog": 0.0, "fog_tall": 4.0, "torn": 0.0, "airy": 1.0, "airtint": (1, 1, 1), "lamps": 0.0, "screens": 0.0,
            "chop": 0.05, "wave": 0.5, "deep": (0.004, 0.012, 0.016), "raw": 126.0, "pale": 0.62, "above": 2.2}


def inside(x, y, z):
    """Where in the world a place in the cabin's own metres is."""
    base = bpy.data.objects["cabin"]
    bpy.context.view_layer.update()
    return base.matrix_world @ Vector((x, y, z))


def number(node, socket, value): node.inputs[socket].default_value = value


def sky_nodes(tree, hour, way, soft=False):
    """The hour's photographed sky wherever `way` looks, turned so its sun stands where the hour has it; `soft` is the same
    sky as air spreads it, without a sun."""
    make, join = tree.nodes.new, tree.links.new
    env, turn, rich, tint = make("ShaderNodeTexEnvironment"), make("ShaderNodeMapping"), make("ShaderNodeHueSaturation"), make("ShaderNodeMix")
    env.image = bpy.data.images.load(os.path.join(hour.skies, hour.sky, f"{hour.sky}_{'soft' if soft else '8k'}.exr"), check_existing=True)
    env.interpolation, turn.vector_type = "Cubic", "TEXTURE"
    turn.inputs["Rotation"].default_value = (0, 0, math.radians(hour.raw - hour.sun))
    rich.inputs["Saturation"].default_value = hour.rich * (hour.pale if soft else 1.0)
    tint.data_type, tint.blend_type, tint.clamp_result = "RGBA", "MULTIPLY", False
    tint.inputs[0].default_value, tint.inputs[7].default_value = 1, (*(c * 2.0 ** hour.stops for c in hour.tint), 1)
    join(way, turn.inputs[0]), join(turn.outputs[0], env.inputs[0]), join(env.outputs[0], rich.inputs["Color"]), join(rich.outputs[0], tint.inputs[6])
    return tint.outputs[2]


def world(scene, hour):
    over = bpy.data.worlds.new("hour")
    scene.world, over.use_nodes = over, True
    tree = over.node_tree
    tree.nodes.clear()
    way, shine, out = tree.nodes.new("ShaderNodeTexCoord"), tree.nodes.new("ShaderNodeBackground"), tree.nodes.new("ShaderNodeOutputWorld")
    tree.links.new(sky_nodes(tree, hour, way.outputs["Generated"]), shine.inputs[0])
    tree.links.new(shine.outputs[0], out.inputs[0])
    over.cycles.sampling_method, over.cycles.sample_map_resolution = "MANUAL", 4096


def air(hour):
    """A node group that lays the hour's air over a thing by how far it is from the eye: a thin haze everywhere and a mist
    that lies on the lake. The light of the air is the sky's own just over the hills on that side."""
    tree = bpy.data.node_groups.new("air", "ShaderNodeTree")
    for name, kind in (("Surface", "NodeSocketShader"), ("Cover", "NodeSocketFloat")): tree.interface.new_socket(name, in_out="INPUT", socket_type=kind)
    tree.interface.new_socket("Surface", in_out="OUTPUT", socket_type="NodeSocketShader")
    make, join = tree.nodes.new, tree.links.new

    def maths(how, *values):
        node = make("ShaderNodeMath")
        node.operation = how
        for socket, value in zip(node.inputs, values):
            if isinstance(value, (int, float)): socket.default_value = value
            else: join(value, socket)
        return node.outputs[0]

    into, out = make("NodeGroupInput"), make("NodeGroupOutput")
    place, split, away = make("ShaderNodeNewGeometry").outputs["Position"], make("ShaderNodeSeparateXYZ"), make("ShaderNodeVectorMath")
    away.operation = "LENGTH"
    join(place, split.inputs[0]), join(place, away.inputs[0])
    far = away.outputs["Value"]
    thick = maths("DIVIDE", far, hour.air)
    if hour.fog:
        high = maths("DIVIDE", maths("MAXIMUM", split.outputs["Z"], 0.02), hour.fog_tall)
        share = maths("DIVIDE", maths("SUBTRACT", 1.0, maths("EXPONENT", maths("MULTIPLY", high, -1.0))), high)
        mist = maths("MULTIPLY", maths("DIVIDE", far, hour.fog), share)
        if hour.torn:
            cloud = make("ShaderNodeTexNoise")
            number(cloud, "Scale", 0.012), number(cloud, "Detail", 5)
            join(place, cloud.inputs["Vector"])
            mist = maths("MULTIPLY", mist, maths("ADD", 1.0 - hour.torn, maths("MULTIPLY", cloud.outputs[0], 2 * hour.torn)))
        thick = maths("ADD", thick, mist)
    share = maths("MULTIPLY", maths("SUBTRACT", 1.0, maths("EXPONENT", maths("MULTIPLY", thick, -1.0))), into.outputs["Cover"])
    level = make("ShaderNodeCombineXYZ")
    flat = maths("SQRT", maths("ADD", maths("MULTIPLY", split.outputs["X"], split.outputs["X"]), maths("MULTIPLY", split.outputs["Y"], split.outputs["Y"])))
    join(split.outputs["X"], level.inputs[0]), join(split.outputs["Y"], level.inputs[1]), join(maths("MULTIPLY", flat, math.tan(math.radians(hour.above))), level.inputs[2])
    way = make("ShaderNodeVectorMath")
    way.operation = "NORMALIZE"
    join(level.outputs[0], way.inputs[0])
    colour = sky_nodes(tree, hour, way.outputs[0], soft=True)
    tint = make("ShaderNodeMix")
    tint.data_type, tint.blend_type, tint.clamp_result = "RGBA", "MULTIPLY", False
    tint.inputs[0].default_value, tint.inputs[7].default_value = 1, (*(c * hour.airy for c in hour.airtint), 1)
    join(colour, tint.inputs[6])
    path, shine, mix = make("ShaderNodeLightPath"), make("ShaderNodeEmission"), make("ShaderNodeMixShader")
    seen = maths("MAXIMUM", path.outputs["Is Camera Ray"], maths("MAXIMUM", path.outputs["Is Glossy Ray"], path.outputs["Is Transmission Ray"]))
    join(tint.outputs[2], shine.inputs[0]), join(seen, shine.inputs[1])
    join(share, mix.inputs[0]), join(into.outputs["Surface"], mix.inputs[1]), join(shine.outputs[0], mix.inputs[2]), join(mix.outputs[0], out.inputs[0])
    return tree


def cover_of(tree, shader):
    """The socket of `tree` that says how much of `shader`'s surface is there and not cut away, or nothing if all of it is."""
    if shader.type == "BSDF_PRINCIPLED": return shader.inputs["Alpha"].links[0].from_socket if shader.inputs["Alpha"].links else None
    if shader.type == "MIX_SHADER":
        for slot, whole in ((1, True), (2, False)):
            if not shader.inputs[slot].links or shader.inputs[slot].links[0].from_node.type != "BSDF_TRANSPARENT": continue
            share = shader.inputs[0].links[0].from_socket if shader.inputs[0].links else None
            if share is None or whole: return share
            rest = tree.nodes.new("ShaderNodeMath")
            rest.operation, rest.inputs[0].default_value = "SUBTRACT", 1.0
            tree.links.new(share, rest.inputs[1])
            return rest.outputs[0]
        found = (cover_of(tree, shader.inputs[slot].links[0].from_node) for slot in (1, 2) if shader.inputs[slot].links)
        return next((one for one in found if one is not None), None)
    if shader.type == "GROUP" and shader.node_tree:
        inner = shader.node_tree
        end = next((n for n in inner.nodes if n.type == "GROUP_OUTPUT"), None)
        first = next((i for i in end.inputs if i.type == "SHADER" and i.links), None) if end else None
        found = cover_of(inner, first.links[0].from_node) if first else None
        if found is None: return None
        inner.interface.new_socket("Cover", in_out="OUTPUT", socket_type="NodeSocketFloat")
        inner.links.new(found, end.inputs["Cover"])
        return shader.outputs["Cover"]
    return None


def aired(hour):
    """Has every material of the place seen through the hour's air."""
    group = air(hour)
    for m in bpy.data.materials:
        if not m.node_tree or m.name.startswith(("water", "neighbour light")): continue
        tree = m.node_tree
        out = next((n for n in tree.nodes if n.type == "OUTPUT_MATERIAL" and n.is_active_output), None)
        if not out or not out.inputs["Surface"].links: continue
        source = out.inputs["Surface"].links[0].from_socket
        node = tree.nodes.new("ShaderNodeGroup")
        node.node_tree = group
        number(node, "Cover", 1.0)
        cover = cover_of(tree, source.node)
        if cover is not None: tree.links.new(cover, node.inputs["Cover"])
        tree.links.new(source, node.inputs["Surface"]), tree.links.new(node.outputs[0], out.inputs["Surface"])
        m.cycles.emission_sampling = "NONE"


def lamps(hour, neighbours=False):
    """How brightly the cabin's lamps and screens burn, and whether anybody else on the lake is in."""
    for o in bpy.data.objects:
        if o.get("neighbour"):
            if o.type == "LIGHT": o.data.energy *= hour.lamps * neighbours
            else: next(n for n in o.data.materials[0].node_tree.nodes if n.type == "EMISSION").inputs[1].default_value = 0.105 * hour.lamps * neighbours
        if not o.get("lamp"): continue
        if o.type == "LIGHT": o.data.energy *= hour.screens if o.get("screenlight") else hour.lamps
        for m in o.data.materials if o.type == "MESH" else []:
            m.cycles.emission_sampling = "FRONT"
            next(n for n in m.node_tree.nodes if n.type == "EMISSION").inputs[1].default_value *= hour.screens


def water(hour):
    m = bpy.data.materials.new("water")
    m.use_nodes = True
    tree, join, make = m.node_tree, m.node_tree.links.new, m.node_tree.nodes.new
    b = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value, b.inputs["Roughness"].default_value, b.inputs["IOR"].default_value = (*hour.deep, 1), 0.015, 1.333
    place = make("ShaderNodeNewGeometry").outputs["Position"]
    total = None
    for scale, much in ((hour.wave, 1.0), (hour.wave * 3.7, 0.16), (hour.wave * 0.18, 2.2)):
        swell, share = make("ShaderNodeTexNoise"), make("ShaderNodeMath")
        number(swell, "Scale", scale), number(swell, "Detail", 2)
        share.operation, share.inputs[1].default_value = "MULTIPLY", much
        join(place, swell.inputs["Vector"]), join(swell.outputs[0], share.inputs[0])
        if total is None: total = share.outputs[0]
        else:
            both = make("ShaderNodeMath")
            join(total, both.inputs[0]), join(share.outputs[0], both.inputs[1])
            total = both.outputs[0]
    lift = make("ShaderNodeBump")
    lift.inputs["Strength"].default_value, lift.inputs["Distance"].default_value = hour.chop, 1
    join(total, lift.inputs["Height"]), join(lift.outputs[0], b.inputs["Normal"])
    bpy.ops.mesh.primitive_plane_add(size=16000, location=(0, 0, 0))
    bpy.context.object.data.materials.append(m)
    bpy.context.object.name = "water"


def cycles(scene, samples, threshold=0.01):
    scene.render.engine = "CYCLES"
    card = bpy.context.preferences.addons["cycles"].preferences
    card.compute_device_type = "OPTIX"
    card.get_devices()
    for d in card.devices: d.use = d.type == "OPTIX"
    c = scene.cycles
    c.device, c.samples, c.use_adaptive_sampling, c.adaptive_threshold = "GPU", samples, True, threshold
    c.use_denoising, c.denoiser, c.denoising_use_gpu = True, "OPENIMAGEDENOISE", True
    c.max_bounces, c.transparent_max_bounces, c.sample_clamp_indirect = 8, 32, 6


def eye(scene, kind, left, right, low, high, width, place=(0, 0, EYE)):
    """Looks out between two directions and two heights in degrees, as a flat window or as a strip of the ring."""
    lens = bpy.data.cameras.new("eye")
    o = bpy.data.objects.new("eye", lens)
    scene.collection.objects.link(o)
    scene.camera, o.location = o, place
    lens.clip_start, lens.clip_end = 0.05, 14000
    scene.render.resolution_percentage, scene.render.resolution_x = 100, width
    if kind == "ring":
        lens.type, lens.panorama_type = "PANO", "EQUIRECTANGULAR"
        lens.longitude_min, lens.longitude_max, lens.latitude_min, lens.latitude_max = map(math.radians, (left, right, low, high))
        o.rotation_euler = (math.pi / 2, 0, 0)
        scene.render.resolution_y = round(width * (high - low) / (right - left))
        return o
    half, lo, hi = math.tan(math.radians((right - left) / 2)), math.tan(math.radians(low)), math.tan(math.radians(high))
    lens.sensor_fit, lens.sensor_width = "HORIZONTAL", 36
    lens.lens, lens.shift_y = 18 / half, (lo + hi) / 2 / (2 * half)
    o.rotation_euler = (math.pi / 2, 0, -math.radians((left + right) / 2))
    scene.render.resolution_y = round(width * (hi - lo) / (2 * half))
    return o
