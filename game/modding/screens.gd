class_name Screens
extends RefCounted
## Menu screens by name. The "screens" registry holds the game's own (lobby, shop, options, lan,
## room, end, title, intro: {scene}) and the ones mods add; Game.goto(name) opens what it says, so a
## mod screen is opened like a game screen, and a total conversion replaces the main menu by
## overriding "lobby" (every way back to the menu then leads to it).
##
## An entry: {scene: "res://....tscn"} or {script: path of a Control (or Node) script, built in
## code: works from a mod folder or zip without a pack}. The Mod Manager, the Workshop and the
## match loader stay the game's own (PROTECTED): a player can always reach their mods.
##
## The "menu_entries" registry adds buttons to the main menu: {label, screen (a screens id), color,
## order}.

const NATIVE := ["intro", "title", "lobby", "shop", "options", "lan", "room", "loading", "end", "mods", "workshop"]
const PROTECTED := ["mods", "workshop", "loading"]
static var table := {}
static var menu_entries := {}

static func base() -> Dictionary:
	var out := {}
	for n in NATIVE: out[n] = {"scene": "res://game/ui/screens/%s.tscn" % n}
	return out

## Opens screen `screen_id`. False when there is no such screen.
static func open(tree: SceneTree, screen_id: String) -> bool:
	var e: Dictionary = table.get(screen_id, {})
	if screen_id in PROTECTED or e.is_empty():
		e = {"scene": "res://game/ui/screens/%s.tscn" % screen_id}
	var sc := str(e.get("scene", ""))
	if sc != "" and ResourceLoader.exists(sc):
		tree.change_scene_to_file(sc)
		return true
	var sp := str(e.get("script", ""))
	if sp != "" and (ResourceLoader.exists(sp) or FileAccess.file_exists(sp)):
		var s = load(sp)
		if s is Script and (s as Script).can_instantiate():
			var n = (s as Script).new()
			if n is Node:
				n.name = screen_id.replace(":", "_")
				n.set_meta("screen_id", screen_id)
				tree.change_scene_to_node(n)
				# a total conversion's main menu stands for the game's: this start worked
				if screen_id == "lobby" and GameMods.m(): GameMods.m().mark_boot_ok()
				return true
	push_warning("screen %s cannot be opened" % screen_id)
	return false

## The main menu's mod buttons, in order: [{id, label, screen, color}].
static func entries() -> Array:
	var out := []
	for id in menu_entries:
		var e: Dictionary = menu_entries[id]
		out.append({"id": id, "label": str(e.get("label", id)), "screen": str(e.get("screen", "")),
			"color": str(e.get("color", "#2a6ad8")), "order": int(e.get("order", 0))})
	out.sort_custom(func(a, b): return a.order < b.order or (a.order == b.order and a.id < b.id))
	return out
