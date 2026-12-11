extends BotBrain
## Raiders go for the player first and push towards them when nobody is in sight.

func choose_target(best: Actor) -> Actor:
	var p := _player()
	if p and p.alive and _sees(p): return p
	return best

func roam_goal() -> Variant:
	var p := _player()
	return p.global_position if p and p.alive else null

func _player() -> Actor:
	var w = actor().world
	return w.get("player") if w else null

func _sees(t: Actor) -> bool:
	return t.global_position.distance_to(actor().global_position) < 30.0
