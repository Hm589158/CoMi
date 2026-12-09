class_name ModLoader
extends RefCounted
## Loads one resolved mod: mounts its pack (never over the game's own files), applies its data
## files to the registries, then (code mods) instantiates its entry script and calls `_mod_init`.
## Anything that fails (a missing or invalid data file, a registry refusing an entry, a script
## error charged to the mod while it initialised) undoes everything the mod did so far and marks
## it FAILED: a broken mod never half-loads.

static func load_mod(mgr: ModManager, e: ModEntry) -> bool:
	if e.package.needs_mount():
		# Mounted once per content: a reload mounts an updated pack over the old one (replace_files;
		# a pack only ever holds mods/<id>/ and imports of its own files, see ModValidator, and never
		# brings an import the game or another mod already has), and leaves
		# an unchanged one as it is. The first mount never replaces anything.
		var sha := FileAccess.get_sha256(e.package.path)
		if mgr.mounted_hashes.get(e.id, "") != sha:
			var imports := {}
			for f in e.package.files:
				if String(f.path).begins_with(".godot/imported/"): imports["res://" + String(f.path)] = true
			# the imports it brings that nothing else has (a first mount never replaces: one the game
			# already has stays the game's, and is never this mod's to replace later)
			var remount := mgr.mounted_packs.has(e.id)
			var had: Dictionary = mgr.mounted_imports.get(e.id, {})
			var mine := {}
			for p in imports:
				if had.has(p) or not FileAccess.file_exists(p): mine[p] = true
				elif remount:
					e.fail("%s is already in the game or another mod: the pack cannot replace it" % p)
					e.state = ModEntry.State.FAILED
					return false
			if not ProjectSettings.load_resource_pack(e.package.path, remount):
				e.fail("the pack could not be mounted")
				e.state = ModEntry.State.FAILED
				return false
			mgr.mounted_hashes[e.id] = sha
			had.merge(mine)
			mgr.mounted_imports[e.id] = had
		e.state = ModEntry.State.MOUNTED
		mgr.mounted_packs[e.id] = e.package.path
	mgr.trap.watch(e.root_path, e.id)
	var ctx := mgr.make_context(e)
	e.context = ctx
	ctx.load_settings()
	var errors_before := e.logger.error_count
	var failed := 0
	for rel in e.manifest.data:
		var p := e.root_path.path_join(String(rel))
		var text := FileAccess.get_file_as_string(p) if FileAccess.file_exists(p) else ""
		var errs := ModValidator.check_json(text, String(rel)) if text != "" else PackedStringArray(["%s is missing or empty" % rel])
		if not errs.is_empty():
			for err in errs: e.fail(err)
			failed += 1
			continue
		failed += ctx.apply_data(JSON.parse_string(text), String(rel))
	if failed == 0 and e.runs_code():
		if not ModLifecycle.load_entry(e, ctx, mgr.mod_root(e.id), mgr.reloads > 0): failed += 1
	for item in mgr.trap.drain():
		var owner := mgr.registry.get_entry(item[0])
		if owner:
			owner.fail("while loading: " + str(item[1]))
			if item[0] == e.id and int(item[2]) != Logger.ERROR_TYPE_WARNING: failed += 1
	if failed > 0:
		# the reasons the context logged (a registry refusing an entry, ...) go on the entry too
		for line in e.logger.recent(e.logger.error_count - errors_before, ModLogger.Level.ERROR):
			if not String(line.msg) in e.errors: e.errors.append(String(line.msg))
		e.fail("not loaded: %d problem(s) while loading; its changes were undone" % failed)
		ctx.cleanup()
		if e.instance is Node and is_instance_valid(e.instance): (e.instance as Node).queue_free()
		e.instance = null
		e.state = ModEntry.State.FAILED
		return false
	e.state = ModEntry.State.LOADED
	e.logger.info("loaded %s %s (%s)" % [e.manifest.display_name(), e.version(), e.package.kind_name()])
	return true
