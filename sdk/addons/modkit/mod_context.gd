class_name ModContext
extends RefCounted
## What a mod gets from the game: everything here is scoped to the mod, so when the mod is shut
## down the manager removes its listeners, hooks, registry entries and nodes in one call
## (`cleanup`). Script mods receive it in `_mod_init(ctx)`; data mods are applied through it.
##
## ```gdscript
## func _mod_init(ctx: ModContext) -> void:
##     ctx.on("actor.died", _on_died)
##     ctx.modify("combat.damage_taken", func(amount, args): return amount * 0.5)
##     ctx.register("weapons", "laser_rifle", {...})
##     var state := ctx.save.load_slot()
## ```

var id := ""
var manifest: ModManifest
var logger: ModLogger
var api: Object                 # the host's public API (CoMI: ModAPI)
var events: ModEventBus
var hooks: ModHookBus
var registries := {}            # name -> ModContentRegistry
var save: ModSaveStore
var root_path := ""             # the mod's files: res://mods/<id>/ or user://mods/<id>/
var manager                     # ModManager (for services; mods should prefer `api`)
var _subs: Array[int] = []
var _hooks: Array[int] = []
var _nodes: Array = []
var _settings := {}
var _cleanups: Array[Callable] = []

## Absolute path of a file of the mod.
func path(rel: String) -> String:
	return root_path.path_join(rel)

## A file of the mod as text / JSON / resource.
func read_text(rel: String) -> String:
	var p := path(rel)
	return FileAccess.get_file_as_string(p) if FileAccess.file_exists(p) else ""

func load_json(rel: String) -> Variant:
	return JSON.parse_string(read_text(rel))

## Inside a mounted pack (res://) this is load(). A mod in a folder or a flat zip has its files in
## user://, where nothing was imported: images, sounds and glTF models are then read from the raw
## file (png/jpg/webp/svg, ogg/wav/mp3, glb/gltf); other kinds need a pack (.pck / pack zip).
func load_resource(rel: String) -> Resource:
	var p := path(rel)
	if p.begins_with("res://") or ResourceLoader.exists(p): return load(p)
	return load_raw(p)

static func load_raw(p: String) -> Resource:
	if not FileAccess.file_exists(p): return null
	match p.get_extension().to_lower():
		"png", "jpg", "jpeg", "webp", "svg", "bmp", "tga":
			var img := Image.load_from_file(p)
			return ImageTexture.create_from_image(img) if img else null
		"ogg": return AudioStreamOggVorbis.load_from_file(p)
		"wav": return AudioStreamWAV.load_from_file(p)
		"mp3": return AudioStreamMP3.load_from_file(p)
		"glb", "gltf":
			var doc := GLTFDocument.new()
			var st := GLTFState.new()
			if doc.append_from_file(p, st) != OK: return null
			var scene := PackedScene.new()
			var root := doc.generate_scene(st)
			for c in root.find_children("*", "", true, false): c.owner = root
			scene.pack(root)
			root.free()
			return scene
	return null

# ---------------------------------------------------------------- events
## Listens to an event; `filter`: Dictionary of payload values or Callable(payload) -> bool.
func on(event: String, cb: Callable, priority := 0, filter: Variant = null) -> int:
	var h := events.subscribe(event, cb, priority, id, filter)
	_subs.append(h)
	return h

func off(handle: int) -> void:
	events.unsubscribe(handle)
	_subs.erase(handle)

## Emits an event of this mod (convention: "<mod_id>.<name>").
func emit(event: String, payload := {}) -> void:
	events.emit(event, payload)

# ---------------------------------------------------------------- hooks
func before(hook: String, cb: Callable, priority := 0, condition: Variant = null) -> int:
	return _hook(hook, ModHookBus.Phase.BEFORE, cb, priority, condition)

func modify(hook: String, cb: Callable, priority := 0, condition: Variant = null) -> int:
	return _hook(hook, ModHookBus.Phase.MODIFY, cb, priority, condition)

func after(hook: String, cb: Callable, priority := 0, condition: Variant = null) -> int:
	return _hook(hook, ModHookBus.Phase.AFTER, cb, priority, condition)

## Takes over an operation (at most one mod does; the others are listed as conflicts).
func replace(hook: String, cb: Callable, priority := 0, condition: Variant = null) -> int:
	return _hook(hook, ModHookBus.Phase.REPLACE, cb, priority, condition)

func unhook(handle: int) -> void:
	hooks.remove(handle)
	_hooks.erase(handle)

func _hook(hook: String, phase: int, cb: Callable, priority: int, condition: Variant) -> int:
	if not hooks.is_declared(hook): logger.warn("hook %s is not a hook point of this game version" % hook)
	var h := hooks.add(hook, phase, cb, priority, id, condition)
	if h >= 0: _hooks.append(h)
	return h

# ---------------------------------------------------------------- content
func registry(name: String) -> ModContentRegistry:
	return registries.get(name)

## Adds `local_id` (becomes "<mod_id>:<local_id>") to a registry. Returns the full id or "".
func register(registry_name: String, local_id: String, data: Dictionary) -> String:
	var r := registry(registry_name)
	if r == null:
		logger.error("no registry \"%s\"" % registry_name)
		return ""
	var full := r.register(id, local_id, data)
	if full == "": logger.error(r.last_error)
	return full

func override(registry_name: String, full_id: String, data: Dictionary) -> bool:
	var r := registry(registry_name)
	if r == null:
		logger.error("no registry \"%s\"" % registry_name)
		return false
	var ok := r.override(id, full_id, data)
	if not ok: logger.error(r.last_error)
	return ok

func patch(registry_name: String, full_id: String, fields: Dictionary) -> bool:
	var r := registry(registry_name)
	if r == null:
		logger.error("no registry \"%s\"" % registry_name)
		return false
	var ok := r.patch(id, full_id, fields)
	if not ok: logger.error(r.last_error)
	return ok

func remove(registry_name: String, full_id: String) -> bool:
	var r := registry(registry_name)
	if r == null:
		logger.error("no registry \"%s\"" % registry_name)
		return false
	var ok := r.remove(id, full_id)
	if not ok: logger.error(r.last_error)
	return ok

## Applies a data file: {"registry": "weapons", "entries": {...}, "overrides": {...},
## "patches": {...}, "remove": [...]} or {"ops": [{"op", "registry", "id", "data"}, ...]}.
## Returns the number of operations that failed.
func apply_data(doc: Variant, source := "") -> int:
	var failed := 0
	var docs: Array = doc if doc is Array else [doc]
	for d in docs:
		if not d is Dictionary:
			logger.error("%s: a data file holds objects" % source)
			failed += 1
			continue
		if d.has("ops"):
			for op in d.ops:
				if not op is Dictionary or not _op(str(op.get("op", "")), str(op.get("registry", d.get("registry", ""))), str(op.get("id", "")), op.get("data", {})):
					failed += 1
			continue
		var reg := str(d.get("registry", ""))
		for local in d.get("entries", {}):
			if register(reg, str(local), d.entries[local]) == "": failed += 1
		for full in d.get("overrides", {}):
			if not override(reg, str(full), d.overrides[full]): failed += 1
		for full in d.get("patches", {}):
			if not patch(reg, str(full), d.patches[full]): failed += 1
		for full in d.get("remove", []):
			if not remove(reg, str(full)): failed += 1
	return failed

func _op(op: String, reg: String, target: String, data: Variant) -> bool:
	var dd: Dictionary = data if data is Dictionary else {}
	match op:
		"register": return register(reg, target, dd) != ""
		"override": return override(reg, target, dd)
		"patch": return patch(reg, target, dd)
		"remove": return remove(reg, target)
	logger.error("unknown data operation \"%s\"" % op)
	return false

# ---------------------------------------------------------------- nodes and systems
## Adds a node the mod owns (freed when the mod shuts down). Parent defaults to the mods' root.
func add_node(node: Node, parent: Node = null) -> Node:
	if parent == null and manager: parent = manager.mod_root(id)
	if parent: parent.add_child(node)
	_nodes.append(node)
	return node

## Something to run when the mod shuts down.
func on_cleanup(cb: Callable) -> void:
	_cleanups.append(cb)

# ---------------------------------------------------------------- settings
func setting(key: String) -> Variant:
	return _settings.get(key, manifest.setting_defaults().get(key))

func settings() -> Dictionary:
	var out := manifest.setting_defaults()
	out.merge(_settings, true)
	return out

## Changes a setting (validated against the manifest), saves it and tells the mod.
func set_setting(key: String, value: Variant) -> bool:
	var spec := {}
	for s in manifest.settings:
		if s is Dictionary and s.get("key") == key: spec = s
	if spec.is_empty():
		logger.warn("unknown setting %s" % key)
		return false
	var v = coerce_setting(spec, value)
	if v == null: return false
	_settings[key] = v
	save.save_slot(_settings, "settings")
	if manager and manager.has_method("notify_setting"): manager.notify_setting(id, key, v)
	return true

func load_settings() -> void:
	_settings = save.load_slot("settings", {})

static func coerce_setting(spec: Dictionary, value: Variant) -> Variant:
	match str(spec.get("type")):
		"bool": return bool(value)
		"int":
			var i := int(value)
			if spec.has("min"): i = maxi(i, int(spec.min))
			if spec.has("max"): i = mini(i, int(spec.max))
			return i
		"float":
			var f := float(value)
			if spec.has("min"): f = maxf(f, float(spec.min))
			if spec.has("max"): f = minf(f, float(spec.max))
			return f
		"string": return str(value).substr(0, 1024)
		"enum": return value if value in spec.get("options", []) else null
		# kept as "#rrggbbaa" so it survives the JSON store; the mod reads Color(ctx.setting(key))
		"color":
			if value is Color: return (value as Color).to_html()
			if value is String and Color.html_is_valid(value): return Color.html(value).to_html()
			return null
	return null

# ---------------------------------------------------------------- lifecycle
## Removes everything the mod added (called by the manager).
func cleanup() -> void:
	for cb in _cleanups:
		if cb.is_valid(): cb.call()
	_cleanups.clear()
	events.unsubscribe_owner(id)
	hooks.remove_owner(id)
	for r in registries.values(): (r as ModContentRegistry).revert_owner(id)
	for n in _nodes:
		if is_instance_valid(n): n.queue_free()
	_nodes.clear()
	_subs.clear()
	_hooks.clear()
