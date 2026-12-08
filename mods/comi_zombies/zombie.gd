extends Actor
## G25 Zombies: one walking dead. An original avatar in a Blender-baked zombie skin (ZombieRig),
## hunting the player along the navmesh through the open parts of the map (ZombieMode.route_goal),
## swinging at arm's length. It keeps the Actor hit boxes, damage rules and signals, so every
## weapon, skill, prop and HUD hit marker of the game works on it unchanged. Zombies are pooled:
## a corpse lies for CORPSE_TIME, then ZombieMode reuses the node for the next spawn.
## G25 Z3: each spawn rises as one of the kinds of ZombieKinds (apply_kind): walker, sprinter,
## exploder (primes and blows up next to the player, or when killed), brute and the boss (charges,
## slams the ground).
## N2 LAN: on a player's machine (mode.net_view) a zombie thinks nothing: it goes where the host's
## snapshots put it (net_snap), playing the clip the host plays; it rises, dies and blows up on the
## host's events.

const ZRIG := preload("res://mods/comi_zombies/zombie_rig.gd")
const KINDS := preload("res://mods/comi_zombies/zombie_kinds.gd")
const WID := "zombie"
## Ground speeds the ZWalk / ZRun cycles were authored for (stride / cycle time), so the feet do not
## slide when the speed is scaled.
const WALK_REF := 2.2
const RUN_REF := 5.6
const ATTACK_RANGE := 1.45        # starts a swing when the player is this close (flat)
const HIT_RANGE := 2.2            # the claw connects if the player is still within this at HIT_AT
const HIT_AT := 0.43              # ZAttack: the arms come down at frame 13 of 27
const ATTACK_LEN := 0.9           # ZAttack length
const RISE_TIME := 1.67           # ZRise length: climbing out of the floor
const CORPSE_TIME := 3.0
const FLINCH_COOL := 1.5
const TURN := 9.0
const STUCK_CHECK := 1.5          # seconds between progress checks
const STUCK_LIMIT := 3            # checks without progress before ZombieMode moves it
const FAR := 55.0                 # this far from the player, out of his sight, for FAR_TIME: moved closer
const FAR_TIME := 12.0

var mode                          # ZombieMode
var model := "Role02"
var kind := "walker"              # ZombieKinds.KINDS key
var size := 1.0                   # model scale of its kind
var tint := Color(1, 1, 1)
var _chill_t := 0.0                # Z8 FROSTBITE: seconds left slowed, and its speed share
var _chill_mul := 1.0
var _burn_t := 0.0                 # Z8 DRAGONFIRE: seconds left burning, damage a second, by whom
var _burn_dps := 0.0
var _burn_by = null
var _burn_tick := 0.0
var _fire: CPUParticles3D          # the flames on it (made the first time it burns)
var blown := false                # exploder: its blast went off (ZombieMode.blast)
var _swing_rate := 1.0            # the claw swing plays slower for the big ones
var _prime := -1.0                # exploder: seconds since it started hissing (< 0: not primed)
var _charge := 0                  # boss: 0 walking, 1 winding up, 2 charging
var _charge_t := 0.0
var _charge_cool := 0.0
var _charge_dir := Vector3.ZERO
var _capsule: CapsuleShape3D
var _skins: Array = []            # the meshes its tint goes on
var runner := false
var move_speed := 2.4
var damage := 50.0
var attack_iv := 1.25
var rising := 0.0
var dead_t := 0.0
var push := Vector3.ZERO          # separation from the other zombies (ZombieMode)
var _swing := -1.0
var _hit_done := false
var _cool := 0.0
var _flinch := 0.0
var _flinch_cool := 0.0
var _path := PackedVector3Array()
var _pi := 0
var _repath := 0.0
var _stuck_t := 0.0
var _stuck_from := Vector3.ZERO
var _stuck_n := 0
var _clear := false               # a straight line to the player (no wall between), refreshed with the path
var target = null                 # Z4: the squad member it hunts (the nearest one standing)
var _tgt_t := 0.0
var _far_t := 0.0
var _voice_t := 0.0
var _net_pos := Vector3.ZERO      # N2: where the host has it
var _net_yaw := 0.0
var _net_has := false
var _net_starts := -1             # the host rig's clip count last applied (-1: adopt the next one)
var _net_primed := false

func _setup_equipment() -> void:
	max_shield = 0.0; shield = 0.0; shield_delay = 999.0; shield_rate = 0.0
	rig = ZRIG.new()
	rig.name = "Rig"
	add_child(rig)
	rig.setup(model)
	rig.enable_lod()
	_make_hitboxes()
	_skins = rig.find_children("*", "GeometryInstance3D", true, false)
	for c in get_children():
		if c is CollisionShape3D and c.shape is CapsuleShape3D: _capsule = c.shape

## Dresses the zombie as `k` for round `r`: walker health and claw damage of the round, the share
## of walkers that run (ZombieMode curves). Called before spawn_at.
func apply_kind(k: String, r: int, walker_hp: float, walker_dmg: float, run_share: float) -> void:
	kind = k if KINDS.KINDS.has(k) else "walker"
	var d: Dictionary = KINDS.KINDS[kind]
	size = d.size
	tint = d.tint
	max_hp = KINDS.boss_hp(r) * (mode.boss_scale() if mode else 1.0) if kind == "boss" else walker_hp * float(d.hp)
	damage = walker_dmg * float(d.dmg)
	match kind:
		"sprinter":
			runner = true; move_speed = randf_range(6.6, 7.4) + minf(0.05 * r, 0.6)
		"exploder":
			runner = true; move_speed = randf_range(4.2, 4.7)
		"brute":
			runner = false; move_speed = randf_range(2.0, 2.3) + minf(0.03 * r, 0.5)
		"boss":
			runner = false; move_speed = 2.7 + minf(0.03 * r, 0.6)
		_:
			runner = randf() < run_share
			move_speed = (randf_range(5.0, 6.0) + minf(0.08 * r, 1.0)) if runner else randf_range(2.0, 2.8)
	_swing_rate = 0.8 if kind == "brute" or kind == "boss" else 1.0
	_chill_t = 0.0; _chill_mul = 1.0; _burn_t = 0.0; _burn_by = null
	if _fire: _fire.emitting = false
	rig.scale = Vector3.ONE * size
	if _capsule: _capsule.radius = 0.38 * (1.0 + (size - 1.0) * 0.5)   # wider, not taller (doorways)
	_set_tint(tint)

## One of the round's last two: a walker breaks into a run (the other kinds keep their pace).
func hurry(r: int) -> void:
	if kind != "walker" or runner or rising > 0.0: return
	runner = true
	move_speed = randf_range(5.0, 6.0) + minf(0.08 * r, 1.0)

## Z9: a boss (the BEHEMOTH or the OVERLORD): Insta-Kill, the Nuke and the Ascended one-shots
## do not kill it, nothing throws it off balance.
func is_big() -> bool:
	return kind == "boss" or kind == "overlord"

func _set_tint(c: Color) -> void:
	if _chill_t > 0.0: c = Color(c.r * 0.55, c.g * 0.85, c.b * 1.6 + 0.25, c.a)   # Z8: frosted over
	elif _burn_t > 0.0: c = Color(c.r * 1.5 + 0.2, c.g * 0.8, c.b * 0.45, c.a)    # ...or scorched
	for mi in _skins:
		if is_instance_valid(mi): mi.set_instance_shader_parameter("team_tint", c)

## How close it swings from / its claw reaches (the big ones have longer arms).
func reach() -> float:
	return ATTACK_RANGE * (1.0 + (size - 1.0) * 0.8)

func claw_range() -> float:
	return KINDS.SLAM_RADIUS if kind == "boss" else HIT_RANGE * (1.0 + (size - 1.0) * 0.8)

func speed() -> float:
	return move_speed

## Rises out of the floor at `xf` with full health (pooled zombies come back through here too).
func spawn_at(xf: Transform3D) -> void:
	_life_id += 1
	global_position = xf.origin + Vector3.UP * 0.05
	aim_yaw = xf.basis.get_euler().y
	aim_pitch = 0.0
	rotation = Vector3(0, aim_yaw, 0)
	velocity = Vector3.ZERO
	move_input = Vector3.ZERO
	hp = max_hp; shield = 0.0
	alive = true
	invuln = 0.0
	last_attacker = null
	_since_hit = 99.0
	reset_physics_interpolation()
	set_hitboxes(true)
	rig.revive()
	rig.visible = true
	visible = true
	blown = false
	_prime = -1.0
	_charge = 0; _charge_t = 0.0; _charge_cool = randf_range(2.0, 4.0)
	_set_tint(tint)
	process_mode = Node.PROCESS_MODE_INHERIT
	rising = RISE_TIME
	rig.set_clip("ZRise", 1.0, true, 0.0)
	_swing = -1.0; _cool = 0.4; _flinch = 0.0; _flinch_cool = 0.0
	_path = PackedVector3Array(); _pi = 0; _repath = 0.0
	dead_t = 0.0
	_stuck_t = 0.0; _stuck_n = 0; _stuck_from = global_position
	_clear = false; _far_t = 0.0
	target = null; _tgt_t = 0.0
	_voice_t = randf_range(1.0, 5.0)
	push = Vector3.ZERO
	_shadow_tick = -1   # the blob finds the new floor now: a cut, not a slide from the last corpse
	_update_shadow()
	_shadow.reset_physics_interpolation()

func _hurt_sound() -> void:
	pass   # zombies groan on their own clock (_voice)

func take_damage(amount: float, attacker, headshot: bool, wid: String, pierce := false, explode := false) -> void:
	if Net.is_client() and not Net.applying: return   # N2: the host hurts zombies
	if alive and mode and mode.is_member(attacker):
		amount = mode.damage_to_zombie(self, amount, wid)
		amount = mode.ascend_hit(self, attacker, wid, amount, headshot, explode)   # Z8: the third tier's gift
	super.take_damage(amount, attacker, headshot, wid, pierce, explode)
	# a hard hit or a headshot staggers it for a moment (not while it climbs out or swings; the
	# brute and the bosses shrug it off, a hissing exploder does not stop)
	if kind == "brute" or is_big() or _prime >= 0.0: return
	if alive and rising <= 0.0 and _swing < 0.0 and _flinch_cool <= 0.0 and (headshot or amount > max_hp * 0.3):
		_flinch = 0.33; _flinch_cool = FLINCH_COOL
		rig.set_clip("ZHit", 1.0, true, 0.08)

## Z8 FROSTBITE (an Ascended heavy gun): slowed to `mul` of its speed for `t` seconds.
func chill(t: float, mul: float) -> void:
	if not alive: return
	var fresh := _chill_t <= 0.0
	_chill_t = maxf(_chill_t, t)
	_chill_mul = minf(_chill_mul, mul) if not fresh else mul
	if fresh:
		_set_tint(tint)
		if mode: mode.send("t3", ["chill", net_index, t, mul])

## Z8 DRAGONFIRE (an Ascended shotgun): burns for `t` seconds, `dps` a second (the strongest fire
## holds), the kill `by`'s.
func ignite(dps: float, t: float, by) -> void:
	if not alive: return
	var fresh := _burn_t <= 0.0
	_burn_t = maxf(_burn_t, t)
	_burn_dps = maxf(_burn_dps if not fresh else 0.0, dps)
	_burn_by = by
	if fresh:
		_burn_tick = 0.0
		_set_tint(tint)
		_flames(true)
		if mode: mode.send("t3", ["fire", net_index, t])

func _statuses(delta: float) -> void:
	if _chill_t > 0.0:
		_chill_t -= delta
		if _chill_t <= 0.0:
			_chill_mul = 1.0
			_set_tint(tint)
	if _burn_t > 0.0:
		_burn_t -= delta
		_burn_tick += delta
		if _burn_tick >= 0.3 and not (mode and mode.net_view):
			var by = _burn_by if is_instance_valid(_burn_by) else null
			take_damage(_burn_dps * _burn_tick, by, false, "ascend_fire")
			_burn_tick = 0.0
		if _burn_t <= 0.0 or not alive:
			_burn_t = 0.0
			_flames(false)
			_set_tint(tint)

static var _fire_mesh: QuadMesh

func _flames(on: bool) -> void:
	if not on:
		if _fire: _fire.emitting = false
		return
	if _fire == null:
		if _fire_mesh == null:
			var fm := StandardMaterial3D.new()
			fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			fm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			fm.vertex_color_use_as_albedo = true
			fm.albedo_texture = load("res://game/fx/flash_star.png")
			_fire_mesh = QuadMesh.new()
			_fire_mesh.size = Vector2(0.45, 0.45)
			_fire_mesh.material = fm
		_fire = CPUParticles3D.new()
		_fire.mesh = _fire_mesh
		_fire.amount = 14
		_fire.lifetime = 0.55
		_fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		_fire.emission_box_extents = Vector3(0.25, 0.7, 0.2)
		_fire.position = Vector3.UP * 0.9
		_fire.direction = Vector3.UP
		_fire.spread = 15.0
		_fire.gravity = Vector3(0, 2.5, 0)
		_fire.initial_velocity_min = 0.3
		_fire.initial_velocity_max = 0.8
		_fire.scale_amount_min = 0.6
		_fire.scale_amount_max = 1.3
		var g := Gradient.new()
		g.set_color(0, Color(1.0, 0.85, 0.3, 0.9))
		g.add_point(0.5, Color(1.0, 0.35, 0.05, 0.7))
		g.set_color(g.get_point_count() - 1, Color(0.4, 0.05, 0.0, 0.0))
		_fire.color_ramp = g
		_fire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rig.add_child(_fire)
	_fire.emitting = true

## Knocked off balance (Second Wind's blast): no attack for `t` seconds.
func stagger(t: float) -> void:
	if not alive or rising > 0.0: return
	_swing = -1.0
	_charge = 0
	_flinch = t
	_flinch_cool = FLINCH_COOL
	rig.set_clip("ZHit", 0.7, true, 0.08)

func _die(killer, wid: String, headshot: bool) -> void:
	alive = false
	hp = 0.0
	deaths += 1
	trigger = false
	_swing = -1.0
	set_hitboxes(false)
	_burn_t = 0.0; _chill_t = 0.0; _chill_mul = 1.0
	_flames(false)
	rig.play_death()
	if headshot and kind != "boss" and mode:   # Z3e: the head goes in a puff of goo
		rig.pop_head()
		mode.goo(rig.skeleton.global_transform * rig.skeleton.get_bone_global_pose(rig.head_pop.head).origin if rig.head_pop.head >= 0 else global_position + Vector3.UP * 1.5 * size, size)
	if mode: mode.voice(self, true)
	if killer == null and last_attacker != null and is_instance_valid(last_attacker): killer = last_attacker
	died.emit(self, killer, wid, headshot)
	last_attacker = null
	dead_t = 0.0
	if kind == "exploder" and not blown and mode and not mode.net_view: mode.blast_later(self, killer, wid)

func _physics_process(delta: float) -> void:
	_update_shadow()
	if not alive:
		dead_t += delta
		velocity.x = 0.0; velocity.z = 0.0
		if dead_t < 1.5:   # settles, then lies still without physics
			velocity.y = maxf(velocity.y - GRAVITY * delta, -MAX_FALL)
			move_and_slide()
		if dead_t > CORPSE_TIME and mode: mode.recycle(self)
		return
	if _chill_t > 0.0 or _burn_t > 0.0: _statuses(delta)
	if mode and mode.net_view:
		_net_follow(delta)
		return
	_hunt(delta)
	if is_on_floor(): velocity.y = 0.0
	else: velocity.y = maxf(velocity.y - GRAVITY * delta, -MAX_FALL)
	if world and global_position.y < world.kill_y:
		if mode: mode.relocate(self)
		return
	_voice(delta)
	_flinch_cool -= delta
	if kind == "exploder": _glow()
	if rising > 0.0:
		rising -= delta
		_stand(delta)
		return
	_cool -= delta
	if target == null or not is_instance_valid(target):
		_stand(delta); return
	var to_p: Vector3 = target.global_position - global_position
	var flat := Vector2(to_p.x, to_p.z).length()
	if kind == "exploder" and _exploder(delta, target, to_p, flat): return
	if kind == "boss" and _boss(delta, target, to_p, flat): return
	if _swing >= 0.0:
		_attack(delta, target, to_p, flat)
		return
	if _flinch > 0.0:
		_flinch -= delta
		_stand(delta)
		return
	if target.alive and flat < reach() and absf(to_p.y) < 1.6 and _cool <= 0.0 and kind != "exploder":
		_swing = 0.0; _hit_done = false
		rig.set_clip("ZAttack", _swing_rate, true, 0.12)
		_attack(delta, target, to_p, flat)
		return
	if not target.alive:
		_stand(delta); return
	_chase(delta, target, to_p, flat)

## Z4: who to go for, looked at twice a second: the nearest member standing (a little stickier
## to the current one, so two fighters side by side do not make it dither).
func _hunt(delta: float) -> void:
	_tgt_t -= delta
	var lost: bool = target == null or not is_instance_valid(target) or not target.alive
	if not lost and _tgt_t > 0.0: return
	_tgt_t = 0.45 + randf() * 0.3
	if mode == null: return
	var best = null
	var best_d := INF
	for a in mode.targets():
		var d: float = a.global_position.distance_to(global_position) - (2.5 if a == target else 0.0)
		if d < best_d: best = a; best_d = d
	if best != target: _repath = 0.0
	target = best

## Follows the navmesh path to the current goal (the player, or the next open passage towards
## him); the last metres go straight at him.
func _chase(delta: float, target, to_p: Vector3, flat: float) -> void:
	_repath -= delta
	if _repath <= 0.0 or _pi >= _path.size():
		_repath = (0.2 if flat < 10.0 else 0.5) + randf() * 0.2
		var goal: Vector3 = mode.route_goal(self) if mode else target.global_position
		_path = NavigationServer3D.map_get_path(get_world_3d().navigation_map, global_position, goal, true)
		_pi = 1 if _path.size() > 1 else 0
		_clear = flat < 6.0 and _line_clear(target)
	var dir := Vector3.ZERO
	while _pi < _path.size():
		var d := _path[_pi] - global_position
		if Vector2(d.x, d.z).length() > 0.6 or _pi == _path.size() - 1:
			dir = Vector3(d.x, 0.0, d.z)
			break
		_pi += 1
	# the last metres straight at him, unless a wall is in between (it would walk into the wall)
	if flat < 3.5 and absf(to_p.y) < 1.2 and _clear: dir = Vector3(to_p.x, 0.0, to_p.z)
	if flat < reach() * 0.8: dir = Vector3.ZERO   # waiting for the swing: do not walk into him
	dir = dir.normalized() if dir.length() > 0.05 else Vector3.ZERO
	var mv := dir * move_speed * _chill_mul + push   # Z8: FROSTBITE slows it
	velocity.x = mv.x; velocity.z = mv.z
	var p0 := global_position
	move_and_slide()
	_unwedge(p0.y)
	# not when only jostled; Z3c: every third frame (a crowd pressing in is "blocked" every frame, and
	# each try is three test moves), staggered over the horde, so a lip is climbed 50 ms later at most
	if dir != Vector3.ZERO and (Engine.get_physics_frames() + get_instance_id()) % 3 == 0:
		_step_up(p0, Vector3(mv.x, 0.0, mv.z) * delta)
	var face := dir if dir != Vector3.ZERO else Vector3(to_p.x, 0.0, to_p.z)
	_face(face, delta)
	var hv := Vector2(velocity.x, velocity.z).length()
	if hv < 0.3: rig.set_clip("ZIdle")
	elif runner: rig.set_clip("ZRun", clampf(hv / (RUN_REF * size), 0.6, 1.6))
	else: rig.set_clip("ZWalk", clampf(hv / (WALK_REF * size), 0.6, 1.8))
	_check_stuck(delta, flat >= reach() * 0.8, flat)   # wants to get closer, path or not
	_check_far(delta, flat)

## Z6: one hit never downs a fighter at full health (the boss's claw and charge, a brute's claw).
static func hit_on(target, amount: float) -> float:
	return minf(amount, target.max_hp * KINDS.HIT_CAP)

func _attack(delta: float, target, to_p: Vector3, flat: float) -> void:
	_swing += delta * _swing_rate
	_face(Vector3(to_p.x, 0.0, to_p.z), delta)
	var lunge := Vector3(to_p.x, 0.0, to_p.z).normalized() * (1.2 if flat > 1.0 and _swing < HIT_AT else 0.0)
	velocity.x = lunge.x + push.x; velocity.z = lunge.z + push.z
	move_and_slide()
	if not _hit_done and _swing >= HIT_AT:
		_hit_done = true
		var heavy := kind == "brute" or kind == "boss"
		if kind == "boss" and mode: mode.slam(self)
		if target.alive and flat < claw_range() and absf(to_p.y) < 1.8 * size:
			target.take_damage(hit_on(target, damage), self, false, WID, false, heavy)   # heavy: the camera rolls harder
			Sfx.play3d(world, "fs_jump_hvy" if heavy else "act_imp_knife", target.global_position, -3.0 if heavy else -6.0, 25.0)
	if _swing >= ATTACK_LEN:
		_swing = -1.0
		_cool = maxf(0.0, attack_iv - ATTACK_LEN)

func _stand(_delta: float) -> void:
	# a climbing zombie stays in its hole (the crowd used to shove it off as it rose)
	var k := 0.0 if rising > 0.0 else 1.0
	velocity.x = push.x * k; velocity.z = push.z * k
	move_and_slide()
	if rising <= 0.0 and _flinch <= 0.0 and _swing < 0.0: rig.set_clip("ZIdle")

func _face(dir: Vector3, delta: float) -> void:
	if dir.length() < 0.01: return
	aim_yaw = lerp_angle(aim_yaw, atan2(-dir.x, -dir.z), 1.0 - exp(-TURN * delta))
	rotation.y = aim_yaw

## Not getting anywhere for a while: first a fresh path, then ZombieMode moves it somewhere else
## out of sight (the original bots' stuck rule, harsher: a zombie must never stay out of the fight).
func _check_stuck(delta: float, moving: bool, flat: float) -> void:
	# within reach of the player in the open is not stuck; pressed against a wall next to him is
	if not moving or (flat < 2.0 and _clear):
		_stuck_t = 0.0; _stuck_from = global_position; _stuck_n = 0
		return
	_stuck_t += delta
	if _stuck_t < STUCK_CHECK: return
	_stuck_t = 0.0
	if global_position.distance_to(_stuck_from) < 0.8:
		_stuck_n += 1
		_repath = 0.0
		if _stuck_n >= STUCK_LIMIT and mode: mode.relocate(self)
	else:
		_stuck_n = 0
	_stuck_from = global_position

## Left far behind (the player ran off through the map): rise again closer, where he does not see it.
func _check_far(delta: float, flat: float) -> void:
	if flat < FAR:
		_far_t = 0.0
		return
	_far_t += delta
	if _far_t < FAR_TIME: return
	_far_t = 0.0
	if mode and not mode.in_sight(global_position): mode.relocate(self)

# ---------------------------------------------------------------- Z3 kinds
## Exploder: glows, brighter and faster as it primes.
func _glow() -> void:
	var t := Time.get_ticks_msec() * 0.001
	var k := 0.5 + 0.5 * sin(t * (24.0 if _prime >= 0.0 else 5.0) + float(get_instance_id() % 97))
	var g := 0.8 + 0.55 * k + (0.5 if _prime >= 0.0 else 0.0)
	_set_tint(Color(tint.r * g, tint.g * (0.75 + 0.3 * k), tint.b, 1.0))

## Exploder: next to the player it stops, hisses and goes off PRIME_TIME later. True: it acted.
func _exploder(delta: float, target, to_p: Vector3, flat: float) -> bool:
	if _prime >= 0.0:
		_prime += delta
		_face(Vector3(to_p.x, 0.0, to_p.z), delta)
		_stand(delta)
		if _prime >= KINDS.PRIME_TIME and mode: mode.blast(self, null, WID)
		return true
	if target.alive and flat < KINDS.PRIME_RANGE and absf(to_p.y) < 2.0:
		_prime = 0.0
		rig.set_clip("ZHit", 0.45, true, 0.1)
		Sfx.play3d(world, "Weap_grenade_pinout", global_position + Vector3.UP, 2.0, 30.0)
		return true
	return false

## Boss: winds up (a roar) and charges straight at the player when he is in the open at mid range;
## running into a wall stuns it for a moment. True: it acted this tick.
func _boss(delta: float, target, to_p: Vector3, flat: float) -> bool:
	_charge_cool -= delta
	if _charge == 1:
		_charge_t += delta
		_face(Vector3(to_p.x, 0.0, to_p.z), delta * 2.0)
		_stand(delta)
		if _charge_t >= KINDS.CHARGE_WINDUP:
			_charge = 2; _charge_t = 0.0
			_charge_dir = Vector3(to_p.x, 0.0, to_p.z).normalized()
			rig.set_clip("ZRun", 1.5, true, 0.1)
		return true
	if _charge == 2:
		_charge_t += delta
		var mv := _charge_dir * KINDS.CHARGE_SPEED
		velocity.x = mv.x; velocity.z = mv.z
		var p0 := global_position
		move_and_slide()
		_unwedge(p0.y)
		_face(_charge_dir, delta)
		if target.alive and flat < reach() + 0.5 and absf(to_p.y) < 2.0:
			target.take_damage(hit_on(target, damage * KINDS.CHARGE_DMG), self, false, WID, false, true)
			Sfx.play3d(world, "imp_stone_metal_hvy", target.global_position, 0.0, 40.0)
			_end_charge(false)
		elif (is_on_wall() and _charge_t > 0.15) or _charge_t > KINDS.CHARGE_TIME:
			_end_charge(is_on_wall())
		return true
	if _swing < 0.0 and _charge_cool <= 0.0 and flat > KINDS.CHARGE_MIN and flat < KINDS.CHARGE_MAX and absf(to_p.y) < 1.5:
		if not target.alive or not _line_clear(target):
			_charge_cool = 1.0   # look again in a moment
			return false
		_charge = 1; _charge_t = 0.0
		rig.set_clip("ZHit", 0.4, true, 0.12)
		if mode: mode.roar(self)
		return true
	return false

func _end_charge(wall: bool) -> void:
	_charge = 0
	_charge_cool = KINDS.CHARGE_COOL + randf() * 3.0
	if wall:   # dazed: a window to unload into it
		_flinch = 1.1
		rig.set_clip("ZHit", 0.6, true, 0.08)
		Sfx.play3d(world, "imp_stone_metal_hvy", global_position + Vector3.UP, 0.0, 40.0)

## Perf (Z3): zombies walk on the floor, so the blob shadow's ground ray runs every sixth tick on
## screen and every twelfth off it (Actor: every third); in between the blob follows across the
## ground. The big ones cast a bigger blob.
func _update_shadow() -> void:
	_shadow_tick += 1
	var every := 6 if rig._lod_vis == null or rig._lod_vis.is_on_screen() else 12
	if _shadow_tick % every != 0 and _shadow.visible:
		_shadow.global_position.x = global_position.x; _shadow.global_position.z = global_position.z
		return
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.5, global_position + Vector3.DOWN * 6.0, 1 | 4)
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	_shadow.visible = not h.is_empty()
	if h:
		_shadow.global_position = h.position + h.normal * 0.03
		_shadow.scale = Vector3.ONE * size * clampf(1.0 - (global_position.y - h.position.y) / 6.0, 0.2, 1.0)

func _line_clear(target) -> bool:
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 1.0, target.global_position + Vector3.UP * 1.0, 1 | 4)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _voice(delta: float) -> void:
	_voice_t -= delta
	if _voice_t > 0.0: return
	_voice_t = randf_range(3.5, 8.0)
	if mode: mode.voice(self, false)

# ---------------------------------------------------------------- N2 LAN (a player's machine)
## Primed to blow (an exploder hissing next to its prey).
func primed() -> bool:
	return _prime >= 0.0

## It rose (NetSync "zs"): the next snapshot's clip is the rise already playing.
func net_rise() -> void:
	_net_pos = global_position
	_net_yaw = aim_yaw
	_net_has = true
	_net_starts = -1
	_net_primed = false

## The host's snapshot of it: [pos, yaw, clip, clip speed, clips started, hp, primed].
func net_snap(e: Array) -> void:
	if not alive: return
	_net_pos = e[0]
	_net_yaw = float(e[1])
	_net_has = true
	hp = float(e[5])
	var clip: String = str(e[2])
	var n := int(e[4])
	if _net_starts < 0 and clip == rig.clip:
		rig.anim.speed_scale = float(e[3])
	elif n != _net_starts:
		rig.set_clip(clip, float(e[3]), true)
	else:
		rig.anim.speed_scale = float(e[3])
	_net_starts = n
	var p := bool(e[6])
	if p and not _net_primed:
		_prime = 0.0
		Sfx.play3d(world, "Weap_grenade_pinout", global_position + Vector3.UP, 2.0, 30.0)
	_net_primed = p

func _net_follow(delta: float) -> void:
	if rising > 0.0: rising -= delta
	_voice(delta)
	if kind == "exploder": _glow()
	if not _net_has: return
	if global_position.distance_to(_net_pos) > 4.0:
		global_position = _net_pos
		reset_physics_interpolation()
	else:
		global_position = global_position.lerp(_net_pos, 1.0 - exp(-15.0 * delta))
	aim_yaw = lerp_angle(aim_yaw, _net_yaw, 1.0 - exp(-15.0 * delta))
	rotation.y = aim_yaw
