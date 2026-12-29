"""The robot of Tailscode's films: `blender -b --factory-startup -P robot.py -- /absolute/robot.blend [ears]`.

What the server's `model-view.py` makes of the two files are `first` and `again` beside this one."""
import bpy, math, sys
from mathutils import Vector, Matrix
out, ears = sys.argv[sys.argv.index("--")+1], "ears" in sys.argv
bpy.ops.wm.read_factory_settings(use_empty=True)
S = bpy.context.scene
C = S.collection

def srgb(h):
    c = [int(h[i:i+2],16)/255 for i in (0,2,4)]
    return [x/12.92 if x<=0.04045 else ((x+0.055)/1.055)**2.4 for x in c] + [1]

def mat(name, col, rough=.35, metal=0, glow=0):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = srgb(col); b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if glow:
        b.inputs["Emission Color"].default_value = srgb(col); b.inputs["Emission Strength"].default_value = glow
    return m

shell = mat("Shell", "F4EDE2", .28); teal = mat("Teal", "17B3A6", .35); dark = mat("Visor", "0D0B1E", .12)
glow = mat("Glow", "5DF2FF", .4, glow=1.5); hot = mat("Orange", "FF6A1F", .3, glow=.35); plum = mat("Plum", "4B2E83", .4)
pink = mat("Pink", "FF8FB5", .45); steel = mat("Steel", "9AA3B8", .3, .9)

def put(o, name, m, parent=None):
    o.name = name; o.data.name = name
    o.data.materials.clear(); o.data.materials.append(m)
    for p in o.data.polygons: p.use_smooth = True
    if parent:
        w = o.matrix_world.copy(); o.parent = parent; o.matrix_parent_inverse = parent.matrix_world.inverted(); o.matrix_world = w
    bpy.context.view_layer.update()
    return o

def box(name, at, size, m, round=.5, parent=None, levels=4, rot=(0,0,0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=at, rotation=rot)
    o = bpy.context.object; o.scale = size; bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    b = o.modifiers.new("b", "BEVEL"); b.width = min(size)*round*.98; b.segments = 7; b.limit_method = 'NONE'; b.profile = .5
    bpy.ops.object.modifier_apply(modifier="b")
    return put(o, name, m, parent)

def ball(name, at, size, m, parent=None, rot=(0,0,0)):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=18, radius=.5, location=at, rotation=rot)
    o = bpy.context.object; o.scale = size; bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return put(o, name, m, parent)

def rod(name, a, b, r, m, parent=None, round=True, r2=None):
    a, b = Vector(a), Vector(b); d = b-a
    bpy.ops.mesh.primitive_cone_add(vertices=36, radius1=r, radius2=r if r2 is None else r2, depth=d.length, location=(a+b)/2)
    o = bpy.context.object; o.rotation_mode='QUATERNION'; o.rotation_quaternion = d.to_track_quat('Z','Y')
    if round:
        v = o.modifiers.new("b","BEVEL"); v.width = min(r, d.length/2)*.6; v.segments = 4; v.limit_method='ANGLE'; v.angle_limit = .7
        bpy.ops.object.modifier_apply(modifier="b")
    return put(o, name, m, parent)

def pivot(o, at):
    at = Vector(at); inv = o.matrix_world.inverted(); local = inv @ at
    o.data.transform(Matrix.Translation(-local)); o.matrix_world = o.matrix_world @ Matrix.Translation(local)
    bpy.context.view_layer.update()

base = rod("Stand", (0,0,0), (0,0,.018), .125, plum); 
ring = rod("Stand_Ring", (0,0,.004), (0,0,.0085), .1275, glow, base)
body = box("Body", (0,0,.092), (.09,.078,.088), shell, .47)
for s, n in ((-1,"L"),(1,"R")):
    leg = rod(f"Leg_{n}", (s*.024,0,.024), (s*.024,0,.062), .0125, steel, body)
    box(f"Boot_{n}", (s*.025,-.006,.029), (.036,.05,.024), teal, .45, body)
ball("Heart", (0,-.0385,.106), (.02,.012,.02), hot, body)
neck = rod("Neck", (0,0,.13), (0,0,.146), .018, steel, body)
head = box("Head", (0,0,.194), (.142,.108,.098), shell, .46)
head.parent = body; head.matrix_parent_inverse = body.matrix_world.inverted()
pivot(head, (0,0,.146))
box("Visor", (0,-.0465,.192), (.112,.024,.066), dark, .48, head)
for s, n in ((-1,"L"),(1,"R")):
    e = ball(f"Eye_{n}", (s*.025,-.0578,.198), (.0155,.0055,.0245), glow, head); 
    c = rod(f"Phone_{n}", (s*.069,0,.192), (s*.081,0,.192), .026, teal, head)
    rod(f"Phone_Cap_{n}", (s*.08,0,.192), (s*.0835,0,.192), .016, hot, head)
import bmesh
def arc(name, at, r, a0, a1, t, m, parent):
    bpy.ops.curve.primitive_bezier_circle_add()
    bpy.data.objects.remove(bpy.context.object)
    cu = bpy.data.curves.new(name,"CURVE"); cu.dimensions='3D'; cu.bevel_depth=t; cu.bevel_resolution=3; cu.use_fill_caps=True
    sp = cu.splines.new('POLY'); n=22; sp.points.add(n-1)
    for i in range(n):
        a = a0+(a1-a0)*i/(n-1); sp.points[i].co = (at[0]+r*math.cos(a), at[1], at[2]+r*math.sin(a), 1)
    o = bpy.data.objects.new(name,cu); C.objects.link(o); bpy.context.view_layer.objects.active=o; o.select_set(True)
    bpy.ops.object.convert(target='MESH'); return put(bpy.context.object, name, m, parent)
arc("Smile", (0,-.0585,.183), .0105, math.radians(205), math.radians(335), .0016, glow, head)
rod("Antenna", (0,0,.24), (0,0,.268), .0028, steel, head); ball("Antenna_Light", (0,0,.274), (.018,.018,.018), hot, head)
def arm(n, s, elbow, hand):
    sh = Vector((s*.05,0,.112))
    u = rod(f"Arm_{n}", sh, elbow, .0115, teal, body); pivot(u, sh)
    f = rod(f"Forearm_{n}", elbow, hand, .0105, shell, u); pivot(f, elbow)
    ball(f"Joint_{n}", elbow, (.0245,)*3, steel, u)
    ball(f"Hand_{n}", hand, (.03,)*3, teal, f)
    ball(f"Shoulder_{n}", sh, (.03,)*3, steel, body)
    return u, f
arm("L", -1, Vector((-.074,-.004,.086)), Vector((-.078,-.03,.066)))
ur, fr = arm("R", 1, Vector((.083,-.006,.106)), Vector((.104,-.014,.146)))
if ears:
    for s, n in ((-1,"L"),(1,"R")):
        def ear(name, scale, m, push):
            me = bpy.data.meshes.new(name); bm = bmesh.new()
            w, h, d = .034*scale, .066*scale, .014*scale
            pts = [(-w,0,0),(w,0,0),(0,0,h)]
            f = [bm.verts.new((x, -d, z)) for x,_,z in pts]; b = [bm.verts.new((x, d, z)) for x,_,z in pts]
            bm.faces.new(f); bm.faces.new(b[::-1])
            for i in range(3): bm.faces.new((f[(i+1)%3], f[i], b[i], b[(i+1)%3]))
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(me); bm.free()
            o = bpy.data.objects.new(name, me); C.objects.link(o)
            o.location = (s*.043, push, .224); o.rotation_euler = (math.radians(-6), s*math.radians(17), 0)
            bpy.context.view_layer.objects.active = o; bpy.context.view_layer.update()
            v = o.modifiers.new("b","BEVEL"); v.width=.0085*scale; v.segments=5; v.limit_method='NONE'
            dep = bpy.context.evaluated_depsgraph_get(); o.data = bpy.data.meshes.new_from_object(o.evaluated_get(dep)); o.modifiers.clear()
            return put(o, name, m, head)
        ear(f"Cat_Ear_{n}", 1, shell, .002); ear(f"Cat_Ear_{n}_Inside", .62, pink, -.0095)
S.render.fps = 24; S.frame_start = 1; S.frame_end = 72
def key(o, path, i, frames):
    for f, v in frames:
        cur = list(getattr(o, path)); cur[i] = v; setattr(o, path, cur); o.keyframe_insert(path, index=i, frame=f)
fr.rotation_mode='XYZ'; r0 = fr.rotation_euler.copy()
key(fr, "rotation_euler", 1, [(1,r0[1]),(9,r0[1]-.55),(17,r0[1]+.3),(25,r0[1]-.55),(33,r0[1]+.3),(41,r0[1]-.4),(52,r0[1]),(73,r0[1])])
key(head, "rotation_euler", 1, [(1,0),(18,.11),(40,.11),(56,0),(73,0)])
for n in "LR":
    e = bpy.data.objects[f"Eye_{n}"]
    key(e, "scale", 2, [(1,1),(27,1),(29,.12),(32,1),(60,1),(62,.12),(65,1),(73,1)])
S.frame_set(1)
W = bpy.data.worlds.new("Room"); S.world = W; W.use_nodes = True
W.node_tree.nodes["Background"].inputs[0].default_value = srgb("3A2A78"); W.node_tree.nodes["Background"].inputs[1].default_value = .75
def lamp(name, at, to, power, size, col):
    d = bpy.data.lights.new(name,"AREA"); d.energy=power; d.size=size; d.color = srgb(col)[:3]
    o = bpy.data.objects.new(name,d); C.objects.link(o); o.location=at
    o.rotation_euler = (Vector(to)-Vector(at)).to_track_quat('-Z','Y').to_euler()
lamp("Key", (.34,-.5,.56), (0,0,.13), 13, .24, "FFF1DC")
lamp("Rim", (-.42,.36,.34), (0,0,.16), 7, .16, "FF4FA3")
lamp("Edge", (.46,.34,.22), (0,0,.14), 4.5, .16, "3FB8FF")
cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera")); C.objects.link(cam); S.camera = cam
cam.data.lens = 62; cam.location = (.36,-.80,.27); cam.rotation_euler = (Vector((0,0,.143))-cam.location).to_track_quat('-Z','Y').to_euler()
S.render.resolution_x, S.render.resolution_y = 1600, 1200
bpy.ops.wm.save_as_mainfile(filepath=out)
