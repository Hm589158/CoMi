extends Node
## The game's mods: autoload "Mods", first in the autoload list so that mod content is registered
## before Game reads the player's profile and checks the loadout against the weapon table.
##
## A thin CoMI layer over the generic mod runtime in res://addons/modkit (ModManager): it gives the
## runtime the game's id and version, the API version, the folders, and (from M3 on) the public API
## object, the hook points and the content registries. Game code talks to mods only through this
## node: `Mods.hooks`, `Mods.events`, `Mods.registry(name)`.
##
## Folders
##   res://mods/<id>/        mods shipped inside the game (builtin: always trusted, never imported)
##   user://mods/            the player's mods: <id>/ folders, <name>.zip, <name>.pck
##   user://mod_data/<id>/   each mod's saved data (kept when the mod is disabled or removed)
##   user://mods/logs/       one log per mod and run; mods.cfg: enabled / order / trust / profiles
##
## Command line (after `--`):
##   --safe-mode             start without any of the player's mods
##   --no-user-mods          ignore user://mods entirely (builtin mods still load)
##   --mods-dir=PATH         use another folder for the player's mods (tests, development)
##   --mod-data-dir=PATH     ... and for their saved data
##   --workshop-source=URL   use this Workshop index instead of the community registry (development:
##                           http://127.0.0.1 and file:// links allowed; see sdk/WORKSHOP_GUIDE.md)
##   --workshop-dir=PATH     the Workshop's cache and records (tests)
##
## Workshop (Mods.workshop, a WorkshopService): the community registry below, plus any sources the
## player lists in user://workshop/sources.json. The registry is a public GitHub repository made
## from workshop/registry/ in the game's repository.

const API_VERSION := ModAPI.VERSION
const GAME_ID := "comi"
const BUILTIN_DIR := "res://mods"
const USER_DIR := "user://mods"
const DATA_DIR := "user://mod_data"
const WORKSHOP_DIR := "user://workshop"
const WORKSHOP_SOURCES := [{"kind": "github", "repository": "Hm589158/CoMI-Mod-Registry", "branch": "main", "id": "community", "title": "Community registry"}]

var manager: ModManager
var events: ModEventBus
var hooks: ModHookBus
var api: ModAPI
var workshop: WorkshopService

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	manager = ModManager.new()
	manager.name = "ModManager"
	api = ModAPI.new()
	manager.setup({
		"game_id": GAME_ID,
		"game_version": game_version(),
		"api_version": API_VERSION,
		"api": api,
		"builtin_dir": BUILTIN_DIR,
		"user_dir": _arg(args, "--mods-dir=", USER_DIR),
		"data_dir": _arg(args, "--mod-data-dir=", DATA_DIR),
		"allow_user_mods": not "--no-user-mods" in args,
		"allow_code_mods": true,
		# a tool script (tests, exporters) never reaches the menu: it must not count as a failed start
		"use_sentinel": not ("--script" in OS.get_cmdline_args() or "-s" in OS.get_cmdline_args()),
	})
	events = manager.events
	hooks = manager.hooks
	GameHooks.declare_all(hooks, events)
	GameRegistries.create_all(manager)
	var wdir := _arg(args, "--workshop-dir=", WORKSHOP_DIR)
	manager.blocklist = WorkshopService.blocklist_for_boot(wdir)
	add_child(manager)
	manager.boot(args)
	workshop = WorkshopService.new()
	workshop.name = "Workshop"
	var src := _arg(args, "--workshop-source=", "")
	workshop.setup(manager, [{"kind": "url", "url": src, "id": "dev", "title": "Development source", "local": true}] if src != "" else WORKSHOP_SOURCES, wdir)
	add_child(workshop)
	manager.mods_loaded.connect(_on_mods_ready)
	get_tree().scene_changed.connect(_on_scene_changed)

func _on_mods_ready() -> void:
	# content a mod registered late (in _mod_ready) brings its parked items back now
	if not Profile.parked.is_empty() and ModdedSave.unpark(Profile) > 0: Profile.save_data()
	emit("game.ready", {})

## Mods the player's save refers to that are not loaded: {mod id: {items, data}} (Mod Manager).
func missing_mods() -> Dictionary:
	var out := {}
	var items := ModdedSave.missing_mods(Profile)
	for id in items: out[id] = {"items": int(items[id]), "data": false}
	for m in manager.missing_saved_mods():
		out.get_or_add(m.id, {"items": 0})["data"] = true
	return out

func _on_scene_changed() -> void:
	if not events.has_listeners("screen.opened"): return
	var sc := get_tree().current_scene
	if sc: events.emit("screen.opened", {"screen": sc.scene_file_path.get_file().get_basename(), "node": sc})

static func game_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))

static func _arg(args: PackedStringArray, prefix: String, default: String) -> String:
	for a in args:
		if a.begins_with(prefix): return a.substr(prefix.length())
	return default

## The main menu is up: this start succeeded (clears the safe-mode boot sentinel).
func mark_boot_ok() -> void:
	manager.mark_boot_ok()

## Packs and scripts cannot be unloaded while the game runs, so mod changes apply on a restart.
## Desktop: the game starts again by itself (without a --safe-mode it was started with). Elsewhere
## (Android, iOS, web) the game closes and the player opens it again. Returns whether it restarts.
func restart() -> bool:
	var auto := OS.has_feature("pc")
	if auto:
		var args := Array(OS.get_cmdline_args()).filter(func(a): return a != "--safe-mode")
		OS.set_restart_on_exit(true, PackedStringArray(args))
	get_tree().quit()
	return auto

func registry(registry_name: String) -> ModContentRegistry:
	return manager.registries.get(registry_name)

func is_active(id: String) -> bool:
	return manager.is_active(id)

func active_ids() -> Array:
	return manager.active_ids()

## Emits a game event, skipping the payload work when nobody listens.
func emit(event: String, payload: Dictionary) -> void:
	if events.has_listeners(event): events.emit(event, payload)
