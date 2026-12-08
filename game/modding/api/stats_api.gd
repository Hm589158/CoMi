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
