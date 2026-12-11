class_name StatusAPI
extends RefCounted
## api.status: status effects on fighters (the "status_effects" registry). The game's: bleed, burn,
## slow, stun, haste, regen, weaken, vulnerable; a mod adds its own: {name, duration, tick, damage,
## heal, stats: {stat: [mul, add]}, stacks (max), independent, script}. Hook status.apply (before)
## can refuse one; events status.applied / status.removed.

## The effect ids.
func defined() -> Array: return StatusEffects.table.keys()
## Puts effect `id` on `a` (`source`: who caused it; `params` override the entry: duration,
## damage, ...). False when refused or unknown.
func apply(a: Actor, id: String, source: Actor = null, params := {}) -> bool:
	return is_instance_valid(a) and StatusEffects.apply(a, id, source, params)
func remove(a: Actor, id: String) -> void:
	if is_instance_valid(a): StatusEffects.remove(a, id)
func has(a: Actor, id: String) -> bool: return is_instance_valid(a) and StatusEffects.has(a, id)
func stacks(a: Actor, id: String) -> int: return StatusEffects.stacks_of(a, id) if is_instance_valid(a) else 0
func time_left(a: Actor, id: String) -> float: return StatusEffects.time_left(a, id) if is_instance_valid(a) else 0.0
## The ids active on `a`.
func list(a: Actor) -> Array: return StatusEffects.list(a) if is_instance_valid(a) else []
