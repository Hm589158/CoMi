"""G25 Zombies Z9: the monstrous parts of the CRIMSON OVERLORD, the final boss of round 20.

  python3 tools/blender/overlord_parts.py -- mods/comi_zombies/models [preview.obj preview_out]
  (bpy as a module: pip install bpy==5.2.3)

The boss is the original Engi whisperer avatar (Role20) in a red skin (tools/overlord_skin.py) with
these parts on its bones (OverlordRig). Every part is modelled in the avatar's own rest-pose space
(Blender: x right, -Y the face, Z up; glTF turns it into the avatar's +Z face, Y up), so in the game
a part only needs the inverse of its bone's rest pose. The owner's reference art: a dark crimson
demon knight, no horns or white teeth, glowing red slits for eyes, a jagged glowing grin, a thorned
halo, gold blades. Object names say the bone:
  Head_*  Bip01 Head: an angry brow, two slanted glowing slits for eyes, a jagged glowing grin,
          a gem on the forehead, a halo of thorns behind the head
  LArm_* / RArm_*  Bip01 L / R UpperArm: two curved gold blades on each shoulder
  Back_* / Chest_*  Bip01 Spine1: a torn cape behind, a gem on the chest
Low-poly and faceted like the CoMI avatars, which are unshaded (their textures carry the light): the
light is baked into vertex colours here (a key light from the front-top-left plus a little rim), and
the game draws the parts unshaded with the vertex colours. Materials: Armor, Gold, Cape, Shadow
(plain), Glow, Core (they glow).
With a preview .obj (the avatar's rest pose) it also renders front / side / three-quarter views.
"""
import math
import os
import sys

import bpy
import bmesh   # (after bpy: the bpy module provides it)
from mathutils import Vector, Matrix

ARGS = sys.argv[sys.argv.index("--") + 1:]
OUT = ARGS[0]
PREVIEW_OBJ = ARGS[1] if len(ARGS) > 1 else None
PREVIEW_OUT = ARGS[2] if len(ARGS) > 2 else None
os.makedirs(OUT, exist_ok=True)

COLORS = {
    "Armor": (0.30, 0.035, 0.07),
    "Shadow": (0.05, 0.006, 0.014),
    "Gold": (0.82, 0.47, 0.2),
    "Cape": (0.17, 0.018, 0.045),
    "Glow": (1.0, 0.2, 0.08),
    "Core": (1.0, 0.42, 0.16),
}
LIGHT = Vector((-0.35, -0.75, 0.6)).normalized()   # front-top-left, as the avatar textures are lit


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def material(name):
    m = bpy.data.materials.get(name)
    if m: return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    attr = nt.nodes.new("ShaderNodeVertexColor")
    attr.layer_name = "Col"
    nt.links.new(attr.outputs["Color"], b.inputs["Base Color"])
    if name in ("Glow", "Core"):
        nt.links.new(attr.outputs["Color"], b.inputs["Emission Color"])
        b.inputs["Emission Strength"].default_value = 2.0
    b.inputs["Roughness"].default_value = 0.6
    return m


def finish(bm, name, mat_name, glow=False):
    """bmesh -> object with flat faces and the light baked into the "Col" vertex colours."""
    bm.normal_update()
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons: p.use_smooth = False
    col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    base = Vector(COLORS[mat_name])
    for p in me.polygons:
        n = p.normal
        if glow:
            k = 0.85 + 0.15 * max(0.0, n.dot(LIGHT))
        else:
            k = 0.42 + 0.62 * max(0.0, n.dot(LIGHT)) + 0.18 * max(0.0, n.z)
        c = base * k
        for li in p.loop_indices:
            col.data[li].color = (min(c.x, 1.0), min(c.y, 1.0), min(c.z, 1.0), 1.0)
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    me.materials.append(material(mat_name))
    return o


def ring(bm, center, x_axis, y_axis, r, sides, squash=1.0):
    vs = []
    for i in range(sides):
        a = 2.0 * math.pi * i / sides
        vs.append(bm.verts.new(center + x_axis * (math.cos(a) * r) + y_axis * (math.sin(a) * r * squash)))
    return vs


def frame(d, up_hint=Vector((0, 0, 1))):
    d = d.normalized()
    x = d.cross(up_hint)
    if x.length < 1e-4: x = d.cross(Vector((1, 0, 0)))
    x.normalize()
    y = x.cross(d).normalized()
    return x, y


def tube(name, pts, radii, mat_name, sides=6, squash=1.0, glow=False):
    """A tapering tube along `pts` (radius per point; 0 at the end makes a point)."""
    bm = bmesh.new()
    rings = []
    for i, p in enumerate(pts):
        d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)])
        x, y = frame(d)
        if radii[i] <= 1e-4:
            rings.append([bm.verts.new(p)])
        else:
            rings.append(ring(bm, p, x, y, radii[i], sides, squash))
    for a, b in zip(rings, rings[1:]):
        if len(b) == 1:
            for i in range(len(a)): bm.faces.new((a[i], a[(i + 1) % len(a)], b[0]))
        else:
            for i in range(len(a)):
                bm.faces.new((a[i], a[(i + 1) % len(a)], b[(i + 1) % len(b)], b[i]))
    if len(rings[0]) > 2: bm.faces.new(list(reversed(rings[0])))
    return finish(bm, name, mat_name, glow)


def spike(name, base, tip, r, mat_name, sides=5, glow=False):
    return tube(name, [base, base.lerp(tip, 0.45), tip], [r, r * 0.62, 0.0], mat_name, sides, 1.0, glow)


def curve_pts(p0, p1, p2, p3, n):
    out = []
    for i in range(n + 1):
        t = i / n
        u = 1.0 - t
        out.append(p0 * (u ** 3) + p1 * (3 * u * u * t) + p2 * (3 * u * t * t) + p3 * (t ** 3))
    return out


def prism(name, outline, depth, mat_name, origin, normal, glow=False):
    """A flat plate: `outline` (2D points in the plate's x / y) extruded `depth` along -normal."""
    x, y = frame(normal)
    bm = bmesh.new()
    front = [bm.verts.new(origin + x * p[0] + y * p[1]) for p in outline]
    back = [bm.verts.new(origin + x * p[0] + y * p[1] - normal.normalized() * depth) for p in outline]
    bm.faces.new(front)
    bm.faces.new(list(reversed(back)))
    n = len(outline)
    for i in range(n):
        bm.faces.new((front[(i + 1) % n], front[i], back[i], back[(i + 1) % n]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return finish(bm, name, mat_name, glow)


def mirror_x(v):
    return Vector((-v.x, v.y, v.z))


# ---------------------------------------------------------------- the face surface
# The helmet's face (Blender y, the front is negative) measured by rays from the front at these
# heights (z) and offsets from the middle (x): the face parts follow it, so they sit on the face.
FACE_Z = [1.30, 1.36, 1.42, 1.48, 1.54, 1.60, 1.66, 1.72, 1.78, 1.85, 1.95, 2.05]
FACE_X = [0.0, 0.08, 0.16, 0.24, 0.32, 0.40]
FACE = [
    [-0.43, -0.40, -0.30, -0.21, -0.12, -0.03],
    [-0.46, -0.44, -0.35, -0.25, -0.15, -0.05],
    [-0.47, -0.45, -0.38, -0.29, -0.20, -0.08],
    [-0.61, -0.53, -0.39, -0.30, -0.22, -0.10],
    [-0.60, -0.58, -0.40, -0.32, -0.25, 0.03],
    [-0.58, -0.56, -0.43, -0.33, -0.25, -0.02],
    [-0.57, -0.55, -0.53, -0.47, -0.26, -0.07],
    [-0.55, -0.53, -0.51, -0.45, -0.39, -0.33],
    [-0.54, -0.52, -0.49, -0.44, -0.38, -0.29],
    [-0.52, -0.50, -0.47, -0.42, -0.29, -0.15],
    [-0.44, -0.39, -0.34, -0.23, -0.09, 0.0],
    [-0.23, -0.18, -0.16, 0.20, 0.2, 0.2],
]


def _lerp_idx(axis, v):
    v = min(max(v, axis[0]), axis[-1])
    for i in range(len(axis) - 1):
        if v <= axis[i + 1]: return i, (v - axis[i]) / (axis[i + 1] - axis[i])
    return len(axis) - 2, 1.0


def face_y(x, z):
    i, tz = _lerp_idx(FACE_Z, z)
    j, tx = _lerp_idx(FACE_X, abs(x))
    a = FACE[i][j] * (1 - tx) + FACE[i][j + 1] * tx
    b = FACE[i + 1][j] * (1 - tx) + FACE[i + 1][j + 1] * tx
    return a * (1 - tz) + b * tz


def face_plate(name, x0, x1, bottom, top, out, depth, mat_name, cols=10, glow=False, front_bulge=None):
    """A plate lying on the face from x0 to x1, between bottom(x) and top(x) (heights), standing
    `out(x)` in front of the face and `depth` thick (into the face)."""
    bm = bmesh.new()
    fr, bk = [], []
    for c in range(cols + 1):
        x = x0 + (x1 - x0) * c / cols
        col_f, col_b = [], []
        for z in (bottom(x), top(x)):
            y = face_y(x, z) - out(x)
            col_f.append(bm.verts.new(Vector((x, y, z))))
            col_b.append(bm.verts.new(Vector((x, y + depth, z))))
        fr.append(col_f); bk.append(col_b)
    for c in range(cols):
        bm.faces.new((fr[c][0], fr[c + 1][0], fr[c + 1][1], fr[c][1]))          # front
        bm.faces.new((bk[c][1], bk[c + 1][1], bk[c + 1][0], bk[c][0]))          # back
        bm.faces.new((fr[c][1], fr[c + 1][1], bk[c + 1][1], bk[c][1]))          # top
        bm.faces.new((bk[c][0], bk[c + 1][0], fr[c + 1][0], fr[c][0]))          # bottom
    for c, sgn in ((0, 1), (cols, -1)):
        f = (fr[c][0], fr[c][1], bk[c][1], bk[c][0])
        bm.faces.new(f if sgn > 0 else tuple(reversed(f)))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return finish(bm, name, mat_name, glow)


# ---------------------------------------------------------------- the parts (avatar rest space)
def tri(x, period):
    """A triangle wave 0..1..0 over `period` (the teeth of the grin)."""
    t = (x / period) % 1.0
    return 1.0 - abs(2.0 * t - 1.0)


def closed_tube(name, pts, r, mat_name, sides=5, glow=False):
    return tube(name, pts + [pts[0], pts[1]], [r] * (len(pts) + 2), mat_name, sides, 1.0, glow)


def build():
    made = []
    # the face in the shadow of the hood: dark, so the slits and the grin burn out of it
    # (a shield shape: a pointed chin, the cheeks swept up, so it reads as a shadowed face, not a box)
    made.append(face_plate("Head_Face", -0.30, 0.30, lambda x: 1.30 + 0.35 * abs(x) + 1.2 * x * x, lambda x: 1.66 + 0.25 * abs(x),
        lambda x: 0.03 + 0.06 * max(0.0, 1.0 - abs(x) / 0.12), 0.12, "Shadow", 24))   # (over the helmet's nose ridge)
    for s in (1.0, -1.0):
        side = "L" if s > 0 else "R"
        # the eyes: thin slanted slits, the inner ends low (a glare), a hot core in a dark socket
        xi, xo = 0.06 * s, 0.25 * s
        lo, hi = (xi, xo) if s > 0 else (xo, xi)
        mid = lambda x: 1.598 + 0.26 * (abs(x) - 0.06)
        half = lambda x: 0.009 + 0.03 * max(0.0, min(1.0, 1.0 - (abs(x) - 0.06) / 0.19)) ** 0.8
        made.append(face_plate("Head_Socket" + side, lo - 0.02, hi + 0.02,
            lambda x: mid(x) - half(x) - 0.024, lambda x: mid(x) + half(x) + 0.02, lambda x: 0.04, 0.05, "Shadow", 8))
        made.append(face_plate("Head_Eye" + side, lo, hi, lambda x: mid(x) - half(x), lambda x: mid(x) + half(x),
            lambda x: 0.052, 0.05, "Glow", 8, True))
        made.append(face_plate("Head_EyeCore" + side, lo + 0.02 * (1 if s > 0 else 0), hi - 0.02 * (0 if s > 0 else 1),
            lambda x: mid(x) - half(x) * 0.4, lambda x: mid(x) + half(x) * 0.4, lambda x: 0.059, 0.05, "Core", 8, True))
        # the shoulder blades: gold, curving up and in like a high collar, a smaller one swept back
        p0 = Vector((0.40 * s, 0.03, 1.10))
        pts = curve_pts(p0, p0 + Vector((0.20 * s, 0.0, 0.18)), p0 + Vector((0.32 * s, -0.04, 0.46)), p0 + Vector((0.20 * s, -0.08, 0.66)), 8)
        n = len(pts) - 1
        made.append(tube("%sArm_Blade0" % side, pts, [0.11 * (1.0 - (i / n) ** 1.2) for i in range(n)] + [0.0], "Gold", 5, 0.5))
        p1 = Vector((0.44 * s, 0.10, 1.02))
        pts = curve_pts(p1, p1 + Vector((0.20 * s, 0.10, 0.02)), p1 + Vector((0.36 * s, 0.16, 0.14)), p1 + Vector((0.44 * s, 0.14, 0.30)), 6)
        n = len(pts) - 1
        made.append(tube("%sArm_Blade1" % side, pts, [0.075 * (1.0 - (i / n) ** 1.2) for i in range(n)] + [0.0], "Gold", 5, 0.5))
    # the brow: a heavy V over the slits, lowest in the middle
    made.append(face_plate("Head_Brow", -0.33, 0.33, lambda x: 1.652 + 0.2 * abs(x), lambda x: 1.712 + 0.25 * abs(x),
        lambda x: 0.06, 0.09, "Armor", 16))
    # the grin: a wide jagged slit that curls up at the corners, glowing, in a dark mouth
    W = 0.185
    c = lambda x: 1.405 + 1.3 * x * x
    h = lambda x: 0.012 + 0.036 * max(0.0, 1.0 - (x / W) ** 2)
    made.append(face_plate("Head_Mouth", -W - 0.02, W + 0.02, lambda x: c(x) - h(x) - 0.014, lambda x: c(x) + h(x) + 0.014,
        lambda x: 0.036 + 0.06 * max(0.0, 1.0 - abs(x) / 0.12), 0.05, "Shadow", 24))
    P = 0.046
    made.append(face_plate("Head_Grin", -W, W, lambda x: c(x) - h(x) + 0.75 * h(x) * tri(x + P * 0.5, P),
        lambda x: c(x) + h(x) - 0.75 * h(x) * tri(x, P), lambda x: 0.047 + 0.06 * max(0.0, 1.0 - abs(x) / 0.12), 0.05, "Glow", 64, True))
    # a gem on the forehead in a gold setting
    fy = face_y(0.0, 1.80)
    dia = lambda w, t: [(0.0, -t), (w, 0.0), (0.0, t), (-w, 0.0)]
    made.append(prism("Head_GemSet", dia(0.062, 0.11), 0.04, "Gold", Vector((0.0, fy - 0.025, 1.80)), Vector((0.0, -1.0, 0.15)).normalized()))
    made.append(prism("Head_Gem", dia(0.042, 0.08), 0.04, "Glow", Vector((0.0, fy - 0.045, 1.80)), Vector((0.0, -1.0, 0.15)).normalized(), True))
    # the halo: a ring of thorns behind the head, the longest thorn and a gem at the top
    C = Vector((0.0, 0.56, 1.80))
    R = 0.62
    ring_pts = [C + Vector((math.cos(a) * R, 0.0, math.sin(a) * R)) for a in [2.0 * math.pi * i / 28 for i in range(28)]]
    made.append(closed_tube("Head_Halo", ring_pts, 0.024, "Glow", 5, True))
    for i, deg in enumerate([10, 35, 62, 90, 118, 145, 170, 200, 340]):
        a = math.radians(deg)
        d = Vector((math.cos(a), 0.0, math.sin(a)))
        ln = 0.26 if deg == 90 else (0.17 if deg in (62, 118) else 0.12)
        base = C + d * R
        made.append(spike("Head_Thorn%d" % i, base, base + d * ln, 0.035, "Glow", 4, True))
    top = C + Vector((0.0, 0.0, R + 0.30))
    made.append(prism("Head_HaloGem", dia(0.05, 0.085), 0.03, "Core", top, Vector((0.0, -1.0, 0.0)), True))
    # a gem on the chest
    made.append(prism("Chest_GemSet", dia(0.07, 0.115), 0.04, "Gold", Vector((0.0, -0.385, 0.90)), Vector((0.0, -1.0, 0.1)).normalized()))
    made.append(prism("Chest_Gem", dia(0.048, 0.085), 0.04, "Glow", Vector((0.0, -0.405, 0.90)), Vector((0.0, -1.0, 0.1)).normalized(), True))
    # the torn cape: from the shoulders, flaring back and out, ragged at the hem (both sides drawn)
    cols, rows = 12, 6
    bm = bmesh.new()
    grid = []
    for r in range(rows + 1):
        t = r / rows
        line = []
        for k in range(cols + 1):
            u = k / cols * 2.0 - 1.0
            w = 0.36 + 0.26 * t
            z = 1.12 - 0.95 * t
            if r == rows: z -= 0.2 * tri(k * 0.5, 1.0) + 0.04 * (k % 3)
            y = 0.22 + 0.30 * t - 0.14 * u * u
            line.append(bm.verts.new(Vector((u * w, y, z))))
        grid.append(line)
    for r in range(rows):
        for k in range(cols):
            q = (grid[r][k], grid[r][k + 1], grid[r + 1][k + 1], grid[r + 1][k])
            bm.faces.new(q)
            bm.faces.new(tuple(reversed([bm.verts.new(v.co + Vector((0.0, 0.012, 0.0))) for v in q])))
    made.append(finish(bm, "Back_Cape", "Cape"))
    return made


def preview(parts):
    bpy.ops.wm.obj_import(filepath=PREVIEW_OBJ, forward_axis="NEGATIVE_Z", up_axis="Y")
    for m in bpy.data.materials:
        if not m.use_nodes or m.name in COLORS: continue
        b = m.node_tree.nodes.get("Principled BSDF")
        if b and b.inputs["Base Color"].is_linked:
            m.node_tree.links.new(b.inputs["Base Color"].links[0].from_socket, b.inputs["Emission Color"])
            b.inputs["Emission Strength"].default_value = 0.8
    for name in COLORS:   # the parts as the game draws them: their vertex colours, unlit
        m = bpy.data.materials[name]
        b = m.node_tree.nodes["Principled BSDF"]
        src = b.inputs["Base Color"].links[0].from_socket
        m.node_tree.links.new(src, b.inputs["Emission Color"])
        b.inputs["Emission Strength"].default_value = 1.0
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"; sc.cycles.samples = 16; sc.cycles.device = "CPU"
    sc.render.resolution_x = 600; sc.render.resolution_y = 760
    w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.3, 0.32, 0.35, 1)
    for name, loc in [("front", (0, -5, 1.4)), ("side", (5, 0, 1.4)), ("q", (3.2, -3.6, 2.0))]:
        cam = bpy.data.cameras.new(name); cam.type = "ORTHO"; cam.ortho_scale = 3.0
        o = bpy.data.objects.new(name, cam); sc.collection.objects.link(o)
        o.location = loc
        o.rotation_euler = (Vector((0, 0, 1.35)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        sc.camera = o
        sc.render.filepath = PREVIEW_OUT + "_" + name + ".png"
        bpy.ops.render.render(write_still=True)


reset()
parts = build()
bpy.ops.object.select_all(action="DESELECT")
for o in parts: o.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "overlord_parts.glb"), export_format="GLB", use_selection=True,
    export_yup=True, export_apply=True, export_vertex_color="ACTIVE", export_all_vertex_colors=False)
print("exported %d parts" % len(parts))
if PREVIEW_OBJ: preview(parts)
