extends BotBrain
## A shadow: stays by its master and fights only what comes near them (or what it is told to).

const GUARD_RANGE := 22.0

func choose_target(best: Actor) -> Actor:
	if forced_target != null and is_instance_valid(forced_target) and forced_target.alive: return forced_target
	var tag = ModComponent.find(actor(), "shadow_army:tag")
	var master: Node3D = tag.master if tag and is_instance_valid(tag.master) else null
	if best == null or master == null: return best
	return best if best.global_position.distance_to(master.global_position) < GUARD_RANGE else null
