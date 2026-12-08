class_name KOHMode
extends Node3D
## Offline King of the Hill. Ports the original KOHMode / KOHTower / KOHRandomPositions and the
## room-master scoring in Hola_GameUI_ForUser (ZSWWUpdatePlayerInfo / ZSWWCheckUserPosition / ZSWWExchange):
## - an actor counts once it has stayed inside the hill radius for 5 s;
## - every 5 s the team with more counted actors gets (difference x 10) points, capped at 300;
## - the tower takes the colour of the team that scored last (Down_Up animation, then qdd_b / qdd_r);
## - the hill moves to another KOH_Positions entry the first time each team reaches 50 % (150 points);
## - KOH bags (Pickup_KOHBag_<team>) fly out of the tower when a team passes a multiple of 50;
## - first team to 300 wins, otherwise the higher score when the 240 s timer ends.
## Team mapping: original group 1 = BLUE = match team 1 (the player), group 2 = RED = match team 0.
## N3 LAN: the host scores, moves the hill and throws the bags; a player's machine shows the host's
## state (net_snapshot / net_apply) and its bags (net_event); a bag pays the machine of who took it.

const TOTAL := 300                 # SetScore_KOH totalScore / win condition
const TICK := 5.0                  # m_fZSWWExchangeTimeInterval
const HOLD := 5.0                  # (networkTime - entered) / 1000 >= 5
const POINTS_PER_ACTOR := 10
const RATE := 0.5                  # KOHMode.rate
const SCORE_FOR_GIFT := 50         # KOHMode.scoreForGift
const MATCH_TIME := 240.0          # GameSetup m_fCountDownTime for DeathMatch_Team_KOH
const TOWER_BEAM_HEIGHT := 4.0     # KOHTower "Electricity" child
const ACTOR_BEAM_HEIGHT := 1.0     # Player prefab "Electricity" child
const BEAM_LENGTH := 10.0          # AutoScaleAndRotation.length in Electricity.prefab
const BEAM_COLORS := [Color(0.058823526, 0.36816138, 1.0), Color(0.99215686, 0.20392157, 0.20392157)]   # Electricity.colors
const TOWER_MATS := ["res://Assets/Material/qdd_g.material", "res://Assets/Material/qdd_b.material", "res://Assets/Material/qdd_r.material"]
## PickupItemScript: Value Gold/Crystal and KOHBagProbability from MiscConfig (PickupItemDatas)
const BAG_GOLD := 50
const BAG_CRYSTAL := 1
const BAG_PROB := {"Gold": 0.3, "Crystal": 0.2, "Voucher": 0.5}
const BAG_GRAVITY := 15.0
const BAG_Y_OFFSET := 1.0
const BAG_PICK_RADIUS := 1.2

var match_node
var cfg := {}
var radius := 15.0
var area: Node3D                   # KOH_Position (moves with the hill, carries the tower)
var tower: Node3D
var tower_mesh: MeshInstance3D
var tower_anim: AnimationPlayer
var positions: Array = []          # Node3D list, original order
var cur_index := -1
var points := [0, 0]               # by match team index (0 RED, 1 BLUE)
var state := 0                     # 0 neutral, 1 blue, 2 red
var last_status := 0               # SetScore_KOH status: -1 blue scored, 1 red scored
var changed_by_blue := 0
var changed_by_red := 0
var moved_count := 0
var bags_spawned := 0
var _elapsed := 0.0
var _tick_t := 0.0
var _entered := {}                 # actor -> elapsed time when it entered (-1 outside)
var _beams := {}                   # actor -> Node3D
var _bags := []                    # [{node, owner, vel, flying}]
var _beam_mat: ShaderMaterial
var _tower_mats := []
var net_view := false              # N3: a LAN player's machine (the host runs the hill)
var _bag_id := 0

signal scored(team: int, amount: int)
signal hill_moved()
signal bag_picked(actor, kind: String, amount: int)

func setup(p_match, map_id: String) -> bool:
	match_node = p_match
	net_view = bool(match_node.get("net_match")) and Net.is_client()
	var db = JSON.parse_string(FileAccess.get_file_as_string("res://game/data/koh_maps.json"))
	if not (db is Dictionary) or not db.has(map_id):
		push_error("No KOH data for " + map_id); return false
	cfg = db[map_id]
	radius = float(cfg.radius)
	var root: Node3D = match_node.map_root
	area = root.find_child(cfg.area, true, false)
	var pos_root := root.find_child(cfg.positions_root, true, false)
	if area == null or pos_root == null:
		push_error("KOH nodes missing in " + map_id); return false
	for n in cfg.positions:
		var p := pos_root.get_node_or_null(NodePath(n))
		if p: positions.append(p)
	if positions.is_empty(): positions.append(area)
	tower = area.find_child(cfg.tower, true, false)
	if tower:
		tower_mesh = tower.find_child("qdd", true, false) as MeshInstance3D
		if tower_mesh == null:
			for m in tower.find_children("*", "MeshInstance3D", true, false): tower_mesh = m; break
		# Unidot leaves the skinned qdd mesh without a skeleton path: bind it or it renders unskinned (lying in Z-up)
		var sk := tower.find_child("Skeleton3D", true, false)
		if tower_mesh and sk and tower_mesh.skeleton.is_empty(): tower_mesh.skeleton = tower_mesh.get_path_to(sk)
		tower_anim = _build_tower_anims()
	for p in TOWER_MATS: _tower_mats.append(load(p))
	_beam_mat = ShaderMaterial.new()
	_beam_mat.shader = load("res://game/shaders/koh_electricity.gdshader")
	_set_position(0)
	_apply_tower_state(0)
	if tower_anim: tower_anim.play("idle")
	return true

func time_limit() -> float:
	return MATCH_TIME

func center() -> Vector3:
	return area.global_position

func tower_beam_point() -> Vector3:
	return center() + Vector3.UP * TOWER_BEAM_HEIGHT

func in_zone(a: Actor) -> bool:
	return a.alive and a.global_position.distance_to(center()) < radius

## Bots: a navigable point inside the hill.
func bot_goal() -> Vector3:
	var ang := randf() * TAU
	var r := sqrt(randf()) * radius * 0.7
	var p := center() + Vector3(cos(ang) * r, 0.0, sin(ang) * r)
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) > 0:
		var q := NavigationServer3D.map_get_closest_point(map, p)
		if q.distance_to(p) < radius: p = q    # navmesh not synced yet -> keep the raw point
	return p

# ---------------------------------------------------------------- per frame (ZSWWUpdatePlayerInfo)
func _process(delta: float) -> void:
	if match_node == null or match_node.over or get_tree().paused: return
	_elapsed += delta
	for a in get_tree().get_nodes_in_group("actors"):
		_check_actor(a)
	_tick_t += delta
	if _tick_t > TICK and not net_view:
		_tick_t = 0.0
		_exchange()
	_update_beams()
	_update_bags(delta)

func _check_actor(a: Actor) -> void:
	var t: float = _entered.get(a, -1.0)
	if in_zone(a):
		if t < 0.0: t = _elapsed
		_show_beam(a, true)
	else:
		t = -1.0
		_show_beam(a, false)
	_entered[a] = t

## ZSWWExchange: count actors that held the hill for HOLD seconds and give the difference to the bigger side.
func _exchange() -> void:
	var blue := 0
	var red := 0
	for a in _entered:
		if not is_instance_valid(a): continue
		var t: float = _entered[a]
		if t > 0.0 and _elapsed - t >= HOLD:
			if a.team == 1: blue += 1
			else: red += 1
	if blue == red: return
	var new_state := 1 if blue > red else 2
	var add_blue := (blue - red) * POINTS_PER_ACTOR if blue > red else 0
	var add_red := (red - blue) * POINTS_PER_ACTOR if red > blue else 0
	var nb := mini(points[1] + add_blue, TOTAL)
	var nr := mini(points[0] + add_red, TOTAL)
	_check_rate_and_state(nb, nr, new_state)
	var gained_blue: int = nb - points[1]
	var gained_red: int = nr - points[0]
	points[1] = nb
	points[0] = nr
	last_status = -1 if gained_blue > 0 else (1 if gained_red > 0 else 0)
	if gained_blue > 0: scored.emit(1, gained_blue)
	elif gained_red > 0: scored.emit(0, gained_red)
	if nb >= TOTAL or nr >= TOTAL:
		match_node.koh_finished()

## KOHMode.CheckTeamScoreRateAndState (blue/red are the new totals, points[] still the old ones).
func _check_rate_and_state(blue: int, red: int, new_state: int) -> void:
	if state != new_state: _set_tower_state(new_state)
	var old_blue: int = points[1]
	var old_red: int = points[0]
	if blue != old_blue:
		var n := old_blue % SCORE_FOR_GIFT
		var need := (n + 1) * SCORE_FOR_GIFT
		if need < TOTAL and blue >= need: _spawn_bag(1)
	elif red != old_red:
		var n2 := old_red % SCORE_FOR_GIFT
		var need2 := (n2 + 1) * SCORE_FOR_GIFT
		if need2 < TOTAL and red >= need2: _spawn_bag(2)
	if changed_by_blue < 1 and blue * 1.0 / TOTAL >= (changed_by_blue + 1) * RATE:
		changed_by_blue += 1
		_change_position()
		return
	if changed_by_red < 1 and red * 1.0 / TOTAL >= (changed_by_red + 1) * RATE:
		changed_by_red += 1
		_change_position()

# ---------------------------------------------------------------- hill position (KOHRandomPositions)
func _set_position(index: int) -> void:
	if index >= positions.size(): return
	cur_index = index
	area.global_position = positions[index].global_position
	area.reset_physics_interpolation()   # the hill moves: a cut, not a slide across the map

func _change_position() -> void:
	var others := range(positions.size()).filter(func(i): return i != cur_index)
	if others.is_empty(): return    # single-position hill (Map011/013): nothing moves
	_move_to(others[randi() % others.size()])

func _move_to(index: int) -> void:
	_set_position(index)
	moved_count += 1
	for a in _entered: _entered[a] = -1.0
	hill_moved.emit()

# ---------------------------------------------------------------- tower (KOHTower)
func _set_tower_state(s: int) -> void:
	if state == s: return
	state = s
	if tower_anim and tower_anim.has_animation("change"):
		tower_anim.play("change")
	else:
		_on_change_finished()

func _on_change_finished() -> void:
	_apply_tower_state(state)
	if tower_anim: tower_anim.play("idle")

func _apply_tower_state(s: int) -> void:
	if tower_mesh and s < _tower_mats.size() and _tower_mats[s]:
		tower_mesh.material_override = _tower_mats[s]

## The legacy Unity Animation clips (Idle_4 / Down_Up) target the tower bones by transform path;
## retarget them onto the converted Skeleton3D.
func _build_tower_anims() -> AnimationPlayer:
	var sk := tower.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk == null: return null
	var ap := AnimationPlayer.new()
	ap.name = "KOHTowerAnim"
	tower.add_child(ap)
	ap.root_node = ap.get_path_to(tower)
	var lib := AnimationLibrary.new()
	for pair in [["idle", "res://Assets/AnimationClip/Idle_4.anim", true], ["change", "res://Assets/AnimationClip/Down_Up.anim", false]]:
		var src := LegacyAnim.clip(String(pair[1]).get_file().get_basename())   # G18: real length (Down_Up 3 s)
		if src == null: continue
		var anim := src.duplicate(true) as Animation
		for i in anim.get_track_count():
			var path := String(anim.track_get_path(i))
			var bone := path.get_slice(":", 0).get_file()
			anim.track_set_path(i, NodePath("%s:%s" % [tower.get_path_to(sk), bone]))
		anim.loop_mode = Animation.LOOP_LINEAR if pair[2] else Animation.LOOP_NONE
		lib.add_animation(pair[0], anim)
	ap.add_animation_library("", lib)
	ap.animation_finished.connect(func(n): if n == "change": _on_change_finished())
	return ap

# ---------------------------------------------------------------- electricity (Electricity.prefab)
func _show_beam(a: Actor, on: bool) -> void:
	var b: Node3D = _beams.get(a)
	if not on:
		if b: b.visible = false
		return
	if b == null:
		var ps := load("res://Assets/GameObject/Electricity.prefab.scn") as PackedScene
		b = ps.instantiate() if ps else Node3D.new()
		var mat := _beam_mat.duplicate() as ShaderMaterial
		mat.set_shader_parameter("color", BEAM_COLORS[0] if a.team == 1 else BEAM_COLORS[1])
		for m in b.find_children("*", "MeshInstance3D", true, false):
			m.material_override = mat
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(b)
		_beams[a] = b
	b.visible = true

## AutoScaleAndRotation: stretch the arc (BEAM_LENGTH long on +X) from the tower to the actor.
func _update_beams() -> void:
	for a in _beams.keys():
		var b: Node3D = _beams[a]
		if not is_instance_valid(a):
			b.queue_free(); _beams.erase(a); continue
		if not b.visible: continue
		var from := tower_beam_point()
		var to: Vector3 = a.get_global_transform_interpolated().origin + Vector3.UP * ACTOR_BEAM_HEIGHT   # where it is drawn
		var v := to - from
		var dist := v.length()
		if dist < 0.01: continue
		var x := v / dist
		var up := Vector3.UP if absf(x.dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
		var z := x.cross(up).normalized()
		var y := z.cross(x).normalized()
		b.global_transform = Transform3D(Basis(x * (dist / BEAM_LENGTH), y, z), from)

# ---------------------------------------------------------------- KOH bags (PickupItemScript.KOHBag)
func _spawn_bag(owner: int, dist := -1.0, ang_deg := -1, id := -1) -> void:
	if id < 0:
		_bag_id += 1
		id = _bag_id
	var ps := load("res://Assets/Resources/misc/Pickup_KOHBag_%d.prefab.scn" % owner) as PackedScene
	if ps == null: return
	var n: Node3D = ps.instantiate()
	# G24: the bag's own Animation plays PickupItemSwing automatically: one turn a second about its
	# axis, written over the root rotation every frame (so PickupItemScript's 45 deg/s Rotate in
	# FixedUpdate never shows), in flight and on the ground.
	LegacyAnim.dress(n, "misc/Pickup_KOHBag_%d" % owner)
	add_child(n)
	LegacyAnim.restart(n)
	if n is RigidBody3D: n.freeze = true                      # moved by the original fly code below
	for body in n.find_children("*", "CollisionObject3D", true, false) + [n]:
		if body is CollisionObject3D: body.collision_layer = 0; body.collision_mask = 0   # picked up by distance
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		mi.layers = 1                                            # Unity layer kept by Unidot is outside the camera mask
	var start := tower_beam_point()
	n.global_position = start
	n.rotation_degrees = Vector3(-90, 0, 0)
	# SetKOHBagFly(position, 3, radius, 4)
	var k := 0.5
	if dist < 0.0: dist = randf_range(3.0, radius)
	if ang_deg < 0: ang_deg = randi() % 360
	var ang := deg_to_rad(float(ang_deg))
	_send("koh_bag", [owner, dist, ang_deg, id])
	var t := sqrt(2.0 * (k * dist + 4.0) / BAG_GRAVITY)
	var vel := Basis(Vector3.UP, ang) * Vector3.FORWARD * dist / t + Vector3.UP * k * dist / t
	_bags.append({"node": n, "owner": owner, "vel": vel, "flying": true, "id": id})
	bags_spawned += 1
	Sfx.play3d(self, "sfx_presentbag", start, -4.0)

## Original: one ground ray under the throw point (bags land at the hill's floor level). Cast from just
## above the hill floor so walls, the tower and roofs near the hill never catch a bag.
func _ground_y(p: Vector3) -> float:
	var top := Vector3(p.x, center().y + 1.5, p.z)
	var q := PhysicsRayQueryParameters3D.create(top, top + Vector3.DOWN * 100.0, 1 | 4)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position.y if not hit.is_empty() else -INF

func _update_bags(delta: float) -> void:
	for bag in _bags.duplicate():
		var n: Node3D = bag.node
		if not is_instance_valid(n):
			_bags.erase(bag); continue
		if bag.flying:
			n.global_position += bag.vel * delta
			bag.vel += Vector3.DOWN * BAG_GRAVITY * delta
			var gy := _ground_y(n.global_position)
			if bag.vel.y < 0.0 and n.global_position.y < gy + BAG_Y_OFFSET:
				n.global_position.y = gy + BAG_Y_OFFSET
				bag.flying = false
			elif n.global_position.y < match_node.kill_y:
				n.queue_free(); _bags.erase(bag)
			continue
		if net_view: continue   # the host says who took it
		var team := 1 if bag.owner == 1 else 0
		for a in get_tree().get_nodes_in_group("actors"):
			if a.alive and a.team == team and a.global_position.distance_to(n.global_position - Vector3.UP * BAG_Y_OFFSET) < BAG_PICK_RADIUS + 0.6:
				_pick_bag(a, bag)
				break

## PickupItemScript.MakeBonus: KOHBagProbability rolls Gold / Crystal / Voucher.
## Vouchers only bought lottery spins on the online server; offline they are paid as gold (assumption).
func _pick_bag(a: Actor, bag: Dictionary) -> void:
	_bags.erase(bag)
	bag.node.queue_free()
	_send("koh_pick", [int(bag.id), a.net_index])
	if a.is_player: _reward(a)

## The bag pays the one who took it, on his own machine.
func _reward(a: Actor) -> void:
	var r := randf()
	var kind := "Gold"
	var acc := 0.0
	for key in ["Gold", "Crystal", "Voucher"]:
		acc += BAG_PROB[key]
		if r < acc: kind = key; break
	var amount := BAG_CRYSTAL if kind == "Crystal" else BAG_GOLD
	Profile.add_pickup("crystal" if kind == "Crystal" else "gold", amount)
	Sfx.play2d(self, "sfx_presentbag", -2.0)
	bag_picked.emit(a, kind, amount)

func bag_count() -> int:
	return _bags.size()

# ---------------------------------------------------------------- N3 LAN
func _send(kind: String, d: Array) -> void:
	if match_node.get("net_match") and Net.is_host(): Net.send_event(kind, d)

## Host: the hill as the players' machines show it (NetSync snapshot, element 4).
func net_snapshot() -> Array:
	return [points[0], points[1], state, cur_index, last_status]

## A player's machine: the host's hill.
func net_apply(d: Array) -> void:
	if d.size() < 5: return
	var red := int(d[0])
	var blue := int(d[1])
	last_status = int(d[4])
	if blue > points[1]: scored.emit(1, blue - points[1])
	elif red > points[0]: scored.emit(0, red - points[0])
	points = [red, blue]
	if int(d[3]) != cur_index and int(d[3]) >= 0: _move_to(int(d[3]))
	if int(d[2]) != state: _set_tower_state(int(d[2]))

func net_event(kind: String, d: Array) -> void:
	match kind:
		"koh_bag":
			_spawn_bag(int(d[0]), float(d[1]), int(d[2]), int(d[3]))
		"koh_pick":
			for bag in _bags:
				if int(bag.id) != int(d[0]): continue
				_bags.erase(bag)
				if is_instance_valid(bag.node): bag.node.queue_free()
				var a = match_node.net.actor(int(d[1])) if match_node.net else null
				if a != null and a.is_player: _reward(a)
				return

func net_request(_a, _kind: String, _d: Array) -> void:
	pass
