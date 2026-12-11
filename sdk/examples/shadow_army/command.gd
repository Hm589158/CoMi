extends RefCounted
## COMMAND: every shadow goes for the enemy nearest to where the player looks.

func activate(actor: Actor, _inst: Dictionary) -> bool:
	var mods := actor.get_tree().root.get_node("Mods")
	var legion = mods.services.get_impl("shadow_army.legion", "^1")
	if legion == null or legion.count() == 0: return false
	var best: Actor = null
	var best_score := INF
	for e in mods.api.entity.enemies_of(actor):
		var to: Vector3 = e.global_position - actor.global_position
		var score: float = to.length() * (2.0 - actor.aim_dir().dot(to.normalized()))
		if score < best_score:
			best_score = score
			best = e
	if best == null: return false
	legion.attack_all(best)
	mods.api.ui.notify("SHADOWS: " + best.display_name)
	return true
