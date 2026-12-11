class_name AIAPI
extends RefCounted
## api.ai: bot brains and orders. A brain is a script in the "brains" registry ({name, script}); it
## extends BotBrain (the game's own bot, with orders and overridable choices: choose_target,
## roam_goal) or any Node that drives its fighter's move_input / aim_yaw / aim_pitch / trigger.
## The game's bots use the brain named by the service "comi.bot_brain" (ctx.replace_service changes
## every bot). Hook ai.target (modify) changes any bot's choice of enemy.

## The brain ids ("soldier", the mods' "<mod>:<id>").
func brains() -> Array: return Brains.table.keys()

## The brain node of a bot (null for the player or a fighter without one).
func brain_of(a: Actor) -> Node:
	if not is_instance_valid(a) or a.is_player: return null
	return a.get_node_or_null("Controller")

## Gives a bot another brain (a "brains" id or a script path). The old brain is freed.
func set_brain(a: Actor, brain_id: String) -> Node:
	if not is_instance_valid(a) or a.is_player: return null
	var old := a.get_node_or_null("Controller")
	if old:
		a.remove_child(old)
		old.queue_free()
	var b := Brains.make(brain_id)
	b.name = "Controller"
	a.add_child(b)
	return b

## Orders (bots whose brain extends BotBrain or the game's BotController).
func move_to(a: Actor, pos: Vector3) -> bool:
	var b := _orderable(a)
	if b == null: return false
	b.order_goal = pos
	b.follow_node = null
	return true

func follow(a: Actor, node: Node3D, range := 5.0) -> bool:
	var b := _orderable(a)
	if b == null: return false
	b.follow_node = node
	b.follow_range = maxf(1.5, range)
	b.order_goal = null
	return true

func attack(a: Actor, target: Actor) -> bool:
	var b := _orderable(a)
	if b == null: return false
	b.forced_target = target
	return true

func clear_orders(a: Actor) -> void:
	var b := _orderable(a)
	if b:
		b.order_goal = null
		b.follow_node = null
		b.forced_target = null

## The enemy a bot is fighting now, or null.
func target_of(a: Actor) -> Actor:
	var b := _orderable(a)
	return b.target if b and b.state == BotController.FIGHT and is_instance_valid(b.target) else null

func _orderable(a: Actor) -> BotController:
	return brain_of(a) as BotController
