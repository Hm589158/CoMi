class_name MovementAPI
extends RefCounted
## api.movement: moving fighters. Speeds, jumps and gravity are stats with modifiers (api.stats
## .add_modifier: "speed", "jump", "gravity"), so effects from many mods add up and expire on their
## own; hook actor.speed / actor.jump (modify) change them for everyone. A stunned fighter
## (stat "control" <= 0, e.g. the "stun" status) does not move, aim or shoot.

## Pushes a fighter (a blast, a dash): `v` in metres per second, added to its velocity.
func knockback(a: Actor, v: Vector3) -> void:
	if is_instance_valid(a): a.knockback(v)
## Moves a fighter to `pos` at once, facing `yaw` (radians; NAN keeps its facing).
func teleport(a: Actor, pos: Vector3, yaw := NAN) -> void:
	if not is_instance_valid(a): return
	a.global_position = pos
	a.velocity = Vector3.ZERO
	if not is_nan(yaw): a.rotation.y = yaw
func velocity(a: Actor) -> Vector3: return a.velocity if is_instance_valid(a) else Vector3.ZERO
func on_floor(a: Actor) -> bool: return is_instance_valid(a) and a.is_on_floor()
## The speed a fighter walks at now (after modifiers and hooks).
func speed(a: Actor) -> float: return a.speed() if is_instance_valid(a) else 0.0
## Whether a fighter can act (not stunned, alive).
func can_act(a: Actor) -> bool: return is_instance_valid(a) and a.alive and not a.controlled()
