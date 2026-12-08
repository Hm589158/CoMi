class_name ModSaveStore
extends RefCounted
## One mod's saved data, in its own folder `<data_dir>/<mod_id>/`, apart from the game's save and
## from every other mod.
##
## Each named slot is a JSON file:
##   {"mod": id, "mod_version": "1.2.0", "save_version": 2, "saved_at": unix, "data": {...}}
## - Versioning: `save_version` comes from the manifest. Older data goes through the migration
##   steps the mod registered (`add_migration(from, callable)`, each step from -> from + 1), after a
##   backup; data newer than the mod (a downgrade) is not touched and loads read-only.
## - Writes go to a temporary file first, then replace the old one; the previous versions are kept
##   as `<slot>.bak1..3`.
## - A mod that is uninstalled or disabled keeps its folder: nothing is deleted automatically.

const BACKUPS := 3
const INDEX := "_index.json"

var mod_id := ""
var mod_version := "0.0.0"
var save_version := 1
var dir := ""
var data_root := ""
var read_only_slots := {}   # slot -> reason (data from a newer version of the mod)
var _migrations := {}       # from_version -> Callable(data: Dictionary) -> Dictionary
var logger: ModLogger

func _init(p_root: String, id: String, version: String, p_save_version: int, p_logger: ModLogger = null) -> void:
	data_root = p_root
	mod_id = id
	mod_version = version
	save_version = maxi(1, p_save_version)
	dir = p_root.path_join(id)
	logger = p_logger

## Registers the step that turns save_version `from` data into `from + 1` data.
func add_migration(from: int, step: Callable) -> void:
	_migrations[from] = step

func slot_path(slot := "state") -> String:
	return dir.path_join(_safe(slot) + ".json")

func has_slot(slot := "state") -> bool:
	return FileAccess.file_exists(slot_path(slot))

## The slot's data (migrated to the current save_version), or `default` if there is none.
func load_slot(slot := "state", default := {}) -> Dictionary:
	var p := slot_path(slot)
	if not FileAccess.file_exists(p): return default.duplicate(true)
	var doc := _read(p)
	if doc.is_empty():
		_log_warn("%s is damaged; trying its backups" % p.get_file())
		for i in range(1, BACKUPS + 1):
			doc = _read(p + ".bak%d" % i)
			if not doc.is_empty():
				_log_warn("restored %s from backup %d" % [slot, i])
				break
		if doc.is_empty(): return default.duplicate(true)
	var v := int(doc.get("save_version", 1))
	var data: Dictionary = doc.get("data", {}) if doc.get("data") is Dictionary else {}
	if v > save_version:
		read_only_slots[slot] = "saved by a newer version of the mod (save version %d > %d)" % [v, save_version]
		_log_warn("%s: %s; not changing it" % [slot, read_only_slots[slot]])
		return data
	if v < save_version:
		_backup(p, true)
		while v < save_version:
			if not _migrations.has(v):
				_log_warn("%s: no migration from save version %d; keeping the data as it is" % [slot, v])
				break
			data = _migrations[v].call(data)
			v += 1
		if v == save_version:
			_write(p, data)
			if logger: logger.info("%s migrated to save version %d" % [slot, save_version])
	return data

func save_slot(data: Dictionary, slot := "state") -> Error:
	if read_only_slots.has(slot):
		_log_warn("%s not saved: %s" % [slot, read_only_slots[slot]])
		return ERR_FILE_NO_PERMISSION
	var p := slot_path(slot)
	if FileAccess.file_exists(p): _backup(p, false)
	return _write(p, data)

func delete_slot(slot := "state") -> void:
	var p := slot_path(slot)
	if FileAccess.file_exists(p): _backup(p, false)
	DirAccess.remove_absolute(p)

func slots() -> Array:
	var out := []
	var d := DirAccess.open(dir)
	if d == null: return out
	for f in d.get_files():
		if f.ends_with(".json"): out.append(f.get_basename())
	return out

## [{slot, index, saved_at}] of the kept backups.
func backups(slot := "state") -> Array:
	var out := []
	for i in range(1, BACKUPS + 1):
		var p := slot_path(slot) + ".bak%d" % i
		if FileAccess.file_exists(p): out.append({"slot": slot, "index": i, "saved_at": int(_read(p).get("saved_at", 0))})
	return out

func restore_backup(slot: String, index: int) -> bool:
	var p := slot_path(slot)
	var b := p + ".bak%d" % index
	if not FileAccess.file_exists(b): return false
	var doc := _read(b)
	if doc.is_empty(): return false
	DirAccess.copy_absolute(b, p)
	read_only_slots.erase(slot)
	return true

# ---------------------------------------------------------------- the index of mods with saved data
## Records that this mod has saved data (for missing-mod detection).
func touch_index() -> void:
	var p := data_root.path_join(INDEX)
	var idx := read_index(data_root)
	idx[mod_id] = {"version": mod_version, "save_version": save_version, "seen": int(Time.get_unix_time_from_system())}
	DirAccess.make_dir_recursive_absolute(data_root)
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(idx, "\t"))

static func read_index(root: String) -> Dictionary:
	var p := root.path_join(INDEX)
	if not FileAccess.file_exists(p): return {}
	var j = JSON.parse_string(FileAccess.get_file_as_string(p))
	return j if j is Dictionary else {}

# ---------------------------------------------------------------- internals
func _read(p: String) -> Dictionary:
	if not FileAccess.file_exists(p): return {}
	var j = JSON.parse_string(FileAccess.get_file_as_string(p))
	return j if j is Dictionary and j.has("data") else {}

func _write(p: String, data: Dictionary) -> Error:
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var doc := {"mod": mod_id, "mod_version": mod_version, "save_version": save_version,
		"saved_at": int(Time.get_unix_time_from_system()), "data": data}
	var tmp := p + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null: return FileAccess.get_open_error()
	f.store_string(JSON.stringify(doc, "\t"))
	f.close()
	var err := DirAccess.rename_absolute(tmp, p)
	if err != OK: return err
	touch_index()
	return OK

## Shifts .bak1 -> .bak2 -> .bak3 and copies the current file to .bak1 (or `.premigrate`).
func _backup(p: String, premigrate: bool) -> void:
	if premigrate:
		DirAccess.copy_absolute(p, p + ".premigrate")
		return
	for i in range(BACKUPS - 1, 0, -1):
		var src := p + ".bak%d" % i
		if FileAccess.file_exists(src): DirAccess.copy_absolute(src, p + ".bak%d" % (i + 1))
	DirAccess.copy_absolute(p, p + ".bak1")

static func _safe(slot: String) -> String:
	var out := ""
	for ch in slot.to_lower():
		out += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-" else "_"
	return out if out != "" else "state"

func _log_warn(msg: String) -> void:
	if logger: logger.warn(msg)
	else: push_warning("[mod:%s] %s" % [mod_id, msg])
