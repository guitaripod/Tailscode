"""Forges the star metal chess set: every piece turned, cut and etched in Blender from the numbers in
`starmetal_plan.py`, and drawn twice, once in the studio's light and once in nothing but its own.

  blender -b -P forge.py -- OUT SAMPLES name…      (no samples: the piece itself and no pictures of it)

leaves OUT/<name>/ as `kiln.py` does: a scene.json with its layers, back to front, a picture for each and the skin
`pack.py` reads depths from. A layer of kind `vein` is the light in the metal and what it throws on the piece, told
apart from the metal so that the app says how brightly and how high up it burns. OUT/<name>/piece.blend is the piece
itself, standing on the board, for `tableau.py`.
"""
import json
import math
import os
import sys
import time

import bpy
import numpy as np
from mathutils import Vector
from mathutils.geometry import delaunay_2d_cdt

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.dirname(HERE)]
import kiln  # noqa: E402
from starmetal_plan import *  # noqa: E402,F403

SPAN = 27.0
ROUND = 240
WIDE, TALL = 1536, 768


class Army:
    """What a side is forged from: the metal and its paler grain, what trims it, and the colour its light is seen
    through where it is not lit."""

    def __init__(self, metal, grain, trim, light, rough=0.3, dark=1.0):
        self.metal, self.grain, self.trim, self.light, self.rough, self.dark = metal, grain, trim, light, rough, dark


METALS = {
    "starBlack": Army("#2b2a33", "#5b5a68", "#8d8b9c", "#8b5cff"),
    "starWhite": Army("#c9cede", "#f4f7ff", "#5a6078", "#38c8ff", rough=0.34),
    "starRed": Army("#25181b", "#5a3940", "#948488", "#ff4a62"),
    "starGreen": Army("#16221f", "#37534b", "#84938d", "#3dffa2"),
}


# --- what the light runs in -------------------------------------------------------------------------------------

def near(lines, x, y):
    """How far every point of a grid is from the nearest of some lines."""
    best = np.full(x.shape, 1e9, np.float32)
    for line in lines:
        for (ax, ay), (bx, by) in zip(line, line[1:]):
            px, py, qx, qy = x - ax, y - ay, bx - ax, by - ay
            t = np.clip((px * qx + py * qy) / max(qx * qx + qy * qy, 1e-9), 0, 1)
            best = np.minimum(best, np.hypot(px - t * qx, py - t * qy))
    return best


def etched(distance, wide, soft):
    """A channel `wide` across: the light on its floor, hottest along its middle, and the groove it lies in, a little
    wider."""
    lit = np.clip((wide / 2 - distance) / soft + 0.5, 0, 1) * (0.42 + 0.58 * np.clip(1 - distance / (wide / 2), 0, 1) ** 0.6)
    cut = np.clip((wide / 2 + 0.14 - distance) / 0.14, 0, 1)
    return lit, cut * cut * (3 - 2 * cut)


def wrapped(profile, veins):
    """The channels of a turned part, on a sheet as long as it is round and as high as its outline is long."""
    r, z = np.array(profile).T
    along = np.concatenate([[0], np.cumsum(np.hypot(np.diff(r), np.diff(z)))])
    at = (np.arange(TALL) + 0.5) / TALL * along[-1]
    radius, height = np.interp(at, along, r), np.interp(at, along, z)
    lit, cut = np.zeros((TALL, WIDE), np.float32), np.zeros((TALL, WIDE), np.float32)
    first = int(height.argmax()) + 1
    turn = (np.arange(WIDE) + 0.5) / WIDE
    for v in veins:
        n = v.get("times", 6)
        a = (turn * n + v.get("shift", 0.0)) % 1 - 0.5
        x = a[None] * (2 * math.pi / n * radius)[:, None]
        far = np.full((TALL, WIDE), 1e9, np.float32)
        for line in v["lines"]:
            for side in ((1, -1) if v.get("both", True) else (1,)):
                bent = [(side * p[0], np.interp(p[1], height[:first], at[:first])) for p in line]
                for p, q in zip(bent, bent[1:]):
                    ax, bx = p[0] * 2 * math.pi / n * radius[:, None], q[0] * 2 * math.pi / n * radius[:, None]
                    py, qx, qy = at[:, None] - p[1], bx - ax, q[1] - p[1]
                    t = np.clip(((x - ax) * qx + py * qy) / np.maximum(qx * qx + qy * qy, 1e-9), 0, 1)
                    far = np.minimum(far, np.hypot(x - ax - t * qx, py - t * qy))
        one, two = etched(far, v.get("wide", 0.4), 0.08)
        lit, cut = np.maximum(lit, one * v.get("power", 1.0)), np.maximum(cut, two)
    return lit, cut


def laid(lines, wide):
    """The channels of a part cut from plate, on a sheet laid flat over its face."""
    x, y = np.meshgrid((np.arange(WIDE) + 0.5) / WIDE * SPAN - SPAN / 2, (np.arange(WIDE) + 0.5) / WIDE * SPAN - SPAN / 2)
    return etched(near(lines, x.astype(np.float32), y.astype(np.float32)), wide, 0.06)


# --- the metal --------------------------------------------------------------------------------------------------

def sheet(name, pair):
    """A picture of the channels, its first row at the foot, or none where there are none."""
    lit, cut = pair
    if lit.max() <= 0:
        return None
    im = bpy.data.images.new(name, lit.shape[1], lit.shape[0], alpha=False, float_buffer=True, is_data=True)
    full = np.ones((*lit.shape, 4), np.float32)
    full[..., 0], full[..., 1] = lit, cut
    im.pixels.foreach_set(full.ravel())
    im.pack()
    return im


CHARGE = []


def star(name, color, grain, rough, light, veins=None, etch=1.0):
    """Metal that fell from the sky: crystal bands crossing at the angles iron grows in, etched so that each throws the
    light its own way, with an edge worn bright and channels of light let into it."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    t, L = m.node_tree, m.node_tree.links
    b = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")
    N = lambda kind, **kw: _node(t, kind, **kw)
    where = N("ShaderNodeTexCoord").outputs["Object"]
    block = N("ShaderNodeTexVoronoi", Scale=0.42, Randomness=1.0)
    L.new(where, block.inputs["Vector"])
    pick = N("ShaderNodeValToRGB")
    e = pick.color_ramp.elements
    pick.color_ramp.interpolation = "CONSTANT"
    ways = [(0.577, 0.577, 0.577), (0.577, -0.577, 0.577), (-0.577, 0.577, 0.577), (0.577, 0.577, -0.577)]
    e[0].position, e[1].position = 0.0, 0.25
    e.new(0.5), e.new(0.75)
    for k, way in enumerate(ways):
        e[k].color = (*[c * 0.5 + 0.5 for c in way], 1)
    apart = N("ShaderNodeSeparateColor")
    L.new(block.outputs["Color"], apart.inputs[0])
    L.new(apart.outputs[0], pick.inputs["Fac"])
    way = N("ShaderNodeVectorMath", operation="MULTIPLY_ADD")
    way.inputs[1].default_value, way.inputs[2].default_value = (2, 2, 2), (-1, -1, -1)
    L.new(pick.outputs["Color"], way.inputs[0])
    dot = N("ShaderNodeVectorMath", operation="DOT_PRODUCT")
    L.new(where, dot.inputs[0]), L.new(way.outputs[0], dot.inputs[1])
    band = N("ShaderNodeTexNoise", noise_dimensions="1D", Scale=2.6, Detail=2.0, Roughness=0.7)
    L.new(dot.outputs["Value"], band.inputs["W"])
    sharp = N("ShaderNodeMapRange", interpolation_type="SMOOTHSTEP")
    sharp.inputs["From Min"].default_value, sharp.inputs["From Max"].default_value = 0.42, 0.58
    L.new(band.outputs[0], sharp.inputs["Value"])
    tone = N("ShaderNodeMix", data_type="RGBA")
    tone.inputs[6].default_value, tone.inputs[7].default_value = (*kiln.linear(color), 1), (*kiln.linear(grain), 1)
    share = N("ShaderNodeMath", operation="MULTIPLY")
    share.inputs[1].default_value = 0.34 * etch
    L.new(sharp.outputs[0], share.inputs[0]), L.new(share.outputs[0], tone.inputs["Factor"])
    worn = N("ShaderNodeBevel", samples=6)
    worn.inputs["Radius"].default_value = 0.16
    plain = N("ShaderNodeNewGeometry")
    edge = N("ShaderNodeVectorMath", operation="DOT_PRODUCT")
    L.new(worn.outputs[0], edge.inputs[0]), L.new(plain.outputs["Normal"], edge.inputs[1])
    rub = N("ShaderNodeMapRange")
    rub.inputs["From Min"].default_value, rub.inputs["From Max"].default_value = 0.995, 0.93
    L.new(edge.outputs["Value"], rub.inputs["Value"])
    bright = N("ShaderNodeMix", data_type="RGBA")
    bright.inputs[7].default_value = (*[min(1, c * 1.5 + 0.10) for c in kiln.linear(grain)], 1)
    half = N("ShaderNodeMath", operation="MULTIPLY")
    half.inputs[1].default_value = 0.75
    L.new(rub.outputs[0], half.inputs[0]), L.new(half.outputs[0], bright.inputs["Factor"]), L.new(tone.outputs[2], bright.inputs[6])
    b.inputs["Metallic"].default_value = 1.0
    grit = N("ShaderNodeMapRange")
    grit.inputs["To Min"].default_value, grit.inputs["To Max"].default_value = rough - 0.07, rough + 0.10
    L.new(sharp.outputs[0], grit.inputs["Value"])
    lift = N("ShaderNodeBump")
    lift.inputs["Strength"].default_value, lift.inputs["Distance"].default_value = 0.28 * etch, 0.05
    L.new(sharp.outputs[0], lift.inputs["Height"]), L.new(worn.outputs[0], lift.inputs["Normal"])
    b.inputs["Coat Weight"].default_value, b.inputs["Coat Roughness"].default_value = 0.35, 0.12
    if veins is None:
        L.new(bright.outputs[2], b.inputs["Base Color"]), L.new(grit.outputs[0], b.inputs["Roughness"]), L.new(lift.outputs[0], b.inputs["Normal"])
        return m
    picture = N("ShaderNodeTexImage", interpolation="Cubic", extension="EXTEND")
    picture.image = veins
    L.new(N("ShaderNodeUVMap", uv_map="channels").outputs[0], picture.inputs[0])
    split = N("ShaderNodeSeparateColor")
    L.new(picture.outputs["Color"], split.inputs[0])
    lit, cut = split.outputs[0], split.outputs[1]
    floor = N("ShaderNodeMix", data_type="RGBA")
    floor.inputs[7].default_value = (*[c * 0.05 + 0.002 for c in kiln.linear(light)], 1)
    L.new(cut, floor.inputs["Factor"]), L.new(bright.outputs[2], floor.inputs[6]), L.new(floor.outputs[2], b.inputs["Base Color"])
    smooth = N("ShaderNodeMix", data_type="FLOAT")
    smooth.inputs[3].default_value = 0.22
    L.new(cut, smooth.inputs["Factor"]), L.new(grit.outputs[0], smooth.inputs[2]), L.new(smooth.outputs[0], b.inputs["Roughness"])
    sunk = N("ShaderNodeBump", invert=True)
    sunk.inputs["Strength"].default_value, sunk.inputs["Distance"].default_value = 0.9, 0.16
    L.new(cut, sunk.inputs["Height"]), L.new(lift.outputs[0], sunk.inputs["Normal"]), L.new(sunk.outputs[0], b.inputs["Normal"])
    glow(t, b, light, lit)
    return m


def _node(tree, kind, **kw):
    n = tree.nodes.new(kind)
    for k, v in kw.items():
        if k in n.inputs and not hasattr(n, k): n.inputs[k].default_value = v
        else: setattr(n, k, v)
    return n


def glow(tree, shader, light, amount=None):
    """Has a material shine as brightly as the piece is charged."""
    k = _node(tree, "ShaderNodeMath", operation="MULTIPLY")
    k.inputs[0].default_value, k.inputs[1].default_value = 1.0, 0.0
    if amount: tree.links.new(amount, k.inputs[0])
    shader.inputs["Emission Color"].default_value = (*kiln.linear(light), 1)
    tree.links.new(k.outputs[0], shader.inputs["Emission Strength"])
    CHARGE.append((k.inputs[1], shader.inputs["Emission Color"], light))


def core(name, light):
    """What the light comes out of where a piece is open: a crystal that is nothing but light when it is lit."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*[c * 0.08 + 0.004 for c in kiln.linear(light)], 1)
    b.inputs["Roughness"].default_value, b.inputs["Coat Weight"].default_value = 0.12, 1.0
    glow(m.node_tree, b, light)
    return m


# --- turning and cutting ----------------------------------------------------------------------------------------

def mesh(name, v, f, look, uv=None, sharp=28):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(map(float, p)) for p in v], [], [tuple(map(int, p)) for p in f])
    me.update()
    if uv is not None:
        layer = me.uv_layers.new(name="channels")
        loops = np.empty(len(me.loops), int)
        me.loops.foreach_get("vertex_index", loops)
        layer.data.foreach_set("uv", (uv(me, loops) if callable(uv) else uv[loops]).astype(np.float32).ravel())
    me.polygons.foreach_set("use_smooth", np.ones(len(me.polygons), bool))
    me.set_sharp_from_angle(angle=math.radians(sharp))
    me.materials.append(look)
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    return o


def turned(name, profile, army, facets=0, veins=(), look=None, crown=None, shift=0.0, etch=1.0):
    """A part off the lathe, its outline given from the bottom up as (radius, height). `facets` planes its sides flat,
    that many of them; `crown` bends how high the rim stands by where it is round the piece."""
    p = np.array(profile, float)
    n = facets * (ROUND // facets) if facets else ROUND
    turn = (np.arange(n + 1) / n) * 2 * math.pi - math.pi / 2 - math.pi
    way = np.ones(n + 1)
    if facets:
        part = 2 * math.pi / facets
        off = (turn + math.pi / 2 + shift * part + part / 2) % part - part / 2
        way = math.cos(part / 2) / np.cos(off) * (1 + (1 - math.cos(part / 2)) * 0.55)
    r, z = p[:, 0][:, None] * way[None], np.repeat(p[:, 1][:, None], n + 1, 1)
    if crown is not None:
        z = crown(z, turn + math.pi / 2, p)
    v = np.stack([r * np.cos(turn), r * np.sin(turn), z], -1).reshape(-1, 3)
    along = np.concatenate([[0], np.cumsum(np.hypot(np.diff(p[:, 0]), np.diff(p[:, 1])))])
    uv = np.stack([np.repeat((np.arange(n + 1) / n)[None], len(p), 0), np.repeat((along / along[-1])[:, None], n + 1, 1)], -1).reshape(-1, 2)
    i = np.arange((len(p) - 1) * (n + 1)).reshape(len(p) - 1, n + 1)[:, :-1].ravel()
    f = np.stack([i, i + 1, i + n + 2, i + n + 1], 1)
    veins = [dict(x, shift=x.get("shift", 0.0) + 0.5) for x in veins]
    look = look or star(name, army.metal, army.grain, army.rough, army.light, sheet(name, wrapped(profile, veins)) if veins else None, etch)
    return mesh(name, v, f, look, uv)


def closed(profile):
    """The same outline with its two ends drawn in to the axis."""
    return [(0.001, profile[0][1])] + list(profile) + [(0.001, profile[-1][1])]


def plate(name, outline, thick, look, ridges=(), edge=0.55, bevel=0.0):
    """A part cut from plate and faceted: an outline in the box, its edge `edge` thick on either side of the middle and
    `thick` within, or as thick at each of `ridges` as that says."""
    at = [Vector((x, y)) for x, y in outline] + [Vector((x, y)) for x, y, _ in ridges]
    deep = [edge] * len(outline) + [d for _, _, d in ridges]
    n = len(outline)
    if not ridges:
        middle = np.mean(outline, 0)
        for x, y in outline:
            q = middle + (np.array((x, y)) - middle) * (1 - min(0.9, bevel / max(0.2, np.hypot(*(np.array((x, y)) - middle)))))
            at.append(Vector(q)), deep.append(thick)
    rim = [(i, (i + 1) % n) for i in range(n)]
    pts, _, tris, was, *_ = delaunay_2d_cdt(at, rim, [list(range(n))], 1, 1e-5)
    depth = [max(deep[k] for k in w) if w else edge for w in was]
    front = [(p.x - 12, -d, (BOARD - p.y) / RISE) for p, d in zip(pts, depth)]
    v = np.array(front + [(x, -y, z) for x, y, z in front])
    m = len(front)
    f = []
    for t in tris:
        a, b, c = t
        ab, ac = pts[b] - pts[a], pts[c] - pts[a]
        if ab.x * ac.y - ab.y * ac.x > 0: a, b, c = a, c, b
        f += [(a, c, b), (a + m, b + m, c + m)]
    where = {k: i for i, w in enumerate(was) for k in w}
    for a, b in rim:
        a, b = where[a], where[b]
        f += [(a, b, b + m), (a, b + m, a + m)]
    o = mesh(name, v, f, look, lambda me, loops: flat_uv(v[loops]), sharp=8)
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(o.data)
    bm.free()
    return o


def flat_uv(v): return np.stack([v[:, 0] / SPAN + 0.5, (v[:, 2] - BOX) / SPAN + 0.5], -1)


BOX = (BOARD - 12) / RISE


def cut(o, tools):
    """Takes `tools` out of a part and leaves what they are made of on the walls."""
    for t in tools:
        m = o.modifiers.new("cut", "BOOLEAN")
        m.operation, m.solver, m.object = "DIFFERENCE", "EXACT", t
        if t.data.materials and t.data.materials[0].name not in [x.name for x in o.data.materials]:
            o.data.materials.append(t.data.materials[0])
        m.material_mode = "TRANSFER"
    bpy.context.view_layer.update()
    done = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    o.modifiers.clear()
    o.data = done
    done.set_sharp_from_angle(angle=math.radians(28))
    for t in tools:
        bpy.data.objects.remove(t)
    return o


def brick(name, at, size, look, turn=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=at, rotation=turn)
    o = bpy.context.object
    o.name, o.scale = name, size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    o.data.materials.append(look)
    return o


# --- the pieces -------------------------------------------------------------------------------------------------

def ring(z, **kw): return dict(dict(times=4, lines=[[(0, z), (0.5, z)]], wide=0.36), **kw)


def foot(name, a):
    """What a piece stands on: a heavy plinth with a ring of light round it, a step, a planed stem etched with stars,
    and a sharp collar."""
    wide, top, neck = FEET[name]
    parts = [
        turned("plinth", closed(disc(wide, 0, 1.95, 0.34)), a, veins=[ring(0.98, wide=0.42)]),
        turned("gap", closed(disc(wide - 1.0, 1.8, 2.5, 0.1)), a, look=core("gapglow", a.light)),
        turned("step", closed([(wide - 0.75, 2.35), (wide - 0.45, 2.65), (wide - 0.6, 3.0), (wide - 1.9, 3.7)]), a, look=star("trim", a.trim, a.grain, 0.24, a.light))]
    if top > 7:
        low, high = 3.55, top - 0.95
        tall = high - low
        at = lambda k: low + tall * k
        stars = [
            dict(times=6, lines=[[(0, at(0.40)), (0.5, at(0.14))]], wide=0.44), dict(times=6, lines=[[(0, at(0.68)), (0.5, at(0.38))]], wide=0.32),
            dict(times=6, lines=[[(0, at(0.68)), (0, at(1.0))]], both=False, wide=0.36), dict(times=6, shift=0.5, lines=[[(0, at(0.0)), (0, at(0.14))]], both=False, wide=0.36)]
        parts += [
            turned("stem", closed(flare((wide - 1.7, low), (neck, high), 2.1, 26)), a, facets=12, veins=stars),
            turned("under", closed([(neck + 0.25, high - 0.35), (neck + 0.5, high), (neck + 0.25, high + 0.3)]), a, look=star("trim2", a.trim, a.grain, 0.24, a.light)),
            turned("collar", closed([(neck + 0.5, high + 0.15), (neck + 1.75, high + 0.55), (neck + 1.75, high + 0.75), (neck + 0.7, high + 1.05)]), a, veins=[ring(high + 0.65, wide=0.26)])]
    else:
        parts += [turned("seat", closed([(wide - 2.0, 3.6), (neck + 0.35, 4.3), (neck + 0.35, top - 0.25), (neck, top)]), a, facets=12, veins=[ring(4.65, wide=0.3)])]
    seat = neck * (0.62 if top > 7 else 0.8)
    parts.append(turned("seatglow", closed(disc(seat, top - 0.1, top + 0.18, 0.05)), a, look=core("seat", a.light)))
    return parts


def trim(a, name="trimmed", rough=0.22): return star(name, a.trim, a.grain, rough, a.light)


def king(a):
    """A flared crown under a planed dome, and a star of four points standing clear of it."""
    low, high = HEADS["King"]
    shell = [(2.5, low), (3.3, low + 0.35), (3.5, low + 0.9)] + bow((3.3, low + 1.1), (5.25, low + 3.9), -0.3)
    at = lambda k: low + 1.1 + 2.8 * k
    veins = [dict(times=6, lines=[[(0, at(0.98)), (0.5, at(0.18))]], wide=0.4), dict(times=6, lines=[[(0, at(0.52)), (0, at(0.0))]], both=False, wide=0.34)]
    spring = low + 4.55
    dome = [(4.95, spring - 0.15)] + [(max(0.9, 4.85 * math.cos(t)), spring + (high - spring) * math.sin(t)) for t in np.linspace(0, math.radians(79), 18)]
    ribs = [dict(times=6, lines=[[(0, spring), (0, high - 0.25)]], both=False, wide=0.4), dict(times=6, lines=[[(0.0, spring + 1.7), (0.5, spring + 0.35)]], wide=0.3)]
    crown = [
        turned("crown", closed(shell), a, facets=12, veins=veins),
        turned("band", closed([(5.1, low + 3.75), (5.75, low + 3.95), (5.75, low + 4.4), (4.9, low + 4.65)]), a, look=trim(a)),
        turned("dome", closed(dome), a, facets=12, veins=ribs), turned("stud", closed([(1.0, high - 0.25), (1.35, high - 0.05), (0.7, high + 0.2)]), a, look=trim(a, "stud"))]
    y = STAR[1]
    ray = lambda k, far: [(0, 0), (math.sin(k * math.pi / 2) * far, math.cos(k * math.pi / 2) * far)]
    lit = laid([[(p[0], 12 - y + p[1]) for p in ray(k, STAR[2 + k % 2] * 0.66)] for k in range(4)], 0.36)
    points = []
    for k in range(4):
        far, t = STAR[2 + k % 2], k * math.pi / 2
        points += [(12 + far * math.sin(t), y - far * math.cos(t)), (12 + 0.62 * math.sin(t + math.pi / 4), y - 0.62 * math.cos(t + math.pi / 4))]
    star_ = plate("star", points, 0, star("star", a.trim, a.grain, 0.18, a.light, sheet("star", lit)), [(12, y, 0.85)], edge=0.16)
    return [(0, [star_]), (1, crown), (2, foot("King", a))]


def queen(a):
    """An open coronet of eight points with the light standing in it, and a star over them all."""
    low, high = HEADS["Queen"]
    points = 8

    def tips(z, turn, p):
        """Draws the rim up into points and lets it down between them."""
        k = np.clip((z - (high - 4.2)) / 4.2, 0, 1)
        saw = np.abs(((turn * points / (2 * math.pi) + 0.5) % 1) - 0.5) * 2
        return z - k * 2.7 * saw ** 0.9

    outer = [(2.3, low), (3.1, low + 0.35), (3.3, low + 0.9)] + bow((3.1, low + 1.1), (6.2, high), -0.75, 24)
    inner = [(5.75, high - 0.05)] + bow((5.6, high - 0.3), (2.6, low + 1.9), -0.6, 20)
    at = lambda k: low + 1.1 + (high - low - 1.1) * k
    veins = [dict(times=8, lines=[[(0, at(0.30)), (0, at(0.86))]], both=False, wide=0.38), dict(times=8, lines=[[(0, at(0.30)), (0.5, at(0.12))]], wide=0.34)]
    cup = turned("coronet", [(0.001, low)] + outer + inner + [(0.001, low + 1.9)], a, facets=0, veins=veins, crown=tips)
    parts = [
        cup, turned("heart", closed(bow((2.9, low + 1.9), (3.6, high - 3.1), 0.2) + [(1.2, high - 1.2)]), a, facets=6, look=core("heart", a.light)),
        turned("girdle", closed([(3.15, low + 0.75), (3.75, low + 1.0), (3.75, low + 1.3), (3.15, low + 1.5)]), a, look=trim(a))]
    z = high + 2.05
    star_ = [turned("orb", closed(ball(1.35, z, n=20)), a, veins=[ring(z, wide=0.5)], look=None), turned("halo", [(1.6, z - 0.12), (2.05, z - 0.05), (2.05, z + 0.05), (1.6, z + 0.12), (1.6, z - 0.12)], a, look=trim(a, "halo", 0.18))]
    return [(0, star_), (1, parts), (2, foot("Queen", a))]


def bishop(a):
    """A mitre like a drop of metal, cut by a slanting blade of light."""
    low, high = HEADS["Bishop"]
    body = [(2.0, low), (2.9, low + 0.3), (3.0, low + 0.7)] + [
        (4.6 * math.sin(math.pi * min(1, 0.205 + 0.795 * t)) ** 0.92 * (1 - 0.16 * t) + 0.12, low + 0.9 + (high - low - 0.9) * t) for t in np.linspace(0, 1, 34)]
    at = lambda k: low + 0.9 + (high - low - 0.9) * k
    veins = [
        dict(times=6, lines=[[(0, at(0.06)), (0, at(0.24)), (0.5, at(0.42))]], wide=0.4), dict(times=6, lines=[[(0, at(0.40)), (0.5, at(0.58))]], wide=0.3),
        dict(times=6, shift=0.5, lines=[[(0, at(0.58)), (0, at(0.92))]], both=False, wide=0.32)]
    mitre = turned("mitre", closed(body), a, facets=12, veins=veins)
    slit = brick("slit", (2.65, -1.0, at(0.70)), (0.62, 12, 5.2), core("slit", a.light), (0, math.radians(38), 0))
    z = high + 1.35
    return [
        (0, [turned("bead", closed(ball(1.2, z, n=20)), a, veins=[ring(z, wide=0.44)])]),
        (1, [cut(mitre, [slit]), turned("tip", closed([(0.7, high - 0.45), (1.15, high - 0.2), (0.6, high + 0.1)]), a, look=trim(a))]), (2, foot("Bishop", a))]


def pawn(a):
    """A sphere cut like a gem and girdled with light."""
    low, high = HEADS["Pawn"]
    r = (high - low) / 2
    z = low + r
    lat = lambda d: z + r * math.sin(math.radians(d))
    veins = [
        ring(z - 0.05, wide=0.5), dict(times=6, lines=[[(0, lat(48)), (0.5, lat(13))]], wide=0.34), dict(times=6, lines=[[(0, lat(48)), (0, lat(80))]], both=False, wide=0.34),
        dict(times=6, shift=0.5, lines=[[(0, lat(-48)), (0.5, lat(-13))]], wide=0.34)]
    return [(0, [turned("head", closed(ball(r, z, -62, 90, 40)), a, facets=0, veins=veins)]), (1, foot("Pawn", a))]


def rook(a):
    """A tower planed into eight with a fire of light behind its battlements."""
    low, high = HEADS["Rook"]
    drum = [(4.6, low), (4.95, low + 0.35)] + bow((4.8, low + 0.6), (4.15, high - 0.5), -0.25) + [(4.3, high)]
    at = lambda k: low + (high - low) * k
    veins = [
        dict(times=8, lines=[[(0, at(0.86)), (0.5, at(0.62))]], wide=0.4), dict(times=8, lines=[[(0, at(0.86)), (0, at(1.0))]], both=False, wide=0.34),
        dict(times=8, lines=[[(0, at(0.52)), (0, at(0.20))]], both=False, wide=0.62)]
    foot_, top = high + 0.35, high + 6.1
    wall = [(3.9, foot_), (4.7, foot_ + 0.3)] + bow((4.8, foot_ + 0.6), (5.95, foot_ + 1.9), -0.2, 8) + [(6.05, foot_ + 2.1), (6.05, top - 0.25), (5.8, top), (4.55, top), (4.35, top - 0.25), (4.35, foot_ + 1.9)]
    band = [ring(foot_ + 2.75, wide=0.4), dict(times=6, shift=0.5, lines=[[(0, foot_ + 2.75), (0, top - 1.0)]], both=False, wide=0.34)]
    battlement = turned("wall", [(0.001, foot_)] + wall + [(0.001, foot_ + 1.9)], a, veins=band)
    slots = [brick("slot", (5.2 * math.cos(t), 5.2 * math.sin(t), top - 0.4), (3.4, 1.9, 2.6), trim(a, "cutwall", 0.3), (0, 0, t)) for t in [math.radians(-90 + 60 * k) for k in range(6)]]
    fire = turned("fire", closed(bow((4.2, foot_ + 1.95), (3.6, foot_ + 3.5), 0.2) + [(0.4, top - 0.2)]), a, facets=6, look=core("fire", a.light))
    return [(0, [cut(battlement, slots), fire]), (1, [turned("drum", closed(drum), a, facets=8, veins=veins)]), (2, foot("Rook", a))]


def knight(a):
    """A stallion cut from plate, planed where a carver would leave a curve, its mane a row of blades."""
    box = lambda pts: [(x - 12, 12 - y) for x, y in pts]
    lines = [
        box([(12.2, 2.9), (11.6, 5.4), (9.6, 7.9), (6.8, 10.0), (4.4, 11.4)]), box([(9.6, 7.9), (10.4, 10.2), (12.4, 11.8)]), box([(11.6, 5.4), (14.0, 9.3), (12.4, 11.8), (13.0, 14.6), (12.0, 16.9)]),
        box([(14.3, 6.4), (15.7, 9.6), (15.4, 13.8), (14.8, 16.9)])]
    lines += [box([(3.3, 12.0), (5.2, 12.2), (6.9, 11.5)])]
    eye = laid([box([EYE[0], EYE[1]]), box([(8.7, 6.55), (9.9, 6.0)])], 0.5)
    long = laid(lines, 0.40)
    head = plate("steed", STEED, 0, star("steed", a.metal, a.grain, a.rough, a.light, sheet("steed", tuple(np.maximum(p, q) for p, q in zip(long, eye)))), RIDGES, edge=0.5)
    blades = []
    for k, blade in enumerate(MANE):
        root, tip = np.mean([blade[0], blade[3]], 0), np.mean([blade[1], blade[2]], 0)
        run = box([root + (tip - root) * 0.12, root + (tip - root) * 0.72])
        blades.append((k + 1, [plate(f"blade{k}", blade, 1.05, star(f"blade{k}", a.trim, a.grain, 0.24, a.light, sheet(f"blade{k}", laid([run], 0.42))), edge=0.35, bevel=0.5)]))
    return [(0, [head]), *blades, (6, foot("Knight", a))]


MAKE = dict(King=king, Queen=queen, Rook=rook, Bishop=bishop, Knight=knight, Pawn=pawn)


# --- the studio -------------------------------------------------------------------------------------------------

def studio(samples, pale):
    """A dark room with long windows in it, which is what a dark metal needs to be seen: it shows nothing but what
    stands round it. For a pale metal the room is turned down and black boards stand at its sides."""
    s = kiln.studio(SPAN, 0.55, samples)
    for o in [o for o in bpy.data.objects if o.type == "LIGHT"]:
        bpy.data.objects.remove(o)
    k = 0.5 if pale else 1.0

    def window(at, wide, tall, power, color):
        o = kiln.lamp(at, 1, power * k, color)
        o.data.shape, o.data.size, o.data.size_y = "RECTANGLE", wide, tall
        return o

    window((-21, -22, 12), 9, 34, 15000, "#fff4e6")
    window((24, -13, 8), 7, 36, 11000, "#e4e8fa")
    window((3, -34, 30), 26, 12, 12000, "#ffffff")
    window((-4, -36, -20), 24, 10, 2600, "#dcd6ee")
    window((-20, 15, 6), 9, 34, 21000, "#d9d2f4")
    window((20, 17, 10), 9, 34, 21000, "#e6eefa")
    window((0, 16, 27), 20, 8, 10000, "#ffffff")
    s.world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.30 if pale else 0.42
    s.cycles.max_bounces = 6
    return s


def charge(power, own):
    for amount, color, light in CHARGE:
        amount.default_value = power
        color.default_value = (*kiln.linear(light), 1) if own else (1, 1, 1, 1)


def skin(objects):
    """Everything of a layer as the camera has it, for `pack.py` to read depths from."""
    out = []
    for o in objects:
        v = np.empty(len(o.data.vertices) * 3)
        o.data.vertices.foreach_get("co", v)
        m = np.array(o.matrix_world)
        out.append(v.reshape(-1, 3) @ m[:3, :3].T + m[:3, 3])
    return np.concatenate(out).astype(np.float32)


def draw(s, path, mine, everybody):
    """One layer by itself, with everything else there to be mirrored in it and to throw its shadow."""
    for o in everybody:
        o.visible_camera = o in mine
    at = skin(mine)[:, [0, 2]]
    r = s.render
    r.use_border, r.use_crop_to_border = True, False
    (r.border_min_x, r.border_min_y), (r.border_max_x, r.border_max_y) = [np.clip((p + d) / SPAN + 0.5, 0, 1).tolist() for p, d in ((at.min(0), -0.5), (at.max(0), 0.5))]
    r.filepath = path
    bpy.ops.render.render(write_still=True)


def forge(out, name, samples):
    army = next(a for a in ARMIES if name.startswith(a))
    kind = name[len(army):]
    CHARGE.clear()
    s = studio(samples, army == "starWhite")
    groups = MAKE[kind](METALS[army])
    everybody = [o for _, objects in groups for o in objects]
    root = bpy.data.objects.new("piece", None)
    bpy.context.collection.objects.link(root)
    for run, objects in groups:
        for o in objects:
            o.parent, o["run"] = root, run
    home = f"{os.path.abspath(out)}/{name}"
    os.makedirs(home, exist_ok=True)
    root["charge"] = 1.0
    charge(1.0, True)
    bpy.ops.wm.save_as_mainfile(filepath=f"{home}/piece.blend", compress=True)
    if not samples: return
    root.location, root.rotation_euler = (0, 0, 12 - BOARD), (math.radians(TILT), 0, 0)
    bpy.context.view_layer.update()
    scene = dict(name=name, eyes=[], span=SPAN, light=1.0, vols=[], layers=[])
    lamps, sky = [o for o in bpy.data.objects if o.type == "LIGHT"], s.world.node_tree.nodes["Background"].inputs["Strength"]
    day = sky.default_value
    for n, (run, objects) in enumerate(reversed(groups)):
        np.savez(f"{home}/{n}.npz", v=skin(objects))
        scene["vols"].append(dict(id=n, file=f"{home}/{n}.npz", clear=1.0, fade=()))
        for o in lamps: o.hide_render = False
        sky.default_value = day
        charge(0.015, True)
        draw(s, f"{home}/layer{2 * n}.exr", objects, everybody)
        for o in lamps: o.hide_render = True
        sky.default_value = 0
        charge(1.5, False)
        draw(s, f"{home}/layer{2 * n + 1}.exr", objects, everybody)
        scene["layers"] += [dict(tier=0, run=run, kind=k, vols=[n]) for k in ("body", "vein")]
    json.dump(scene, open(f"{home}/scene.json", "w"), indent=1)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:]
    for name in argv[2:]:
        began = time.time()
        forge(argv[0], name, int(argv[1]))
        print(f"FORGED {name} {time.time() - began:.1f}s", flush=True)


if __name__ == "__main__":
    main()
