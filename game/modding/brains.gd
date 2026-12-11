class_name Brains
extends RefCounted
## Bot brains: the scripts that steer bots. The "brains" registry (GameRegistries) holds the game's
## own ("soldier", the deathmatch bot) and the ones mods add; the system "comi.bot_brain" names the
## brain the game gives its bots (a mod replaces it with ctx.replace_service("comi.bot_brain",
## "<mod>:<brain>") to change every bot of every mode).
##
## A brain entry: {name, script: path}. A brain script extends BotBrain (the game's bot with orders
## and overridable choices) or any Node that sets its fighter's move_input / aim_yaw / aim_pitch /
## trigger (`get_parent()` is the fighter).

const SOLDIER := "res://game/core/bot_controller.gd"   # loaded by path: tools load this class too
const BASE := {"soldier": {"name": "Soldier", "script": SOLDIER}}
static var table := BASE.duplicate(true)

## The script of brain `id` (a registry id or a script path); "" = the game's default brain.
static func script_of(id: String) -> Script:
	if id == "":
		var sv = GameMods.m().services.get_impl("comi.bot_brain") if GameMods.m().manager else null
		id = str(sv) if sv != null else "soldier"
	var path := id if id.begins_with("res://") or id.begins_with("user://") else str(table.get(id, {}).get("script", ""))
	if path == "" or not (ResourceLoader.exists(path) or FileAccess.file_exists(path)):
		return load(SOLDIER) if id == "soldier" else script_of("soldier")
	var sc = load(path)
	return sc if sc is Script and (sc as Script).can_instantiate() else load(SOLDIER)

## A new brain node of the game's default brain.
static func make_default() -> Node:
	return script_of("").new()

static func make(id: String) -> Node:
	return script_of(id).new()
