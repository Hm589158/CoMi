"""G25 Zombies (Extended): builds the zombies-mode station props in Blender and exports them as glTF.

  python3 tools/blender/zombie_props.py -- mods/comi_zombies/models [pap_machine ...]   (default: all)
  (bpy as a module: pip install bpy==5.2.3)

Low-poly, bevelled, in the chunky sci-fi look of the CoMI maps. Every prop uses the same named
materials so the game can recolour them per station (zombie_stations.gd): Body (the station colour),
Trim (dark gunmetal), Glow (emissive strips, the station's light colour), Glass, Wood.
The front of every prop faces Blender -Y, which is +Z in Godot.

  perk_machine.glb  a drink dispenser: body, a recessed screen (the perk icon sits on it in game),
                    a lit sign box on top, neon edge strips, a dispenser hatch and a bottle
  pap_machine.glb   the weapon upgrader (Z8, rebuilt): a stepped plinth with hazard stripes, an
                    armoured housing with riveted side plates and vents, a lit intake between two
                    steel rollers, a control console with gauges and buttons, hydraulic pistons
                    either side, a glass core chamber on top (an energy core held in steel rings,
                    a domed cap and a lightning rod), exhaust stacks and cables at the back
  mystery_box.glb   a reinforced crate with a separate "Lid" node hinged at its back edge
  wall_rack.glb     the wall-buy board: a framed panel with two hooks and a lit rim
"""
import math
import os
import sys

import bpy

OUT = sys.argv[sys.argv.index("--") + 1]
os.makedirs(OUT, exist_ok=True)

MATS = {
    "Body": ((0.8, 0.8, 0.8, 1.0), 0.45, 0.2, None),
    "Trim": ((0.09, 0.1, 0.12, 1.0), 0.4, 0.8, None),
    "Glow": ((1.0, 1.0, 1.0, 1.0), 0.3, 0.0, 3.0),
    "Glass": ((0.55, 0.85, 1.0, 1.0), 0.05, 0.0, 0.6),
    "Wood": ((0.36, 0.2, 0.09, 1.0), 0.8, 0.0, None),
    "Screen": ((0.03, 0.05, 0.08, 1.0), 0.2, 0.3, None),
    "Steel": ((0.56, 0.58, 0.62, 1.0), 0.28, 1.0, None),
    "Hazard": ((0.95, 0.68, 0.06, 1.0), 0.55, 0.1, None),
    "Rubber": ((0.025, 0.025, 0.03, 1.0), 0.85, 0.0, None),
}


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def mat(name):
    m = bpy.data.materials.get(name)
    if m: return m
    col, rough, metal, emit = MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = col
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit:
        b.inputs["Emission Color"].default_value = col
        b.inputs["Emission Strength"].default_value = emit
    return m


def box(name, size, loc, material, bevel=0.04, parent=None):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    if bevel > 0.0:
        md = o.modifiers.new("bevel", "BEVEL")
        md.width = bevel
        md.segments = 2
        md.limit_method = "ANGLE"
    o.data.materials.append(mat(material))
    if parent: o.parent = parent
    return o


def cyl(name, r, depth, loc, material, rot=(0.0, 0.0, 0.0), verts=16, parent=None):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=depth, location=loc, rotation=rot)
    o = bpy.context.active_object
    o.name = name
    o.data.materials.append(mat(material))
    md = o.modifiers.new("bevel", "BEVEL")
    md.width = min(r * 0.2, 0.03)
    md.segments = 2
    md.limit_method = "ANGLE"
    if parent: o.parent = parent
    return o


def half_cyl(name, r, length, loc, material, zscale=1.0, segs=16):
    """A closed half cylinder lying along X, its flat side down (a chest lid)."""
    verts = []
    for x in (-length * 0.5, length * 0.5):
        for i in range(segs + 1):
            a = math.pi * i / segs
            verts.append((x, r * math.cos(a), r * math.sin(a) * zscale))
    n = segs + 1
    faces = [(i, i + 1, n + i + 1, n + i) for i in range(segs)]   # the curved top
    faces.append(tuple(range(n))[::-1])                              # end caps
    faces.append(tuple(range(n, 2 * n)))
    faces.append((0, n, 2 * n - 1, n - 1))                           # the flat bottom
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.update()
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    o.location = loc
    o.data.materials.append(mat(material))
    return o


def smooth_all():
    for o in bpy.data.objects:
        if o.type == "MESH":
            for p in o.data.polygons: p.use_smooth = True
            o.data.shade_auto_smooth() if hasattr(o.data, "shade_auto_smooth") else None


def export(name):
    for o in bpy.data.objects:
        if o.type == "MESH" and o.modifiers:
            bpy.context.view_layer.objects.active = o
            for md in list(o.modifiers):
                bpy.ops.object.modifier_apply(modifier=md.name)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), export_format="GLB",
                              export_apply=True, export_yup=True, export_lights=False, export_cameras=False)
    print("wrote", name)


# ---------------------------------------------------------------- perk machine (1.1 x 0.75 x 2.3)
def perk_machine():
    reset()
    box("Base", (1.2, 0.85, 0.14), (0, 0, 0.07), "Trim", 0.03)
    box("Body", (1.1, 0.75, 1.95), (0, 0, 1.11), "Body", 0.07)
    box("ScreenFrame", (0.86, 0.06, 1.0), (0, -0.37, 1.42), "Trim", 0.03)
    box("Screen", (0.74, 0.04, 0.88), (0, -0.39, 1.42), "Screen", 0.0)
    box("Hatch", (0.6, 0.08, 0.32), (0, -0.37, 0.52), "Trim", 0.03)
    box("HatchGlow", (0.5, 0.02, 0.06), (0, -0.415, 0.62), "Glow", 0.0)
    bpy.ops.mesh.primitive_cylinder_add(vertices=12, radius=0.06, depth=0.2, location=(0.12, -0.33, 0.5))
    b = bpy.context.active_object; b.name = "Bottle"; b.data.materials.append(mat("Glass"))
    bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=0.025, depth=0.08, location=(0.12, -0.33, 0.63))
    c = bpy.context.active_object; c.name = "Cap"; c.data.materials.append(mat("Trim"))
    for side in (-1, 1):
        box("Strip%d" % side, (0.05, 0.05, 1.7), (side * 0.53, -0.36, 1.1), "Glow", 0.0)
        box("Rail%d" % side, (0.08, 0.7, 0.08), (side * 0.56, 0.0, 2.05), "Trim", 0.02)
    box("Sign", (1.25, 0.6, 0.42), (0, 0.0, 2.33), "Trim", 0.05)
    box("SignFace", (1.1, 0.04, 0.28), (0, -0.29, 2.33), "Glow", 0.0)
    for side in (-1, 1):
        cyl("Lamp%d" % side, 0.07, 0.08, (side * 0.48, -0.1, 2.58), "Glow")
    box("Vent", (0.7, 0.02, 0.05), (0, -0.38, 0.27), "Trim", 0.0)
    box("Vent2", (0.7, 0.02, 0.05), (0, -0.38, 0.19), "Trim", 0.0)
    smooth_all()
    export("perk_machine")


# ---------------------------------------------------------------- Power Forge (2.6 x 1.6 x 3.0)
def tube(name, pts, r, material):
    """A cable / pipe along the points (a bevelled curve, made a mesh)."""
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = r
    cu.bevel_resolution = 3
    sp = cu.splines.new("BEZIER")
    sp.bezier_points.add(len(pts) - 1)
    for bp, p in zip(sp.bezier_points, pts):
        bp.co = p
        bp.handle_left_type = bp.handle_right_type = "AUTO"
    o = bpy.data.objects.new(name, cu)
    bpy.context.collection.objects.link(o)
    o.data.materials.append(mat(material))
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    bpy.ops.object.convert(target="MESH")
    return bpy.context.active_object


def torus(name, R, r, loc, material, rot=(0.0, 0.0, 0.0), seg=20):
    bpy.ops.mesh.primitive_torus_add(major_radius=R, minor_radius=r, major_segments=seg, minor_segments=8,
                                     location=loc, rotation=rot)
    o = bpy.context.active_object
    o.name = name
    o.data.materials.append(mat(material))
    return o


def sphere(name, r, loc, material, seg=16):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=seg, ring_count=seg // 2, radius=r, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.data.materials.append(mat(material))
    return o


def pap_machine():
    reset()
    F = -0.62   # the housing's front face (Blender -Y is the front)
    # the stepped plinth, hazard stripes along its front step
    box("Plinth", (2.7, 1.65, 0.16), (0, 0, 0.08), "Trim", 0.03)
    box("PlinthStep", (2.45, 1.45, 0.26), (0, 0.02, 0.29), "Steel", 0.03)
    for i in range(10):
        x = -1.08 + i * 0.24
        box("Stripe%d" % i, (0.2, 0.03, 0.2), (x, -0.72, 0.29), "Hazard" if i % 2 == 0 else "Rubber", 0.0)
    box("PlinthGlow", (2.3, 0.02, 0.04), (0, -0.735, 0.43), "Glow", 0.0)
    # the housing: armoured body, riveted side plates, vents
    box("Housing", (2.1, 1.24, 1.15), (0, 0, 1.0), "Body", 0.08)
    box("Brow", (2.22, 1.34, 0.12), (0, 0, 1.6), "Trim", 0.03)
    box("Skirt", (2.2, 1.32, 0.1), (0, 0, 0.47), "Trim", 0.03)
    for side in (-1, 1):
        box("SidePlate%d" % side, (0.06, 1.0, 0.9), (side * 1.07, 0, 1.02), "Trim", 0.02)
        for k in range(4):
            box("Vent%d_%d" % (side, k), (0.03, 0.62, 0.05), (side * 1.105, 0.05, 0.82 + k * 0.12), "Steel", 0.0)
        for (y, z) in ((-0.42, 0.65), (0.42, 0.65), (-0.42, 1.38), (0.42, 1.38)):
            cyl("Rivet%d_%d_%d" % (side, int(y * 10), int(z * 10)), 0.035, 0.03, (side * 1.105, y, z), "Steel",
                rot=(0, math.pi / 2, 0), verts=8)
    # the intake: a deep lit slot between two steel rollers
    box("IntakeFrame", (1.62, 0.16, 0.56), (0, F, 1.02), "Trim", 0.04)
    box("IntakeGlow", (1.4, 0.04, 0.2), (0, F - 0.06, 1.02), "Glow", 0.0)
    for z in (1.22, 0.82):
        cyl("Roller%d" % int(z * 100), 0.075, 1.42, (0, F - 0.08, z), "Steel", rot=(0, math.pi / 2, 0), verts=16)
        for k in range(5):
            cyl("RollerGroove%d_%d" % (int(z * 100), k), 0.08, 0.025, (-0.56 + k * 0.28, F - 0.08, z), "Glow",
                rot=(0, math.pi / 2, 0), verts=16)
    # the console, front right: a screen, buttons, two gauges
    box("Console", (0.5, 0.26, 0.34), (0.72, F - 0.1, 0.62), "Trim", 0.03)
    box("ConsoleScreen", (0.28, 0.02, 0.16), (0.64, F - 0.235, 0.66), "Screen", 0.0)
    for k, c in enumerate(("Glow", "Hazard", "Glow")):
        cyl("Button%d" % k, 0.025, 0.03, (0.84 + 0.0 * k, F - 0.24, 0.72 - k * 0.07), c, rot=(math.pi / 2, 0, 0), verts=10)
    for k, x in enumerate((-0.78, -0.52)):
        cyl("Gauge%d" % k, 0.1, 0.05, (x, F - 0.03, 0.63), "Trim", rot=(math.pi / 2, 0, 0), verts=20)
        cyl("GaugeFace%d" % k, 0.08, 0.02, (x, F - 0.06, 0.63), "Glass", rot=(math.pi / 2, 0, 0), verts=20)
        box("Needle%d" % k, (0.012, 0.01, 0.07), (x + 0.015, F - 0.075, 0.645), "Hazard", 0.0)
    # hydraulic pistons either side, up to the chamber's ring
    for side in (-1, 1):
        x = side * 0.88
        cyl("PistonBody%d" % side, 0.09, 0.55, (x, 0.12, 1.94), "Trim", verts=14)
        cyl("PistonRod%d" % side, 0.045, 0.5, (x, 0.12, 2.42), "Steel", verts=12)
        box("PistonArm%d" % side, (0.42, 0.1, 0.08), (side * 0.66, 0.12, 2.66), "Trim", 0.02)
        sphere("Lamp%d" % side, 0.07, (side * 1.0, -0.52, 1.72), "Glow", 12)
    # the core chamber: a glass drum with an energy core, steel rings, a domed cap, a lightning rod
    cyl("ChamberBase", 0.52, 0.16, (0, 0.12, 1.74), "Trim", verts=28)
    torus("RingLow", 0.43, 0.05, (0, 0.12, 1.86), "Steel", seg=28)
    cyl("Chamber", 0.38, 0.82, (0, 0.12, 2.26), "Glass", verts=28)
    sphere("Core", 0.2, (0, 0.12, 2.26), "Glow", 20)
    torus("CoreBand", 0.27, 0.02, (0, 0.12, 2.26), "Glow", rot=(math.pi / 2, 0, 0), seg=24)
    for k in range(4):
        a = k * math.pi / 2 + math.pi / 4
        cyl("Strut%d" % k, 0.035, 0.82, (math.cos(a) * 0.41, 0.12 + math.sin(a) * 0.41, 2.26), "Steel", verts=8)
    torus("RingHigh", 0.43, 0.05, (0, 0.12, 2.68), "Steel", seg=28)
    bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, radius=0.45, location=(0, 0.12, 2.7))
    d = bpy.context.active_object; d.name = "Dome"; d.scale = (1.0, 1.0, 0.45)
    bpy.ops.object.transform_apply(scale=True)
    d.data.materials.append(mat("Trim"))
    cyl("Rod", 0.03, 0.5, (0, 0.12, 3.05), "Steel", verts=8)
    sphere("RodTip", 0.06, (0, 0.12, 3.32), "Glow", 12)
    # the back: two exhaust stacks and cables up to the chamber
    for side in (-1, 1):
        cyl("Stack%d" % side, 0.11, 1.35, (side * 0.62, 0.5, 2.05), "Steel", verts=14)
        cyl("StackCap%d" % side, 0.14, 0.08, (side * 0.62, 0.5, 2.74), "Trim", verts=14)
        tube("Cable%d" % side, [(side * 1.0, 0.45, 1.5), (side * 0.95, 0.35, 2.0), (side * 0.45, 0.25, 2.1), (side * 0.3, 0.2, 1.95)], 0.035, "Rubber")
    box("BackPanel", (1.6, 0.06, 0.8), (0, 0.63, 1.05), "Trim", 0.02)
    smooth_all()
    export("pap_machine")


# ---------------------------------------------------------------- Mystery Box (1.7 x 0.8 x 0.95)
def mystery_box():
    reset()
    box("Crate", (1.7, 0.8, 0.6), (0, 0, 0.3), "Wood", 0.03)
    for x in (-0.86, 0.86):
        box("Band%d" % int(x * 10), (0.07, 0.86, 0.66), (x, 0, 0.31), "Trim", 0.015)
    box("BandMid", (0.06, 0.86, 0.66), (0, 0, 0.31), "Trim", 0.015)
    for y in (-0.41, 0.41):
        box("Rim%d" % int(y * 10), (1.78, 0.05, 0.07), (0, y, 0.58), "Trim", 0.01)
    box("Lock", (0.18, 0.06, 0.16), (0, -0.43, 0.48), "Glow", 0.02)
    # the lid: its origin on the hinge (back top edge) so the game can swing it open around X
    bpy.ops.object.empty_add(type="PLAIN_AXES", location=(0, 0.4, 0.6))
    lid = bpy.context.active_object
    lid.name = "Lid"
    top = half_cyl("LidTop", 0.4, 1.7, (0, 0, 0.6), "Wood", 0.75)
    for x in (-0.86, 0.0, 0.86):
        b = half_cyl("LidBand%d" % int(x * 10), 0.42, 0.07, (x, 0, 0.6), "Trim", 0.75)
        b.parent = lid
        b.matrix_parent_inverse = lid.matrix_world.inverted()
    top.parent = lid
    top.matrix_parent_inverse = lid.matrix_world.inverted()
    smooth_all()
    export("mystery_box")


# ---------------------------------------------------------------- wall-buy board (1.7 x 0.12 x 1.0)
def wall_rack():
    reset()
    box("Board", (1.7, 0.08, 0.95), (0, 0, 0), "Screen", 0.02)
    for z in (-0.5, 0.5):
        box("FrameH%d" % int(z * 10), (1.82, 0.12, 0.08), (0, -0.01, z), "Trim", 0.015)
    for x in (-0.88, 0.88):
        box("FrameV%d" % int(x * 10), (0.08, 0.12, 1.08), (x, -0.01, 0), "Trim", 0.015)
    box("RimTop", (1.6, 0.02, 0.03), (0, -0.075, 0.44), "Glow", 0.0)
    box("RimBottom", (1.6, 0.02, 0.03), (0, -0.075, -0.44), "Glow", 0.0)
    for x in (-0.45, 0.45):
        box("Hook%d" % int(x * 10), (0.05, 0.16, 0.05), (x, -0.1, -0.12), "Trim", 0.01)
    # a free-standing stand, shown by the game only where there is no wall behind the board
    bpy.ops.object.empty_add(type="PLAIN_AXES", location=(0, 0, 0))
    stand = bpy.context.active_object
    stand.name = "Stand"
    for x in (-0.7, 0.7):
        box("Leg%d" % int(x * 10), (0.09, 0.09, 1.1), (x, 0.09, -1.0), "Trim", 0.015, parent=stand)
        box("Foot%d" % int(x * 10), (0.16, 0.6, 0.06), (x, 0.09, -1.52), "Trim", 0.015, parent=stand)
    box("Brace", (1.4, 0.06, 0.08), (0, 0.09, -1.1), "Trim", 0.01, parent=stand)
    smooth_all()
    export("wall_rack")


ONLY = sys.argv[sys.argv.index("--") + 2:]
for build in (perk_machine, pap_machine, mystery_box, wall_rack):
    if not ONLY or build.__name__ in ONLY: build()
