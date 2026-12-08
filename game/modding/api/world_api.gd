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
