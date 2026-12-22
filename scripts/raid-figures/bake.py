import bpy, sys, os, math, numpy as np, mathutils, time, bmesh

name, src, out = sys.argv[sys.argv.index("--") + 1 :][:3]
SIZE = int(os.environ.get("BAKE_SIZE", "2048"))
t0 = time.time()


def say(*a):
    print("BAKE", name, round(time.time() - t0, 1), *a, flush=True)


bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.engine = "CYCLES"
p = bpy.context.preferences.addons["cycles"].preferences
for kind in ("OPTIX", "CUDA"):
    try:
        p.compute_device_type = kind
        p.get_devices()
        got = [d for d in p.devices if d.type == kind]
        if got:
            for d in p.devices:
                d.use = d.type == kind
            sc.cycles.device = "GPU"
            break
    except Exception as e:
        say("device", kind, e)
say("device", sc.cycles.device)


def load(path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    obs = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    o = obs[0]
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return o


FACES = int(os.environ.get("BAKE_FACES", "18000"))
paint = load(os.path.join(src, name + ".glb"))
hi = load(os.path.join(src, name + "_hi.glb"))
paint.name = "paint"
hi.name = "hi"
k = np.load(out.replace(".npz", "_skin.npz"))
V, T = k["V"], k["T"]
V = np.stack([V[:, 0], -V[:, 2], V[:, 1]], 1)
me = bpy.data.meshes.new("skin")
me.vertices.add(len(V))
me.vertices.foreach_set("co", V.astype(np.float32).ravel())
me.loops.add(T.size)
me.loops.foreach_set("vertex_index", T.astype(np.int32).ravel())
me.polygons.add(len(T))
me.polygons.foreach_set("loop_start", np.arange(0, T.size, 3, dtype=np.int32))
me.update()
me.validate()
skin = bpy.data.objects.new("skin", me)
sc.collection.objects.link(skin)
low = skin.copy()
low.data = me.copy()
low.name = "low"
sc.collection.objects.link(low)
bpy.ops.object.select_all(action="DESELECT")
low.select_set(True)
bpy.context.view_layer.objects.active = low
d = low.modifiers.new("d", "DECIMATE")
d.ratio = FACES / len(T)
d.use_collapse_triangulate = True
bpy.ops.object.modifier_apply(modifier="d")
bm = bmesh.new()
bm.from_mesh(low.data)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-6)
bmesh.ops.triangulate(bm, faces=bm.faces)
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
bm.to_mesh(low.data)
bm.free()
vol = sum(
    low.data.vertices[p.vertices[0]].co.dot(low.data.vertices[p.vertices[1]].co.cross(low.data.vertices[p.vertices[2]].co)) for p in low.data.polygons
)
if vol < 0:
    say("turned")
    for m in (low, skin):
        m.data.flip_normals()
say("low", len(low.data.vertices), len(low.data.polygons), "hi", len(hi.data.polygons), "skin", len(skin.data.polygons))
for m in (low, hi, skin, paint):
    for poly in m.data.polygons:
        poly.use_smooth = True
old = paint.data.uv_layers[0].name
sys.path.append(os.path.join(os.path.dirname(os.path.abspath(__file__)), "pyb"))
import xatlas

low.data.calc_loop_triangles()
n = len(low.data.vertices)
V = np.empty(n * 3, np.float32)
low.data.vertices.foreach_get("co", V)
V = V.reshape(-1, 3)
N = np.empty(n * 3, np.float32)
low.data.vertices.foreach_get("normal", N)
N = N.reshape(-1, 3)
F = np.empty(len(low.data.loops), np.int32)
low.data.loops.foreach_get("vertex_index", F)
F = F.reshape(-1, 3)
co = xatlas.ChartOptions()
co.max_cost = float(os.environ.get("BAKE_COST", "7"))
co.max_iterations = 4
co.normal_deviation_weight = 1.6
co.roundness_weight = 0.02
co.straightness_weight = 4
at = xatlas.Atlas()
at.add_mesh(V, F.astype(np.uint32), N)
po = xatlas.PackOptions()
po.resolution = 2048
po.padding = 2
at.generate(co, po)
vm, ix, uv = at[0]
uv = uv * np.array([at.width, at.height], np.float32)
uv = np.ascontiguousarray(uv, np.float32)
ix = ix.astype(np.int64)
par = np.arange(len(uv))


def root(x):
    while par[x] != x:
        par[x] = par[par[x]]
        x = par[x]
    return x


for a, b, c in ix:
    a, b, c = root(a), root(b), root(c)
    par[b] = a
    par[root(c)] = a
ids = np.array([root(x) for x in range(len(uv))])
chart = ids[ix[:, 0]]
P = V[vm]
fn = np.cross(P[ix[:, 1]] - P[ix[:, 0]], P[ix[:, 2]] - P[ix[:, 0]])
area = np.linalg.norm(fn, axis=1) * 0.5
fn /= np.maximum(area[:, None] * 2, 1e-12)
views = np.array(
    [
        (math.sin(math.radians(a)) * math.cos(math.radians(e)), -math.cos(math.radians(a)) * math.cos(math.radians(e)), math.sin(math.radians(e)))
        for a in (-50, -25, 0, 25, 50)
        for e in (0, 16)
    ]
)
see = (fn @ views.T).max(1)
for c in np.unique(chart):
    m = chart == c
    w = area[m]
    k = float((see[m] * w).sum() / max(w.sum(), 1e-9))
    k = min(1, max(0, (k + 0.1) / 0.55))
    k = k * k * (3 - 2 * k)
    v = ids == c
    mid = uv[v].mean(0)
    uv[v] = (uv[v] - mid) * (0.5 + 0.5 * k) + mid
at2 = xatlas.Atlas()
at2.add_uv_mesh(np.ascontiguousarray(uv, np.float32), ix.astype(np.uint32))
po = xatlas.PackOptions()
po.resolution = 2048
po.padding = 5
po.rotate_charts = True
po.bruteForce = False
po.texels_per_unit = 0
at2.generate(xatlas.ChartOptions(), po)
vm2, ix2, uv2 = at2[0]
say("charts", len(np.unique(chart)), "used", round(at2.utilization, 3), "atlas", at2.width, at2.height, "count", at2.atlas_count, "corners", len(uv2))
new = low.data.uv_layers.new(name="new").name
low.data.uv_layers[new].data.foreach_set("uv", uv2[ix2.reshape(-1)].astype(np.float32).ravel())
low.data.uv_layers.active = low.data.uv_layers[new]
src_mat = paint.data.materials[0]
tex = {}
for n in src_mat.node_tree.nodes:
    if n.type == "TEX_IMAGE":
        for l in n.outputs[0].links:
            tex.setdefault(l.to_socket.name if l.to_node.type != "SEPARATE_COLOR" else "MR", n.image)
say("textures", {k: v.name for k, v in tex.items()})


def flat(node):
    m = bpy.data.materials.new("bake")
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    o = t.nodes.new("ShaderNodeOutputMaterial")
    e = t.nodes.new("ShaderNodeEmission")
    t.links.new(e.outputs[0], o.inputs[0])
    node(t, e.inputs[0])
    return m


def image_node(img, space):
    def f(t, sock):
        i = t.nodes.new("ShaderNodeTexImage")
        i.image = img
        img.colorspace_settings.name = space
        i.interpolation = "Cubic"
        u = t.nodes.new("ShaderNodeUVMap")
        u.uv_map = old
        t.links.new(u.outputs[0], i.inputs[0])
        t.links.new(i.outputs[0], sock)

    return f


def geo(which):
    def f(t, sock):
        g = t.nodes.new("ShaderNodeNewGeometry")
        t.links.new(g.outputs[which], sock)

    return f


def bake(kind, mat, size=SIZE, samples=1, selected=None, **kw):
    img = bpy.data.images.new("t", size, size, alpha=True, float_buffer=True, is_data=True)
    img.generated_color = (0, 0, 0, 0)
    low.data.materials.clear()
    low.data.materials.append(mat)
    t = mat.node_tree
    n = t.nodes.new("ShaderNodeTexImage")
    n.image = img
    n.select = True
    t.nodes.active = n
    bpy.ops.object.select_all(action="DESELECT")
    for o in (hi, skin, paint):
        o.hide_render = o is not selected
    if selected is not None:
        selected.select_set(True)
    low.select_set(True)
    bpy.context.view_layer.objects.active = low
    low.data.uv_layers.active = low.data.uv_layers[new]
    low.data.uv_layers[new].active_render = True
    sc.cycles.samples = samples
    sc.cycles.use_denoising = False
    bpy.ops.object.bake(type=kind, use_clear=True, margin=0, uv_layer=new, use_selected_to_active=selected is not None, **kw)
    a = np.empty(size * size * 4, np.float32)
    img.pixels.foreach_get(a)
    bpy.data.images.remove(img)
    return a.reshape(size, size, 4)


sc.render.bake.use_selected_to_active = False
span = max(low.dimensions)
gray = lambda t, s: setattr(s, "default_value", (1, 1, 1, 1))
maps = {}
pos = bake("EMIT", flat(geo("Position")))
maps["pos"] = pos[..., :3]
maps["cover"] = pos[..., 3] > 0.5
say("position")
maps["geo"] = bake("EMIT", flat(geo("Normal")))[..., :3]
near = dict(cage_extrusion=0.016 * span, max_ray_distance=0.05 * span)


def coat(image, space="Non-Color"):
    m = flat(image_node(image, space))
    paint.data.materials.clear()
    paint.data.materials.append(m)
    return bake("EMIT", flat(gray), selected=paint, **near)


c = coat(tex["Base Color"])
maps["color"] = c[..., :3]
maps["colored"] = c[..., 3] > 0.5
say("colour")
if "MR" in tex:
    maps["mr"] = coat(tex["MR"])[..., :3]


def face(o, **k):
    a = bake("NORMAL", flat(gray), selected=o, normal_space="OBJECT", samples=4, **k)
    return a[..., :3] * 2 - 1, a[..., 3] > 0.5


n0, _ = face(None)
n1, h1 = face(skin, cage_extrusion=0.010 * span, max_ray_distance=0.04 * span)
n2, h2 = face(hi, cage_extrusion=0.014 * span, max_ray_distance=0.05 * span)


def unit(a):
    return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-6)


n0, n1, n2 = unit(n0), unit(n1), unit(n2)
g = unit(maps["geo"])
n1 = np.where((h1 & ((n1 * g).sum(-1) > 0.05))[..., None], n1, n0)
fine = h2 & ((n2 * g).sum(-1) > 0.05) & ((n2 * n1).sum(-1) > 0.25)
maps["normal"] = np.where(fine[..., None], n2, n1)
say("normals fine", round(float(fine[maps["cover"]].mean()), 3))
w = bpy.data.worlds.new("w")
sc.world = w
w.light_settings.distance = 0.35 * span
maps["ao"] = bake("AO", flat(gray), samples=64, selected=skin, cage_extrusion=0.006 * span, max_ray_distance=0.02 * span)[..., 0]
say("occlusion")
np.savez(out, **maps)
me = low.data
me.calc_loop_triangles()
V = np.empty(len(me.vertices) * 3, np.float32)
me.vertices.foreach_get("co", V)
V = V.reshape(-1, 3)
N = np.empty(len(me.vertices) * 3, np.float32)
me.vertices.foreach_get("normal", N)
N = N.reshape(-1, 3)
T = np.empty(len(me.loop_triangles) * 3, np.int32)
me.loop_triangles.foreach_get("loops", T)
T = T.reshape(-1, 3)
L = np.empty(len(me.loops), np.int32)
me.loops.foreach_get("vertex_index", L)
U = np.empty(len(me.loops) * 2, np.float32)
me.uv_layers[new].data.foreach_get("uv", U)
U = U.reshape(-1, 2)
np.savez(out.replace(".npz", "_mesh.npz"), V=V, N=N, T=T, L=L, U=U)
say("done cover", round(float(maps["cover"].mean()), 3))
