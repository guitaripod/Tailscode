"""Fires moulded characters in Blender, each layer by itself; `glaze.py` lays the shadow one throws on another.

  blender -b -P kiln.py -- OUT SAMPLES name…      leaves OUT/<name>/layer<n>.exr with its colour and which way it faces
"""
import json
import math
import os
import sys
import time

import bpy
import numpy as np

UNIT = float(os.environ.get("CAST_UNIT", 512 / 24))


def linear(h):
    c = [int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


def image(name, pixels):
    """A picture laid over the front of a volume, its first row at the top."""
    n = pixels.shape[0]
    im = bpy.data.images.new(name, n, n, alpha=False, float_buffer=True, is_data=True)
    full = np.ones((n, n, 4), np.float32)
    full[..., :3] = pixels if pixels.ndim == 3 else pixels[..., None]
    im.pixels.foreach_set(full[::-1].ravel())
    im.update()
    return im


def material(spec, z, span, fine=1):
    m = bpy.data.materials.new(f"m{spec['id']}")
    m.use_nodes = True
    t = m.node_tree
    b = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")

    def put(k, v):
        if k in b.inputs:
            b.inputs[k].default_value = v

    put("Roughness", spec["rough"])
    put("Metallic", spec["metal"])
    put("Coat Weight", spec["coat"])
    put("Coat Roughness", spec["haze"])
    put("Sheen Weight", spec["sheen"] * 0.5)
    put("Sheen Roughness", 0.4)
    put("Subsurface Weight", spec["sss"])
    put("Subsurface Scale", 0.7)
    put("Subsurface Radius", (1.0, 0.55, 0.45))
    if spec["film"]:
        put("Thin Film Thickness", spec["film"])
        put("Thin Film IOR", 1.7)
    co, mp = t.nodes.new("ShaderNodeTexCoord"), t.nodes.new("ShaderNodeMapping")
    mp.inputs["Rotation"].default_value = (-math.pi / 2, 0, 0)
    mp.inputs["Scale"].default_value = (1 / span, 1 / span, 1 / span)
    mp.inputs["Location"].default_value = (0.5, 0.5, 0)
    t.links.new(co.outputs["Object"], mp.inputs["Vector"])

    def tex(name, pixels):
        n = t.nodes.new("ShaderNodeTexImage")
        n.image = image(f"{name}{spec['id']}", pixels[::fine, ::fine])
        n.extension = "EXTEND"
        n.interpolation = "Cubic"
        t.links.new(mp.outputs["Vector"], n.inputs["Vector"])
        return n.outputs["Color"]

    colour = tex("colour", z["colour"].astype(np.float32))
    t.links.new(colour, b.inputs["Base Color"])
    if spec["emit"] or z["glow"].max() > 0:
        t.links.new(colour, b.inputs["Emission Color"])
        q = t.nodes.new("ShaderNodeMath")
        q.operation = "MULTIPLY"
        q.inputs[1].default_value = spec["emit"] or 1.0
        t.links.new(tex("glow", z["glow"].astype(np.float32)), q.inputs[0])
        t.links.new(q.outputs[0], b.inputs["Emission Strength"])
    if np.ptp(z["relief"]) > 0.004:
        u = t.nodes.new("ShaderNodeBump")
        u.inputs["Strength"].default_value = 1.0
        u.inputs["Distance"].default_value = 1.0
        t.links.new(tex("relief", z["relief"].astype(np.float32)), u.inputs["Height"])
        t.links.new(u.outputs["Normal"], b.inputs["Normal"])
    return m, colour


def strands(m, colour):
    """The same material for hair: deeper at the root, paler at the tip."""
    h = m.copy()
    h.name = m.name + "hair"
    t = h.node_tree
    b = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")
    for link in [l for l in t.links if l.to_socket in (b.inputs["Normal"], b.inputs["Base Color"])]:
        source = link.from_socket if link.to_socket == b.inputs["Base Color"] else None
        t.links.remove(link)
        if source:
            kept = source
    info, ramp, mult = t.nodes.new("ShaderNodeHairInfo"), t.nodes.new("ShaderNodeMapRange"), t.nodes.new("ShaderNodeVectorMath")
    ramp.inputs["To Min"].default_value, ramp.inputs["To Max"].default_value = 0.72, 1.35
    t.links.new(info.outputs["Intercept"], ramp.inputs["Value"])
    mult.operation = "SCALE"
    t.links.new(kept, mult.inputs[0])
    t.links.new(ramp.outputs[0], mult.inputs["Scale"])
    t.links.new(mult.outputs[0], b.inputs["Base Color"])
    b.inputs["Coat Weight"].default_value = 0
    return h


def cast(spec, eyes, span, fine=1):
    """A volume with what it is made of; `fine` takes every so many-th row of its pictures and thins its fur, for one that
    stands far off in a scene of many."""
    z = np.load(spec["file"])
    v, f = z["v"], z["f"]
    me = bpy.data.meshes.new(f"v{spec['id']}")
    me.vertices.add(len(v))
    me.vertices.foreach_set("co", v.ravel())
    me.loops.add(len(f) * 3)
    me.loops.foreach_set("vertex_index", f[:, ::-1].ravel())
    me.polygons.add(len(f))
    me.polygons.foreach_set("loop_start", np.arange(len(f)) * 3)
    me.polygons.foreach_set("use_smooth", np.ones(len(f), bool))
    me.update(calc_edges=True)
    m, colour = material(spec, z, span, fine)
    me.materials.append(m)
    o = bpy.data.objects.new(me.name, me)
    bpy.context.collection.objects.link(o)
    s = o.modifiers.new("s", "SMOOTH")
    s.iterations, s.factor = 5, 0.5
    if spec["fur"]:
        groom(o, spec, m, colour, v, eyes, fine)
    return o


def groom(o, spec, m, colour, v, eyes, fine=1):
    """Hair on a volume, short round the eyes so they are never grown over."""
    w = np.ones(len(v))
    for e in eyes if spec["bald"] >= 0 else ():
        rx, ry = e[2], e[3] if len(e) > 3 else e[2]
        d = (np.hypot((v[:, 0] + 12 - e[0]) / rx, (12 - v[:, 2] - e[1]) / ry) - 1) * min(rx, ry)
        w = np.minimum(w, np.clip((d - 0.15 - spec["bald"]) / 0.9, 0.0, 1))
    w[v[:, 1] > np.percentile(v[:, 1], 70)] *= 0.6
    g = o.vertex_groups.new(name="fur")
    q = np.round(w * 16) / 16
    for k in np.unique(q):
        g.add(np.nonzero(q == k)[0].tolist(), float(k), "REPLACE")
    o.data.materials.append(strands(m, colour))
    o.modifiers.new("fur", "PARTICLE_SYSTEM")
    system = o.particle_systems[-1]
    p = system.settings
    system.vertex_group_length = "fur"
    p.type = "HAIR"
    p.count = int(min(26000, max(500, 95 * spec["area"] * spec["dense"])) / fine)
    p.hair_length = 1.15 * spec["fur"]
    p.hair_step = 5
    p.render_step = 4
    p.material = 2
    p.child_type = "INTERPOLATED"
    p.rendered_child_count = 9
    p.child_length = 1.0
    p.roughness_1 = 0.02
    p.roughness_2 = 0.05 + 0.10 * spec["curl"]
    p.roughness_endpoint = 0.02
    p.clump_factor = spec["clump"]
    p.clump_shape = 0.2
    if spec["curl"]:
        p.kink = "CURL"
        p.kink_amplitude = 0.05 * spec["curl"]
        p.kink_frequency = 3
    p.root_radius, p.tip_radius, p.radius_scale = 0.038 * spec["thick"] * fine ** 0.5, 0.006, 1.0
    p.object_align_factor = (0, -0.29 * spec["comb"] * spec["fur"], -0.45 * spec["comb"] * spec["fur"])
    p.brownian_factor = 0.05 * spec["fur"]


def lamp(loc, size, power, color):
    d = bpy.data.lights.new("a", "AREA")
    d.energy, d.size, d.color = power, size, linear(color)
    o = bpy.data.objects.new("a", d)
    o.location = loc
    bpy.context.collection.objects.link(o)
    c = o.constraints.new("TRACK_TO")
    c.target, c.track_axis, c.up_axis = bpy.data.objects["aim"], "TRACK_NEGATIVE_Z", "UP_Y"
    return o


def cycles(samples):
    """An empty scene that Cycles draws on the card."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    pr = bpy.context.preferences.addons["cycles"].preferences
    pr.compute_device_type = "OPTIX"
    pr.get_devices()
    for d in pr.devices:
        d.use = d.type == "OPTIX"
    s.cycles.device = "GPU"
    s.cycles.samples = samples
    s.cycles.use_denoising = True
    s.cycles.denoiser = "OPTIX"
    s.cycles.max_bounces = 8
    return s


def studio(span, strength, samples):
    """An empty studio: a warm window up on the left, a cool wall on the right, two lights behind for the edges."""
    s = cycles(samples)
    s.render.film_transparent = True
    s.render.resolution_x = s.render.resolution_y = round(UNIT * span)
    s.render.image_settings.media_type = "MULTI_LAYER_IMAGE"
    s.render.image_settings.file_format = "OPEN_EXR_MULTILAYER"
    s.render.image_settings.color_depth = "16"
    s.view_layers[0].use_pass_normal = True
    aim = bpy.data.objects.new("aim", None)
    bpy.context.collection.objects.link(aim)
    cam = bpy.data.cameras.new("c")
    cam.type, cam.ortho_scale = "ORTHO", span
    c = bpy.data.objects.new("c", cam)
    c.location, c.rotation_euler = (0, -60, 0), (math.pi / 2, 0, 0)
    bpy.context.collection.objects.link(c)
    s.camera = c
    w = bpy.data.worlds.new("w")
    s.world = w
    w.use_nodes = True
    t = w.node_tree
    bg = t.nodes.get("Background") or t.nodes.new("ShaderNodeBackground")
    co, sep, ramp = t.nodes.new("ShaderNodeTexCoord"), t.nodes.new("ShaderNodeSeparateXYZ"), t.nodes.new("ShaderNodeValToRGB")
    half = t.nodes.new("ShaderNodeMath")
    half.operation = "MULTIPLY_ADD"
    half.inputs[1].default_value = half.inputs[2].default_value = 0.5
    t.links.new(co.outputs["Generated"], sep.inputs[0])
    t.links.new(sep.outputs["Z"], half.inputs[0])
    t.links.new(half.outputs[0], ramp.inputs["Fac"])
    e = ramp.color_ramp.elements
    e[0].position, e[0].color = 0.10, (0.32, 0.28, 0.38, 1)
    e[1].position, e[1].color = 0.92, (1.0, 1.02, 1.1, 1)
    mid = e.new(0.48)
    mid.color = (0.34, 0.34, 0.44, 1)
    t.links.new(ramp.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = 0.72 * strength
    lamp((-15, -27, 21), 10, 13500 * strength, "#fff1de")
    lamp((17, -24, -6), 20, 5200 * strength, "#b7c8ff")
    lamp((0, -36, -24), 18, 5200 * strength, "#ffe3ee")
    lamp((12, 18, 20), 12, 12500, "#dfe9ff")
    lamp((-19, 14, -4), 11, 6500, "#ffc6ea")
    return s


def framed(s, spec, reach):
    """Renders only where the layer is, which the rest of the picture has no need of."""
    lo, hi = np.full(2, 1e9), np.full(2, -1e9)
    wide = 0.4 + 2.2 * max(v["fur"] for v in spec)
    for v in spec:
        at = np.load(v["file"])["v"][:, [0, 2]]
        lo, hi = np.minimum(lo, at.min(0)), np.maximum(hi, at.max(0))
    r = s.render
    r.use_border, r.use_crop_to_border = True, False
    (r.border_min_x, r.border_min_y), (r.border_max_x, r.border_max_y) = [
        np.clip((p + d + reach / 2) / reach, 0, 1).tolist() for p, d in ((lo, -wide), (hi, wide))]


def main():
    argv = sys.argv[sys.argv.index("--") + 1:]
    out, samples, names = argv[0], int(argv[1]), argv[2:]
    for name in names:
        began = time.time()
        scene = json.load(open(f"{out}/{name}/scene.json"))
        s = studio(scene["span"], scene["light"], samples)
        spec = {v["id"]: v for v in scene["vols"]}
        for n, layer in enumerate(scene["layers"]):
            mine = [spec[i] for i in layer["vols"]]
            bodies = [cast(v, scene["eyes"], scene["span"]) for v in mine]
            framed(s, mine, scene["span"])
            s.render.filepath = f"{out}/{name}/layer{n}.exr"
            bpy.ops.render.render(write_still=True)
            for o in bodies:
                bpy.data.objects.remove(o)
        print(f"FIRED {name} {len(spec)} volumes, {len(scene['layers'])} layers, {time.time() - began:.1f}s", flush=True)


if __name__ == "__main__":
    main()
