extends RefCounted
## The ceremony director: companies of the royal guard come in through the great doors, march up
## the carpet in a formation, halt before the throne, salute, kneel and bow, rise at the king's
## sign, face about and march out; the doors close and the next company forms up. Forever, with a
## new formation, size and pace each time. No combat, no goals: a court ceremony.
##
## Every soldier is one of the game's own fighters (troops.gd: a suit of the game on its biped,
## with the ceremony's clips from drill.gd); each company wears its own suit and rifle. They all
## play the same clip from the same instant, so steps, salutes and genuflections stay in unison;
## their paths are computed so every man of the company arrives on his mark at the same moment.
## The director tells the others what happens through `cue` (sound, camera, captions).

signal cue(name: String, data: Dictionary)

const FORMATIONS := ["column", "deploy", "wedge", "honour", "column4"]
const BUILD_PER_FRAME := 3       # a new company is dressed a few men a frame, behind closed doors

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
var troops: RefCounted            # troops.gd
var march_speed := 1.2
var march_cycle := 0.9
var step_at: Array = [0.03, 0.48]
var _pending := 0                 # men of the next company still to be dressed
var _crowned: Node3D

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
var company: Array = []           # troops.COMPANIES entry: suit, weapon, livery, name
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

func setup(h: Node3D, lay: Dictionary, tr: RefCounted, crown: PackedScene = null) -> void:
	hall = h
	layout = lay
	troops = tr
	var d: Object = tr.get("drill")
	march_speed = float(d.get("MARCH_SPEED"))
	march_cycle = float(d.get("MARCH_CYCLE"))
	step_at = d.get("STEP_AT")
	rng.seed = 1215
	var c: Dictionary = layout.ceremony
	_halt_z = float(c.halt_z)
	_enter_z = float(c.enter_z)
	var seat: Array = layout.throne.seat
	_seat = Vector3(float(seat[0]), float(seat[1]), float(seat[2]))
	_make_king(crown)
	for g: Array in c.guards:
		var s := _make_soldier("Guard", str(tr.get("GUARD_SUIT")), str(tr.get("GUARD_WEAPON")), str(tr.get("GUARD_LIVERY")))
		s.node.position = Vector3(float(g[0]), float(g[1]), float(g[2]))
		s.node.rotation.y = PI       # facing the hall
		_play(s, "guard_idle", 0.0, rng.randf() * 6.0)
		guards.append(s)
	_begin_cycle()

# ---------------------------------------------------------------- the cast
func _make_soldier(n: String, suit: String, weapon: String, livery: String) -> Soldier:
	var s := Soldier.new()
	s.node = troops.call("make", suit, weapon, troops.get("soldier_lib"), livery) as Node3D
	s.node.name = n
	hall.add_child(s.node)
	s.ap = s.node.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_shadows(s.node)
	return s

## The king on his throne: his feet on the footstool (layout.throne.seat), his hips on the cushion,
## the crown on his helmet and the sceptre in his right hand.
func _make_king(crown: PackedScene) -> void:
	var th: Dictionary = layout.throne
	troops.call("make_king_clips", float(th.get("sit_drop", 0.2)), 0.0)
	king = troops.call("make", str(troops.get("KING_SUIT")), "", troops.get("king_lib"), str(troops.get("KING_LIVERY"))) as Node3D
	king.name = "King"
	hall.add_child(king)
	king.position = _seat
	king.rotation.y = PI         # a fighter made by troops faces -Z: the king faces his hall
	king_ap = king.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_shadows(king, true)
	king_ap.play("sit_idle")
	king_ap.animation_finished.connect(_king_idle)
	var sks := king.find_children("*", "Skeleton3D", true, false)
	_king_skel = sks[0] if not sks.is_empty() else null
	_king_head_bone = _king_skel.find_bone("Bip01 Head") if _king_skel else -1
	if crown and _king_skel:
		_crown_king(crown)

## The regalia are modelled in the fighter's space (+Y up, +Z ahead). Each is mounted on its bone
## so that, in the seated pose, it stands as modelled: the crown on top of the helmet, the
## sceptre upright in the right hand (it then follows the hand's gestures).
const REGALIA := {
	"Crown": ["Bip01 HeadNub", Vector3(0.0, 0.32, 0.08), Vector3(-4.0, 0.0, 0.0)],
	"Sceptre": ["Bip01 R Hand", Vector3(0.0, 0.0, 0.0), Vector3(12.0, 0.0, -8.0)],
}

func _crown_king(crown: PackedScene) -> void:
	king_ap.seek(0.0, true)
	var regalia := crown.instantiate()
	for part: String in REGALIA:
		var m := regalia.find_child(part, true, false) as Node3D
		if m == null: continue
		m.get_parent().remove_child(m)
		var spec: Array = REGALIA[part]
		var ba := BoneAttachment3D.new()
		ba.name = part + "Mount"
		_king_skel.add_child(ba)
		ba.bone_name = spec[0]
		ba.add_child(m)
		var pose := _king_skel.get_bone_global_pose(_king_skel.find_bone(spec[0]))
		var inv := pose.basis.orthonormalized().inverse()
		var tilt: Vector3 = spec[2]
		var want := Basis.from_euler(Vector3(deg_to_rad(tilt.x), deg_to_rad(tilt.y), deg_to_rad(tilt.z)))
		m.transform = Transform3D(inv * want, inv * (spec[1] as Vector3))
		if part == "Crown": _crowned = m
	regalia.free()
	var pal: Object = hall.get("palace")
	for part: String in REGALIA:
		var mount := _king_skel.get_node_or_null(part + "Mount")
		if mount == null: continue
		if pal: pal.call("tune_materials", mount)
		_shadows(mount, true)

func _king_idle(_n: StringName) -> void:
	king_ap.play("sit_idle", 0.6)

## The king's head in world space (the camera looks at it, or through his eyes).
## The middle of the king's helmet, in world space (the camera looks at it, or out of his visor).
func king_head() -> Vector3:
	if _king_head_bone < 0: return _seat + Vector3(0, 1.4, 0.1)
	var p := (_king_skel.global_transform * _king_skel.get_bone_global_pose(_king_head_bone)).origin
	return p + Vector3(0, 0.3, 0)

## Shadows: every fighter casts one at high quality, only the king at medium, none at low.
## The game's suits have one level of detail; far away the rifles are dropped.
func _shadows(n: Node3D, important := false) -> void:
	for g: GeometryInstance3D in troops.call("meshes", n):
		if quality == 0 or (quality == 1 and not important):
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if g.get_parent() and String(g.get_parent().name).begins_with("weapon"):
			g.visibility_range_end = [18.0, 28.0, 40.0][quality]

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
## A new company: the last one's men leave the stage, the new one is dressed in its livery a few
## men a frame (_dress), then takes its places in the vestibule.
func _begin_cycle() -> void:
	formation = FORMATIONS[cycle % FORMATIONS.size()]
	var companies: Array = troops.get("COMPANIES")
	company = companies[cycle % companies.size()]
	company_name = str(company[3])
	pace = [1.0, 1.0, 1.08, 0.95, 1.04][cycle % 5]
	for s in soldiers: s.node.queue_free()
	soldiers.clear()
	_pending = company_size
	_set_phase("rest" if cycle > 0 else "prelude")

func _dress() -> void:
	for k in BUILD_PER_FRAME:
		if _pending <= 0: break
		soldiers.append(_make_soldier("Guardsman%02d" % soldiers.size(), str(company[0]), str(company[1]), str(company[2])))
		soldiers[-1].node.visible = false
		_pending -= 1
	if _pending == 0: _form_up()

func _form_up() -> void:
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
	return longest / march_speed

func process(delta: float) -> void:
	phase_t += delta
	if _pending > 0: _dress()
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
			if phase_t > 4.0 and _pending == 0: _set_phase("open")
		"rest":
			if phase_t > 3.5 and _pending == 0: _set_phase("open")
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
	var t := fmod(ref.current_animation_position, march_cycle)
	for s: float in step_at:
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
