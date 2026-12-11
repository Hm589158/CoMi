extends BotBrain
## Raiders go for the player first when they see them, and push towards them otherwise.

func choose_target(best: Actor) -> Actor:
	var p := _player()
	if p and p.alive and p.global_position.distance_to(actor().global_position) < 30.0 and best != null: return p
	return best

func roam_goal() -> Variant:
	if not actor().hostile_to(_player()): return null   # wardens on the player's side roam as usual
	var p := _player()
	return p.global_position if p and p.alive else null

func _player() -> Actor:
	var w = actor().world
	return w.get("player") if w else null
