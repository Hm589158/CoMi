extends RefCounted
## The cast, in the game's own suits: each soldier and the king is one of the game's fighters
## (its avatar scene from res://Assets/Resources/avatars and a weapon from .../weapons), on the
## game's biped skeleton, playing the ceremony's clips from drill.gd.
##
## Dress uniforms: the game paints its suits flat (an unlit shader). For the ceremony every suit
## is re-dyed in a livery with the LIVERY shader below: the suit's own painted texture gives the
## shapes and shading, its darkest tones become the livery's deep colour, the middle tones the
## armour's colour, the brightest edges gold; armour and gold are lit, metallic and polished, and
## the visor glows. One material per texture and livery, shared by the whole company.

const AVATARS := "res://Assets/Resources/avatars/%s.prefab.scn"
const WEAPONS := "res://Assets/Resources/weapons/%s.prefab.scn"
const PLAYER := "res://Assets/Resources/player/Player.prefab.scn"
const GAME_CLIPS := "res://game/anim/player_anims.res"

## [deep, armour, trim, visor, armour metallic, armour roughness]
const LIVERIES := {
	"ivory":    [Color(0.07, 0.09, 0.18), Color(0.93, 0.91, 0.86), Color(1.0, 0.77, 0.3), Color(0.3, 0.8, 1.0), 0.3, 0.3],
	"crimson":  [Color(0.06, 0.03, 0.04), Color(0.6, 0.04, 0.08), Color(1.0, 0.77, 0.3), Color(1.0, 0.62, 0.18), 0.55, 0.28],
	"royal":    [Color(0.03, 0.04, 0.11), Color(0.1, 0.22, 0.72), Color(1.0, 0.77, 0.3), Color(0.4, 0.92, 1.0), 0.55, 0.28],
	"emerald":  [Color(0.02, 0.06, 0.04), Color(0.04, 0.42, 0.25), Color(1.0, 0.77, 0.3), Color(0.55, 1.0, 0.7), 0.55, 0.28],
	"purple":   [Color(0.05, 0.02, 0.08), Color(0.36, 0.1, 0.6), Color(1.0, 0.77, 0.3), Color(1.0, 0.55, 0.9), 0.55, 0.28],
	"silver":   [Color(0.06, 0.07, 0.1), Color(0.8, 0.82, 0.88), Color(1.0, 0.77, 0.3), Color(0.35, 0.75, 1.0), 0.85, 0.22],
	"obsidian": [Color(0.015, 0.015, 0.02), Color(0.08, 0.08, 0.1), Color(1.0, 0.75, 0.28), Color(1.0, 0.5, 0.12), 0.7, 0.2],
	"sovereign": [Color(0.34, 0.02, 0.05), Color(0.97, 0.72, 0.28), Color(1.0, 0.93, 0.68), Color(1.0, 0.82, 0.42), 0.92, 0.2],
	"gunmetal": [Color(0.08, 0.09, 0.11), Color(0.36, 0.38, 0.43), Color(1.0, 0.77, 0.3), Color(0.4, 0.9, 1.0), 0.75, 0.3],
}

## The companies take turns: [suit model, weapon model, livery, name]
const COMPANIES := [
	["Role02", "Weapon_001", "ivory", "THE IVORY GUARD"],
	["Role05", "Weapon_004", "crimson", "THE CRIMSON LEGION"],
	["Role06", "Weapon_002", "royal", "THE ROYAL BLUE COMPANY"],
	["Role04", "Weapon_001", "emerald", "THE EMERALD COMPANY"],
	["Role03", "Weapon_004", "purple", "THE IMPERIAL PURPLE"],
	["Role09", "Weapon_002", "silver", "THE SILVER COMPANY"],
]
const GUARD_SUIT := "Role07"      # the throne's own guard: black and gold
const GUARD_WEAPON := "Weapon_004"
const GUARD_LIVERY := "obsidian"
const KING_SUIT := "Role28"       # gold-framed: the king
const KING_LIVERY := "sovereign"

const LIVERY_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform sampler2D main_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 main_st = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec3 levels = vec3(0.1, 0.3, 0.6);   // the texture's dark, middle and bright tones
uniform vec3 deep : source_color;
uniform vec3 armour : source_color;
uniform vec3 trim : source_color;
uniform vec3 glass : source_color;
uniform float armour_metal = 0.5;
uniform float armour_rough = 0.3;
void fragment() {
	vec3 c = texture(main_tex, UV * main_st.xy + main_st.zw).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	float hi = max(c.r, max(c.g, c.b));
	float lo = min(c.r, min(c.g, c.b));
	float sat = (hi - lo) / max(hi, 0.001);
	// visors and lights: bright, saturated, green .. cyan
	float glow = smoothstep(0.42, 0.62, sat) * smoothstep(0.3, 0.5, hi) * step(c.r + 0.15, c.g) * step(c.b * 0.5, c.g);
	float to_armour = smoothstep(levels.x * 0.7, levels.y, l);
	float to_trim = smoothstep(levels.z, levels.z + 0.12, l);
	float shade = mix(clamp(l / max(levels.y, 0.04), 0.55, 1.4), 1.0, 0.4);
	vec3 col = mix(deep, armour, to_armour) * shade;
	col = mix(col, trim * mix(0.85, 1.1, to_trim), to_trim);
	ALBEDO = mix(col, glass * 0.25, glow);
	METALLIC = mix(mix(0.15, armour_metal, to_armour), 0.95, to_trim) * (1.0 - glow);
	ROUGHNESS = mix(mix(0.55, armour_rough, to_armour), 0.2, to_trim) * (1.0 - glow * 0.8);
	EMISSION = glass * glow * (0.8 + l);
	RIM = 0.25;
	RIM_TINT = 0.6;
}
"""

var _scenes := {}
var _prop_rest := Transform3D.IDENTITY
var _has_prop_rest := false
var _shader: Shader
var _dyed := {}                 # "texture|livery" -> ShaderMaterial
var _levels := {}               # texture -> Vector3 tones
var soldier_lib: AnimationLibrary
var king_lib: AnimationLibrary
var drill: RefCounted

## False outside the game (the SDK project has no game assets).
static func available() -> bool:
	return ResourceLoader.exists(AVATARS % "Role02") and ResourceLoader.exists(GAME_CLIPS)

## `drill_script` is drill.gd (passed in: a mod's scripts may be read from raw files, where a
## relative preload has no base path).
func _init(drill_script: GDScript) -> void:
	var ref := _avatar("Role02")
	var game_lib := load(GAME_CLIPS) as AnimationLibrary
	drill = drill_script.new(ref.get_node("Skeleton3D") as Skeleton3D, game_lib)
	soldier_lib = drill.soldier_library()
	ref.free()
	_shader = Shader.new()
	_shader.code = LIVERY_SHADER

## The king's clips, for a seat `drop` metres below his standing hips and feet at `feet_y`.
func make_king_clips(drop: float, feet: float) -> void:
	drill.set("sit_drop", drop)
	drill.set("feet_y", feet)
	king_lib = drill.king_library()

func _scene(path: String) -> PackedScene:
	if not _scenes.has(path): _scenes[path] = load(path)
	return _scenes[path]

## A suit on its skeleton, the meshes bound to it, Bip01 Prop1 (the rifle's bone) in place.
func _avatar(model: String) -> Node3D:
	var av := _scene(AVATARS % model).instantiate() as Node3D
	var sk := av.get_node("Skeleton3D") as Skeleton3D
	for mi in sk.get_children():
		if mi is MeshInstance3D and (mi as MeshInstance3D).skin != null:
			(mi as MeshInstance3D).skeleton = NodePath("..")
	if sk.find_bone("Bip01 Prop1") == -1:
		if not _has_prop_rest:
			var p := _scene(PLAYER).instantiate()
			var prop := p.get_node_or_null("Bip01/UpBodyRotate/Bip01 Prop1") as Node3D
			if prop: _prop_rest = prop.transform
			p.free()
			_has_prop_rest = true
		var idx := sk.add_bone("Bip01 Prop1")
		sk.set_bone_parent(idx, sk.find_bone("UpBodyRotate"))
		sk.set_bone_rest(idx, _prop_rest)
		sk.reset_bone_pose(idx)
	return av

## A fighter facing -Z: Node3D > avatar (turned about) > Skeleton3D, with an AnimationPlayer,
## dressed in `livery` (its rifle in gunmetal and gold).
func make(model: String, weapon: String, lib: AnimationLibrary, livery := "") -> Node3D:
	var root := Node3D.new()
	var av := _avatar(model)
	av.rotation.y = PI    # the game's suits face +Z in their own space
	root.add_child(av)
	var sk := av.get_node("Skeleton3D") as Skeleton3D
	if livery != "": dye(av, livery)
	if weapon != "":
		var ba := BoneAttachment3D.new()
		ba.name = "Rifle"
		sk.add_child(ba)
		ba.bone_name = "Bip01 Prop1"
		var w := _scene(WEAPONS % weapon).instantiate() as Node3D
		for junk in ["Audio", "GunFire"]:
			var j := w.get_node_or_null(junk)
			if j: j.free()
		ba.add_child(w)
		# the game's mount: Unity Euler (0, 0, 270), mirrored on X by the importer
		var b := Basis.from_euler(Vector3(0, 0, deg_to_rad(270.0)), EULER_ORDER_YXZ)
		var s := Basis.from_scale(Vector3(-1, 1, 1))
		w.transform = Transform3D(s * b * s, Vector3.ZERO)
		if livery != "": dye(w, "gunmetal")
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	av.add_child(ap)
	ap.root_node = NodePath("..")
	ap.add_animation_library("", lib)
	return root

## Re-dyes every mesh under `n` that wears the game's suit shader.
func dye(n: Node, livery: String) -> void:
	if not LIVERIES.has(livery): return
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null: continue
		for i in mi.mesh.get_surface_count():
			var src := mi.get_active_material(i) as ShaderMaterial
			if src == null: continue
			var tex := src.get_shader_parameter("main_tex") as Texture2D
			if tex == null: continue
			mi.set_surface_override_material(i, _material(tex, src.get_shader_parameter("main_st"), livery))

func _material(tex: Texture2D, st: Variant, livery: String) -> ShaderMaterial:
	var key := "%d|%s" % [tex.get_instance_id(), livery]
	if _dyed.has(key): return _dyed[key]
	var l: Array = LIVERIES[livery]
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("main_tex", tex)
	if st is Vector4: m.set_shader_parameter("main_st", st)
	m.set_shader_parameter("levels", _tones(tex))
	m.set_shader_parameter("deep", l[0])
	m.set_shader_parameter("armour", l[1])
	m.set_shader_parameter("trim", l[2])
	m.set_shader_parameter("glass", l[3])
	m.set_shader_parameter("armour_metal", l[4])
	m.set_shader_parameter("armour_rough", l[5])
	_dyed[key] = m
	return m

## The texture's tones (25th, 55th and 90th percentile of brightness, the empty black of the
## atlas left out), so every suit's paint maps onto the livery the same way.
func _tones(tex: Texture2D) -> Vector3:
	if _levels.has(tex): return _levels[tex]
	var out := Vector3(0.1, 0.3, 0.6)
	var img := tex.get_image()
	if img:
		if img.is_compressed(): img.decompress()
		img.resize(64, 64, Image.INTERPOLATE_BILINEAR)
		var ls: Array[float] = []
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x, y)
				var l := c.r * 0.299 + c.g * 0.587 + c.b * 0.114
				if l > 0.03: ls.append(l)
		if ls.size() > 64:
			ls.sort()
			out = Vector3(ls[int(0.25 * ls.size())], ls[int(0.55 * ls.size())], ls[mini(int(0.9 * ls.size()), ls.size() - 1)])
	_levels[tex] = out
	return out

func meshes(n: Node) -> Array[GeometryInstance3D]:
	var out: Array[GeometryInstance3D] = []
	for m in n.find_children("*", "GeometryInstance3D", true, false): out.append(m as GeometryInstance3D)
	return out
