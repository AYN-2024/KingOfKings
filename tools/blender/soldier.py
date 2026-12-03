"""Stand-in rifleman for the soldier look test, built and animated by script.

Run: blender -b --python tools/blender/soldier.py -- assets/units/soldier_standin.glb
Low-poly, flat colours, our own design. One skinned mesh on an armature.
Faces +Y in Blender, which is -Z (forward) in Godot. Height about 1.8 units;
the game scales it to the unit sheet size.
Animations: idle, walk, run, crouch_walk, shoot, reload.
It is a placeholder until the owner's Tripo3D soldier arrives.
"""
import math
import sys

import bpy

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "soldier_standin.glb"
FPS = 30

OLIVE = (0.33, 0.38, 0.22, 1)
VEST = (0.12, 0.13, 0.12, 1)
SKIN = (0.85, 0.66, 0.5, 1)
METAL = (0.08, 0.08, 0.08, 1)
BOOT = (0.1, 0.08, 0.06, 1)
GOGGLE = (0.95, 0.65, 0.2, 1)

bpy.ops.wm.read_factory_settings(use_empty=True)
try:
    bpy.ops.preferences.addon_enable(module="io_scene_gltf2")
except Exception as e:  # bundled and on by default in most builds
    print("gltf addon:", e)
scene = bpy.context.scene
scene.render.fps = FPS

_mats = {}


def _lin(c):
    # colours above are written as seen on screen (sRGB); Blender wants linear
    return ((c / 12.92) if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)


def mat(rgba):
    rgba = (_lin(rgba[0]), _lin(rgba[1]), _lin(rgba[2]), rgba[3])
    key = tuple(round(c, 3) for c in rgba)
    if key not in _mats:
        m = bpy.data.materials.new("m%d" % len(_mats))
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Base Color"].default_value = rgba
        bsdf.inputs["Roughness"].default_value = 0.9
        _mats[key] = m
    return _mats[key]


# ---------- armature ----------
bpy.ops.object.armature_add(enter_editmode=True, location=(0, 0, 0))
arm = bpy.context.object
arm.name = "Soldier"
arm.data.name = "SoldierRig"
eb = arm.data.edit_bones
eb.remove(eb[0])

BONES = {
    # name: (head, tail, parent)
    "hips": ((0, 0, 0.95), (0, 0, 1.1), None),
    "spine": ((0, 0, 1.1), (0, 0, 1.42), "hips"),
    "head": ((0, 0, 1.45), (0, 0, 1.75), "spine"),
    "upper_arm.L": ((-0.24, 0, 1.38), (-0.26, 0, 1.1), "spine"),
    "forearm.L": ((-0.26, 0, 1.1), (-0.26, 0, 0.86), "upper_arm.L"),
    "upper_arm.R": ((0.24, 0, 1.38), (0.26, 0, 1.1), "spine"),
    "forearm.R": ((0.26, 0, 1.1), (0.26, 0, 0.86), "upper_arm.R"),
    "thigh.L": ((-0.11, 0, 0.93), (-0.11, 0, 0.5), "hips"),
    "shin.L": ((-0.11, 0, 0.5), (-0.11, 0, 0.08), "thigh.L"),
    "thigh.R": ((0.11, 0, 0.93), (0.11, 0, 0.5), "hips"),
    "shin.R": ((0.11, 0, 0.5), (0.11, 0, 0.08), "thigh.R"),
    "rifle": ((0.12, 0.18, 1.18), (0.12, 0.5, 1.18), "spine"),
}
for name, (h, t, p) in BONES.items():
    b = eb.new(name)
    b.head = h
    b.tail = t
    if p:
        b.parent = eb[p]
        b.use_connect = False
bpy.ops.object.mode_set(mode="OBJECT")

# ---------- mesh parts, each skinned 100% to one bone ----------
parts = []


def part(kind, bone, loc, scale, color, rot=(0, 0, 0), **kw):
    if kind == "box":
        bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    elif kind == "cyl":
        bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=0.5, depth=1, location=loc, rotation=rot)
    elif kind == "ball":
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=kw.get("sub", 1), radius=0.5, location=loc)
    o = bpy.context.object
    o.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    o.data.materials.append(mat(color))
    vg = o.vertex_groups.new(name=bone)
    vg.add([v.index for v in o.data.vertices], 1.0, "REPLACE")
    parts.append(o)
    return o


# legs
for s, x in (("L", -0.11), ("R", 0.11)):
    part("cyl", "thigh." + s, (x, 0, 0.72), (0.17, 0.17, 0.44), OLIVE)
    part("cyl", "shin." + s, (x, 0, 0.3), (0.14, 0.14, 0.42), OLIVE)
    part("box", "shin." + s, (x, 0.04, 0.05), (0.13, 0.24, 0.1), BOOT)
# body
part("box", "hips", (0, 0, 1.0), (0.34, 0.2, 0.18), OLIVE)
part("box", "spine", (0, 0, 1.25), (0.38, 0.22, 0.34), OLIVE)
part("box", "spine", (0, 0.01, 1.26), (0.42, 0.27, 0.3), VEST)
part("box", "spine", (0, -0.17, 1.24), (0.3, 0.12, 0.3), VEST)  # pack
part("box", "spine", (-0.08, 0.14, 1.2), (0.1, 0.04, 0.12), OLIVE)  # pouches
part("box", "spine", (0.08, 0.14, 1.2), (0.1, 0.04, 0.12), OLIVE)
# head
part("ball", "head", (0, 0, 1.55), (0.19, 0.2, 0.22), SKIN, sub=2)
part("ball", "head", (0, -0.01, 1.62), (0.27, 0.29, 0.2), OLIVE, sub=2)  # helmet
part("box", "head", (0, 0.13, 1.64), (0.18, 0.04, 0.05), GOGGLE)
# arms
for s, x in (("L", -0.25), ("R", 0.25)):
    part("cyl", "upper_arm." + s, (x, 0, 1.24), (0.12, 0.12, 0.28), OLIVE)
    part("cyl", "forearm." + s, (x, 0, 0.98), (0.11, 0.11, 0.26), OLIVE)
    part("ball", "forearm." + s, (x, 0, 0.84), (0.09, 0.09, 0.09), VEST)
# rifle (held at the chest, pointing forward)
part("box", "rifle", (0.12, 0.3, 1.18), (0.06, 0.42, 0.09), METAL)
part("cyl", "rifle", (0.12, 0.6, 1.2), (0.03, 0.03, 0.22), METAL, rot=(math.pi / 2, 0, 0))
part("box", "rifle", (0.12, 0.28, 1.09), (0.04, 0.07, 0.12), METAL)  # magazine
part("box", "rifle", (0.12, 0.06, 1.16), (0.05, 0.14, 0.09), METAL)  # stock

bpy.ops.object.select_all(action="DESELECT")
for o in parts:
    o.select_set(True)
bpy.context.view_layer.objects.active = parts[0]
bpy.ops.object.join()
body = bpy.context.object
body.name = "SoldierMesh"
body.parent = arm
mod = body.modifiers.new("Armature", "ARMATURE")
mod.object = arm

# ---------- animations ----------
pb = arm.pose.bones
for b in pb:
    b.rotation_mode = "XYZ"

# arms reach forward to hold the rifle (rotation about X raises a hanging arm forward)
HOLD = {
    "upper_arm.R": (math.radians(55), 0, math.radians(-8)),
    "forearm.R": (math.radians(35), 0, 0),
    "upper_arm.L": (math.radians(70), 0, math.radians(25)),
    "forearm.L": (math.radians(40), 0, 0),
}


def key(frame, rots, hips_z=0.0):
    for name in pb.keys():
        b = pb[name]
        r = rots.get(name, (0, 0, 0))
        if name in HOLD and name not in rots:
            r = HOLD[name]
        b.rotation_euler = r
        b.keyframe_insert("rotation_euler", frame=frame)
    pb["hips"].location = (0, hips_z, 0)  # bone Y = world Z for a vertical bone
    pb["hips"].keyframe_insert("location", frame=frame)


def action(name, frames):
    arm.animation_data_create()
    act = bpy.data.actions.new(name)
    arm.animation_data.action = act
    for f, rots, hz in frames:
        key(f, rots, hz)
    track = arm.animation_data.nla_tracks.new()
    track.name = name
    track.strips.new(name, int(frames[0][0]), act)
    arm.animation_data.action = None


def deg(x):
    return math.radians(x)


def gait(name, length, swing, knee, lean, bob, crouch=0.0):
    frames = []
    for i in range(5):
        f = 1 + i * length / 4
        ph = i * math.pi / 2
        s = math.sin(ph)
        rots = {
            # sign convention (to verify on the rendered video): + swings forward
            "thigh.L": (deg(-swing * s + crouch * 40), 0, 0),
            "thigh.R": (deg(swing * s + crouch * 40), 0, 0),
            "shin.L": (deg(-knee * max(0.0, -math.cos(ph)) - crouch * 70), 0, 0),
            "shin.R": (deg(-knee * max(0.0, math.cos(ph)) - crouch * 70), 0, 0),
            "spine": (deg(lean), 0, deg(4 * s)),
        }
        hz = -abs(math.cos(ph)) * bob - crouch * 0.3
        frames.append((f, rots, hz))
    action(name, frames)


action("idle", [
    (1, {"spine": (deg(0), 0, 0)}, 0.0),
    (31, {"spine": (deg(3), 0, 0), "head": (deg(-2), 0, deg(4))}, -0.01),
    (61, {"spine": (deg(0), 0, 0)}, 0.0),
])
gait("walk", 30, 25, 30, 4, 0.03)
gait("run", 20, 42, 60, 14, 0.06)
gait("crouch_walk", 36, 18, 25, 18, 0.02, crouch=1.0)
action("shoot", [
    (1, {}, 0.0),
    (3, {"spine": (deg(-6), 0, 0), "head": (deg(-3), 0, 0)}, 0.0),
    (7, {}, 0.0),
])
action("reload", [
    (1, {}, 0.0),
    (10, {"rifle": (0, deg(35), 0), "upper_arm.L": (deg(20), 0, deg(10)), "forearm.L": (deg(60), 0, 0)}, 0.0),
    (25, {"rifle": (0, deg(35), 0), "upper_arm.L": (deg(10), 0, deg(5)), "forearm.L": (deg(20), 0, 0)}, 0.0),
    (38, {"rifle": (0, deg(20), 0), "upper_arm.L": (deg(60), 0, deg(20)), "forearm.L": (deg(50), 0, 0)}, 0.0),
    (46, {}, 0.0),
])

bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(
    filepath=OUT,
    export_format="GLB",
    export_animations=True,
    export_animation_mode="NLA_TRACKS",
    export_skins=True,
    export_yup=True,
)
print("WROTE", OUT, "actions:", [a.name for a in bpy.data.actions])
