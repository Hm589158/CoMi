class_name ModContentRegistry
extends RefCounted
## A registry of game content (weapons, characters, skills, ...): id -> Dictionary.
##
## - The backing `store` can be the host's own table (bind it to the Dictionary the game reads),
##   so game code keeps doing `TABLE[id]` and sees modded content with no extra lookup.
## - Ids are namespaced `mod_id:local_id`. The host's original ids (no colon) belong to
##   `base_namespace`. A mod registers new ids only in its own namespace.
## - Operations: register (new id), override (replace an entry), patch (deep-merge fields),
##   remove. Each is recorded per id as a layer over the original value, so a mod's operations can
##   be undone at any time (`revert_owner`) and the others recomputed in load order.
## - Inheritance: with `inherit_field` set (e.g. "base"), a registered entry may name an existing
##   entry to start from ({"base": "weapon_005", "Name": "Laser"}): it gets a copy of that entry's
##   fields, then its own. `default_base` is used when the entry names none.
## - `schema` checks entries: {required: [fields], defaults: {field: value}, types: {field: TYPE_*}}.
## - Two mods overriding or patching the same field is not an error (load order decides) but is
##   listed in `conflicts` for the Mod Manager.

signal changed(id: String)

const ABSENT := "__absent__"

var name := ""
var base_namespace := "base"
var store: Dictionary = {}
var schema := {}
var allow_override_base := true
var allow_remove_base := true
var inherit_field := ""
var default_base := ""
var id_field := ""             # a field that holds the entry's own id (set on register)
var conflicts: Array = []      # {id, field, mods: [a, b]}
var _base := {}                # id -> deep copy of the value before any mod touched it (or ABSENT)
var _layers := {}              # id -> Array of {owner, op, data}
var _owned := {}               # id -> owner that registered it

func _init(p_name := "", p_store: Variant = null, p_base_ns := "base") -> void:
	name = p_name
	if p_store is Dictionary: store = p_store
	base_namespace = p_base_ns

static func make_id(ns: String, local: String) -> String:
	return local if local.contains(":") else "%s:%s" % [ns, local]

func namespace_of(id: String) -> String:
	var i := id.find(":")
	return id.substr(0, i) if i >= 0 else base_namespace

func has(id: String) -> bool: return store.has(id)
func get_entry(id: String, default: Variant = null) -> Variant: return store.get(id, default)
func ids() -> Array: return store.keys()
func size() -> int: return store.size()
func owner_of(id: String) -> String: return _owned.get(id, "" if store.has(id) else "?")
## Ids whose current value differs from the original because of mods.
func modified_ids() -> Array: return _layers.keys()

## Entries of one namespace (a mod's own content, or base_namespace for the original content).
func ids_in(ns: String) -> Array:
	return store.keys().filter(func(k): return namespace_of(str(k)) == ns)

# ---------------------------------------------------------------- operations
## Adds `local_id` in `owner`'s namespace. Returns the full id, or "" (see errors via `last_error`).
var last_error := ""
func register(owner: String, local_id: String, data: Dictionary) -> String:
	last_error = ""
	if local_id.contains(":") and namespace_of(local_id) != owner:
		last_error = "%s: %s may only add ids in its own namespace (%s:...)" % [name, owner, owner]
		return ""
	var id := make_id(owner, local_id)
	if store.has(id) and _owned.get(id, "") != owner:
		last_error = "%s: %s already exists" % [name, id]
		return ""
	var entry := _apply_schema(_inherit(data))
	if last_error != "": return ""
	if id_field != "": entry[id_field] = id
	_push(id, owner, "register", entry)
	_owned[id] = owner
	return id

## Replaces an existing entry (the original or another mod's).
func override(owner: String, id: String, data: Dictionary) -> bool:
	last_error = ""
	if not store.has(id):
		last_error = "%s: cannot override %s, it does not exist" % [name, id]
		return false
	if namespace_of(id) == base_namespace and not allow_override_base:
		last_error = "%s: original entries cannot be replaced" % name
		return false
	var entry := _apply_schema(data)
	if last_error != "": return false
	_note_conflict(id, owner, data.keys())
	_push(id, owner, "override", entry)
	return true

## Deep-merges `fields` into an existing entry.
func patch(owner: String, id: String, fields: Dictionary) -> bool:
	last_error = ""
	if not store.has(id):
		last_error = "%s: cannot patch %s, it does not exist" % [name, id]
		return false
	_note_conflict(id, owner, fields.keys())
	_push(id, owner, "patch", fields.duplicate(true))
	return true

func remove(owner: String, id: String) -> bool:
	last_error = ""
	if not store.has(id):
		last_error = "%s: cannot remove %s, it does not exist" % [name, id]
		return false
	if namespace_of(id) == base_namespace and not allow_remove_base:
		last_error = "%s: original entries cannot be removed" % name
		return false
	_push(id, owner, "remove", {})
	return true

## Undoes every operation of `owner` and recomputes the affected entries.
func revert_owner(owner: String) -> int:
	var n := 0
	for id in _layers.keys():
		var layers: Array = _layers[id]
		var keep := layers.filter(func(l): return l.owner != owner)
		if keep.size() == layers.size(): continue
		n += layers.size() - keep.size()
		_layers[id] = keep
		_recompute(id)
		if keep.is_empty():
			_layers.erase(id)
			_base.erase(id)
	for id in _owned.keys():
		if _owned[id] == owner: _owned.erase(id)
	conflicts = conflicts.filter(func(c): return not owner in c.mods)
	return n

## The entry as it was before mods (null if a mod added it).
func original(id: String) -> Variant:
	if not _base.has(id): return store.get(id)
	return null if str(_base[id]) == ABSENT else _base[id]

## Validation of one entry against the schema (errors as text).
func validate(data: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	for f in schema.get("required", []):
		if not data.has(f): out.append("missing field \"%s\"" % f)
	var types: Dictionary = schema.get("types", {})
	for f in types:
		if data.has(f) and typeof(data[f]) != types[f] and not (types[f] == TYPE_FLOAT and typeof(data[f]) == TYPE_INT):
			out.append("field \"%s\" must be %s" % [f, type_string(types[f])])
	return out

# ---------------------------------------------------------------- internals
func _inherit(data: Dictionary) -> Dictionary:
	if inherit_field == "": return data
	var base_id := str(data.get(inherit_field, default_base))
	if base_id == "": return data
	if not store.has(base_id) or not store[base_id] is Dictionary:
		last_error = "%s: base entry %s does not exist" % [name, base_id]
		return data
	var out: Dictionary = (store[base_id] as Dictionary).duplicate(true)
	out.merge(data.duplicate(true), true)
	out.erase(inherit_field)
	return out

func _apply_schema(data: Dictionary) -> Dictionary:
	if last_error != "": return data
	var entry := (schema.get("defaults", {}) as Dictionary).duplicate(true)
	entry.merge(data.duplicate(true), true)
	var errs := validate(entry)
	if not errs.is_empty(): last_error = "%s: %s" % [name, "; ".join(errs)]
	return entry

func _push(id: String, owner: String, op: String, data: Dictionary) -> void:
	if not _base.has(id):
		_base[id] = store[id].duplicate(true) if store.has(id) and store[id] is Dictionary else (store.get(id) if store.has(id) else ABSENT)
	if not _layers.has(id): _layers[id] = []
	_layers[id].append({"owner": owner, "op": op, "data": data})
	_recompute(id)

func _recompute(id: String) -> void:
	var v: Variant = _base.get(id, ABSENT)
	v = v.duplicate(true) if v is Dictionary else v
	for l in _layers.get(id, []):
		match String(l.op):
			"register", "override": v = (l.data as Dictionary).duplicate(true)
			"patch":
				if v is Dictionary: _deep_merge(v, l.data)
			"remove": v = ABSENT
	if v is String and v == ABSENT: store.erase(id)
	else: store[id] = v
	changed.emit(id)

static func _deep_merge(into: Dictionary, from: Dictionary) -> void:
	for k in from:
		if into.get(k) is Dictionary and from[k] is Dictionary: _deep_merge(into[k], from[k])
		elif from[k] == null: into.erase(k)
		else: into[k] = from[k] if not (from[k] is Dictionary or from[k] is Array) else from[k].duplicate(true)

func _note_conflict(id: String, owner: String, fields: Array) -> void:
	for l in _layers.get(id, []):
		if l.owner == owner or l.op == "register": continue
		for f in fields:
			if l.op == "override" or (l.data as Dictionary).has(f):
				conflicts.append({"registry": name, "id": id, "field": str(f), "mods": [l.owner, owner]})
				break
