extends Rig
## Z9 Zombies: the OVERLORD's body. The Engi hero (Role20) in a crimson skin recoloured from its own
## textures (tools/overlord_skin.py), with the monster's parts modelled in Blender on its rest pose
## (tools/blender/overlord_parts.py: glowing slit eyes, a jagged glowing grin, a thorned halo, gems,
## gold shoulder blades, a torn cape) riding its bones, and its Engi tracer in its hand. It plays the Engi's own _Protoss
## clips on the player rig's split-body tree (hovering, firing, the Transform charge), so it moves
## like the hero it was.
## The zombie API (clip, starts, set_clip) lets Zombie and the LAN snapshots drive it like the others.

const SKIN := "res://mods/comi_zombies/textures/%s_overlord.png"
const PARTS := preload("res://mods/comi_zombies/models/overlord_parts.glb")
const PART_BONES := {"Head_": "Bip01 Head", "LArm_": "Bip01 L UpperArm", "RArm_": "Bip01 R UpperArm", "Back_": "Bip01 Spine1",
	"Chest_": "Bip01 Spine1"}
const BLEND := 0.25

var clip := ""
var starts := 0
var head_pop = null              # (no head pop: the overlord keeps its head)
var parts: Array = []            # the MeshInstance3D of every part (tests)
static var _mats := {}           # texture name -> ShaderMaterial
static var _part_mat: StandardMaterial3D

func setup(avatar_name: String) -> void:
	super.setup(avatar_name)
	suffix = "_Protoss"
	for mi in skeleton.get_children():
		if mi is GeometryInstance3D:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if mi is MeshInstance3D:
				var m := _skin(mi)
				if m: mi.material_override = m
	_mount_parts()
	_mount_gun()
	_embers()

## The crimson copy of the mesh's own material (one per texture, shared).
static func _skin(mi: MeshInstance3D) -> ShaderMaterial:
	var src := mi.get_active_material(0)
	if not src is ShaderMaterial: return null
	var tex = src.get_shader_parameter("main_tex")
	if tex == null: return null
	var key := String(tex.resource_path).get_file().get_basename().trim_suffix("_m")   # role_020 / role_020_effect
	if _mats.has(key): return _mats[key]
	var out: ShaderMaterial = null
	if ResourceLoader.exists(SKIN % key):
		out = src.duplicate()
		out.set_shader_parameter("main_tex", load(SKIN % key))
	_mats[key] = out
	return out

## Every part on its bone: the parts are modelled in the skeleton's rest space, so each one sits at
## the inverse of its bone's rest there and then follows the bone through every clip.
func _mount_parts() -> void:
	if _part_mat == null:
		_part_mat = StandardMaterial3D.new()
		_part_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED   # the light is baked into the colours
		_part_mat.vertex_color_use_as_albedo = true
		_part_mat.vertex_color_is_srgb = true   # (the colours are the display colours of the Blender preview)
	var src: Node = PARTS.instantiate()
	var atts := {}
	for mi in src.find_children("*", "MeshInstance3D", true, false):
		var bone := ""
		for pre in PART_BONES:
			if String(mi.name).begins_with(pre): bone = PART_BONES[pre]
		var bi := skeleton.find_bone(bone)
		if bi < 0: continue
		if not atts.has(bone):
			var ba := BoneAttachment3D.new()
			ba.name = "Overlord_" + bone.replace(" ", "_")
			skeleton.add_child(ba)
			ba.bone_idx = bi
			atts[bone] = ba
		var part := MeshInstance3D.new()
		part.name = mi.name
		part.mesh = mi.mesh
		part.material_override = _part_mat
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		atts[bone].add_child(part)
		part.transform = skeleton.get_bone_global_rest(bi).affine_inverse() * _xf_in(src, mi)
		parts.append(part)
	src.free()

static func _xf_in(root: Node, n: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != root:
		if cur is Node3D: xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf

## The Engi tracer in its hand, recoloured like its skin (looks only: its shots are its own).
func _mount_gun() -> void:
	var p := Game.prefab_path("weapons", "Weapon_068")
	if p == "": return
	var gun: Node3D = load(p).instantiate()
	for a in gun.find_children("*", "AudioStreamPlayer3D", true, false): a.free()
	mount_weapon(gun)
	for g in gun.find_children("*", "GeometryInstance3D", true, false):
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if g is MeshInstance3D:
			var m := _skin(g)
			if m: g.material_override = m

## Red embers drift up off it (the reference art's energy wisps).
var embers: CPUParticles3D
func _embers() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = load("res://game/fx/flash_star.png")
	var q := QuadMesh.new()
	q.size = Vector2(0.14, 0.14)
	q.material = mat
	embers = CPUParticles3D.new()
	embers.name = "Embers"
	embers.mesh = q
	embers.amount = 28
	embers.lifetime = 1.4
	embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	embers.emission_box_extents = Vector3(0.5, 0.8, 0.35)
	embers.position = Vector3.UP * 1.1
	embers.direction = Vector3.UP
	embers.spread = 35.0
	embers.gravity = Vector3(0, 0.6, 0)
	embers.initial_velocity_min = 0.2
	embers.initial_velocity_max = 0.6
	embers.scale_amount_min = 0.5
	embers.scale_amount_max = 1.4
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.35, 0.2, 1.0))
	g.add_point(0.5, Color(1.0, 0.08, 0.04, 0.8))
	g.set_color(g.get_point_count() - 1, Color(0.4, 0.0, 0.0, 0.0))
	embers.color_ramp = g
	embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	avatar.add_child(embers)

## A whole-body clip (split into its _LowerBody / _UpperBody halves when it has them).
func set_clip(name: String, speed := 1.0, restart := false, blend := BLEND) -> void:
	if _dead: return
	if not anim.has_animation(name) and not anim.has_animation(name + "_LowerBody"): return   # (a zombie clip)
	if clip == name and not restart:
		_speed("lower", speed); _speed("upper", speed)
		return
	clip = name
	starts += 1
	var lo := name + "_LowerBody" if anim.has_animation(name + "_LowerBody") else name
	var up := name + "_UpperBody" if anim.has_animation(name + "_UpperBody") else name
	_go("lower", lo, blend, restart); _go("upper", up, blend, restart)
	_speed("lower", speed); _speed("upper", speed)

## A shot: the upper body plays the Engi's fire clip, then goes back to the whole-body clip.
func shoot() -> void:
	if _dead: return
	_go("upper", "Fire01_Protoss_UpperBody", 0.05, true)
	_speed("upper", 1.0)
	_fire_left = clip_length("Fire01_Protoss_UpperBody")

func tick(delta: float) -> void:
	if _fire_left > 0.0:
		_fire_left -= delta
		if _fire_left <= 0.0 and not _dead:
			var up := clip + "_UpperBody" if anim.has_animation(clip + "_UpperBody") else clip
			_go("upper", up, 0.15)

func clip_left() -> float:
	return 0.0

# Actor's player-rig calls: the overlord drives its clips itself.
func play(_state: String, _firing := false, _reloading := false, _backward := false, _speed_ := 1.0, _reload_time := 0.0) -> void:
	pass

func fire(_interval: float) -> void:
	pass

func mount_props(_types: Array, _shop := false) -> void:
	pass

func pop_head() -> void:
	pass

func head_popped() -> bool:
	return false

func play_death() -> void:
	clip = "Death01_Protoss"
	starts += 1
	super.play_death()

func revive() -> void:
	super.revive()
	clip = ""
	set_clip("JumpIdle01_Protoss", 1.0, true, 0.0)
