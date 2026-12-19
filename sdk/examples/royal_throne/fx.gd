extends RefCounted
## The hall's atmosphere: candle, torch and brazier flames (one MultiMesh of billboards with a
## flickering shader), light shafts from the clerestory windows, dust floating in the sunbeams,
## sparks and smoke over the braziers.

const FLAME_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float energy = 3.0;
uniform vec4 tint : source_color = vec4(1.0, 0.78, 0.5, 1.0);
varying float flick;
void vertex() {
	float id = float(INSTANCE_ID) * 3.17;
	flick = 0.8 + 0.12 * sin(TIME * 13.0 + id) + 0.08 * sin(TIME * 29.0 + id * 1.7);
	vec2 v = VERTEX.xy;
	v.x += sin(TIME * 8.0 + id + v.y * 5.0) * 0.12 * max(v.y, 0.0);
	v.y *= 0.85 + 0.25 * flick;
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	vec3 right = normalize(INV_VIEW_MATRIX[0].xyz);
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 world = MODEL_MATRIX[3].xyz + right * v.x * sx + up * v.y * sy;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}
void fragment() {
	vec4 c = texture(tex, UV);
	ALBEDO = c.rgb * tint.rgb * energy * flick * c.a;
}
"""

const SHAFT_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float energy = 0.18;
uniform vec4 tint : source_color = vec4(1.0, 0.86, 0.62, 1.0);
varying float fade;
varying float seed;
void vertex() {
	seed = float(INSTANCE_ID);
	vec3 axis = MODEL_MATRIX[1].xyz;
	vec3 center = MODEL_MATRIX[3].xyz;
	float w = length(MODEL_MATRIX[0].xyz);
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - center);
	vec3 right = normalize(cross(normalize(axis), to_cam));
	vec3 world = center + right * VERTEX.x * w + axis * VERTEX.y;
	vec4 view = VIEW_MATRIX * vec4(world, 1.0);
	VERTEX = view.xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
	fade = smoothstep(1.5, 7.0, -view.z);
}
void fragment() {
	vec4 c = texture(tex, UV);
	float shimmer = 0.85 + 0.15 * sin(TIME * 0.6 + UV.y * 9.0 + seed);
	ALBEDO = tint.rgb * c.rgb * c.a * energy * fade * shimmer;
}
"""

var load_res: Callable

func build(root: Node3D, layout: Dictionary, quality: int, sun_dir: Vector3) -> void:
	_flames(root, layout, quality)
	if quality >= 1:
		_shafts(root, layout, sun_dir, quality)
		_dust(root, quality)
	if quality >= 2:
		for b: Dictionary in layout.braziers:
			var p := _v3(b.p) + _v3(layout.flames.brazier)
			_sparks(root, p)
			_smoke(root, p + Vector3(0, 0.8, 0))

func _tex(rel: String) -> Texture2D:
	return load_res.call(rel) as Texture2D

func _v3(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

static func _xf(d: Dictionary) -> Transform3D:
	var p: Array = d.get("p", [0, 0, 0])
	var b := Basis(Vector3.UP, float(d.get("ry", 0.0)))
	return Transform3D(b, Vector3(p[0], p[1], p[2]))

# ---------------------------------------------------------------- flames
func _flames(root: Node3D, layout: Dictionary, quality: int) -> void:
	var spots: Array = []     # [position, size]
	var fl: Dictionary = layout.flames
	for c: Dictionary in layout.chandeliers:
		var o := _xf(c)
		for f: Array in fl.chandelier:
			spots.append([o * _v3(f) + Vector3(0, -0.04, 0), 0.16])
	for t: Dictionary in layout.torches:
		spots.append([_xf(t) * _v3(fl.torch) + Vector3(0, -0.06, 0), 0.75])
	for b: Dictionary in layout.braziers:
		spots.append([_xf(b) * _v3(fl.brazier) + Vector3(0, -0.15, 0), 1.7])
		spots.append([_xf(b) * _v3(fl.brazier) + Vector3(0.18, -0.15, 0.1), 1.2])
		spots.append([_xf(b) * _v3(fl.brazier) + Vector3(-0.2, -0.15, -0.08), 1.3])
	var quad := QuadMesh.new()
	quad.size = Vector2(0.5, 1.0)
	quad.center_offset = Vector3(0, 0.5, 0)
	var sh := Shader.new()
	sh.code = FLAME_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("tex", _tex("textures/flame.png"))
	mat.set_shader_parameter("energy", 3.2 if quality > 0 else 2.4)
	quad.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = quad
	mm.instance_count = spots.size()
	for i in spots.size():
		var s: float = spots[i][1]
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(s, s, s)), spots[i][0]))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Flames"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-15, -2, -40), Vector3(30, 26, 80))
	root.add_child(mmi)

# ---------------------------------------------------------------- light shafts (clerestory, sun side)
func _shafts(root: Node3D, layout: Dictionary, sun_dir: Vector3, quality: int) -> void:
	var d := sun_dir.normalized()
	var xs := []
	var hall: Dictionary = layout.hall
	var nave: float = float(hall.NAVE)
	for w: Dictionary in layout.windows:
		var top := Vector3(nave + 0.3, 17.2, float(w.z))
		var len := (top.y - 0.0) / -d.y
		xs.append([top, len, 2.6])
		if quality >= 2:
			var low := Vector3(float(hall.W), 7.0, float(w.z))
			xs.append([low, 7.0 / -d.y, 1.8])
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	var sh := Shader.new()
	sh.code = SHAFT_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("tex", _tex("textures/light_shaft.png"))
	quad.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = quad
	mm.instance_count = xs.size() * 2
	var i := 0
	for s: Array in xs:
		var top: Vector3 = s[0]
		var len: float = s[1]
		for k in 2:
			var w: float = float(s[2]) * (1.0 if k == 0 else 0.55)
			var axis := -d * len
			var c := top + d * (len * 0.5) + Vector3(0, 0, (k - 0.5) * 0.6)
			var x := axis.cross(Vector3.FORWARD).normalized() * w
			var z := x.cross(axis).normalized()
			mm.set_instance_transform(i, Transform3D(Basis(x, axis, z), c))
			i += 1
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "LightShafts"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-15, -2, -40), Vector3(30, 26, 80))
	root.add_child(mmi)

# ---------------------------------------------------------------- dust in the light
func _dust(root: Node3D, quality: int) -> void:
	var p := CPUParticles3D.new()
	p.name = "Dust"
	p.amount = 420 if quality >= 2 else 160
	p.lifetime = 14.0
	p.preprocess = 14.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(7.5, 8.0, 27.0)
	p.position = Vector3(0, 8.5, 0)
	p.direction = Vector3(0.2, 0.3, -0.1)
	p.spread = 180.0
	p.gravity = Vector3(0, -0.006, 0)
	p.initial_velocity_min = 0.02
	p.initial_velocity_max = 0.08
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.4
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0))
	grad.set_color(1, Color(1, 1, 1, 0))
	grad.add_point(0.15, Color(1, 1, 1, 1))
	grad.add_point(0.85, Color(1, 1, 1, 1))
	p.color_ramp = grad
	var q := QuadMesh.new()
	q.size = Vector2(0.035, 0.035)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _tex("textures/dust.png")
	m.albedo_color = Color(1.0, 0.92, 0.78, 0.9)
	m.disable_receive_shadows = false
	m.emission_enabled = false
	q.material = m
	p.mesh = q
	p.visibility_aabb = AABB(Vector3(-9, -9, -30), Vector3(18, 18, 60))
	root.add_child(p)

# ---------------------------------------------------------------- brazier sparks and smoke
func _sparks(root: Node3D, at: Vector3) -> void:
	var p := CPUParticles3D.new()
	p.name = "Sparks"
	p.position = at
	p.amount = 24
	p.lifetime = 1.6
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.3
	p.direction = Vector3.UP
	p.spread = 25.0
	p.gravity = Vector3(0, 0.6, 0)
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.8
	p.damping_min = 0.4
	p.damping_max = 1.0
	p.scale_amount_min = 0.4
	p.scale_amount_max = 1.0
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.8, 0.4, 1))
	grad.set_color(1, Color(1.0, 0.3, 0.05, 0))
	p.color_ramp = grad
	var q := QuadMesh.new()
	q.size = Vector2(0.03, 0.03)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _tex("textures/dust.png")
	m.albedo_color = Color(4, 3, 2, 1)
	q.material = m
	p.mesh = q
	root.add_child(p)

func _smoke(root: Node3D, at: Vector3) -> void:
	var p := CPUParticles3D.new()
	p.name = "Smoke"
	p.position = at
	p.amount = 14
	p.lifetime = 5.0
	p.preprocess = 5.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.2
	p.direction = Vector3.UP
	p.spread = 12.0
	p.gravity = Vector3(0, 0.12, 0)
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 0.6
	p.angular_velocity_min = -20.0
	p.angular_velocity_max = 20.0
	p.scale_amount_min = 1.0
	p.scale_amount_max = 2.2
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 2.2))
	p.scale_amount_curve = curve
	var grad := Gradient.new()
	grad.set_color(0, Color(0.5, 0.45, 0.4, 0.0))
	grad.set_color(1, Color(0.5, 0.45, 0.4, 0.0))
	grad.add_point(0.2, Color(0.45, 0.4, 0.36, 0.22))
	p.color_ramp = grad
	var q := QuadMesh.new()
	q.size = Vector2(0.9, 0.9)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _tex("textures/smoke.png")
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	q.material = m
	p.mesh = q
	root.add_child(p)
