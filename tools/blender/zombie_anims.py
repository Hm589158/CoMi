"""G25 Zombies (Extended): zombie animations authored in Blender on the original Biped skeleton.

The armature is rebuilt from tools/zombies/src/rig.json (bone heads in Godot skeleton space,
exported by tools/zombies/export_zombie_src.gd). Each key pose is written as per-bone rotations
relative to the parent, about rest-pose world axes (Godot axes: the character faces +Z, +X is its
left, +Y up), so a key reads like "lean the spine 14 deg forward, lift the left arm forward".
Blender keys them as pose quaternions, interpolates (Bezier F-curves), and every frame is evaluated
and written out as world-space rotation deltas per bone (Godot axes) plus the hip offset:
tools/zombies/build_zombie_anims.gd turns those into an AnimationLibrary for the original rig.

  python3 tools/blender/zombie_anims.py -- tools/zombies/src/rig.json tools/zombies/src/zombie_anims.json
"""
import json
import math
import sys

import bpy
from mathutils import Matrix, Quaternion, Vector

RIG, OUT = sys.argv[sys.argv.index("--") + 1:][:2]
FPS = 30
# Godot (x, y, z) -> Blender (x, -z, y): a proper rotation, so angles keep their sign.
C = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))
CI = C.inverted()


def g2b(v):
    return C @ Vector(v)


AX = {"X": Vector((1, 0, 0)), "Y": Vector((0, 1, 0)), "Z": Vector((0, 0, 1))}


def rot(spec):
    """[(axis, degrees), ...] applied in order, about rest world axes (Godot) -> Blender 3x3."""
    m = Matrix.Identity(3)
    for axis, deg in spec:
        m = Matrix.Rotation(math.radians(deg), 3, g2b(AX[axis])) @ m
    return m


# ---------------------------------------------------------------- poses
L_ARM, R_ARM = "Bip01 L UpperArm", "Bip01 R UpperArm"
L_FORE, R_FORE = "Bip01 L Forearm", "Bip01 R Forearm"
L_THIGH, R_THIGH = "Bip01 L Thigh", "Bip01 R Thigh"
L_CALF, R_CALF = "Bip01 L Calf", "Bip01 R Calf"
L_FOOT, R_FOOT = "Bip01 L Foot", "Bip01 R Foot"
SPINE, SPINE1, NECK, HEAD = "Bip01 Spine", "Bip01 Spine1", "Bip01 Neck", "Bip01 Head"
HIPS = "Bip01"


def arms_forward(l_up=20, r_up=10, l_in=8, r_in=8, l_elbow=10, r_elbow=15):
    """Both arms reaching forward (the classic zombie reach); *_up lifts above the rest droop."""
    return {
        L_ARM: [("Y", -82 + l_in), ("X", -l_up)],
        R_ARM: [("Y", 82 - r_in), ("X", -r_up)],
        L_FORE: [("X", -l_elbow)],
        R_FORE: [("X", -r_elbow)],
    }


def legs(l_thigh, r_thigh, l_calf, r_calf, l_foot=0, r_foot=0):
    """thigh > 0 swings the leg forward; calf > 0 bends the knee (shin back)."""
    return {
        L_THIGH: [("X", -l_thigh)], R_THIGH: [("X", -r_thigh)],
        L_CALF: [("X", l_calf)], R_CALF: [("X", r_calf)],
        L_FOOT: [("X", l_foot)], R_FOOT: [("X", r_foot)],
    }


def pose(*parts, hips=(0.0, 0.0, 0.0), **extra):
    p = {"_hips": list(hips)}
    for part in parts:
        p.update(part)
    p.update(extra)
    return p


def walk_key(side, lean=14, sway=6, head=12, arm_bob=0):
    """Contact pose of the shamble; side = 1: left foot forward."""
    s = side
    return pose(
        arms_forward(l_up=18 + arm_bob * s, r_up=6 - arm_bob * s),
        legs(22 * s if s > 0 else -16, 22 if s < 0 else -14, 6 if s > 0 else 28, 6 if s < 0 else 24, 8, 8),
        {SPINE: [("X", lean), ("Z", sway * s), ("Y", 6 * s)], NECK: [("X", 6)],
         HEAD: [("X", 10), ("Z", head * s)]},
        hips=(0.03 * s, -0.04, 0.0))


def walk_pass(side, lean=14):
    return pose(
        arms_forward(l_up=14, r_up=9),
        legs(4 if side > 0 else -2, -2 if side > 0 else 4, 8 if side > 0 else 42, 42 if side > 0 else 8),
        {SPINE: [("X", lean + 2)], NECK: [("X", 6)], HEAD: [("X", 14), ("Z", -4 * side)]},
        hips=(0.0, 0.02, 0.0))


def run_key(side):
    s = side
    return pose(
        {L_ARM: [("Y", -70), ("X", -40 + 25 * s)], R_ARM: [("Y", 70), ("X", -40 - 25 * s)],
         L_FORE: [("X", -30)], R_FORE: [("X", -30)]},
        legs(40 if s > 0 else -30, 40 if s < 0 else -30, 10 if s > 0 else 75, 10 if s < 0 else 75, 10, 10),
        {SPINE: [("X", 28), ("Y", 10 * s)], NECK: [("X", -8)], HEAD: [("X", -6), ("Z", 8 * s)]},
        hips=(0.0, -0.06, 0.0))


def run_pass(side):
    return pose(
        {L_ARM: [("Y", -70), ("X", -45)], R_ARM: [("Y", 70), ("X", -45)], L_FORE: [("X", -30)], R_FORE: [("X", -30)]},
        legs(5 if side > 0 else 0, 0 if side > 0 else 5, 15 if side > 0 else 95, 95 if side > 0 else 15),
        {SPINE: [("X", 30)], NECK: [("X", -8)], HEAD: [("X", -6)]},
        hips=(0.0, 0.05, 0.0))


STAND = pose(arms_forward(), legs(0, 0, 4, 4), {SPINE: [("X", 12)], HEAD: [("X", 10), ("Z", 8)]})

ANIMS = {
    # name: (loop, [(frame, pose), ...])
    "ZWalk": (True, [(0, walk_key(1)), (9, walk_pass(1)), (18, walk_key(-1)), (27, walk_pass(-1)), (36, walk_key(1))]),
    "ZRun": (True, [(0, run_key(1)), (5, run_pass(1)), (10, run_key(-1)), (15, run_pass(-1)), (20, run_key(1))]),
    "ZIdle": (True, [
        (0, STAND),
        (30, pose(arms_forward(l_up=12, r_up=2), legs(0, 0, 6, 4), {SPINE: [("X", 16), ("Z", -5)], HEAD: [("X", 16), ("Z", -14)]}, hips=(0, -0.02, 0))),
        (60, STAND)]),
    # the hit lands at frame 13 (0.43 s)
    "ZAttack": (False, [
        (0, pose(arms_forward(l_up=20, r_up=14), legs(10, -8, 6, 14), {SPINE: [("X", 14)], HEAD: [("X", 8)]})),
        (8, pose(arms_forward(l_up=95, r_up=90, l_elbow=40, r_elbow=40), legs(14, -10, 6, 18),
                 {SPINE: [("X", -10)], NECK: [("X", -6)], HEAD: [("X", -10)]}, hips=(0, 0.02, 0))),
        (13, pose(arms_forward(l_up=-25, r_up=-20, l_in=26, r_in=26, l_elbow=5, r_elbow=5), legs(26, -14, 10, 30),
                  {SPINE: [("X", 34), ("Y", 8)], NECK: [("X", 10)], HEAD: [("X", 14)]}, hips=(0, -0.08, 0.12))),
        (19, pose(arms_forward(l_up=-15, r_up=-10, l_in=20, r_in=20), legs(22, -12, 10, 26),
                  {SPINE: [("X", 30)], HEAD: [("X", 14)]}, hips=(0, -0.06, 0.1))),
        (27, pose(arms_forward(l_up=20, r_up=14), legs(10, -8, 6, 14), {SPINE: [("X", 14)], HEAD: [("X", 8)]}))]),
    # climbs out of the floor: the hips start 1.8 m down, the arms reach up and claw
    "ZRise": (False, [
        (0, pose({L_ARM: [("Y", -60), ("X", -150)], R_ARM: [("Y", 60), ("X", -140)], L_FORE: [("X", -20)], R_FORE: [("X", -20)]},
                 legs(60, 40, 110, 100), {SPINE: [("X", -20)], HEAD: [("X", -30)]}, hips=(0, -1.8, 0))),
        (14, pose({L_ARM: [("Y", -70), ("X", -110)], R_ARM: [("Y", 70), ("X", -150)], L_FORE: [("X", -40)], R_FORE: [("X", -10)]},
                  legs(60, 40, 110, 100), {SPINE: [("X", -10), ("Z", 10)], HEAD: [("X", -20), ("Z", 15)]}, hips=(0, -1.1, 0))),
        (28, pose({L_ARM: [("Y", -80), ("X", -40)], R_ARM: [("Y", 80), ("X", -70)], L_FORE: [("X", -50)], R_FORE: [("X", -40)]},
                  legs(70, 20, 100, 60), {SPINE: [("X", 40), ("Z", -8)], HEAD: [("X", 10), ("Z", -10)]}, hips=(0, -0.55, 0.05))),
        (40, pose(arms_forward(l_up=10, r_up=0), legs(30, -6, 40, 10), {SPINE: [("X", 26)], HEAD: [("X", 14), ("Z", 16)]}, hips=(0, -0.15, 0))),
        (50, STAND)]),
    "ZHit": (False, [
        (0, STAND),
        (3, pose(arms_forward(l_up=40, r_up=-10, l_in=-20, r_in=-30), legs(0, 0, 10, 10),
                 {SPINE: [("X", -14), ("Y", 12)], HEAD: [("X", -24), ("Z", -14)]}, hips=(0, 0, -0.08))),
        (10, STAND)]),
    "ZDeath": (False, [
        (0, STAND),
        (8, pose(arms_forward(l_up=50, r_up=30, l_in=-20, r_in=-20), legs(30, 10, 60, 40),
                 {SPINE: [("X", -18)], HEAD: [("X", -30)]}, hips=(0, -0.2, 0))),
        (18, pose({L_ARM: [("Y", -40), ("X", -40)], R_ARM: [("Y", 50), ("X", -20)]}, legs(60, 50, 120, 110),
                  {HIPS: [("X", 25)], SPINE: [("X", 30)], HEAD: [("X", 20)]}, hips=(0, -0.45, 0.1))),
        (30, pose({L_ARM: [("Y", -10), ("X", -80)], R_ARM: [("Y", 20), ("X", -70)]}, legs(10, 20, 20, 30),
                  {HIPS: [("X", 84)], SPINE: [("X", 6)], HEAD: [("X", -20), ("Z", 30)]}, hips=(0, -0.38, 0.55))),
        (36, pose({L_ARM: [("Y", -10), ("X", -85)], R_ARM: [("Y", 20), ("X", -75)]}, legs(8, 18, 15, 25),
                  {HIPS: [("X", 88)], SPINE: [("X", 2)], HEAD: [("X", -22), ("Z", 34)]}, hips=(0, -0.40, 0.58)))]),
}

# ---------------------------------------------------------------- armature
rig = json.load(open(RIG))
bones = rig["bones"]
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = FPS
arm = bpy.data.armatures.new("Biped")
ob = bpy.data.objects.new("Biped", arm)
scene.collection.objects.link(ob)
bpy.context.view_layer.objects.active = ob
bpy.ops.object.mode_set(mode="EDIT")
heads = [g2b(b["head"]) for b in bones]
for i, b in enumerate(bones):
    eb = arm.edit_bones.new(b["name"])
    eb.head = heads[i]
    kids = [heads[j] for j, c in enumerate(bones) if c["parent"] == i and (heads[j] - heads[i]).length > 0.02]
    tail = sum(kids, Vector()) / len(kids) if kids else None
    if tail is None:
        par = b["parent"]
        d = (heads[i] - heads[par]) if par >= 0 and (heads[i] - heads[par]).length > 0.02 else Vector((0, 0, 1))
        tail = heads[i] + d.normalized() * 0.08
    eb.tail = tail
for i, b in enumerate(bones):
    if b["parent"] >= 0:
        arm.edit_bones[b["name"]].parent = arm.edit_bones[bones[b["parent"]]["name"]]
bpy.ops.object.mode_set(mode="POSE")
rest = {pb.name: pb.bone.matrix_local.to_3x3() for pb in ob.pose.bones}
for pb in ob.pose.bones:
    pb.rotation_mode = "QUATERNION"

out = {"fps": FPS, "anims": {}}
for name, (loop, keys) in ANIMS.items():
    act = bpy.data.actions.new(name)
    ob.animation_data_create()
    ob.animation_data.action = act
    for frame, p in keys:
        for pb in ob.pose.bones:
            d = rot(p.get(pb.name, []))
            r = rest[pb.name]
            pb.rotation_quaternion = (r.inverted() @ d @ r).to_quaternion()
            pb.keyframe_insert("rotation_quaternion", frame=frame)
        hp = ob.pose.bones[HIPS]
        hp.location = rest[HIPS].inverted() @ g2b(p["_hips"])
        hp.keyframe_insert("location", frame=frame)
    last = keys[-1][0]
    frames = {"loop": loop, "length": last / FPS, "bones": {pb.name: [] for pb in ob.pose.bones}, "hips": []}
    for f in range(0, last + 1):
        scene.frame_set(f)
        for pb in ob.pose.bones:
            w = pb.matrix.to_3x3() @ rest[pb.name].inverted()     # armature-space rotation delta
            q = (CI @ w @ C).to_quaternion()                       # back to Godot axes
            frames["bones"][pb.name].append([round(q.x, 5), round(q.y, 5), round(q.z, 5), round(q.w, 5)])
        hp = ob.pose.bones[HIPS]
        off = CI @ (hp.matrix.translation - hp.bone.head_local)
        frames["hips"].append([round(off.x, 4), round(off.y, 4), round(off.z, 4)])
    out["anims"][name] = frames
    print("ANIM", name, last + 1, "frames")

json.dump(out, open(OUT, "w"), separators=(",", ":"))
print("WROTE", OUT)
