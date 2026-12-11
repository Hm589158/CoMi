class_name ModManager
extends Node
## Runs the mods of a Godot game: discovery, validation, dependency resolution, mounting, loading,
## lifecycle, installation, profiles, trust and safe mode. Generic: the host game gives it its
## version, its modding API object and its registries (see `setup`), then calls `boot()` as early
## as possible (an autoload placed first) and `mark_boot_ok()` once its main menu is up.
##
## Godot cannot unmount a resource pack or unload a script, so turning mods on or off, changing
## the order, installing or removing take effect after a restart (`restart_required`). Data
## registrations are undone live when a mod shuts down.

signal mods_loaded
signal mod_changed(id: String)
signal restart_required_changed(required: bool)
## reload() finished: {ok, active, added, removed, updated, failed, usec}. `failed`: the mods that
## are on but could not load, and did not fail the same way before this reload.
signal mods_reloaded(summary: Dictionary)

const LOADER_VERSION := "1.0.0"
const IGNORED_DIRS := ["logs", ".backup", ".trash", ".staging"]

var game_id := "game"
var game_version := "0.0.0"
var api_version := "1.0.0"
var api: Object
var builtin_dir := "res://mods"
var user_dir := "user://mods"
var data_dir := "user://mod_data"
var allow_user_mods := true
var allow_code_mods := true
## Runtime errors a mod may raise in one run before its hooks and listeners are switched off (the
## content it registered stays until the restart: items in use must not vanish mid-match).
var error_budget := 100
var use_sentinel := true           # count starts that never reach the menu (off for tool runs)

var config: ModConfig
var registry := ModRegistry.new()
var events := ModEventBus.new()
var hooks := ModHookBus.new()
var services := ModServiceRegistry.new()   # services and switchable systems (the host's and mods')
var registries := {}               # name -> ModContentRegistry
var trap := ModErrorTrap.new()
var resolution: ModResolver.Result
var load_order: Array = []
var safe_mode := false
var safe_reason := ""
var restart_required := false
var booted := false
var boot_usec := 0
var mounted_packs := {}            # mod id -> player pack mounted this run (stays mounted: Godot cannot unmount)
var mounted_hashes := {}           # mod id -> SHA-256 of the pack mounted for it (a new one is mounted over it)
var mounted_imports := {}          # mod id -> {res://.godot/imported/...: true} its packs brought
var reloads := 0                   # reload() calls in this run (0: only the start has loaded mods)
var reloading := false
## Workshop: mods withdrawn by a registry's moderators: [{id, versions (range), reason}]. A player's
## mod that matches is not loaded (its files and data stay; the Mod Manager says why).
var blocklist: Array = []
var _roots := {}                   # mod id -> Node holding its nodes
var _logger_added := false
var _drain_t := 0.0

## host: {game_id, game_version, api_version, api, builtin_dir, user_dir, data_dir,
##        allow_user_mods, allow_code_mods, use_sentinel}
func setup(host: Dictionary) -> void:
	game_id = str(host.get("game_id", game_id))
	game_version = str(host.get("game_version", game_version))
	api_version = str(host.get("api_version", api_version))
	api = host.get("api")
	builtin_dir = str(host.get("builtin_dir", builtin_dir))
	user_dir = str(host.get("user_dir", user_dir))
	data_dir = str(host.get("data_dir", data_dir))
	allow_user_mods = bool(host.get("allow_user_mods", true))
	allow_code_mods = bool(host.get("allow_code_mods", true))
	use_sentinel = bool(host.get("use_sentinel", true))
	error_budget = int(host.get("error_budget", error_budget))
	hooks.on_fault = _on_hook_fault

func add_registry(r: ModContentRegistry) -> ModContentRegistry:
	registries[r.name] = r
	return r

func logs_dir() -> String: return user_dir.path_join("logs")

# ---------------------------------------------------------------- boot
func boot(args: PackedStringArray = OS.get_cmdline_user_args()) -> void:
	var t0 := Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(user_dir)
	config = ModConfig.new(user_dir)
	config.load_file()
	safe_mode = false
	if "--safe-mode" in args:
		safe_mode = true; safe_reason = "started with --safe-mode"
	elif config.safe_mode_next:
		safe_mode = true; safe_reason = "safe mode was asked for this start"
	elif use_sentinel and config.boot_attempts >= 2:
		safe_mode = true; safe_reason = "the last %d starts did not reach the menu" % config.boot_attempts
	config.safe_mode_next = false
	if use_sentinel: config.boot_attempts += 1
	config.save_file()
	if not _logger_added:
		OS.add_logger(trap)
		_logger_added = true
	discover()
	resolve()
	load_resolved()
	booted = true
	boot_usec = Time.get_ticks_usec() - t0
	_ready_all.call_deferred()

## Applies every change now, in this session: installs, updates, removals, on/off, trust, order and
## safe mode. All mods shut down (their content, hooks, listeners and nodes are undone), a frame
## passes so their nodes are freed, then they are discovered, resolved, loaded and readied again,
## as at a start. A pack that changed is mounted over the old one (Godot cannot unmount one; a pack
## only ever holds its own files, see ModValidator) and code is read again from disk. It does not
## count as a start (no boot sentinel). `safe`: run without the player's mods (built-in ones stay).
## A coroutine: `var s := await mgr.reload()`.
func reload(safe := safe_mode) -> Dictionary:
	if reloading: return {"ok": false, "message": "the mods are already being reloaded"}
	reloading = true
	# cleared first: a change made while this runs (an install finishing) asks for another reload
	if restart_required:
		restart_required = false
		restart_required_changed.emit(false)
	var t0 := Time.get_ticks_usec()
	var before := {}
	for id in active_ids(): before[id] = registry.get_entry(id).version()
	var failing_before := {}   # id -> version: these are not news when they fail again unchanged
	for e: ModEntry in registry.all():
		if _failing(e): failing_before[e.id] = e.version()
	shutdown_all()
	for id in registry.ids(): trap.unwatch_mod(id)
	for n in _roots.values():
		if is_instance_valid(n): (n as Node).queue_free()
	_roots.clear()
	if is_inside_tree(): await get_tree().process_frame
	reloads += 1
	config = ModConfig.new(user_dir)
	config.load_file()
	if safe and not safe_mode: safe_reason = "turned on in the Mod Manager"
	safe_mode = safe
	config.safe_mode_next = false
	config.save_file()
	discover()
	resolve()
	load_resolved()
	booted = true
	_ready_all()
	_drain_errors()
	var after := {}
	for id in active_ids(): after[id] = registry.get_entry(id).version()
	var s := {"ok": true, "active": after.keys(), "added": [], "removed": [], "updated": [], "failed": [],
		"usec": Time.get_ticks_usec() - t0}
	for id in after:
		if not before.has(id): s.added.append(id)
		elif before[id] != after[id]: s.updated.append(id)
	for id in before:
		if not after.has(id): s.removed.append(id)
	for e: ModEntry in registry.all():
		if _failing(e) and failing_before.get(e.id, "") != e.version(): s.failed.append(e.id)
	s.ok = s.failed.is_empty()
	reloading = false
	mods_reloaded.emit(s)
	return s

static func _failing(e: ModEntry) -> bool:
	return e.enabled and e.state in [ModEntry.State.FAILED, ModEntry.State.INVALID, ModEntry.State.BLOCKED]

## The host reached its menu: the start succeeded (clears the boot sentinel).
func mark_boot_ok() -> void:
	if config == null or config.boot_attempts == 0: return
	config.boot_attempts = 0
	config.save_file()

func _exit_tree() -> void:
	shutdown_all()
	if _logger_added:
		OS.remove_logger(trap)
		_logger_added = false

# ---------------------------------------------------------------- discovery and validation
func discover() -> void:
	registry.clear()
	for dir in _subdirs(builtin_dir):
		# a player's pack mounted earlier in this run shows under res://mods/ too: it is not built in
		if mounted_packs.has(dir) and builtin_dir.path_join(dir) == "res://mods/" + dir: continue
		var p := builtin_dir.path_join(dir)
		if FileAccess.file_exists(p.path_join("mod.json")): _discover_one(p, true)
	if not allow_user_mods: return
	var d := DirAccess.open(user_dir)
	if d == null: return
	for f in d.get_files():
		if f.get_extension().to_lower() in ["zip", "pck"]: _discover_one(user_dir.path_join(f), false)
	for sub in d.get_directories():
		if sub in IGNORED_DIRS or sub.begins_with("."): continue
		if FileAccess.file_exists(user_dir.path_join(sub).path_join("mod.json")): _discover_one(user_dir.path_join(sub), false)

func _discover_one(p: String, builtin: bool) -> void:
	var e := ModEntry.new()
	e.builtin = builtin
	e.package = ModPackage.open(p, builtin)
	e.manifest = e.package.read_manifest() if e.package.error == "" else null
	e.id = e.manifest.id if e.manifest and e.manifest.id != "" else p.get_file().get_basename()
	e.logger = ModLogger.new(e.id, logs_dir())
	_validate(e)
	e.enabled = config.is_enabled(e.id, true) if config else true
	registry.add(e)

func _validate(e: ModEntry) -> void:
	if e.package.error != "":
		e.fail(e.package.error)
		e.state = ModEntry.State.INVALID
		return
	var rep := ModValidator.check_manifest(e.manifest, game_version, api_version)
	# built-in mods ship inside the game (an exported build lists them remapped / imported, so the
	# package rules for the player's archives do not apply); only their manifest is checked
	if rep.ok() and not e.builtin:
		var pr := ModValidator.check_package(e.package, e.manifest)
		rep.errors.append_array(pr.errors)
		rep.warnings.append_array(pr.warnings)
	for w in rep.warnings:
		e.warnings.append(w)
	if rep.ok() and not e.builtin:
		for b in blocklist:
			if b is Dictionary and b.get("id") == e.id and ModSemVer.satisfies(e.manifest.version, str(b.get("versions", "*"))):
				rep.errors.append("blocked by the Workshop's moderators: %s" % str(b.get("reason", "no reason given")))
				break
	if not rep.ok():
		for err in rep.errors: e.fail(err)
		e.state = ModEntry.State.INVALID
		return
	e.root_path = ("res://" + e.package.mod_root_rel) if e.package.needs_mount() else e.package.path
	if not e.root_path.ends_with("/"): e.root_path += "/"
	if e.runs_code():
		e.content_hash = "builtin" if e.builtin else e.package.content_hash()
		e.trusted = e.builtin or (config != null and config.is_trusted(e.id, e.content_hash))

# ---------------------------------------------------------------- resolution
func resolve() -> void:
	var mods := {}
	var enabled := {}
	for e: ModEntry in registry.all():
		if e.state == ModEntry.State.INVALID: continue
		mods[e.id] = e.manifest
		var on: bool = e.enabled
		if safe_mode and not e.builtin:
			on = false
		elif not on:
			e.state = ModEntry.State.DISABLED
		elif e.runs_code() and not e.builtin and (not allow_code_mods or not e.trusted):
			e.state = ModEntry.State.UNTRUSTED
			on = false
		if on: enabled[e.id] = true
	resolution = ModResolver.resolve(mods, enabled, config.order if config else [], {"game_id": game_id, "game_version": game_version, "services": services.versions_of(game_id)})
	for id in resolution.blocked:
		var e := registry.get_entry(id)
		e.state = ModEntry.State.BLOCKED
		for why in resolution.blocked[id]: e.fail(why)
	for id in resolution.warnings:
		for w in resolution.warnings[id]: registry.get_entry(id).warnings.append(w)
	load_order = resolution.order.duplicate()
	for i in load_order.size():
		var e := registry.get_entry(load_order[i])
		e.state = ModEntry.State.RESOLVED
		e.load_index = i
		events.owner_rank[e.id] = i
		hooks.owner_rank[e.id] = i
	if safe_mode:
		for e in registry.all():
			if not e.builtin and e.state != ModEntry.State.INVALID and e.state != ModEntry.State.UNTRUSTED:
				e.state = ModEntry.State.DISABLED

# ---------------------------------------------------------------- loading
func load_resolved() -> void:
	for id in load_order:
		_load_one(registry.get_entry(id))
	events.emit("mods.loaded", {"mods": active_ids()})

func _load_one(e: ModEntry) -> void:
	ModLoader.load_mod(self, e)

func make_context(e: ModEntry) -> ModContext:
	var ctx := ModContext.new()
	ctx.id = e.id
	ctx.manifest = e.manifest
	ctx.logger = e.logger
	ctx.api = api
	ctx.events = events
	ctx.hooks = hooks
	ctx.services = services
	ctx.registries = registries
	ctx.root_path = e.root_path
	ctx.manager = self
	ctx.save = ModSaveStore.new(data_dir, e.id, e.manifest.version, e.manifest.save_version, e.logger)
	return ctx

func _ready_all() -> void:
	for id in load_order:
		var e := registry.get_entry(id)
		if e.state == ModEntry.State.LOADED: ModLifecycle.ready(e)
	_drain_errors()
	mods_loaded.emit()

func _process(delta: float) -> void:
	_drain_t += delta
	if _drain_t >= 0.5:
		_drain_t = 0.0
		_drain_errors()

func _drain_errors() -> void:
	for item in trap.drain():
		var e := registry.get_entry(item[0])
		if e and e.logger:
			if int(item[2]) == Logger.ERROR_TYPE_WARNING: e.logger.warn(str(item[1]))
			else: _charge(e, str(item[1]))

## Counts a runtime error against a mod; past the budget its hooks and listeners are switched off.
func _charge(e: ModEntry, text: String) -> void:
	e.logger.error(text)
	if not e.is_active() or e.muted: return
	e.runtime_errors += 1
	if e.runtime_errors >= error_budget: mute(e.id, "%d errors in this run" % e.runtime_errors)

func _on_hook_fault(owner: String, text: String) -> void:
	var e := registry.get_entry(owner)
	if e and e.logger: _charge(e, text)

## Switches off a running mod's hooks and event listeners at once (its content and nodes stay until
## the restart). The mod stays enabled for the next start; the Mod Manager shows why.
func mute(id: String, reason: String) -> void:
	var e := registry.get_entry(id)
	if e == null or e.muted: return
	e.muted = true
	var n := hooks.remove_owner(id) + events.unsubscribe_owner(id)
	var msg := "switched off for this run (%s): %d hooks and listeners removed" % [reason, n]
	e.errors.append(msg)
	if e.logger: e.logger.error(msg)
	events.emit("mods.muted", {"mod": id, "reason": reason})
	mod_changed.emit(id)

## The node under which a mod's nodes live.
func mod_root(id: String) -> Node:
	if not _roots.has(id) or not is_instance_valid(_roots[id]):
		var n := Node.new()
		n.name = "Mod_" + id + "_nodes"
		add_child(n)
		_roots[id] = n
	return _roots[id]

func shutdown_all() -> void:
	var order := load_order.duplicate()
	order.reverse()
	for id in order:
		var e := registry.get_entry(id)
		if e and e.is_active(): ModLifecycle.shutdown(e)

## Shuts one mod down now (its data changes, listeners and hooks are undone; its code stays
## compiled until the restart).
func shutdown_mod(id: String) -> void:
	var e := registry.get_entry(id)
	if e == null or not e.is_active(): return
	ModLifecycle.shutdown(e)
	trap.unwatch_mod(id)
	mod_changed.emit(id)

## A mod's settings (its defaults, then what the player chose), whether it is loaded or not.
func setting_values(id: String) -> Dictionary:
	var e := registry.get_entry(id)
	if e == null or e.manifest == null: return {}
	if e.context: return (e.context as ModContext).settings()
	var out := e.manifest.setting_defaults()
	out.merge(_settings_store(e).load_slot("settings", {}), true)
	return out

## Changes a mod's setting. A loaded mod is told at once (_mod_setting_changed); an inactive one
## keeps it in its store for its next start. Returns false for an unknown key or a bad value.
func set_setting(id: String, key: String, value: Variant) -> bool:
	var e := registry.get_entry(id)
	if e == null or e.manifest == null: return false
	if e.context: return (e.context as ModContext).set_setting(key, value)
	var spec := {}
	for s in e.manifest.settings:
		if s is Dictionary and s.get("key") == key: spec = s
	if spec.is_empty(): return false
	var v = ModContext.coerce_setting(spec, value)
	if v == null: return false
	var store := _settings_store(e)
	var cur := store.load_slot("settings", {})
	cur[key] = v
	store.save_slot(cur, "settings")
	return true

func _settings_store(e: ModEntry) -> ModSaveStore:
	return ModSaveStore.new(data_dir, e.id, e.manifest.version, e.manifest.save_version, e.logger)

func notify_setting(id: String, key: String, value: Variant) -> void:
	var e := registry.get_entry(id)
	if e and e.instance and is_instance_valid(e.instance) and e.instance.has_method("_mod_setting_changed"):
		e.instance.call("_mod_setting_changed", key, value)
	events.emit("mods.setting_changed", {"mod": id, "key": key, "value": value})

# ---------------------------------------------------------------- queries
func active_ids() -> Array:
	return load_order.filter(func(id): return registry.get_entry(id).is_active())

func is_active(id: String) -> bool:
	var e := registry.get_entry(id)
	return e != null and e.is_active()

func context_of(id: String) -> ModContext:
	var e := registry.get_entry(id)
	return e.context if e else null

## A fingerprint of the active mods that change shared content (LAN rooms compare it).
func fingerprint() -> String:
	var parts := []
	for id in active_ids():
		var e := registry.get_entry(id)
		if e.manifest.network == "content": parts.append("%s@%s" % [id, e.version()])
	parts.sort()
	return ",".join(PackedStringArray(parts)).sha256_text().substr(0, 16) if not parts.is_empty() else "none"

## id@version of the active content mods (shown when two machines differ).
func network_mods() -> Array:
	var out := []
	for id in active_ids():
		var e := registry.get_entry(id)
		if e.manifest.network == "content": out.append("%s@%s" % [id, e.version()])
	out.sort()
	return out

## Mods that saved data (ModSaveStore index) but are not active now.
func missing_saved_mods() -> Array:
	var out := []
	var idx := ModSaveStore.read_index(data_dir)
	for id in idx:
		if not is_active(id):
			out.append({"id": id, "version": idx[id].get("version", "?"), "installed": registry.has(id)})
	return out

## A plain-text report of every mod, for the Mod Manager and bug reports.
func diagnostics() -> String:
	var lines := ["Mods: %d known, %d active, safe mode %s%s, boot %.1f ms, loader %s, game %s, API %s" % [
		registry.size(), active_ids().size(), "ON" if safe_mode else "off", (" (" + safe_reason + ")") if safe_mode else "",
		boot_usec / 1000.0, LOADER_VERSION, game_version, api_version]]
	for e: ModEntry in registry.all():
		lines.append("- %s %s [%s] %s%s" % [e.id, e.version(), e.state_name(), e.package.kind_name() if e.package else "?", "" if e.load_index < 0 else " #%d" % e.load_index])
		for err in e.errors: lines.append("    error: " + err)
		for w in e.warnings: lines.append("    warning: " + w)
	for e in registry.duplicates:
		lines.append("- %s (duplicate, ignored: %s)" % [e.id, e.package.path])
	for c in hooks.conflicts:
		lines.append("hook conflict: %s replaced by %s (also asked by %s)" % [c.hook, c.winner, c.loser])
	for c in services.conflicts:
		lines.append("service conflict: %s is provided by %s (refused for %s)" % [c.service, c.provider, c.refused])
	for sv in services.list():
		if sv.provider != game_id or sv.answering != game_id or not sv.enabled:
			lines.append("%s %s %s: provider %s, answering %s%s" % [sv.kind, sv.name, sv.version, sv.provider, sv.answering, "" if sv.enabled else ", OFF by " + ", ".join(PackedStringArray(sv.off_by))])
	for r in registries.values():
		for c in r.conflicts:
			lines.append("content conflict: %s %s.%s changed by %s" % [c.registry, c.id, c.field, " and ".join(PackedStringArray(c.mods))])
	return "\n".join(PackedStringArray(lines))

# ---------------------------------------------------------------- the player's choices
func _changed(on := true) -> void:
	config.save_file()
	if on and not restart_required:
		restart_required = true
		restart_required_changed.emit(true)

func set_enabled(id: String, on: bool) -> void:
	config.enabled[id] = on
	_changed()
	mod_changed.emit(id)

## Trusts (or stops trusting) a code mod's current package. Trust is tied to its content hash.
func set_trusted(id: String, on: bool) -> void:
	var e := registry.get_entry(id)
	if e == null: return
	if on:
		if e.content_hash == "": e.content_hash = e.package.content_hash()
		config.trust[id] = e.content_hash
	else: config.trust.erase(id)
	e.trusted = on
	_changed()
	mod_changed.emit(id)

## Moves a mod up (-1) or down (+1) in the player's order.
func move(id: String, delta: int) -> void:
	var order := config.order.duplicate()
	for other in load_order + registry.ids():
		if not other in order: order.append(other)
	var i := order.find(id)
	if i < 0: return
	var j := clampi(i + delta, 0, order.size() - 1)
	order.remove_at(i)
	order.insert(j, id)
	config.order = order
	_changed()

func set_order(ids: Array) -> void:
	config.order = ids.duplicate()
	_changed()

func request_safe_mode() -> void:
	config.safe_mode_next = true
	config.save_file()

func save_profile(name: String) -> void:
	config.save_profile(name)
	config.save_file()

func apply_profile(name: String) -> bool:
	if not config.apply_profile(name): return false
	_changed()
	return true

func delete_profile(name: String) -> void:
	config.delete_profile(name)
	config.save_file()

# ---------------------------------------------------------------- install / update / remove
## Copies a mod (.zip, .pck or a folder) into the mods folder after checking it.
## {ok, id, message, updated, previous}
func import_mod(src: String) -> Dictionary:
	var pkg := ModPackage.open(src)
	if pkg.error != "": return {"ok": false, "message": pkg.error}
	var m := pkg.read_manifest()
	var rep := ModValidator.check_manifest(m, game_version, api_version)
	if m.is_valid():
		var pr := ModValidator.check_package(pkg, m)
		rep.errors.append_array(pr.errors)
	if not m.is_valid() or not rep.errors.is_empty():
		pkg.close()
		return {"ok": false, "id": m.id, "message": "\n".join(rep.errors)}
	var old := registry.get_entry(m.id)
	if old and old.builtin:
		pkg.close()
		return {"ok": false, "id": m.id, "message": "%s is built into the game; it cannot be replaced" % m.id}
	var res := {"ok": true, "id": m.id, "version": m.version, "updated": old != null, "previous": old.version() if old else "", "path": ""}
	# the installed copy (also one installed earlier in this run, which the registry does not list yet)
	for p in _installed_paths(m.id, old):
		var pm := ModPackage.open(p)
		var pmf := pm.read_manifest() if pm.error == "" else null
		var pv := pmf.version if pmf and pmf.is_valid() else (old.version() if old else "0.0.0")
		pm.close()
		_retire(p, ".backup", "%s-%s" % [m.id, pv])
	var err := OK
	match pkg.kind:
		ModPackage.Kind.ZIP_PACK, ModPackage.Kind.PCK:
			res.path = user_dir.path_join("%s.%s" % [m.id, src.get_extension().to_lower()])
			err = DirAccess.copy_absolute(src, res.path)
		ModPackage.Kind.ZIP_FLAT, ModPackage.Kind.FOLDER:
			res.path = user_dir.path_join(m.id)
			err = _extract(pkg, res.path)
	pkg.close()
	if err != OK: return {"ok": false, "id": m.id, "message": "could not copy the mod (%s)" % error_string(err)}
	config.enabled[m.id] = true
	_changed()
	res.message = ("%s updated %s -> %s" % [m.id, res.previous, m.version]) if res.updated else ("%s %s installed" % [m.id, m.version])
	return res

## Trusts a code mod's package by its contents (the Workshop: the player accepted the code warning
## before the download). Like set_trusted, but for a package installed in this run, which the
## registry does not hold yet (it is found at the next start).
func trust_package(id: String, path: String) -> bool:
	var pkg := ModPackage.open(path)
	if pkg.error != "": return false
	var m := pkg.read_manifest()
	var h := pkg.content_hash()
	pkg.close()
	if m == null or m.id != id: return false
	config.trust[id] = h
	_changed()
	return true

## Earlier versions of a mod kept by updates (newest first): [{path, version, time}].
func backups(id: String) -> Array:
	var out := []
	var dir := user_dir.path_join(".backup")
	var d := DirAccess.open(dir)
	if d == null: return out
	var names := Array(d.get_files()) + Array(d.get_directories())
	for n: String in names:
		if not n.begins_with(id + "-"): continue
		var hit := RegEx.create_from_string("^(.+)\\.([0-9]{6,})(\\.(zip|pck))?$").search(n.substr(id.length() + 1))   # <version>.<time>[.ext]
		if hit == null or not ModSemVer.is_valid(hit.get_string(1)): continue
		out.append({"path": dir.path_join(n), "version": hit.get_string(1), "time": int(hit.get_string(2))})
	out.sort_custom(func(a, b): return a.time > b.time)
	return out

## Puts an earlier version back (the current one goes to .backup in its turn). {ok, message, ...}
func restore_backup(path: String) -> Dictionary:
	if not path.simplify_path().begins_with(user_dir.path_join(".backup").simplify_path()):
		return {"ok": false, "message": "not one of the mods' backups"}
	var res := import_mod(path)
	if res.ok:
		if DirAccess.dir_exists_absolute(path): _remove_tree(path)
		else: DirAccess.remove_absolute(path)
	return res

## Where a player's mod is installed: its folder, .zip or .pck (any that exist).
func _installed_paths(id: String, e: ModEntry) -> Array:
	var out := []
	for p in [user_dir.path_join(id), user_dir.path_join(id + ".zip"), user_dir.path_join(id + ".pck")]:
		if FileAccess.file_exists(p) or DirAccess.dir_exists_absolute(p): out.append(p)
	if e and e.package and not e.builtin and not e.package.path in out:
		if FileAccess.file_exists(e.package.path) or DirAccess.dir_exists_absolute(e.package.path): out.append(e.package.path)
	return out

## Removes an installed mod (moved to .trash; its saved data stays).
func uninstall(id: String) -> bool:
	var e := registry.get_entry(id)
	if e and e.builtin: return false
	var paths := _installed_paths(id, e)
	if paths.is_empty(): return false
	for p in paths: _retire(p, ".trash", "%s-%s" % [id, e.version() if e else "0.0.0"])
	config.enabled.erase(id)
	config.trust.erase(id)
	config.order.erase(id)
	_changed()
	return true

func _retire(p: String, bin: String, base: String) -> void:
	var dest_dir := user_dir.path_join(bin)
	DirAccess.make_dir_recursive_absolute(dest_dir)
	var ext := ("." + p.get_extension()) if p.get_extension() != "" else ""
	var t := int(Time.get_unix_time_from_system())
	var dest := dest_dir.path_join("%s.%d%s" % [base, t, ext])
	while FileAccess.file_exists(dest) or DirAccess.dir_exists_absolute(dest):   # two in the same second
		t += 1
		dest = dest_dir.path_join("%s.%d%s" % [base, t, ext])
	DirAccess.rename_absolute(p, dest)

## Unpacks a flat zip (or copies a folder) into `dest`, re-checking every path.
func _extract(pkg: ModPackage, dest: String) -> Error:
	var staging := user_dir.path_join(".staging").path_join(dest.get_file())
	_remove_tree(staging)
	DirAccess.make_dir_recursive_absolute(staging)
	for f in pkg.files:
		var rel: String = f.path
		if ModValidator.path_problem(rel) != "": return ERR_INVALID_DATA
		var out := staging.path_join(rel)
		if not out.simplify_path().begins_with(staging.simplify_path()): return ERR_INVALID_DATA
		DirAccess.make_dir_recursive_absolute(out.get_base_dir())
		var fa := FileAccess.open(out, FileAccess.WRITE)
		if fa == null: return FileAccess.get_open_error()
		fa.store_buffer(pkg.read_bytes(rel, ModValidator.max_file_bytes))
		fa.close()
	_remove_tree(dest)
	return DirAccess.rename_absolute(staging, dest)

static func _remove_tree(p: String) -> void:
	var d := DirAccess.open(p)
	if d == null: return
	for f in d.get_files(): d.remove(f)
	for sub in d.get_directories(): _remove_tree(p.path_join(sub))
	DirAccess.remove_absolute(p)

static func _subdirs(p: String) -> PackedStringArray:
	var d := DirAccess.open(p)
	return d.get_directories() if d else PackedStringArray()
