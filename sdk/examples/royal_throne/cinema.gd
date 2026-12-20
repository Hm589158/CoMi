extends RefCounted
## The camera. Three modes:
##   cinematic  a director cuts between composed shots that follow the ceremony: the hall at dawn,
##              through the king's eyes as the doors open, a low dolly before the marching
##              company, tracking through the colonnade, boots on marble, the crane over the hall,
##              the salute, the genuflection seen from the throne, the king raising his sceptre
##   king       through the king's eyes, looking where the company is (drag to look around)
##   free       orbit around the company (drag to turn, wheel or pinch to zoom)

const MODES := ["cinematic", "king", "free"]

var cam: Camera3D
var cer: RefCounted              # ceremony.gd
var mode := "cinematic"
var shot := ""
var shot_t := 0.0
var shot_dur := 6.0
var _phase := ""
var _enter_i := 0
var _exit_i := 0
var _t := 0.0
var _look := Vector3.ZERO        # smoothed look target (king / free modes)
var _yaw := 0.0                  # user offsets (king / free)
var _pitch := 0.0
var _dist := 16.0
var _drag := false

const ENTER_SHOTS := ["lead_dolly", "side_track", "boots", "crane_high", "king_close", "side_low"]
const EXIT_SHOTS := ["rear_doors", "crane_exit", "king_watch"]

func setup(camera: Camera3D, ceremony: RefCounted, m: String) -> void:
	cam = camera
	cer = ceremony
	set_mode(m)

func set_mode(m: String) -> void:
	mode = m if m in MODES else "cinematic"
	_yaw = 0.0
	_pitch = -0.12 if mode == "free" else 0.0
	_dist = 18.0
	_look = cer.center() + Vector3(0, 1.3, 0)
	shot = ""
	_phase = ""

func next_mode() -> String:
	set_mode(MODES[(MODES.find(mode) + 1) % MODES.size()])
	return mode

func input(e: InputEvent) -> void:
	if mode == "cinematic": return
	# on a touch screen the mouse events are copies of the touches: use the touches only
	if (e is InputEventMouseButton or e is InputEventMouseMotion) and e.device == InputEvent.DEVICE_ID_EMULATION: return
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT: _drag = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP: _dist = maxf(4.0, _dist * 0.9)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN: _dist = minf(40.0, _dist * 1.1)
	elif e is InputEventScreenTouch:
		_drag = (e as InputEventScreenTouch).pressed
	elif e is InputEventMagnifyGesture:
		_dist = clampf(_dist / (e as InputEventMagnifyGesture).factor, 4.0, 40.0)
	elif (e is InputEventMouseMotion and _drag) or e is InputEventScreenDrag:
		var rel: Vector2 = e.relative
		var s := 0.004 if mode == "king" else 0.006
		_yaw -= rel.x * s
		_pitch = clampf(_pitch - rel.y * s, -1.2, 0.8)

func process(delta: float) -> void:
	_t += delta
	match mode:
		"king": _king(delta)
		"free": _free(delta)
		_: _cinematic(delta)

# ---------------------------------------------------------------- the king's eyes and the orbit
func _king(delta: float) -> void:
	var head: Vector3 = cer.king_head()
	var want: Vector3 = cer.center() + Vector3(0, 1.2, 0)
	if cer.phase in ["rest", "prelude", "open", "close"]:
		want = Vector3(0, 2.6, 30.0)
	_look = _look.lerp(want, minf(1.0, delta * 1.5))
	var eye := head + Vector3(0, -0.05, 0.62)
	var dir := (_look - eye).normalized()
	var basis := Basis.looking_at(dir, Vector3.UP)
	basis = basis.rotated(Vector3.UP, clampf(_yaw, -1.4, 1.4))
	basis = basis.rotated(basis.x, clampf(_pitch, -0.7, 0.5))
	cam.global_transform = Transform3D(basis, eye)
	cam.fov = 62.0

func _free(delta: float) -> void:
	var c: Vector3 = cer.center()
	_look = _look.lerp(Vector3(c.x, 1.4, c.z), minf(1.0, delta * 2.0))
	var dir := Vector3(sin(_yaw) * cos(_pitch), -sin(_pitch), cos(_yaw) * cos(_pitch))
	var p := _look + dir * _dist
	p = Vector3(clampf(p.x, -11.0, 11.0), clampf(p.y, 0.4, 18.5), clampf(p.z, -29.0, 52.0))
	cam.look_at_from_position(p, _look, Vector3.UP)
	cam.fov = 55.0

# ---------------------------------------------------------------- the director
func _cinematic(delta: float) -> void:
	shot_t += delta
	var ph: String = cer.phase
	if ph != _phase:
		_phase = ph
		_on_phase(ph)
	elif shot_t >= shot_dur:
		_on_shot_end(ph)
	var r: Array = _frame(shot, clampf(shot_t / shot_dur, 0.0, 1.0))
	var pos: Vector3 = r[0]
	# a breath of hand-held movement
	pos += Vector3(sin(_t * 0.7) * 0.012, sin(_t * 0.9 + 1.3) * 0.01, cos(_t * 0.6) * 0.012)
	if pos.distance_squared_to(r[1]) > 0.0001:
		cam.look_at_from_position(pos, r[1], Vector3.UP)
	cam.fov = r[2]

func _cut(name: String, dur: float) -> void:
	shot = name
	shot_t = 0.0
	shot_dur = maxf(0.5, dur)

func _on_phase(ph: String) -> void:
	match ph:
		"prelude": _cut("establish", 4.2)
		"rest": _cut("throne_wide", 3.6)
		"open": _cut("king_eyes", 6.0)
		"enter": _enter_i = 0; _cut(ENTER_SHOTS[0], 7.0)
		"halt": _cut("from_throne", 2.4)
		"salute": pass                       # the throne view holds into the salute
		"kneel": _cut("kneel_side", 2.3)
		"homage": _cut("majesty_low", 3.2)
		"rise": _cut("high_front", 4.4)
		"turn": pass
		"exit": _exit_i = 0; _cut(EXIT_SHOTS[0], 6.5)
		"close": _cut("king_eyes", 3.6)

func _on_shot_end(ph: String) -> void:
	match ph:
		"enter":
			var left: float = cer.time_left_in_phase()
			if left < 7.5 and shot != "arrival":
				_cut("arrival", left + 0.2)
			else:
				_enter_i = (_enter_i + 1) % ENTER_SHOTS.size()
				_cut(ENTER_SHOTS[_enter_i], minf(6.5, maxf(3.0, left - 7.0)))
		"salute": _cut("salute_close", 3.0)
		"homage": _cut("king_close", 3.2)
		"exit":
			_exit_i = (_exit_i + 1) % EXIT_SHOTS.size()
			_cut(EXIT_SHOTS[_exit_i], 6.0)
		_: shot_dur += 2.0        # hold

## [position, look at, fov] of shot `name` at progress u (0..1).
func _frame(name: String, u: float) -> Array:
	var c: Vector3 = cer.center()
	var f: float = cer.front_z()
	var e := u * u * (3.0 - 2.0 * u)
	var head: Vector3 = cer.king_head()
	match name:
		"establish":
			return [Vector3(0, 12.5, 26.0).lerp(Vector3(0, 8.0, 10.0), e), Vector3(0, 3.0, -26.0), 50.0]
		"throne_wide":
			return [Vector3(0, 2.3, -4.0).lerp(Vector3(0, 2.5, -9.0), e), Vector3(0, 3.0, -26.0), 42.0]
		"king_eyes":
			# through the king's eyes: the whole hall down to the doors, a slow lean forward
			return [head + Vector3(0, -0.05, 0.62 + 0.1 * e), Vector3(0, 2.4, 30.0), 50.0 - 6.0 * e]
		"lead_dolly":
			# low and in front of the company, moving back with it: they tower over the lens
			return [Vector3(0.7, 0.6, f - 4.2 - 0.6 * e), Vector3(0, 1.75, f + 1.5), 46.0]
		"side_track":
			# outside the colonnade, the columns sweeping past in the foreground
			return [Vector3(6.4, 1.5, c.z - 1.5), Vector3(c.x, 1.2, c.z + 0.5), 42.0]
		"side_low":
			return [Vector3(-5.2, 0.45, c.z - 3.0), Vector3(c.x, 1.6, c.z + 1.0), 44.0]
		"boots":
			return [Vector3(1.6, 0.22, f - 2.6), Vector3(0.2, 0.35, f + 1.2), 36.0]
		"crane_high":
			var z := c.z + 10.0
			return [Vector3(0, 15.5 - 3.0 * e, z), Vector3(0, 0.0, c.z - 4.0), 52.0]
		"king_close":
			return [head + Vector3(1.0, -0.05, 2.4), head + Vector3(0, -0.2, 0), 32.0]
		"arrival":
			return [Vector3(-1.6, 4.9, -23.8), Vector3(0, 0.9, f + 2.5), 44.0]
		"from_throne":
			# the king's view of his men: close to his eye line, a little to the side
			return [Vector3(0.55, 3.3, -23.4).lerp(Vector3(0.45, 3.1, -22.6), e), Vector3(0, 1.3, f + 1.6), 46.0]
		"salute_close":
			var x := -0.75 if cer.formation in ["column", "deploy", "wedge"] else -2.6
			if cer.formation == "column4": x = -0.7
			if cer.formation == "wedge": x = 0.0
			return [Vector3(x + 1.0, 1.72, f - 2.3), Vector3(x, 1.45, f + 0.2), 36.0]
		"kneel_side":
			return [Vector3(-6.0, 1.1, f + 0.8), Vector3(0, 0.75, c.z), 40.0]
		"majesty_low":
			# from behind the kneeling company, low, up at the throne
			return [Vector3(0.0, 0.95, c.z + 2.5 + cer.depth() * 0.5), head + Vector3(0, -0.5, 0), 30.0 - 3.0 * e]
		"high_front":
			return [Vector3(0, 6.8, -21.0).lerp(Vector3(0, 6.2, -20.0), e), Vector3(0, 0.4, c.z + 2.0), 48.0]
		"rear_doors":
			return [Vector3(0.8, 2.0, 23.5), Vector3(c.x, 1.4, c.z), 40.0]
		"crane_exit":
			return [Vector3(6.6, 1.5 + 7.0 * e, c.z - 4.0), Vector3(0, 1.0, c.z + 2.0), 46.0]
		"king_watch":
			return [head + Vector3(0, -0.05, 0.64), Vector3(c.x, 1.4, c.z + 2.0), 46.0]
	return [Vector3(0, 3, 0), Vector3(0, 2, -26), 50.0]
