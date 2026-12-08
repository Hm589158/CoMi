extends Node
## LAN (N1): the "Controller" of a fighter another machine drives (the Actor is a net_puppet).
## On the host: another player's fighter, placed and aimed by his input (Net._net_input), shooting with
## the host's real weapon (the host deals the damage). On a player's machine: every fighter but his
## own, placed from the host's snapshots, shooting for the look only (hits come from the host).

const SNAP_LAG := 0.12      # extrapolate a snapshot this far at most
const TELEPORT := 4.0       # further than this from where the network says: jump there
const FOLLOW := 18.0        # 1/s, how fast a puppet closes the gap
const PULSE_AGE := 0.5      # a shot still owed after this long is dropped

var a: Actor
var host_side := false
var _pos := Vector3.ZERO
var _vel := Vector3.ZERO
var _age := 0.0
var _has := false
var _level := false          # the trigger as the other side holds it
var _owed := 0               # semi-automatic shots seen on the other side, not yet fired here
var _owed_t := 0.0
var _shots := -1             # the other side's shot counter
var _zoom := false

func _ready() -> void:
	a = get_parent()
	a.net_puppet = true
	a.weapon_fired.connect(_on_fired)

func _on_fired() -> void:
	_owed = maxi(0, _owed - 1)

## A new life: forget the last life's motion and shots.
func reset(pos: Vector3) -> void:
	_pos = pos; _vel = Vector3.ZERO; _age = 0.0; _has = true
	_owed = 0; _level = false
	a.net_vel = Vector3.ZERO
	a.trigger = false

## Host: the other player's input (NetSync.on_input).
## [life, pos, vel, yaw, pitch, aim_from, aim_to, flags (1 trigger, 2 zoomed, 4 reloading), slot, ammo, shots, reserve,
##  hover, unit]
func on_input(d: Array) -> void:
	if int(d[0]) != a.net_life or not a.alive: return
	_pos = d[1]; _vel = d[2]; _age = 0.0; _has = true
	a.aim_yaw = d[3]; a.aim_pitch = d[4]
	a.aim_from = d[5]; a.aim_to = d[6]
	var f := int(d[7])
	_level = f & 1 != 0
	_zoom = f & 2 != 0
	_take_slot(int(d[8]))
	if a.weapon.mag > 0 and not a.weapon.reloading: a.weapon.ammo = clampi(int(d[9]), 0, a.weapon.mag)
	if f & 4 != 0 and not a.weapon.reloading: a.weapon.start_reload()
	_count_shots(int(d[10]))
	# N2: the reserve (Zombies sells ammo for a gun that is not full)
	if d.size() > 11 and a.weapon.reserve_max >= 0: a.weapon.reserve = clampi(int(d[11]), 0, a.weapon.reserve_max)
	if d.size() > 13 and a.hero: a.hero.net_state(int(d[12]), d[13])   # N4: hover, the unit he steers

## Player's machine: the host's snapshot of this fighter.
## [pos, vel, yaw, pitch, aim_to, flags (2 trigger, 4 reloading, 8 zoomed), slot, ammo, shots, hp, shield, kills, deaths,
##  hover, unit]
func on_snap(d: Array) -> void:
	_pos = d[0]; _vel = d[1]; _age = 0.0; _has = true
	a.aim_yaw = d[2]; a.aim_pitch = d[3]
	a.aim_to = d[4]
	var f := int(d[5])
	_level = f & 2 != 0
	_zoom = f & 8 != 0
	_take_slot(int(d[6]))
	if a.weapon.mag > 0 and not a.weapon.reloading: a.weapon.ammo = maxi(1, int(d[7]))   # the look never runs dry
	if f & 4 != 0 and not a.weapon.reloading: a.weapon.start_reload()
	_count_shots(int(d[8]))
	if d.size() > 14 and a.hero: a.hero.net_state(int(d[13]), d[14])   # N4: hover, the unit he steers

func _take_slot(i: int) -> void:
	if i != a.slot and i >= 0 and i < a.weapons.size() and a.alive:
		a.weapon.cancel()
		a._select(i)
		a._switch_t = Actor.SWITCH_TIME * 0.5

func _count_shots(n: int) -> void:
	if _shots >= 0 and n > _shots and not a.weapon.is_auto():
		_owed = mini(_owed + n - _shots, 2)
		_owed_t = 0.0
	_shots = n

func _physics_process(delta: float) -> void:
	if not a.alive:
		a.trigger = false
		a.net_vel = Vector3.ZERO
		return
	if not _has: return
	_age += delta
	var want := _pos + _vel * minf(_age, SNAP_LAG)
	if a.global_position.distance_to(want) > TELEPORT:
		a.global_position = want
		a.reset_physics_interpolation()
	else:
		a.global_position = a.global_position.lerp(want, 1.0 - exp(-FOLLOW * delta))
	a.net_vel = _vel if _age < 0.3 else Vector3.ZERO
	if not host_side:   # the look only: the shot goes where the host says the fighter aims
		a.aim_from = a.eye()
	a.zoomed = _zoom
	_owed_t += delta
	if _owed_t > PULSE_AGE: _owed = 0
	var w: Weapon = a.weapon
	if w.is_auto() or w.gather_time > 0.0:
		a.trigger = _level
	elif _owed > 0:   # a tap fires on a press: make one each time the gun can shoot
		a.trigger = not w._trigger_prev
		a.zoomed = true if w.type == Weapon.SNIPER else a.zoomed
	else:
		a.trigger = false
