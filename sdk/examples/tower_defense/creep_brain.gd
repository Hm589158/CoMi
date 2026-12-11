extends BotBrain
## A creep walks to the core and only fights what stands in its way.

func choose_target(best: Actor) -> Actor:
	if best and best.global_position.distance_to(actor().global_position) < 9.0: return best
	return null

func roam_goal() -> Variant:
	var cores := actor().get_tree().get_nodes_in_group("td_core")
	return (cores[0] as Node3D).global_position if not cores.is_empty() else null
