"""G25 Zombies (Extended): bakes the infected-soldier skins in Blender.

Each original avatar mesh (exported by tools/zombies/export_zombie_src.gd as OBJ + PNG, same UVs as
the game mesh) gets a node material that layers, in the mesh's own 3D space (so the patterns run
across UV seams):
  - the original texture, desaturated, darkened and pulled towards a corpse olive;
  - grime in the creases (low-frequency noise);
  - the infection: Voronoi cells of glowing toxic green flesh with dark veins;
  - dried blood splashes, heavier towards the hands and lower body;
  - thin cracks.
Cycles bakes the emission of that material onto a new image with the original UV layout.

  <blender python> tools/blender/zombie_skin.py -- build/zombie_src mods/comi_zombies/textures
(bpy as a module: pip install bpy==5.2.3, then python3 tools/blender/zombie_skin.py -- ...)
"""
import os
import sys

import bpy

SRC, OUT = sys.argv[sys.argv.index("--") + 1:][:2]
os.makedirs(OUT, exist_ok=True)
# mesh -> (size, infection amount, blood amount, seed)
MESHES = {
    "equip_002": (256, 0.50, 0.45, 1.0),
    "helmet_002": (256, 0.45, 0.30, 2.0),
    "role_001": (128, 0.60, 0.35, 3.0),
    "equip_004": (256, 0.55, 0.50, 4.0),
    "helmet_004": (256, 0.40, 0.35, 5.0),
    "equip_007": (256, 0.45, 0.40, 6.0),
    "helmet_007": (256, 0.40, 0.30, 7.0),
    "role_018": (256, 0.55, 0.55, 8.0),
}


def node(nt, kind, x, y, **props):
    n = nt.nodes.new(kind)
    n.location = (x, y)
    for k, v in props.items():
        setattr(n, k, v)
    return n


def mix(nt, x, y, a, b, fac, blend="MIX"):
    m = node(nt, "ShaderNodeMix", x, y, data_type="RGBA", blend_type=blend)
    nt.links.new(fac, m.inputs[0])
    for sock, val in ((m.inputs[6], a), (m.inputs[7], b)):
        if isinstance(val, tuple):
            sock.default_value = val
        else:
            nt.links.new(val, sock)
    return m.outputs[2]


def ramp(nt, x, y, src, stops):
    r = node(nt, "ShaderNodeValToRGB", x, y)
    nt.links.new(src, r.inputs[0])
    els = r.color_ramp.elements
    els[0].position, els[0].color = stops[0]
    els[1].position, els[1].color = stops[-1]
    for pos, col in stops[1:-1]:
        e = els.new(pos)
        e.color = col
    return r.outputs[0]


def skin_material(name, tex_path, infection, blood, seed):
    mat = bpy.data.materials.new(name + "_zombie")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = node(nt, "ShaderNodeOutputMaterial", 1600, 0)
    emit = node(nt, "ShaderNodeEmission", 1400, 0)
    nt.links.new(emit.outputs[0], out.inputs["Surface"])
    coord = node(nt, "ShaderNodeTexCoord", -900, 0)
    uvmap = coord.outputs["UV"]
    obj = coord.outputs["Object"]
    img = node(nt, "ShaderNodeTexImage", -650, 300)
    img.image = bpy.data.images.load(tex_path)
    img.interpolation = "Closest"
    nt.links.new(uvmap, img.inputs[0])
    # 1. corpse base: desaturate, darken, olive tint
    hsv = node(nt, "ShaderNodeHueSaturation", -350, 300)
    hsv.inputs["Saturation"].default_value = 0.45
    hsv.inputs["Value"].default_value = 0.78
    nt.links.new(img.outputs[0], hsv.inputs["Color"])
    base = mix(nt, -150, 300, hsv.outputs[0], (0.42, 0.47, 0.30, 1.0), _val(nt, -350, 120, 0.28), "MULTIPLY")
    # 2. grime
    grime_n = node(nt, "ShaderNodeTexNoise", -650, -50, noise_dimensions="4D")
    grime_n.inputs["Scale"].default_value = 3.0
    grime_n.inputs["Detail"].default_value = 6.0
    grime_n.inputs["W"].default_value = seed
    nt.links.new(obj, grime_n.inputs["Vector"])
    grime_f = ramp(nt, -400, -50, grime_n.outputs["Fac"], [(0.45, (0, 0, 0, 1)), (0.7, (0.55, 0.55, 0.55, 1))])
    col = mix(nt, 50, 250, base, (0.10, 0.09, 0.06, 1.0), grime_f)
    # 3. infection: Voronoi cells -> glowing flesh with dark veins at the cell borders
    vor = node(nt, "ShaderNodeTexVoronoi", -650, -350, voronoi_dimensions="4D", feature="F1")
    vor.inputs["Scale"].default_value = 7.0
    vor.inputs["W"].default_value = seed * 3.1
    nt.links.new(obj, vor.inputs["Vector"])
    edge = node(nt, "ShaderNodeTexVoronoi", -650, -600, voronoi_dimensions="4D", feature="DISTANCE_TO_EDGE")
    edge.inputs["Scale"].default_value = 7.0
    edge.inputs["W"].default_value = seed * 3.1
    nt.links.new(obj, edge.inputs["Vector"])
    patch_n = node(nt, "ShaderNodeTexNoise", -650, -850, noise_dimensions="4D")
    patch_n.inputs["Scale"].default_value = 1.6
    patch_n.inputs["Detail"].default_value = 3.0
    patch_n.inputs["W"].default_value = seed * 7.3
    nt.links.new(obj, patch_n.inputs["Vector"])
    lo = 0.66 - 0.12 * infection
    patch = ramp(nt, -400, -850, patch_n.outputs["Fac"], [(lo, (0, 0, 0, 1)), (lo + 0.05, (1, 1, 1, 1))])
    flesh = ramp(nt, -400, -350, vor.outputs["Distance"], [(0.0, (0.80, 1.0, 0.25, 1)), (0.35, (0.35, 0.85, 0.20, 1)), (0.6, (0.12, 0.40, 0.10, 1))])
    vein = ramp(nt, -400, -600, edge.outputs["Distance"], [(0.0, (0.05, 0.12, 0.02, 1)), (0.06, (1, 1, 1, 1))])
    flesh = mix(nt, -150, -450, flesh, vein, _val(nt, -350, -480, 1.0), "MULTIPLY")
    col = mix(nt, 300, 100, col, flesh, patch)
    # 4. blood: splashes, more on the lower half and the arms' ends (|x| large)
    bl_n = node(nt, "ShaderNodeTexNoise", -650, -1100, noise_dimensions="4D")
    bl_n.inputs["Scale"].default_value = 3.0
    bl_n.inputs["Detail"].default_value = 3.0
    bl_n.inputs["Roughness"].default_value = 0.7
    bl_n.inputs["W"].default_value = seed * 11.7
    nt.links.new(obj, bl_n.inputs["Vector"])
    lo_b = 0.64 - 0.10 * blood
    blood_f = ramp(nt, -400, -1100, bl_n.outputs["Fac"], [(lo_b, (0, 0, 0, 1)), (lo_b + 0.03, (1, 1, 1, 1))])
    blood_c = ramp(nt, -400, -1300, bl_n.outputs["Fac"], [(lo_b, (0.45, 0.02, 0.02, 1)), (lo_b + 0.15, (0.22, 0.01, 0.01, 1))])
    col = mix(nt, 550, -50, col, blood_c, blood_f)
    # 5. cracks
    cr = node(nt, "ShaderNodeTexVoronoi", -650, -1500, voronoi_dimensions="4D", feature="DISTANCE_TO_EDGE")
    cr.inputs["Scale"].default_value = 3.0
    cr.inputs["Randomness"].default_value = 1.0
    cr.inputs["W"].default_value = seed * 5.9
    nt.links.new(obj, cr.inputs["Vector"])
    crack = ramp(nt, -400, -1500, cr.outputs["Distance"], [(0.0, (1, 1, 1, 1)), (0.015, (0, 0, 0, 1))])
    col = mix(nt, 800, -150, col, (0.04, 0.03, 0.02, 1.0), crack)
    nt.links.new(col, emit.inputs["Color"])
    return mat, img


def _val(nt, x, y, v):
    n = node(nt, "ShaderNodeValue", x, y)
    n.outputs[0].default_value = v
    return n.outputs[0]


def bake(name, size, infection, blood, seed):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scn = bpy.context.scene
    scn.render.engine = "CYCLES"
    scn.cycles.device = "CPU"
    scn.cycles.samples = 1
    scn.render.bake.margin = 4
    bpy.ops.wm.obj_import(filepath=os.path.join(SRC, name + ".obj"), forward_axis="NEGATIVE_Z", up_axis="Y")
    ob = bpy.context.selected_objects[0]
    bpy.context.view_layer.objects.active = ob
    mat, _src = skin_material(name, os.path.join(SRC, name + ".png"), infection, blood, seed)
    ob.data.materials.clear()
    ob.data.materials.append(mat)
    target = bpy.data.images.new(name + "_zombie", size, size, alpha=False)
    tnode = mat.node_tree.nodes.new("ShaderNodeTexImage")
    tnode.image = target
    tnode.location = (1400, 300)
    mat.node_tree.nodes.active = tnode
    bpy.ops.object.bake(type="EMIT")
    target.filepath_raw = os.path.join(OUT, name + "_zombie.png")
    target.file_format = "PNG"
    target.save()
    print("BAKED", target.filepath_raw)


for mesh, (size, inf, bl, seed) in MESHES.items():
    bake(mesh, size, inf, bl, seed)
