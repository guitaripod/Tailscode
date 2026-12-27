"""Builds the lake every Tailscode picture stands on, a real place in metres, and saves it as one Blender file.

  LAKE=FOLDER blender -b -P world.py -- LEFT RIGHT

Only what lies between LEFT and RIGHT, in degrees from north, is built: a picture never sees more, and a whole ring would
fill the memory of the computer. The page's lake is -58 to 58, and takes 14 GB to build.

The eye is at the middle of the lake, 1.7 m over the water, and looks north (+Y). Woods stand all round it. FOLDER holds
what `parts.py` fetched, and the world is saved there as `world.blend`.
"""
import math
import os
import sys

import bpy
import numpy as np

LAKE = os.path.abspath(os.environ["LAKE"])
EYE = 1.7
SEED = 7


def grain(points, scale, seed):
    """Smooth noise between -1 and 1 at `points`, one bump every `scale` metres."""
    rng = np.random.default_rng(seed)
    table = rng.permutation(4096)
    ways = rng.uniform(0, 2 * np.pi, 4096)
    at = points / scale
    cell = np.floor(at).astype(np.int64)
    part = at - cell
    ease = part * part * part * (part * (part * 6 - 15) + 10)

    def corner(i, j):
        pick = table[(cell[..., 0] + i + table[(cell[..., 1] + j) & 4095]) & 4095]
        way = ways[pick]
        return np.cos(way) * (part[..., 0] - i) + np.sin(way) * (part[..., 1] - j)

    low = corner(0, 0) * (1 - ease[..., 0]) + corner(1, 0) * ease[..., 0]
    high = corner(0, 1) * (1 - ease[..., 0]) + corner(1, 1) * ease[..., 0]
    return 1.6 * (low * (1 - ease[..., 1]) + high * ease[..., 1])


def layered(points, scale, seed, layers=5, rough=0.5):
    return sum(rough ** k * grain(points, scale / 2 ** k, seed + k) for k in range(layers))


def bump(turn, at, wide):
    """How near `turn` is to `at` degrees round the ring, one at it and nothing `wide` degrees away."""
    off = (turn - at + 180) % 360 - 180
    return np.exp(-(off / wide) ** 2 * 2.2)


POINTS = ((13.5, 5.5, 111), (-44, 12, 128), (47, 11, 122), (86, 10, 132), (128, 12, 118), (176, 14, 128), (222, 10, 122), (268, 12, 134), (-66, 9, 142))


def shore(turn):
    """How far away the water ends in every direction, in degrees from north, east being 90."""
    round_ = np.stack([np.cos(np.radians(turn)), np.sin(np.radians(turn))], -1)
    far = 252 + 36 * grain(round_ * 1.9, 1.0, SEED + 40) + 9 * grain(round_ * 11, 1.0, SEED + 41) + 2.2 * grain(round_ * 60, 1.0, SEED + 42)
    for at, wide, near in POINTS: far = far + (near - far) * bump(turn, at, wide)
    return far + 1.1 * grain(round_ * 90, 1.0, SEED + 43)


CABIN = (13.5, 121.0)
FRONT = 117.0


NEIGHBOURS = (-14.0, -4.0, 5.2, 20.6, 33.0)


def spot(turn, far): return far * math.sin(math.radians(turn)), far * math.cos(math.radians(turn))


def cabins():
    """Where every cabin stands, the one with the desk first: its direction, how far away it is and how large."""
    return [(*CABIN, 1.0), *((turn, float(shore(np.array([turn]))[0]) + 9.0, 1.12) for turn in NEIGHBOURS)]


class Range:
    """Real mountains, measured, stood behind the lake: which way they are seen from, and where old snow would lie on them."""

    STEP, EAST, NORTH, FACING, TALL = 6.86, 4599.0, 9224.0, 237.0, 1.6

    def __init__(self):
        self.high = np.load(os.path.join(LAKE, "range.npy")).astype(np.float32)
        gy, gx = np.gradient(self.high, self.STEP)
        slope = np.degrees(np.arctan(np.hypot(gx, gy)))
        hollow = self.blurred(self.high, 6) - self.high
        shaded = gy / np.maximum(np.hypot(gx, gy), 0.05)
        rest = np.clip((2.02 - slope / 27.0) + 0.10 * hollow + 0.18 * shaded, 0, 1)
        self.snow = (rest * np.clip((self.high - 2280) / 420, 0, 1)).astype(np.float32)
        self.base = float(self.sample(self.high, np.zeros((1, 2)))[0]) - 6

    @staticmethod
    def blurred(a, reach):
        for axis in (0, 1):
            pad = [(reach + 1, reach) if k == axis else (0, 0) for k in (0, 1)]
            run = np.cumsum(np.pad(a.astype(np.float64), pad, mode="edge"), axis)
            many = a.shape[axis]
            a = (np.take(run, np.arange(2 * reach + 1, 2 * reach + 1 + many), axis) - np.take(run, np.arange(many), axis)) / (2 * reach + 1)
        return a

    def sample(self, table, points):
        """`table` at `points` in the world, eased between its own places."""
        turn = math.radians(self.FACING)
        east = self.EAST + points[..., 0] * math.cos(turn) + points[..., 1] * math.sin(turn)
        north = self.NORTH - points[..., 0] * math.sin(turn) + points[..., 1] * math.cos(turn)
        h, w = table.shape
        x, y = np.clip(w / 2 + east / self.STEP, 1, w - 3.001), np.clip(h / 2 - north / self.STEP, 1, h - 3.001)
        i, j = np.floor(y).astype(np.int64), np.floor(x).astype(np.int64)
        shares = []
        for part in (y - i, x - j):
            p2, p3 = part * part, part ** 3
            shares.append((-0.5 * p3 + p2 - 0.5 * part, 1.5 * p3 - 2.5 * p2 + 1, -1.5 * p3 + 2 * p2 + 0.5 * part, 0.5 * p3 - 0.5 * p2))
        return sum(shares[0][a] * shares[1][b] * table[i + a - 1, j + b - 1] for a in range(4) for b in range(4))

    def rise(self, points):
        """How far over the lake the mountains stand at `points`."""
        return (self.sample(self.high, points) - self.base) * self.TALL


RANGE = Range()


def ground(points):
    """How high the land is at `points`, under nought where the lake is."""
    far = np.hypot(points[..., 0], points[..., 1])
    turn = np.degrees(np.arctan2(points[..., 0], points[..., 1]))
    dry = far - shore(turn)
    bank = np.where(dry < 0, dry * 0.18, 0.55 * (1 - np.exp(-np.maximum(dry, 0) / 3.0)))
    knolls = 2.6 * layered(points, 70, SEED + 3) * np.clip(dry / 40, 0, 1)
    woods = 9 * np.clip((dry - 8) / 260, 0, None) ** 1.1 + knolls
    hills = 105 * np.clip((far - 520) / 1500, 0, 1) ** 1.25 * (0.9 + 1.0 * layered(points, 820, SEED + 11, 5, 0.5))
    high = bank + np.maximum(woods, 0) + np.maximum(hills, 0)
    behind = np.clip((far - 2500) / 1500, 0, 1)
    if behind.max() > 0:
        behind = behind * behind * (3 - 2 * behind)
        broken = 16 * layered(points, 46, SEED + 90, 4, 0.55) * np.clip((RANGE.rise(points) - 700) / 500, 0, 1)
        high = high * (1 - behind) + (RANGE.rise(points) + broken) * behind
    for turn_, far_, _ in cabins():
        cx, cy = spot(turn_, far_)
        near = np.exp(-(np.hypot(points[..., 0] - cx, points[..., 1] - cy) / 9.5) ** 4) * np.clip(dry / 5.0, 0, 1) ** 0.6
        high = high * (1 - near) + (1.0 + 0.16 * grain(points, 2.6, SEED + 60)) * near
    return np.where(dry > 0, high, bank)


def material(name, colour, rough=0.9):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value, b.inputs["Roughness"].default_value, b.inputs["Specular IOR Level"].default_value = (*colour, 1), rough, 0.04
    return m, b


def soil():
    """The floor of the wood near by, a far wood's own dark green farther off, and on the mountains bare rock and old snow
    where it can lie."""
    m, b = material("soil", (0.03, 0.028, 0.016))
    tree, join, make = m.node_tree, m.node_tree.links.new, m.node_tree.nodes.new
    geometry = make("ShaderNodeNewGeometry")
    place = geometry.outputs["Position"]

    def noise(scale, detail=8, rough=0.55):
        node = make("ShaderNodeTexNoise")
        node.inputs["Scale"].default_value, node.inputs["Detail"].default_value, node.inputs["Roughness"].default_value = scale, detail, rough
        join(place, node.inputs["Vector"])
        return node.outputs[0]

    def ranged(value, low, high):
        node = make("ShaderNodeMapRange")
        node.interpolation_type = "SMOOTHSTEP"
        node.inputs["From Min"].default_value, node.inputs["From Max"].default_value = low, high
        join(value, node.inputs["Value"])
        return node.outputs[0]

    def blend(share, one, other):
        node = make("ShaderNodeMix")
        node.data_type = "RGBA"
        join(share, node.inputs[0])
        for socket, value in ((node.inputs[6], one), (node.inputs[7], other)):
            if isinstance(value, tuple): socket.default_value = (*value, 1)
            else: join(value, socket)
        return node.outputs[2]

    def sums(how, one, other):
        node = make("ShaderNodeMath")
        node.operation = how
        for socket, value in zip(node.inputs, (one, other)):
            if isinstance(value, (int, float)): socket.default_value = value
            else: join(value, socket)
        return node.outputs[0]

    split, facing, away = make("ShaderNodeSeparateXYZ"), make("ShaderNodeSeparateXYZ"), make("ShaderNodeVectorMath")
    away.operation = "LENGTH"
    join(place, split.inputs[0]), join(geometry.outputs["Normal"], facing.inputs[0]), join(place, away.inputs[0])
    floor = blend(ranged(noise(1.6, 10, 0.7), 0.35, 0.65), (0.030, 0.021, 0.012), (0.016, 0.026, 0.009))
    wood = blend(ranged(noise(0.05, 10, 0.7), 0.35, 0.65), (0.004, 0.009, 0.005), (0.010, 0.018, 0.008))
    rock = blend(ranged(noise(0.012, 14, 0.75), 0.3, 0.7), (0.030, 0.029, 0.030), (0.105, 0.098, 0.092))
    ragged = sums("MULTIPLY", sums("SUBTRACT", noise(0.006, 12, 0.66), 0.5), 420)
    lifted = sums("SUBTRACT", sums("ADD", split.outputs["Z"], ragged), sums("MULTIPLY", sums("SUBTRACT", 1.0, facing.outputs["Z"]), 520))
    high = blend(ranged(lifted, 470, 640), wood, rock)
    lying = make("ShaderNodeAttribute")
    lying.attribute_name = "snow"
    snow = ranged(sums("ADD", lying.outputs["Fac"], sums("MULTIPLY", sums("SUBTRACT", noise(0.035, 12, 0.72), 0.5), 0.55)), 0.44, 0.60)
    high = blend(snow, high, (0.74, 0.77, 0.82))
    lift = make("ShaderNodeBump")
    lift.inputs["Strength"].default_value, lift.inputs["Distance"].default_value = 0.5, 9
    crag = noise(0.05, 14, 0.68)
    join(sums("MULTIPLY", crag, ranged(away.outputs["Value"], 2800, 3600)), lift.inputs["Height"]), join(lift.outputs[0], b.inputs["Normal"])
    join(blend(ranged(away.outputs["Value"], 320, 900), floor, high), b.inputs["Base Color"])
    return m


def within(places, arc, more=0.0):
    """Which of `places` lie in the part that is built."""
    turn = np.degrees(np.arctan2(places[..., 0], places[..., 1]))
    middle, half = (arc[0] + arc[1]) / 2, (arc[1] - arc[0]) / 2 + more
    return np.abs((turn - middle + 180) % 360 - 180) < half


def sheet(name, arc, apart, steps, m):
    """A piece of the ground, a corner every `apart` degrees and at each of `steps` metres."""
    turn = np.arange(arc[0], arc[1] + apart, apart)
    t, far = np.meshgrid(np.radians(turn), steps, indexing="ij")
    flat = np.stack([far * np.sin(t), far * np.cos(t)], -1)
    corners = np.concatenate([flat, ground(flat)[..., None]], -1).reshape(-1, 3)
    n = len(steps)
    i, j = np.meshgrid(np.arange(len(turn) - 1), np.arange(n - 1), indexing="ij")
    faces = np.stack([i * n + j, i * n + j + 1, (i + 1) * n + j + 1, (i + 1) * n + j], -1).reshape(-1, 4)
    mesh = bpy.data.meshes.new(name)
    mesh.vertices.add(len(corners)), mesh.loops.add(faces.size), mesh.polygons.add(len(faces))
    mesh.vertices.foreach_set("co", corners.astype(np.float32).ravel())
    mesh.loops.foreach_set("vertex_index", faces.astype(np.int32).ravel())
    mesh.polygons.foreach_set("loop_start", np.arange(0, faces.size, 4, dtype=np.int32))
    mesh.polygons.foreach_set("use_smooth", np.ones(len(faces), bool))
    mesh.update(calc_edges=True)
    snow = mesh.attributes.new("snow", "FLOAT", "POINT")
    snow.data.foreach_set("value", (RANGE.sample(RANGE.snow, flat) if steps[-1] > 3000 else np.zeros(flat.shape[:-1])).astype(np.float32).ravel())
    mesh.materials.append(m)
    bpy.context.collection.objects.link(bpy.data.objects.new(name, mesh))
    print("LAND", name, len(corners), flush=True)


def land(arc):
    """The ground, finer on the shore and on the mountains than in the woods between, which trees hide."""
    m = soil()
    sheet("shore", arc, 0.10, np.concatenate([np.linspace(70, 300, 200), np.linspace(303, 424, 30)]), m)
    sheet("hills", arc, 0.14, np.geomspace(424, 2600, 110), m)
    sheet("foothills", arc, 0.07, np.geomspace(2600, 4600, 160), m)
    sheet("mountains", arc, 0.045, np.linspace(4600, 13500, 820), m)


def taken(assets, folder, file, names):
    """The named things of one downloaded file, off the picture, to be stood wherever they are needed."""
    path = os.path.join(assets, folder, file)
    with bpy.data.libraries.load(path, link=False) as (there, here): here.objects = [n for n in names if n in there.objects]
    for o in here.objects:
        for m in o.data.materials:
            if m: worn(m)
    return list(here.objects)


def worn(m):
    """Lets light through a tree's needles as they do, and keeps every picture a file was saved with where it was found."""
    for node in m.node_tree.nodes if m.node_tree else []:
        if node.type == "BSDF_PRINCIPLED": node.inputs["Specular IOR Level"].default_value = min(node.inputs["Specular IOR Level"].default_value, 0.3)


def set_of(name, things):
    """A collection that is in no picture itself, its things in the order of their names and each at the middle of its own."""
    kept = bpy.data.collections.new(name)
    for n, o in enumerate(things):
        twin = bpy.data.objects.new(f"{name}.{n:02d}", o.data)
        base = o.data.vertices
        xs = np.zeros(len(base) * 3, np.float32)
        base.foreach_get("co", xs)
        xs = xs.reshape(-1, 3)
        trunk = xs[xs[:, 2] < xs[:, 2].min() + 0.25 * np.ptp(xs[:, 2])] if len(xs) > 4 else xs
        move = np.array([np.median(trunk[:, 0]), np.median(trunk[:, 1]), 0], np.float32)
        base.foreach_set("co", (xs - move).ravel())
        kept.objects.link(twin)
    return kept


def scattered(name, kept, places, turns, sizes, picks, tilt=None):
    """`kept`'s things stood at `places`, all by one nodes tree so a wood weighs no more than its trees."""
    mesh = bpy.data.meshes.new(name)
    mesh.vertices.add(len(places))
    mesh.vertices.foreach_set("co", places.astype(np.float32).ravel())
    lean = np.zeros((len(places), 3), np.float32) if tilt is None else tilt.astype(np.float32)
    lean[:, 2] = turns
    for key, kind, value in (("lean", "FLOAT_VECTOR", lean), ("size", "FLOAT", sizes), ("pick", "INT", picks)):
        slot = mesh.attributes.new(key, kind, "POINT")
        slot.data.foreach_set("vector" if kind == "FLOAT_VECTOR" else "value", np.asarray(value, np.int32 if kind == "INT" else np.float32).ravel())
    o = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(o)
    tree = bpy.data.node_groups.new(name, "GeometryNodeTree")
    tree.interface.new_socket("Geometry", in_out="INPUT", socket_type="NodeSocketGeometry")
    tree.interface.new_socket("Geometry", in_out="OUTPUT", socket_type="NodeSocketGeometry")
    make, join = tree.nodes.new, tree.links.new
    into, out, points, stand, source = make("NodeGroupInput"), make("NodeGroupOutput"), make("GeometryNodeMeshToPoints"), make("GeometryNodeInstanceOnPoints"), make("GeometryNodeCollectionInfo")
    source.inputs["Collection"].default_value = kept
    source.inputs["Separate Children"].default_value, source.inputs["Reset Children"].default_value = True, True

    def kept_value(key, kind):
        node = make("GeometryNodeInputNamedAttribute")
        node.data_type = kind
        node.inputs["Name"].default_value = key
        return node.outputs[0]

    turn = make("FunctionNodeEulerToRotation")
    join(kept_value("lean", "FLOAT_VECTOR"), turn.inputs[0])
    join(into.outputs[0], points.inputs["Mesh"]), join(points.outputs[0], stand.inputs["Points"]), join(source.outputs[0], stand.inputs["Instance"])
    stand.inputs["Pick Instance"].default_value = True
    join(kept_value("pick", "INT"), stand.inputs["Instance Index"]), join(turn.outputs[0], stand.inputs["Rotation"]), join(kept_value("size", "FLOAT"), stand.inputs["Scale"])
    join(stand.outputs[0], out.inputs[0])
    o.modifiers.new("stand", "NODES").node_group = tree
    return o


def strewn(rng, near, far, apart):
    """Places all round between two distances, about `apart` metres from one another."""
    side = int(2 * far / apart)
    i, j = np.meshgrid(np.arange(side), np.arange(side), indexing="ij")
    places = (np.stack([i, j], -1).reshape(-1, 2) + rng.uniform(0.04, 0.96, (side * side, 2))) * apart - far
    r = np.hypot(places[:, 0], places[:, 1])
    return places[(r > near) & (r < far)]


def dry_of(places):
    far = np.hypot(places[:, 0], places[:, 1])
    return far - shore(np.degrees(np.arctan2(places[:, 0], places[:, 1])))


def clear(places, round_, before):
    """Which of `places` leave every cabin its own clearing, `round_` metres about it and `before` metres to each side of
    the strip between it and the water, so a house is seen whole from the lake."""
    keep = np.ones(len(places), bool)
    for turn, far, _ in cabins():
        cx, cy = spot(turn, far)
        ahead = (places[:, 0] * cx + places[:, 1] * cy) / far
        aside = (places[:, 0] * cy - places[:, 1] * cx) / far
        away = np.hypot(places[:, 0] - cx, places[:, 1] - cy)
        keep &= (away > round_) & ~((ahead < far + 1) & (ahead > 40) & (np.abs(aside) < before))
    return keep


def woods(assets, arc):
    """Firs and pines on every hillside, whole near the lake and lighter ones farther off."""
    rng = np.random.default_rng(SEED)
    fir, pine = ("fir_tree_01", "fir_tree_01_2k.blend"), ("pine_tree_01", "pine_tree_01_1k.blend")
    near = set_of("near trees", taken(assets, *fir, [f"fir_tree_01_{k}_LOD1" for k in "abc"]) + taken(assets, *pine, [f"pine_tree_01_{k}_LOD1" for k in "abc"]))
    far = set_of("far trees", taken(assets, *fir, [f"fir_tree_01_{k}_LOD2" for k in "abc"]) + taken(assets, *pine, [f"pine_tree_01_{k}_LOD2" for k in "abc"]))
    young = set_of("young trees", taken(assets, "fir_sapling_medium", "fir_sapling_medium_2k.blend", [f"fir_sapling_medium_{k}_LOD1" for k in "abcdef"]) or taken(assets, "fir_sapling_medium", "fir_sapling_medium_2k.blend", [f"fir_sapling_medium_{k}" for k in "abcdef"]))
    print("SETS", len(near.objects), len(far.objects), len(young.objects), flush=True)

    def stand(name, kept, places, small, large):
        high = ground(places)
        count = len(places)
        pines = len(kept.objects) > 3
        kinds = np.where(layered(places, 90, SEED + 70, 2) + rng.normal(0, 0.35, count) > (0.42 if name == "near" else 0.75), 3, 0) + rng.integers(0, 3, count) if pines and name != "young" else rng.integers(0, len(kept.objects), count)
        lean = rng.normal(0, 0.025, (count, 3))
        scattered(name, kept, np.column_stack([places, high - 0.55]), rng.uniform(0, 2 * np.pi, count), rng.uniform(small, large, count) * (1 + 0.26 * grain(places, 38, SEED + 71)), kinds % max(1, len(kept.objects)), lean)
        print("STAND", name, count, flush=True)

    spots = strewn(rng, 95, 400, 4.6)
    spots = spots[within(spots, arc)]
    dry = dry_of(spots)
    keep = (dry > 2.6) & clear(spots, 7.2, 9.0) & (rng.uniform(size=len(spots)) < np.clip(0.55 + dry / 60, 0, 0.94))
    stand("near", near, spots[keep], 0.62, 1.22)
    spots = np.concatenate([strewn(rng, 400, 2100, 7.4), strewn(rng, 2100, 5200, 12.5)])
    spots = spots[within(spots, arc)]
    high = ground(spots)
    spots = spots[(rng.uniform(size=len(spots)) < 0.93) & (high + 120 * grain(spots, 160, SEED + 77) + rng.normal(0, 40, len(spots)) < 520)]
    stand("far", far, spots, 0.75, 1.3)
    if len(young.objects):
        spots = strewn(rng, 95, 330, 2.3)
        spots = spots[within(spots, arc)]
        dry = dry_of(spots)
        stand("young", young, spots[(dry > 1.0) & (dry < 26) & clear(spots, 7.4, 6.5) & (rng.uniform(size=len(spots)) < 0.8)], 0.45, 1.5)


def grass(assets, arc):
    """Tufts of grass and ferns on the bank, thicker round the cabin."""
    rng = np.random.default_rng(SEED + 9)
    kept = set_of("grass", taken(assets, "grass_medium_01", "grass_medium_01_1k.blend", [f"grass_medium_01_geonodes_{k}_LOD1" for k in ("large_a", "large_b", "large_c", "mid_a", "mid_b", "mid_c", "tall_a", "tall_b", "tall_c")]))
    cx, cy = spot(*CABIN)
    near = np.stack([cx, cy], -1) + rng.normal(0, 8, (26000, 2))
    turn = rng.uniform(-180, 180, 90000)
    far = shore(turn) + rng.gamma(1.6, 1.6, len(turn)) + 0.2
    places = np.concatenate([near, np.stack([far * np.sin(np.radians(turn)), far * np.cos(np.radians(turn))], -1)])
    dry = dry_of(places)
    places = places[(dry > 0.25) & (dry < 24) & within(places, arc)]
    scattered("grass on the bank", kept, np.column_stack([places, ground(places) - 0.02]), rng.uniform(0, 2 * np.pi, len(places)), rng.uniform(1.3, 3.4, len(places)), rng.integers(0, len(kept.objects), len(places)), rng.normal(0, 0.12, (len(places), 3)))
    print("GRASS", len(places), len(kept.objects), flush=True)


def stones(assets, arc):
    """Boulders along the water's edge."""
    rng = np.random.default_rng(SEED + 5)
    kept = set_of("stones", taken(assets, "rock_moss_set_02", "rock_moss_set_02_2k.blend", [f"rock_moss_set_02_rock{n:02d}" for n in range(7, 14)]))
    turn = np.concatenate([rng.uniform(-180, 180, 4200), rng.normal(CABIN[0], 3.2, 130)])
    far = shore(turn) + rng.normal(0.6, 1.5, len(turn))
    places = np.stack([far * np.sin(np.radians(turn)), far * np.cos(np.radians(turn))], -1)
    keep = within(places, arc)
    turn, places = turn[keep], places[keep]
    size = np.clip(rng.lognormal(-1.35, 0.6, len(turn)), 0.10, 1.05)
    lean = rng.normal(0, 0.35, (len(turn), 3))
    scattered("stones on the shore", kept, np.column_stack([places, np.maximum(ground(places), -0.25) - 0.18 * size]), rng.uniform(0, 2 * np.pi, len(turn)), size, rng.integers(0, len(kept.objects), len(turn)), lean)


def main():
    arc = tuple(map(float, sys.argv[sys.argv.index("--") + 1:]))
    assets, out = os.path.join(LAKE, "files"), os.path.join(LAKE, "world.blend")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    land(arc)
    woods(assets, arc)
    stones(assets, arc)
    grass(assets, arc)
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import cabin
    if within(np.array(spot(*CABIN)), arc):
        cabin.build(assets, CABIN[0], FRONT, 1.0, float(shore(np.array([CABIN[0]]))[0]))
        for n, (turn, far, size) in enumerate(cabins()[1:]): cabin.neighbour(n + 1, turn, far - 4.0, 1.0, size)
    for o in [o for o in bpy.data.objects if o.name.startswith("wdg")]: bpy.data.objects.remove(o)
    bpy.data.orphans_purge(do_recursive=True)
    import slim
    slim.slim(os.path.join(LAKE, "small"))
    bpy.ops.wm.save_as_mainfile(filepath=out)
    print("WORLD", out, flush=True)


main()
