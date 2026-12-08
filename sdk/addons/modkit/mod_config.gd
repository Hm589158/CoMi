class_name ModConfig
extends RefCounted
## The player's mod choices, in `<mods dir>/mods.cfg`: which mods are on, the load order, trusted
## code mods (by package hash), named profiles, safe mode and the boot sentinel.

const FILE := "mods.cfg"

var path := ""
var enabled := {}          # id -> bool (an id missing here uses the mod's default)
var order: Array = []      # ids in the player's preferred order
var trust := {}            # id -> content hash the player trusted
var profiles := {}         # name -> {enabled: {}, order: []}
var active_profile := "default"
var safe_mode_next := false  # the next start runs without external mods (then clears)
var boot_attempts := 0     # starts that did not reach the menu (the sentinel)
var known := {}            # id -> version seen last start (new / updated badges)

func _init(dir: String) -> void:
	path = dir.path_join(FILE)

func load_file() -> void:
	var cf := ConfigFile.new()
	if cf.load(path) != OK: return
	enabled = cf.get_value("mods", "enabled", {})
	order = cf.get_value("mods", "order", [])
	trust = cf.get_value("mods", "trust", {})
	profiles = cf.get_value("mods", "profiles", {})
	active_profile = cf.get_value("mods", "active_profile", "default")
	safe_mode_next = cf.get_value("boot", "safe_mode_next", false)
	boot_attempts = cf.get_value("boot", "attempts", 0)
	known = cf.get_value("mods", "known", {})
	if not enabled is Dictionary: enabled = {}
	if not order is Array: order = []
	if not trust is Dictionary: trust = {}
	if not profiles is Dictionary: profiles = {}

func save_file() -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var cf := ConfigFile.new()
	cf.set_value("mods", "enabled", enabled)
	cf.set_value("mods", "order", order)
	cf.set_value("mods", "trust", trust)
	cf.set_value("mods", "profiles", profiles)
	cf.set_value("mods", "active_profile", active_profile)
	cf.set_value("mods", "known", known)
	cf.set_value("boot", "safe_mode_next", safe_mode_next)
	cf.set_value("boot", "attempts", boot_attempts)
	return cf.save(path)

func is_enabled(id: String, default_on: bool) -> bool:
	return bool(enabled.get(id, default_on))

func is_trusted(id: String, hash: String) -> bool:
	return hash != "" and str(trust.get(id, "")) == hash

# ---------------------------------------------------------------- profiles
## Saves the current choice as a profile.
func save_profile(name: String) -> void:
	profiles[name] = {"enabled": enabled.duplicate(), "order": order.duplicate()}
	active_profile = name

func apply_profile(name: String) -> bool:
	if not profiles.has(name): return false
	enabled = (profiles[name].get("enabled", {}) as Dictionary).duplicate()
	order = (profiles[name].get("order", []) as Array).duplicate()
	active_profile = name
	return true

func delete_profile(name: String) -> void:
	profiles.erase(name)
	if active_profile == name: active_profile = "default"
