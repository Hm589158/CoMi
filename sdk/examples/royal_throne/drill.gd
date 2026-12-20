extends RefCounted
## The ceremony's moves, made for the game's own fighters.
##
## Every suit of the game hangs on the same biped skeleton (Bip01 ...) and shares the game's
## clips (res://game/anim/player_anims.res). The game has no march, salute or genuflection, so
## this builds them: each pose starts from the game's rifle-at-rest stance and is bent with a few
## operations given in the fighter's own space (+Z ahead, +Y up, +X to his left):
##   ["rot", bone, axis, degrees]          turn a bone about its joint (its children follow)
##   ["ik", "L"|"R"|"LA"|"RA", target, pole]  put a foot (leg) or a hand (arm) on a point
##   ["keep", bone]                        give a bone back its stance orientation (feet flat)
##   ["root", offset]                      move the whole body (Bip01)
## and every clip is keyed on all bones, so the fighters can blend from one to the next.

const UP_BASE := "Idle01_SubmachineGuns_UpperBody"
const LOW_BASE := "Idle01_SubmachineGuns_LowerBody"
const CHAINS := {
	"L": ["Bip01 L Thigh", "Bip01 L Calf", "Bip01 L Foot"],
	"R": ["Bip01 R Thigh", "Bip01 R Calf", "Bip01 R Foot"],
	"LA": ["Bip01 L UpperArm", "Bip01 L Forearm", "Bip01 L Hand"],
	"RA": ["Bip01 R UpperArm", "Bip01 R Forearm", "Bip01 R Hand"],
}

## The march: one cycle is two steps; the feet strike at STEP_AT (seconds in the cycle).
const MARCH_CYCLE := 0.9
const STRIDE := 0.27             # each foot reaches this far ahead of and behind the hip
const MARCH_SPEED := 4.0 * STRIDE / MARCH_CYCLE
const STEP_AT := [0.03, 0.48]

class Pose:
	var rot: Array[Quaternion] = []
	var pos: Array[Vector3] = []

var _names: PackedStringArray = []
var _parent: PackedInt32Array = []
var _idx := {}
var _order: PackedInt32Array = []   # parents before children
var _base := Pose.new()
var _base_g: Array[Transform3D] = []
var _rest_g: Array[Transform3D] = []
var _grip := Transform3D.IDENTITY
var _armed := false               # the clips being made re-grip the rifle after each pose
var _tracked: PackedInt32Array = []
var _moved: PackedInt32Array = []   # bones whose position the stance moves off the rest

## `sk` is a fighter's skeleton (all suits share the layout); `game_lib` the game's clips.
func _init(sk: Skeleton3D, game_lib: AnimationLibrary) -> void:
	var n := sk.get_bone_count()
	for i in n:
		_names.append(sk.get_bone_name(i))
		_parent.append(sk.get_bone_parent(i))
		_idx[sk.get_bone_name(i)] = i
		_base.rot.append(sk.get_bone_rest(i).basis.get_rotation_quaternion())
		_base.pos.append(sk.get_bone_rest(i).origin)
	var seen := {}
	for i in n: _visit(i, seen)
	# the stance: legs from the lower-body clip, the rest from the upper-body clip
	var upper := {}
	var ub := sk.find_bone("UpBodyRotate")
	for i in n:
		var p := i
		while p != -1 and p != ub: p = _parent[p]
		upper[i] = p == ub and i != ub
	var keyed := {}
	for which in [LOW_BASE, UP_BASE]:
		var a: Animation = game_lib.get_animation(which) if game_lib and game_lib.has_animation(which) else null
		if a == null: continue
		for t in a.get_track_count():
			var bone := String(a.track_get_path(t).get_concatenated_subnames())
			if not _idx.has(bone): continue
			var i: int = _idx[bone]
			if bool(upper[i]) != (which == UP_BASE): continue
			keyed[i] = true
			if a.track_get_type(t) == Animation.TYPE_ROTATION_3D:
				_base.rot[i] = a.rotation_track_interpolate(t, 0.0)
			elif a.track_get_type(t) == Animation.TYPE_POSITION_3D:
				_base.pos[i] = a.position_track_interpolate(t, 0.0)
	for i in n:
		if keyed.has(i) or _names[i] == "Bip01": _tracked.append(i)
		if _names[i] == "Bip01" or _base.pos[i].distance_to(sk.get_bone_rest(i).origin) > 0.001:
			_moved.append(i)
	if not _idx.has("Bip01 Prop1") or not _moved.has(_idx["Bip01 Prop1"]):
		if _idx.has("Bip01 Prop1"): _moved.append(_idx["Bip01 Prop1"])
	var rest := Pose.new()
	for i in n:
		rest.rot.append(sk.get_bone_rest(i).basis.get_rotation_quaternion())
		rest.pos.append(sk.get_bone_rest(i).origin)
	_rest_g = _globals(rest)
	_base_g = _globals(_base)
	# the right hand on the rifle's grip, as the game's stance holds it
	if _idx.has("Bip01 Prop1"):
		_grip = _base_g[_idx["Bip01 Prop1"]].affine_inverse() * _base_g[_idx["Bip01 R Hand"]]
	# the game's stance is a fighting crouch, bladed, the rifle at the shoulder: stand the men up
	# straight and square, feet together, the rifle carried upright at the right side
	var hip := _rest_g[_idx["Bip01"]].origin
	var stance: Array = [["rest", "Bip01"], ["place", "Bip01", hip - Vector3(0, 0.012, 0)], ["rest", "Bip01 Pelvis"],
		["rest", "UpBodyRotate"], ["rest", "Bip01 Spine"], ["rest", "Bip01 Spine1"], ["rest", "Bip01 Neck"],
		["rest", "Bip01 Head"], ["rest", "Bip01 L Clavicle"], ["rest", "Bip01 R Clavicle"],
		["ik", "L", _rest_g[_idx["Bip01 L Foot"]].origin + Vector3(-0.015, 0, 0), Vector3(0, 0, 1)],
		["ik", "R", _rest_g[_idx["Bip01 R Foot"]].origin + Vector3(0.015, 0, 0), Vector3(0, 0, 1)],
		["rest", "Bip01 L Foot"], ["rest", "Bip01 R Foot"],
		["ik", "LA", Vector3(0.43, 0.68, 0.06), Vector3(0.3, 0, -1)], ["rest", "Bip01 L Hand"]]
	_base = _apply(stance)
	_base_g = _globals(_base)
	if _idx.has("Bip01 Prop1"):
		_base = _apply([["rifle", CARRY], ["grip"]])
		_base_g = _globals(_base)

## The rifle carried upright at the right side, barrel up, the magazine forward: the grip's place
## and the Prop1 frame (x: the rifle's underside, z: the barrel).
const CARRY := [Vector3(-0.5, 0.64, 0.14), Vector3(0, 0.12, 1), Vector3(0, 1, -0.1)]

func _visit(i: int, seen: Dictionary) -> void:
	if seen.has(i): return
	if _parent[i] != -1: _visit(_parent[i], seen)
	seen[i] = true
	_order.append(i)

## A bone's place in the stance (fighter space), moved by `off`.
func _at(bone: String, off := Vector3.ZERO) -> Vector3:
	return _rest_origin(bone) + off

func _rest_origin(bone: String) -> Vector3:
	return _base_g[_idx[bone]].origin if _idx.has(bone) else Vector3.ZERO

func has_bone(bone: String) -> bool:
	return _idx.has(bone)

# ---------------------------------------------------------------- posing
func _globals(p: Pose) -> Array[Transform3D]:
	var g: Array[Transform3D] = []
	g.resize(_names.size())
	for i in _order:
		var local := Transform3D(Basis(p.rot[i]), p.pos[i])
		g[i] = local if _parent[i] == -1 else g[_parent[i]] * local
	return g

func _copy(p: Pose) -> Pose:
	var q := Pose.new()
	q.rot = p.rot.duplicate()
	q.pos = p.pos.duplicate()
	return q

## Turns bone `i` by `r` (a rotation in fighter space) about its joint.
func _turn(p: Pose, i: int, r: Quaternion) -> void:
	var g := _globals(p)
	var pq := Quaternion.IDENTITY if _parent[i] == -1 else g[_parent[i]].basis.get_rotation_quaternion()
	p.rot[i] = (pq.inverse() * r * pq * p.rot[i]).normalized()

## Turns bone `a` so that the way to bone `b` points along `dir`.
func _aim(p: Pose, a: int, b: int, dir: Vector3) -> void:
	var g := _globals(p)
	var v := (g[b].origin - g[a].origin).normalized()
	var d := dir.normalized()
	if v.dot(d) > 0.99999: return
	if v.dot(d) < -0.9999:
		_turn(p, a, Quaternion(v.cross(Vector3.UP if absf(v.y) < 0.9 else Vector3.RIGHT).normalized(), PI))
		return
	_turn(p, a, Quaternion(v, d))

## Two-bone reach: the end of the chain on `target`, the middle joint bent towards `pole`.
func _ik(p: Pose, chain: Array, target: Vector3, pole: Vector3) -> void:
	var a: int = _idx[chain[0]]
	var b: int = _idx[chain[1]]
	var c: int = _idx[chain[2]]
	var g := _globals(p)
	var pa := g[a].origin
	var l1 := g[a].origin.distance_to(g[b].origin)
	var l2 := g[b].origin.distance_to(g[c].origin)
	var to := target - pa
	var d := clampf(to.length(), absf(l1 - l2) + 0.001, l1 + l2 - 0.0005)
	var n := to.normalized()
	var m := pole - n * pole.dot(n)
	if m.length() < 0.0001: m = Vector3.FORWARD.cross(n)
	m = m.normalized()
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var mid := pa + n * l1 * cos_a + m * l1 * sqrt(1.0 - cos_a * cos_a)
	_aim(p, a, b, mid - pa)
	g = _globals(p)
	_aim(p, b, c, pa + n * d - g[b].origin)

func _apply(ops: Array, from: Pose = null) -> Pose:
	var p := _copy(from if from else _base)
	for op: Array in ops:
		match String(op[0]):
			"rot":
				if _idx.has(op[1]): _turn(p, _idx[op[1]], Quaternion((op[2] as Vector3).normalized(), deg_to_rad(float(op[3]))))
			"ik":
				_ik(p, CHAINS[op[1]], op[2], op[3])
			"keep":
				var i: int = _idx[op[1]]
				var g := _globals(p)
				var want := _base_g[i].basis.get_rotation_quaternion()
				var now := g[i].basis.get_rotation_quaternion()
				_turn(p, i, want * now.inverse())
			"root":
				var r: int = _idx["Bip01"]
				p.pos[r] += op[1]
			"rest":
				if _idx.has(op[1]):
					var i: int = _idx[op[1]]
					var g := _globals(p)
					_turn(p, i, _rest_g[i].basis.get_rotation_quaternion() * g[i].basis.get_rotation_quaternion().inverse())
			"place":
				p.pos[_idx[op[1]]] = op[2]
			"rifle":
				var spec: Array = op[1]
				var z := (spec[2] as Vector3).normalized()
				var x := ((spec[1] as Vector3) - z * (spec[1] as Vector3).dot(z)).normalized()
				var want := Transform3D(Basis(x, z.cross(x), z), spec[0])
				var i: int = _idx["Bip01 Prop1"]
				var g := _globals(p)
				var local := g[_parent[i]].affine_inverse() * want
				p.rot[i] = local.basis.get_rotation_quaternion()
				p.pos[i] = local.origin
			"grip":
				var g := _globals(p)
				var want: Transform3D = g[_idx["Bip01 Prop1"]] * _grip
				_ik(p, CHAINS["RA"], want.origin, Vector3(-1, -0.3, -0.5))
				var i: int = _idx["Bip01 R Hand"]
				g = _globals(p)
				_turn(p, i, want.basis.get_rotation_quaternion() * g[i].basis.get_rotation_quaternion().inverse())
	return p

## An animation from `keys` = [[time, ops], ...]; `loop` clips wrap their last key onto the first.
func clip(length: float, keys: Array, loop := false, armed := false) -> Animation:
	var a := Animation.new()
	a.length = length
	a.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	var poses: Array = []
	for k: Array in keys:
		var ops: Array = (k[1] as Array).duplicate()
		if armed or _armed: ops.append(["grip"])
		poses.append([float(k[0]), _apply(ops)])
	for i in _tracked:
		var tr := a.add_track(Animation.TYPE_ROTATION_3D)
		a.track_set_path(tr, NodePath("Skeleton3D:" + _names[i]))
		a.track_set_interpolation_type(tr, Animation.INTERPOLATION_CUBIC)
		for k: Array in poses: a.rotation_track_insert_key(tr, k[0], (k[1] as Pose).rot[i])
	for i in _moved:
		var tr := a.add_track(Animation.TYPE_POSITION_3D)
		a.track_set_path(tr, NodePath("Skeleton3D:" + _names[i]))
		a.track_set_interpolation_type(tr, Animation.INTERPOLATION_CUBIC)
		for k: Array in poses: a.position_track_insert_key(tr, k[0], (k[1] as Pose).pos[i])
	return a

# ---------------------------------------------------------------- the soldiers
const X := Vector3(1, 0, 0)
const Y := Vector3(0, 1, 0)
const Z := Vector3(0, 0, 1)

## One foot of the march at phase `ph` (0 strike ahead .. 0.5 strike behind .. 1).
func _foot(side: String, ph: float, in_place := false) -> Array:
	var bone := "Bip01 %s Foot" % side
	var z := 0.0
	var y := 0.0
	ph = fposmod(ph, 1.0)
	if ph < 0.5:     # on the ground, from ahead to behind
		z = 0.0 if in_place else lerpf(STRIDE, -STRIDE, ph / 0.5)
		y = 0.0 if not in_place else 0.0
	else:            # in the air, swinging through with the knee high
		var s := (ph - 0.5) / 0.5
		z = 0.0 if in_place else lerpf(-STRIDE, STRIDE, s)
		y = sin(s * PI) * (0.17 if in_place else 0.13)
	var pole := Vector3(0, 0.2, 1)
	return [["ik", side, _at(bone, Vector3(0, y, z)), pole], ["keep", bone]]

func _march_pose(t: float, in_place := false) -> Array:
	var ph := t / MARCH_CYCLE
	var ops: Array = []
	# the body rides lowest as the foot strikes, highest as the legs pass
	ops.append(["root", Vector3(0, -0.035 + 0.025 * (0.5 - 0.5 * cos(ph * TAU * 2.0)), 0)])
	ops.append(["rot", "Bip01 Spine", Y, 5.0 * sin(ph * TAU)])
	ops.append(["rot", "Bip01 Spine", X, 4.0])
	if not in_place: ops.append(["rot", "Bip01 L UpperArm", X, -20.0 * cos(ph * TAU)])
	ops.append_array(_foot("R", ph, in_place))
	ops.append_array(_foot("L", ph + 0.5, in_place))
	if in_place: ops[0] = ["root", Vector3(0, -0.01 + 0.012 * sin(ph * TAU * 2.0), 0)]
	return ops

## The salute: the left fist comes to the heart, the head held high.
func _salute_ops(k: float) -> Array:
	var hand := _at("Bip01 L Hand")
	var heart := Vector3(0.06, 0.9, 0.36)
	return [["ik", "LA", hand.lerp(heart, k), Vector3(1, -0.6, -0.2)],
		["rot", "Bip01 L Hand", Y, -60.0 * k], ["rot", "Bip01 Head", X, -4.0 * k],
		["rot", "Bip01 Spine", X, -3.0 * k]]

## On one knee (the right), the left foot planted ahead, the head bowed by `bow` degrees.
func _kneel_ops(k: float, bow: float) -> Array:
	var drop := 0.24 * k
	var r_ankle := _at("Bip01 R Foot").lerp(Vector3(-0.2, 0.07, -0.22), k)
	var l_ankle := _at("Bip01 L Foot").lerp(Vector3(0.21, 0.0, 0.36), k)
	var ops: Array = [["root", Vector3(0, -drop, 0.03 * k)],
		["ik", "R", r_ankle, Vector3(0, -0.3, 1)], ["ik", "L", l_ankle, Vector3(0, 0.6, 1)],
		["keep", "Bip01 L Foot"], ["keep", "Bip01 R Foot"], ["rot", "Bip01 R Foot", X, 55.0 * k],
		["rot", "Bip01 Spine", X, 10.0 * k + bow * 0.45], ["rot", "Bip01 Neck", X, bow * 0.25],
		["rot", "Bip01 Head", X, bow * 0.3]]
	return ops

func soldier_library() -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	_armed = _idx.has("Bip01 Prop1")
	var steps := 8
	var march: Array = []
	var mark: Array = []
	for i in steps + 1:
		var t := MARCH_CYCLE * i / steps
		march.append([t, _march_pose(t)])
		mark.append([t, _march_pose(t, true)])
	lib.add_animation("march", clip(MARCH_CYCLE, march, true))
	lib.add_animation("mark_time", clip(MARCH_CYCLE, mark, true))
	lib.add_animation("stand", clip(2.0, [[0.0, []], [2.0, []]], true))
	lib.add_animation("guard_idle", clip(6.0, [[0.0, []], [1.5, [["rot", "Bip01 Spine", X, -1.2], ["rot", "Bip01 Head", Y, 4.0]]],
		[3.0, [["rot", "Bip01 Spine", X, 0.4]]], [4.5, [["rot", "Bip01 Spine", X, -1.0], ["rot", "Bip01 Head", Y, -3.0]]], [6.0, []]], true))
	lib.add_animation("salute", clip(3.1, [[0.0, []], [0.12, _salute_ops(0.35)], [0.32, _salute_ops(1.05)], [0.45, _salute_ops(1.0)],
		[2.5, _salute_ops(1.0)], [2.8, _salute_ops(0.3)], [3.1, []]]))
	lib.add_animation("kneel", clip(1.4, [[0.0, []], [0.3, _kneel_ops(0.2, 0.0)], [0.75, _kneel_ops(0.75, 5.0)],
		[1.05, _kneel_ops(1.02, 11.0)], [1.4, _kneel_ops(1.0, 12.0)]]))
	lib.add_animation("kneel_idle", clip(4.0, [[0.0, _kneel_ops(1.0, 12.0)], [2.0, _kneel_ops(1.0, 15.0)], [4.0, _kneel_ops(1.0, 12.0)]], true))
	lib.add_animation("rise", clip(1.5, [[0.0, _kneel_ops(1.0, 12.0)], [0.35, _kneel_ops(0.97, 6.0)], [0.8, _kneel_ops(0.6, 2.0)],
		[1.2, _kneel_ops(0.1, 0.0)], [1.5, []]]))
	_armed = false
	return lib

# ---------------------------------------------------------------- the king
## The king sits with his hips `sit_drop` below standing height and his feet `feet_y` above (or
## below) his standing soles, his hands on the arms of the throne.
var sit_drop := 0.2
var feet_y := 0.0

func _sit_ops(extra: Array = []) -> Array:
	var hip := _rest_origin("Bip01")
	var ops: Array = [["root", Vector3(0, -sit_drop, -0.05)],
		["rot", "Bip01 L Thigh", X, -86.0], ["rot", "Bip01 R Thigh", X, -86.0]]
	var knee_z := hip.z - 0.05 + 0.3
	ops.append(["ik", "L", Vector3(0.23, feet_y, knee_z + 0.03), Vector3(0, 0.4, 1)])
	ops.append(["ik", "R", Vector3(-0.23, feet_y, knee_z + 0.03), Vector3(0, 0.4, 1)])
	ops.append(["keep", "Bip01 L Foot"])
	ops.append(["keep", "Bip01 R Foot"])
	ops.append(["rot", "Bip01 Spine", X, -6.0])
	var hy := hip.y - sit_drop + 0.2
	ops.append(["ik", "LA", Vector3(0.5, hy, hip.z + 0.16), Vector3(1, -0.4, -0.4)])
	ops.append(["ik", "RA", Vector3(-0.5, hy, hip.z + 0.16), Vector3(-1, -0.4, -0.4)])
	ops.append(["rot", "Bip01 L Hand", Z, 30.0])
	ops.append(["rot", "Bip01 R Hand", Z, -30.0])
	ops.append_array(extra)
	return ops

func _raise_ops(k: float) -> Array:
	var hip := _rest_origin("Bip01")
	var hy := hip.y - sit_drop + 0.2
	var rest := Vector3(-0.5, hy, hip.z + 0.16)
	var up := Vector3(-0.42, hy + 0.62, hip.z + 0.34)
	return [["ik", "RA", rest.lerp(up, k), Vector3(-1, -0.6, -0.2)], ["rot", "Bip01 R Hand", Z, -30.0 - 40.0 * k],
		["rot", "Bip01 Head", X, -5.0 * k], ["rot", "Bip01 Spine", X, 3.0 * k]]

func king_library() -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	lib.add_animation("sit_idle", clip(6.0, [[0.0, _sit_ops()], [2.0, _sit_ops([["rot", "Bip01 Head", Y, 6.0], ["rot", "Bip01 Spine", X, 1.0]])],
		[4.0, _sit_ops([["rot", "Bip01 Head", Y, -5.0], ["rot", "Bip01 Spine", X, -0.6]])], [6.0, _sit_ops()]], true))
	lib.add_animation("sit_nod", clip(1.8, [[0.0, _sit_ops()], [0.5, _sit_ops([["rot", "Bip01 Head", X, 16.0], ["rot", "Bip01 Neck", X, 6.0]])],
		[1.0, _sit_ops([["rot", "Bip01 Head", X, 15.0], ["rot", "Bip01 Neck", X, 5.0]])], [1.8, _sit_ops()]]))
	lib.add_animation("sit_raise", clip(3.0, [[0.0, _sit_ops()], [0.6, _sit_ops(_raise_ops(1.0))], [2.2, _sit_ops(_raise_ops(1.0))],
		[3.0, _sit_ops()]]))
	var greet := func(k: float, sway: float) -> Array:
		var hip := _rest_origin("Bip01")
		var hy := hip.y - sit_drop + 0.2
		return [["ik", "RA", Vector3(-0.5, hy, hip.z + 0.16).lerp(Vector3(-0.3 + sway, hy + 0.3, hip.z + 0.55), k), Vector3(-1, -0.5, 0)],
			["rot", "Bip01 R Hand", Z, -30.0 - 50.0 * k], ["rot", "Bip01 Spine", X, 4.0 * k]]
	lib.add_animation("sit_greet", clip(2.6, [[0.0, _sit_ops()], [0.6, _sit_ops(greet.call(1.0, 0.0))], [1.2, _sit_ops(greet.call(1.0, -0.12))],
		[1.8, _sit_ops(greet.call(1.0, 0.0))], [2.6, _sit_ops()]]))
	return lib
