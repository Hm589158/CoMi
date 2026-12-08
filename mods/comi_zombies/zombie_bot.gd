extends Node
## G25 Zombies (Z4): a squad bot's brain, a teammate who plays like a person would.
##   fights    picks the zombie that matters (the one on a teammate, an exploder before it gets
##             close, the nearest), aims for the head with a human error and reaction time, fires
##             in bursts, reloads when it is safe and changes guns when one runs dry
##   moves     Z7: like a person, not on a leash: it holds a post of its own (an open spot in an open
##             zone, away from its teammates but in reach of one, never a dead end), picks another
##             every 14-26 s, stops there and looks round; in a fight it keeps its gun's range,
##             strafes and backs off to reload; a zombie inside KEEP sends it backing away, circling
##             round the crowd (the free direction closest to "away", keeping its turn, with room
##             beyond) instead of running into a wall; it runs from a priming exploder, side-steps a
##             charging boss and picks up the power-ups near it; its stick eases in and out (ACCEL)
##   revives   a teammate who is down: the nearest bot goes and kneels by him (ZombieSquad) unless a
##             zombie is right on top of it; the bleed clock makes it go anyway
##   shops     when no zombie is near (or between rounds): ammo for a gun running low, a better wall
##             gun, perks (Titan Brew first), the Power Forge for its best gun, the Mystery Box, and a
##             barrier when it can spare the points; what it buys it pays for with its own points
## The paths go through the open barriers only (ZombieMode.route_point), like the zombies'.

const ARS := preload("res://mods/comi_zombies/zombie_arsenal.gd")
const THINK := 0.2
const ROAM_MIN := 14.0         # Z7: it holds a post at least this long before picking another...
const ROAM_MAX := 26.0
const APART := 7.0             # ...away from its teammates (more angles on the crowd)...
const SUPPORT := 26.0          # ...but in reach of one (a revive, covering fire)
const ACCEL := 4.5             # how fast its stick moves (a second from still to a full run: 0.22 s)
const ACCEL_DANGER := 9.0      # ...when it runs from something
const GRAB := 16.0             # it walks to a power-up this close (8 m in a fight)
const KEEP := 3.4              # backs away from a zombie closer than this (x its size)
const VIEW := 30.0
const SAFE := 9.0              # shops / revives freely with no zombie this close
const REVIVE_STOP := 1.1
const SHOP_COOL := 2.0
const BOX_BELOW := 700.0        # Z7: it rolls the box while its best gun is worth less (ZDPS)
const ROCKET_SAFE := 5.5       # Z3c: no launcher shot at a zombie closer than this (its 4 m blast hurts it too)
const SAVE_FROM := 5           # Z6: from this round, with no upgraded gun, it saves for the Forge

var a                          # Actor
var zm                         # ZombieMode
var skill := {}
var foe = null                 # the zombie it shoots at
var task := {}                 # {kind: revive / shop / box, ...}
var near_d := INF              # the nearest zombie (risen), metres
var near_z = null
var _path := PackedVector3Array()
var _pi := 0
var _path_goal := Vector3.INF
var _repath := 0.0
var _think := 0.0
var _err := Vector2.ZERO
var _err_t := 0.0
var _seen_t := 0.0
var _turn := 1.0               # which way it circles
var _turn_t := 0.0
var _burst_t := 0.0
var _shop_cool := 3.0
var _stuck_t := 0.0
var _stuck_from := Vector2.ZERO
var _stuck_n := 0
var _detour := Vector3.ZERO
var _detour_t := 0.0
var bought: Array = []         # what it bought this run (QA, tests)
var post := Vector3.INF        # Z7: where it stands when nothing else is on
var _post_t := 0.0
var _post_age := 0.0
var _pace := 1.0               # how fast it walks there (not always a run)
var _steer := Vector3.ZERO     # the stick it holds (eases towards what _move asks)
var _danger := false
var _look_yaw := 0.0
var _look_t := 0.0

func _ready() -> void:
	a = get_parent()
	# a teammate aims like a bot of the player's level that is on his side (BotTier, G12), a bit
	# sharper: it is there to help
	skill = BotTier.skill_at(BotTier.aim_progress(Profile.level, 0.0, false) + 0.15)
	_think = randf() * THINK

func _physics_process(delta: float) -> void:
	if zm == null:
		zm = a.world.get("zombies") if a.world else null
		if zm == null: return
	if not a.alive or zm.state == zm.OVER or not zm._live:
		a.trigger = false
		a.move_input = Vector3.ZERO
		_steer = Vector3.ZERO
		if a.has_meta("z_reviving"): a.remove_meta("z_reviving")
		task = {}
		foe = null
		return
	_think -= delta
	if _think <= 0.0:
		_think = THINK
		_assess()
	_err_t -= delta
	if _err_t <= 0.0:
		_err_t = randf_range(0.3, 0.7)
		_err = Vector2(randf_range(-1, 1), randf_range(-0.7, 0.7)) * deg_to_rad(skill.err)
	_danger = false
	var mv := _move(delta)
	_shoot(delta)
	if _detour_t > 0.0:
		_detour_t -= delta
		mv = _detour
		_danger = true
	# the stick eases (no snapping from a run to a standstill), faster when it runs from something
	var acc := ACCEL_DANGER if _danger or mv == Vector3.ZERO else ACCEL
	_steer = a.move_input.move_toward(mv, acc * delta)   # from what it holds (a respawn zeroes it)
	a.move_input = _steer
	if foe == null or not is_instance_valid(foe): _look_around(delta)
	var dir := Basis.from_euler(Vector3(a.aim_pitch, a.aim_yaw, 0.0)) * Vector3.FORWARD
	a.aim_from = a.eye()
	a.aim_to = a.aim_from + dir * 100.0
	_check_stuck(delta)

# ---------------------------------------------------------------- reading the fight
func _assess() -> void:
	var me: Vector3 = a.global_position
	near_d = INF
	near_z = null
	var cands: Array = []
	var post_hot := false
	for z in zm.zombies:
		if not z.alive: continue
		if post != Vector3.INF and z.rising <= 0.0 and _flat(z.global_position - post) < 5.0: post_hot = true
		var d: float = me.distance_to(z.global_position)
		if z.rising <= 0.0 and d < near_d: near_d = d; near_z = z
		if d < VIEW: cands.append([d, z])
	# Z7: a crowd on its post (and it is not there yet): somewhere else, a few seconds after it chose
	if post_hot and _flat(post - me) > 3.0 and _post_age > 3.0: _post_t = 0.0
	_post_age += THINK
	cands.sort_custom(func(x, y): return x[0] < y[0])
	# the target: the nearest few it can see, weighted
	var best = null
	var best_s := INF
	var looked := 0
	for c in cands:
		if looked >= 6: break
		var z = c[1]
		var d: float = c[0]
		looked += 1
		if not _sees(z): continue
		var s := d
		if z.kind == "exploder" and d > 5.0: s -= 6.0       # before it gets close
		if z.kind == "exploder" and z._prime >= 0.0: s += 20.0   # it is going off anyway: get away
		if z == foe: s -= 2.0
		if z.rising > 0.0: s += 4.0
		for m in zm.targets():
			if m != a and m.global_position.distance_to(z.global_position) < 2.5: s -= 4.0   # on a teammate
		if s < best_s: best_s = s; best = z
	if best != foe: _seen_t = 0.0
	foe = best
	_shop_cool -= THINK
	_pick_task()

func _sees(z) -> bool:
	var to: Vector3 = z.global_position + Vector3.UP * (1.2 * z.size)
	var q := PhysicsRayQueryParameters3D.create(a.eye(), to, 1)
	return a.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

## What to do besides shooting: revive, shop, or nothing (hold its post).
func _pick_task() -> void:
	# a teammate down: the nearest standing bot goes for him
	var down: Array = zm.squad.downed()
	if not down.is_empty():
		var who = null
		var best := INF
		for d in down:
			var dist: float = a.global_position.distance_to(d.global_position)
			if dist < best and _nearest_bot_to(d) == a: who = d; best = dist
		if who != null:
			var bleed: float = zm.squad.info[who].bleed
			if near_d > 2.5 or bleed < 10.0 or best < 3.0:
				task = {"kind": "revive", "who": who}
				return
	if task.get("kind", "") == "revive": task = {}
	if a.has_meta("z_reviving"): a.remove_meta("z_reviving")
	if task.get("kind", "") == "box": return   # waiting on the roll
	var calm: bool = near_d > SAFE or zm.state == zm.BREAK
	if not calm:
		if task.get("kind", "") == "shop" and near_d > 4.0: return   # finish the errand if not pressed
		task = {}
		return
	if task.get("kind", "") == "shop": return
	if _shop_cool > 0.0: return
	_shop_cool = SHOP_COOL
	var plan := _plan_shop()
	if not plan.is_empty(): task = plan

func _nearest_bot_to(d):
	var best = null
	var best_d := INF
	for b in zm.squad.up():
		if not zm.squad.is_bot(b): continue   # the player, another LAN player (N2)
		var dist: float = b.global_position.distance_to(d.global_position)
		if dist < best_d: best = b; best_d = dist
	return best

# ---------------------------------------------------------------- moving
func _move(delta: float) -> Vector3:
	var me: Vector3 = a.global_position
	var kind: String = task.get("kind", "")
	# danger first: a priming exploder, a charging boss, a zombie inside KEEP
	var flee := _flee_dir()
	if kind == "revive":
		var who = task.who
		if not is_instance_valid(who) or not zm.squad.is_down(who):
			task = {}
		else:
			var d := _flat(who.global_position - me)
			var pressed: bool = near_d < 1.6 and zm.squad.info[who].bleed > 6.0
			if d < REVIVE_STOP and not pressed:
				a.set_meta("z_reviving", who)
				_face_point(who.global_position, delta)
				return Vector3.ZERO
			if a.has_meta("z_reviving"): a.remove_meta("z_reviving")
			if flee != Vector3.ZERO and pressed:
				_danger = true
				return flee
			return _walk_to(who.global_position, delta)
	if flee != Vector3.ZERO:
		_danger = true
		return flee
	if kind == "shop":
		var goal: Vector3 = task.pos
		if _flat(goal - me) < 0.9:
			_do_shop()
			return Vector3.ZERO
		task.t = float(task.get("t", 0.0)) + delta
		if task.t > 25.0:   # could not get there
			task = {}
			return Vector3.ZERO
		return _walk_to(goal, delta)
	if kind == "box":
		_box_wait(delta)
		return Vector3.ZERO
	# Z7: a power-up near it (it is everyone's)
	var dr = _drop_near()
	if dr != null: return _walk_to(dr.node.global_position, delta)
	if foe != null and is_instance_valid(foe): return _fight_move(delta)
	# its post: walk there (not always at a run), stop, look round
	_post_t -= delta
	if post == Vector3.INF or _post_t <= 0.0 or not _reachable(post) or _stuck_n >= 4:
		choose_post()
	if _flat(post - me) > 1.2: return _walk_to(post, delta) * _pace
	return Vector3.ZERO

## Z7: in a fight: keep the gun's range (back off to reload), strafe across the line, turn round
## when a wall is in the way.
func _fight_move(delta: float) -> Vector3:
	var me: Vector3 = a.global_position
	var w = a.weapon
	var to_f: Vector3 = foe.global_position - me
	to_f.y = 0.0
	var dist := to_f.length()
	if dist < 0.01: return Vector3.ZERO
	var fwd := to_f / dist
	var want := fight_range(w)
	if w.reloading or (w.mag > 0 and not w.energy and w.ammo <= 0): want += 3.0
	var radial := 0.0
	if dist < want * 0.7: radial = -1.0
	elif dist > want * 1.8 and dist > 12.0 and near_d > 8.0: radial = 0.5
	_turn_t -= delta
	if _turn_t <= 0.0:
		_turn_t = randf_range(1.2, 2.8)
		_turn = [-1.0, 1.0][randi() % 2]
	var side := fwd.cross(Vector3.UP) * _turn * 0.55
	var dir := fwd * radial + side
	if dir.length() < 0.05: return Vector3.ZERO
	if not _free(dir.normalized(), 1.4):
		_turn = -_turn
		dir = fwd * radial - side
		if not _free(dir.normalized(), 1.4): return Vector3.ZERO
	return dir.limit_length(1.0) * (0.85 if radial < 0.0 else 0.6)   # strafing while it aims is a walk

## The distance it likes to fight from with `w`: arm's length with a blade, close with a shotgun,
## far with a rifle that hits from there.
static func fight_range(w) -> float:
	if w == null: return 8.5
	if w.type == Weapon.KNIFE: return 1.6
	if w.type == Weapon.ROCKET: return 10.0   # Z3c: well outside its own blast (4 m)
	if w.type == Weapon.SHOTGUN and not w.energy and not w.protoss: return 5.0
	if w.type == Weapon.SNIPER: return 13.0
	return 8.5

## Z7: a power-up it can walk to, near it and with no zombie on top of it.
func _drop_near():
	if zm.powerups == null or near_d < 4.0: return null
	var best = null
	var bd := GRAB if foe == null else 8.0
	for d in zm.powerups.drops:
		var n = d.node
		if not is_instance_valid(n): continue
		var dist := _flat(n.global_position - a.global_position)
		if dist < bd and _reachable(n.global_position + Vector3.DOWN): best = d; bd = dist
	return best

## Z7: its own spot to hold: an open spot (room on every side, no dead end) in an open zone, away
## from its teammates and their posts but in reach of one, not in a crowd, not across the map.
func choose_post() -> void:
	_post_t = randf_range(ROAM_MIN, ROAM_MAX)
	_post_age = 0.0
	_pace = randf_range(0.7, 1.0)
	var me: Vector3 = a.global_position
	var pool: Array = []
	for zid in zm._cands:
		if zm.zone_open(zid): pool.append_array(zm._cands[zid])
	if pool.is_empty():
		post = me
		return
	var others: Array = []   # teammates and the posts the bots among them hold
	for o in zm.squad.up():
		if o == a: continue
		others.append(o.global_position)
		var oc = o.get_node_or_null("Controller")
		if oc != null and oc.get("post") != null and oc.post != Vector3.INF: others.append(oc.post)
	var best := me
	var best_s := -INF
	for i in 24:
		var p: Vector3 = pool[randi() % pool.size()]
		var walk: float = me.distance_to(p)
		var s := openness(p) * 1.5 - walk * 0.08 + randf() * 2.0
		if walk < 5.0: s -= 3.0   # somewhere else
		if not others.is_empty():
			var nearest := INF
			for o in others: nearest = minf(nearest, _flat(o - p))
			if nearest < APART: s -= (APART - nearest) * 1.2
			if nearest > SUPPORT: s -= (nearest - SUPPORT) * 0.6
		for z in zm.zombies:
			if z.alive and z.rising <= 0.0 and _flat(z.global_position - p) < 8.0: s -= 2.0
		if s > best_s: best_s = s; best = p
	post = best

## How open a spot is: of 8 directions, how many have 3.5 m of room (a corner scores 2-3, a room's
## middle 8).
func openness(p: Vector3) -> int:
	var space: PhysicsDirectSpaceState3D = a.get_world_3d().direct_space_state
	var from: Vector3 = p + Vector3.UP * 0.9
	var n := 0
	for i in 8:
		var dir := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 8.0)
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * 3.5, 1 | 4 | 8)
		if space.intersect_ray(q).is_empty(): n += 1
	return n

## Away from what is about to hurt it, along a free direction (it circles instead of backing into
## a wall), or ZERO when nothing is that close.
func _flee_dir() -> Vector3:
	var me: Vector3 = a.global_position
	var push := Vector3.ZERO
	var urgent := false
	for z in zm.zombies:
		if not z.alive or z.rising > 0.0: continue
		var off: Vector3 = me - z.global_position
		off.y = 0.0
		var d := off.length()
		var keep: float = KEEP * z.size
		if z.kind == "exploder" and z._prime >= 0.0:
			keep = 6.5; urgent = true
		elif z.kind == "boss" and z._charge > 0:
			# side-step the charge: across its line
			var line := Vector3(-sin(z.aim_yaw), 0.0, -cos(z.aim_yaw))
			if d < 14.0:
				push += line.cross(Vector3.UP) * signf(line.cross(Vector3.UP).dot(off) + 0.01) * 3.0
				urgent = true
			continue
		if d < keep and d > 0.01:
			push += off / d * (keep - d) / keep
	if push.length() < 0.15: return Vector3.ZERO
	var away := push.normalized()
	# the free direction closest to away, keeping its turn (left / right) so it runs a circle; Z7:
	# one with room beyond first (it does not back into a corner)
	var angs := [0.0, 35.0, -35.0, 70.0, -70.0, 105.0, -105.0, 150.0, -150.0]
	for ang in angs:
		var dir := away.rotated(Vector3.UP, deg_to_rad(ang * _turn))
		if _free(dir, 4.5): return dir
	for ang in angs:
		var dir := away.rotated(Vector3.UP, deg_to_rad(ang * _turn))
		if _free(dir, 2.0 if not urgent else 1.4): return dir
	return away if urgent else Vector3.ZERO

## Open ground `dist` m along `dir`: no wall, station or barrier at chest height, floor under it.
func _free(dir: Vector3, dist: float) -> bool:
	if dir.length() < 0.01: return false
	var space: PhysicsDirectSpaceState3D = a.get_world_3d().direct_space_state
	var from: Vector3 = a.global_position + Vector3.UP * 0.9
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * dist, 1 | 4 | 8)
	if not space.intersect_ray(q).is_empty(): return false
	var end := from + dir * dist
	var fl: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(end, end + Vector3.DOWN * 2.2, 1 | 4))
	return not fl.is_empty() and fl.normal.y > 0.7

## Along the navmesh, through the open passages only.
func _walk_to(goal: Vector3, delta: float) -> Vector3:
	var me: Vector3 = a.global_position
	_repath -= delta
	if _repath <= 0.0 or _pi >= _path.size() or goal.distance_to(_path_goal) > 1.5:
		_repath = 0.5 + randf() * 0.2
		_path_goal = goal
		var hop: Vector3 = zm.route_point(me, goal)
		_path = NavigationServer3D.map_get_path(a.get_world_3d().navigation_map, me, hop, true)
		_pi = 1 if _path.size() > 1 else 0
	while _pi < _path.size():
		var d := _path[_pi] - me
		if Vector2(d.x, d.z).length() > 0.5 or _pi == _path.size() - 1:
			d.y = 0.0
			return d.normalized() if d.length() > 0.2 else Vector3.ZERO
		_pi += 1
	var g := goal - me
	g.y = 0.0
	return g.normalized() if g.length() > 0.3 else Vector3.ZERO

func _flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()

## Z7: nothing to shoot: it looks where it goes, and standing still it looks round (towards the
## nearest zombie when there is one, else somewhere new every few seconds).
func _look_around(delta: float) -> void:
	var mv := Vector2(_steer.x, _steer.z)
	if mv.length() > 0.35:
		a.aim_yaw = lerp_angle(a.aim_yaw, atan2(-mv.x, -mv.y), 1.0 - exp(-5.0 * delta))
		_look_yaw = a.aim_yaw
		_look_t = randf_range(0.4, 1.0)
	else:
		_look_t -= delta
		if _look_t <= 0.0:
			_look_t = randf_range(1.2, 3.2)
			if near_z != null and is_instance_valid(near_z) and near_d < 25.0:
				var d: Vector3 = near_z.global_position - a.global_position
				_look_yaw = atan2(-d.x, -d.z) + randf_range(-0.25, 0.25)
			else:
				_look_yaw = a.aim_yaw + randf_range(-1.4, 1.4)
		a.aim_yaw = lerp_angle(a.aim_yaw, _look_yaw, 1.0 - exp(-2.5 * delta))
	a.aim_pitch = lerpf(a.aim_pitch, -0.05, 1.0 - exp(-3.0 * delta))

func _face_point(p: Vector3, delta: float) -> void:
	var d: Vector3 = p - a.global_position
	if _flat(d) < 0.05: return
	a.aim_yaw = lerp_angle(a.aim_yaw, atan2(-d.x, -d.z), 1.0 - exp(-6.0 * delta))
	a.aim_pitch = lerpf(a.aim_pitch, -0.4, 0.1)

## Stuck = trying to move but not getting anywhere: jump, then walk sideways for a moment.
func _check_stuck(delta: float) -> void:
	var here := Vector2(a.global_position.x, a.global_position.z)
	if a.move_input.length() < 0.5:
		_stuck_t = 0.0; _stuck_from = here
		return
	_stuck_t += delta
	if _stuck_t < 1.0: return
	_stuck_t = 0.0
	if here.distance_to(_stuck_from) < 0.5:
		_stuck_n += 1
		a.jump_request = true
		_repath = 0.0
		if _stuck_n >= 2:
			var side: Vector3 = a.move_input.cross(Vector3.UP).normalized() * (1.0 if randf() < 0.5 else -1.0)
			_detour = (side - a.move_input.normalized() * 0.4).normalized()
			_detour_t = 0.7
			_turn = -_turn
			if _stuck_n >= 4 and task.get("kind", "") == "shop": task = {}
	else:
		_stuck_n = 0
	_stuck_from = here

# ---------------------------------------------------------------- shooting
func _shoot(delta: float) -> void:
	if a.has_meta("z_reviving") or foe == null or not is_instance_valid(foe) or not foe.alive:
		a.trigger = false
		if foe != null and (not is_instance_valid(foe) or not foe.alive): foe = null
		_upkeep()
		return
	_seen_t += delta
	var w = a.weapon
	var dist: float = a.global_position.distance_to(foe.global_position)
	_pick_gun(dist)
	# the head, with a drifting error that shrinks as it tracks
	var head: Vector3 = foe.global_position + Vector3.UP * (1.45 * foe.size)
	var e := _err * clampf(1.4 - _seen_t * 0.4, 0.45, 1.4)
	var d: Vector3 = head - a.eye()
	var off: Vector3 = d.cross(Vector3.UP).normalized() * tan(e.x) * dist + Vector3.UP * tan(e.y) * dist
	var aim_err := _aim_at(head + off, delta)
	var can: bool = _seen_t > skill.reaction and aim_err < 0.3 and not w.reloading
	if w.type == Weapon.KNIFE: can = can and dist < 2.3
	if w.type == Weapon.ROCKET and dist < ROCKET_SAFE: can = false   # Z3c: its own blast would down it
	if w.mag > 0 and not w.energy and w.ammo <= 0:
		can = false
		w.start_reload()
	if not w.is_auto():
		a.trigger = can and not a.trigger
	else:
		_burst_t -= delta
		if _burst_t < -0.25: _burst_t = randf_range(0.5, 1.3)
		a.trigger = can and (_burst_t > 0.0 or w.type == Weapon.HEAVY)

func _aim_at(point: Vector3, delta: float) -> float:
	var d: Vector3 = (point - a.eye()).normalized()
	var yaw := atan2(-d.x, -d.z)
	var pitch := asin(clampf(d.y, -1.0, 1.0))
	var k := 1.0 - exp(-skill.turn * delta)
	a.aim_yaw = lerp_angle(a.aim_yaw, yaw, k)
	a.aim_pitch = lerpf(a.aim_pitch, pitch, k)
	return absf(angle_difference(a.aim_yaw, yaw)) + absf(a.aim_pitch - pitch)

## The gun for the moment: the knife when a zombie is on it and the gun is dry, else the best gun
## with rounds in it.
func _pick_gun(dist: float) -> void:
	if a._switch_t > 0.0: return
	var w = a.weapon
	if w.type == Weapon.ROCKET and dist < ROCKET_SAFE:   # Z3c: too close for a launcher: the other gun
		var g := _best_gun(true, true)
		if g >= 0 and g != a.slot: _select(g)
		return
	var dry: bool = w.mag > 0 and w.ammo <= 0 and (w.reserve == 0 or (not w.energy and w.reloading and dist < 5.0))
	if w.type == Weapon.KNIFE:
		if dist > 2.8:
			var g := _best_gun(true)
			if g >= 0: _select(g)
		return
	if not dry: return
	var g := _best_gun(true)
	if g >= 0 and g != a.slot: _select(g)
	elif dist < 2.2:
		for i in a.weapons.size():
			if a.weapons[i].type == Weapon.KNIFE and _knife_worth(a.weapons[i]): _select(i)

## Z6: the knife is worth drawing up close only when it kills in two swings (the early rounds, an
## upgraded knife, Insta-Kill) or no gun has a round left; else the bot backs off and reloads (the
## playtest: at round 10 the bots knifed 1400-health zombies and went down).
func _knife_worth(kn) -> bool:
	if _best_gun(true) < 0: return true
	if foe == null or not is_instance_valid(foe) or not foe.alive: return false
	if not foe.is_big() and zm.powerups and zm.powerups.active("insta"): return true
	return float(kn.data.AttrDMG) * kn.upgrade_mul * zm.ARS.zombie_mul(kn.id) * 2.0 >= foe.hp

## Index of the strongest gun (with rounds left when `loaded`; no launcher when `no_rocket`), or -1.
func _best_gun(loaded: bool, no_rocket := false) -> int:
	var best := -1
	var best_v := -1.0
	for i in a.weapons.size():
		var w = a.weapons[i]
		if w.type == Weapon.KNIFE or w.is_queued_for_deletion(): continue
		if no_rocket and w.type == Weapon.ROCKET: continue
		if loaded and w.mag > 0 and w.ammo <= 0 and w.reserve == 0: continue   # Z5: energy guns run dry too
		var v: float = value(w.id) * zm.ARS.power(w)
		if v > best_v: best_v = v; best = i
	return best

func _select(i: int) -> void:
	if i < 0 or i == a.slot or a._switch_t > 0.0: return
	a.weapon.cancel()
	a.zoomed = false
	a._select(i)
	a._switch_t = a.SWITCH_TIME

## No zombie to shoot: reload, put the best gun back in hand.
func _upkeep() -> void:
	if a._switch_t > 0.0: return
	var w = a.weapon
	if near_d > 5.0 and w.mag > 0 and not w.energy and w.ammo < w.mag * 0.6: w.start_reload()
	if near_d > 4.0 and not w.reloading:
		var g := _best_gun(true)
		if g >= 0 and g != a.slot: _select(g)

## How good a weapon is to a bot: its Zombies damage a second (Z7: ZombieArsenal.ZDPS, reloads
## counted); else its own, kept down for tiny magazines (they reload all the time) and up for energy
## guns (no ammo to buy).
static func value(id: String) -> float:
	if not DB.WEAPONS.has(id): return 0.0
	var d: Dictionary = DB.WEAPONS[id]
	if int(d.Type) == Weapon.KNIFE: return 0.0
	var z: float = ARS.zdps(id)
	if z > 0.0: return z
	var dps := float(d.AttrDMG) * float(d.AttrRPM) / 60.0
	var mag := int(d.AmmoCapacity)
	var k := 1.1 if mag <= 0 or mag >= 100000 else clampf(0.5 + mag / 20.0, 0.6, 1.3)
	return dps * k

# ---------------------------------------------------------------- shopping
## Z6: points it keeps for the Power Forge: from round SAVE_FROM, while none of its guns is
## upgraded, only ammo, Titan Brew and Second Wind may dip into them (the playtest: the bots drank
## every perk, never reached the Forge and were overrun at round 10 with wall guns).
func savings() -> int:
	if zm.round_no < SAVE_FROM or zm.ARS.guns(a).any(func(w): return zm.ARS.is_pap(w)): return 0
	return zm.stations.FORGE_COST + 500

## The errand worth most that it can pay for now: {kind: shop, key, pos, cost, score}, or {}.
func _plan_shop() -> Dictionary:
	var money: int = zm.purse(a)
	if money < 250: return {}
	var best := {}
	var guns: Array = zm.ARS.guns(a)
	var worst_v := INF
	var best_v := 0.0
	for w in guns:
		var v: float = value(w.id) * zm.ARS.power(w)
		worst_v = minf(worst_v, v)
		best_v = maxf(best_v, v)
	if guns.size() < zm.ARS.MAX_GUNS: worst_v = 0.0
	var st = zm.stations
	var keep := savings()
	# the barriers on the way to a Forge it cannot reach yet are part of the plan
	var keep_door := keep
	for s in st.stations:
		if s.kind == "forge" and not _reachable(s.pos): keep_door = 0
	for s in st.stations:
		if not _reachable(s.pos): continue
		var spot: Vector3 = s.pos + s.face * (0.9 if s.kind != "forge" else 1.6)
		var o := {}
		match s.kind:
			"wall":
				var w = zm.ARS.owned(a, s.id)
				if w == null:
					var v := value(s.id)
					if v > worst_v * 1.15 and money - int(s.cost) >= (keep if worst_v > 0.0 else 0):
						o = {"key": "wall:" + s.id, "cost": int(s.cost), "score": 55.0 + (v - worst_v) * 0.05}
				elif w.reserve_max > 0 and w.reserve < w.reserve_max * 0.35:
					var c: int = st.PAP_AMMO_COST if zm.ARS.is_pap(w) else int(s.cost) / 2
					if money >= c: o = {"key": "ammo:" + s.id, "cost": c, "score": 90.0}
			"perk":
				var pd: Dictionary = st.PERKS[s.id]
				var mine: Array = st.perks_of(a)
				if s.id in mine or money < int(pd.cost): continue
				if s.id != "titan" and s.id != "second_wind" and money - int(pd.cost) < keep: continue
				if s.id == "second_wind" and st._sw_bought(a) >= 1: continue
				var pref := {"titan": 80.0, "reload": 68.0, "second_wind": 62.0, "fleet": 52.0, "overclock": 50.0}
				if zm.mates() == 0: pref.second_wind = 90.0   # Z3c: alone, nobody else can pick you up
				if zm.round_no < 2: continue
				o = {"key": "perk:" + s.id, "cost": int(pd.cost), "score": float(pref.get(s.id, 40.0))}
			"forge":
				if zm.round_no < 4 or st.forge_busy > 0.0: continue
				var g := _best_gun(false)
				if g < 0: continue
				var c: int = zm.ARS.forge_cost(a.weapons[g], st.FORGE_COST)
				# Z5: the second tier from round 8, when there is plenty to spare
				if c < 0 or money < c + 500 or (zm.ARS.is_pap(a.weapons[g]) and zm.round_no < 8): continue
				if zm.ARS.pap_level(a.weapons[g]) == 2 and zm.round_no < 12: continue   # Z8: Ascending from round 12
				o = {"key": "forge", "cost": c, "score": 75.0 if c == st.FORGE_COST else 60.0, "gun": g}
		if not o.is_empty():
			o.score -= a.global_position.distance_to(spot) * 0.4   # nearer errands first
			if best.is_empty() or o.score > best.score:
				o["pos"] = spot
				best = o
	# the Mystery Box: when its guns are poor and it has points to spare
	var bx = zm.box
	if bx and bx.state == bx.IDLE and bx._box.visible and zm.round_no >= 3 and money >= bx.COST + maxi(400, keep) and best_v < BOX_BELOW:
		var bp: Vector3 = bx.pos()
		if _reachable(bp):
			var face: Vector3 = bx._box.global_basis.z
			var o := {"key": "box", "cost": bx.COST, "score": 42.0 - a.global_position.distance_to(bp) * 0.4, "pos": bp + face * 1.0}
			if best.is_empty() or o.score > best.score: best = o
	# a barrier: when it can spare the points (the squad needs room as the rounds grow)
	if zm.round_no >= 3:
		for d in zm.doors():
			if d.open or money < int(d.cost) + maxi(600, keep_door): continue
			for b in d.barriers:
				var side = null
				if zm.zone_open(b.a) and not zm.zone_open(b.b): side = b.pa
				elif zm.zone_open(b.b) and not zm.zone_open(b.a): side = b.pb
				if side == null: continue
				# the route waypoint is 3-6 m out; the barrier sells within BUY_RANGE of its field
				var to_side: Vector3 = side - b.pos
				to_side.y = 0.0
				var at: Vector3 = b.pos + to_side.normalized() * 1.6
				var o := {"key": "door:" + String(d.id), "cost": int(d.cost), "pos": at,
					"score": 40.0 + zm.round_no * 1.5 - int(d.cost) * 0.01 - a.global_position.distance_to(at) * 0.4}
				if best.is_empty() or o.score > best.score: best = o
	if best.is_empty(): return {}
	best["kind"] = "shop"
	best["t"] = 0.0
	return best

## In an open zone, so the walk there does not cross a closed barrier.
func _reachable(p: Vector3) -> bool:
	var z: String = zm.zone_at(p + Vector3.UP * 0.5)
	return z != "" and zm.zone_open(z)

func _do_shop() -> void:
	var key: String = task.key
	if task.has("gun"): _select(int(task.gun))   # the gun goes into the Forge from its hands
	if a._switch_t > 0.0 and key == "forge": return   # still drawing it
	if key.begins_with("wall:"): _hold_weakest()   # a new gun replaces the one in hand
	for o in zm.options_for(a):
		if String(o.get("key", "")) != key: continue
		if zm.buy(a, o):
			bought.append(key)
			if key == "box":
				task = {"kind": "box", "t": 0.0}
				return
		break
	task = {}
	_shop_cool = SHOP_COOL

## With both gun slots taken a bought gun replaces the one in hand (ZombieArsenal.give): the weakest
## goes in hand first.
func _hold_weakest() -> void:
	var guns: Array = zm.ARS.guns(a)
	if guns.size() < zm.ARS.MAX_GUNS: return
	var weakest := -1
	var wv := INF
	for i in a.weapons.size():
		var w = a.weapons[i]
		if w.type == Weapon.KNIFE: continue
		var v: float = value(w.id) * zm.ARS.power(w)
		if v < wv: wv = v; weakest = i
	if weakest >= 0 and weakest != a.slot:
		a.weapon.cancel()
		a._select(weakest)

## Its Mystery Box roll: takes the gun when it beats its weakest, else leaves it.
func _box_wait(delta: float) -> void:
	var bx = zm.box
	task.t = float(task.get("t", 0.0)) + delta
	if bx == null or task.t > bx.ROLL_TIME + 3.0 or (bx.state != bx.ROLLING and bx.state != bx.OFFER):
		task = {}
		return
	if bx.state != bx.OFFER or bx.buyer != a: return
	var id: String = bx.result
	var worst_v := INF
	var guns: Array = zm.ARS.guns(a)
	for w in guns: worst_v = minf(worst_v, value(w.id) * zm.ARS.power(w))
	if guns.size() < zm.ARS.MAX_GUNS: worst_v = 0.0
	if not zm.ARS.is_knife_id(id) and value(id) > worst_v:
		_hold_weakest()   # the box swaps the gun in hand
		for o in zm.options_for(a):
			if String(o.get("key", "")) == "take":
				zm.buy(a, o)
				bought.append("take:" + id)
				break
	task = {}
