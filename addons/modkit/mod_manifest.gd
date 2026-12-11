class_name ModManifest
extends RefCounted
## A mod's `mod.json`: who it is, what it needs and what it brings.
##
## ```json
## {
##   "manifest_version": 1,
##   "id": "laser_pack",                  // [a-z][a-z0-9_]{1,63}, unique; also the content namespace
##   "name": "Laser Pack",
##   "version": "1.2.0",                  // semantic version
##   "type": "content",                   // data | content | script | overhaul | total_conversion
##   "description": "Three laser rifles.",
##   "authors": ["Someone"],
##   "license": "MIT",
##   "homepage": "https://example.com",
##   "game_version": ">=0.19 <1",          // range of game versions it works with
##   "api_version": "^1.0",               // range of modding API versions it was written for
##   "dependencies": {"core_lib": "^2.1"},
##   "optional_dependencies": {"hud_plus": ">=1"},
##   "conflicts": {"old_lasers": "*"},
##   "load_after": ["some_mod"], "load_before": [],
##   "priority": 0,                       // higher loads earlier among equals; hooks have their own
##   "entry": "main.gd",                  // script mods: the entry script, relative to the mod folder
##   "data": ["data/weapons.json"],       // registry data files, applied in this order
##   "settings": [{"key": "damage_mul", "type": "float", "default": 1.0, "min": 0.1, "max": 5.0, "label": "Damage"}],
##   "save_version": 1,                   // version of the data the mod saves
##   "network": "content",                // content (every LAN player needs it) | client (cosmetic, local only) | mode (needed only in rooms that play a mode it adds)
##   "replaces": ["main_menu"],           // what it takes over: two mods replacing the same thing conflict
##   "provides": {"waves": "1.2.0"},      // services it offers other mods (ctx.provide), name -> version
##   "services": {"waves": "^1"},         // services it needs: a provider (a mod or the game) loads first
##   "optional_services": {"nemesis": "^1"},  // used when present: their provider loads first
##   "tags": ["weapons"], "icon": "icon.png"
## }
## ```

const FORMAT := 1
const TYPES := ["data", "content", "script", "overhaul", "total_conversion"]
const CODE_TYPES := ["script", "overhaul", "total_conversion"]
const SETTING_TYPES := ["bool", "int", "float", "string", "enum", "color"]
const RESERVED_IDS := ["comi", "godot", "core", "base", "mods", "game", "res", "user", "builtin", "none"]
const NETWORK := ["content", "client", "mode"]
const MAX_TEXT := 4096

var id := ""
var name := ""
var version := "0.0.0"
var type := "data"
var description := ""
var authors: Array = []
var license := ""
var homepage := ""
var game_version := "*"
var api_version := "*"
var dependencies := {}
var optional_dependencies := {}
var conflicts := {}
var load_after: Array = []
var load_before: Array = []
var priority := 0
var entry := ""
var data: Array = []
var settings: Array = []
var save_version := 1
var network := "content"
var replaces: Array = []
var provides := {}
var services := {}
var optional_services := {}
var tags: Array = []
var icon := ""
var raw := {}

var errors: PackedStringArray = []
var warnings: PackedStringArray = []

func is_valid() -> bool: return errors.is_empty()
func runs_code() -> bool: return type in CODE_TYPES

static func is_valid_id(text: String) -> bool:
	var re := RegEx.create_from_string("^[a-z][a-z0-9_]{1,63}$")
	return re.search(text) != null and not text in RESERVED_IDS

static func from_json_text(text: String, source := "") -> ModManifest:
	var m := ModManifest.new()
	if text.length() > 65536:
		m.errors.append("mod.json is larger than 64 KB")
		return m
	var j := JSON.new()
	if j.parse(text) != OK:
		m.errors.append("mod.json is not valid JSON (line %d: %s)%s" % [j.get_error_line(), j.get_error_message(), (" in " + source) if source != "" else ""])
		return m
	if not j.data is Dictionary:
		m.errors.append("mod.json must hold an object")
		return m
	return from_dict(j.data)

static func from_dict(d: Dictionary) -> ModManifest:
	var m := ModManifest.new()
	m.raw = d.duplicate(true)
	var fmt := int(d.get("manifest_version", FORMAT))
	if fmt > FORMAT: m.errors.append("manifest_version %d is newer than this game understands (%d)" % [fmt, FORMAT])
	m.id = _str(d, "id", m)
	m.name = _str(d, "name", m)
	m.version = _str(d, "version", m, "0.0.0")
	m.type = _str(d, "type", m, "data")
	m.description = _str(d, "description", m)
	m.license = _str(d, "license", m)
	m.homepage = _str(d, "homepage", m)
	m.game_version = _str(d, "game_version", m, "*")
	m.api_version = _str(d, "api_version", m, "*")
	m.entry = _str(d, "entry", m)
	m.icon = _str(d, "icon", m)
	m.network = _str(d, "network", m, "content")
	m.priority = int(d.get("priority", 0)) if typeof(d.get("priority", 0)) in [TYPE_INT, TYPE_FLOAT] else 0
	m.save_version = int(d.get("save_version", 1)) if typeof(d.get("save_version", 1)) in [TYPE_INT, TYPE_FLOAT] else 1
	m.authors = _arr(d, "authors", m)
	m.load_after = _arr(d, "load_after", m)
	m.load_before = _arr(d, "load_before", m)
	m.data = _arr(d, "data", m)
	m.settings = _arr(d, "settings", m)
	m.replaces = _arr(d, "replaces", m)
	m.tags = _arr(d, "tags", m)
	m.dependencies = _dict(d, "dependencies", m)
	m.optional_dependencies = _dict(d, "optional_dependencies", m)
	m.conflicts = _dict(d, "conflicts", m)
	m.provides = _dict(d, "provides", m)
	m.services = _dict(d, "services", m)
	m.optional_services = _dict(d, "optional_services", m)
	m._check()
	return m

func _check() -> void:
	if id == "": errors.append("missing \"id\"")
	elif not is_valid_id(id): errors.append("\"id\" %s must match [a-z][a-z0-9_]{1,63} and not be reserved" % id)
	if name.strip_edges() == "": errors.append("missing \"name\"")
	if not ModSemVer.is_valid(version): errors.append("\"version\" %s is not a semantic version (1.2.3)" % version)
	if not type in TYPES: errors.append("\"type\" must be one of %s" % ", ".join(TYPES))
	if not ModSemVer.is_valid_range(game_version): errors.append("\"game_version\" %s is not a version range" % game_version)
	if not ModSemVer.is_valid_range(api_version): errors.append("\"api_version\" %s is not a version range" % api_version)
	if game_version == "*": warnings.append("\"game_version\" is \"*\": say which game versions this mod was tested with")
	if not network in NETWORK: errors.append("\"network\" must be content, client or mode")
	for pair in [["dependencies", dependencies], ["optional_dependencies", optional_dependencies], ["conflicts", conflicts]]:
		for dep in pair[1]:
			if not is_valid_id(str(dep)) and str(dep) != "comi": errors.append("%s: %s is not a mod id" % [pair[0], dep])
			elif not ModSemVer.is_valid_range(str(pair[1][dep])): errors.append("%s: %s has an invalid range %s" % [pair[0], dep, pair[1][dep]])
			if str(dep) == id: errors.append("%s names the mod itself" % pair[0])
	for dep in dependencies:
		if conflicts.has(dep): errors.append("%s is both a dependency and a conflict" % dep)
	for sv in provides:
		if not ModServiceRegistry.valid_name(str(sv)): errors.append("provides: %s is not a service name (lower case words joined by dots)" % sv)
		elif not ModSemVer.is_valid(str(provides[sv])): errors.append("provides: %s needs a version (1.0.0), not %s" % [sv, provides[sv]])
		if services.has(sv) or optional_services.has(sv): errors.append("provides %s and also needs it" % sv)
	for pair in [["services", services], ["optional_services", optional_services]]:
		for sv in pair[1]:
			if not ModServiceRegistry.valid_name(str(sv)): errors.append("%s: %s is not a service name" % [pair[0], sv])
			elif not ModSemVer.is_valid_range(str(pair[1][sv])): errors.append("%s: %s has an invalid range %s" % [pair[0], sv, pair[1][sv]])
	for key in ["load_after", "load_before", "authors", "tags", "replaces"]:
		for v in get(key):
			if typeof(v) != TYPE_STRING: errors.append("\"%s\" must hold strings" % key)
	if runs_code():
		if entry == "": errors.append("a %s mod needs an \"entry\" script" % type)
	elif entry != "":
		errors.append("a %s mod cannot have an \"entry\" script (only script, overhaul and total_conversion mods run code)" % type)
	for p in [entry, icon]:
		if p != "" and not _safe_rel(p): errors.append("path %s must be relative and stay inside the mod" % p)
	for p in data:
		if typeof(p) != TYPE_STRING or not _safe_rel(p): errors.append("data path %s must be relative and stay inside the mod" % str(p))
		elif not String(p).get_extension().to_lower() in ["json", "cfg", "tres"]: errors.append("data file %s must be .json, .cfg or .tres" % p)
	var keys := {}
	for s in settings:
		if not s is Dictionary or not s.has("key") or not s.has("type"):
			errors.append("each setting needs \"key\" and \"type\"")
			continue
		if keys.has(s.key): errors.append("setting %s is declared twice" % s.key)
		keys[s.key] = true
		if not str(s.type) in SETTING_TYPES: errors.append("setting %s: type must be one of %s" % [s.key, ", ".join(SETTING_TYPES)])
		if str(s.type) == "enum" and not (s.get("options") is Array and not s.options.is_empty()): errors.append("setting %s: an enum needs \"options\"" % s.key)
	if save_version < 1: errors.append("\"save_version\" must be 1 or more")

## Relative path that cannot climb out of the mod (no "..", no drive, no scheme, no backslash).
static func _safe_rel(p: String) -> bool:
	if p == "" or p.begins_with("/") or p.contains("\\") or p.contains(":") or p.contains("\uFFFD"): return false   # U+FFFD: a decoded NUL
	for seg in p.split("/"):
		if seg == ".." or seg == "": return false
	return true

static func _str(d: Dictionary, key: String, m: ModManifest, def := "") -> String:
	if not d.has(key): return def
	if typeof(d[key]) != TYPE_STRING:
		m.errors.append("\"%s\" must be a string" % key)
		return def
	var s: String = d[key]
	if s.length() > MAX_TEXT:
		m.errors.append("\"%s\" is longer than %d characters" % [key, MAX_TEXT])
		return s.substr(0, MAX_TEXT)
	return s

static func _arr(d: Dictionary, key: String, m: ModManifest) -> Array:
	if not d.has(key): return []
	if not d[key] is Array:
		m.errors.append("\"%s\" must be a list" % key)
		return []
	return (d[key] as Array).duplicate(true)

static func _dict(d: Dictionary, key: String, m: ModManifest) -> Dictionary:
	if not d.has(key): return {}
	if not d[key] is Dictionary:
		m.errors.append("\"%s\" must be an object {\"mod_id\": \"range\"}" % key)
		return {}
	return (d[key] as Dictionary).duplicate(true)

## The default value of every declared setting.
func setting_defaults() -> Dictionary:
	var out := {}
	for s in settings:
		if s is Dictionary and s.has("key"): out[s.key] = s.get("default", null)
	return out

func to_dict() -> Dictionary:
	var d := {"manifest_version": FORMAT, "id": id, "name": name, "version": version, "type": type}
	for key in ["description", "license", "homepage", "entry", "icon"]:
		if get(key) != "": d[key] = get(key)
	d["game_version"] = game_version
	d["api_version"] = api_version
	for key in ["dependencies", "optional_dependencies", "conflicts", "provides", "services", "optional_services"]:
		if not (get(key) as Dictionary).is_empty(): d[key] = get(key)
	for key in ["authors", "load_after", "load_before", "data", "settings", "replaces", "tags"]:
		if not (get(key) as Array).is_empty(): d[key] = get(key)
	if priority != 0: d["priority"] = priority
	if save_version != 1: d["save_version"] = save_version
	if network != "content": d["network"] = network
	return d

func display_name() -> String:
	return name if name != "" else id
