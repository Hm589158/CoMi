extends RefCounted
## BUILD: a tower in front of the player for 50 gold (the mode does the work).

func activate(actor: Actor, _inst: Dictionary) -> bool:
	var mode = actor.world.get_node_or_null("ModMode") if actor.world else null
	if mode == null or not mode.has_method("build_tower"): return false
	return mode.build_tower(actor) != null
