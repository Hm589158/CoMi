class_name CombatAPI
extends RefCounted
## api.combat: damage, healing and blasts through the game's own rules (shields, talents,
## spawn protection, friendly fire, LAN host authority). Hook points: combat.damage_taken,
## combat.damage_dealt (see sdk/docs/api/hooks.md).

## Deals damage as a weapon hit would. `attacker` null = the world (no kill credit).
func damage(target: Actor, amount: float, attacker: Actor = null, weapon := "", headshot := false, pierce := false) -> void:
	if is_instance_valid(target): target.take_damage(amount, attacker, headshot, weapon, pierce, false)

func heal(target: Actor, amount: float) -> void:
	if is_instance_valid(target): target.heal(amount)

## Kills outright (ignores shields and protection), crediting `killer` if given.
func kill(target: Actor, killer: Actor = null) -> void:
	if not is_instance_valid(target) or not target.alive: return
	target.invuln = 0.0
	target.take_damage(1e9, killer, false, "", true, false)

## A blast at `pos`: full damage within `full_range`, falling to `min_percent` at `radius`;
## hits the enemies of `attacker` (factions; everyone if attacker is null). Shows the game's explosion.
func blast(pos: Vector3, damage_amount: float, radius: float, attacker: Actor = null, min_percent := 0.4, weapon := "") -> int:
	var tree := Mods.get_tree()
	var by := is_instance_valid(attacker)
	var hit := 0
	for a in tree.get_nodes_in_group("actors"):
		if not a.alive or (by and a != attacker and not Factions.hostile(attacker, a)): continue
		var d: float = (a.global_position + Vector3.UP * 0.7).distance_to(pos)
		if d < radius:
			a.take_damage(damage_amount * (1.0 - d / radius * (1.0 - min_percent)), attacker, false, weapon, false, true)
			hit += 1
	var m := Mods.api.world.current_match()
	if m: FX.explosion(m, pos, minf(radius, 4.0))
	return hit

## Whether `a` and `b` would hurt each other.
func are_enemies(a: Actor, b: Actor) -> bool:
	return is_instance_valid(a) and is_instance_valid(b) and Factions.hostile(a, b)

func is_alive(a: Actor) -> bool: return is_instance_valid(a) and a.alive
## A hit with the game's crit roll and damage bonuses of `attacker` (talents, props, modifiers):
## [damage, crit].
func roll_hit(attacker: Actor, base: float, can_crit := true) -> Array:
	return attacker.handle_hit(base, can_crit) if is_instance_valid(attacker) else [base, false]
