class_name SeraphWings
## G16: the Seraph wings (prop "5", misc/Wing01) made brighter and more majestic. The original
## mesh, texture and wine_01 pulse stay; on top of them (all additive, no glow pass needed, so the
## shop preview SubViewport shows the same):
##  - the wing material a little brighter (its Unity colour 0.588 left it dull next to the avatar),
##  - a glow pass: a warm gold rim, the cyan lights of the texture pulsing, a light sweep from the
##    root out to the tips,
##  - a soft golden aura behind the back,
##  - golden sparks drifting up off the wings and a few star glints flashing on them.
## Mesh space: the wings span x -1.39..1.39, y -0.55..0.55, z 0.07..1.04 (away from the back).

const SPARK_TEX := preload("res://Assets/Texture2D/attack_up_06.png")
const GLINT_TEX := preload("res://Assets/Texture2D/eye_lwy_t_sun_29_single.png")
const BASE_BRIGHT := 1.35          # x the original colour 0.588
const GLOW_SHADER := """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;
uniform sampler2D main_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 rim_col : source_color = vec4(1.0, 0.8, 0.42, 1.0);
uniform vec4 light_col : source_color = vec4(0.45, 0.95, 1.0, 1.0);
varying vec3 mpos;
void vertex() { mpos = VERTEX; }
void fragment() {
	vec3 t = texture(main_tex, UV).rgb;
	float fres = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 2.2);
	float lit = smoothstep(0.5, 0.85, t.b) * smoothstep(0.55, 0.85, t.g);
	float pulse = 0.65 + 0.35 * sin(TIME * 3.2);
	float span = clamp(abs(mpos.x) / 1.39, 0.0, 1.0);
	float d = fract(TIME * 0.42) * 1.7 - 0.35 - span;
	float sweep = exp(-d * d * 40.0);
	vec3 c = rim_col.rgb * fres * 0.45 + light_col.rgb * lit * pulse * 0.9 + rim_col.rgb * sweep * (0.15 + 0.3 * t.r);
	// written as colour / alpha so the additive result is c and the shop's transparent preview stays clear
	float a = clamp(max(c.r, max(c.g, c.b)), 0.0001, 1.0);
	ALBEDO = clamp(c / a, 0.0, 1.0);
	ALPHA = a;
}"""
## Billboard additive sprite for the aura and the particles: colour = tint x vertex colour x texture
## (the textures are black-backed, no alpha), written as colour / alpha like the glow pass. Keeps the
## particle's scale and its spin (INSTANCE_CUSTOM.x).
const SPRITE_SHADER := """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
uniform float strength = 1.0;
uniform float pulse = 0.0;
void vertex() {
	float a = INSTANCE_CUSTOM.x;
	vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	mat4 mw = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
	mw = mw * mat4(vec4(cos(a), -sin(a), 0.0, 0.0), vec4(sin(a), cos(a), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * mw * mat4(vec4(sc.x, 0.0, 0.0, 0.0), vec4(0.0, sc.y, 0.0, 0.0), vec4(0.0, 0.0, sc.z, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
}
void fragment() {
	vec4 t = texture(tex, UV) * (1.0 - smoothstep(0.38, 0.5, length(UV - 0.5)));   // no quad edge
	float p = 1.0 - pulse * (0.5 - 0.5 * sin(TIME * 1.8));
	vec3 c = clamp(tint.rgb * COLOR.rgb * COLOR.a * t.rgb * strength * p, 0.0, 1.0);
	float k = clamp(max(c.r, max(c.g, c.b)), 0.0001, 1.0);
	ALBEDO = c / k;
	ALPHA = k;
}"""

static var _glow_shader: Shader
static var _sprite_shader: Shader
static var _aura_mat: ShaderMaterial
static var _spark_mat: ShaderMaterial
static var _glint_mat: ShaderMaterial

## Adds the layers to a freshly created Wing01 effect (Rig.mount_props).
static func dress(fx: Node3D) -> void:
	var mesh := fx.find_child("MeshRenderer", true, false) as MeshInstance3D
	if mesh == null: return
	var base := mesh.get_active_material(0) as ShaderMaterial
	if base:
		var bright := base.duplicate() as ShaderMaterial
		var c: Color = bright.get_shader_parameter("color")
		bright.set_shader_parameter("color", Color(minf(c.r * BASE_BRIGHT, 1.0), minf(c.g * BASE_BRIGHT, 1.0), minf(c.b * BASE_BRIGHT, 1.0), c.a))
		if _glow_shader == null:
			_glow_shader = Shader.new(); _glow_shader.code = GLOW_SHADER
		var glow := ShaderMaterial.new()
		glow.shader = _glow_shader
		glow.set_shader_parameter("main_tex", base.get_shader_parameter("main_tex"))
		bright.next_pass = glow
		mesh.material_override = bright
	var marker := Node3D.new(); marker.name = "SeraphGlow"
	mesh.add_child(marker)
	mesh.add_child(_aura())
	mesh.add_child(_sparks())
	mesh.add_child(_glints())

static func _aura() -> MeshInstance3D:
	if _aura_mat == null:
		_aura_mat = _sprite_mat(SPARK_TEX, Color(1.0, 0.72, 0.32), 0.45)
		_aura_mat.set_shader_parameter("pulse", 0.5)
	var q := QuadMesh.new(); q.size = Vector2(2.8, 1.8)
	var mi := MeshInstance3D.new()
	mi.name = "SeraphAura"
	mi.mesh = q
	mi.material_override = _aura_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0, 0.05, 0.7)
	return mi

static func _sprite_mat(tex: Texture2D, tint: Color, strength: float) -> ShaderMaterial:
	if _sprite_shader == null:
		_sprite_shader = Shader.new(); _sprite_shader.code = SPRITE_SHADER
	var m := ShaderMaterial.new()
	m.shader = _sprite_shader
	m.set_shader_parameter("tex", tex)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("strength", strength)
	return m

## Embers: rise slowly off the whole wing surface, white-gold to orange, fading out.
static func _sparks() -> CPUParticles3D:
	if _spark_mat == null: _spark_mat = _sprite_mat(SPARK_TEX, Color.WHITE, 1.6)
	var p := CPUParticles3D.new()
	p.name = "SeraphSparks"
	var q := QuadMesh.new(); q.size = Vector2(1, 1); q.material = _spark_mat
	p.mesh = q
	p.amount = maxi(12, roundi(40 * UnityFX.density))
	p.lifetime = 1.7
	p.local_coords = false
	p.position = Vector3(0, 0, 0.55)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(1.3, 0.45, 0.35)
	p.direction = Vector3(0, 0, 1)
	p.spread = 70.0
	p.initial_velocity_min = 0.15
	p.initial_velocity_max = 0.45
	p.gravity = Vector3(0, 0.55, 0)
	p.damping_min = 0.2; p.damping_max = 0.4
	p.scale_amount_min = 0.04
	p.scale_amount_max = 0.09
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.3)); sc.add_point(Vector2(0.15, 1.0)); sc.add_point(Vector2(1, 0.0))
	p.scale_amount_curve = sc
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.97, 0.85, 1.0))
	g.set_color(1, Color(1.0, 0.45, 0.1, 0.0))
	g.add_point(0.4, Color(1.0, 0.8, 0.35, 0.9))
	p.color_ramp = g
	p.emitting = true
	return p

## Star glints: a few flash on the wing for a moment (grow, then shrink), slowly turning.
static func _glints() -> CPUParticles3D:
	if _glint_mat == null: _glint_mat = _sprite_mat(GLINT_TEX, Color.WHITE, 1.4)
	var p := CPUParticles3D.new()
	p.name = "SeraphSparksGlint"
	var q := QuadMesh.new(); q.size = Vector2(1, 1); q.material = _glint_mat
	p.mesh = q
	p.amount = 5
	p.lifetime = 0.9
	p.randomness = 0.6
	p.local_coords = true
	p.position = Vector3(0, 0, 0.5)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(1.25, 0.4, 0.3)
	p.initial_velocity_min = 0.0
	p.initial_velocity_max = 0.0
	p.gravity = Vector3.ZERO
	p.angular_velocity_min = -90.0
	p.angular_velocity_max = 90.0
	p.scale_amount_min = 0.25
	p.scale_amount_max = 0.45
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0)); sc.add_point(Vector2(0.35, 1.0)); sc.add_point(Vector2(1, 0))
	p.scale_amount_curve = sc
	p.color = Color(1.0, 0.9, 0.6, 1.0)
	p.emitting = true
	return p
