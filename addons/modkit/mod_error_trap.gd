class_name ModErrorTrap
extends Logger
## Catches engine and script errors (Godot's Logger, 4.5+) and charges each to the mod whose file
## raised it, by path prefix (res://mods/<id>/, user://mods/<id>/). GDScript cannot catch errors,
## so this is how a failing mod is noticed: its log fills, its error count rises, and the manager
## can mark it FAILED and suggest disabling it.

var _mutex := Mutex.new()
var _prefixes := {}      # path prefix -> mod id
var _pending: Array = []  # [mod id, text], drained on the main thread

func watch(prefix: String, mod_id: String) -> void:
	_mutex.lock()
	_prefixes[prefix] = mod_id
	_mutex.unlock()

func unwatch_mod(mod_id: String) -> void:
	_mutex.lock()
	for p in _prefixes.keys():
		if _prefixes[p] == mod_id: _prefixes.erase(p)
	_mutex.unlock()

func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, backtraces: Array[ScriptBacktrace]) -> void:
	var owner := _owner_of(file)
	if owner == "":
		for bt in backtraces:   # an engine error raised from a mod's script call
			for i in bt.get_frame_count():
				owner = _owner_of(bt.get_frame_file(i))
				if owner != "": break
			if owner != "": break
	if owner == "": return
	var text := "%s%s (%s:%d in %s)" % [code, (": " + rationale) if rationale != "" else "", file.get_file(), line, function]
	if error_type == ERROR_TYPE_WARNING: text = "warning: " + text
	_mutex.lock()
	_pending.append([owner, text, error_type])
	_mutex.unlock()

func _owner_of(file: String) -> String:
	if file == "": return ""
	_mutex.lock()
	var found := ""
	for p in _prefixes:
		if file.begins_with(p):
			found = _prefixes[p]
			break
	_mutex.unlock()
	return found

## [[mod id, text, error_type], ...] since the last call.
func drain() -> Array:
	_mutex.lock()
	var out := _pending
	_pending = []
	_mutex.unlock()
	return out
