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
var services: ModServiceRegistry
var registries := {}            # name -> ModContentRegistry
var save: ModSaveStore
var root_path := ""             # the mod's files: res://mods/<id>/ or user://mods/<id>/
var manager                     # ModManager (for services; mods should prefer `api`)
var _subs: Array[int] = []
var _hooks: Array[int] = []
var _nodes: Array = []
var _settings := {}
var _cleanups: Array = []   # [Callable, WeakRef or null]: run at shutdown (skipped once the WeakRef is gone)
var _prune_at := 64         # tidy _nodes / _cleanups of freed things when they grow past this
var _own_registries: Array = []  # names of registries this mod created
var _signals: Array = []         # [Signal, Callable] connected through connect_to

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

## A copy of `data` where every text starting with "./" names a file of this mod ("./brains/
## guard.gd" -> "<root_path>brains/guard.gd"), wherever the mod is installed (a folder, a zip, a
## pack). Entries given to register / override / patch and data files go through it.
func local_paths(data: Variant) -> Variant:
	if data is String:
		return path((data as String).substr(2)) if (data as String).begins_with("./") else data
	if data is Dictionary:
		var out := {}
		for k in data: out[k] = local_paths(data[k])
		return out
	if data is Array:
		return (data as Array).map(func(x): return local_paths(x))
	return data

const CODE_EXT := ["gd", "gdc", "cs"]
const SCENE_EXT := ["tscn", "scn", "tres", "res"]

## Why `data` may not go in a registry ("" when it may). An entry can name scripts (a brain, an
## ability, a weapon behavior): the game's own, and a mod's own only when that mod runs code (the
## player trusted it). A data mod naming another mod's script would run code nobody trusted; a
## scene or resource of another mod's folder could carry one.
func script_problem(data: Variant, depth := 0) -> String:
	if depth > 24: return "entry nested too deep"
	if data is Dictionary:
		for k in data:
			var p := script_problem(data[k], depth + 1)
			if p != "": return p
	elif data is Array:
		for x in data:
			var p := script_problem(x, depth + 1)
			if p != "": return p
	elif data is String:
		var s := data as String
		var ext := s.get_extension().to_lower()
		if not (ext in CODE_EXT or ext in SCENE_EXT): return ""
		var own := root_path != "" and s.begins_with(root_path)
		var in_mods := s.begins_with("user://") or s.begins_with("res://mods/") \
			or (manager != null and (s.begins_with(str(manager.builtin_dir) + "/") or s.begins_with(str(manager.user_dir) + "/")))
		if ext in CODE_EXT:
			if own and manifest != null and manifest.runs_code(): return ""
			if not own and not in_mods and s.begins_with("res://"): return ""
			return "%s: an entry names the game's scripts, or its own mod's when that mod runs code (type script, overhaul, total_conversion)" % s
		if in_mods and not own: return "%s: an entry may not name a scene or resource of another mod" % s
	return ""

## Adds `local_id` (becomes "<mod_id>:<local_id>") to a registry. Returns the full id or "".
func register(registry_name: String, local_id: String, data: Dictionary) -> String:
	var r := registry(registry_name)
	if r == null:
		logger.error("no registry \"%s\"" % registry_name)
		return ""
	data = local_paths(data)
	var bad := script_problem(data)
	if bad != "":
		logger.error("%s %s: %s" % [registry_name, local_id, bad])
		return ""
	var full := r.register(id, local_id, data)
	if full == "": logger.error(r.last_error)
	return full

func override(registry_name: String, full_id: String, data: Dictionary) -> bool:
	var r := registry(registry_name)
	if r == null:
		logger.error("no registry \"%s\"" % registry_name)
		return false
	data = local_paths(data)
	var bad := script_problem(data)
	if bad != "":
		logger.error("%s %s: %s" % [registry_name, full_id, bad])
		return false
	var ok := r.override(id, full_id, data)
	if not ok: logger.error(r.last_error)
	return ok

func patch(registry_name: String, full_id: String, fields: Dictionary) -> bool:
	var r := registry(registry_name)
	if r == null:
		logger.error("no registry \"%s\"" % registry_name)
		return false
	fields = local_paths(fields)
	var bad := script_problem(fields)
	if bad != "":
		logger.error("%s %s: %s" % [registry_name, full_id, bad])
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

# ---------------------------------------------------------------- services and systems
## Offers a service to other mods (and the game): any object, Callable or value. `name` may be
## local ("waves") or dotted ("waves.spawner"); declare it in mod.json "provides" so the resolver
## loads this mod before the mods that need it. `version` defaults to that declaration, else the
## mod's version. Withdrawn when the mod shuts down.
func provide(name: String, impl: Variant, version := "", doc := "") -> bool:
	if version == "": version = str(manifest.provides.get(name, manifest.version))
	if not manifest.provides.has(name): logger.warn("service %s is not declared in mod.json \"provides\": mods that need it may load first" % name)
	var ok := services.provide(id, name, impl, version, doc)
	if not ok: logger.error(services.last_error)
	return ok

## A service by name (the game's "comi.*" ones or a mod's), or null when nobody provides it, it is
## switched off, or its version is outside `range`. Declare the ones you need in mod.json "services".
func service(name: String, range := "") -> Variant:
	return services.get_impl(name, range)

## Calls `cb(impl)` when the service appears (at once when it is already there): for optional
## integrations ("optional_services" in mod.json keeps the order too).
func when_service(name: String, cb: Callable, range := "") -> void:
	services.when_available(id, name, cb, range)

## Puts this mod's implementation over an existing service or system of the game or another mod.
## Several mods may replace the same one: the last to load answers. Undone at shutdown. To be the
## only mod that does, also list it in mod.json "replaces" (the resolver then refuses a second one).
func replace_service(name: String, impl: Variant) -> bool:
	var ok := services.replace(id, name, impl)
	if not ok: logger.error(services.last_error)
	return ok

## Switches a system of the game (e.g. "comi.tasks") or a mod off while this mod runs.
func disable(system: String, reason := "") -> void:
	if not services.has(system): logger.warn("%s is not a system or service of this game version" % system)
	services.set_enabled(id, system, false, reason if reason != "" else manifest.display_name())

## Takes back this mod's switch-off (others may still keep it off).
func enable(system: String) -> void:
	services.set_enabled(id, system, true)

func is_enabled(system: String) -> bool:
	return services.enabled(system)

# ---------------------------------------------------------------- this mod's own extension points
## Declares a hook point of this mod ("<mod_id>.<local>"): other mods take part in it with
## before/modify/after/replace; run it with `hooks.run(...)` / `hooks.modify(...)`. Returns the name.
func declare_hook(local: String, cancellable := false, doc := "", args := {}, value_doc := "") -> String:
	var full := _own(local)
	hooks.declare(full, cancellable, doc, args, value_doc, id)
	return full

## Declares an event this mod emits ("<mod_id>.<local>"), for the docs and checks. Returns the name.
func declare_event(local: String, doc := "", payload := {}) -> String:
	var full := _own(local)
	events.declare(full, doc, payload, id)
	return full

## Creates a content registry of this mod ("<mod_id>.<local>"): other mods register entries in it
## with ctx.register / data files like in the game's. Returns it (removed when this mod shuts down).
func create_registry(local: String, schema := {}) -> ModContentRegistry:
	var full := _own(local)
	if registries.has(full): return registries[full]
	var r := ModContentRegistry.new(full, {}, id)
	r.schema = schema
	registries[full] = r
	_own_registries.append(full)
	return r

func _own(local: String) -> String:
	return local if local.begins_with(id + ".") else "%s.%s" % [id, local]

# ---------------------------------------------------------------- nodes and systems
## Adds a node the mod owns (freed when the mod shuts down). Parent defaults to the mods' root.
func add_node(node: Node, parent: Node = null) -> Node:
	if parent == null and manager: parent = manager.mod_root(id)
	if parent: parent.add_child(node)
	_nodes.append(node)
	_grew()
	return node

## Something to run when the mod shuts down. With `while_alive`, only while that object still
## exists: the entry is dropped once it is freed (a fighter that died, a match that ended), so a mod
## spawning thousands of things over a session does not pile up callbacks.
func on_cleanup(cb: Callable, while_alive: Object = null) -> void:
	_cleanups.append([cb, weakref(while_alive) if while_alive else null])
	_grew()

func _grew() -> void:
	if _nodes.size() + _cleanups.size() < _prune_at: return
	_nodes = _nodes.filter(func(n): return is_instance_valid(n))
	_cleanups = _cleanups.filter(func(e): return e[1] == null or e[1].get_ref() != null)
	_prune_at = maxi(64, (_nodes.size() + _cleanups.size()) * 2)

## Attaches a component (any Node; a ModComponent gets `host` and `ctx`) to a node of the game
## under "<mod_id>:<local_id>". Detached when the mod shuts down. See ModComponent.
func attach(host_node: Node, comp: Node, local_id: String) -> Node:
	var c := ModComponent.attach(host_node, comp, ModContentRegistry.make_id(id, local_id), self)
	if c:
		_nodes.append(c)
		_grew()
	return c

## The component of this mod (local id) or of any mod (full id) on a node, or null.
func component(host_node: Node, comp_id: String) -> Node:
	return ModComponent.find(host_node, ModContentRegistry.make_id(id, comp_id))

## A timer owned by the mod: `cb()` after `seconds` (again and again when `repeat`). Pauses with the
## game unless `always`. Freed at shutdown.
func timer(seconds: float, cb: Callable, repeat := false, always := false) -> Timer:
	var t := Timer.new()
	t.wait_time = maxf(0.001, seconds)
	t.one_shot = not repeat
	if always: t.process_mode = Node.PROCESS_MODE_ALWAYS
	t.timeout.connect(cb)
	if not repeat: t.timeout.connect(t.queue_free)
	add_node(t)
	t.start()
	return t

## Connects to a signal of the game (or anything) and disconnects at shutdown.
func connect_to(sig: Signal, cb: Callable, flags := 0) -> void:
	if sig.is_connected(cb): return
	sig.connect(cb, flags)
	_signals.append([sig, cb])

## Keeps a Node or a Resource alive while the mod runs; a Node is freed at shutdown.
func track(obj: Object) -> Object:
	if obj is Node: _keep(obj)
	else: on_cleanup(func(): obj = null)
	return obj

func _keep(n: Node) -> void:
	_nodes.append(n)
	_grew()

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
	for e in _cleanups:
		var cb: Callable = e[0]
		if (e[1] == null or e[1].get_ref() != null) and cb.is_valid(): cb.call()
	_cleanups.clear()
	for pair in _signals:
		var sg: Signal = pair[0]
		if not sg.is_null() and is_instance_valid(sg.get_object()) and sg.is_connected(pair[1]): sg.disconnect(pair[1])
	_signals.clear()
	events.unsubscribe_owner(id)
	events.undeclare_owner(id)
	hooks.remove_owner(id)
	hooks.undeclare_owner(id)
	if services: services.revert_owner(id)
	for r in registries.values(): (r as ModContentRegistry).revert_owner(id)
	for rn in _own_registries: registries.erase(rn)
	_own_registries.clear()
	for n in _nodes:
		if not is_instance_valid(n): continue
		if n.has_meta(ModComponent.META): ModComponent.free_component(n)
		else: n.queue_free()
	_nodes.clear()
	_subs.clear()
	_hooks.clear()
