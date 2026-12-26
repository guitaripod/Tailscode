"""Moulded characters standing together on a board in one lit scene, each in the fire of a level: a pack's own picture.

  [SCREENS=folder] blender -b -P tableau.py -- OUT PLAN.json PICTURE.png [width] [samples]

OUT holds what `fire.sh` or `forge.py` left. The plan says who stands where, which level each burns at (0 for none) and
where the eye is, `fire` how much of the flames there is and `halo` how far what burns spills; `fine` 2 or 4 keeps one
that stands far off small in memory (fifteen at 1 need 13 GB). `screens` are framed pictures of the app out of SCREENS
that stand among them. `tableaux/` has the plans that were used. Lengths are the drawings' units, 24 to a character.
"""
import json
import math
import os
import random
import resource
import sys

import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kiln  # noqa: E402

REST = ("body", "eye0", "eye1")
FOOT = 11.5
SQUARE = 21.0
GOLD = ("#8a5a00", "#e39a12", "#ffd84a")
FIRES = {1: GOLD, 2: GOLD, 3: GOLD, 4: ("#6e0b2c", "#cf1f4f", "#ff6f86"), 5: ("#0b3f78", "#1f86d6", "#8fd4ff")}
BIG = {1: 0.86, 2: 0.94, 3: 1.04, 4: 1.12, 5: 1.24}
# How high up a forged piece its light has climbed at each level, as `SculptGlow` has it.
TIDE = (0, 0.24, 0.44, 0.64, 0.84, 1.3)


def group(at, turn):
    o = bpy.data.objects.new("stand", None)
    o.location, o.rotation_euler = at, (0, 0, math.radians(turn))
    bpy.context.collection.objects.link(o)
    return o


def lit(material, tier):
    """Has the light in a forged piece's metal burn as high up it as its level says."""
    t = material.node_tree
    for shader in [n for n in t.nodes if n.type == "BSDF_PRINCIPLED" and n.inputs["Emission Strength"].is_linked]:
        power = shader.inputs["Emission Strength"].links[0].from_node.inputs[1]
        where, split, height = t.nodes.new("ShaderNodeTexCoord"), t.nodes.new("ShaderNodeSeparateXYZ"), t.nodes.new("ShaderNodeMapRange")
        top = 23 * TIDE[tier]
        height.interpolation_type = "SMOOTHSTEP"
        for name, value in (("From Min", top - 1.8), ("From Max", top + 1.8), ("To Min", 1.5 + 0.55 * tier), ("To Max", 0.35)):
            height.inputs[name].default_value = value
        t.links.new(where.outputs["Object"], split.inputs[0])
        t.links.new(split.outputs["Z"], height.inputs["Value"])
        t.links.new(height.outputs[0], power)


def forged(home, base, tier):
    """A piece `forge.py` made, its parts floating off one another as far as its level lifts them."""
    with bpy.data.libraries.load(f"{home}/piece.blend") as (there, here):
        here.objects = there.objects
    parts = [o for o in here.objects if o.type == "MESH" and "run" in o]
    foot = max(o["run"] for o in parts)
    for o in parts:
        bpy.context.collection.objects.link(o)
        o.parent = base
        away = (0.24 + 0.76 * tier / 5) if tier else 0
        o.location = (0, 0, (0 if o["run"] == foot else 1.1 + 0.9 * (o["run"] == 0 and foot == 2)) * away - FOOT)
    for m in {m for o in parts for m in o.data.materials if m}:
        lit(m, tier)
    for o in here.objects:
        if o not in parts: bpy.data.objects.remove(o)


def stand(home, at, turn, fine, tier):
    """A character as it looks at rest, its foot on the board."""
    if os.path.exists(f"{home}/piece.blend"):
        base = group((at[0], at[1], FOOT), turn)
        forged(home, base, tier)
        return base
    scene = json.load(open(f"{home}/scene.json"))
    rest = {i for l in scene["layers"] if l["kind"] in REST for i in l["vols"]}
    base = group((at[0], at[1], FOOT), turn)
    for v in scene["vols"]:
        if v["id"] in rest:
            kiln.cast(v, scene["eyes"], scene["span"], fine).parent = base
    return base


def glow(name, color, strength, clear):
    """A flame's own light: brighter at its foot and thinner at its tips."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    out, mix = t.nodes.new("ShaderNodeOutputMaterial"), t.nodes.new("ShaderNodeMixShader")
    through, light = t.nodes.new("ShaderNodeBsdfTransparent"), t.nodes.new("ShaderNodeEmission")
    where, split, fall = t.nodes.new("ShaderNodeTexCoord"), t.nodes.new("ShaderNodeSeparateXYZ"), t.nodes.new("ShaderNodeMapRange")
    light.inputs["Color"].default_value = (*kiln.linear(color), 1)
    light.inputs["Strength"].default_value = strength
    fall.inputs["From Min"].default_value, fall.inputs["From Max"].default_value = -12, 26
    fall.inputs["To Min"].default_value, fall.inputs["To Max"].default_value = clear, clear * 0.55
    t.links.new(where.outputs["Object"], split.inputs[0])
    t.links.new(split.outputs["Y"], fall.inputs["Value"])
    t.links.new(fall.outputs[0], mix.inputs["Fac"])
    t.links.new(through.outputs[0], mix.inputs[1])
    t.links.new(light.outputs[0], mix.inputs[2])
    t.links.new(mix.outputs[0], out.inputs["Surface"])
    return m


def tongues(size, reach, seed):
    """The edge of a flame: an egg whose rim is drawn up into tongues that lean and curl, longest at the crown."""
    r = random.Random(seed)
    count = 13
    edge = []

    def rim(a):
        up = math.sin(a)
        return Vector((13.4 * size * math.cos(a) * (1 - 0.2 * max(up, 0)), 13.4 * size * up + 1.6 * size))

    turns = [math.radians(-90 + 360 * (k + r.uniform(-0.2, 0.2)) / count) for k in range(count)]
    turns.append(turns[0] + 2 * math.pi)
    for a, b in zip(turns, turns[1:]):
        mid = (a + b) / 2
        up = (math.sin(mid) + 1) / 2
        side = 1 if math.cos(mid) >= 0 else -1
        start, stop = rim(a), rim(b)
        out = Vector((math.cos(mid), math.sin(mid)))
        long = size * reach * (1.6 + 8.6 * up ** 2.4) * r.uniform(0.78, 1.22)
        lean = Vector((side * 0.35 * (1 - up) - math.cos(mid) * 0.45 * up, 1))
        tip = rim(mid) + (out * 0.5 + lean * (0.45 + 0.8 * up)).normalized() * long
        across = Vector((-(tip - rim(mid)).y, (tip - rim(mid)).x)).normalized()
        for p, q in ((start, tip), (tip, stop)):
            belly = (p + q) / 2 + out * long * 0.16 + across * side * long * 0.13
            edge += [p * (1 - k) ** 2 + belly * 2 * k * (1 - k) + q * k * k for k in (n / 12 for n in range(12))]
    return edge


def flame(base, tier, seed, dim=1.0):
    """The aura of a level behind a character: three flames inside one another, and the light they throw, all of it as
    strong as `dim` says."""
    colors, size = FIRES[tier], BIG[tier]
    for n, (color, share, strength, clear) in enumerate(zip(colors, (1.0, 0.86, 0.71), (0.9, 1.25, 1.5), (0.8, 0.86, 0.92))):
        curve = bpy.data.curves.new("flame", "CURVE")
        curve.dimensions, curve.fill_mode = "2D", "BOTH"
        line = curve.splines.new("POLY")
        edge = tongues(size * share, 1.0, seed * 10 + n)
        line.points.add(len(edge) - 1)
        for p, e in zip(line.points, edge):
            p.co = (e.x, e.y, 0, 1)
        line.use_cyclic_u = True
        o = bpy.data.objects.new("flame", curve)
        o.location, o.rotation_euler = (0, 7.6 - 0.5 * n, 0), (math.pi / 2, 0, 0)
        o.parent = base
        o.visible_shadow = False
        curve.materials.append(glow(f"flame{seed}{n}", color, strength * dim, clear * dim ** 0.35))
        bpy.context.collection.objects.link(o)
    for at, power, wide in (((0, 11, 6), 5200, 8), ((0, -4, -9.5), 900, 3)):
        d = bpy.data.lights.new("fire", "POINT")
        d.energy, d.color, d.shadow_soft_size = power * size ** 3 * dim ** 0.5, kiln.linear(colors[1]), wide
        o = bpy.data.objects.new("fire", d)
        o.location, o.parent = at, base
        bpy.context.collection.objects.link(o)


def embers(stands, count, seed):
    """Sparks that rose off the fires."""
    r = random.Random(seed)
    looks = {}
    for k in range(count):
        base, tier = r.choice(stands)
        color = FIRES[tier][2]
        if color not in looks:
            looks[color] = glow(f"ember{len(looks)}", color, 9, 1)
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=r.choice((0.10, 0.14, 0.2, 0.3)))
        o = bpy.context.object
        o.location = base.location + Vector((r.gauss(0, 11), r.gauss(2, 9), abs(r.gauss(9, 13)) - 6))
        o.data.materials.append(looks[color])


def stone(name, low, high, rough, scale):
    """Polished stone with veins."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    t = m.node_tree
    b = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")
    where, noise, ramp = t.nodes.new("ShaderNodeTexCoord"), t.nodes.new("ShaderNodeTexNoise"), t.nodes.new("ShaderNodeValToRGB")
    noise.inputs["Scale"].default_value, noise.inputs["Detail"].default_value = scale, 9
    noise.inputs["Distortion"].default_value = 2.4
    e = ramp.color_ramp.elements
    e[0].position, e[0].color = 0.42, (*kiln.linear(low), 1)
    e[1].position, e[1].color = 0.62, (*kiln.linear(high), 1)
    t.links.new(where.outputs["Object"], noise.inputs["Vector"])
    t.links.new(noise.outputs[0], ramp.inputs["Fac"])
    t.links.new(ramp.outputs[0], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = rough
    b.inputs["Coat Weight"].default_value, b.inputs["Coat Roughness"].default_value = 1, 0.05
    return m


def board(plan):
    look = plan.get("board", {})
    dark = stone("dark", *look.get("dark", ("#07060d", "#1b1533")), 0.16, 0.05)
    pale = stone("pale", *look.get("pale", ("#8f86a6", "#d9d2e6")), 0.18, 0.045)
    brass = bpy.data.materials.new("brass")
    brass.use_nodes = True
    b = next(n for n in brass.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*kiln.linear("#d9a06a"), 1)
    b.inputs["Metallic"].default_value, b.inputs["Roughness"].default_value = 1, 0.22
    if "seam" in look:
        b.inputs["Emission Color"].default_value = (*kiln.linear(look["seam"]), 1)
        b.inputs["Emission Strength"].default_value = look.get("glow", 2.0)

    def slab(x, y, z, w, d, h, look, soft):
        bpy.ops.mesh.primitive_cube_add(size=1, location=(x, y, z))
        o = bpy.context.object
        o.scale = (w, d, h)
        bpy.ops.object.transform_apply(location=False, scale=True)
        m = o.modifiers.new("b", "BEVEL")
        m.width, m.segments = soft, 3
        o.data.materials.append(look)

    gap = look.get("gap", 0.12)
    for i in range(8):
        for j in range(8):
            slab((i - 3.5) * SQUARE, (j - 3.5) * SQUARE, -1, SQUARE - gap, SQUARE - gap, 2, dark if (i + j) % 2 == 0 else pale, 0.12)
    slab(0, 0, -1.7, 8 * SQUARE + 2.4, 8 * SQUARE + 2.4, 2.2, brass, 0.4)
    slab(0, 0, -3.4, 8 * SQUARE + 15, 8 * SQUARE + 15, 4.4, dark, 0.9)
    bpy.ops.mesh.primitive_plane_add(size=4000, location=(0, 0, -5.6))
    bpy.context.object.data.materials.append(stone("floor", "#030308", "#0b0918", 0.3, 0.01))


def kept(path):
    """A picture whose darks come through the scene's tone curve as they were, which is Khronos PBR Neutral's undone."""
    im = bpy.data.images.load(path)
    n = np.empty(im.size[0] * im.size[1] * 4, np.float32)
    im.pixels.foreach_get(n)
    n = n.reshape(-1, 4)
    c = np.where(n[:, :3] <= 0.04045, n[:, :3] / 12.92, ((n[:, :3] + 0.055) / 1.055) ** 2.4)
    least = c.min(1, keepdims=True)
    n[:, :3] = c + np.where(least < 0.04, 0.4 * np.sqrt(least) - least, 0.04)
    out = bpy.data.images.new("kept", *im.size, alpha=True, float_buffer=True, is_data=True)
    out.pixels.foreach_set(n.ravel())
    out.update()
    bpy.data.images.remove(im)
    return out


def screen(what, folder):
    """A framed picture of the app standing over the board: lit by itself, and thrown back by the stone."""
    im = kept(os.path.join(folder, what["file"]))
    tall = what["tall"]
    wide = tall * im.size[0] / im.size[1]
    x, y = what["at"]
    bpy.ops.mesh.primitive_plane_add(size=1, location=(x, y, what.get("lift", 0) + tall / 2))
    o = bpy.context.object
    o.scale = (wide, tall, 1)
    o.rotation_euler = (math.pi / 2, 0, math.radians(what.get("turn", 0)))
    m = bpy.data.materials.new("screen")
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    out, mix = t.nodes.new("ShaderNodeOutputMaterial"), t.nodes.new("ShaderNodeMixShader")
    tex, light, through = t.nodes.new("ShaderNodeTexImage"), t.nodes.new("ShaderNodeEmission"), t.nodes.new("ShaderNodeBsdfTransparent")
    tex.image, tex.interpolation = im, "Cubic"
    light.inputs["Strength"].default_value = what.get("glow", 1.0)
    t.links.new(tex.outputs["Color"], light.inputs["Color"])
    t.links.new(tex.outputs["Alpha"], mix.inputs["Fac"])
    t.links.new(through.outputs[0], mix.inputs[1])
    t.links.new(light.outputs[0], mix.inputs[2])
    t.links.new(mix.outputs[0], out.inputs["Surface"])
    o.data.materials.append(m)


def square(name):
    """The middle of a square by its name, a1 nearest the eye on the left."""
    return ("abcdefgh".index(name[0]) - 3.5) * SQUARE, (int(name[1]) - 4.5) * SQUARE


def light(s, plan):
    w = bpy.data.worlds.new("w")
    s.world = w
    w.use_nodes = True
    b = w.node_tree.nodes.get("Background") or w.node_tree.nodes.new("ShaderNodeBackground")
    b.inputs["Color"].default_value = (*kiln.linear(plan.get("sky", "#171233")), 1)
    b.inputs["Strength"].default_value = plan.get("dusk", 0.35)
    k = plan.get("light", 1.0)
    for loc, size, power, color, shines in (
        ((-80, -130, 110), 46, 620000, "#fff0dc", True), ((110, -120, 40), 70, 200000, "#b7c6ff", True),
        ((70, 130, 90), 60, 520000, "#9fb4ff", True), ((-110, 90, 60), 50, 300000, "#ff9fd6", False)):
        kiln.lamp(loc, size, power * k, color).visible_glossy = shines


def eye(s, plan):
    cam = bpy.data.cameras.new("c")
    c = bpy.data.objects.new("c", cam)
    look, at = Vector(plan["look"]), Vector(plan["eye"])
    c.location = at
    c.rotation_euler = (look - at).to_track_quat("-Z", "Y").to_euler()
    cam.lens = plan.get("lens", 70)
    cam.clip_end = 5000
    cam.dof.use_dof = True
    cam.dof.focus_distance = (Vector(plan.get("focus", plan["look"])) - at).length
    cam.dof.aperture_fstop = plan.get("stop", 0.05)
    bpy.context.collection.objects.link(c)
    s.camera = c


def halo(s, much):
    """Has what burns brighter than a screen can show spill round itself, as it does in a lens."""
    tree = bpy.data.node_groups.new("halo", "CompositorNodeTree")
    s.compositing_node_group = tree
    tree.interface.new_socket("Image", in_out="OUTPUT", socket_type="NodeSocketColor")
    seen, glare, out = (tree.nodes.new(kind) for kind in ("CompositorNodeRLayers", "CompositorNodeGlare", "NodeGroupOutput"))
    glare.inputs["Type"].default_value = "Bloom"
    for name, value in (("Threshold", 1.0), ("Smoothness", 0.3), ("Strength", much), ("Size", 0.55), ("Saturation", 1.0)):
        glare.inputs[name].default_value = value
    tree.links.new(seen.outputs["Image"], glare.inputs["Image"])
    tree.links.new(glare.outputs["Image"], out.inputs[0])


def main():
    argv = sys.argv[sys.argv.index("--") + 1:]
    out, plan, picture = argv[0], json.load(open(argv[1])), argv[2]
    width, samples = int(argv[3]) if len(argv) > 3 else 1920, int(argv[4]) if len(argv) > 4 else 64
    s = kiln.cycles(samples)
    aim = bpy.data.objects.new("aim", None)
    aim.location = plan["look"]
    bpy.context.collection.objects.link(aim)
    board(plan)
    burning = []
    for n, who in enumerate(plan["stand"]):
        x, y = square(who["at"])
        dx, dy = who.get("off", (0, 0))
        base = stand(f"{out}/{who['name']}", (x + dx, y + dy), who.get("turn", 0), who.get("fine", 1), who.get("tier", 0))
        if who.get("tier"):
            if plan.get("fire", 1): flame(base, who["tier"], n + plan.get("seed", 1), plan.get("fire", 1))
            burning.append((base, who["tier"]))
    for what in plan.get("screens", []):
        screen(what, os.environ.get("SCREENS", os.path.dirname(os.path.abspath(argv[1]))))
    if burning:
        embers(burning, plan.get("embers", 90), plan.get("seed", 1))
    light(s, plan)
    eye(s, plan)
    tall = plan.get("shape", [16, 9])
    s.render.resolution_x, s.render.resolution_y = width, round(width * tall[1] / tall[0])
    s.render.film_transparent = plan.get("clear", False)
    s.view_settings.view_transform = "Khronos PBR Neutral"
    s.view_settings.exposure = plan.get("exposure", 0)
    if plan.get("halo"): halo(s, plan["halo"])
    s.render.image_settings.file_format = "PNG"
    s.render.filepath = os.path.abspath(picture)
    bpy.ops.render.render(write_still=True)
    print(f"TABLEAU {picture}, {resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1e6:.1f} GB at the most", flush=True)


main()
