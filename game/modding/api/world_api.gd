class_name WorldAPI
extends RefCounted
## api.world: the match in progress and its map. Nodes a mod adds to the world should go through
## ctx.add_node(node, api.world.root()) so they are freed when the mod shuts down.

## The match node (game/match.gd) or null outside a match.
func current_match() -> Node:
	var sc := Mods.get_tree().current_scene
	if sc and sc.has_method("objective") and sc.get("map_root") != null: return sc
	for n in Mods.get_tree().root.get_children():   # built under the loading screen
		if n.has_method("objective") and n.get("map_root") != null: return n
	return null

func in_match() -> bool: return current_match() != null
## The node to add world objects to (the match), or null.
func root() -> Node3D: return current_match() as Node3D
func map_id() -> String: return str(Game.settings.get("map", ""))
func mode() -> String: return str(Game.settings.get("mode", ""))
## [team 0, team 1] points.
func score() -> Array:
	var m := current_match()
	return m.score.duplicate() if m else [0, 0]
func time_left() -> float:
	var m := current_match()
	return float(m.time_left) if m else 0.0
## Spawn points (Node3D) of a team.
func spawn_points(team: int) -> Array:
	var m := current_match()
	return (m.spawns[team] as Array).duplicate() if m and team in [0, 1] else []
## Map ids of a mode kind ("tdm", "koh", "bomb").
func maps(kind := "tdm") -> Array: return GameRegistries.map_list(kind)

## The mode's registry entry (a copy): name, controller, bots, time_limit, kill_limit, respawn, ...
func mode_entry() -> Dictionary:
	var m := current_match()
	return (m.mode_entry as Dictionary).duplicate(true) if m else {}
## The map's own controller (the "script" of its "maps" entry), or null.
func map_controller() -> Object:
	var m := current_match()
	return m.map_controller if m else null
## Whether the match has no time limit (the clock counts up).
func timeless() -> bool:
	var m := current_match()
	return m != null and m.timeless
func set_time_left(seconds: float) -> void:
	var m := current_match()
	if m and not m.timeless: m.time_left = maxf(0.0, seconds)
## Adds points to a side's score (the match ends at its kill limit as usual).
func add_score(team: int, points: int) -> void:
	var m := current_match()
	if m and team in [0, 1] and not m.over: m.score[team] = maxi(0, int(m.score[team]) + points)
## Ends the match now; `won` for the player's side. Rewards and the end screen follow.
func end_match(won: bool) -> void:
	var m := current_match()
	if m: m.end_by_mod(won)
func is_over() -> bool:
	var m := current_match()
	return m == null or m.over

## Puts a world object in the match: an "entities" id or a Node3D, at `pos` (yaw radians). The
## object is freed with the match, or with the mod when `ctx` is given; its setup(match, params) runs
## once it is placed. Null outside a match.
func spawn_entity(what: Variant, pos: Vector3, yaw := 0.0, ctx: ModContext = null, params := {}) -> Node3D:
	var m := current_match()
	if m == null: return null
	var n: Node3D = Entities.make(str(what)) if what is String else what as Node3D
	if n == null: return null
	if ctx: ctx.add_node(n, m)
	else: m.add_child(n)
	n.global_position = pos
	n.rotation.y = yaw
	if n.has_method("setup"): n.setup(m, params)
	return n

## The first thing hit on the way from `from` to `to`: {position, normal, collider} or {}.
## `exclude`: nodes (CollisionObject3D) to ignore; `mask` the physics layers (default: world and
## fighters).
func raycast(from: Vector3, to: Vector3, exclude: Array = [], mask := 0xFFFFFFFF) -> Dictionary:
	var m := root()
	if m == null: return {}
	var q := PhysicsRayQueryParameters3D.create(from, to, mask)
	var ex: Array[RID] = []
	for e in exclude:
		if e is CollisionObject3D: ex.append((e as CollisionObject3D).get_rid())
	q.exclude = ex
	var hit := m.get_world_3d().direct_space_state.intersect_ray(q)
	return {} if hit.is_empty() else {"position": hit.position, "normal": hit.normal, "collider": hit.collider}

## Whether `to` can be seen from `from` (nothing of the world in between).
func line_of_sight(from: Vector3, to: Vector3) -> bool:
	return raycast(from, to, [], 1).is_empty()

## The nearest point of the navmesh to `pos` (bots walk there), or `pos` without a navmesh.
func nav_point(pos: Vector3) -> Vector3:
	var m := root()
	if m == null: return pos
	var map := m.get_world_3d().navigation_map
	return NavigationServer3D.map_get_closest_point(map, pos) if NavigationServer3D.map_is_active(map) else pos

## Starts a match from a menu (a mod screen, a total conversion's own menu): `mode` a mode name
## ("Team Deathmatch", a mod mode's "name"), `map` a map id of the "maps" registry ("" keeps the
## current one). `options`: bots_per_team (1..6), kill_limit, time_limit (seconds). False when the
## mode cannot be played now or a match is running.
func start_match(mode: String, map := "", options := {}) -> bool:
	if in_match() or not GameModes.available(mode): return false
	if map != "" and not GameRegistries.maps.has(map): return false
	Game.settings.mode = mode
	if map != "": Game.settings.map = map
	for k in ["bots_per_team", "kill_limit", "time_limit"]:
		if options.has(k): Game.settings[k] = int(options[k])
	Game.start_match()
	return true
