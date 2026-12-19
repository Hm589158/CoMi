extends RefCounted
## The ceremony director: companies of the royal guard come in through the great doors, march up
## the carpet in a formation, halt before the throne, salute, kneel and bow, rise at the king's
## sign, face about and march out; the doors close and the next company forms up. Forever, with a
## new formation, size and pace each time. No combat, no goals: a court ceremony.
##
## Every soldier is an instance of models/soldier.glb (rigged, with its clips). They all play the
## same clip from the same instant, so steps, salutes and genuflections stay in unison; their
## paths are computed so every man of the company arrives on his mark at the same moment.
## The director tells the others what happens through `cue` (sound, camera, captions).

signal cue(name: String, data: Dictionary)

const MARCH_SPEED := 1.4         # metres per second at speed_scale 1 (stride of the march clip)
const MARCH_CYCLE := 1.2         # seconds per march cycle (two steps)
const STEP_AT := [0.3, 0.9]      # foot strikes in the cycle
const LOOPS := ["march", "mark_time", "stand", "guard_idle", "kneel_idle", "sit_idle"]
const FORMATIONS := ["column", "deploy", "wedge", "honour", "column4"]
const COMPANY_NAMES := ["THE FIRST COMPANY", "THE KING'S HALBERDIERS", "THE GUARD OF THE CROWN",
	"THE SECOND COMPANY", "THE PALACE GUARD", "THE ROYAL LIFEGUARD", "THE COMPANY OF THE GOLDEN LION"]

class Soldier:
	var node: Node3D
	var ap: AnimationPlayer
	var entry := Vector2.ZERO     # x, distance behind the front rank (in the vestibule)
	var final := Vector2.ZERO     # x, distance behind the front rank (at the halt)
	var from := Vector3.ZERO
	var to := Vector3.ZERO
	var yaw := PI

var hall: Node3D
var layout: Dictionary
var quality := 2
var company_size := 12
var soldier_scene: PackedScene
var king_scene: PackedScene
var lod_distance := 16.0

var soldiers: Array[Soldier] = []
var guards: Array[Soldier] = []
var king: Node3D
var king_ap: AnimationPlayer
var _king_skel: Skeleton3D
var _king_head_bone := -1

var phase := "rest"
var phase_t := 0.0
var cycle := 0
var formation := "column"
var company_name := ""
var pace := 1.0
var doors := 0.0                 # 0 shut .. 1 open
var _door_target := 0.0
var _door_speed := 0.3
var _travel := 0.0               # 0..1 along the current path
var _travel_time := 1.0
var _last_step := -1.0
var _halt_z := 0.0
var _enter_z := 0.0
var _seat := Vector3.ZERO
var _scheduled: Array = []       # [time in phase, callable]
var rng := RandomNumberGenerator.new()

func setup(h: Node3D, lay: Dictionary, soldier: PackedScene, king_ps: PackedScene) -> void:
	hall = h
	layout = lay
	soldier_scene = soldier
	king_scene = king_ps
	rng.seed = 1215
	var c: Dictionary = layout.ceremony
	_halt_z = float(c.halt_z)
	_enter_z = float(c.enter_z)
	var seat: Array = layout.throne.seat
	_seat = Vector3(float(seat[0]), float(seat[1]), float(seat[2]))
	lod_distance = [9.0, 15.0, 24.0][quality]
	_make_king()
	for g: Array in c.guards:
		var s := _make_soldier("Guard")
		s.node.position = Vector3(float(g[0]), float(g[1]), float(g[2]))
		s.node.rotation.y = 0.0
		_play(s, "guard_idle", 0.0, rng.randf() * 8.0)
		guards.append(s)
	for i in company_size:
		var s := _make_soldier("Guardsman%02d" % i)
		s.node.visible = false
		soldiers.append(s)
	_begin_cycle()

# ---------------------------------------------------------------- the cast
func _make_soldier(n: String) -> Soldier:
	var s := Soldier.new()
	s.node = soldier_scene.instantiate() as Node3D
	s.node.name = n
	hall.add_child(s.node)
	s.ap = s.node.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_set_loops(s.ap)
	_lods(s.node)
	return s

func _make_king() -> void:
	king = king_scene.instantiate() as Node3D
	king.name = "King"
	hall.add_child(king)
	# the rig's root stands on the footstool (see the asset tool: KING_ROOT)
	king.position = _seat + Vector3(0, 0.53, 0)
	king_ap = king.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_set_loops(king_ap)
	_lods(king, 2.0)
	king_ap.play("sit_idle")
	king_ap.animation_finished.connect(_king_idle)
	var sks := king.find_children("*", "Skeleton3D", true, false)
	_king_skel = sks[0] if not sks.is_empty() else null
	_king_head_bone = _king_skel.find_bone("Head") if _king_skel else -1

func _king_idle(_n: StringName) -> void:
	king_ap.play("sit_idle", 0.6)

## The king's head in world space (the camera looks at it, or through his eyes).
func king_head() -> Vector3:
	if _king_head_bone < 0: return _seat + Vector3(0, 1.8, 0.1)
	return (_king_skel.global_transform * _king_skel.get_bone_global_pose(_king_head_bone)).origin + Vector3(0, 0.08, 0)

func _set_loops(ap: AnimationPlayer) -> void:
	if ap == null: return
	for n in LOOPS:
		if ap.has_animation(n):
			ap.get_animation(n).loop_mode = Animation.LOOP_LINEAR

## Distance LOD: the detailed body near the camera, the light one further away.
func _lods(n: Node3D, scale := 1.0) -> void:
	var d := lod_distance * scale
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		if mi.name.ends_with("LOD0"):
			mi.visibility_range_end = d
			mi.visibility_range_end_margin = 1.0
		elif mi.name.ends_with("LOD1"):
			mi.visibility_range_begin = d
			mi.visibility_range_begin_margin = 1.0
			if quality < 2: mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if quality == 0: mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _play(s: Soldier, clip: String, blend := 0.25, at := 0.0, speed := 1.0) -> void:
	if s.ap == null or not s.ap.has_animation(clip): return
	s.ap.speed_scale = 1.0
	s.ap.play(clip, blend, speed)
	if at > 0.0: s.ap.seek(at, true)

func _all(clip: String, blend := 0.25, speed := 1.0) -> void:
	for s in soldiers:
		if s.node.visible: _play(s, clip, blend, 0.0, speed)

func king_do(clip: String) -> void:
	if king_ap and king_ap.has_animation(clip):
		king_ap.play(clip, 0.5)

# ---------------------------------------------------------------- formations
## Slots of a formation: [Vector2(x, behind)] for `n` men, in ranks from the front.
static func slots(kind: String, n: int) -> Dictionary:
	var entry: Array[Vector2] = []
	var final: Array[Vector2] = []
	var rows: Array[int] = []
	match kind:
		"column":     # a column of twos from the doors to the throne
			for i in n:
				entry.append(Vector2(-0.75 + 1.5 * (i % 2), 1.5 * (i / 2)))
				final.append(entry[i])
		"column4":    # a column of fours, closed up at the halt
			for i in n:
				entry.append(Vector2(-2.1 + 1.4 * (i % 4), 1.5 * (i / 4)))
				final.append(Vector2(entry[i].x, 1.3 * (i / 4)))
		"deploy":     # a column of fours that deploys into wide ranks of eight
			for i in n:
				entry.append(Vector2(-2.1 + 1.4 * (i % 4), 1.5 * (i / 4)))
			var left := n
			while left > 0:
				rows.append(mini(8, left))
				left -= rows[-1]
			final = _rows(rows, 1.25, 1.7)
		"wedge":      # a column of threes that opens into an arrowhead behind its captain
			for i in n:
				entry.append(Vector2(-1.4 + 1.4 * (i % 3), 1.5 * (i / 3)))
			var left := n
			var w := 1
			while left > 0:
				rows.append(mini(w, left))
				left -= rows[-1]
				w = mini(w + 1, 7)
			final = _rows(rows, 1.2, 1.25)
		"honour":     # two columns along the carpet's edges that halt as two blocks, the carpet clear
			for i in n:
				var side := 1.0 if i % 2 == 0 else -1.0
				var k := i / 2
				entry.append(Vector2(side * (1.0 + 1.2 * (k % 2)), 1.5 * (k / 2)))
				final.append(Vector2(side * (2.6 + 1.2 * (k % 2)), 1.4 * (k / 2)))
	# who goes where: the men of the first ranks take the first row, each row from left to right,
	# so no two paths cross
	if kind in ["deploy", "wedge"]:
		var order := range(n)
		order.sort_custom(func(a: int, b: int) -> bool: return entry[a].y < entry[b].y or (entry[a].y == entry[b].y and entry[a].x < entry[b].x))
		var out: Array[Vector2] = []
		out.resize(n)
		var at := 0
		var fat := 0
		for r in rows:
			var group: Array = order.slice(at, at + r)
			group.sort_custom(func(a: int, b: int) -> bool: return entry[a].x < entry[b].x or (entry[a].x == entry[b].x and entry[a].y < entry[b].y))
			for j in r: out[group[j]] = final[fat + j]
			at += r
			fat += r
		final = out
	return {"entry": entry, "final": final}

static func _rows(rows: Array[int], gap: float, depth: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for r in rows.size():
		for j in rows[r]:
			out.append(Vector2((j - (rows[r] - 1) * 0.5) * gap, r * depth))
	return out

## Where a man is on the way in at progress u (0 vestibule .. 1 halt): straight through the
## doors, then sliding to his place in the formation while crossing the nave.
func path_at(s: Soldier, u: float) -> Vector3:
	var z := lerpf(s.from.z, s.to.z, u)
	# 0 inside the doors .. 1 a few metres before the mark (from > to: smoothstep runs down the hall)
	var k := smoothstep(26.0, s.to.z + 5.0, z)
	var x := lerpf(s.from.x, s.to.x, k)
	return Vector3(x, 0.0, z)

# ---------------------------------------------------------------- the cycle
func _begin_cycle() -> void:
	formation = FORMATIONS[cycle % FORMATIONS.size()]
	company_name = COMPANY_NAMES[cycle % COMPANY_NAMES.size()]
	pace = [1.0, 1.0, 1.08, 0.95, 1.04][cycle % 5]
	var sl := slots(formation, soldiers.size())
	for i in soldiers.size():
		var s := soldiers[i]
		s.entry = sl.entry[i]
		s.final = sl.final[i]
		s.from = Vector3(s.entry.x, 0.0, _enter_z + s.entry.y)
		s.to = Vector3(s.final.x, 0.0, _halt_z + s.final.y)
		s.node.position = s.from
		s.yaw = PI
		s.node.rotation.y = PI
		s.node.visible = true
		_play(s, "stand", 0.0, rng.randf() * 0.2)
	_set_phase("rest" if cycle > 0 else "prelude")

func _set_phase(p: String) -> void:
	phase = p
	phase_t = 0.0
	_scheduled.clear()
	match p:
		"prelude":
			pass
		"rest":
			pass
		"open":
			_door_target = 1.0
			_door_speed = 1.0 / 4.0
			cue.emit("doors_open", {})
			cue.emit("company", {"name": company_name, "formation": formation, "count": soldiers.size()})
			_at(2.2, func() -> void: _march_in())
		"enter":
			pass
		"halt":
			_all("stand", 0.2)
			cue.emit("halt", {"at": center()})
			_at(0.6, func() -> void: king_do("sit_nod"))
		"salute":
			_all("salute", 0.2)
			for g in guards.slice(2): _play(g, "salute", 0.3)
			_at(0.45, func() -> void: cue.emit("salute", {"at": center()}))
		"kneel":
			_all("kneel", 0.25)
			for g in guards.slice(2): _play(g, "guard_idle", 0.5, rng.randf() * 8.0)
			_at(0.35, func() -> void: cue.emit("kneel", {"at": center()}))
		"homage":
			_all("kneel_idle", 0.3)
			_at(0.4, func() -> void: king_do("sit_raise"))
			_at(3.6, func() -> void: king_do("sit_greet"))
		"rise":
			_all("rise", 0.25)
			cue.emit("rise", {"at": center()})
		"ready":
			_all("stand", 0.25)
		"turn":
			_all("mark_time", 0.25, pace)
			for s in soldiers:
				s.from = s.node.position
		"exit":
			for s in soldiers:
				var a := s.from
				s.from = Vector3(s.entry.x, 0.0, _enter_z + s.entry.y)
				s.to = a
			_travel = 1.0
			_travel_time = _path_time() / (pace * 1.1)
			_all("march", 0.3, pace * 1.1)
			_last_step = -1.0
		"close":
			_all("stand", 0.4)
			_door_target = 0.0
			_door_speed = 1.0 / 3.2
			cue.emit("doors_close", {})

## The screen is closing: drop what is pending (its callables hold this object).
func shutdown() -> void:
	_scheduled.clear()
	soldiers.clear()
	guards.clear()

func _at(t: float, f: Callable) -> void:
	_scheduled.append([t, f])

func _march_in() -> void:
	_travel = 0.0
	_travel_time = _path_time() / pace
	_all("march", 0.3, pace)
	_last_step = -1.0
	_set_phase("enter")

## The time to walk the longest path of the company at the march's pace.
func _path_time() -> float:
	var longest := 0.0
	for s in soldiers:
		longest = maxf(longest, s.from.distance_to(s.to) + absf(s.from.x - s.to.x) * 0.3)
	return longest / MARCH_SPEED

func process(delta: float) -> void:
	phase_t += delta
	for i in range(_scheduled.size() - 1, -1, -1):
		if phase_t >= float(_scheduled[i][0]):
			var f: Callable = _scheduled[i][1]
			_scheduled.remove_at(i)
			f.call()
	# the doors
	if not is_equal_approx(doors, _door_target):
		doors = move_toward(doors, _door_target, delta * _door_speed)
	match phase:
		"prelude":
			if phase_t > 4.0: _set_phase("open")
		"rest":
			if phase_t > 3.5: _set_phase("open")
		"enter":
			_walk(delta, 1)
			if _travel >= 1.0: _set_phase("halt")
		"halt":
			if phase_t > 1.6: _set_phase("salute")
		"salute":
			if phase_t > 3.3: _set_phase("kneel")
		"kneel":
			if phase_t > 2.25: _set_phase("homage")
		"homage":
			if phase_t > 6.2: _set_phase("rise")
		"rise":
			if phase_t > 1.85: _set_phase("ready")
		"ready":
			if phase_t > 1.0: _set_phase("turn")
		"turn":
			# an about-face in place, all together, marking time
			var k := smoothstep(0.0, 1.4, phase_t)
			for s in soldiers:
				# the men on the right turn right about, those on the left turn left about
				s.node.rotation.y = PI + PI * k * (1.0 if s.node.position.x >= 0.0 else -1.0)
				s.yaw = s.node.rotation.y
			_steps(delta)
			if phase_t > 1.55: _set_phase("exit")
		"exit":
			_walk(delta, -1)
			if _travel <= 0.0:
				_set_phase("close")
		"close":
			if doors <= 0.0 and phase_t > 3.4:
				for s in soldiers: s.node.visible = false
				cycle += 1
				_begin_cycle()

## Moves the company along its paths (dir 1 in, -1 out), easing in and out so the first and last
## steps are not a jolt; the clips speed up and slow down with the men.
func _walk(delta: float, dir: int) -> void:
	var u := _travel if dir > 0 else 1.0 - _travel
	var ramp := clampf(minf(u, 1.0 - u) * _travel_time / 0.9, 0.25, 1.0)
	_travel = clampf(_travel + dir * delta * ramp / _travel_time, 0.0, 1.0)
	for s in soldiers:
		var p := path_at(s, _travel)
		var v := p - s.node.position
		s.node.position = p
		if v.length() > 0.0005:
			var want := atan2(v.x, v.z)
			s.yaw = lerp_angle(s.yaw, want, minf(1.0, delta * 6.0))
			s.node.rotation.y = s.yaw
		s.ap.speed_scale = ramp
	_steps(delta)

func _steps(_delta: float) -> void:
	var ref := soldiers[0].ap if not soldiers.is_empty() else null
	if ref == null or not String(ref.current_animation) in ["march", "mark_time"]: return
	var t := fmod(ref.current_animation_position, MARCH_CYCLE)
	for s: float in STEP_AT:
		var crossed := (_last_step < s and s <= t) if t >= _last_step else (s > _last_step or s <= t)
		if _last_step >= 0.0 and crossed:
			cue.emit("step", {"at": center(), "count": soldiers.size()})
			if rng.randf() < 0.5: cue.emit("clink", {"at": soldiers[rng.randi() % soldiers.size()].node.global_position + Vector3(0, 1.2, 0)})
	_last_step = t

# ---------------------------------------------------------------- for the camera and the sound
## The company's centre (on the floor).
func center() -> Vector3:
	if soldiers.is_empty(): return Vector3(0, 0, _halt_z)
	var c := Vector3.ZERO
	for s in soldiers: c += s.node.position
	return c / soldiers.size()

## The front rank's z (the rank nearest the throne).
func front_z() -> float:
	var z := INF
	for s in soldiers: z = minf(z, s.node.position.z)
	return z if z < INF else _halt_z

func depth() -> float:
	var lo := INF
	var hi := -INF
	for s in soldiers:
		lo = minf(lo, s.node.position.z)
		hi = maxf(hi, s.node.position.z)
	return maxf(0.0, hi - lo)

func door_progress() -> float:
	return doors

func time_left_in_phase() -> float:
	match phase:
		"enter", "exit": return (1.0 - _travel if phase == "enter" else _travel) * _travel_time
	return 0.0
