class_name ReviveMarker
extends MeshInstance3D
## G24: the original "this is you" chevron above the player's head after (re)spawning
## (Resources/misc/ReviveEffect_Blue|Red, Player.CreatePlayerSubEffectObjects / ShowRevivalEffect).
## The prefab is one mesh (Mesh/blue|red.asset: a 0.37 x 0.31 m downward chevron, 4 vertices) with
## an untextured COL_DO_2S_AB material (two-sided, alpha blend, _Color only), parented to the
## player at local (0, 2.6, 0) with the player's rotation. AnimationUtil.PlayAnimate plays its
## legacy clip UpsideDown looped (local y 2.6 -> 3.0 -> 2.6 over 1.33 s, Hermite slopes 0.6 / 0 /
## -0.6) for 3 s through AnimationTimer, whose end event stops the clip and hides it.
## The original shows it only for the local player (IsMaster); group 1 (port team 1) is blue.

const PLAY_TIME := 3.0
const BLUE := Color(0.19117647, 0.6257208, 1.0)   # Material/Standard_13
const RED := Color(1.0, 0.0, 0.0)                 # Material/Standard_7
## UpsideDown.anim position keys: [time, y, in slope, out slope]
const KEYS := [[0.0, 2.6, 0.6, 0.6], [0.6666667, 3.0, 0.0, 0.0], [1.3333334, 2.6, -0.6, -0.6]]

static var _mesh: ArrayMesh
var _t := -1.0

## Shows (or restarts) the marker over `actor`, coloured for its team.
static func show_on(actor: Node3D, team: int) -> ReviveMarker:
	var m := actor.get_node_or_null("ReviveMarker") as ReviveMarker
	if m == null:
		m = ReviveMarker.new()
		m.name = "ReviveMarker"
		actor.add_child(m)
	m.restart(BLUE if team == 1 else RED)
	return m

func _init() -> void:
	mesh = _chevron()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false
	set_process(false)

func restart(color: Color) -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = color
	material_override = mat
	_t = 0.0
	position = Vector3(0, KEYS[0][1], 0)
	rotation = Vector3.ZERO
	visible = true
	set_process(true)

## Hides it (the player died before the 3 s ended).
func restart_hidden() -> void:
	_t = -1.0
	visible = false
	set_process(false)

func playing() -> bool:
	return _t >= 0.0

func _process(delta: float) -> void:
	_t += delta
	if _t >= PLAY_TIME:
		_t = -1.0
		visible = false
		set_process(false)
		return
	position.y = height(_t)

## The clip's local y at time t (WrapMode.Loop).
static func height(t: float) -> float:
	var len: float = KEYS[-1][0]
	t = fposmod(t, len)
	for i in KEYS.size() - 1:
		var a: Array = KEYS[i]; var b: Array = KEYS[i + 1]
		if t <= b[0]:
			var dt: float = b[0] - a[0]
			var s: float = (t - a[0]) / dt
			var s2: float = s * s; var s3: float = s2 * s
			return (2 * s3 - 3 * s2 + 1) * a[1] + (s3 - 2 * s2 + s) * dt * a[3] \
				+ (-2 * s3 + 3 * s2) * b[1] + (s3 - s2) * dt * b[2]
	return KEYS[0][1]

## Mesh/blue.asset (red.asset has the same vertices): triangles 0-1-2 and 1-3-2.
static func _chevron() -> ArrayMesh:
	if _mesh: return _mesh
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0.18380444, 0.15544337, 0), Vector3(0, 0.08715595, 0),
		Vector3(0, -0.15544337, 0), Vector3(-0.18380444, 0.15544337, 0)])
	arr[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 1, 3, 2])
	_mesh = ArrayMesh.new()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return _mesh
