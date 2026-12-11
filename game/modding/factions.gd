class_name Factions
extends RefCounted
## Factions: who fights whom. The "factions" registry (GameRegistries) holds the two original teams
## ("red" = team 0, "blue" = team 1) and the factions mods add. Every hostility check of the game
## (friendly fire, bot targets, turrets, mines, projectiles, splash damage, aim assist) asks
## `Factions.hostile(a, b)`, so a mod faction changes them all at once.
##
## A faction entry:
##   name       shown name
##   team       the side it plays for (0 red, 1 blue): spawn points, score, HUD colour. -1: no side
##              (a third party: it scores for nobody and needs its own spawn points)
##   color      "#rrggbb" for its markers
##   relations  {other faction id: "enemy" | "ally" | "neutral"}; read both ways (the first one
##              found wins: a's view of b, then b's view of a)
##
## A fighter (Actor) belongs to the faction in `actor.faction`, or when that is "" to its team's
## ("red" / "blue"). Without a stated relation, factions of the same team are allies and factions of
## different teams (or of no team) are enemies. "neutral": neither shoots nor hurts the other.
##
## Cost: while no fighter has a faction of its own and no relation is stated (the original game),
## `hostile` is the team comparison the game always made (`simple`).

const BASE := {
	"red": {"name": "RED", "team": 0, "color": "#ff5a4a", "relations": {}},
	"blue": {"name": "BLUE", "team": 1, "color": "#5aa0ff", "relations": {}},
}
const ENEMY := "enemy"
const ALLY := "ally"
const NEUTRAL := "neutral"

static var table := BASE.duplicate(true)
## Relations set at run time (api.factions.set_relation): "a|b" -> relation, owner-scoped.
static var overrides := {}   # "a|b" -> {"rel": String, "owner": String}
static var _rel := {}        # "a|b" -> relation (table relations + overrides), both directions
static var simple := true    # no faction of its own on any fighter, no relation stated: compare teams

static func team_faction(team: int) -> String:
	return "red" if team == 0 else ("blue" if team == 1 else "team%d" % team)

## The faction of a fighter, or of anything with a `team` (a turret, a mine: their owner's faction).
static func of(x: Object) -> String:
	if x == null: return ""
	var f = x.get("faction")
	if f is String and f != "": return f
	var o = x.get("owner_actor")
	if o != null and is_instance_valid(o) and o != x: return of(o)
	var t = x.get("team")
	return team_faction(int(t)) if t != null else ""

## The side a faction plays for (-1 none).
static func team_of(faction: String) -> int:
	if table.has(faction): return int(table[faction].get("team", -1))
	if faction == "red": return 0
	if faction == "blue": return 1
	return -1

## "enemy", "ally" or "neutral" between two factions.
static func relation(fa: String, fb: String) -> String:
	if fa == fb: return ALLY
	var k := fa + "|" + fb
	if _rel.has(k): return _rel[k]
	var ta := team_of(fa)
	var tb := team_of(fb)
	return ALLY if ta >= 0 and ta == tb else ENEMY

## Whether `a` and `b` (fighters, or objects with a team) fight each other.
static func hostile(a: Object, b: Object) -> bool:
	if a == null or b == null or a == b: return false
	if simple:
		var ta = a.get("team")
		var tb = b.get("team")
		if ta != null and tb != null: return int(ta) != int(tb)
	return relation(of(a), of(b)) == ENEMY

## Rebuilds the relation table from the registry and the run-time overrides.
static func rebuild() -> void:
	_rel.clear()
	for id in table:
		var rels = table[id].get("relations", {})
		if not rels is Dictionary: continue
		for other in rels:
			var r := str(rels[other])
			if not r in [ENEMY, ALLY, NEUTRAL]: continue
			var k1 := "%s|%s" % [id, other]
			var k2 := "%s|%s" % [other, id]
			if not _rel.has(k1): _rel[k1] = r
			if not _rel.has(k2): _rel[k2] = r
	for k in overrides:
		var parts: PackedStringArray = str(k).split("|")
		_rel[k] = overrides[k].rel
		_rel["%s|%s" % [parts[1], parts[0]]] = overrides[k].rel
	refresh_simple()

## `simple` again when nothing differs from the original game (called at match start too).
static func refresh_simple() -> void:
	var s := _rel.is_empty()
	var tree := Engine.get_main_loop() as SceneTree
	if s and tree:
		for a in tree.get_nodes_in_group("actors"):
			if str(a.get("faction")) != "":
				s = false
				break
	simple = s

## A fighter joins a faction ("" = its team's): the hostility rules change at once.
static func set_faction(actor: Object, faction: String) -> void:
	actor.set("faction", faction)
	if faction != "": simple = false

static func set_relation(owner: String, fa: String, fb: String, rel: String) -> bool:
	if not rel in [ENEMY, ALLY, NEUTRAL] or fa == fb: return false
	overrides["%s|%s" % [fa, fb]] = {"rel": rel, "owner": owner}
	rebuild()
	return true

static func revert_owner(owner: String) -> void:
	for k in overrides.keys():
		if overrides[k].owner == owner: overrides.erase(k)
	rebuild()

## The team colour of a faction.
static func color_of(faction: String) -> Color:
	var c := str(table.get(faction, {}).get("color", ""))
	if Color.html_is_valid(c): return Color.html(c)
	return Color(1, 0.35, 0.3) if team_of(faction) == 0 else Color(0.35, 0.6, 1)
