class_name GameModes
extends RefCounted
## The play modes: the "modes" registry (GameRegistries). The original modes are listed here; a
## mod adds its own (Zombies is the mod comi_zombies). The game asks this class instead of naming a
## mod's files: whether a mode can be played, which script runs it, where its map layouts are.
##
## A mode entry:
##   name        the mode's name, as kept in Game.settings.mode ("Zombies")
##   controller  a script (Node) the match adds and calls: setup(match), the mode's rules
##   bot_brain   a script for the mode's bots (else BotController)
##   layout      a path pattern with %s = map id: a map plays this mode when its layout exists
##   nav         a path pattern with %s = map id: the mode's own navmesh (else the map's)
##   lan         true when the mode can be played in a LAN room
##   edition     "extended": a copy built into the game shows only in an Extended build (no export
##               makes one now); the same mod installed by the player always shows
##   desc        text for the lobby's mode card pop-up (mod modes)
##
## A mod mode WITHOUT a layout is a "rules" mode: it plays on the deathmatch maps with the deathmatch
## flow (teams, bots, kill limit, rewards), and its controller changes the rules through the hooks,
## events and api. The lobby offers rules modes on the unported "Fight for Cash" card (Zombies takes
## that card when it is available). Rules modes are single-player (not offered in LAN rooms yet).

const BASE := {
	"tdm": {"name": "Team Deathmatch", "lan": true},
	"duel": {"name": "Duel", "lan": true},
	"train": {"name": "Shooting Range", "lan": false},
	"koh": {"name": "King of the Hill", "lan": true},
	"bomb": {"name": "Drop the Bomb", "lan": true},
}
static var table := BASE.duplicate(true)

## The entry of a mode by its name ({} when no loaded mod provides it).
static func entry(mode_name: String) -> Dictionary:
	for id in table:
		if table[id].get("name") == mode_name: return table[id]
	return {}

static func id_of(mode_name: String) -> String:
	for id in table:
		if table[id].get("name") == mode_name: return id
	return ""

## Whether the mode can be played now (it exists, and its edition rule allows it).
static func available(mode_name: String) -> bool:
	var id := id_of(mode_name)
	if id == "": return false
	var e: Dictionary = table[id]
	if str(e.get("edition", "")) == "extended" and not Edition.extended():
		var owner := id.get_slice(":", 0) if id.contains(":") else ""
		var me = _mod_entry(owner)
		return me != null and not me.builtin   # the player's own copy of the mod plays in Classic too
	return true

## The mod's entry, found through the tree: this class never names the Mods autoload, so tool scripts
## (which compile before the autoloads exist) can use it.
static func _mod_entry(id: String) -> Variant:
	if id == "": return null
	var mods := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Mods")
	return mods.manager.registry.get_entry(id) if mods and mods.manager else null

## A path of the mode (controller, bot_brain) or a pattern (layout, nav) filled with `map_id`.
static func path(mode_name: String, key: String, map_id := "") -> String:
	var v := str(entry(mode_name).get(key, ""))
	return v % map_id if v.contains("%s") else v

## Maps a mode plays on: those with the mode's layout file, or all deathmatch maps.
static func maps(mode_name: String) -> Array:
	var pattern := str(entry(mode_name).get("layout", ""))
	if pattern == "": return GameRegistries.map_list("tdm")
	return GameRegistries.map_list("tdm").filter(func(m): return ResourceLoader.exists(pattern % m.id))

## A playable mod mode with a controller and no layout (see the header).
static func is_rules_mode(mode_name: String) -> bool:
	var id := id_of(mode_name)
	if not id.contains(":") or not available(mode_name): return false
	var e: Dictionary = table[id]
	return str(e.get("controller", "")) != "" and str(e.get("layout", "")) == ""

## Names of the playable rules modes, in load order.
static func rules_modes() -> Array:
	var out := []
	for id in table:
		if is_rules_mode(str(table[id].get("name", ""))): out.append(str(table[id].name))
	return out

## Mod modes (not the original five), for menus: [{id, name}].
static func mod_modes() -> Array:
	var out := []
	for id in table:
		if str(id).contains(":") and available(str(table[id].name)): out.append({"id": id, "name": table[id].name})
	return out
