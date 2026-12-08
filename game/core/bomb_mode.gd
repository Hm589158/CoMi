class_name BombMode
extends Node3D
## Offline "Drop the Bomb" (DeathMatch_Team_BOMB). Ports Bomb / BombState* / BombExplode / Stronghold
## and the BOMB rules of GameSetup and Hola_GameUI_ForUser:
## - the bomb waits at BombBornPos; any actor that touches it (trigger radius 0.9) picks it up;
## - carried, it floats beside the carrier, opens (Open 1.8 s, then Open_idle) and shoots the nearest
##   enemy within 30 m every 0.25 s for BombMode_BombDamage (58);
## - the carrier dies -> the bomb drops where it is and returns to its base after 12 s
##   (anyone may pick it up meanwhile);
## - the bomb touches the enemy Stronghold (trigger radius from the scene) -> +1 for the carrier's team,
##   a 1.5 s countdown over the bomb, the carrier is sent back to a spawn point, 7 explosions run over
##   the base 0.3 s apart, then the bomb waits at its base behind a shield for the rest of 8 s;
## - first team to 3 wins (BOMBMode.VICTORY_SCORE), otherwise the higher score when the 240 s run out.
## Team mapping as in KOH: original group 1 = BLUE = match team 1, group 2 = RED = match team 0.
## N3 LAN: the host runs the bomb (pick-ups, drops, scores, its shots and their damage); a player's
## machine plays each change the host sends (net_event) and keeps the score and timers of the
## snapshots (net_apply). The scorer's reward and his trip back to a spawn point happen on his machine.

enum {IDLE, CARRIED, DROPPED, EXPLODING}

const VICTORY_SCORE := 3           # BOMBMode.VICTORY_SCORE
const MATCH_TIME := 240.0          # GameSetup m_fCountDownTime for DeathMatch_Team_BOMB
const ATTACK_RADIUS := 30.0        # Bomb.m_Radius
const ATTACK_INTERVAL := 0.25      # Bomb.m_AttackInterval
const BOMB_DAMAGE := 58.0          # MiscConfig BombModeBuff BombDamage
const BULLET_SPEED := 20.0         # ShootBullet: WeaponBulletScript.Speed
const DROP_RESET := 12.0           # BombStateDropOut.resetTime
const EXPLODE_WAIT := 8.0          # BombStateExplode.waittingTime
const COUNTDOWN := 1.5             # BombStateExplode.countdownTime
const EXPLOSIONS := 7              # Stronghold.bombExplode.Explode(1.5, 7, 0.3)
const EXPLOSION_GAP := 0.3
const OPEN_TIME := 1.8             # DoPlayOpenAnim: CanAttack after 1.8 s
const CLOSE_TIME := 1.5            # DoPlayIdleAnim: Close, then Idle
const TRANSFER_DELAY := 1.5        # Player.TransferToSpawnPoint(1.5, 0.2)
const TRANSFER_TIME := 0.2
## BombStatePickup.OnUpdate: Owner.TransformPoint(1.6, 1.4, -2.1). The port mirrors Unity's X axis and
## its actors face -Z, so the same spot (beside and behind the carrier) is (-1.6, 1.4, 2.1).
const CARRY_OFFSET := Vector3(-1.6, 1.4, 2.1)
## The original Player CharacterController (Player.prefab: radius 0.6, height 2.1, centre 1.05 m up):
## the bomb is touched when its trigger sphere overlaps that capsule, as with Unity's trigger events.
## (The port's own movement capsule is slimmer, 0.38 x 1.45, for its trimesh floors.)
const ACTOR_RADIUS := 0.6
const ACTOR_HEIGHT := 2.1
## MiscConfig BombModeBuff Reward="0:200;2:3": 200 gold and 3 vouchers for the scorer. Vouchers bought
## lottery spins on the online server; offline each is paid as 50 gold, like the KOH bags (assumption).
const REWARD_GOLD := 200
const REWARD_VOUCHERS := 3
const VOUCHER_GOLD := 50
const WID := "bomb"

var match_node
var cfg := {}
var bomb: Node3D
var born: Node3D
var shield_point: Node3D
var holds := []                    # [{node, team, radius, points}]
var bomb_radius := 0.9
var points := [0, 0]               # by match team index (0 RED, 1 BLUE)
var state := IDLE
var carrier: Actor = null
var last_scorer: Actor = null
var wait_left := 0.0               # IDLE: shield time left (0 = can be picked up)
var drop_left := 0.0
var can_attack := false
var _attack_t := 0.0
var _anim: AnimationPlayer
var _anim_t := 0.0                 # time left in a one-shot animation (Open / Close)
var _anim_next := ""
var _beam: Node3D
var _effect: Node3D
var _shield: Node3D
var _name: Label3D
var _explode_t := 0.0
var _explode_hold: Dictionary = {}
var _explode_left := 0
var _explode_seq: Array = []       # BombExplode.RandomPoints(count): the points in burst order
var _explode_gap := 0.0
var _countdown := 0.0
var _fire_sk: Skeleton3D
var _fire_bone := -1
var net_view := false              # N3: a LAN player's machine (the host runs the bomb)

signal scored(team: int, scorer)
signal state_changed()
signal wait_started(seconds: float)

func setup(p_match, map_id: String) -> bool:
	match_node = p_match
	net_view = bool(match_node.get("net_match")) and Net.is_client()
	var db = JSON.parse_string(FileAccess.get_file_as_string("res://game/data/bomb_maps.json"))
	if not (db is Dictionary) or not db.has(map_id):
		push_error("No BOMB data for " + map_id); return false
	cfg = db[map_id]
	var root: Node3D = match_node.map_root
	bomb = root.get_node_or_null(NodePath(cfg.bomb)) as Node3D
	born = root.get_node_or_null(NodePath(cfg.born)) as Node3D
	shield_point = root.get_node_or_null(NodePath(cfg.shield_point)) as Node3D
	if bomb == null or born == null:
		push_error("BOMB nodes missing in " + map_id); return false
	bomb_radius = float(cfg.get("bomb_radius", 0.9))
	for h in cfg.strongholds:
		var n := root.get_node_or_null(NodePath(h.path)) as Node3D
		if n == null: continue
		var pts := []
		for p in h.explode_points:
			var q := root.get_node_or_null(NodePath(p))
			if q: pts.append(q)
		holds.append({"node": n, "team": 1 if int(h.group) == 1 else 0, "radius": float(h.radius), "points": pts})
	if holds.size() < 2:
		push_error("BOMB strongholds missing in " + map_id); return false
	# the scene's trigger sphere is replaced by distance tests; keep it from catching anything
	for a in bomb.find_children("*", "Area3D", true, false):
		a.monitoring = false; a.monitorable = false
	# Unidot leaves the bomb's skinned meshes without a skeleton path (as with the KOH tower):
	# bind each to the Skeleton3D it sits under, or it renders unskinned and out of place
	for mi in bomb.find_children("*", "MeshInstance3D", true, false):
		if mi.skeleton.is_empty() and mi.get_parent() is Skeleton3D: mi.skeleton = mi.get_path_to(mi.get_parent())
	var sk := bomb.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk and sk.find_bone("Inside") >= 0:
		_fire_sk = sk; _fire_bone = sk.find_bone("Inside")
	_anim = _build_anims()
	_name = Label3D.new()
	_name.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name.fixed_size = true
	_name.pixel_size = 0.002
	_name.font_size = 40
	_name.outline_size = 10
	_name.modulate = Color.RED
	_name.no_depth_test = true
	_name.visible = false
	add_child(_name)
	_idle(0.0)
	return true

func time_limit() -> float:
	return MATCH_TIME

func base_of(team: int) -> Node3D:
	for h in holds:
		if h.team == team: return h.node
	return null

func carrier_team() -> int:
	return carrier.team if carrier != null else -1

func pickable() -> bool:
	return (state == IDLE and wait_left <= 0.0) or state == DROPPED

# ---------------------------------------------------------------- states
## Bomb.Idle / BombStateIdle: back at its base; with `wait` > 0 it sits behind a shield first.
func _idle(wait: float) -> void:
	_send("bomb", ["idle", wait])
	_release_carrier()
	state = IDLE
	bomb.global_position = born.global_position
	bomb.reset_physics_interpolation()   # back at its base: a cut, not a slide
	_play_idle_anim()
	_name.visible = false
	can_attack = false
	wait_left = maxf(0.0, wait)
	if wait_left > 0.0:
		_create_shield()
		wait_started.emit(wait_left)
	else:
		_destroy_shield()
	state_changed.emit()

## Bomb.Pickuped / BombStatePickup
func _pickup(a: Actor) -> void:
	_send("bomb", ["pick", a.net_index])
	_release_carrier()
	carrier = a
	state = CARRIED
	_destroy_shield()
	_play_open_anim()
	Sfx.play3d(self, "sfx_presentbag", bomb.global_position, -2.0)
	state_changed.emit()

## Bomb.HandlePlayerDeadEvent / BombStateDropOut
func _drop() -> void:
	_send("bomb", ["drop", bomb.global_position])
	_release_carrier()
	state = DROPPED
	drop_left = DROP_RESET
	_destroy_shield()
	_play_idle_anim()
	can_attack = false
	state_changed.emit()

## Bomb.Explode / BombStateExplode
func _explode(hold: Dictionary, seq := []) -> void:
	var a := carrier
	last_scorer = a
	if seq.is_empty(): seq = random_points(hold.points, EXPLOSIONS)
	if not net_view and _sending():
		var ids := []
		for q in seq: ids.append(hold.points.find(q))
		Net.send_event("bomb", ["explode", holds.find(hold), ids, a.net_index, points[a.team] + 1])
	points[a.team] += 1
	if a.is_player: _make_bonus()
	_release_carrier()
	state = EXPLODING
	can_attack = false
	_destroy_shield()
	bomb.global_position = hold.node.global_position + Vector3.UP
	bomb.reset_physics_interpolation()
	_countdown = COUNTDOWN
	_name.text = str(ceili(COUNTDOWN * 2.0))
	_name.visible = true
	_explode_hold = hold
	_explode_t = 0.0
	_explode_left = EXPLOSIONS
	_explode_seq = seq
	_explode_gap = COUNTDOWN   # Explode(1.5, ...): first burst after the countdown
	_transfer(a)
	scored.emit(a.team, a)
	state_changed.emit()
	if points[a.team] >= VICTORY_SCORE and not net_view and match_node.has_method("bomb_finished"):
		match_node.bomb_finished()

func _release_carrier() -> void:
	carrier = null

## Bomb.MakeBonus: the scorer's own reward.
func _make_bonus() -> void:
	Profile.add_pickup("gold", REWARD_GOLD + REWARD_VOUCHERS * VOUCHER_GOLD)

## Player.TransferToSpawnPoint(1.5, 0.2): the scorer is moved to one of his team's spawn points.
func _transfer(a: Actor) -> void:
	if a.net_puppet: return   # N3: another machine moves this fighter; his own machine sends him back
	var life: int = a._life_id
	get_tree().create_timer(TRANSFER_DELAY + TRANSFER_TIME, false).timeout.connect(func():
		if not is_instance_valid(a) or not a.alive or a._life_id != life or match_node.over: return
		var pts: Array = match_node.spawns[a.team]
		if pts.is_empty(): return
		var p: Node3D = pts[randi() % pts.size()]
		a.global_position = p.global_position + Vector3.UP * 0.5
		a.velocity = Vector3.ZERO
		a.reset_physics_interpolation())

# ---------------------------------------------------------------- per frame
func _physics_process(delta: float) -> void:
	if match_node == null or match_node.over: return
	_update_anim(delta)
	if net_view:
		_view_process(delta)
		return
	match state:
		IDLE:
			if wait_left > 0.0:
				wait_left -= delta
				if wait_left <= 0.0:
					wait_left = 0.0
					_destroy_shield()
					state_changed.emit()
			else:
				_try_pickup()
		DROPPED:
			drop_left -= delta
			if drop_left <= 0.0 or bomb.global_position.y < match_node.kill_y:
				_idle(0.0)
			else:
				_try_pickup()
		CARRIED:
			if carrier == null or not is_instance_valid(carrier) or not carrier.alive:
				_drop(); return
			bomb.global_position = carrier.global_transform * CARRY_OFFSET
			_attack_update(delta)
			for h in holds:
				if h.team != carrier.team and bomb.global_position.distance_to(h.node.global_position) < h.radius + bomb_radius:
					_explode(h); return
		EXPLODING:
			_update_explosion(delta)
	if _beam and _beam.visible: _beam.global_position = bomb.global_position
	_name.global_position = bomb.global_position + Vector3.UP * 1.6

func _try_pickup() -> void:
	for a in get_tree().get_nodes_in_group("actors"):
		if a.alive and touches(a):
			_pickup(a); return

## Sphere (bomb trigger) vs capsule (actor) overlap.
func touches(a: Actor) -> bool:
	var base: Vector3 = a.global_position
	var lo := base + Vector3.UP * ACTOR_RADIUS
	var hi := base + Vector3.UP * (ACTOR_HEIGHT - ACTOR_RADIUS)
	var p := bomb.global_position
	var q := lo + Vector3.UP * clampf(p.y - lo.y, 0.0, hi.y - lo.y)
	return p.distance_to(q) < bomb_radius + ACTOR_RADIUS

## Actors dying while carrying: called from the match as soon as the death happens.
func on_actor_died(a: Actor) -> void:
	if state == CARRIED and a == carrier: _drop()

func _update_explosion(delta: float) -> void:
	if _countdown > 0.0:
		_countdown = maxf(0.0, _countdown - delta)
		_name.text = str(ceili(_countdown * 2.0))   # SetName(CeilToInt(timer * 2))
	_explode_gap -= delta
	if _explode_gap > 0.0: return
	if _explode_left > 0:
		var i := EXPLOSIONS - _explode_left
		var p: Vector3 = (_explode_seq[i] as Node3D).global_position if i < _explode_seq.size() else bomb.global_position
		if UnityFX.hit(get_parent(), "Weapon_005_BulletHitParticle", p) == null: FX.explosion(get_parent(), p, 2.0)
		Sfx.play3d(self, "Weap_explo_med", p, -2.0, 80.0)
		_explode_left -= 1
		_explode_gap += EXPLOSION_GAP   # keep the overshoot: bursts stay 0.3 s apart
		return
	if net_view: return   # the host sends the bomb back to its base
	# callback: Idle(min(8 + (start - now), 8)) -> what is left of the 8 s since the bomb went off
	_idle(EXPLODE_WAIT - (COUNTDOWN + EXPLOSIONS * EXPLOSION_GAP))

## BombExplode.RandomPoints: draw without replacement; when the list runs out it is refilled with every
## point except the one just used.
static func random_points(points: Array, count: int) -> Array:
	var out := []
	if points.is_empty(): return out
	var pool := points.duplicate()
	while count > 0:
		var k := randi() % pool.size()
		out.append(pool[k])
		pool.remove_at(k)
		if pool.is_empty():
			pool = points.duplicate()
			if pool.size() > 1: pool.erase(out[out.size() - 1])
		count -= 1
	return out

# ---------------------------------------------------------------- attack (Bomb.BombAttackUpdate)
func _attack_update(delta: float) -> void:
	if not can_attack: return
	_attack_t -= delta
	if _attack_t > 0.0: return
	var t := _find_target()
	if t == null: return
	_attack_t = ATTACK_INTERVAL
	_shoot(t)

## FindNextTarget: the closest living enemy of the carrier within 30 m of the bomb.
func _find_target() -> Actor:
	var best: Actor = null
	var best_d := ATTACK_RADIUS * ATTACK_RADIUS
	for a in get_tree().get_nodes_in_group("actors"):
		if not a.alive or a.team == carrier.team: continue
		var d := bomb.global_position.distance_squared_to(a.global_position)
		if d < best_d: best = a; best_d = d
	return best

func fire_point() -> Vector3:
	if _fire_sk and _fire_bone >= 0:
		return (_fire_sk.global_transform * _fire_sk.get_bone_global_pose(_fire_bone)).origin
	return bomb.global_position

## ShootBullet: a Bomb_Bullet flies at the target's chest; one ray decides what it hits.
func _shoot(t: Actor) -> void:
	var from := fire_point()
	var to := t.global_position + Vector3.UP
	var dir := (to - from).normalized()
	var ex: Array[RID] = SkillItem.friendly_rids(get_tree(), carrier.team)
	ex.append_array(carrier.shot_exclude())
	var hit := Weapon.cast(self, from, from + dir * 100.0, ex, carrier.team)
	var end := from + dir * 100.0
	if hit:
		end = hit.position
		var c = hit.collider
		var it := SkillItem.from_hit(c)
		if c is Actor: c.take_damage(BOMB_DAMAGE, carrier, false, WID)
		elif it: it.take_damage(BOMB_DAMAGE, carrier, false, WID)
		UnityFX.hit(get_parent(), "Bomb_BulletHitParticle", end)
	_send("bomb", ["shot", from, end, hit != null])
	_shot_fx(from, end)

func _shot_fx(from: Vector3, end: Vector3) -> void:
	if UnityFX.bullet(get_parent(), "Bomb_Bullet", from, end, BULLET_SPEED) == null:
		FX.tracer(get_parent(), from, end, Color(1.0, 0.5, 0.2, 0.9))
	Sfx.play3d(self, "skill_turret_fire", from, -8.0, 50.0)

# ---------------------------------------------------------------- looks
## Bomb.PlayIdleAnim: Close (if it was open), then Idle; the beam marks it, the open effect goes.
func _play_idle_anim() -> void:
	_set_effect(false)
	_set_beam(true)
	if _anim == null: return
	if _anim.current_animation in ["open", "open_idle"]:
		_anim.play("close"); _anim_t = CLOSE_TIME; _anim_next = "idle"
	elif _anim.current_animation != "close":
		_anim.play("idle"); _anim_next = ""

## Bomb.PlayOpenAnim: Open, its effect on, the beam off; it may shoot after 1.8 s.
func _play_open_anim() -> void:
	_set_effect(true)
	_set_beam(false)
	can_attack = false
	_attack_t = 0.0
	if _anim: _anim.play("open")
	_anim_t = OPEN_TIME; _anim_next = "open_idle"

func _update_anim(delta: float) -> void:
	if _anim_t <= 0.0: return
	_anim_t -= delta
	if _anim_t > 0.0: return
	if _anim_next == "open_idle":
		if state == CARRIED: can_attack = true
		if _anim and state == CARRIED: _anim.play("open_idle")
	elif _anim_next == "idle" and _anim:
		_anim.play("idle")
	_anim_next = ""

func _set_beam(on: bool) -> void:
	if on and _beam == null:
		_beam = UnityFX.create("misc/Bomb_Beam")
		if _beam:
			_beam.auto_free = false; _beam.owner_life = -1.0
			add_child(_beam); _beam.play()
	if _beam:
		_beam.visible = on
		_beam.global_position = bomb.global_position

func _set_effect(on: bool) -> void:
	if on and _effect == null:
		_effect = UnityFX.create("misc/Bomb_Effect")
		if _effect:
			_effect.auto_free = false; _effect.owner_life = -1.0
			bomb.add_child(_effect); _effect.play()
	if _effect: _effect.visible = on

func _create_shield() -> void:
	if _shield != null or shield_point == null: return
	_shield = UnityFX.create("misc/Energy_shield")
	if _shield:
		_shield.auto_free = false; _shield.owner_life = -1.0
		add_child(_shield)
		_shield.global_transform = shield_point.global_transform
		_shield.play()

func _destroy_shield() -> void:
	if _shield == null: return
	var xf := _shield.global_transform
	_shield.queue_free()
	_shield = null
	UnityFX.spawn(get_parent(), "misc/Energy_shield_Disappear", xf)

## The bomb's legacy Animation clips (Idle_5, Open, Open_idle, Close) target nodes under "All";
## their bones live in three Skeleton3Ds, so each track is retargeted to the skeleton that has the bone.
func _build_anims() -> AnimationPlayer:
	var model := bomb.find_child("zhadan", false, false) as Node3D
	if model == null: return null
	var bone_of := {}
	for sk in model.find_children("*", "Skeleton3D", true, false):
		for b in sk.get_bone_count(): bone_of[sk.get_bone_name(b)] = "%s:%s" % [model.get_path_to(sk), sk.get_bone_name(b)]
	var ap := AnimationPlayer.new()
	ap.name = "BombAnim"
	model.add_child(ap)
	ap.root_node = ap.get_path_to(model)
	var lib := AnimationLibrary.new()
	for pair in [["idle", "Idle_5", true], ["open", "Open", false], ["open_idle", "Open_idle", true], ["close", "Close", false]]:
		var src := LegacyAnim.clip(pair[1])   # G18: real length (Open 2 s, Open_idle 4 s, Close 1.5 s)
		if src == null: continue
		var anim := src.duplicate(true) as Animation
		for i in anim.get_track_count():
			var path := String(anim.track_get_path(i))
			var leaf := path.get_file()
			if bone_of.has(leaf): anim.track_set_path(i, NodePath(bone_of[leaf]))
		anim.loop_mode = Animation.LOOP_LINEAR if pair[2] else Animation.LOOP_NONE
		lib.add_animation(pair[0], anim)
	ap.add_animation_library("", lib)
	return ap

# ---------------------------------------------------------------- bots
## Offline stand-in for the human players' objective play (assumption): where a bot should go.
## Carrier -> enemy base; free bomb -> the bomb; someone else carries it -> to him (to escort a
## team-mate, to hunt an enemy); while it goes off -> back to the bomb's base.
func bot_goal(a: Actor) -> Variant:
	match state:
		CARRIED:
			if carrier == a:
				var h := base_of(1 - a.team)
				return h.global_position if h else null
			return carrier.global_position
		DROPPED:
			return bomb.global_position
		IDLE, EXPLODING:
			return born.global_position
	return null

## The bot of each team nearest to a free (or soon free) bomb keeps running for it even in a fight.
func is_runner(a: Actor) -> bool:
	if not (state == IDLE or state == DROPPED): return false
	var target: Vector3 = bomb.global_position
	var mine := a.global_position.distance_squared_to(target)
	for o in get_tree().get_nodes_in_group("actors"):
		if o != a and o.alive and not o.is_player and o.team == a.team and o.global_position.distance_squared_to(target) < mine:
			return false
	return true

# ---------------------------------------------------------------- N3 LAN
func _sending() -> bool:
	return bool(match_node.get("net_match")) and Net.is_host()

func _send(kind: String, d: Array) -> void:
	if not net_view and _sending(): Net.send_event(kind, d)

## A player's machine: the bomb follows its carrier and the explosions play; every change of state
## comes from the host.
func _view_process(delta: float) -> void:
	match state:
		IDLE:
			if wait_left > 0.0:
				wait_left = maxf(0.0, wait_left - delta)
				if wait_left <= 0.0:
					_destroy_shield()
					state_changed.emit()
		DROPPED:
			drop_left = maxf(0.0, drop_left - delta)
		CARRIED:
			if carrier != null and is_instance_valid(carrier):
				bomb.global_position = carrier.get_global_transform_interpolated() * CARRY_OFFSET
		EXPLODING:
			_update_explosion(delta)
	if _beam and _beam.visible: _beam.global_position = bomb.global_position
	_name.global_position = bomb.global_position + Vector3.UP * 1.6

## Host: [state, carrier, red, blue, wait left, drop left, where it lies]
func net_snapshot() -> Array:
	return [state, carrier.net_index if carrier != null and is_instance_valid(carrier) else -1, points[0], points[1],
		wait_left, drop_left, bomb.global_position]

func net_apply(d: Array) -> void:
	if d.size() < 7: return
	points = [int(d[2]), int(d[3])]
	if state == IDLE and int(d[0]) == IDLE: wait_left = float(d[4])
	if state == DROPPED and int(d[0]) == DROPPED:
		drop_left = float(d[5])
		bomb.global_position = d[6]

## N6 host: the bomb as it stands, for a player who comes back mid-match.
func net_catchup() -> Array:
	return [state, carrier.net_index if carrier != null and is_instance_valid(carrier) else -1, bomb.global_position,
		wait_left, drop_left]

## N6, a player who comes back: the bomb where the host has it.
func net_catchup_apply(d: Array) -> void:
	if d.size() < 5: return
	match int(d[0]):
		IDLE: _idle(float(d[3]))
		CARRIED:
			var a = match_node.net.actor(int(d[1])) if match_node.net else null
			if a: _pickup(a)
		DROPPED:
			_drop()
			bomb.global_position = d[2]
			bomb.reset_physics_interpolation()
			drop_left = float(d[4])

func net_event(kind: String, d: Array) -> void:
	if kind != "bomb" or d.is_empty(): return
	var net = match_node.net
	match str(d[0]):
		"idle":
			_idle(float(d[1]))
		"pick":
			var a = net.actor(int(d[1])) if net else null
			if a: _pickup(a)
		"drop":
			_drop()
			bomb.global_position = d[1]
			bomb.reset_physics_interpolation()
		"explode":
			var hold: Dictionary = holds[clampi(int(d[1]), 0, holds.size() - 1)]
			var a = net.actor(int(d[3])) if net else null
			if a == null: return
			var seq := []
			for i in d[2]:
				if int(i) >= 0 and int(i) < hold.points.size(): seq.append(hold.points[int(i)])
			carrier = a
			points[a.team] = int(d[4]) - 1   # _explode counts this one
			_explode(hold, seq)
		"shot":
			if bool(d[3]): UnityFX.hit(get_parent(), "Bomb_BulletHitParticle", d[2])
			_shot_fx(d[1], d[2])

func net_request(_a, _kind: String, _d: Array) -> void:
	pass
