"""Folds the origami lanterns: every animal of `lantern_plan.py` made of printed paper with lamps inside it, and drawn
twice, once in the studio's light and once in nothing but its own.

  blender -b -P fold.py -- OUT SAMPLES name…      (no samples: the animal itself and no pictures of it)

leaves OUT/<name>/ as `forge.py` does, whose studio, camera and layers these are: a layer of kind `vein` is the light
coming through the paper, told apart from it so that the app says how brightly it burns and how far it has spread.
"""
import json
import math
import os
import sys
import time

import bpy
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.dirname(HERE)]
import forge  # noqa: E402
import kiln  # noqa: E402
from lantern_plan import *  # noqa: E402,F403

TILE = 1024


class Paper:
    """What a paper is dyed on its face and on its reverse, the ink printed on the face and in which pattern, how wide a
    repeat of it is, and whether the ink is metal."""

    def __init__(self, dye, back, ink, print_, repeat, shine=0.0):
        self.dye, self.back, self.ink, self.print, self.repeat, self.shine = dye, back, ink, print_, repeat, shine


# --- the prints, each an old pattern nobody owns ------------------------------------------------------------------

def grid(): return np.meshgrid((np.arange(TILE) + 0.5) / TILE, (np.arange(TILE) + 0.5) / TILE)


def inked(far, wide): return np.clip((wide - far) / 0.006 + 0.5, 0, 1)


def waves():
    """Seigaiha: rows of scales, each three rings, every row laid over the one behind it."""
    x, y = grid()
    out, done = np.zeros_like(x), np.zeros(x.shape, bool)
    for row in range(-1, 6):
        cy = row * 0.25
        for col in range(-1, 4):
            cx = col * 0.5 + (0.25 if row % 2 else 0)
            r = np.hypot(x - cx, (y - cy) * 1.0)
            mine = (r < 0.25) & ~done
            lines = np.max([inked(np.abs(r - k), 0.007) for k in (0.238, 0.168, 0.098)], 0)
            out[mine], done = lines[mine], done | mine
    return out


def leaves():
    """Asanoha: the hemp leaf, a net of triangles with each cut in three from its middle."""
    x, y = grid()
    h = math.sqrt(3) / 2
    far = np.full(x.shape, 9.0)
    x, y = x * 2, y * 2 * h * 2 / (2 * h)
    y = y * h

    def seg(ax, ay, bx, by):
        qx, qy = bx - ax, by - ay
        t = np.clip(((x - ax) * qx + (y - ay) * qy) / (qx * qx + qy * qy), 0, 1)
        return np.hypot(x - ax - t * qx, y - ay - t * qy)

    for row in range(-1, 4):
        for col in range(-2, 4):
            ox, oy = col + (0.5 if row % 2 else 0), row * h
            up = [(ox, oy), (ox + 1, oy), (ox + 0.5, oy + h)]
            down = [(ox + 0.5, oy + h), (ox + 1.5, oy + h), (ox + 1, oy)]
            for t in (up, down):
                mx, my = sum(p[0] for p in t) / 3, sum(p[1] for p in t) / 3
                for a, b in zip(t, t[1:] + t[:1]): far = np.minimum(far, seg(*a, *b))
                for a in t: far = np.minimum(far, seg(*a, mx, my))
    return inked(far / 2, 0.006)


def rings():
    """Shippo: circles, each cut in four by the ones round it."""
    x, y = grid()
    far = np.full(x.shape, 9.0)
    for i in range(-2, 7):
        for j in range(-2, 7):
            if (i + j) % 2 == 0:
                far = np.minimum(far, np.abs(np.hypot(x - i * 0.25, y - j * 0.25) - 0.25))
    return inked(far, 0.007)


def flakes():
    """Gold leaf torn small and strewn over the paper."""
    x, y = grid()
    rng, out = np.random.default_rng(7), np.zeros_like(x)
    for _ in range(90):
        cx, cy, size, turn = *rng.random(2), 0.004 + 0.016 * rng.random() ** 3, rng.random() * 6.28
        dx, dy = (x - cx + 0.5) % 1 - 0.5, (y - cy + 0.5) % 1 - 0.5
        a = np.arctan2(dy, dx) + turn
        edge = size * (1 + 0.35 * np.sign(np.sin(a * 2.5)) * np.abs(np.sin(a * 2.5)) ** 0.5)
        out = np.maximum(out, np.clip((edge - np.hypot(dx, dy)) / 0.0015 + 0.5, 0, 1))
    return out


PAPERS = {
    "indigo": Paper("#34379a", "#cfd0f0", "#b9b4f2", waves, 3.6),
    "snow": Paper("#efe9dd", "#d8a94e", "#c39a4a", flakes, 6.0, shine=1.0),
    "rose": Paper("#b3264f", "#f6d3d2", "#f3a9b4", leaves, 3.6),
    "fern": Paper("#1f7a4d", "#d3ecd0", "#a9e0b4", rings, 3.0),
}


# --- the paper ----------------------------------------------------------------------------------------------------

def printed(name, ink):
    im = bpy.data.images.new(name, TILE, TILE, alpha=False, float_buffer=True, is_data=True)
    full = np.ones((TILE, TILE, 4), np.float32)
    full[..., :3] = ink.astype(np.float32)[..., None]
    im.pixels.foreach_set(full.ravel())
    im.pack()
    return im


def sheet_of(paper, light, lamps):
    """The paper: dyed fibres with the print on them, worn pale along a fold, letting some of the room through it and
    all of the lamps, whose light every facet has as much of as it is near one and turned to it."""
    m = bpy.data.materials.new("paper")
    m.use_nodes = True
    t, L = m.node_tree, m.node_tree.links
    b = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")
    N = lambda kind, **kw: forge._node(t, kind, **kw)

    def math_(op, a, c=None, d=None):
        n = N("ShaderNodeMath", operation=op)
        for i, v in enumerate((a, c, d)):
            if v is None: continue
            if isinstance(v, (int, float)): n.inputs[i].default_value = v
            else: L.new(v, n.inputs[i])
        return n.outputs[0]

    def mixed(share, one, two):
        n = N("ShaderNodeMix", data_type="RGBA")
        L.new(share, n.inputs["Factor"])
        for i, v in ((6, one), (7, two)):
            if isinstance(v, tuple): n.inputs[i].default_value = (*v, 1)
            else: L.new(v, n.inputs[i])
        return n.outputs[2]

    back = N("ShaderNodeAttribute", attribute_name="back").outputs["Fac"]
    where = N("ShaderNodeTexCoord").outputs["Object"]
    dye, ink = kiln.linear(paper.dye), kiln.linear(paper.ink)
    pulp = N("ShaderNodeTexNoise", Scale=1.1, Detail=6.0, Roughness=0.62)
    L.new(where, pulp.inputs["Vector"])
    threads = N("ShaderNodeTexNoise", Scale=2.2, Detail=3.0, Distortion=2.6)
    L.new(where, threads.inputs["Vector"])
    hair = math_("SUBTRACT", 1.0, math_("MULTIPLY", math_("ABSOLUTE", math_("SUBTRACT", threads.outputs[0], 0.5)), 46.0))
    hair = math_("MAXIMUM", hair, 0.0)
    cloud = N("ShaderNodeMapRange")
    cloud.inputs["From Min"].default_value, cloud.inputs["From Max"].default_value = 0.3, 0.7
    L.new(pulp.outputs[0], cloud.inputs["Value"])
    base = mixed(cloud.outputs[0], tuple(c * 0.80 for c in dye), tuple(min(1, c * 1.12 + 0.006) for c in dye))
    base = mixed(math_("MULTIPLY", hair, 0.22), base, tuple(min(1, c * 1.6 + 0.05) for c in dye))
    picture = N("ShaderNodeTexImage", interpolation="Cubic", extension="REPEAT")
    picture.image = printed("print", paper.print())
    L.new(N("ShaderNodeUVMap", uv_map="print").outputs[0], picture.inputs[0])
    print_ = math_("MULTIPLY", picture.outputs["Color"], math_("SUBTRACT", 1.0, back))
    other = kiln.linear(paper.back)
    base = mixed(back, base, mixed(cloud.outputs[0], tuple(c * 0.86 for c in other), tuple(other)))
    base = mixed(math_("MULTIPLY", print_, 0.34 if not paper.shine else 0.9), base, tuple(ink))
    worn = N("ShaderNodeBevel", samples=8)
    worn.inputs["Radius"].default_value = 0.11
    plain = N("ShaderNodeNewGeometry")
    edge = N("ShaderNodeVectorMath", operation="DOT_PRODUCT")
    L.new(worn.outputs[0], edge.inputs[0]), L.new(plain.outputs["Normal"], edge.inputs[1])
    crease = N("ShaderNodeMapRange")
    crease.inputs["From Min"].default_value, crease.inputs["From Max"].default_value = 0.998, 0.965
    L.new(edge.outputs["Value"], crease.inputs["Value"])
    base = mixed(math_("MULTIPLY", crease.outputs[0], 0.55), base, tuple(min(1, c * 1.7 + 0.12) for c in dye))
    L.new(base, b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.62
    b.inputs["Sheen Weight"].default_value, b.inputs["Sheen Roughness"].default_value = 0.25, 0.5
    if paper.shine:
        L.new(math_("MULTIPLY", print_, paper.shine), b.inputs["Metallic"])
        rough = N("ShaderNodeMix", data_type="FLOAT")
        rough.inputs[2].default_value, rough.inputs[3].default_value = 0.62, 0.28
        L.new(print_, rough.inputs["Factor"]), L.new(rough.outputs[0], b.inputs["Roughness"])
    lift = N("ShaderNodeBump")
    lift.inputs["Strength"].default_value, lift.inputs["Distance"].default_value = 0.22, 0.05
    L.new(math_("ADD", pulp.outputs[0], math_("MULTIPLY", hair, 0.5)), lift.inputs["Height"]), L.new(worn.outputs[0], lift.inputs["Normal"]), L.new(lift.outputs[0], b.inputs["Normal"])

    turn = N("ShaderNodeVectorTransform", vector_type="NORMAL", convert_from="WORLD", convert_to="OBJECT")
    L.new(plain.outputs["True Normal"], turn.inputs[0])
    lit = None
    for at, power, reach in lamps:
        to = N("ShaderNodeVectorMath", operation="SUBTRACT")
        to.inputs[0].default_value = at
        L.new(where, to.inputs[1])
        long, way = N("ShaderNodeVectorMath", operation="LENGTH"), N("ShaderNodeVectorMath", operation="NORMALIZE")
        L.new(to.outputs[0], long.inputs[0]), L.new(to.outputs[0], way.inputs[0])
        dot = N("ShaderNodeVectorMath", operation="DOT_PRODUCT")
        L.new(way.outputs[0], dot.inputs[0]), L.new(turn.outputs[0], dot.inputs[1])
        off = math_("DIVIDE", long.outputs["Value"], reach)
        near = math_("DIVIDE", power, math_("ADD", 1.0, math_("MULTIPLY", off, off)))
        one = math_("MULTIPLY", near, math_("ADD", 0.22, math_("MULTIPLY", math_("ABSOLUTE", dot.outputs["Value"]), 0.78)))
        lit = one if lit is None else math_("ADD", lit, one)
    lit = math_("DIVIDE", lit, math_("ADD", 1.0, math_("MULTIPLY", lit, 0.55)))
    tone = N("ShaderNodeAttribute", attribute_name="tone")
    lit = math_("MULTIPLY", lit, math_("MULTIPLY", tone.outputs["Fac"], math_("ADD", 1.0, math_("MULTIPLY", back, 0.30))))
    lit = math_("MULTIPLY", lit, math_("ADD", 0.80, math_("MULTIPLY", cloud.outputs[0], 0.30)))
    lit = math_("MULTIPLY", lit, math_("SUBTRACT", 1.0, math_("MULTIPLY", hair, 0.16)))
    lit = math_("MULTIPLY", lit, math_("SUBTRACT", 1.0, math_("MULTIPLY", print_, 0.26 if not paper.shine else 0.6)))
    lit = math_("MULTIPLY", lit, math_("SUBTRACT", 1.0, math_("MULTIPLY", crease.outputs[0], 0.42)))
    forge.glow(t, b, light, lit)
    through = N("ShaderNodeBsdfTranslucent")
    L.new(base, through.inputs["Color"])
    both_ = N("ShaderNodeMixShader")
    both_.inputs[0].default_value = 0.22
    out = next(n for n in t.nodes if n.type == "OUTPUT_MATERIAL")
    L.new(b.outputs[0], both_.inputs[1]), L.new(through.outputs[0], both_.inputs[2]), L.new(both_.outputs[0], out.inputs["Surface"])
    return m


def laid(name, sheet, look, repeat, rng):
    """One part as a mesh, its print laid on every facet along the longest fold of it, as it comes to lie on folded paper."""
    me = bpy.data.meshes.new(name)
    me.from_pydata(sheet.corners, [], sheet.faces)
    me.update()
    v, uv = np.array(sheet.corners), np.zeros((len(me.loops), 2), np.float32)
    for p in me.polygons:
        ids = list(p.vertices)
        q = v[ids]
        sides = [q[(i + 1) % 3] - q[i] for i in range(3)]
        along = max(sides, key=lambda s: float(s @ s))
        along = along / max(1e-6, np.linalg.norm(along))
        if along[2] < 0: along = -along
        across = np.cross(np.array(p.normal), along)
        for k, i in enumerate(p.loop_indices):
            uv[i] = q[k] @ across / repeat, q[k] @ along / repeat
    me.uv_layers.new(name="print").data.foreach_set("uv", uv.ravel())
    tone = me.attributes.new("tone", "FLOAT", "FACE")
    tone.data.foreach_set("value", rng.uniform(0.70, 1.14, len(me.polygons)).astype(np.float32))
    me.attributes.new("back", "FLOAT", "FACE").data.foreach_set("value", np.array(sheet.pale, np.float32))
    me.materials.append(look)
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    return o


def studio(samples, pale):
    """One window high on the left and little else, so that every facet is a tone of its own, and a cool light behind for
    the edges and for what comes through the paper."""
    s = kiln.studio(SPAN, 0.55, samples)
    for o in [o for o in bpy.data.objects if o.type == "LIGHT"]: bpy.data.objects.remove(o)
    k = 0.62 if pale else 1.0
    kiln.lamp((-20, -20, 22), 7, 21000 * k, "#fff0dc")
    kiln.lamp((22, -20, 4), 14, 5600 * k, "#a9b8ff")
    kiln.lamp((14, 20, 18), 9, 15000 * k, "#cfdcff")
    kiln.lamp((-20, 16, 4), 9, 7000 * k, "#ffc9e2")
    s.world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.20 * k
    s.cycles.max_bounces = 6
    return s


def fold(out, name, samples):
    paper = next(p for p in PAPERS if name.startswith(p))
    kind = name[len(paper):]
    forge.CHARGE.clear()
    s = studio(samples, paper == "snow")
    look = sheet_of(PAPERS[paper], LIGHT[paper], lit(kind))
    rng = np.random.default_rng(3)
    groups = [(run, laid(part, sheet, look, PAPERS[paper].repeat, rng)) for run, (part, sheet) in enumerate(stood(kind))]
    everybody = [o for _, o in groups]
    root = bpy.data.objects.new("piece", None)
    bpy.context.collection.objects.link(root)
    for run, o in groups: o.parent, o["run"] = root, run
    home = f"{os.path.abspath(out)}/{name}"
    os.makedirs(home, exist_ok=True)
    root["charge"] = 1.0
    forge.charge(1.0, True)
    bpy.ops.wm.save_as_mainfile(filepath=f"{home}/piece.blend", compress=True)
    if not samples: return
    root.location, root.rotation_euler = (0, 0, 12 - GROUND), (math.radians(TILT), 0, 0)
    bpy.context.view_layer.update()
    scene = dict(name=name, eyes=[], span=SPAN, light=1.0, vols=[], layers=[])
    lamps, sky = [o for o in bpy.data.objects if o.type == "LIGHT"], s.world.node_tree.nodes["Background"].inputs["Strength"]
    day = sky.default_value
    for n, (run, o) in enumerate(reversed(groups)):
        np.savez(f"{home}/{n}.npz", v=forge.skin([o]))
        scene["vols"].append(dict(id=n, file=f"{home}/{n}.npz", clear=1.0, fade=()))
        for lamp in lamps: lamp.hide_render = False
        sky.default_value = day
        forge.charge(0.02, True)
        forge.draw(s, f"{home}/layer{2 * n}.exr", [o], everybody)
        for lamp in lamps: lamp.hide_render = True
        sky.default_value = 0
        forge.charge(1.0, False)
        forge.draw(s, f"{home}/layer{2 * n + 1}.exr", [o], everybody)
        scene["layers"] += [dict(tier=0, run=run, kind=k, vols=[n]) for k in ("body", "vein")]
    json.dump(scene, open(f"{home}/scene.json", "w"), indent=1)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:]
    for name in argv[2:]:
        began = time.time()
        fold(argv[0], name, int(argv[1]))
        print(f"FOLDED {name} {time.time() - began:.1f}s", flush=True)


if __name__ == "__main__":
    main()
