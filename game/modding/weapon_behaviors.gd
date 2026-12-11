class_name WeaponBehaviors
extends RefCounted
## Weapon behaviours: scripts that change how a weapon fires, named by a weapon's "behavior" field
## (a WEAPONS row: `{"base": "weapon_005", "behavior": "my_mod:chain"}`). The "weapon_behaviors"
## registry holds {name, script: path}. One behaviour object is made per weapon in a fighter's hands;
## its methods (all optional):
##   setup(weapon)                          when the weapon is made
##   fire(weapon, origin, dir) -> bool      every shot: true = it fired the shot itself
## A behaviour uses the weapon's public part: weapon.actor (the fighter), weapon.id, weapon.data,
## weapon.shoot(dir, damage) (one bullet or projectile of the weapon), weapon.damage_roll(), and
## api.combat / api.weapons / api.status for the rest.

static var table := {}

static func make(id: String, weapon: Node) -> Object:
	var path := str(table.get(id, {}).get("script", ""))
	if path == "" and (id.begins_with("res://") or id.begins_with("user://")): path = id
	if path == "" or not (ResourceLoader.exists(path) or FileAccess.file_exists(path)): return null
	var sc = load(path)
	if not sc is Script or not (sc as Script).can_instantiate(): return null
	var b: Object = (sc as Script).new()
	if b.has_method("setup"): b.setup(weapon)
	return b
