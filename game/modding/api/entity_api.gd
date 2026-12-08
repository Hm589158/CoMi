class_name EntityAPI
extends RefCounted
## api.entity: the fighters (Actor) in the current match. An Actor exposes: team, display_name,
## alive, hp, max_hp, shield, max_shield, kills, deaths, is_player, avatar_id, weapon_id,
## global_position; signals died, damaged.

func actors() -> Array:
	return Mods.get_tree().get_nodes_in_group("actors")

## Living fighters; `team` -1 for every team.
func alive(team := -1) -> Array:
	return actors().filter(func(a): return a.alive and (team < 0 or a.team == team))

func enemies_of(a: Actor) -> Array:
	return actors().filter(func(o): return o.alive and o.team != a.team)

func find(display_name: String) -> Actor:
	for a in actors():
		if a.display_name == display_name: return a
	return null

## The nearest living enemy of `a`, or null.
func nearest_enemy(a: Actor) -> Actor:
	var best: Actor = null
	var bd := INF
	for o in enemies_of(a):
		var d: float = o.global_position.distance_squared_to(a.global_position)
		if d < bd: bd = d; best = o
	return best
