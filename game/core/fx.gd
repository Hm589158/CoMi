class_name FX
## Lightweight replacement effects (the original ParticleSystems did not convert).

static var _tracer_mat: StandardMaterial3D
static var _spark_mat: StandardMaterial3D
static var _boom_mat: StandardMaterial3D
static var _tracer_mats: Dictionary = {}   # tracer / spark colour -> material

static func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = c
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

static func _init_mats() -> void:
	if _tracer_mat: return
	_tracer_mat = _mat(Color(1.0, 0.85, 0.4, 0.9))
	_spark_mat = _mat(Color(1.0, 0.7, 0.3, 1.0))
	_boom_mat = _mat(Color(1.0, 0.55, 0.15, 0.9))

static func tracer(world: Node, from: Vector3, to: Vector3, color := Color(1.0, 0.85, 0.4, 0.9), width := 0.03) -> void:
	_init_mats()
	var len := from.distance_to(to)
	if len < 0.2: return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(width, width, len)
	mi.mesh = bm
	var m := _tracer_mat
	if color != Color(1.0, 0.85, 0.4, 0.9):
		if not _tracer_mats.has(color): _tracer_mats[color] = _mat(color)
		m = _tracer_mats[color]
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mi)
	var up := Vector3.UP if absf((to - from).normalized().dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	mi.look_at_from_position((from + to) * 0.5, to, up)
	var tw := mi.create_tween()
	tw.tween_property(mi, "transparency", 1.0, 0.08)
	tw.tween_callback(mi.queue_free)

static func spark(world: Node, pos: Vector3, normal: Vector3, size := 0.25, color := Color(0, 0, 0, 0)) -> void:
	_init_mats()
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = size * 0.5; sm.height = size; sm.radial_segments = 6; sm.rings = 3
	mi.mesh = sm
	if color.a > 0.0:   # G25 Zombies: a Power Forge weapon's hit, in its tier colour
		if not _tracer_mats.has(color): _tracer_mats[color] = _mat(color)
		mi.material_override = _tracer_mats[color]
	else:
		mi.material_override = _spark_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mi)
	mi.global_position = pos + normal * 0.05
	var tw := mi.create_tween()
	tw.set_parallel()
	tw.tween_property(mi, "scale", Vector3.ONE * 0.1, 0.15)
	tw.tween_property(mi, "transparency", 1.0, 0.15)
	tw.chain().tween_callback(mi.queue_free)

static func blood(world: Node, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.12; sm.height = 0.24; sm.radial_segments = 6; sm.rings = 3
	mi.mesh = sm
	mi.material_override = _mat(Color(0.3, 0.8, 1.0, 0.9))  # armour spark, the game has no gore
	world.add_child(mi)
	mi.global_position = pos
	var tw := mi.create_tween()
	tw.set_parallel()
	tw.tween_property(mi, "scale", Vector3.ONE * 2.5, 0.18)
	tw.tween_property(mi, "transparency", 1.0, 0.18)
	tw.chain().tween_callback(mi.queue_free)

static func explosion(world: Node, pos: Vector3, radius: float) -> void:
	_init_mats()
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5; sm.height = 1.0
	mi.mesh = sm
	mi.material_override = _boom_mat
	world.add_child(mi)
	mi.global_position = pos
	var light := OmniLight3D.new()
	light.light_color = Color(1, 0.6, 0.2); light.omni_range = radius * 2.5; light.light_energy = 4.0
	mi.add_child(light)
	var tw := mi.create_tween()
	tw.set_parallel()
	tw.tween_property(mi, "scale", Vector3.ONE * radius * 2.0, 0.3).set_ease(Tween.EASE_OUT)
	tw.tween_property(mi, "transparency", 1.0, 0.35)
	tw.tween_property(light, "light_energy", 0.0, 0.35)
	tw.chain().tween_callback(mi.queue_free)

static var _star: StandardMaterial3D
static var _side: StandardMaterial3D
static var _smoke: StandardMaterial3D

static func _tex_mat(path: String, billboard: bool, blend := BaseMaterial3D.BLEND_MODE_ADD) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = blend
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_texture = load(path)
	m.vertex_color_use_as_albedo = false
	if billboard: m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	return m

static func _quad(mat: Material, size: Vector2) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new(); q.size = size
	mi.mesh = q
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

static func _fx_mats() -> void:
	if _star: return
	_star = _tex_mat("res://game/fx/flash_star.png", true)
	_side = _tex_mat("res://game/fx/flash_side.png", false)
	_smoke = _tex_mat("res://game/fx/smoke_ring.png", true, BaseMaterial3D.BLEND_MODE_MIX)

## Original muzzle textures (halo_44 star + halo_47 side flame), barrel = FirePoint +Z.
static func muzzle_flash(fp: Node3D, scale := 1.7) -> void:
	_fx_mats()
	var root := Node3D.new()
	fp.add_child(root)
	var star := _quad(_star, Vector2.ONE * 0.45 * scale)
	star.rotation.z = randf() * TAU
	root.add_child(star)
	for i in 2:
		var side := _quad(_side, Vector2(0.7, 0.35) * scale)
		side.rotation = Vector3(0, -PI * 0.5, PI * 0.5 * i)
		side.position = Vector3(0, 0, 0.3 * scale)
		root.add_child(side)
	var tw := root.create_tween()
	tw.tween_interval(0.045)
	tw.tween_callback(root.queue_free)

static func impact(world: Node, pos: Vector3, normal: Vector3) -> void:
	_fx_mats()
	var star := _quad(_star, Vector2.ONE * 0.35)
	world.add_child(star)
	star.global_position = pos + normal * 0.06
	var smoke := _quad(_smoke, Vector2.ONE * 0.3)
	world.add_child(smoke)
	smoke.global_position = pos + normal * 0.08
	var tw := star.create_tween()
	tw.tween_property(star, "transparency", 1.0, 0.08)
	tw.tween_callback(star.queue_free)
	var tw2 := smoke.create_tween().set_parallel()
	tw2.tween_property(smoke, "scale", Vector3.ONE * 2.2, 0.4)
	tw2.tween_property(smoke, "transparency", 1.0, 0.4)
	tw2.chain().tween_callback(smoke.queue_free)

static func muzzle(parent: Node3D, flash := true) -> void:
	_init_mats()
	if flash: muzzle_flash(parent)
	if UnityFX.density < 0.75: return   # G18: the low preset skips the (port-only) light
	# G18: one light per muzzle, re-lit on every shot (was a new node + free per shot)
	var l := parent.get_node_or_null("MuzzleLight") as OmniLight3D
	if l == null:
		l = OmniLight3D.new()
		l.name = "MuzzleLight"
		l.light_color = Color(1, 0.8, 0.4); l.omni_range = 3.0
		parent.add_child(l)
	var old: Tween = l.get_meta("tw") if l.has_meta("tw") else null
	if old and old.is_valid(): old.kill()
	l.visible = true
	l.light_energy = 2.5
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, 0.06)
	tw.tween_callback(l.hide)
	l.set_meta("tw", tw)

static var _sniper_line_mat: ShaderMaterial

## WeaponPlayerSniperRifle.CreateFireLine: Misc/SniperFireLine (a flat plane, material
## SniperFireLine = AB_COL_DO x weapon_04_02) scaled to (0.1, 1, distance), removed after 0.2 s.
static func sniper_line(world: Node, from: Vector3, to: Vector3) -> void:
	var d := from.distance_to(to)
	if d < 0.3: return
	if _sniper_line_mat == null:
		_sniper_line_mat = ShaderMaterial.new()
		_sniper_line_mat.shader = load("res://game/fx/unity_particle_mix.gdshader")
		_sniper_line_mat.set_shader_parameter("tex", load("res://Assets/Texture2D/weapon_04_02.png"))
		_sniper_line_mat.set_shader_parameter("tint", Color(0.5746, 0.5746, 0.5746, 1.0))
		_sniper_line_mat.set_shader_parameter("mode", 3)
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.orientation = PlaneMesh.FACE_Y
	q.size = Vector2(0.1, d)
	q.center_offset = Vector3(0, 0, -d * 0.5)
	mi.mesh = q
	mi.material_override = _sniper_line_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mi)
	var dir := (to - from) / d
	mi.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT), from)
	mi.get_tree().create_timer(0.2, false).timeout.connect(mi.queue_free)
