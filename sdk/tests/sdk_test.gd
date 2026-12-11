extends SceneTree
## The SDK (M11): templates -> new mods that pass the game's checks; mod.json editing; the SDK's
## extra checks (unknown hook, event, registry names); export to flat .zip, pack .zip and .pck
## (with imported assets, from the examples) and the exported files passing the checks again; the
## Mod Creator dock driven like a user; the command line; the stubs and the copied runtime match
## the game (sdk_info.json).
##   godot --headless --path sdk --import && godot --headless --path sdk --script tests/sdk_test.gd

const TMP := "user://sdk_test"
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	_rm(TMP)
	var root_dir := TMP + "/mods"
	DirAccess.make_dir_recursive_absolute(root_dir)
	var info := ModSDK.info()
	check(info.get("game_version", "") != "" and info.get("api_version", "").begins_with("1.") and info.get("hooks", []).size() >= 10, "sdk_info.json: game %s, API %s" % [info.get("game_version"), info.get("api_version")])
	check(ModSDK.templates() == PackedStringArray(["content", "data", "library", "overhaul", "script", "total_conversion"]), "six templates %s" % str(ModSDK.templates()))
	# ---- every template makes a mod that passes, and exports
	for t in ModSDK.templates():
		var id := "t_" + t
		var r := ModSDK.new_mod(t, id, "Test " + t.capitalize(), root_dir)
		check(r.ok and FileAccess.file_exists(root_dir.path_join(id).path_join("mod.json")), "new %s mod: %s" % [t, r.message])
		var mj := FileAccess.get_file_as_string(root_dir.path_join(id).path_join("mod.json"))
		check(not mj.contains("{{") and mj.contains("\"%s\"" % id), "%s: placeholders filled" % t)
		var v := ModSDK.validate(root_dir.path_join(id))
		check(v.ok and v.warnings.is_empty(), "%s mod passes the game's checks %s" % [t, ModSDK.report(v)])
		var ex := ModSDK.export_mod(root_dir.path_join(id), "zip", TMP + "/out/%s.zip" % id)
		check(ex.ok and ex.kind == "zip (flat)" and ModExporter.validate(ex.path, ModSDK.game_version(), ModSDK.api_version()).ok, "%s exports to a flat zip that passes again (%s)" % [t, ex.message])
	var pk := ModSDK.export_mod(root_dir.path_join("t_script"), "pck", TMP + "/out/t_script.pck")
	var pkg := ModPackage.open(pk.path)
	check(pk.ok and pkg.kind == ModPackage.Kind.PCK and pkg.has_file("mods/t_script/main.gd"), "a script mod exports to .pck with mods/<id>/ inside")
	pkg.close()
	# ---- refused names and checks
	check(not ModSDK.new_mod("data", "Bad Id", "", root_dir).ok and not ModSDK.new_mod("data", "t_data", "", root_dir).ok and not ModSDK.new_mod("nope", "x_y", "", root_dir).ok, "bad id, existing mod, unknown template refused")
	var m := ModSDK.write_manifest(root_dir.path_join("t_data"), {"version": "1.2.0", "authors": ["A", "B"]})
	var back = JSON.parse_string(FileAccess.get_file_as_string(root_dir.path_join("t_data/mod.json")))
	check(m.ok and back.version == "1.2.0" and back.authors == ["A", "B"] and back.data == ["content.json"], "mod.json updated, other fields kept")
	var bad := ModSDK.write_manifest(root_dir.path_join("t_data"), {"version": "one"})
	back = JSON.parse_string(FileAccess.get_file_as_string(root_dir.path_join("t_data/mod.json")))
	check(not bad.ok and back.version == "1.2.0", "a bad mod.json is refused and not written: %s" % "; ".join(bad.errors))
	var newer := ModSDK.write_manifest(root_dir.path_join("t_data"), {"game_version": ">=9.0"})
	check(not newer.ok, "a game version the SDK's game cannot satisfy is refused")
	_write(root_dir.path_join("t_script/extra.gd"), "extends RefCounted\nfunc go(c):\n\tc.modify(\"no.such_hook\", func(v, a): return v)\n\tc.on(\"nobody.sends\", func(p): pass)\n\tc.on(\"t_script.mine\", func(p): pass)\n\tc.register(\"spaceships\", \"x\", {})\n")
	var w := ModSDK.validate(root_dir.path_join("t_script"))
	var wt := "\n".join(w.warnings)
	check(w.ok and wt.contains("no.such_hook") and wt.contains("nobody.sends") and not wt.contains("t_script.mine") and wt.contains("spaceships"), "unknown hook, event and registry names are warned about (own events allowed)")
	_write(root_dir.path_join("t_data/content.json"), "[{\"registry\": \"spaceships\", \"entries\": {}}]")
	var e := ModSDK.validate(root_dir.path_join("t_data"))
	check(not e.ok and "\n".join(e.errors).contains("spaceships"), "a data file naming a missing registry is an error")
	_write(root_dir.path_join("t_data/sneaky.gd"), "extends Node\n")
	check(not ModSDK.export_mod(root_dir.path_join("t_data"), "zip", TMP + "/out/sneaky.zip").ok and not FileAccess.file_exists(TMP + "/out/sneaky.zip"), "a data mod with a script is not exported")
	# ---- platform checks: services, paths in data, other mods' extension points
	DirAccess.remove_absolute(root_dir.path_join("t_data/sneaky.gd"))
	var lib := ModSDK.validate(root_dir.path_join("t_library"))
	check(lib.ok and lib.warnings.is_empty(), "the library template's own hook, event and registry pass")
	_write(root_dir.path_join("t_script/uses.gd"), "extends RefCounted\nfunc go(c):\n\tc.modify(\"t_library.points\", func(v, a): return v)\n\tc.on(\"t_library.scored\", func(p): pass)\n\tc.register(\"t_library.bonuses\", \"x\", {\"points\": 1})\n")
	ModSDK.write_manifest(root_dir.path_join("t_script"), {"services": {"t_library.counter": "^1"}})
	var uses := ModSDK.validate(root_dir.path_join("t_script"))
	var ut := "\n".join(uses.warnings)
	check(uses.ok and not ut.contains("t_library."), "a mod using a library's service may use its hook, event and registry %s" % ut)
	ModSDK.write_manifest(root_dir.path_join("t_script"), {"services": {"comi.nope": "^1"}})
	check(not ModSDK.validate(root_dir.path_join("t_script")).ok, "a game service that does not exist is an error")
	ModSDK.write_manifest(root_dir.path_join("t_script"), {"services": {"comi.bot_brain": "^9"}})
	check(not ModSDK.validate(root_dir.path_join("t_script")).ok, "a game service out of range is an error")
	ModSDK.write_manifest(root_dir.path_join("t_script"), {"services": {"comi.bot_brain": "^1"}, "provides": {"comi.mine": "1.0.0"}})
	check(not ModSDK.validate(root_dir.path_join("t_script")).ok, "a mod may not provide a game name")
	ModSDK.write_manifest(root_dir.path_join("t_script"), {"provides": {}})
	_write(root_dir.path_join("t_data/content.json"), "[{\"registry\": \"brains\", \"entries\": {\"b\": {\"script\": \"./brain.gd\"}}}]")
	var miss := ModSDK.validate(root_dir.path_join("t_data"))
	check(not miss.ok and "\n".join(miss.errors).contains("./brain.gd"), "a ./ path that is not in the mod is an error")
	_write(root_dir.path_join("t_data/content.json"), "[{\"registry\": \"brains\", \"entries\": {\"b\": {\"script\": \"user://mods/other/brain.gd\"}}}]")
	var steal := ModSDK.validate(root_dir.path_join("t_data"))
	check(not steal.ok and "\n".join(steal.errors).contains("another mod"), "naming another mod's script is an error")
	_write(root_dir.path_join("t_data/content.json"), "[{\"registry\": \"weapons\", \"entries\": {}}]")
	# ---- examples with imported assets: pack zip and pck
	for d in ModSDK.mod_dirs():
		if not d.begins_with("res://examples/"): continue
		var has_import := ModExporter.list_files(d).any(func(f): return f.ends_with(".import"))
		var out := ModSDK.export_mod(d, "pck", TMP + "/out/%s.pck" % d.get_file())
		check(out.ok, "example %s exports to .pck (%s)" % [d.get_file(), ModSDK.report(out)])
		if has_import:
			var z := ModSDK.export_mod(d, "zip", TMP + "/out/%s.zip" % d.get_file())
			var zp := ModPackage.open(z.path)
			check(z.ok and z.kind == "zip (pack)" and zp.files.any(func(f): return f.path.begins_with(".godot/imported/")), "example %s: imported assets go in a pack zip" % d.get_file())
			zp.close()
	# ---- the dock, driven like a user
	ModSDK.extra_roots = [TMP + "/dock"]
	DirAccess.make_dir_recursive_absolute(TMP + "/dock")
	var dock = load("res://addons/comi_mod_creator/dock.gd").new()
	dock.dest_root = TMP + "/dock"
	root.add_child(dock)
	await process_frame
	dock.template.select(Array(ModSDK.templates()).find("script"))
	dock.new_id.text = "dock_mod"
	dock.new_name.text = "Dock Mod"
	var c: Dictionary = dock.create()
	check(c.ok and dock.selected() == TMP + "/dock/dock_mod" and dock.fields.name.text == "Dock Mod", "dock: Create makes the mod and selects it")
	dock.fields.version.text = "2.0.0"
	dock.fields.authors.text = "Me, You"
	check(dock.save_fields().ok and JSON.parse_string(FileAccess.get_file_as_string(TMP + "/dock/dock_mod/mod.json")).authors == ["Me", "You"], "dock: Save mod.json")
	check(dock.check().ok and dock.output.get_parsed_text().contains("passes"), "dock: Check")
	var de: Dictionary = dock.export("zip")
	check(de.ok and FileAccess.file_exists(de.path) and dock.output.get_parsed_text().contains("exported"), "dock: Export .zip -> %s" % de.path.get_file())
	DirAccess.remove_absolute(de.path)
	dock.queue_free()
	ModSDK.extra_roots = []
	# ---- command line
	var outl := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "tools/mod_cli.gd", "--", "validate", ProjectSettings.globalize_path(TMP + "/out/t_data.zip")], outl, true)
	check(code == 0 and "\n".join(outl).contains("passes the game's checks"), "command line: validate a zip (exit %d)" % code)
	outl = []
	code = OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "tools/mod_cli.gd", "--", "new", "data", "Bad Id"], outl, true)
	check(code == 1, "command line: a bad id fails with exit 1")
	# ---- stubs and runtime copy
	check(ModAPI.VERSION == info.api_version and load("res://api/actor.gd") != null and ClassDB.class_exists("CharacterBody3D"), "API stubs load (ModAPI %s, Actor)" % ModAPI.VERSION)
	_rm(TMP)
	print("SDK TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

func _write(p: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _rm(p: String) -> void:
	var d := DirAccess.open(p)
	if d == null: return
	d.include_hidden = true
	for f in d.get_files(): d.remove(f)
	for s in d.get_directories(): _rm(p.path_join(s))
	DirAccess.remove_absolute(p)
