extends Node3D
## G25 Zombies: the hole a zombie climbs out of. It tears open as the zombie starts to rise
## (spawn_hole.gdshader on a floor plane, a burst of rubble), stays while it climbs (ZRise) and
## fades away after. Pooled by ZombieMode: show_at() reuses a finished hole.

const SHADER := preload("res://mods/comi_zombies/spawn_hole.gdshader")
const RADIUS := 1.25
const OPEN_TIME := 0.22
const HOLD := 2.0       # the rise (Zombie.RISE_TIME 1.67 s) and a moment more
const FADE := 1.4

static var _mat: ShaderMaterial
static var _rubble: StandardMaterial3D

var t := -1.0           # time since it opened; < 0: finished, free for reuse
var _plane: MeshInstance3D
var _dirt: CPUParticles3D

func _init() -> void:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = SHADER
		_rubble = StandardMaterial3D.new()
		_rubble.albedo_color = Color(0.2, 0.18, 0.16)
		_rubble.roughness = 1.0
	_plane = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(RADIUS * 2.0, RADIUS * 2.0)
	_plane.mesh = pm
	_plane.material_override = _mat
	_plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_plane.position.y = 0.03
	add_child(_plane)
	_dirt = CPUParticles3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	bm.material = _rubble
	_dirt.mesh = bm
	_dirt.amount = 18
	_dirt.lifetime = 0.9
	_dirt.one_shot = true
	_dirt.explosiveness = 0.85
	_dirt.emitting = false
	_dirt.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_dirt.emission_sphere_radius = RADIUS * 0.35
	_dirt.direction = Vector3.UP
	_dirt.spread = 40.0
	_dirt.initial_velocity_min = 2.2
	_dirt.initial_velocity_max = 4.2
	_dirt.gravity = Vector3(0, -12.0, 0)
	_dirt.angular_velocity_min = -360.0
	_dirt.angular_velocity_max = 360.0
	_dirt.scale_amount_min = 0.05
	_dirt.scale_amount_max = 0.16
	_dirt.position.y = 0.1
	_dirt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_dirt)
	visible = false
	set_process(false)

## Opens at `pos` on a floor with up vector `normal`, `size` times as wide (a brute, the boss).
func show_at(pos: Vector3, normal: Vector3, size := 1.0) -> void:
	var up := normal.normalized() if normal.length() > 0.5 else Vector3.UP
	var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	var b := Basis(side, up, side.cross(up).normalized())
	global_transform = Transform3D(b.rotated(up, randf() * TAU).scaled(Vector3.ONE * size), pos)
	reset_physics_interpolation()   # a pooled hole: a cut, not a slide from where it last opened
	_plane.set_instance_shader_parameter("seed", randf() * 100.0)
	_plane.set_instance_shader_parameter("fade", 1.0)
	_plane.scale = Vector3.ONE * 0.3
	t = 0.0
	visible = true
	_dirt.restart()
	set_process(true)

func free_for_reuse() -> bool:
	return t < 0.0

func _process(delta: float) -> void:
	t += delta
	var k := clampf(t / OPEN_TIME, 0.0, 1.0)
	_plane.scale = Vector3.ONE * lerpf(0.3, 1.0, 1.0 - pow(1.0 - k, 3.0))
	var f := 1.0 - clampf((t - HOLD) / FADE, 0.0, 1.0)
	_plane.set_instance_shader_parameter("fade", f)
	if t >= HOLD + FADE:
		t = -1.0
		visible = false
		set_process(false)
