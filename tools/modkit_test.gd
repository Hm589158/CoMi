extends SceneTree
## Modding core (addons/modkit) on its own, without the game: versions and ranges, manifests,
## the resolver (dependencies, optional, conflicts, cycles, order), events, hooks, registries,
## packages (folder / zip / pck listings, path checks, zip bombs), save store (versions,
## migrations, backups) and a ModManager booting mods from a temporary folder.
##   godot --headless --path . --script tools/modkit_test.gd

var failures := 0
const TMP := "user://modkit_test"

func check(ok: bool, what: String) -> void:
	if ok: print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)

func _init() -> void:
	await process_frame
	_rm(TMP)
	DirAccess.make_dir_recursive_absolute(TMP)
	semver()
	manifest()
	resolver()
	events()
	hooks()
	registry()
	packages()
	saves()
	await manager()
	_rm(TMP)
	print("MODKIT TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

# ---------------------------------------------------------------- semver
func semver() -> void:
	var S := ModSemVer
	check(S.compare_text("1.2.3", "1.2.10") < 0 and S.compare_text("2.0.0", "1.99.99") > 0, "semver: numeric order")
	check(S.compare_text("1.0.0-alpha", "1.0.0") < 0 and S.compare_text("1.0.0-alpha.2", "1.0.0-alpha.10") < 0 and S.compare_text("1.0.0-alpha", "1.0.0-beta") < 0, "semver: prereleases")
	check(S.parse("1.2") != null and str(S.parse("v1.2")) == "1.2.0" and S.parse("1.2.3.4") == null and S.parse("a.b") == null, "semver: parse forms")
	var cases := [["1.4.0", "^1.2", true], ["2.0.0", "^1.2", false], ["0.3.5", "^0.3.1", true], ["0.4.0", "^0.3.1", false],
		["1.2.9", "~1.2.3", true], ["1.3.0", "~1.2.3", false], ["1.5.0", ">=1.2 <2", true], ["2.0.0", ">=1.2 <2", false],
		["1.9.0", "1.x", true], ["2.1.0", "1.x", false], ["3.1.4", "<1 || ^3.1", true], ["1.2.3", "1.2.3", true],
		["1.2.4", "=1.2.3", false], ["5.0.0", "*", true], ["1.3.0", "1.0.0 - 1.4.0", true], ["1.4.1", "1.0.0 - 1.4.0", false],
		["0.19.0", ">=0.19 <1", true], ["1.2.0", "1.2", true], ["1.3.0", "1.2", false]]
	var bad := []
	for c in cases:
		if S.satisfies(c[0], c[1]) != c[2]: bad.append("%s %s" % [c[0], c[1]])
	check(bad.is_empty(), "semver: ranges %s" % ("ok" if bad.is_empty() else str(bad)))
	check(not S.is_valid_range(">>1") and not S.is_valid_range("^x.y") and S.is_valid_range(">=1 <2 || 3.x"), "semver: invalid ranges refused")

# ---------------------------------------------------------------- manifest
func manifest() -> void:
	var good := ModManifest.from_dict({"id": "laser_pack", "name": "Lasers", "version": "1.0.0", "type": "content",
		"game_version": ">=0.19", "api_version": "^1", "dependencies": {"core_lib": "^2"}, "data": ["data/w.json"],
		"settings": [{"key": "mul", "type": "float", "default": 1.0}]})
	check(good.is_valid() and good.setting_defaults().mul == 1.0, "manifest: a good one parses (%s)" % ", ".join(good.errors))
	var bad := ModManifest.from_dict({"id": "Bad-Id", "version": "one", "type": "magic", "entry": "../x.gd", "dependencies": {"x": ">>"}, "data": ["/etc/passwd"]})
	var want := ["\"id\"", "missing \"name\"", "\"version\"", "\"type\"", "dependencies", "data path"]
	var missing := want.filter(func(w): return not "\n".join(bad.errors).contains(w))
	check(not bad.is_valid() and missing.is_empty(), "manifest: problems named (%d errors%s)" % [bad.errors.size(), "" if missing.is_empty() else ", missing " + str(missing)])
	var code := ModManifest.from_dict({"id": "scripty", "name": "S", "version": "1.0.0", "type": "script"})
	check(not code.is_valid() and "\n".join(code.errors).contains("entry"), "manifest: a script mod needs an entry")
	var data_entry := ModManifest.from_dict({"id": "datay", "name": "D", "version": "1.0.0", "type": "data", "entry": "main.gd"})
	check(not data_entry.is_valid(), "manifest: a data mod cannot have an entry script")
	check(not ModManifest.is_valid_id("comi") and not ModManifest.is_valid_id("a") and ModManifest.is_valid_id("my_mod2"), "manifest: id rules and reserved ids")
	var rt := ModManifest.from_dict(good.to_dict())
	check(rt.is_valid() and rt.to_dict() == good.to_dict(), "manifest: to_dict round trip")
	check(not ModManifest.from_json_text("{oops").is_valid(), "manifest: invalid JSON reported")

# ---------------------------------------------------------------- resolver
func _m(id: String, ver := "1.0.0", extra := {}) -> ModManifest:
	var d := {"id": id, "name": id, "version": ver, "type": "data", "game_version": "*"}
	d.merge(extra, true)
	return ModManifest.from_dict(d)

func _all_on(mods: Dictionary) -> Dictionary:
	var e := {}
	for k in mods: e[k] = true
	return e

func resolver() -> void:
	var host := {"game_id": "comi", "game_version": "0.19.0"}
	var mods := {"lib": _m("lib", "2.1.0"), "app": _m("app", "1.0.0", {"dependencies": {"lib": "^2"}}),
		"skin": _m("skin", "1.0.0", {"load_after": ["app"]}), "zed": _m("zed", "1.0.0", {"priority": 5})}
	var r := ModResolver.resolve(mods, _all_on(mods), [], host)
	check(r.blocked.is_empty() and r.order.find("lib") < r.order.find("app") and r.order.find("app") < r.order.find("skin"), "resolver: dependency and load_after order %s" % str(r.order))
	check(r.order[0] == "zed", "resolver: higher priority first among free mods %s" % str(r.order))
	r = ModResolver.resolve(mods, _all_on(mods), ["skin", "app"], host)
	check(r.order.find("app") < r.order.find("skin"), "resolver: the player's order never breaks a rule %s" % str(r.order))
	var r2 := ModResolver.resolve(mods, _all_on(mods), [], host)
	check(r2.order == ModResolver.resolve(mods, _all_on(mods), [], host).order, "resolver: deterministic")
	# missing / wrong version / disabled dependency
	var m2 := {"app": _m("app", "1.0.0", {"dependencies": {"lib": "^2"}})}
	r = ModResolver.resolve(m2, _all_on(m2), [], host)
	check(r.blocked.has("app") and str(r.blocked.app).contains("not installed"), "resolver: missing dependency blocks: %s" % str(r.blocked.get("app")))
	var m3 := {"lib": _m("lib", "1.4.0"), "app": _m("app", "1.0.0", {"dependencies": {"lib": "^2"}})}
	r = ModResolver.resolve(m3, _all_on(m3), [], host)
	check(r.blocked.has("app") and str(r.blocked.app).contains("found 1.4.0"), "resolver: version out of range blocks: %s" % str(r.blocked.get("app")))
	r = ModResolver.resolve(mods, {"app": true, "skin": true}, [], host)
	check(r.blocked.has("app") and str(r.blocked.app).contains("disabled") and not r.blocked.has("skin"), "resolver: disabled dependency blocks the dependent only")
	# dependency chain: a blocked dependency blocks its dependents
	var m4 := {"a": _m("a", "1.0.0", {"dependencies": {"b": "*"}}), "b": _m("b", "1.0.0", {"dependencies": {"c": ">=9"}}), "c": _m("c")}
	r = ModResolver.resolve(m4, _all_on(m4), [], host)
	check(r.blocked.has("a") and r.blocked.has("b") and not r.blocked.has("c"), "resolver: blocking propagates (a needs b needs c>=9)")
	# conflicts
	var m5 := {"old": _m("old", "1.0.0", {"priority": 1}), "new": _m("new", "2.0.0", {"conflicts": {"old": "<2"}})}
	r = ModResolver.resolve(m5, _all_on(m5), [], host)
	check(r.blocked.has("new") and not r.blocked.has("old") and str(r.blocked.new).contains("conflicts with old"), "resolver: conflict blocks the later-ranked mod: %s" % str(r.blocked))
	r = ModResolver.resolve(m5, _all_on(m5), ["new"], host)
	check(r.blocked.has("old") and not r.blocked.has("new"), "resolver: the player's order decides who wins a conflict")
	var m6 := {"old": _m("old", "3.0.0"), "new": _m("new", "2.0.0", {"conflicts": {"old": "<2"}})}
	r = ModResolver.resolve(m6, _all_on(m6), [], host)
	check(r.blocked.is_empty(), "resolver: a conflict range that does not match is no conflict")
	# cycles
	var m7 := {"a": _m("a", "1.0.0", {"dependencies": {"b": "*"}}), "b": _m("b", "1.0.0", {"dependencies": {"c": "*"}}), "c": _m("c", "1.0.0", {"dependencies": {"a": "*"}}), "d": _m("d", "1.0.0", {"dependencies": {"a": "*"}}), "e": _m("e")}
	r = ModResolver.resolve(m7, _all_on(m7), [], host)
	check(r.blocked.has("a") and r.blocked.has("b") and r.blocked.has("c") and str(r.blocked.a).contains("circular dependency"), "resolver: a dependency cycle blocks its members: %s" % str(r.blocked.get("a")))
	check(r.blocked.has("d") and r.order == ["e"], "resolver: a dependent of a cycle is blocked, others load %s" % str(r.order))
	var m8 := {"x": _m("x", "1.0.0", {"load_after": ["y"]}), "y": _m("y", "1.0.0", {"load_after": ["x"]})}
	r = ModResolver.resolve(m8, _all_on(m8), [], host)
	check(r.blocked.is_empty() and r.order.size() == 2 and not r.warnings.is_empty(), "resolver: a soft order loop is dropped with a warning")
	var m9 := {"o": _m("o", "1.0.0", {"optional_dependencies": {"p": "^1"}}), "p": _m("p")}
	r = ModResolver.resolve(m9, _all_on(m9), [], host)
	check(r.order == ["p", "o"], "resolver: an optional dependency present loads first %s" % str(r.order))
	r = ModResolver.resolve(m9, {"o": true}, [], host)
	check(r.order == ["o"] and r.blocked.is_empty(), "resolver: an optional dependency missing is fine")
	var m10 := {"g": _m("g", "1.0.0", {"dependencies": {"comi": ">=1"}})}
	r = ModResolver.resolve(m10, _all_on(m10), [], host)
	check(r.blocked.has("g") and str(r.blocked.g).contains("the game"), "resolver: a dependency on the game id checks the game version")

# ---------------------------------------------------------------- events
func events() -> void:
	var bus := ModEventBus.new()
	bus.owner_rank = {"a": 0, "b": 1}
	var seen := []
	bus.subscribe("x", func(p): seen.append("b0"), 0, "b")
	bus.subscribe("x", func(p): seen.append("a0"), 0, "a")
	bus.subscribe("x", func(p): seen.append("b9"), 9, "b")
	bus.subscribe("x", func(p): seen.append("team1"), -5, "a", {"team": 1})
	bus.emit("x", {"team": 0})
	check(seen == ["b9", "a0", "b0"], "events: priority, then load order; filter skips %s" % str(seen))
	seen.clear()
	bus.emit("x", {"team": 1})
	check(seen.has("team1"), "events: conditional subscription runs on a match")
	seen.clear()
	bus.subscribe("x", func(p): p.stop = true; seen.append("stopper"), 5, "a")
	bus.emit("x", {"team": 0})
	check(seen == ["b9", "stopper"], "events: stop ends the dispatch %s" % str(seen))
	check(bus.unsubscribe_owner("b") == 2 and bus.listener_count("x") == 3, "events: owner cleanup removes all its listeners")
	check(not bus.has_listeners("nobody"), "events: fast check with no listeners")

# ---------------------------------------------------------------- hooks
func hooks() -> void:
	var hb := ModHookBus.new()
	hb.owner_rank = {"a": 0, "b": 1, "c": 2}
	hb.declare("dmg", true, "damage", {"amount": "float"})
	hb.declare("price", false, "a price")
	var base := func(args): return args.amount
	check(hb.run("dmg", {"amount": 10.0}, base) == 10.0 and not hb.active("dmg"), "hooks: no handlers, host result, inactive")
	hb.add("dmg", ModHookBus.Phase.MODIFY, func(v, a): return v * 2.0, 0, "a")
	hb.add("dmg", ModHookBus.Phase.MODIFY, func(v, a): return v + 1.0, 10, "b")
	check(hb.active("dmg") and hb.run("dmg", {"amount": 10.0}, base) == 22.0, "hooks: modify chain in priority order ((10+1)*2)")
	hb.add("dmg", ModHookBus.Phase.BEFORE, func(a): if a.get("team") == 2: a.cancel = true, 0, "c")
	check(hb.run("dmg", {"amount": 10.0, "team": 2}, base, -1.0) == -1.0, "hooks: before cancels a cancellable point")
	hb.add("price", ModHookBus.Phase.BEFORE, func(a): a.cancel = true, 0, "c")
	check(hb.run("price", {"amount": 5}, base, -1) == 5, "hooks: cancel ignored where not cancellable")
	hb.add("dmg", ModHookBus.Phase.MODIFY, func(v, a): return 0.0, 99, "c", {"headshot": true})
	check(hb.run("dmg", {"amount": 10.0, "headshot": false}, base) == 22.0 and hb.run("dmg", {"amount": 10.0, "headshot": true}, base) == 2.0, "hooks: conditional handler")
	var after := []
	hb.add("dmg", ModHookBus.Phase.AFTER, func(v, a): after.append(v), 0, "a")
	hb.run("dmg", {"amount": 1.0}, base)
	check(after == [4.0], "hooks: after sees the final value")
	hb.add("dmg", ModHookBus.Phase.REPLACE, func(a): return 100.0, 1, "a")
	hb.add("dmg", ModHookBus.Phase.REPLACE, func(a): return 500.0, 5, "b")
	check(hb.run("dmg", {"amount": 1.0}, base) == 1002.0 and hb.conflicts.size() == 1 and hb.conflicts[0].winner == "b", "hooks: one replacer wins by priority, conflict listed")
	hb.remove_owner("b")
	check(hb.run("dmg", {"amount": 1.0}, base) == 200.0 and hb.conflicts.is_empty(), "hooks: owner removal (replacer a takes over)")
	hb.remove_owner("a"); hb.remove_owner("c")
	check(not hb.active("dmg") and not hb.active("price"), "hooks: everything removed with its owners")
	check(hb.modify("none", 3) == 3, "hooks: modify on an unused point returns the value")

# ---------------------------------------------------------------- registry
func registry() -> void:
	var table := {"weapon_001": {"Name": "Pistol", "Damage": "10", "fx": {"color": "red", "size": 1}}}
	var r := ModContentRegistry.new("weapons", table, "comi")
	r.schema = {"required": ["Name"], "defaults": {"Damage": "1"}}
	var id := r.register("lasers", "rifle", {"Name": "Laser"})
	check(id == "lasers:rifle" and table.has("lasers:rifle") and table["lasers:rifle"].Damage == "1", "registry: register in the mod namespace, defaults applied, host table sees it")
	check(r.register("lasers", "other:x", {"Name": "X"}) == "" and r.last_error.contains("own namespace"), "registry: no ids in another namespace")
	check(r.register("lasers", "rifle2", {"Damage": "3"}) == "" and r.last_error.contains("Name"), "registry: schema enforced")
	check(r.register("other", "rifle", {"Name": "B"}) == "other:rifle", "registry: same local id, different mod: no clash")
	r.patch("lasers", "weapon_001", {"Damage": "20", "fx": {"size": 2}})
	check(table.weapon_001.Damage == "20" and table.weapon_001.fx.color == "red" and table.weapon_001.fx.size == 2, "registry: patch deep-merges")
	r.patch("buffs", "weapon_001", {"Damage": "30"})
	check(table.weapon_001.Damage == "30" and r.conflicts.size() == 1, "registry: second patch of the same field wins (load order) and is listed as a conflict")
	r.revert_owner("lasers")
	check(table.weapon_001.Damage == "30" and table.weapon_001.fx.size == 1 and not table.has("lasers:rifle"), "registry: undo one mod, the other's patch stays")
	r.revert_owner("buffs")
	check(table.weapon_001 == {"Name": "Pistol", "Damage": "10", "fx": {"color": "red", "size": 1}} and r.modified_ids() == ["other:rifle"], "registry: back to the original")
	r.remove("purist", "weapon_001")
	check(not table.has("weapon_001"), "registry: remove")
	r.revert_owner("purist")
	check(table.has("weapon_001"), "registry: removal undone")
	r.allow_override_base = false
	check(not r.override("x", "weapon_001", {"Name": "Y"}), "registry: original entries can be protected")
	check(r.ids_in("comi") == ["weapon_001"] and r.ids_in("other") == ["other:rifle"], "registry: ids by namespace")

# ---------------------------------------------------------------- packages
func _write(p: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _zip(p: String, files: Dictionary) -> void:
	var z := ZIPPacker.new()
	z.open(p)
	for name in files:
		z.start_file(name)
		z.write_file(files[name].to_utf8_buffer() if files[name] is String else files[name])
		z.close_file()
	z.close()

func _pck(p: String, files: Dictionary) -> void:
	var pk := PCKPacker.new()
	pk.pck_start(p)
	var i := 0
	for name in files:
		i += 1
		var src := TMP.path_join("pck_src_%d" % i)
		_write(src, files[name])
		pk.add_file("res://" + name, ProjectSettings.globalize_path(src))
	pk.flush()

func _manifest_text(id: String, type := "data", extra := {}) -> String:
	var d := {"id": id, "name": id, "version": "1.0.0", "type": type, "game_version": ">=0.1", "api_version": "^1"}
	d.merge(extra, true)
	return JSON.stringify(d)

func packages() -> void:
	# folder
	_write(TMP + "/pkg/folder/mod.json", _manifest_text("folder_mod", "data", {"data": ["d.json"]}))
	_write(TMP + "/pkg/folder/d.json", "{}")
	var pkg := ModPackage.open(TMP + "/pkg/folder")
	var m := pkg.read_manifest()
	check(pkg.error == "" and pkg.kind == ModPackage.Kind.FOLDER and m.id == "folder_mod" and ModValidator.check_package(pkg, m).ok(), "package: folder mod reads and validates")
	# pack-layout zip
	_zip(TMP + "/pkg/p.zip", {"mods/zip_mod/mod.json": _manifest_text("zip_mod", "content"), "mods/zip_mod/a.tscn": "[gd_scene format=3]\n[node name=\"A\" type=\"Node3D\"]\n"})
	pkg = ModPackage.open(TMP + "/pkg/p.zip")
	m = pkg.read_manifest()
	check(pkg.error == "" and pkg.kind == ModPackage.Kind.ZIP_PACK and pkg.mod_root_rel == "mods/zip_mod/" and m.id == "zip_mod" and ModValidator.check_package(pkg, m).ok(), "package: pack-layout zip lists and validates (%s)" % pkg.error)
	pkg.close()
	# flat zip
	_zip(TMP + "/pkg/f.zip", {"mod.json": _manifest_text("flat_mod"), "data/x.json": "{}"})
	pkg = ModPackage.open(TMP + "/pkg/f.zip")
	check(pkg.kind == ModPackage.Kind.ZIP_FLAT and pkg.read_manifest().id == "flat_mod" and pkg.files.size() == 2, "package: flat zip")
	pkg.close()
	# pck
	_pck(TMP + "/pkg/p.pck", {"mods/pck_mod/mod.json": _manifest_text("pck_mod", "content"), "mods/pck_mod/readme.txt": "hi"})
	pkg = ModPackage.open(TMP + "/pkg/p.pck")
	m = pkg.read_manifest()
	check(pkg.error == "" and pkg.kind == ModPackage.Kind.PCK and m != null and m.id == "pck_mod" and pkg.read_text("mods/pck_mod/readme.txt") == "hi", "package: PCK directory parsed without mounting (%s)" % pkg.error)
	# traversal / outside folder / code in a content mod / scripts in scenes / native libs
	_zip(TMP + "/pkg/evil.zip", {"mods/evil/mod.json": _manifest_text("evil", "content"), "mods/evil/../../project.godot": "x",
		"mods/other/x.txt": "x", "mods/evil/run.gd": "extends Node", "mods/evil/s.tscn": "[ext_resource type=\"Script\" path=\"res://x.gd\" id=\"1\"]",
		"mods/evil/lib.so": "x", ".godot/uid_cache.bin": "x", "mods/evil/b.scn": "x"})
	pkg = ModPackage.open(TMP + "/pkg/evil.zip")
	var rep := ModValidator.check_package(pkg, pkg.read_manifest())
	var txt := "\n".join(rep.errors)
	var want := ["climbs out", "outside the mod's folder", "cannot contain scripts", "carries a script", "native libraries", "would change the game", "as text"]
	var missing := want.filter(func(w): return not txt.contains(w))
	check(not rep.ok() and missing.is_empty(), "package: unsafe pack refused (%d errors%s)" % [rep.errors.size(), "" if missing.is_empty() else ", missing " + str(missing)])
	pkg.close()
	var zeros := PackedByteArray()
	zeros.resize(4 * 1048576)
	_zip(TMP + "/pkg/bomb.zip", {"mod.json": _manifest_text("bomb"), "big.json": zeros})
	pkg = ModPackage.open(TMP + "/pkg/bomb.zip")
	rep = ModValidator.check_package(pkg, pkg.read_manifest())
	check(not rep.ok() and "\n".join(rep.errors).contains("ZIP bomb"), "package: a zip bomb is caught from the directory sizes")
	pkg.close()
	_write(TMP + "/pkg/junk.zip", "not a zip at all")
	check(ModPackage.open(TMP + "/pkg/junk.zip").error != "", "package: a damaged archive is reported")
	_write(TMP + "/pkg/junk.pck", "GDPC garbage")
	check(ModPackage.open(TMP + "/pkg/junk.pck").error != "", "package: a damaged pck is reported")
	check(ModValidator.path_problem("C:/x") != "" and ModValidator.path_problem("a\\b") != "" and ModValidator.path_problem("a/./b") != "" and ModValidator.path_problem("a/b.txt") == "", "package: path rules")

# ---------------------------------------------------------------- saves
func saves() -> void:
	var root := TMP + "/data"
	var s1 := ModSaveStore.new(root, "saver", "1.0.0", 1)
	s1.save_slot({"coins": 5})
	s1.save_slot({"coins": 6})
	s1.save_slot({"coins": 7})
	check(s1.load_slot().coins == 7 and s1.backups().size() == 2, "save: slot saved, older versions kept as backups")
	check(s1.restore_backup("state", 2) and s1.load_slot().coins == 5, "save: backup restored")
	var s2 := ModSaveStore.new(root, "saver", "2.0.0", 3)
	s2.add_migration(1, func(d): return {"gold": d.coins * 10})
	s2.add_migration(2, func(d): d["gems"] = 1; return d)
	var d := s2.load_slot()
	check(d.size() == 2 and d.get("gold") == 50 and d.get("gems") == 1 and FileAccess.file_exists(s2.slot_path() + ".premigrate"), "save: migrated 1 -> 3 after a pre-migration backup %s" % str(d))
	var s0 := ModSaveStore.new(root, "saver", "0.9.0", 1)
	d = s0.load_slot()
	check(d.has("gold") and s0.read_only_slots.has("state") and s0.save_slot({"x": 1}) != OK, "save: data from a newer mod version is read-only (downgrade)")
	var f := FileAccess.open(s2.slot_path(), FileAccess.WRITE)
	f.store_string("{broken")
	f.close()
	check(s2.load_slot().has("gold"), "save: damaged slot falls back to its backup")
	check(ModSaveStore.read_index(root).has("saver"), "save: the index records mods with saved data")

# ---------------------------------------------------------------- manager
var mgr: ModManager

func st(id: String) -> String:
	return mgr.registry.get_entry(id).state_name()

func _boot_manager(users: String, weapons: Dictionary, args := PackedStringArray(), declare := false) -> void:
	if mgr:
		mgr.queue_free()
		await process_frame
	mgr = ModManager.new()
	mgr.setup({"game_id": "comi", "game_version": "0.19.0", "api_version": "1.0.0", "builtin_dir": TMP + "/none", "user_dir": users, "data_dir": TMP + "/mdata"})
	if declare: mgr.hooks.declare("dmg", true, "test")
	mgr.add_registry(ModContentRegistry.new("weapons", weapons, "comi"))
	root.add_child(mgr)
	mgr.boot(args)

func manager() -> void:
	var users := TMP + "/mods"
	DirAccess.make_dir_recursive_absolute(users)
	var weapons := {"weapon_001": {"Name": "Pistol", "Damage": "10"}}
	# a data mod (folder)
	_write(users + "/data_one/mod.json", _manifest_text("data_one", "data", {"data": ["w.json"]}))
	_write(users + "/data_one/w.json", JSON.stringify({"registry": "weapons", "entries": {"blaster": {"Name": "Blaster", "Damage": "40"}}, "patches": {"weapon_001": {"Damage": "12"}}}))
	# a script mod (folder) depending on it
	_write(users + "/script_one/mod.json", _manifest_text("script_one", "script", {"entry": "main.gd", "dependencies": {"data_one": "^1"}}))
	_write(users + "/script_one/main.gd", "extends RefCounted\nvar ctx\nfunc _mod_init(c):\n\tctx = c\n\tc.modify(\"dmg\", func(v, a): return v * 3.0)\n\tc.on(\"ping\", func(p): p.got.append(c.id))\nfunc _mod_ready():\n\tctx.logger.info(\"ready!\")\n")
	# a broken data mod (bad registry), a mod with a missing dependency, an invalid manifest
	_write(users + "/broken/mod.json", _manifest_text("broken", "data", {"data": ["b.json"]}))
	_write(users + "/broken/b.json", JSON.stringify({"registry": "nope", "entries": {"a": {}}}))
	_write(users + "/lonely/mod.json", _manifest_text("lonely", "data", {"dependencies": {"ghost": "*"}}))
	_write(users + "/invalid/mod.json", "{\"id\": 3}")
	# a script mod whose init errors at run time
	_write(users + "/crashy/mod.json", _manifest_text("crashy", "script", {"entry": "main.gd"}))
	_write(users + "/crashy/main.gd", "extends RefCounted\nfunc _mod_init(c):\n\tc.register(\"weapons\", \"crash_gun\", {\"Name\": \"C\"})\n\tvar a = null\n\ta.boom()\n")
	await _boot_manager(users, weapons, PackedStringArray(), true)
	check(st("script_one") == "needs trust" and st("data_one") == "loaded", "manager: code mods wait for trust, data mods load (%s, %s)" % [st("script_one"), st("data_one")])
	check(weapons.has("data_one:blaster") and weapons.weapon_001.Damage == "12", "manager: data mod applied to the host table")
	check(st("broken") == "failed" and st("lonely") == "blocked" and st("invalid") == "invalid", "manager: broken / missing dependency / invalid (%s, %s, %s)" % [st("broken"), st("lonely"), st("invalid")])
	check(mgr.diagnostics().contains("ghost") and mgr.diagnostics().contains("nope"), "manager: diagnostics name the reasons")
	mgr.mark_boot_ok()
	# trust the script mods, reboot
	mgr.set_trusted("script_one", true)
	mgr.set_trusted("crashy", true)
	check(mgr.restart_required, "manager: changes ask for a restart")
	mgr.shutdown_all()
	check(not weapons.has("data_one:blaster") and weapons.weapon_001.Damage == "10", "manager: shutting everything down restores the host table")
	await _boot_manager(users, weapons, PackedStringArray(), true)
	await process_frame
	await process_frame
	check(st("script_one") == "ready" and mgr.load_order.find("data_one") < mgr.load_order.find("script_one"), "manager: trusted script mod ready, after its dependency %s" % str(mgr.load_order))
	check(mgr.hooks.modify("dmg", 2.0) == 6.0, "manager: the script mod's hook works")
	var p := {"got": []}
	mgr.events.emit("ping", p)
	check(p.got == ["script_one"], "manager: the script mod's listener works")
	check(st("crashy") == "failed" and not weapons.has("crashy:crash_gun"), "manager: a script error in init fails the mod and undoes its registrations (%s)" % st("crashy"))
	check("\n".join(mgr.registry.get_entry("crashy").errors).contains("boom"), "manager: the script error is charged to the mod")
	mgr.mark_boot_ok()
	# tampering with a trusted mod drops the trust
	_write(users + "/script_one/main.gd", FileAccess.get_file_as_string(users + "/script_one/main.gd") + "\n# changed\n")
	var e2 := ModPackage.open(users + "/script_one")
	check(not mgr.config.is_trusted("script_one", e2.content_hash()), "manager: a changed package is no longer trusted")
	# shut a mod down live: hooks, listeners, registrations undone
	mgr.shutdown_mod("script_one")
	mgr.shutdown_mod("data_one")
	check(not mgr.hooks.active("dmg") and not mgr.events.has_listeners("ping") and not weapons.has("data_one:blaster") and weapons.weapon_001.Damage == "10", "manager: shutdown undoes hooks, listeners and content")
	# safe mode
	mgr.request_safe_mode()
	await _boot_manager(users, weapons)
	check(mgr.safe_mode and mgr.active_ids().is_empty() and not weapons.has("data_one:blaster"), "manager: safe mode loads no external mod")
	check(mgr.config.boot_attempts == 1, "manager: boot sentinel counts the start (%d)" % mgr.config.boot_attempts)
	mgr.mark_boot_ok()
	check(mgr.config.boot_attempts == 0, "manager: reaching the menu clears the sentinel")
	await _boot_manager(users, weapons)
	check(not mgr.safe_mode and st("data_one") == "loaded", "manager: safe mode lasts one start")
	await _boot_manager(users, weapons)
	check(not mgr.safe_mode, "manager: one start without reaching the menu is tolerated")
	await _boot_manager(users, weapons)
	check(mgr.safe_mode and mgr.safe_reason.contains("did not reach"), "manager: two failed starts in a row start in safe mode")
	mgr.mark_boot_ok()
	# import / update / uninstall
	_zip(TMP + "/incoming.zip", {"mod.json": _manifest_text("imported", "data"), "x.json": "{}"})
	var res := mgr.import_mod(TMP + "/incoming.zip")
	check(res.ok and DirAccess.dir_exists_absolute(users + "/imported") and FileAccess.file_exists(users + "/imported/mod.json"), "manager: flat zip imported into its folder (%s)" % res.get("message"))
	_zip(TMP + "/evil_in.zip", {"mod.json": _manifest_text("evil_in", "data"), "../escape.txt": "x"})
	res = mgr.import_mod(TMP + "/evil_in.zip")
	check(not res.ok and not FileAccess.file_exists(TMP + "/escape.txt") and not DirAccess.dir_exists_absolute(users + "/evil_in"), "manager: import refuses path traversal (%s)" % res.get("message"))
	_pck(TMP + "/incoming.pck", {"mods/packed/mod.json": _manifest_text("packed", "content")})
	res = mgr.import_mod(TMP + "/incoming.pck")
	check(res.ok and FileAccess.file_exists(users + "/packed.pck"), "manager: pck imported")
	await _boot_manager(users, weapons, PackedStringArray(["--safe-mode"]))
	check(mgr.registry.get_entry("packed") != null and mgr.registry.get_entry("imported") != null, "manager: imported mods discovered on the next start")
	_zip(TMP + "/incoming2.zip", {"mod.json": JSON.stringify({"id": "imported", "name": "imported", "version": "1.1.0", "type": "data", "game_version": "*", "api_version": "*"})})
	res = mgr.import_mod(TMP + "/incoming2.zip")
	check(res.ok and res.updated and res.previous == "1.0.0", "manager: update replaces the old version (kept in .backup) %s" % str(res))
	ModSaveStore.new(TMP + "/mdata", "imported", "1.1.0", 1).save_slot({"kept": true})
	check(mgr.uninstall("imported") and not DirAccess.dir_exists_absolute(users + "/imported") and DirAccess.dir_exists_absolute(users + "/.trash"), "manager: uninstall moves the mod to .trash")
	check(ModSaveStore.new(TMP + "/mdata", "imported", "1.1.0", 1).load_slot().get("kept") == true, "manager: an uninstalled mod's saved data is kept")
	mgr.queue_free()
	mgr = null
	await process_frame

func _rm(p: String) -> void:
	var d := DirAccess.open(p)
	if d == null: return
	d.include_hidden = true
	for f in d.get_files(): d.remove(f)
	for s in d.get_directories(): _rm(p.path_join(s))
	DirAccess.remove_absolute(p)
