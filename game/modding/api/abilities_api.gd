class_name AbilitiesAPI
extends RefCounted
## api.abilities: active abilities a fighter can use (the "abilities" registry: {name, cooldown,
## charges, script, key, color, icon}). The script has activate(actor, inst) -> bool and may have
## can_use, on_granted, on_revoked, tick(actor, inst, delta). The player gets a HUD button (and the
## key, if the entry names one); bots use them through use(). Hook ability.use (before) can refuse
## one; events ability.used / ability.granted / ability.revoked.

func defined() -> Array: return AbilitySet.table.keys()
func grant(a: Actor, id: String) -> bool: return is_instance_valid(a) and AbilitySet.grant(a, id)
func revoke(a: Actor, id: String) -> void:
	if is_instance_valid(a): AbilitySet.revoke(a, id)
func use(a: Actor, id: String) -> bool: return is_instance_valid(a) and AbilitySet.use(a, id)
func has(a: Actor, id: String) -> bool: return is_instance_valid(a) and AbilitySet.has(a, id)
func of(a: Actor) -> Array: return AbilitySet.ids(a) if is_instance_valid(a) else []
func cooldown_left(a: Actor, id: String) -> float: return AbilitySet.cooldown_left(a, id) if is_instance_valid(a) else 0.0
