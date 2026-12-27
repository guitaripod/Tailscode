"""The cabin across the lake: red boards, white trim, one wide window, and behind it the desk the agents work at.

Everything is given in the cabin's own metres: x to the right and y away as the lake sees it, the front wall at nought.
"""
import math
import os

import bpy
import numpy as np
from mathutils import Matrix, Vector

WIDE, DEEP, TALL, PITCH, FLOOR = 6.6, 8.0, 2.7, 0.9, 0.42
WINDOW = (-0.2, 2.5, 0.85, 2.3)
DOOR = (-2.55, -1.6, 0.0, 2.08)
LOFT = (-0.45, 0.45, 3.35, 4.25)
WALL = 0.18
ROOM = 4.6


class Shop:
    """Makes the cabin's parts under one empty, so the whole house is moved and turned as one."""

    def __init__(self, assets):
        self.assets, self.made = assets, {}
        self.base = bpy.data.objects.new("cabin", None)
        bpy.context.collection.objects.link(self.base)

    def under(self, o):
        o.parent = self.base
        bpy.context.collection.objects.link(o)
        return o

    def textured(self, name, folder, metres, tint=(1, 1, 1), bright=1.0, bumpy=1.0):
        """A material from three pictures of a surface `metres` wide."""
        if name in self.made: return self.made[name]
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        tree, join, make = m.node_tree, m.node_tree.links.new, m.node_tree.nodes.new
        b = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
        where, scale = make("ShaderNodeUVMap"), make("ShaderNodeMapping")
        scale.inputs["Scale"].default_value = (1 / metres,) * 3
        join(where.outputs[0], scale.inputs[0])

        def picture(part, colour):
            node = make("ShaderNodeTexImage")
            node.image = bpy.data.images.load(os.path.join(self.assets, folder, part), check_existing=True)
            node.image.colorspace_settings.name = "sRGB" if colour else "Non-Color"
            join(scale.outputs[0], node.inputs[0])
            return node.outputs[0]

        hue = make("ShaderNodeMix")
        hue.data_type, hue.blend_type = "RGBA", "MULTIPLY"
        hue.inputs[0].default_value = 1
        hue.inputs[7].default_value = (*(c * bright for c in tint), 1)
        hue.clamp_result = False
        join(picture("Diffuse.jpg", True), hue.inputs[6]), join(hue.outputs[2], b.inputs["Base Color"])
        join(picture("Rough.jpg", False), b.inputs["Roughness"])
        lift = make("ShaderNodeNormalMap")
        lift.inputs["Strength"].default_value = bumpy
        join(picture("nor_gl.jpg", False), lift.inputs["Color"]), join(lift.outputs[0], b.inputs["Normal"])
        self.made[name] = m
        return m

    def plain(self, name, colour, rough=0.5, metal=0.0):
        if name in self.made: return self.made[name]
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        b.inputs["Base Color"].default_value, b.inputs["Roughness"].default_value, b.inputs["Metallic"].default_value = (*colour, 1), rough, metal
        self.made[name] = m
        return m

    def mesh(self, name, corners, faces, places, m):
        """A mesh whose picture lies on it as `places`, one pair of metres for each corner of each face, says."""
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata([tuple(c) for c in corners], [], faces)
        layer = mesh.uv_layers.new(name="UVMap")
        for loop, place in zip(layer.data, places): loop.uv = place
        mesh.materials.append(m)
        return self.under(bpy.data.objects.new(name, mesh))

    def box(self, name, low, high, m, along="x", turn=0.0, soft=0.0):
        """A block between two corners with its grain running `along` one way."""
        x0, y0, z0 = low
        x1, y1, z1 = high
        c = [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0), (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]
        faces = [(0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7), (4, 5, 6, 7), (3, 2, 1, 0)]
        flat = {0: (0, 2), 1: (1, 2), 2: (0, 2), 3: (1, 2), 4: (0, 1), 5: (0, 1)}
        grain = {"x": 0, "y": 1, "z": 2}[along]
        shift = (hash((name, low)) % 97) / 13
        places = []
        for n, face in enumerate(faces):
            one, other = flat[n]
            if other == grain: one, other = other, one
            places += [(c[i][one] + shift, c[i][other] + shift * 0.37) for i in face]
        o = self.mesh(name, c, faces, places, m)
        if turn:
            middle = Vector(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))
            o.data.transform(Matrix.Translation(-middle)), o.data.transform(Matrix.Rotation(turn, 4, "Y"))
            o.location = middle
        if soft:
            edge = o.modifiers.new("soft", "BEVEL")
            edge.width, edge.segments = soft, 2
        return o

    def bought(self, folder, file, names, place, turn=0.0, size=1.0, low=True):
        """Things out of a downloaded file, set down together at `place`."""
        with bpy.data.libraries.load(os.path.join(self.assets, folder, file), link=False) as (there, here):
            here.objects = [n for n in there.objects if n in names or names == "*"]
        for o in [o for o in here.objects if o and (o.type != "MESH" or o.name.startswith("wdg"))]: bpy.data.objects.remove(o)
        here = [o for o in bpy.data.objects if o.type == "MESH" and not o.users_collection and not o.parent and o.library is None and (names == "*" or o.name.split(".")[0] in names)]
        holder = self.under(bpy.data.objects.new(folder, None))
        holder.location, holder.rotation_euler, holder.scale = place, (0, 0, turn), (size,) * 3
        for o in here:
            for modifier in [m for m in o.modifiers if m.type in {"NODES", "ARMATURE"}]: o.modifiers.remove(modifier)
            bpy.context.collection.objects.link(o)
            o.parent = holder
            o.matrix_parent_inverse = Matrix.Identity(4)
        return holder

    def lamp(self, name, place, watts, colour, size=0.08):
        light = bpy.data.lights.new(name, "POINT")
        light.energy, light.color, light.shadow_soft_size = watts, colour, size
        o = self.under(bpy.data.objects.new(name, light))
        o.location = place
        o["lamp"] = True
        return o


def pierced(shop, name, cuts, top, holes, at, thick, outside, inside, base=FLOOR, axis="x", low=0.0):
    """A wall along one axis with `holes` in it, boarded outside and in, its top following `top(x)`."""
    cuts = sorted({*cuts, *(x for h in holes for x in h[:2])})
    cuts = [x for x in cuts if cuts[0] <= x <= cuts[-1]]
    solids = []
    for a, b in zip(cuts, cuts[1:]):
        mid, spans, floor = (a + b) / 2, [], low
        for x0, x1, z0, z1 in sorted([h for h in holes if h[0] <= mid <= h[1]], key=lambda h: h[2]):
            if z0 > floor: spans.append((floor, floor, z0, z0))
            floor = z1
        spans.append((floor, floor, top(a), top(b)))
        solids += [(a, b, *s) for s in spans if s[2] > s[0] or s[3] > s[1]]

    def put(x, y, z): return (x, at + y, base + z) if axis == "x" else (at + y, x, base + z)

    for side, m in ((0.0, outside), (thick, inside)):
        corners, faces, places = [], [], []
        for a, b, z0, z1, z2, z3 in solids:
            quad = [(a, z0), (b, z1), (b, z3), (a, z2)]
            order = [0, 1, 2, 3] if (side == 0) == (axis == "x") else [3, 2, 1, 0]
            faces.append(tuple(len(corners) + i for i in range(4)))
            corners += [put(quad[i][0], side, quad[i][1]) for i in order]
            places += [(quad[i][0] + 7 * side, quad[i][1]) for i in order]
        shop.mesh(f"{name} {'out' if side == 0 else 'in'}", corners, faces, places, m)
    for n, (x0, x1, z0, z1) in enumerate(holes):
        for a, b in (((x0, z0), (x1, z0)), ((x1, z0), (x1, z1)), ((x1, z1), (x0, z1)), ((x0, z1), (x0, z0))):
            corners = [put(a[0], 0, a[1]), put(b[0], 0, b[1]), put(b[0], thick, b[1]), put(a[0], thick, a[1])]
            shop.mesh(f"{name} reveal", corners, [(0, 1, 2, 3)], [(0, 0), (1, 0), (1, thick), (0, thick)], shop.plain("trim", (0.62, 0.60, 0.55), 0.55))


def framed(shop, hole, bars=(), rungs=(), at=0.0, wide=0.09):
    """White trim round an opening and the bars that part its panes."""
    x0, x1, z0, z1 = hole
    white = shop.plain("trim", (0.62, 0.60, 0.55), 0.55)
    z0, z1 = z0 + FLOOR, z1 + FLOOR
    for low, high in (((x0 - wide, z0 - wide), (x0 + 0.015, z1 + wide)), ((x1 - 0.015, z0 - wide), (x1 + wide, z1 + wide)), ((x0 - wide - 0.03, z0 - wide - 0.02), (x1 + wide + 0.03, z0 + 0.01)), ((x0 - wide - 0.03, z1 - 0.01), (x1 + wide + 0.03, z1 + wide + 0.02))):
        shop.box("trim", (low[0], at - 0.045, low[1]), (high[0], at + 0.03, high[1]), white, "z", soft=0.006)
    for x in bars: shop.box("bar", (x - 0.025, at + 0.05, z0), (x + 0.025, at + 0.09, z1), white, "z", soft=0.004)
    for z in rungs: shop.box("bar", (x0, at + 0.055, z + FLOOR - 0.018), (x1, at + 0.085, z + FLOOR + 0.018), white, "x", soft=0.004)


def shell(shop):
    """Walls, roof, chimney and porch."""
    red = shop.textured("red boards", "dark_wooden_planks", 2.0, (2.3, 0.42, 0.30), 1.0, 0.8)
    inner = shop.textured("inner boards", "wood_planks", 1.6, (1.0, 0.92, 0.82), 0.95, 0.6)
    half = WIDE / 2

    def gable(x): return TALL + (half - abs(x)) * PITCH

    pierced(shop, "front", [-half, 0, half], gable, [WINDOW, DOOR, LOFT], 0.0, WALL, red, inner)
    pierced(shop, "back", [-half, 0, half], gable, [], DEEP, WALL, red, inner)
    for x, name in ((-half, "left"), (half - WALL, "right")): pierced(shop, name, [0, DEEP], lambda y: TALL, [], x, WALL, red if x < 0 else inner, inner if x < 0 else red, axis="y")
    pierced(shop, "room", [-half, half], lambda x: TALL, [], ROOM, 0.1, inner, inner)
    shop.box("floor", (-half, 0.05, FLOOR - 0.12), (half, DEEP, FLOOR), shop.textured("floor", "old_wooden_floor_02", 1.7, (1, 1, 1), 0.9), "y")
    shop.box("ceiling", (-half, WALL, FLOOR + TALL - 0.02), (half, DEEP, FLOOR + TALL + 0.05), inner, "x")
    for y in (1.1, 2.4, 3.7): shop.box("beam", (-half, y - 0.09, FLOOR + TALL - 0.2), (half, y + 0.09, FLOOR + TALL), shop.textured("beam", "wood_planks", 1.6, (0.75, 0.6, 0.46), 0.8), "x", soft=0.012)
    framed(shop, WINDOW, bars=[0.7, 1.6])
    framed(shop, LOFT, bars=[0.0], rungs=[3.8])
    framed(shop, DOOR)
    shop.box("door", (DOOR[0], 0.05, FLOOR), (DOOR[1], 0.11, FLOOR + DOOR[3]), shop.textured("door", "dark_wooden_planks", 1.1, (0.5, 0.75, 0.7), 1.1), "z")
    roof(shop, half)
    stone = shop.textured("chimney", "rustic_stone_wall_02", 1.4, (0.8, 0.78, 0.76), 0.9)
    shop.box("chimney", (1.2, 5.2, FLOOR + TALL), (1.95, 5.95, FLOOR + TALL + 3.7), stone)
    shop.box("cap", (1.12, 5.12, FLOOR + TALL + 3.7), (2.03, 6.03, FLOOR + TALL + 3.8), shop.plain("iron", (0.03, 0.03, 0.03), 0.6))
    grey = shop.textured("deck", "dark_wooden_planks", 1.6, (1.0, 0.95, 0.9), 1.5)
    for n in range(12): shop.box("deck", (-half, -1.95 + n * 0.16, FLOOR - 0.12), (half, -1.95 + n * 0.16 + 0.15, FLOOR - 0.07), grey, "x")
    for x in (-half + 0.1, -1.0, 1.1, half - 0.1): shop.box("post", (x - 0.06, -1.9, -0.6), (x + 0.06, -1.78, FLOOR - 0.12), grey, "z")
    for x in (-half + 0.05, half - 0.05, DOOR[1] + 0.25): shop.box("rail post", (x - 0.045, -1.92, FLOOR - 0.07), (x + 0.045, -1.83, FLOOR + 0.88), shop.plain("trim", (0.62, 0.60, 0.55), 0.55), "z", soft=0.006)
    for z in (0.42, 0.88): shop.box("rail", (DOOR[1] + 0.25, -1.905, FLOOR + z - 0.03), (half - 0.05, -1.845, FLOOR + z + 0.03), shop.plain("trim", (0.62, 0.60, 0.55), 0.55), "x", soft=0.006)
    for n in range(3): shop.box("step", (-2.6, -2.25 - n * 0.28, FLOOR - 0.27 - n * 0.16), (-1.5, -1.98 - n * 0.28, FLOOR - 0.22 - n * 0.16), grey, "x")
    for x in (-half, 0, half - 0.3):
        for y in (0.1, DEEP - 0.4): shop.box("footing", (x, y, -0.7), (x + 0.3, y + 0.3, FLOOR - 0.12), stone)


def roof(shop, half):
    """Two slopes of shingles with white boards along their edges."""
    tiles = shop.textured("shingles", "grey_roof_01", 2.6, (0.62, 0.64, 0.68), 0.6)
    white = shop.plain("trim", (0.62, 0.60, 0.55), 0.55)
    out, front, back, thick = 0.55, -0.75, DEEP + 0.45, 0.13
    ridge = FLOOR + TALL + half * PITCH + 0.14
    for side in (-1, 1):
        foot = (side * (half + out), ridge - (half + out) * PITCH)
        length = math.hypot(half + out, (half + out) * PITCH)
        across = Vector((side, 0, -PITCH)).normalized()
        up = Vector((PITCH * side, 0, 1)).normalized() * thick
        top, low = Vector((0, 0, ridge)), Vector((foot[0], 0, foot[1]))
        corners = [top + Vector((0, front, 0)), low + Vector((0, front, 0)), low + Vector((0, back, 0)), top + Vector((0, back, 0))]
        corners += [c - up for c in corners]
        faces = [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3)]
        faces = faces if side > 0 else [tuple(reversed(f)) for f in faces]
        flat = {0: (front, length), 1: (front, 0), 2: (back, 0), 3: (back, length)}
        places = [flat[i % 4] for f in faces for i in f]
        shop.mesh("roof", corners, faces, places, tiles)
        for y in (front - 0.03, back - 0.01):
            a, b = Vector((0, y, ridge + 0.02)), low + Vector((side * 0.02, y, 0.0))
            drop = Vector((0, 0, -0.2))
            plank = [a, b, b + drop, a + drop]
            plank += [p + Vector((0, 0.04, 0)) for p in plank]
            quads = [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (3, 2, 6, 7), (1, 5, 6, 2)]
            shop.mesh("barge board", plank, quads, [(0, 0)] * 20, white)


def jetty(shop, far):
    """A narrow jetty from the bank out over the water, `far` metres from the front wall."""
    grey = shop.textured("deck", "dark_wooden_planks", 1.6, (1.0, 0.95, 0.9), 1.5)
    near = -4.2
    count = int((far + near) / 0.17)
    for n in range(count): shop.box("jetty", (-1.75, near - n * 0.17 - 0.15, -0.42), (-0.35, near - n * 0.17, -0.375), grey, "x")
    for x in (-1.7, -0.4): shop.box("runner", (x - 0.04, near - count * 0.17, -0.54), (x + 0.04, near, -0.42), grey, "y")
    for n in range(4):
        for x in (-1.78, -0.32): shop.box("pile", (x - 0.065, near - 0.6 - n * 2.4, -2.6), (x + 0.065, near - 0.47 - n * 2.4, -0.05), grey, "z", soft=0.02)


def desk(shop):
    """The room behind the window: a table against the far wall, books and a plant over it."""
    y = ROOM
    wood = shop.textured("table", "wood_planks", 1.5, (0.82, 0.62, 0.45), 0.9, 0.35)
    top = FLOOR + 0.74
    shop.box("table", (0.02, y - 0.86, top - 0.045), (2.28, y - 0.03, top), wood, "x", soft=0.008)
    for x in (0.10, 2.13):
        for d in (0.80, 0.12): shop.box("leg", (x, y - d, FLOOR), (x + 0.07, y - d + 0.07, top - 0.045), wood, "z")
    for x0, x1, z in ((0.1, 2.2, 1.98),):
        shop.box("shelf", (x0, y - 0.27, FLOOR + z), (x1, y - 0.01, FLOOR + z + 0.035), wood, "x", soft=0.004)
    books = shop.bought("decorative_book_set_01", "decorative_book_set_01_2k.blend", "*", (0.18, y - 0.13, FLOOR + 2.015))
    shop.bought("potted_plant_02", "potted_plant_02_2k.blend", "*", (2.02, y - 0.17, FLOOR + 2.015), 0.4, 0.42)
    shop.bought("potted_plant_04", "potted_plant_04_2k.blend", "*", (2.14, y - 0.2, top), 0.9, 0.95)
    shop.bought("mantel_clock_01", "mantel_clock_01_2k.blend", ["mantel_clock_01", "mantel_clock_01_glass"], (1.62, y - 0.13, FLOOR + 2.015), 0.0, 0.95)
    shop.bought("Camera_01", "Camera_01_2k.blend", ["Camera_01"], (0.13, y - 0.3, top), 0.5, 1.0)
    shop.bought("Shelf_01", "Shelf_01_2k.blend", "*", (-1.2, y - 0.02, FLOOR), 0.0, 1.0)
    shop.bought("modern_arm_chair_01", "modern_arm_chair_01_2k.blend", "*", (-1.9, 2.4, FLOOR), 2.4, 1.0)
    shop.lamp("room lamp", (-1.0, 2.2, FLOOR + 2.1), 62, (1.0, 0.60, 0.30), 0.12)
    shop.lamp("desk lamp", (0.16, y - 0.42, FLOOR + 1.62), 16, (1.0, 0.62, 0.32), 0.05)
    shop.lamp("loft lamp", (0.0, 1.6, FLOOR + 3.6), 26, (1.0, 0.58, 0.28), 0.1)
    shop.bought("wooden_lantern_01", "wooden_lantern_01_2k.blend", "*", (DOOR[1] + 0.32, -0.16, FLOOR + 1.72), 0.3, 0.8)
    shop.lamp("porch lamp", (DOOR[1] + 0.32, -0.2, FLOOR + 1.95), 9, (1.0, 0.60, 0.30), 0.05)


def glow(screens, assets=""):
    """Each device as `frames` framed it, standing on the table and lit from within: its picture, how wide it is, where its
    middle stands, how far from the wall and how far it leans back. Called when a picture is taken, so the app's screens can
    change without the lake being built again."""
    shop = Shop.__new__(Shop)
    shop.assets, shop.made, shop.base = assets, {}, bpy.data.objects["cabin"]
    top = FLOOR + 0.74
    for screen in screens:
        image = bpy.data.images.load(os.path.join(os.path.abspath(os.environ["LAKE"]), "desk", screen["picture"]), check_existing=True)
        wide = screen["wide"]
        tall = wide * image.size[1] / image.size[0]
        m = bpy.data.materials.new("screen")
        m.use_nodes = True
        tree, join, make = m.node_tree, m.node_tree.links.new, m.node_tree.nodes.new
        tree.nodes.clear()
        picture, shine, through, mix, out = (make(k) for k in ("ShaderNodeTexImage", "ShaderNodeEmission", "ShaderNodeBsdfTransparent", "ShaderNodeMixShader", "ShaderNodeOutputMaterial"))
        picture.image, shine.inputs[1].default_value = image, 1.0
        join(picture.outputs[0], shine.inputs[0]), join(picture.outputs[1], mix.inputs[0])
        join(through.outputs[0], mix.inputs[1]), join(shine.outputs[0], mix.inputs[2]), join(mix.outputs[0], out.inputs[0])
        corners = [(-wide / 2, 0, 0), (wide / 2, 0, 0), (wide / 2, 0, tall), (-wide / 2, 0, tall)]
        o = shop.mesh(f"screen {screen['name']}", corners, [(0, 1, 2, 3)], [(0, 0), (1, 0), (1, 1), (0, 1)], m)
        o.location = (screen["x"], ROOM - screen["away"], top + screen.get("up", 0.002))
        o.rotation_euler = (-screen.get("lean", 0.0), 0, screen.get("turn", 0.0))
        o["lamp"] = True
    spill = shop.lamp("screen light", (1.17, ROOM - 0.55, top + 0.34), 1.1, (0.42, 0.62, 1.0), 0.16)
    spill["screenlight"] = True


SHELL = ("front", "back", "left", "right", "trim", "bar", "door", "roof", "barge board", "chimney", "cap", "deck", "post", "rail", "footing", "step", "floor")


def neighbour(number, turn, far, height, size):
    """One more house like the cabin farther along the shore, empty but for the light in its windows, which is `on` only
    where a picture asks for it."""
    first = bpy.data.objects["cabin"]
    base = bpy.data.objects.new(f"neighbour {number}", None)
    bpy.context.collection.objects.link(base)
    a = math.radians(turn)
    base.location, base.rotation_euler, base.scale = (far * math.sin(a), far * math.cos(a), height), (0, 0, -a), (size if number % 2 else -size, size, size)
    for o in [o for o in first.children if o.type == "MESH" and o.name.split(".")[0].startswith(SHELL)]:
        twin = o.copy()
        twin.parent = base
        bpy.context.collection.objects.link(twin)
    m = bpy.data.materials.new(f"neighbour light {number}")
    m.use_nodes = True
    tree = m.node_tree
    tree.nodes.clear()
    shine, out = tree.nodes.new("ShaderNodeEmission"), tree.nodes.new("ShaderNodeOutputMaterial")
    shine.inputs[0].default_value, shine.inputs[1].default_value = (1.0, 0.52, 0.20, 1), 1.0
    tree.links.new(shine.outputs[0], out.inputs[0])
    for n, (x0, x1, z0, z1) in enumerate((WINDOW, LOFT)):
        mesh = bpy.data.meshes.new("pane")
        mesh.from_pydata([(x0, 0.5, z0 + FLOOR), (x1, 0.5, z0 + FLOOR), (x1, 0.5, z1 + FLOOR), (x0, 0.5, z1 + FLOOR)], [], [(0, 1, 2, 3)])
        mesh.materials.append(m)
        pane = bpy.data.objects.new(f"pane {number}.{n}", mesh)
        pane.parent, pane["neighbour"] = base, number
        bpy.context.collection.objects.link(pane)
    light = bpy.data.lights.new(f"neighbour porch {number}", "POINT")
    light.energy, light.color, light.shadow_soft_size = 14, (1.0, 0.58, 0.28), 0.08
    o = bpy.data.objects.new(light.name, light)
    o.parent, o.location, o["neighbour"] = base, (DOOR[1] + 0.32, -0.3, FLOOR + 1.95), number
    bpy.context.collection.objects.link(o)


def build(assets, turn, far, height, shoreline):
    """Stands the cabin `far` metres from the eye at `turn` degrees, its front to the lake."""
    shop = Shop(assets)
    shell(shop)
    desk(shop)
    jetty(shop, far - shoreline + 7.5)
    a = math.radians(turn)
    shop.base.location = (far * math.sin(a), far * math.cos(a), height)
    shop.base.rotation_euler = (0, 0, -a)
    return shop.base
