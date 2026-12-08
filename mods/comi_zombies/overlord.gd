extends "res://mods/comi_zombies/zombie.gd"
## Z9 Zombies: THE OVERLORD, the final boss of round 20 (an owner request). The Engi hero turned
## into a crimson demon (OverlordRig): Z10 two and a half times a fighter's height (it hunches lower
## under a low ceiling: Map011's rooms are 5-8 m high), it flies over the floor of
## wherever its prey is (the navmesh path below it, lower under a low ceiling), keeps its distance
## and strafes, and fights in three phases, each one harder; at each change it stops, goes immune
## and charges up (the Engi's Transform clip), then a shockwave rolls out of it.
##   phase 1  THE HUNTER      aimed energy bolts; a dive that slams the ground where the prey stood
##   phase 2  THE STORM       fans of bolts, meteors falling on everyone's spot, it calls the dead
##   phase 3  THE APOCALYPSE  enraged (faster, more often): a sweeping laser, shockwave rings to
##                            jump over, meteor storms, double dives, bigger summons
## Killing it is not the end of the run: the round ends and the run goes on. Everyone in the squad
## who is a person (not a bot) is the OVERLORD's slayer from then on (ZombieMode.crown_champions).
## It is not one of the pooled zombies: ZombieMode makes one at setup and keeps it parked.
## N2 LAN: the host flies it and deals every hit; each attack goes to the players' machines as an
## "ov" event, which play the same attack as a show only (net_fx).
## All numbers are inventions (README_AR Z9: assumptions).

const ORIG := preload("res://mods/comi_zombies/overlord_rig.gd")
const TITLE := "THE OVERLORD"
const PHASE_NAMES := ["THE HUNTER", "THE STORM", "THE APOCALYPSE"]
const PHASE_AT := [0.66, 0.33]  # health share where phases 2 and 3 begin
const TALL := 1.95              # Role20 standing, at scale 1
const BIG := 2.5                # Z10: its scale in a hall (ZombieKinds overlord.size)
const MIN_SIZE := 1.9           # ...and the least it hunches to under a low ceiling
const HOVER := 2.0              # its feet above the floor
const HOVER_RAGE := 2.5
const RISE := 3.2               # out of its pit, immune
const SHIFT := 2.6              # a phase change: immune, charging, then the shockwave
const SPEED := [4.2, 4.8, 6.0]
const RANGE := [10.0, 12.0, 8.0]   # how far it likes to stay from its prey
const COOL := [2.4, 1.9, 1.15]  # seconds between attacks
const BOLT_SPEED := [22.0, 24.0, 28.0]
const BOLT_DMG := 0.45          # x its claw damage (the round's)
const BOLT_R := 0.8             # a bolt hits a fighter this close to his chest
const SLAM_R := 5.2
const SLAM_DMG := 1.6
const METEOR_R := 2.8
const METEOR_DMG := 1.4
const METEOR_WAIT := 1.35       # the mark glows this long before the rock lands
const LASER_DMG := 0.3          # each LASER_TICK
const LASER_TICK := 0.15
const LASER_LEN := 45.0
const LASER_W := 0.9
const LASER_CHARGE := 1.1
const LASER_TIME := 2.6
const LASER_ARC := 100.0        # degrees swept
const RING_SPEED := 11.0
const RING_MAX := 24.0
const RING_BAND := 0.75
const RING_DMG := 0.9
const RING_JUMP := 0.55         # a fighter this high off the floor jumps the ring
const SUMMON := [0, 3, 5]
const SUMMON_COOL := 14.0

var phase := 1
var _shift := 0.0
var _act := ""
var _act_t := 0.0
var _act_n := 0
var _last_act := ""
var _next := 3.0
var _summon_cd := 0.0
var _strafe := 1.0
var _strafe_t := 0.0
var _floor_y := 0.0
var _ceil_y := 1e9
var _probe := 0
var _bob := 0.0
var _dive_to := Vector3.ZERO
var _dive_from := Vector3.ZERO
var _dives := 0
var _laser := {}                # {o, yaw0, yaw1, pitch, t, tick, node}
var _shots: Array = []          # {node, pos, vel, t, dmg}
var _marks: Array = []          # meteors: {pos, t, ring, rock, dmg}
var _rings: Array = []          # novas: {c, r, wait, node, hit, dmg}
var _orb: MeshInstance3D        # the glow in its chest while it charges
var _booms := 0                 # Z10: the blasts of its fall so far
var slain_by := ""              # (tests)

static var _bolt_mesh: SphereMesh
static var _bolt_mat: StandardMaterial3D
static var _mark_mesh: TorusMesh
static var _mark_mat: StandardMaterial3D
static var _ring_mesh: TorusMesh
static var _ring_mat: StandardMaterial3D
static var _beam_mesh: CylinderMesh
static var _beam_mat: StandardMaterial3D
static var _rock_mat: StandardMaterial3D
static var _rock_mesh: SphereMesh
static var _core_mat: StandardMaterial3D   # Z10: the white-hot core of its laser

func _setup_equipment() -> void:
	max_shield = 0.0; shield = 0.0; shield_delay = 999.0; shield_rate = 0.0
	rig = ORIG.new()
	rig.name = "Rig"
	add_child(rig)
	rig.setup("Role20")
	_make_hitboxes()
	_skins = rig.skeleton.get_children().filter(func(c): return c is MeshInstance3D)
	for c in get_children():
		if c is CollisionShape3D and c.shape is CapsuleShape3D: _capsule = c.shape
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING   # it flies: every surface is a wall
	_init_fx()

func apply_kind(_k: String, r: int, walker_hp: float, walker_dmg: float, run_share: float) -> void:
	super.apply_kind("overlord", r, walker_hp, walker_dmg, run_share)
	max_hp = KINDS.overlord_hp(r) * (mode.boss_scale() if mode else 1.0)
	runner = false
	move_speed = SPEED[0]
	_swing_rate = 1.0
	if _capsule: _capsule.radius = 0.75

func hurry(_r: int) -> void:
	pass

func reach() -> float:
	return SLAM_R

## Out of its pit at `xf`: rises to its flying height, immune, charging, then the fight.
func spawn_at(xf: Transform3D) -> void:
	super.spawn_at(xf)
	phase = 1
	_shift = 0.0
	_end_act()
	_next = 1.5
	_summon_cd = 6.0
	_strafe = 1.0 if randf() < 0.5 else -1.0
	_strafe_t = randf_range(2.5, 4.5)
	_floor_y = xf.origin.y
	_ceil_y = 1e9
	_probe = 0
	rising = RISE
	move_speed = SPEED[0]
	slain_by = ""
	_booms = 0
	size = BIG
	rig.scale = Vector3.ONE * size
	_aura(false)
	rig.set_clip("SkillJuNeng_Protoss", 0.75, true, 0.0)
	_glow_orb(true)

## The phase it fights in for health share `f`.
static func phase_for(f: float) -> int:
	return 1 + int(f <= PHASE_AT[0]) + int(f <= PHASE_AT[1])

## Rising and changing phase it takes no damage (the HUD shows IMMUNE).
func immune() -> bool:
	return rising > 0.0 or _shift > 0.0

func take_damage(amount: float, attacker, headshot: bool, wid: String, pierce := false, explode := false) -> void:
	if alive and immune() and amount > 0.0:
		if attacker != null and is_instance_valid(attacker) and attacker != self: hit_blocked.emit(attacker, "immune")
		return
	super.take_damage(amount, attacker, headshot, wid, pierce, explode)   # (no flinch: Zombie.is_big)
	if alive and not (mode and mode.net_view): _check_phase()

func stagger(_t: float) -> void:
	pass   # Second Wind's blast does not throw it

func _die(killer, wid: String, _headshot: bool) -> void:
	_end_act()
	_shift = 0.0
	_glow_orb(false)
	for s in _shots: s.node.queue_free()
	_shots.clear()
	slain_by = killer.display_name if killer != null and is_instance_valid(killer) and "display_name" in killer else ""
	_booms = 0
	super._die(killer, wid, false)
	FX.explosion(_fx_root(), chest(), 2.4)
	Sfx.play3d(world, "Weap_explo_med", chest(), 4.0, 80.0)
	if mode: mode.shake_at(global_position, 0.7, 30.0)

# ---------------------------------------------------------------- flight
func _physics_process(delta: float) -> void:
	_update_shadow()
	_tick_fx(delta)
	rig.tick(delta)
	if not alive:
		dead_t += delta
		if dead_t < 4.0:   # it falls out of the air, bursting as it goes, and hits the floor
			velocity = Vector3(0.0, maxf(velocity.y - GRAVITY * 0.55 * delta, -MAX_FALL), 0.0)
			move_and_slide()
			_fall_fx()
		if dead_t > CORPSE_TIME + 4.0 and mode: mode.park_overlord(self)
		return
	if _chill_t > 0.0 or _burn_t > 0.0: _statuses(delta)
	if phase == 3 or _shift > 0.0: _rage_glow()
	if mode and mode.net_view:
		_probe_room()
		_fit(delta)
		if rising > 0.0: rising -= delta
		if _shift > 0.0:
			_shift -= delta
			if _shift <= 0.0: _glow_orb(false)
		_net_follow(delta)
		_voice(delta)
		return
	_hunt(delta)
	_voice(delta)
	_probe_room()
	_fit(delta)
	_bob += delta * 2.2
	_summon_cd -= delta
	if rising > 0.0:
		rising -= delta
		_fly(delta, Vector3.ZERO, clampf(1.0 - rising / RISE, 0.0, 1.0))
		if rising <= 0.0:
			_glow_orb(false)
			rig.set_clip("JumpIdle01_Protoss", 1.0, true)
			if mode: mode.roar(self)
		return
	if _shift > 0.0:
		_shift -= delta
		_fly(delta, Vector3.ZERO)
		if target and is_instance_valid(target): _face(_flat(target.global_position - global_position), delta)
		if _shift <= 0.0: _end_shift()
		return
	if target == null or not is_instance_valid(target) or not target.alive:
		_fly(delta, Vector3.ZERO)
		_hover_clip()
		return
	if _act != "":
		_run_act(delta, target)
		return
	_fly(delta, _steer(delta, target))
	_face(_flat(target.global_position - global_position), delta)
	_hover_clip()
	_next -= delta
	if _next <= 0.0: _start(_pick(target), target)

static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)

## The floor under it and the ceiling over it, five times a second.
func _probe_room() -> void:
	_probe -= 1
	if _probe > 0: return
	_probe = 12
	var space := get_world_3d().direct_space_state
	var p := global_position + Vector3.UP * 1.0
	var dn := space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 16.0, 1 | 4))
	if dn: _floor_y = dn.position.y
	var up := space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.UP * 14.0, 1))
	_ceil_y = up.position.y if up else 1e9

## Z10: as big as the room lets it be: under a low ceiling it hunches (shrinks) towards MIN_SIZE,
## back in a hall it grows to BIG again, slowly (its hitboxes ride its bones, so they follow).
func _fit(delta: float) -> void:
	var want := clampf((_ceil_y - _floor_y - 0.55) / TALL, MIN_SIZE, BIG)
	if is_equal_approx(want, size): return
	size = move_toward(size, want, delta * 0.5)
	rig.scale = Vector3.ONE * size

## How high its feet fly over the floor: lower under a low ceiling (its head stays under it).
func altitude() -> float:
	var want := HOVER_RAGE if phase == 3 else HOVER
	var room := _ceil_y - _floor_y - TALL * size - 0.3
	return clampf(minf(want, room), 0.25, want)

func _fly(_delta: float, h: Vector3, alt_k := 1.0) -> void:
	var y := _floor_y + altitude() * alt_k + sin(_bob) * 0.18 * alt_k
	velocity.x = h.x; velocity.z = h.z
	velocity.y = clampf((y - global_position.y) * 4.0, -9.0, 9.0)
	move_and_slide()

## Where it wants to go: along the navmesh path below it while it has no clear shot or is far
## behind, else it circles its prey at its range, turning the other way now and then or at a wall.
func _steer(delta: float, t) -> Vector3:
	var to: Vector3 = t.global_position - global_position
	var flat := Vector2(to.x, to.z).length()
	var spd: float = move_speed * _chill_mul
	_strafe_t -= delta
	if _strafe_t <= 0.0 or is_on_wall():
		_strafe = -_strafe
		_strafe_t = randf_range(2.5, 5.0)
	var want: float = RANGE[phase - 1]
	if flat > want + 7.0 or not _sees(t):
		return _path_dir(delta, t, flat) * spd
	var radial := _flat(to).normalized() * clampf((flat - want) * 0.35, -1.0, 1.0)
	var tangent := Vector3(-to.z, 0.0, to.x).normalized() * _strafe * 0.85
	return (radial + tangent).limit_length(1.0) * spd

func _path_dir(delta: float, t, flat: float) -> Vector3:
	_repath -= delta
	var feet := Vector3(global_position.x, _floor_y, global_position.z)
	if _repath <= 0.0 or _pi >= _path.size():
		_repath = 0.4 + randf() * 0.2
		var goal: Vector3 = mode.route_goal(self) if mode else t.global_position
		_path = NavigationServer3D.map_get_path(get_world_3d().navigation_map, feet, goal, true)
		_pi = 1 if _path.size() > 1 else 0
	while _pi < _path.size():
		var d := _path[_pi] - feet
		if Vector2(d.x, d.z).length() > 0.8 or _pi == _path.size() - 1:
			return _flat(d).normalized()
		_pi += 1
	return _flat(t.global_position - global_position).normalized() if flat > 1.0 else Vector3.ZERO

## A clear line from its chest to its prey's.
func _sees(t) -> bool:
	var q := PhysicsRayQueryParameters3D.create(chest(), t.global_position + Vector3.UP * 1.0, 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func chest() -> Vector3:
	return global_position + Vector3.UP * 1.25 * size

## Where its bolts leave: the tracer in its hand.
func muzzle() -> Vector3:
	var s = rig.socket
	return s.global_position if s and s.is_inside_tree() else chest()

func _hover_clip() -> void:
	rig.set_clip("JumpIdle01_Protoss", 1.0 + (0.35 if phase == 3 else 0.0))

# ---------------------------------------------------------------- phases
func _check_phase() -> void:
	var p := phase_for(hp / maxf(1.0, max_hp))
	if p <= phase: return
	phase = p
	_begin_shift()
	if mode: mode.send("ov", [net_index, "phase", phase])

## The phase change (host and the players' machines): it stops what it does and charges up.
func _begin_shift() -> void:
	_end_act()
	_shift = SHIFT
	move_speed = SPEED[phase - 1]
	_next = 1.0
	rig.set_clip("SkillJuNeng_Protoss", 0.6, true, 0.1)
	_glow_orb(true)
	if phase == 3: _aura(true)
	if mode:
		mode.roar(self)
		mode.shake_at(global_position, 0.45, 30.0)
		mode.announce.emit("PHASE %d" % phase, PHASE_NAMES[phase - 1])
		if mode.hud_node: mode.hud_node.flash(Color(1.0, 0.2, 0.1), 0.6)

func _end_shift() -> void:
	_glow_orb(false)
	rig.set_clip("JumpIdle01_Protoss", 1.0, true)
	_nova(1, 0.0)   # the shockwave of its new power
	if phase == 3: _summon()

## Phase 3: a storm of embers round it (back to its few at a new rise).
func _aura(on: bool) -> void:
	var e = rig.get("embers")
	if e == null: return
	e.amount = 70 if on else 28
	e.scale_amount_max = 2.2 if on else 1.4
	e.initial_velocity_max = 1.4 if on else 0.6

## Phase 3: it pulses red hot.
func _rage_glow() -> void:
	var k := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)
	var c := Color(1.0 + 0.45 * k, 0.72 + 0.1 * k, 0.65, 1.0) if _shift <= 0.0 else Color(1.6, 1.0, 0.8, 1.0)
	for mi in _skins:
		if is_instance_valid(mi): mi.set_instance_shader_parameter("team_tint", c)

# ---------------------------------------------------------------- attacks
func _pick(t) -> String:
	var sees := _sees(t)
	var pool: Array
	match phase:
		1: pool = ["bolts", "bolts", "dive"]
		2: pool = ["fan", "bolts", "meteors", "meteors", "dive", "summon"]
		_: pool = ["laser", "laser", "nova", "meteors", "fan", "dive", "summon"]
	if not sees: pool = pool.filter(func(a): return a in ["meteors", "summon", "nova"])
	if _summon_cd > 0.0 or (mode and mode.alive_count() > mode.max_alive - 4): pool.erase("summon")
	if pool.size() > 1: pool.erase(_last_act)
	if pool.is_empty(): return ""
	return pool[randi() % pool.size()]

func _start(a: String, t) -> void:
	_next = COOL[phase - 1] * randf_range(0.8, 1.2)
	if a == "": _next = 0.6; return
	_act = a
	_last_act = a
	_act_t = 0.0
	_act_n = 0
	match a:
		"dive":
			_dives = 0
			rig.set_clip("JumpStar01_Protoss", 0.6, true, 0.1)
			_glow_orb(true)
			if mode:
				mode.roar(self)
				mode.send("ov", [net_index, "charge"])
		"meteors", "summon":
			rig.set_clip("Skill_Protoss", 1.0, true, 0.1)
			if mode: mode.roar(self)
		"laser":
			rig.set_clip("PreFire01_Protoss", 0.9, true, 0.1)
			_glow_orb(true)
			var to: Vector3 = t.global_position + Vector3.UP * 1.0 - chest()
			var yaw := atan2(-to.x, -to.z)
			var side := 1.0 if randf() < 0.5 else -1.0
			var arc := deg_to_rad(LASER_ARC) * 0.5
			var pitch := atan2(to.y, Vector2(to.x, to.z).length())
			_laser = {"yaw0": yaw - arc * side, "yaw1": yaw + arc * side, "pitch": pitch, "t": 0.0, "tick": 0.0}
			if mode: mode.send("ov", [net_index, "laser", _laser.yaw0, _laser.yaw1, pitch])
			_laser_fx_start()
		"nova":
			rig.set_clip("SkillJuNeng_Protoss", 1.1, true, 0.1)
			_glow_orb(true)

func _end_act() -> void:
	_act = ""
	_act_t = 0.0
	_laser_fx_stop()
	_laser = {}

func _run_act(delta: float, t) -> void:
	_act_t += delta
	var to_t: Vector3 = t.global_position - global_position
	match _act:
		"bolts":
			_fly(delta, _steer(delta, t) * 0.6)
			_face(_flat(to_t), delta * 2.0)
			var n := 3 + (phase - 1)
			if _act_t >= 0.2 + _act_n * 0.26 and _act_n < n:
				_act_n += 1
				var lead: Vector3 = t.velocity * (0.25 if phase == 3 else 0.0)
				_bolt_at(t.global_position + Vector3.UP * 1.0 + lead, BOLT_SPEED[phase - 1])
			if _act_n >= n and _act_t > 0.2 + n * 0.26 + 0.2: _end_act()
		"fan":
			_fly(delta, Vector3.ZERO)
			_face(_flat(to_t), delta * 2.0)
			var volleys := 2 if phase < 3 else 3
			if _act_t >= 0.3 + _act_n * 0.55 and _act_n < volleys:
				_act_n += 1
				var aim: Vector3 = (t.global_position + Vector3.UP * 1.0 - muzzle()).normalized()
				var off := 0.5 * (1 - _act_n % 2) * deg_to_rad(9.0)   # every other volley in the gaps
				for k in 7:
					var d := aim.rotated(Vector3.UP, deg_to_rad(-27.0 + 9.0 * k) + off)
					_bolt(muzzle(), d * BOLT_SPEED[phase - 1] * 0.85)
			if _act_n >= volleys and _act_t > 0.3 + volleys * 0.55: _end_act()
		"dive":
			_dive(delta, t)
		"meteors":
			_fly(delta, Vector3.ZERO)
			_face(_flat(to_t), delta)
			if _act_n == 0 and _act_t >= 0.45:
				_act_n = 1
				_meteor_rain(5 if phase == 2 else 9)
			if _act_t >= 1.2: _end_act()
		"summon":
			_fly(delta, Vector3.ZERO)
			_face(_flat(to_t), delta)
			if _act_n == 0 and _act_t >= 0.5:
				_act_n = 1
				_summon()
			if _act_t >= 1.2: _end_act()
		"laser":
			_laser_tick(delta)
		"nova":
			_fly(delta, Vector3.ZERO, 0.45)   # it drops low to hit the ground with it
			if _act_n == 0 and _act_t >= 0.9:
				_act_n = 1
				_glow_orb(false)
				_nova(3, 0.55)
			if _act_t >= 2.2: _end_act()

## Dive: wind-up up high, a swoop at the spot its prey stood on, a slam there, a moment low and
## open, then back up. Twice in a row in phase 3.
func _dive(delta: float, t) -> void:
	match _act_n:
		0:   # wind-up (0.7 s)
			_fly(delta, Vector3.ZERO, 1.2)
			_face(_flat(t.global_position - global_position), delta * 3.0)
			if _act_t >= 0.7:
				_act_n = 1; _act_t = 0.0
				_glow_orb(false)
				_dive_from = global_position
				_dive_to = t.global_position
				rig.set_clip("Run01_Protoss", 1.6, true, 0.1)
		1:   # the swoop
			var to := _dive_to - global_position
			var v := to.normalized() * 21.0
			velocity = v
			var p0 := global_position
			move_and_slide()
			_face(_flat(to), delta * 3.0)
			if to.length() < 1.2 or _act_t > 1.4 or (is_on_floor() or is_on_wall()) and _act_t > 0.15 or global_position.distance_to(p0) < 0.02 and _act_t > 0.2:
				_act_n = 2; _act_t = 0.0
				_slam(global_position)
				rig.set_clip("JumpEnd01_Protoss", 0.6, true, 0.05)
		2:   # low and open
			velocity = Vector3.ZERO
			move_and_slide()
			if _act_t >= 1.0:
				_dives += 1
				if phase == 3 and _dives < 2:   # and again
					_act_n = 0; _act_t = 0.3
					rig.set_clip("JumpStar01_Protoss", 0.6, true, 0.1)
					_glow_orb(true)
					return
				_end_act()

## A slam at `at`: everyone in SLAM_R (through no wall) is hit, harder at the centre.
func _slam(at: Vector3) -> void:
	var pos := at + Vector3.UP * 0.3
	_slam_fx(pos)
	if mode:
		mode.send("ov", [net_index, "slam", pos])
		mode.open_hole(Vector3(at.x, _floor_y, at.z), 2.0)
		for a in mode.targets():
			var d: float = (a.global_position + Vector3.UP * 0.6).distance_to(pos)
			if d < SLAM_R and _reaches(pos, a.global_position + Vector3.UP * 0.9):
				a.take_damage(hit_on(a, damage * SLAM_DMG * (1.0 - 0.45 * d / SLAM_R)), self, false, WID, false, true)

func _reaches(from: Vector3, to: Vector3) -> bool:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from + Vector3.UP * 0.4, to, 1)).is_empty()

func _bolt_at(at: Vector3, speed: float) -> void:
	_bolt(muzzle(), (at - muzzle()).normalized() * speed)

## One energy bolt from `from` flying `vel` (host: it hurts; the players' machines see it).
func _bolt(from: Vector3, vel: Vector3) -> void:
	rig.shoot()
	_spawn_shot(from, vel, damage * BOLT_DMG)
	if mode: mode.send("ov", [net_index, "bolt", from, vel])
	if (Engine.get_physics_frames() + _shots.size()) % 2 == 0:
		Sfx.play3d(world, "Weap_alien_ShotLaserGun01", from, -2.0, 45.0)

## Meteors: one on the spot of every fighter standing, the rest around them.
func _meteor_rain(n: int) -> void:
	if mode == null: return
	var up: Array = mode.targets()
	if up.is_empty(): return
	for i in n:
		var a = up[i % up.size()]
		var p: Vector3 = a.global_position
		if i >= up.size():
			var ang := randf() * TAU
			p += Vector3(sin(ang), 0.0, cos(ang)) * randf_range(2.0, 7.0)
		var fl := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.5, p + Vector3.DOWN * 4.0, 1))
		if fl: p = fl.position
		var wait := METEOR_WAIT + i * 0.12
		_meteor(p, wait, damage * METEOR_DMG)
		mode.send("ov", [net_index, "meteor", p, wait])

func _summon() -> void:
	_summon_cd = SUMMON_COOL
	if mode and not mode.net_view and SUMMON[phase - 1] > 0:
		mode.overlord_summon(self, SUMMON[phase - 1])

# ---------------------------------------------------------------- the shows (both sides) and the hits (host)
static func _init_fx() -> void:
	if _bolt_mesh: return
	_bolt_mesh = SphereMesh.new()
	_bolt_mesh.radius = 0.24; _bolt_mesh.height = 0.48; _bolt_mesh.radial_segments = 8; _bolt_mesh.rings = 4
	_bolt_mat = FX._mat(Color(1.0, 0.45, 0.12, 1.0))
	_mark_mesh = TorusMesh.new()
	_mark_mesh.inner_radius = 0.9; _mark_mesh.outer_radius = 1.0; _mark_mesh.rings = 24; _mark_mesh.ring_segments = 4
	_mark_mat = FX._mat(Color(1.0, 0.15, 0.05, 0.85))
	_ring_mesh = TorusMesh.new()
	_ring_mesh.inner_radius = 0.95; _ring_mesh.outer_radius = 1.0; _ring_mesh.rings = 48; _ring_mesh.ring_segments = 4
	_ring_mat = FX._mat(Color(1.0, 0.5, 0.15, 0.9))
	_beam_mesh = CylinderMesh.new()
	_beam_mesh.top_radius = 0.22; _beam_mesh.bottom_radius = 0.22; _beam_mesh.height = 1.0; _beam_mesh.radial_segments = 8; _beam_mesh.rings = 1
	_beam_mat = FX._mat(Color(1.0, 0.25, 0.1, 0.95))
	_core_mat = FX._mat(Color(1.0, 0.85, 0.6, 1.0))
	# the rock: a dark molten core in a fiery glow (a flat orange ball read as a blob)
	_rock_mat = StandardMaterial3D.new()
	_rock_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_rock_mat.albedo_color = Color(0.28, 0.04, 0.02)
	_rock_mesh = SphereMesh.new()
	_rock_mesh.radius = 0.24; _rock_mesh.height = 0.48; _rock_mesh.radial_segments = 6; _rock_mesh.rings = 3

func _fx_root() -> Node:
	return mode.m if mode else get_parent()

func _spawn_shot(from: Vector3, vel: Vector3, dmg: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _bolt_mesh
	mi.material_override = _bolt_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root().add_child(mi)
	# a streak along its flight (Z10: bigger, like its maker)
	var dir := vel.normalized() if vel.length() > 0.01 else Vector3.FORWARD
	mi.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT).scaled(Vector3(1.4, 1.4, 3.4)), from)
	_shots.append({"node": mi, "pos": from, "vel": vel, "t": 0.0, "dmg": dmg})

func _meteor(p: Vector3, wait: float, dmg: float) -> void:
	var ring := MeshInstance3D.new()
	ring.mesh = _mark_mesh
	ring.material_override = _mark_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root().add_child(ring)
	ring.global_position = p + Vector3.UP * 0.06
	ring.scale = Vector3.ONE * METEOR_R
	var rock := MeshInstance3D.new()   # (the glow; the dark core inside it)
	rock.mesh = _bolt_mesh
	rock.material_override = _bolt_mat
	rock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rock.scale = Vector3.ONE * 2.2
	var core := MeshInstance3D.new()
	core.mesh = _rock_mesh
	core.material_override = _rock_mat
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.scale = Vector3.ONE * 0.62
	rock.add_child(core)
	rock.visible = false
	_fx_root().add_child(rock)
	_marks.append({"pos": p, "t": wait, "ring": ring, "rock": rock, "dmg": dmg, "wait": wait})

func _nova(n: int, gap: float) -> void:
	var c := Vector3(global_position.x, _floor_y, global_position.z)
	_nova_fx(c, n, gap)
	if mode: mode.send("ov", [net_index, "nova", c, n, gap])

func _nova_fx(c: Vector3, n: int, gap: float) -> void:
	for i in n:
		var mi := MeshInstance3D.new()
		mi.mesh = _ring_mesh
		mi.material_override = _ring_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		_fx_root().add_child(mi)
		mi.global_position = c + Vector3.UP * 0.25
		_rings.append({"c": c, "r": 0.5, "wait": gap * i, "node": mi, "hit": {}, "dmg": damage * RING_DMG})
	Sfx.play3d(world, "Weap_explo_med", c + Vector3.UP, 2.0, 70.0)
	if mode: mode.shake_at(c, 0.6, 24.0)

## A ring that only shows (the dust of a slam): out to `reach`, it hurts no one.
func _show_ring(c: Vector3, reach: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _ring_mesh
	mi.material_override = _ring_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root().add_child(mi)
	mi.global_position = c + Vector3.UP * 0.2
	mi.scale = Vector3(0.6, 1.0, 0.6)
	var tw := mi.create_tween()
	tw.set_parallel()
	tw.tween_property(mi, "scale", Vector3(reach, 1.0, reach), 0.45).set_ease(Tween.EASE_OUT)
	tw.tween_property(mi, "transparency", 1.0, 0.5)
	tw.chain().tween_callback(mi.queue_free)

## Z10: out of its pit a pillar of red light, a blast and a quake (both sides: ZombieMode._overlord_risen).
func rise_fx() -> void:
	var at := Vector3(global_position.x, _floor_y, global_position.z)
	var mi := MeshInstance3D.new()
	mi.mesh = _beam_mesh
	mi.material_override = _beam_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root().add_child(mi)
	var h := clampf(_ceil_y - _floor_y, 4.0, 16.0) if _ceil_y < 1e8 else 16.0
	mi.global_position = at + Vector3.UP * h * 0.5
	mi.scale = Vector3(7.0, h, 7.0)
	var tw := mi.create_tween()
	tw.set_parallel()
	tw.tween_property(mi, "scale", Vector3(1.2, h, 1.2), RISE).set_ease(Tween.EASE_IN)
	tw.tween_property(mi, "transparency", 1.0, RISE)
	tw.chain().tween_callback(mi.queue_free)
	FX.explosion(_fx_root(), at + Vector3.UP * 0.5, 3.0)
	_show_ring(at, 9.0)
	if mode: mode.shake_at(at, 0.8, 40.0)

## Its fall: blasts burst over its body as it drops, then a great one where it lands.
func _fall_fx() -> void:
	if _booms < 6 and dead_t >= 0.25 * (_booms + 1):
		_booms += 1
		var p := global_position + Vector3(randf_range(-0.6, 0.6), randf_range(0.4, TALL * 0.9), randf_range(-0.6, 0.6)) * size
		FX.explosion(_fx_root(), p, 1.1 + 0.15 * _booms)
		FX.spark(_fx_root(), p, Vector3.UP, 1.2, Color(1.0, 0.35, 0.1, 1.0))
		if _booms % 2 == 0: Sfx.play3d(world, "Weap_explo_med", p, 0.0, 70.0)
		if mode: mode.shake_at(p, 0.3, 25.0)
	if _booms >= 6 and _booms < 7 and (is_on_floor() or global_position.y - _floor_y < 0.3 or dead_t > 2.6):
		_booms = 7
		var at := Vector3(global_position.x, _floor_y, global_position.z)
		FX.explosion(_fx_root(), at + Vector3.UP * 0.8, 5.0)
		_show_ring(at, 12.0)
		Sfx.play3d(world, "imp_stone_metal_hvy", at, 6.0, 80.0)
		Sfx.play3d(world, "Weap_explo_med", at, 4.0, 80.0)
		if mode:
			mode.shake_at(at, 1.0, 40.0)
			if mode.hud_node: mode.hud_node.flash(Color(1.0, 0.6, 0.3), 0.5)

func _slam_fx(pos: Vector3) -> void:
	FX.explosion(_fx_root(), pos, SLAM_R * 0.55)
	Sfx.play3d(world, "imp_stone_metal_hvy", pos, 4.0, 60.0)
	Sfx.play3d(world, "Weap_explo_med", pos, 0.0, 60.0)
	_show_ring(Vector3(pos.x, _floor_y, pos.z), SLAM_R * 1.3)
	if mode: mode.shake_at(pos, 0.9, 18.0)
	if mode and mode.hud_node and mode.player and mode.player.global_position.distance_to(pos) < SLAM_R * 2.5:
		mode.hud_node.flash(Color(1.0, 0.5, 0.2), 0.25)

## The glow in its chest while it charges.
func _glow_orb(on: bool) -> void:
	if on and _orb == null:
		_orb = MeshInstance3D.new()
		_orb.mesh = _bolt_mesh
		_orb.material_override = _bolt_mat
		_orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_orb)
	if _orb:
		_orb.visible = on
		_orb.position = Vector3(0.0, 1.2 * size, -0.35 * size)
		_orb.scale = Vector3.ONE * size / 1.8

func _laser_fx_start() -> void:
	if _laser.has("node") and is_instance_valid(_laser.node): return
	var mi := MeshInstance3D.new()
	mi.mesh = _beam_mesh
	mi.material_override = _beam_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	var core := MeshInstance3D.new()   # (the white-hot core inside the red)
	core.mesh = _beam_mesh
	core.material_override = _core_mat
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.scale = Vector3(0.4, 1.0, 0.4)
	mi.add_child(core)
	_fx_root().add_child(mi)
	_laser.node = mi

func _laser_fx_stop() -> void:
	if _laser.has("node") and is_instance_valid(_laser.node): _laser.node.queue_free()

## The laser: LASER_CHARGE to charge, then it sweeps LASER_ARC across its prey's spot for
## LASER_TIME; whoever the beam touches burns every LASER_TICK (host). Both sides draw it.
func _laser_tick(delta: float) -> void:
	if _laser.is_empty(): _end_act(); return
	if not (mode and mode.net_view): _fly(delta, Vector3.ZERO)
	_laser.t += delta
	var t: float = _laser.t
	if t < LASER_CHARGE:
		var k0 := clampf(t / LASER_CHARGE, 0.0, 1.0)
		_face_yaw(lerp_angle(aim_yaw, _laser.yaw0, k0))
		return
	if _orb and _orb.visible: _glow_orb(false); rig.set_clip("Fire01_Protoss", 0.4, true, 0.05)
	var k := (t - LASER_CHARGE) / LASER_TIME
	if k >= 1.0:
		if not (mode and mode.net_view): _end_act()
		else: _laser_fx_stop(); _laser = {}
		return
	var yaw := lerp_angle(_laser.yaw0, _laser.yaw1, k)
	_face_yaw(yaw)
	var dir := Vector3(-sin(yaw) * cos(_laser.pitch), sin(_laser.pitch), -cos(yaw) * cos(_laser.pitch)).normalized()
	var from := chest() + dir * 0.6 * size
	var end := from + dir * LASER_LEN
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, end, 1))
	if hit: end = hit.position
	var node: MeshInstance3D = _laser.get("node")
	if node and is_instance_valid(node):
		node.visible = true
		var len := from.distance_to(end)
		node.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT) * Basis(Vector3.RIGHT, -PI * 0.5), (from + end) * 0.5)
		var w := (1.0 + 0.25 * sin(t * 40.0)) * size / 1.8
		node.scale = Vector3(w, len, w)
		if Engine.get_physics_frames() % 6 == 0: FX.spark(_fx_root(), end, -dir, 0.9, Color(1.0, 0.4, 0.1, 1.0))
	if mode and not mode.net_view:
		_laser.tick += delta
		if _laser.tick >= LASER_TICK:
			_laser.tick = 0.0
			for a in mode.targets():
				var c: Vector3 = a.global_position + Vector3.UP * 0.9
				var q := Geometry3D.get_closest_point_to_segment(c, from, end)
				if q.distance_to(c) < LASER_W:
					a.take_damage(hit_on(a, damage * LASER_DMG), self, false, WID, false, false)
		if Engine.get_physics_frames() % 20 == 0: Sfx.play3d(world, "Weap_alien_ShotLaserGun01", from, 0.0, 50.0)

func _face_yaw(y: float) -> void:
	aim_yaw = y
	rotation.y = y

## Bolts in flight, meteor marks, shockwave rings (and their hits on the host).
func _tick_fx(delta: float) -> void:
	if _shots.is_empty() and _marks.is_empty() and _rings.is_empty(): return
	var host: bool = not (mode and mode.net_view)
	var space := get_world_3d().direct_space_state
	var ups: Array = mode.targets() if mode else []
	for i in range(_shots.size() - 1, -1, -1):
		var s: Dictionary = _shots[i]
		s.t += delta
		var np: Vector3 = s.pos + s.vel * delta
		var done: bool = s.t > 3.0
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(s.pos, np, 1))
		if hit:
			np = hit.position
			done = true
		if host:
			for a in ups:
				var c: Vector3 = a.global_position + Vector3.UP * 1.0
				if Geometry3D.get_closest_point_to_segment(c, s.pos, np).distance_to(c) < BOLT_R:
					a.take_damage(hit_on(a, s.dmg), self, false, WID, false, false)
					done = true
					break
		s.pos = np
		if is_instance_valid(s.node): s.node.global_position = np
		if done:
			FX.spark(_fx_root(), np, -s.vel.normalized(), 0.7, Color(1.0, 0.45, 0.12, 1.0))
			if is_instance_valid(s.node): s.node.queue_free()
			_shots.remove_at(i)
	for i in range(_marks.size() - 1, -1, -1):
		var mk: Dictionary = _marks[i]
		mk.t -= delta
		var k: float = 1.0 - clampf(mk.t / mk.wait, 0.0, 1.0)
		if is_instance_valid(mk.ring):
			mk.ring.scale = Vector3.ONE * METEOR_R * (1.0 + 0.08 * sin(k * 30.0))
		if is_instance_valid(mk.rock) and mk.t < 0.6:   # the rock falls in its last 0.6 s, slanting, trailing sparks
			mk.rock.visible = true
			var f: float = mk.t / 0.6
			var top: float = minf(13.0, _ceil_y - mk.pos.y - 0.5) if _ceil_y < 1e8 else 13.0
			mk.rock.global_position = mk.pos + (Vector3.UP * maxf(top, 3.0) + Vector3(2.5, 0.0, 1.5)) * f
			if Engine.get_physics_frames() % 3 == 0: FX.spark(_fx_root(), mk.rock.global_position, Vector3.UP, 0.8, Color(1.0, 0.4, 0.1, 1.0))
		if mk.t > 0.0: continue
		FX.explosion(_fx_root(), mk.pos + Vector3.UP * 0.4, METEOR_R * 0.6)
		Sfx.play3d(world, "Weap_explo_med", mk.pos + Vector3.UP, 1.0, 60.0)
		if mode: mode.shake_at(mk.pos, 0.5, 12.0)
		if host:
			for a in ups:
				var d: float = (a.global_position + Vector3.UP * 0.5).distance_to(mk.pos)
				if d < METEOR_R and _reaches(mk.pos, a.global_position + Vector3.UP * 0.9):
					a.take_damage(hit_on(a, mk.dmg * (1.0 - 0.4 * d / METEOR_R)), self, false, WID, false, true)
		if is_instance_valid(mk.ring): mk.ring.queue_free()
		if is_instance_valid(mk.rock): mk.rock.queue_free()
		_marks.remove_at(i)
	for i in range(_rings.size() - 1, -1, -1):
		var rg: Dictionary = _rings[i]
		if rg.wait > 0.0:
			rg.wait -= delta
			continue
		rg.r += RING_SPEED * delta
		if is_instance_valid(rg.node):
			rg.node.visible = true
			rg.node.scale = Vector3(rg.r, 1.0, rg.r)
			rg.node.transparency = clampf(rg.r / RING_MAX, 0.0, 1.0) * 0.8
		if host:
			for a in ups:
				if rg.hit.has(a): continue
				var off: Vector3 = a.global_position - rg.c
				var d := Vector2(off.x, off.z).length()
				if absf(d - rg.r) < RING_BAND and off.y < RING_JUMP + 0.3 and a.is_on_floor():
					rg.hit[a] = true
					a.take_damage(hit_on(a, rg.dmg), self, false, WID, false, true)
		if rg.r >= RING_MAX:
			if is_instance_valid(rg.node): rg.node.queue_free()
			_rings.remove_at(i)

func _clear_fx() -> void:
	for s in _shots: if is_instance_valid(s.node): s.node.queue_free()
	for mk in _marks:
		if is_instance_valid(mk.ring): mk.ring.queue_free()
		if is_instance_valid(mk.rock): mk.rock.queue_free()
	for rg in _rings: if is_instance_valid(rg.node): rg.node.queue_free()
	_shots.clear(); _marks.clear(); _rings.clear()
	_laser_fx_stop()

# ---------------------------------------------------------------- N2 LAN (a player's machine)
## The host's "ov" event [index, kind, ...]: the same attack, as a show.
func net_fx(d: Array) -> void:
	if not alive: return
	match str(d[1]):
		"phase":
			phase = int(d[2])
			_begin_shift()
		"bolt":
			rig.shoot()
			_spawn_shot(d[2], d[3], 0.0)
			Sfx.play3d(world, "Weap_alien_ShotLaserGun01", d[2], -2.0, 45.0)
		"slam": _slam_fx(d[2])
		"meteor": _meteor(d[2], float(d[3]), 0.0)
		"nova": _nova_fx(d[2], int(d[3]), float(d[4]))
		"charge": _glow_orb(true)
		"laser":
			_laser = {"yaw0": float(d[2]), "yaw1": float(d[3]), "pitch": float(d[4]), "t": 0.0, "tick": 0.0}
			_laser_fx_start()
			_glow_orb(true)

func _net_follow(delta: float) -> void:
	super._net_follow(delta)
	if not _laser.is_empty(): _laser_tick(delta)   # the sweep is played here from its start
