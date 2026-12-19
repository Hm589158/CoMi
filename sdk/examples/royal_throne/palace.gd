extends RefCounted
## Builds the throne hall from the mod's assets: the palace model (models/palace.glb), the
## repeated props it carries as prototypes (columns, pilasters, banners, torches, chandeliers,
## braziers) instanced with MultiMesh from data/layout.json, the materials' final touches, the
## lights, the environment and the atmosphere (light shafts, dust, flames).
## Quality: 0 low, 1 medium, 2 high (lights, shadows, particles and post effects scale with it).

const PROTOS := {
	"columns": "Column", "pilasters": "Pilaster", "apse_pilasters": "PilasterApse",
	"chandeliers": "Chandelier", "torches": "Torch", "banners": "Banner", "braziers": "Brazier",
}
const WARM := Color(1.0, 0.72, 0.42)
const SUN_DIR := Vector3(-0.52, -0.74, -0.42)

var load_res: Callable          # rel path -> Resource (the mod context's loader)
var quality := 2
var layout: Dictionary
var hall: Node3D                # the instanced palace scene
var root: Node3D
var env: Environment
var sun: DirectionalLight3D
var throne_light: SpotLight3D
var door_light: SpotLight3D
var door_fill: OmniLight3D
var door_l: Node3D
var door_r: Node3D
var flickers: Array[Light3D] = []
var _flicker_base: Array[float] = []
var _flicker_seed: Array[float] = []
var _t := 0.0

func build(parent: Node3D, lay: Dictionary) -> void:
	layout = lay
	root = Node3D.new()
	root.name = "Palace"
	parent.add_child(root)
	var scene := load_res.call("models/palace.glb") as PackedScene
	hall = scene.instantiate() as Node3D
	root.add_child(hall)
	door_l = hall.find_child("DoorL", true, false) as Node3D
	door_r = hall.find_child("DoorR", true, false) as Node3D
	_tune_materials(hall)
	_instance_protos()
	_environment(parent)
	_lights()
	var fx_script := load_res.call("fx.gd") as GDScript
	var fx: RefCounted = fx_script.new()
	fx.set("load_res", load_res)
	fx.call("build", root, layout, quality, SUN_DIR)

# ---------------------------------------------------------------- prototypes -> MultiMesh
func _instance_protos() -> void:
	var protos := hall.find_child("Protos", true, false)
	if protos == null:
		push_error("royal_throne: palace.glb has no Protos")
		return
	for key: String in PROTOS:
		var proto := protos.find_child(PROTOS[key], true, false) as MeshInstance3D
		var list: Array = layout.get(key, [])
		if proto == null or list.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = proto.mesh
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, xf(list[i]))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = PROTOS[key] + "s"
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if key in ["columns", "chandeliers", "braziers"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mmi)
	protos.get_parent().remove_child(protos)
	protos.queue_free()

static func xf(d: Dictionary) -> Transform3D:
	var p: Array = d.get("p", [0, 0, 0])
	var s: float = float(d.get("s", 1.0))
	var b := Basis(Vector3.UP, float(d.get("ry", 0.0))).scaled(Vector3(s, s, s))
	return Transform3D(b, Vector3(p[0], p[1], p[2]))

static func v3(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

# ---------------------------------------------------------------- materials
func _tune_materials(node: Node) -> void:
	var seen := {}
	for mi: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s) as StandardMaterial3D
			if m == null or seen.has(m):
				continue
			seen[m] = true
			_tune(m)
	# glass, sky and fittings should not block the sun: only walls and solid things cast
	for n in ["Hall_Carpet", "Tapestry"]:
		var mi2 := node.find_child(n, true, false) as GeometryInstance3D
		if mi2: mi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _tune(m: StandardMaterial3D) -> void:
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mipmaps(m)
	match m.resource_name:
		"Glass":
			m.emission_energy_multiplier = 1.15
			m.albedo_color = Color(0.15, 0.13, 0.1)
		"Rose":
			m.emission_energy_multiplier = 3.2
		"Daylight":
			m.emission_energy_multiplier = 5.0
		"Ember":
			m.emission_energy_multiplier = 3.5
		"Candle":
			m.emission_enabled = true
			m.emission = Color(1.0, 0.75, 0.45)
			m.emission_energy_multiplier = 0.25
		"Velvet", "Banner", "Tapestry":
			m.rim_enabled = true
			m.rim = 0.45
			m.rim_tint = 0.6
		"Crystal":
			m.emission_enabled = true
			m.emission = Color(1.0, 0.9, 0.75)
			m.emission_energy_multiplier = 0.35
			m.metallic_specular = 1.0
		"Floor":
			m.metallic_specular = 0.6

## A glTF read at run time (a flat zip mod) may come without mipmaps: build them, or the
## marble floor shimmers.
func _mipmaps(m: StandardMaterial3D) -> void:
	for slot in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ORM, BaseMaterial3D.TEXTURE_EMISSION, BaseMaterial3D.TEXTURE_METALLIC, BaseMaterial3D.TEXTURE_ROUGHNESS, BaseMaterial3D.TEXTURE_AMBIENT_OCCLUSION]:
		var t := m.get_texture(slot) as ImageTexture
		if t == null:
			continue
		var img := t.get_image()
		if img == null or img.has_mipmaps() or img.is_compressed():
			continue
		img.generate_mipmaps()
		t.set_image(img)

# ---------------------------------------------------------------- environment
func _environment(parent: Node3D) -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.016, 0.012)
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.3, 0.28, 0.27)
	sm.sky_horizon_color = Color(0.9, 0.82, 0.7)
	sm.ground_horizon_color = Color(0.76, 0.66, 0.54)
	sm.ground_bottom_color = Color(0.34, 0.29, 0.24)
	sm.sky_curve = 0.25
	sm.ground_curve = 0.12
	sm.sun_angle_max = 0.0
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.55, 0.5)
	env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.55 if quality > 0 else 0.4
	env.glow_strength = 1.0
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 0.95
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.set_glow_level(1, 0.6)
	env.set_glow_level(3, 1.0)
	env.set_glow_level(5, 0.8)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.42, 0.36, 0.29)
	env.fog_light_energy = 0.6
	env.fog_density = 0.0065
	env.fog_sun_scatter = 0.35
	env.fog_aerial_perspective = 0.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.0
	var we := WorldEnvironment.new()
	we.name = "Atmosphere"
	we.environment = env
	parent.add_child(we)
	if quality >= 2:
		var probe := ReflectionProbe.new()
		probe.name = "HallReflections"
		probe.size = Vector3(26, 22, 70)
		probe.position = Vector3(0, 8, -2)
		probe.origin_offset = Vector3(0, -2, -10)
		probe.box_projection = true
		probe.interior = true
		probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		probe.intensity = 0.9
		root.add_child(probe)

# ---------------------------------------------------------------- lights
func _lights() -> void:
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color(1.0, 0.91, 0.78)
	sun.light_energy = 3.2
	sun.shadow_enabled = quality >= 1
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if quality >= 2 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 80.0
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.light_angular_distance = 0.6
	sun.light_specular = 0.6
	root.add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, SUN_DIR, Vector3.UP)
	if quality == 0:
		sun.light_energy = 0.0
	# chandeliers
	for c: Dictionary in layout.chandeliers:
		var o := Vector3(float(c.p[0]), float(c.p[1]), float(c.p[2]))
		var l := _omni(o + Vector3(0, -7.4, 0), Color(1.0, 0.8, 0.56), 2.6, 15.0)
		l.shadow_enabled = false
	# braziers
	for b: Dictionary in layout.braziers:
		var l := _omni(v3(b.p) + v3(layout.flames.brazier) + Vector3(0, 0.4, 0), Color(1.0, 0.55, 0.22), 3.4, 11.0)
		l.shadow_enabled = quality >= 2
		_flicker(l, 3.4)
	# torches: all on high, every other one on medium
	var i := 0
	for t: Dictionary in layout.torches:
		i += 1
		if quality == 0 or (quality == 1 and i % 2 == 0):
			continue
		var tx := xf(t)
		var l := _omni(tx * v3(layout.flames.torch) + Vector3(0, 0.25, 0), Color(1.0, 0.56, 0.24), 1.6, 6.5)
		_flicker(l, 1.6)
	# the throne under a warm spot from the canopy
	throne_light = SpotLight3D.new()
	throne_light.name = "ThroneLight"
	throne_light.light_color = Color(1.0, 0.86, 0.68)
	throne_light.light_energy = 6.0
	throne_light.spot_range = 14.0
	throne_light.spot_angle = 26.0
	throne_light.spot_attenuation = 0.6
	throne_light.shadow_enabled = quality >= 2
	root.add_child(throne_light)
	var seat := v3(layout.throne.seat)
	throne_light.look_at_from_position(seat + Vector3(0, 8.5, 6.5), seat + Vector3(0, 1.0, 0), Vector3.UP)
	# a soft fill on the tapestry and the apse
	var apse := _omni(Vector3(0, 9.0, -31.0), Color(1.0, 0.8, 0.55), 1.4, 12.0)
	apse.light_specular = 0.2
	# daylight through the doors (off until they open)
	door_light = SpotLight3D.new()
	door_light.name = "DoorLight"
	door_light.light_color = Color(1.0, 0.9, 0.74)
	door_light.light_energy = 0.0
	door_light.spot_range = 46.0
	door_light.spot_angle = 22.0
	door_light.spot_attenuation = 0.4
	door_light.shadow_enabled = quality >= 1
	root.add_child(door_light)
	door_light.look_at_from_position(Vector3(0, 6.5, float(layout.doors.vestibule[2]) + 3.0), Vector3(0, 0, 0), Vector3.UP)
	door_fill = _omni(Vector3(0, 4.5, float(layout.doors.vestibule[2])), Color(1.0, 0.9, 0.74), 0.0, 14.0)
	# the vestibule where the companies form up: bright, warm daylight from above
	var inside := _omni(Vector3(0, 6.0, 24.5), Color(1.0, 0.85, 0.66), 1.8, 12.0)
	inside.light_specular = 0.6
	for z in [38.5, 47.5]:
		var v := _omni(Vector3(0, 8.0, z), Color(1.0, 0.93, 0.8), 2.4 if quality > 0 else 1.6, 15.0)
		v.light_specular = 0.7

func _omni(p: Vector3, c: Color, e: float, r: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = c
	l.light_energy = e
	l.omni_range = r
	l.omni_attenuation = 1.2
	l.position = p
	root.add_child(l)
	return l

func _flicker(l: Light3D, base: float) -> void:
	flickers.append(l)
	_flicker_base.append(base)
	_flicker_seed.append(randf() * 100.0)

## Opens the doors: t in 0..1 (0 shut, 1 wide open, swinging into the hall).
func set_doors(t: float) -> void:
	var a := deg_to_rad(96.0) * ease(clampf(t, 0.0, 1.0), -1.8)
	if door_l: door_l.rotation.y = a
	if door_r: door_r.rotation.y = -a
	if door_light: door_light.light_energy = 7.0 * clampf(t * 1.4, 0.0, 1.0)
	if door_fill: door_fill.light_energy = 3.0 * clampf(t * 1.4, 0.0, 1.0)

func process(delta: float) -> void:
	_t += delta
	for i in flickers.size():
		var s := _flicker_seed[i]
		var f := 0.86 + 0.09 * sin(_t * 11.0 + s) + 0.05 * sin(_t * 23.7 + s * 1.3) + 0.03 * sin(_t * 5.1 + s * 0.7)
		flickers[i].light_energy = _flicker_base[i] * f
