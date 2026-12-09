class_name UnityTrail
extends MeshInstance3D
## Port of Unity's TrailRenderer: records the parent's path and draws a camera-facing ribbon whose
## width runs StartWidth -> EndWidth and colour through the 5 Colors over Time seconds.
## Unlike Unity, detach() lets the ribbon fade out instead of vanishing with its bullet.

var time := 1.0
var start_width := 1.0
var end_width := 1.0
var colors: Array = []          # 5 Colors, head -> tail
var min_vertex_distance := 0.1
var _pts: Array = []            # [position, birth time], oldest first
var _now := 0.0
var _detached := false
var _target: Node3D
var _im := ImmediateMesh.new()

func setup(d: Dictionary, mat: Material) -> void:
	time = maxf(0.01, float(d.time))
	start_width = float(d.start_width)
	end_width = float(d.end_width)
	colors = []
	for c in d.colors: colors.append(Color(c[0], c[1], c[2], c[3]))
	min_vertex_distance = maxf(0.01, float(d.min_vertex_distance))
	material_override = mat
	mesh = _im
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384.0
	top_level = true

func _ready() -> void:
	_im = ImmediateMesh.new()   # never share a ribbon mesh with the template or other copies
	mesh = _im
	if has_meta("trail") and colors.is_empty(): setup(get_meta("trail"), material_override)
	_target = get_parent() as Node3D
	global_transform = Transform3D.IDENTITY
	if _target: _pts.append([_head(), _now])

## Start again from where the followed node is now (the effect was just placed and played).
func restart() -> void:
	if _detached or not is_instance_valid(_target): return
	_pts = [[_target.global_position, _now]]

## Stop following the parent (the bullet arrived); the ribbon fades out and frees itself.
func detach(world: Node) -> void:
	if _detached: return
	if is_instance_valid(_target): _add_point(_head(), true)
	_detached = true
	reparent(world, false)
	global_transform = Transform3D.IDENTITY

## Where the followed node is drawn this frame (physics interpolation draws a moving body between
## its last two ticks; its plain global_position is the latest tick, up to one tick ahead).
func _head() -> Vector3:
	return _target.get_global_transform_interpolated().origin

func _add_point(p: Vector3, force := false) -> void:
	if force or _pts.is_empty() or (p - _pts[-1][0]).length() >= min_vertex_distance:
		_pts.append([p, _now])

func _process(delta: float) -> void:
	_now += delta
	if not _detached and is_instance_valid(_target):
		_add_point(_head())
	while _pts.size() > 0 and _now - _pts[0][1] > time:
		_pts.pop_front()
	if _detached and _pts.size() < 2:
		queue_free(); return
	_rebuild()

func _color(f: float) -> Color:
	if colors.size() < 2: return Color.WHITE
	var x := clampf(f, 0.0, 1.0) * (colors.size() - 1)
	var i := mini(int(x), colors.size() - 2)
	return colors[i].lerp(colors[i + 1], x - i)

func _rebuild() -> void:
	_im.clear_surfaces()
	var pts := _pts.duplicate()
	if not _detached and is_instance_valid(_target):
		pts.append([_head(), _now])
	if pts.size() < 2: return
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var eye := cam.global_position
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var n := pts.size()
	for k in n:
		var i := n - 1 - k   # head first
		var p: Vector3 = pts[i][0]
		var age := clampf((_now - pts[i][1]) / time, 0.0, 1.0)
		var a: Vector3 = pts[mini(i + 1, n - 1)][0]
		var b: Vector3 = pts[maxi(i - 1, 0)][0]
		var dir := a - b
		if dir.length_squared() < 1e-8: dir = Vector3.FORWARD
		var side := dir.cross(eye - p)
		side = side.normalized() if side.length_squared() > 1e-10 else Vector3.UP
		var w := lerpf(start_width, end_width, age) * 0.5
		var col := _color(age)
		var u := float(k) / float(n - 1)
		_im.surface_set_color(col); _im.surface_set_uv(Vector2(u, 0.0)); _im.surface_add_vertex(p + side * w)
		_im.surface_set_color(col); _im.surface_set_uv(Vector2(u, 1.0)); _im.surface_add_vertex(p - side * w)
	_im.surface_end()
