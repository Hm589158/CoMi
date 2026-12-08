extends RefCounted
## G25 Zombies: dresses an original avatar in its zombie skin, the textures baked in Blender by
## tools/blender/zombie_skin.py from the original ones (game/zombies/textures/<mesh>_zombie.png).
## Every zombie wearing the same mesh shares one material, so the renderer can batch them.

const TEX := "res://mods/comi_zombies/textures/%s_zombie.png"
static var _mats := {}   # mesh name -> ShaderMaterial (or null when the mesh has no zombie skin)

static func apply(avatar: Node, _model: String) -> void:
	var sk := avatar.get_node_or_null("Skeleton3D")
	if sk == null: return
	for mi in sk.get_children():
		if not mi is MeshInstance3D: continue
		if mi.skin != null: mi.skeleton = NodePath("..")   # as Rig.setup: bind to this skeleton
		var m: ShaderMaterial = _material(mi)
		if m: mi.material_override = m

static func _material(mi: MeshInstance3D) -> ShaderMaterial:
	var key := String(mi.name)
	if _mats.has(key): return _mats[key]
	var out: ShaderMaterial = null
	var path := TEX % key
	var mat := mi.get_active_material(0)
	if ResourceLoader.exists(path) and mat is ShaderMaterial:
		out = mat.duplicate()
		out.set_shader_parameter("main_tex", load(path))
	_mats[key] = out
	return out
