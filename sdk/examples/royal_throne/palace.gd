extends RefCounted
## Builds the throne hall from the mod's assets: the palace model (models/palace.glb), the
## repeated props it carries as prototypes (columns, pilasters, banners, torches, chandeliers,
## braziers) instanced with MultiMesh from data/layout.json, the materials' final touches, the
## lights, the environment and the atmosphere (light shafts, dust, energy flames). The hall wears
## the game's own map textures (materials named Game_<texture>).
## Quality: 0 low, 1 medium, 2 high (lights, shadows, particles and post effects scale with it).

const PROTOS := {
	"columns": "Column", "pilasters": "Pilaster", "apse_pilasters": "PilasterApse",
	"chandeliers": "Chandelier", "torches": "Torch", "banners": "Banner", "braziers": "Brazier",
}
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
var _door_x: Array[float] = [-1.5, 1.5]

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
	if door_l and door_r: _door_x = [door_l.position.x, door_r.position.x]
	tune_materials(hall)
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
## Gives the mod's materials under `node` their final touches (also used for the regalia).
func tune_materials(node: Node) -> void:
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
	# light strips, the carpet and cloth should not darken the hall: only solid things cast
	for n in ["Hall_Carpet", "Hall_Glow", "Hall_DaisGlow", "ApseBanner"]:
		var mi2 := node.find_child(n, true, false) as GeometryInstance3D
		if mi2: mi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## The hall wears the game's own map art: a material named Game_<texture> takes
## res://Assets/Texture2D/<texture>.png. The game paints its maps flat (unlit), so these stay
## mostly matte and are lifted a little by their own colour, like the game's lightmapped levels.
func _tune(m: StandardMaterial3D) -> void:
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var n := m.resource_name
	if n.begins_with("Game_"):
		var tex := load("res://Assets/Texture2D/%s.png" % n.substr(5)) as Texture2D
		if tex == null:
			push_warning("royal_throne: the game has no texture %s" % n.substr(5))
			return
		m.albedo_texture = tex
		m.albedo_color = Color.WHITE
		m.vertex_color_use_as_albedo = false
		m.metallic = 0.0
		m.metallic_specular = 0.35
		m.roughness = 0.7
		m.emission_enabled = true
		m.emission_texture = tex
		m.emission = Color(1, 1, 1)
		m.emission_energy_multiplier = 0.18
		match n.substr(5):
			"CoM_Halo_morning_sky01":
				m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				m.albedo_color = Color(1.25, 1.2, 1.15)
			"CoM_Halo_level_04_04":
				m.emission_energy_multiplier = 2.4
			"CoM_Halo_level_02_a01_01":
				m.metallic_specular = 0.6
				m.roughness = 0.35
				m.emission_energy_multiplier = 0.12
		return
	_mipmaps(m)
	match n:
		"Glow":
			m.emission_energy_multiplier = 1.9
		"Amber":
			m.emission_energy_multiplier = 3.0
		"Daylight":
			m.emission_energy_multiplier = 4.0
		"Emblem":
			m.emission_energy_multiplier = 2.2
		"Gold":
			m.metallic = 0.55
			m.roughness = 0.3
			m.metallic_specular = 0.8
			m.emission_enabled = true
			m.emission = Color(0.42, 0.3, 0.08)
			m.emission_energy_multiplier = 0.35
		"Velvet", "Banner", "Carpet":
			m.rim_enabled = true
			m.rim = 0.35
			m.rim_tint = 0.6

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
## Clean and bright like the game's levels: a cool ambient, a little haze, a soft bloom on the
## light strips.
func _environment(parent: Node3D) -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.07, 0.11)
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.42, 0.5, 0.62)
	sm.sky_horizon_color = Color(0.85, 0.86, 0.88)
	sm.ground_horizon_color = Color(0.62, 0.66, 0.72)
	sm.ground_bottom_color = Color(0.25, 0.28, 0.34)
	sm.sun_angle_max = 0.0
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.74, 0.8, 0.9)
	env.ambient_light_energy = 0.75
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.1
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.6 if quality > 0 else 0.45
	env.glow_strength = 1.0
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.set_glow_level(1, 0.7)
	env.set_glow_level(3, 1.0)
	env.set_glow_level(5, 0.6)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.5, 0.58, 0.7)
	env.fog_light_energy = 0.5
	env.fog_density = 0.0035
	env.fog_sun_scatter = 0.2
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.08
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
		probe.intensity = 0.8
		root.add_child(probe)

# ---------------------------------------------------------------- lights
const CYAN := Color(0.45, 0.88, 1.0)
const COOL := Color(0.86, 0.93, 1.0)

func _lights() -> void:
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.light_energy = 1.7
	sun.shadow_enabled = quality >= 1
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if quality >= 2 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 80.0
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.light_angular_distance = 0.6
	sun.light_specular = 0.5
	root.add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, SUN_DIR, Vector3.UP)
	if quality == 0:
		sun.light_energy = 0.6
	# the halo lamps over the nave
	for c: Dictionary in layout.chandeliers:
		var o := Vector3(float(c.p[0]), float(c.p[1]), float(c.p[2]))
		var l := _omni(o + Vector3(0, -6.0, 0), COOL, 2.4, 16.0)
		l.shadow_enabled = false
	# the energy pylons by the stairs
	for b: Dictionary in layout.braziers:
		var l := _omni(v3(b.p) + v3(layout.flames.brazier) + Vector3(0, 0.3, 0), CYAN, 2.6, 9.0)
		l.shadow_enabled = quality >= 2
		_flicker(l, 2.6)
	# the light bars on the columns: all on high, every other one on medium
	var i := 0
	for t: Dictionary in layout.torches:
		i += 1
		if quality == 0 or (quality == 1 and i % 2 == 0):
			continue
		var l := _omni(xf(t) * v3(layout.flames.torch), CYAN, 0.9, 5.0)
		l.light_specular = 0.3
	# the throne in a warm gold spot from above
	throne_light = SpotLight3D.new()
	throne_light.name = "ThroneLight"
	throne_light.light_color = Color(1.0, 0.86, 0.62)
	throne_light.light_energy = 5.0
	throne_light.spot_range = 14.0
	throne_light.spot_angle = 24.0
	throne_light.spot_attenuation = 0.6
	throne_light.shadow_enabled = quality >= 2
	root.add_child(throne_light)
	var seat := v3(layout.throne.seat)
	throne_light.look_at_from_position(seat + Vector3(0, 8.5, 6.5), seat + Vector3(0, 1.0, 0), Vector3.UP)
	# a soft fill in the apse, a cyan wash on the banner
	var apse := _omni(Vector3(0, 8.0, -31.0), COOL, 1.4, 12.0)
	apse.light_specular = 0.2
	var wash := _omni(Vector3(0, 3.0, -33.0), CYAN, 1.2, 7.0)
	wash.light_specular = 0.0
	# daylight through the doors (off until they open)
	door_light = SpotLight3D.new()
	door_light.name = "DoorLight"
	door_light.light_color = Color(1.0, 0.96, 0.88)
	door_light.light_energy = 0.0
	door_light.spot_range = 46.0
	door_light.spot_angle = 22.0
	door_light.spot_attenuation = 0.4
	door_light.shadow_enabled = quality >= 1
	root.add_child(door_light)
	door_light.look_at_from_position(Vector3(0, 6.5, float(layout.doors.vestibule[2]) + 3.0), Vector3(0, 0, 0), Vector3.UP)
	door_fill = _omni(Vector3(0, 4.5, float(layout.doors.vestibule[2])), Color(1.0, 0.96, 0.88), 0.0, 14.0)
	# the vestibule where the companies form up: bright white panels
	var inside := _omni(Vector3(0, 6.0, 24.5), COOL, 1.6, 12.0)
	inside.light_specular = 0.5
	for z in [38.5, 47.5]:
		var v := _omni(Vector3(0, 7.5, z), Color(1.0, 0.98, 0.94), 2.2 if quality > 0 else 1.6, 14.0)
		v.light_specular = 0.6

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

## Opens the doors: t in 0..1 (0 shut, 1 wide open). The leaves slide apart into the wall.
func set_doors(t: float) -> void:
	var k := smoothstep(0.0, 1.0, clampf(t, 0.0, 1.0))
	var slide := float(layout.doors.get("slide", 3.05))
	if door_l: door_l.position.x = _door_x[0] - slide * k
	if door_r: door_r.position.x = _door_x[1] + slide * k
	if door_light: door_light.light_energy = 6.0 * clampf(t * 1.4, 0.0, 1.0)
	if door_fill: door_fill.light_energy = 2.6 * clampf(t * 1.4, 0.0, 1.0)

func process(delta: float) -> void:
	_t += delta
	for i in flickers.size():
		var s := _flicker_seed[i]
		var f := 0.9 + 0.06 * sin(_t * 7.0 + s) + 0.04 * sin(_t * 17.3 + s * 1.3)
		flickers[i].light_energy = _flicker_base[i] * f
