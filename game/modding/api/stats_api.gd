class_name StatsAPI
extends RefCounted
## api.stats: numbers of fighters and of the player. For lasting changes use the hook points
## actor.max_hp, actor.max_shield, actor.speed, combat.damage_dealt; these calls change one fighter
## now (until it respawns and re-equips).

## A fighter's stat: hp, max_hp, shield, max_shield, speed, kills, deaths, streak.
func get_stat(a: Actor, stat: String) -> float:
	if not is_instance_valid(a): return 0.0
	match stat:
		"speed": return a.speed()
		"hp", "max_hp", "shield", "max_shield", "kills", "deaths", "streak": return float(a.get(stat))
	return 0.0

## Sets max_hp / max_shield (current values are capped to the new maximum).
func set_max(a: Actor, stat: String, value: float) -> void:
	if not is_instance_valid(a) or value <= 0.0: return
	match stat:
		"max_hp":
			a.max_hp = value; a.hp = minf(a.hp, value)
		"max_shield":
			a.max_shield = value; a.shield = minf(a.shield, value)

## This session's offline numbers {matches, wins, kills, deaths}.
func session() -> Dictionary: return Game.stats.duplicate()
## The experience needed for each level: {"2": 250, ...} (levels registry).
func level_table() -> Dictionary: return DB.LEVEL_EXP.duplicate()

## Modifiers: a fighter's stat as the game reads it is base * (product of muls) + (sum of adds).
## The stats the game reads this way: speed, jump, gravity, fire_interval (lower = faster),
## damage_out, damage_in (lower = tougher), heal_in, control (<= 0: stunned). A mod may use its own
## stat names and read them with modified(). `key` names the modifier (the same key replaces it);
## `seconds` > 0 makes it run out. Keys starting with the mod id are removed with clear_modifiers.
func add_modifier(a: Actor, stat: String, key: String, mul := 1.0, add := 0.0, seconds := 0.0) -> void:
	if is_instance_valid(a): a.add_stat_mod(stat, key, mul, add, seconds)
func remove_modifier(a: Actor, stat: String, key: String) -> void:
	if is_instance_valid(a): a.remove_stat_mod(stat, key)
## Removes every modifier whose key starts with `prefix`.
func clear_modifiers(a: Actor, prefix: String) -> void:
	if is_instance_valid(a): a.clear_stat_mods(prefix)
## `base` with a fighter's modifiers of `stat`.
func modified(a: Actor, stat: String, base: float) -> float:
	return a.stat(stat, base) if is_instance_valid(a) else base
## The modifiers on a fighter: {stat: {key: [mul, add, until_msec]}} (a copy).
func modifiers(a: Actor) -> Dictionary: return a.stat_mods.duplicate(true) if is_instance_valid(a) else {}
