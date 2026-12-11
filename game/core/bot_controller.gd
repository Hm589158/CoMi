class_name BotController
extends Node
## Offline bot AI. Roams the baked navmesh, engages visible enemies with human-like
## reaction time and aim error, strafes in fights, keeps weapon-appropriate range.

enum {ROAM, FIGHT, CHASE}
const KOH_HILL_BIAS := 0.8   # share of roam goals placed on the hill in King of the Hill
const BOMB_BIAS := 0.85      # share of roam goals that follow the bomb in Drop the Bomb
## Aim / reaction come from BotTier.skill(player level) (G12).

var a: Actor
var agent: NavigationAgent3D
var skill := {}
var state := ROAM
var target: Actor
var _think := 0.0
var _seen_t := 0.0
var _last_seen := Vector3.ZERO
var _lost_t := 0.0
var _strafe := 1.0
var _strafe_t := 0.0
var _goal_t := 0.0
var _stuck_t := 0.0
var _stuck_from := Vector2.ZERO
var _stuck_n := 0          # stuck checks in a row without getting anywhere
var _detour := Vector3.ZERO
var _detour_t := 0.0
var _err := Vector2.ZERO
var _err_t := 0.0
var _burst_t := 0.0
var _skill_t := 1.0
var _nav_goal_set := false
## Modding (BotBrain, api.ai): orders. A goal to walk to and hold, a node to stay near, a fighter to
## go after first.
var order_goal = null          # Vector3 or null
var follow_node: Node3D = null
var follow_range := 5.0
var forced_target: Actor = null

## A brain's choice of the enemy to fight among those it can see (`best`: the nearest one seen, or
## null). Return another fighter, or null to stay out of fights. Hook ai.target follows.
func choose_target(best: Actor) -> Actor:
	return best

## A brain's choice of where to walk when it is not fighting (null: the game's own choice).
func roam_goal() -> Variant:
	return null

func _ready() -> void:
	a = get_parent()
	_tune()
	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 1.0
	agent.target_desired_distance = 1.5
	agent.radius = 0.45
	agent.height = 1.6
	agent.path_max_distance = 4.0
	a.add_child.call_deferred(agent)
	_think = randf() * 0.3

## G12: aim and reaction from the player's level; enemy bots also follow the player's form and the
## live kill balance of this match (BotTier). Re-read on every scan, so a match can swing.
func _tune() -> void:
	var p = a.world.get("player") if a.world else null
	var enemy: bool = p != null and is_instance_valid(p) and Factions.hostile(p, a)
	var live := BotTier.live_bias(p.kills, p.deaths) if enemy else 0.0
	skill = BotTier.skill_at(BotTier.aim_progress(Profile.level, Profile.bot_form, enemy, live))

func _preferred_range() -> float:
	match a.weapon.type:
		Weapon.KNIFE: return 1.6
		Weapon.SHOTGUN: return 7.0
		Weapon.SNIPER: return 35.0
		Weapon.ROCKET: return 18.0
		Weapon.HANDGUN: return 14.0
	return 16.0

func _visible(t: Actor) -> bool:
	var from := a.eye()
	var to := t.global_position + Vector3.UP * 1.0
	if from.distance_to(to) > skill.view: return false
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	return a.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _scan() -> void:
	var best: Actor = null
	var best_d := INF
	var fwd := -a.global_basis.z
	for o in a.get_tree().get_nodes_in_group("actors"):
		if o == a or not o.alive or not Factions.hostile(o, a) or o.cloaked: continue   # cloaked enemies are invisible
		var to: Vector3 = o.global_position - a.global_position
		var d := to.length()
		if d > skill.view: continue
		if d > 12.0 and fwd.dot(to / d) < -0.2 and o != a.last_attacker: continue  # behind & far: unnoticed
		if d < best_d and _visible(o):
			best = o; best_d = d
	if forced_target != null:
		if not is_instance_valid(forced_target) or not forced_target.alive: forced_target = null
		elif _visible(forced_target): best = forced_target
		elif best == null:   # out of sight: go where it is
			_last_seen = forced_target.global_position
			state = CHASE
			_lost_t = 0.0
			return
	best = choose_target(best)
	if Mods.hooks.active("ai.target"):
		var v = Mods.hooks.modify("ai.target", best, {"brain": self, "actor": a})
		best = v if v is Actor else null
	if best != null:
		if target != best:
			_seen_t = 0.0
		target = best
		state = FIGHT
		_last_seen = best.global_position
		_lost_t = 0.0
	elif state == FIGHT:
		state = CHASE
		_lost_t = 0.0

func _set_navigation_goal(goal: Vector3, force := false) -> void:
	# Setting even an unchanged target invalidates the agent's current path.
	# Keep real target movement immediate; also allow the first goal to be ZERO.
	if force or not _nav_goal_set or agent.target_position != goal:
		agent.target_position = goal
		_nav_goal_set = true

func _new_roam_goal() -> void:
	var g = roam_goal()
	if g == null and follow_node != null and is_instance_valid(follow_node):
		var off := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized() * randf_range(1.5, follow_range)
		g = follow_node.global_position + off
	if g == null and order_goal is Vector3: g = order_goal
	if g is Vector3:
		_set_navigation_goal(g, true)
		_goal_t = 1.2 if follow_node != null else 4.0
		return
	# Mix random navmesh points with the spawn areas so the teams actually meet.
	var map := a.get_world_3d().navigation_map
	var p := Vector3.ZERO
	# King of the Hill: mostly go and hold the hill (offline stand-in for human players' objective play)
	var koh = a.world.get("koh") if a.world else null
	if koh != null and randf() < KOH_HILL_BIAS:
		_set_navigation_goal(koh.bot_goal(), true)
		_goal_t = randf_range(4.0, 9.0)
		return
	# Drop the Bomb: take the bomb, carry it to the enemy base, hunt or escort its carrier
	var goal = _bomb_goal()
	var bm = a.world.get("bomb") if a.world else null
	# the carrier and each team's runner (nearest bot to a free bomb) never take a random detour:
	# a 6 s detour 16 m from the bomb sent it 50 m away and delayed uncontested pickups to ~2 min
	var on_bomb: bool = bm != null and (bm.carrier == a or bm.is_runner(a))
	if goal != null and (on_bomb or randf() < BOMB_BIAS):
		_set_navigation_goal(goal, true)
		_goal_t = 1.0   # the bomb moves: re-plan often
		return
	if NavigationServer3D.map_get_iteration_id(map) > 0 and randf() < 0.45:
		p = NavigationServer3D.map_get_random_point(map, 1, false)
	if p == Vector3.ZERO and a.world and "spawns" in a.world:
		var pts: Array = a.world.spawns[randi() % 2]
		if not pts.is_empty(): p = pts[randi() % pts.size()].global_position
	if p == Vector3.ZERO: p = a.global_position + Vector3(randf_range(-20, 20), 0, randf_range(-20, 20))
	_set_navigation_goal(p, true)
	# BOMB / KOH: a short detour, then back to the objective (25 s sent KOH bots 40 m off an empty hill)
	_goal_t = 6.0 if goal != null or koh != null else 25.0

func _bomb_goal() -> Variant:
	var bm = a.world.get("bomb") if a.world else null
	return bm.bot_goal(a) if bm != null else null

func _aim_at(point: Vector3, delta: float) -> float:
	var d := (point - a.eye()).normalized()
	var yaw := atan2(-d.x, -d.z)
	var pitch := asin(clampf(d.y, -1.0, 1.0))
	var k := 1.0 - exp(-skill.turn * delta)
	a.aim_yaw = lerp_angle(a.aim_yaw, yaw, k)
	a.aim_pitch = lerpf(a.aim_pitch, pitch, k)
	return absf(angle_difference(a.aim_yaw, yaw)) + absf(a.aim_pitch - pitch)

func _face_move(delta: float) -> void:
	var mv := Vector2(a.move_input.x, a.move_input.z)
	if mv.length() > 0.1:
		a.aim_yaw = lerp_angle(a.aim_yaw, atan2(-mv.x, -mv.y), 1.0 - exp(-6.0 * delta))
	a.aim_pitch = lerpf(a.aim_pitch, 0.0, 0.1)

func _nav_dir() -> Vector3:
	if agent.is_navigation_finished(): return Vector3.ZERO
	var nxt := agent.get_next_path_position()
	var d := nxt - a.global_position
	d.y = 0.0
	return d.normalized() if d.length() > 0.05 else Vector3.ZERO

func _set_aim_ray() -> void:
	var dir := Basis.from_euler(Vector3(a.aim_pitch, a.aim_yaw, 0.0)) * Vector3.FORWARD
	a.aim_from = a.eye()
	a.aim_to = a.aim_from + dir * 100.0

func _physics_process(delta: float) -> void:
	if not a.alive or agent == null or not agent.is_inside_tree():
		a.trigger = false; a.move_input = Vector3.ZERO
		state = ROAM; target = null
		_nav_goal_set = false
		return
	_think -= delta
	if _think <= 0.0:
		_think = 0.2
		_tune()
		_scan()
	# (a fighter a mod removed is freed, and a freed reference compares equal to null: check the state too)
	if (target != null or state == FIGHT) and (not is_instance_valid(target) or not target.alive):
		target = null; state = ROAM
	elif target != null and target.cloaked and state == FIGHT:
		state = CHASE; _lost_t = 0.0
	_err_t -= delta
	if _err_t <= 0.0:
		_err_t = randf_range(0.3, 0.7)
		_err = Vector2(randf_range(-1, 1), randf_range(-0.6, 0.6)) * deg_to_rad(skill.err)
	match state:
		FIGHT: _fight(delta)
		CHASE: _chase(delta)
		_: _roam(delta)
	if _detour_t > 0.0:   # side-step out of a spot the navmesh thinks is open
		_detour_t -= delta
		a.move_input = _detour
	_set_aim_ray()
	_check_stuck(delta)

func _roam(delta: float) -> void:
	a.trigger = false
	if a.slot != 0: a.switch_weapon()
	_goal_t -= delta
	if agent.is_navigation_finished() or _goal_t <= 0.0: _new_roam_goal()
	a.move_input = _nav_dir()
	_face_move(delta)
	if a.weapon.mag > 0 and a.weapon.ammo < a.weapon.mag / 2: a.weapon.start_reload()

func _chase(delta: float) -> void:
	a.trigger = false
	_lost_t += delta
	_set_navigation_goal(_last_seen)
	a.move_input = _nav_dir()
	_face_move(delta)
	if _lost_t > 4.0 or agent.is_navigation_finished(): state = ROAM

func _fight(delta: float) -> void:
	_seen_t += delta
	_last_seen = target.global_position
	var chest := target.global_position + Vector3.UP * (0.9 + randf() * 0.15)
	var dist := a.global_position.distance_to(target.global_position)
	# aim with drifting error (smaller when the bot has been tracking longer)
	var e := _err * clampf(1.5 - _seen_t * 0.4, 0.5, 1.5)
	var d := (chest - a.eye())
	var off := d.cross(Vector3.UP).normalized() * tan(e.x) * dist + Vector3.UP * tan(e.y) * dist
	var aim_err := _aim_at(chest + off, delta)
	# movement: approach / back off / strafe
	var pref := _preferred_range()
	var mv := Vector3.ZERO
	var bm = a.world.get("bomb") if a.world else null
	if bm != null and (bm.carrier == a or bm.is_runner(a)):
		# objective on the move: the carrier heads for the base (the bomb shoots for him), and each
		# team's bot nearest to a free bomb keeps going for it, shooting as it runs
		_set_navigation_goal(bm.bot_goal(a))
		mv = _nav_dir()
	elif dist > pref * 1.3:
		_set_navigation_goal(target.global_position)
		mv = _nav_dir()
	else:
		_strafe_t -= delta
		if _strafe_t <= 0.0:
			_strafe_t = randf_range(0.6, 1.8)
			_strafe = [-1.0, 1.0, 0.0][randi() % 3]
		var flat := Vector3(d.x, 0, d.z).normalized()
		mv = flat.cross(Vector3.UP) * _strafe
		if dist < pref * 0.6: mv -= flat * 0.8
	a.move_input = mv
	# out of ammo mid-fight: pull the sidearm when close enough
	if a.weapon.reloading and a.slot == 0 and a.weapons.size() > 1 and dist < 18.0 and randf() < 0.05:
		a.switch_weapon()
	# shoot after reaction time when roughly on target
	var can: bool = _seen_t > skill.reaction and aim_err < 0.35
	if a.weapon.type == Weapon.KNIFE: can = can and dist < 2.4
	if not a.weapon.is_auto():
		a.trigger = can and not a.trigger
	else:
		_burst_t -= delta
		if _burst_t < -0.35: _burst_t = randf_range(0.4, 1.2)
		a.trigger = can and (_burst_t > 0.0 or a.weapon.type == Weapon.HEAVY)
	if randf() < 0.004 and a.is_on_floor(): a.jump_request = true
	_use_skills(dist, can)

## Offline stand-in for a human using the common skills (assumption, the original bots were players).
func _use_skills(dist: float, engaged: bool) -> void:
	if a.skills == null or a.skills.count() == 0: return
	_skill_t -= get_physics_process_delta_time()
	if _skill_t > 0.0: return
	_skill_t = randf_range(0.6, 1.4)
	for i in a.skills.count():
		if not a.skills.ready(i): continue
		var want := false
		match a.skills.slots[i].type:
			SkillSet.GRENADE: want = engaged and dist > 7.0 and dist < 24.0
			SkillSet.TURRET: want = engaged and dist < 26.0
			SkillSet.SHIELD: want = engaged and a.hp + a.shield < (a.max_hp + a.max_shield) * 0.7
			SkillSet.CLOAK: want = a.hp < a.max_hp * 0.4
			SkillSet.STATION: want = a.hp < a.max_hp * 0.6
		if want and a.skills.use(i): return

## Stuck = trying to move but not getting anywhere. `velocity` keeps the requested speed while the body
## slides along a wall corner, so measure the ground actually covered instead.
func _check_stuck(delta: float) -> void:
	var here := Vector2(a.global_position.x, a.global_position.z)
	if a.move_input.length() > 0.5:
		_stuck_t += delta
		if _stuck_t > 1.2:
			if here.distance_to(_stuck_from) < 0.6:
				_stuck_n += 1
				a.jump_request = true
				if _stuck_n >= 2:
					# the jump and the re-plan led back to the same spot: walk sideways for a moment
					# and go somewhere else
					var side := a.move_input.cross(Vector3.UP).normalized() * (1.0 if randf() < 0.5 else -1.0)
					_detour = (side - a.move_input.normalized() * 0.5).normalized()
					_detour_t = 0.8
					if state != FIGHT: state = ROAM
					_new_roam_goal()
				elif state == ROAM: _new_roam_goal()
				else: _set_navigation_goal(agent.target_position, true)   # forces a re-plan
			else:
				_stuck_n = 0
			_stuck_t = 0.0
			_stuck_from = here
	else:
		_stuck_t = 0.0
		_stuck_from = here
