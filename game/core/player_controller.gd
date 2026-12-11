class_name PlayerController
extends Node
## Third-person shooter controls (keyboard/mouse and touch via the HUD).

const FOV := 70.0
const ZOOM_FOV := 22.0
## G16 (owner): the bolt-action scope (Black Mamba) zooms deeper. The original goes 38 -> 5 (about
## 7.6x); 14 here is 5x from the port's 70, deep enough for heads at range, still easy to track.
const SNIPER_ZOOM_FOV := 14.0
## Scoped aim slows to this fraction while the reticle is on an enemy (mobile aim friction).
const AIM_FRICTION := 0.55
## Lifting the finger off Fire drags the view on the last frames. The release shot uses the aim
## from RELEASE_SETTLE physics frames earlier when the view moved less than RELEASE_JITTER since.
const RELEASE_SETTLE := 4
const RELEASE_JITTER := 0.035   # rad, about 2 degrees
var _aim_hist: Array[Vector2] = []
var a: Actor
var cam: Camera3D
var yaw := 0.0
var pitch := 0.0
var hud   # HUD
var _arm_len := 3.9
var _cur_len := 3.9
var _fire_weapon: Weapon   # held sniper gesture; a switch/reset must not turn it into a shot
## OnReload / OnKilled clear the pressed button: a canceled gesture needs a new press.
var _fire_latched := false
var _fire_held := false     # the fire control's level on the last tick
var watch: Node3D = null   # Zombies (Z4): the teammate the camera follows while the player is out
var autopilot := false   # debug: a BotController drives the actor, this only runs the camera
const SHOULDER := Vector3(0.85, 2.05, 0.0)
## TPSSimpleCameraScript.CAMERA_PLAYERDEAD_FOV: the dead player's view widens (the original goes
## 38 -> 90; the port's live FOV is 70, see FOV).
const DEAD_FOV := 90.0
## TPSSimpleCameraScript.HittedRotate / ExplodeRotate: a hit rolls the camera by
## sin(t / 0.2 s * 2 pi) * 1 degree (3 for an explosion) for 0.2 s.
const HIT_ROLL_TIME := 0.2
const HIT_ROLL := 1.0
const EXPLODE_ROLL := 3.0
var _roll_t := -1.0
var _roll_max := HIT_ROLL

func _ready() -> void:
	a = get_parent()
	cam = Camera3D.new()
	cam.fov = FOV
	cam.far = 1500.0
	cam.near = 0.08
	# G21: the camera is placed every rendered frame (_process) from where the fighter is drawn, with
	# the look input of that frame, not on the physics tick: no tick of look latency, and the view
	# turns as smoothly as the screen refreshes (30, 60, 90 or 120 Hz).
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	a.world.add_child.call_deferred(cam)
	cam.set_deferred("current", true)
	process_priority = -10   # before the HUD, which projects markers through this camera
	yaw = a.aim_yaw
	a.damaged.connect(_on_damaged)

## Player.OnHitted: any shield or HP loss rolls the camera (flag3).
func _on_damaged(amount: float, _attacker, _headshot) -> void:
	if amount <= 0.0 or not a.alive: return
	_roll_t = 0.0
	_roll_max = EXPLODE_ROLL if a.last_hit_explode else HIT_ROLL

## The camera's roll now (degrees).
func hit_roll() -> float:
	if _roll_t < 0.0 or _roll_t > HIT_ROLL_TIME: return 0.0
	return sin(_roll_t / HIT_ROLL_TIME * TAU) * _roll_max

## The pause menu is up (a LAN match keeps running under it: Match.menu_open).
func _halted() -> bool:
	return get_tree().paused or (a != null and a.world != null and a.world.get("menu_open") == true)

func on_respawn() -> void:
	yaw = a.aim_yaw
	pitch = 0.0
	reset_fire_input()

func reset_fire_input() -> void:
	_fire_weapon = null
	_fire_latched = _fire_held
	a.zoomed = false
	a.trigger = false

func _unhandled_input(e: InputEvent) -> void:
	if _halted(): return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look(e.relative * 0.0025)
	elif e is InputEventMouseButton and e.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not Game.is_touch():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func zoom_fov() -> float:
	return SNIPER_ZOOM_FOV if a.weapon and a.weapon.type == Weapon.SNIPER and not a.weapon.is_auto() else ZOOM_FOV

func _look(rel: Vector2) -> void:
	var s: float = Game.settings.sensitivity
	if a.zoomed:
		# keep the on-screen speed of the scope the same at any zoom depth
		s *= 0.35 * zoom_fov() / ZOOM_FOV
		if hud and hud.aim_target != null and is_instance_valid(hud.aim_target) and Factions.hostile(hud.aim_target, a):
			s *= AIM_FRICTION
	yaw -= rel.x * s
	pitch = clampf(pitch - rel.y * s, deg_to_rad(-60), deg_to_rad(65))

func _process(delta: float) -> void:
	if cam == null or not cam.is_inside_tree(): return
	if autopilot:
		yaw = a.aim_yaw; pitch = a.aim_pitch
	elif hud and not _halted():
		_look(hud.take_look())
	_place_camera(delta, _unit(), true)

func _unit() -> RemoteUnit:
	return a.hero.controlled_unit() if a.hero else null

func _physics_process(_delta: float) -> void:
	if cam == null or not cam.is_inside_tree(): return
	if autopilot: return
	var mv := Vector2.ZERO
	var fire := false
	if not _halted():
		mv = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		fire = Input.is_action_pressed("fire") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		if Input.is_action_just_pressed("jump"): a.jump_request = true
		if Input.is_action_just_pressed("reload"): a.weapon.start_reload()
		if Input.is_action_just_pressed("switch_weapon"): a.switch_weapon()
		for k in 3:
			if Input.is_action_just_pressed("skill_%d" % (k + 1)): a.use_skill_button(k)
		if hud:
			if hud.joy.length() > 0.05: mv = hud.joy
			fire = fire or hud.fire_held
			if hud.take_jump(): a.jump_request = true
			if hud.take_reload(): a.weapon.start_reload()
			if hud.take_switch(): a.switch_weapon()
			for k in hud.take_skills(): a.use_skill_button(k)
	if not a.alive:
		mv = Vector2.ZERO; fire = false
		a.zoomed = false
	var basis := Basis(Vector3.UP, yaw)
	var unit := _unit()
	fire = _sniper_input(fire, unit)
	if unit:   # Mecha smith: the joystick, aim and trigger steer the unit; the hero stands still
		unit.move_input = basis * Vector3(mv.x, 0, mv.y)
		unit.yaw = yaw
		unit.trigger = fire
		a.move_input = Vector3.ZERO
		a.jump_request = false
		a.trigger = false
	else:
		a.move_input = basis * Vector3(mv.x, 0, mv.y)
		a.aim_yaw = yaw
		a.aim_pitch = pitch
		a.trigger = fire
	_aim(unit)

## Hola_GameUI_ForUser.OnDown/OnUpFireButton: hold to scope, semi-auto fires on release.
func _sniper_input(held: bool, unit: RemoteUnit) -> bool:
	_fire_held = held
	if unit or a.weapon.type != Weapon.SNIPER:
		_fire_weapon = null
		a.zoomed = false
		return held
	if not a.alive or _halted() or a.weapon.reloading or a._switch_t > 0.0:
		reset_fire_input()
		return false
	if _fire_latched:   # still the canceled hold: no scope, no shot until the button is let go
		_fire_latched = held
		a.zoomed = false
		return false
	var released := not held and _fire_weapon == a.weapon
	_aim_hist.append(Vector2(yaw, pitch))
	if _aim_hist.size() > RELEASE_SETTLE + 1: _aim_hist.pop_front()
	if released and not a.weapon.is_auto() and _aim_hist.size() > RELEASE_SETTLE:
		var settled: Vector2 = _aim_hist[0]
		if Vector2(yaw, pitch).distance_to(settled) < RELEASE_JITTER:
			yaw = settled.x; pitch = settled.y
	if not held and not released: _aim_hist.clear()
	# Keep scoped accuracy for the release shot; close the scope on the following tick.
	a.zoomed = held or (released and not a.weapon.is_auto())
	_fire_weapon = a.weapon if held else null
	if a.weapon.gather_time > 0.0: return held   # WeaponPlayer020 owns charge/release
	if not a.weapon.is_auto(): return released
	# The original continuous sniper starts firing once the camera has finished zooming.
	return held and cam.fov <= zoom_fov() + 0.1

## Place the camera at the tick pose and aim (respawn, tests); a running match places it every frame.
func _update_camera(delta: float, write_aim := true, unit: RemoteUnit = null) -> void:
	_place_camera(delta, unit, false)
	if write_aim: _aim(unit)

## The shoulder point the camera orbits; `drawn`: where the fighter is drawn this frame (interpolated
## between ticks), else its tick position.
func _pivot(unit: RemoteUnit, drawn: bool) -> Vector3:
	if unit:   # SpiderRobotFOVType / the plane: the camera follows the unit
		var off := unit.get_global_transform_interpolated().origin - unit.global_position if drawn else Vector3.ZERO
		return unit.cam_pivot(yaw) + off
	var at := a.get_global_transform_interpolated().origin if drawn else a.global_position
	if not a.alive:
		if watch != null and is_instance_valid(watch) and watch.alive:
			return (watch.get_global_transform_interpolated().origin if drawn else watch.global_position) + Vector3.UP * 1.4
		return at + Vector3.UP * 1.2
	return at + Basis(Vector3.UP, yaw) * SHOULDER

func _place_camera(delta: float, unit: RemoteUnit, drawn: bool) -> void:
	var target_fov := zoom_fov() if a.zoomed else (FOV if a.alive else DEAD_FOV)
	cam.fov = lerpf(cam.fov, target_fov, 1.0 - exp(-12.0 * delta))
	if _roll_t >= 0.0:
		_roll_t += delta
		if _roll_t > HIT_ROLL_TIME: _roll_t = -1.0
	var rot := Basis.from_euler(Vector3(pitch, yaw, 0))
	var view_rot := Basis.from_euler(Vector3(pitch, yaw, deg_to_rad(hit_roll())))
	var pivot := _pivot(unit, drawn)
	var want := 1.2 if a.zoomed else (_arm_len if a.alive else 4.5)
	# keep the camera out of walls
	var back := rot * Vector3(0, 0, 1)
	var cam_ex: Array[RID] = [a.get_rid()]
	if unit and unit.body: cam_ex.append(unit.body.get_rid())
	# 8: the Zombies stations (machines, wall racks, the box), or it sinks into the Power Forge (Z5)
	var q := PhysicsRayQueryParameters3D.create(pivot, pivot + back * (want + 0.3), 1 | 8, cam_ex)
	var hit := a.get_world_3d().direct_space_state.intersect_ray(q)
	var l := want
	if hit: l = maxf(0.3, pivot.distance_to(hit.position) - 0.3)
	_cur_len = l if l < _cur_len else lerpf(_cur_len, l, 1.0 - exp(-6.0 * delta))
	cam.global_transform = Transform3D(view_rot, pivot + back * _cur_len)   # the roll turns the view, not the aim
	if _shake > 0.0: _apply_shake(delta)
	if Edition.extended() and unit == null: _fade_self()

## Z10 Zombies: a camera shake (THE OVERLORD's slams, landings, its fall). It moves the view only:
## the aim (_aim) is built from the pivot and arm, not from the camera.
var _shake := 0.0
func shake(amount: float) -> void:
	_shake = clampf(maxf(_shake, amount), 0.0, 1.0)

func _apply_shake(delta: float) -> void:
	var k := _shake * _shake
	var t := Time.get_ticks_msec() * 0.001
	var off := Vector3(sin(t * 61.0) + sin(t * 23.0) * 0.5, cos(t * 53.0) + sin(t * 31.0) * 0.5, 0.0) * 0.09 * k
	cam.global_transform = cam.global_transform.translated_local(off).rotated_local(Vector3.FORWARD, sin(t * 47.0) * 0.025 * k)
	_shake = maxf(0.0, _shake - delta * 1.6)

## Extended builds only (`--extended`; no export makes one): pressed against a wall the camera sits right behind the fighter, whose body
## then fills the screen; it fades out instead (Classic keeps the original look).
const FADE_NEAR := 0.95
var _faded := 0.0
func _fade_self() -> void:
	var f := clampf((FADE_NEAR - _cur_len) / 0.55, 0.0, 0.75) if a.alive and not a.zoomed else 0.0
	if is_equal_approx(f, _faded) or (absf(f - _faded) < 0.03 and f > 0.0): return
	_faded = f
	if a.rig == null: return
	for g in a.rig.find_children("*", "GeometryInstance3D", true, false):
		g.transparency = f

## The shot goes through the centre of the screen, from the camera's tick pose.
func _aim(unit: RemoteUnit) -> void:
	var rot := Basis.from_euler(Vector3(pitch, yaw, 0))
	var cam_pos := _pivot(unit, false) + rot * Vector3(0, 0, 1) * _cur_len
	# aim: ray through the screen centre, starting at the player's depth so walls behind don't block
	var dir := -rot.z
	var eye: Vector3 = unit.cam_pivot(yaw) if unit else a.eye()
	var start := cam_pos + dir * maxf(0.0, (eye - cam_pos).dot(dir))
	var ex2: Array[RID] = a.shot_exclude()
	if unit and unit.body: ex2.append(unit.body.get_rid())
	var h2 := Weapon.cast(a, start, start + dir * 400.0, ex2, a.team, 0, a)   # through allies, onto enemy hitboxes
	var to: Vector3 = h2.position if h2 else start + dir * 400.0
	if hud:
		hud.aim_target = h2.collider if h2 and h2.collider is Actor and not h2.collider.cloaked else null
		hud.aim_head = hud.aim_target != null and h2.get("head", false)
		# WeaponBase.UpdateAimTargetInfo: the colour comes from the first fighter on the centre ray, so a
		# teammate in front of an enemy reads green (Aim_Team). Shots pass through teammates here, so this
		# is a separate ray that does not skip them.
		var h3 := Weapon.cast(a, start, start + dir * 400.0, ex2)
		hud.aim_team = h3.has("collider") and h3.collider is Actor and not Factions.hostile(h3.collider, a)
	if unit:
		unit.aim_from = start; unit.aim_to = to
		return
	a.aim_from = start
	a.aim_to = to
