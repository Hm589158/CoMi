class_name WeaponsAPI
extends RefCounted
## api.weapons: the guns fighters hold. A weapon row (the "weapons" registry) may name a behavior
## ("behavior": a "weapon_behaviors" id: {name, script}); the behavior's fire(weapon, origin, dir)
## runs on each shot and returns true to replace the game's shot (weapon.shoot(dir, damage) fires a
## normal bullet / projectile of that gun, any number of times). Hook weapon.fire (before) sees
## every shot: args {weapon, actor, id, dir}; false cancels it, a new args.dir turns it.

func behaviors() -> Array: return WeaponBehaviors.table.keys()
## The weapon in a fighter's hands (null when none).
func held(a: Actor) -> Weapon: return a.weapon if is_instance_valid(a) else null
## The weapons a fighter carries.
func carried(a: Actor) -> Array: return (a.weapons as Array).duplicate() if is_instance_valid(a) else []
## Gives a fighter a weapon (a "weapons" id) in slot `slot` (-1: the next free one) and returns it.
func give(a: Actor, weapon_id: String, slot := -1) -> Weapon:
	if not is_instance_valid(a) or not DB.WEAPONS.has(weapon_id): return null
	return a.give_weapon(weapon_id, slot)
## Swaps to the other carried weapon.
func switch(a: Actor) -> void:
	if is_instance_valid(a): a.switch_weapon()
## Fires one shot of `w` along `dir` now (no ammo, no fire rate): `damage` -1 = the gun's own.
func shoot(w: Weapon, dir: Vector3, damage := -1.0) -> void:
	if is_instance_valid(w): w.shoot(dir, damage)
## A row of the weapons table (a copy).
func info(weapon_id: String) -> Dictionary: return (DB.WEAPONS.get(weapon_id, {}) as Dictionary).duplicate(true)
