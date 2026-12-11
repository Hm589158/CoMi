class_name BotBrain
extends BotController
## The base of a mod's bot brain: the game's own bot (it walks the navmesh, sees, aims with human
## error, strafes, reloads, uses its skills) with orders and choices a mod can change. Register the
## script in the "brains" registry, then name it when spawning (api.entity.spawn_bot({"brain": ...}))
## or give it to any bot (api.ai.set_brain).
##
## ```gdscript
## extends BotBrain   # a shadow that follows its master and fights its enemies
## var master: Node3D
## func choose_target(best: Actor) -> Actor:
##     return best if best and best.global_position.distance_to(master.global_position) < 25.0 else null
## func roam_goal() -> Variant:
##     return master.global_position if is_instance_valid(master) else null
## ```
## Everything else of BotController stays internal: use the methods below.

## The fighter this brain steers.
func actor() -> Actor: return a

## Walk to `pos` and hold there (until another order).
func move_to(pos: Vector3) -> void:
	order_goal = pos
	follow_node = null
	if agent and state != FIGHT: _set_navigation_goal(pos, true)

## Stay within `range` metres of `node` (it fights what comes near).
func follow(node: Node3D, range := 5.0) -> void:
	follow_node = node
	follow_range = maxf(1.5, range)
	order_goal = null

## Go after `target` first (chases it when out of sight).
func attack(target_actor: Actor) -> void:
	forced_target = target_actor

## Forget every order: back to the game's own roaming.
func clear_orders() -> void:
	order_goal = null
	follow_node = null
	forced_target = null

## The enemy it is fighting now (null when roaming).
func current_target() -> Actor:
	return target if state == FIGHT else null

func is_fighting() -> bool:
	return state == FIGHT and target != null
