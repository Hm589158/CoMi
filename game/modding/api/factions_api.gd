class_name FactionsAPI
extends RefCounted
## api.factions: who fights whom. Every hostility rule of the game (friendly fire, bot targets,
## turrets, mines, projectiles, blasts, aim assist) asks the same question, so a faction a mod adds
## (the "factions" registry: {name, team, color, relations}) or a relation it states changes all of
## them at once. A fighter without a faction of its own belongs to its team's: "red" (0), "blue" (1).

const ENEMY := "enemy"
const ALLY := "ally"
const NEUTRAL := "neutral"

## The faction ids ("red", "blue", and the mods' "<mod>:<id>").
func list() -> Array: return Factions.table.keys()
## A copy of a faction's entry ({} when unknown).
func info(faction: String) -> Dictionary: return (Factions.table.get(faction, {}) as Dictionary).duplicate(true)
## The faction of a fighter (or of a node owned by one: a turret, a mine, a projectile).
func of(x: Object) -> String: return Factions.of(x)
## Puts a fighter in a faction ("" = back to its team's).
func set_faction(a: Actor, faction: String) -> void:
	if is_instance_valid(a): Factions.set_faction(a, faction)
## "enemy", "ally" or "neutral".
func relation(fa: String, fb: String) -> String: return Factions.relation(fa, fb)
## Whether `a` and `b` (fighters or things they own) would hurt each other.
func hostile(a: Object, b: Object) -> bool: return Factions.hostile(a, b)
## The side (0 / 1, -1 none) a faction plays for.
func team_of(faction: String) -> int: return Factions.team_of(faction)
func color_of(faction: String) -> Color: return Factions.color_of(faction)

## States a relation at run time (both ways); undone when `ctx`'s mod shuts down. A relation in the
## registry entries is the lasting way; this one is for a moment of the match (a truce, a betrayal).
func set_relation(ctx: ModContext, fa: String, fb: String, rel: String) -> bool:
	if not Factions.set_relation(ctx.id, fa, fb, rel): return false
	_cleanup_once(ctx, "factions", func(): Factions.revert_owner(ctx.id))
	return true

## Drops the relations `ctx`'s mod stated with set_relation.
func clear_relations(ctx: ModContext) -> void: Factions.revert_owner(ctx.id)

static func _cleanup_once(ctx: ModContext, key: String, cb: Callable) -> void:
	var k := "_api_cleanup_" + key
	if ctx.has_meta(k): return
	ctx.set_meta(k, true)
	ctx.on_cleanup(cb)
