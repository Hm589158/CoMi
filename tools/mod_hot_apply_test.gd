extends SceneTree
## Mods applied in the same session (Mods.apply_changes / ModManager.reload), no restart:
##   - a data mod installed by IMPORT is on at once (its weapon in the table), off and on again;
##   - a trusted script mod runs at once; its UPDATE (a new folder version) runs the new code;
##   - a .pck mod (the Workshop's format) and its update: the new pack is mounted over the old one
##     and its scripts, a preloaded helper too, are read again (not the cached old version);
##   - uninstall: its content and code are gone; the save's items of a mod that went away are
##     parked and come back with it; the equipped slot falls back and returns;
##   - safe mode on and off in the session; a change during a LAN room waits, and applies by itself
##     (Mods.auto_apply) once the room is left; several changes in a row become one reload;
##   - a pack whose .import points at a file that is not an import of its own is refused, and an
##     update never replaces an import the game (or another mod) already has
##     (packs are mounted with replace_files on update, so they may only hold their own files).
## Run: godot --headless --path . --script tools/mod_hot_apply_test.gd

const TestState = preload("res://tools/test_state.gd")
const DIR := "user://mod_hot_apply_test"
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: failures += 1

const CODE := """extends RefCounted
const V := "%s"
func _mod_init(c) -> void:
	c.register("weapons", "probe", {"base": "weapon_005", "TextName": "CODE " + V})
"""

const PACK_MAIN := """extends RefCounted
const H = preload("res://mods/hot_pack/helper.gd")
func _mod_init(c) -> void:
	c.register("weapons", "probe", {"base": "weapon_005", "TextName": H.LABEL})
"""

func _init() -> void:
	await process_frame
	var state := TestState.new(self)
	state.reset_fixture()
	var mods = root.get_node("Mods")
	var prof = root.get_node("Profile")
	var net = root.get_node("Net")
	var mgr: ModManager = mods.manager
	var user0 := mgr.user_dir
	var data0 := mgr.data_dir
	var auto0: bool = mods.auto_apply
	mods.auto_apply = false
	_rm(DIR)
	mgr.shutdown_all()
	mgr.user_dir = DIR + "/mods"
	mgr.data_dir = DIR + "/data"
	var s: Dictionary = await mods.apply_changes()
	check(s.ok and mgr.active_ids().is_empty() and not mgr.restart_required, "an empty mods folder applied in the session: no mods")
	# ---------------------------------------------------------------- a data mod
	_mod(DIR + "/in/hot_data", {"id": "hot_data", "type": "data", "data": ["content.json"]}, "",
		{"content.json": JSON.stringify([{"registry": "weapons", "entries": {"blade": {"base": "weapon_005", "TextName": "HOT BLADE"}}}])})
	var r: Dictionary = mgr.import_mod(DIR + "/in/hot_data")
	check(r.ok and mgr.restart_required, "IMPORT of a data mod: a change waits (%s)" % r.get("message", ""))
	s = await mods.apply_changes()
	check(s.ok and mgr.is_active("hot_data") and DB.WEAPONS.has("hot_data:blade") and s.added == ["hot_data"], "applied: the data mod is on, its weapon is in the table (no restart)")
	check(not mgr.restart_required, "nothing waits after the apply")
	print("perf: one apply %.1f ms" % (int(s.usec) / 1000.0))
	# the player owns and equips its weapon; turning the mod off parks it, on again brings it back
	prof.weapons["hot_data:blade"] = 1
	prof.equip[0] = "hot_data:blade"
	mgr.set_enabled("hot_data", false)
	s = await mods.apply_changes()
	check(not mgr.is_active("hot_data") and not DB.WEAPONS.has("hot_data:blade") and s.removed == ["hot_data"], "turned off and applied: the weapon is gone from the table")
	check(not prof.weapons.has("hot_data:blade") and prof.equip[0] != "hot_data:blade" and prof.parked.get("weapons", {}).has("hot_data:blade"), "the save's weapon of the mod is parked, the slot falls back (%s)" % prof.equip[0])
	mgr.set_enabled("hot_data", true)
	s = await mods.apply_changes()
	check(mgr.is_active("hot_data") and DB.WEAPONS.has("hot_data:blade"), "on again: the weapon is back in the table")
	check(prof.weapons.has("hot_data:blade") and prof.equip[0] == "hot_data:blade", "the parked weapon and its slot come back")
	# ---------------------------------------------------------------- a script mod and its update
	_mod(DIR + "/in/hot_code", {"id": "hot_code", "type": "script", "entry": "main.gd"}, CODE % "ONE")
	r = mgr.import_mod(DIR + "/in/hot_code")
	s = await mods.apply_changes()
	check(r.ok and mgr.registry.get_entry("hot_code").state == ModEntry.State.UNTRUSTED and not DB.WEAPONS.has("hot_code:probe"), "a script mod installs but waits for trust: no code ran")
	mgr.set_trusted("hot_code", true)
	s = await mods.apply_changes()
	check(mgr.is_active("hot_code") and _label("hot_code:probe") == "CODE ONE", "trusted and applied: its code runs at once (%s)" % _label("hot_code:probe"))
	_mod(DIR + "/in/hot_code2", {"id": "hot_code", "type": "script", "entry": "main.gd", "version": "1.1.0"}, CODE % "TWO")
	r = mgr.import_mod(DIR + "/in/hot_code2")
	s = await mods.apply_changes()
	check(r.ok and r.updated and mgr.registry.get_entry("hot_code").state == ModEntry.State.UNTRUSTED and not DB.WEAPONS.has("hot_code:probe"), "its update changes the code: trust is asked again, the old code is off")
	mgr.set_trusted("hot_code", true)
	s = await mods.apply_changes()
	check(_label("hot_code:probe") == "CODE TWO" and mgr.registry.get_entry("hot_code").version() == "1.1.0" and s.added == ["hot_code"],
		"the update runs the new code in the same session (%s; off while it waited for trust, so it counts as added)" % _label("hot_code:probe"))
	# ---------------------------------------------------------------- a .pck mod and its update
	var p1 := _pack(DIR + "/in/hot_pack_1.pck", "1.0.0", "PACK ONE")
	r = mgr.import_mod(p1)
	check(r.ok and mgr.trust_package("hot_pack", str(r.path)), "IMPORT of a .pck script mod, trusted (%s)" % r.get("message", ""))
	s = await mods.apply_changes()
	check(mgr.is_active("hot_pack") and _label("hot_pack:probe") == "PACK ONE", "applied: the pack is mounted and its code runs (%s)" % _label("hot_pack:probe"))
	var p2 := _pack(DIR + "/in/hot_pack_2.pck", "2.0.0", "PACK TWO")
	r = mgr.import_mod(p2)
	check(r.ok and mgr.trust_package("hot_pack", str(r.path)), "its update (a new .pck), trusted")
	s = await mods.apply_changes()
	check(mgr.is_active("hot_pack") and mgr.registry.get_entry("hot_pack").version() == "2.0.0" and _label("hot_pack:probe") == "PACK TWO" and s.updated == ["hot_pack"],
		"the new pack is mounted over the old one and its preloaded helper is read again (%s)" % _label("hot_pack:probe"))
	s = await mods.apply_changes()
	check(_label("hot_pack:probe") == "PACK TWO", "an unchanged pack is left as it is on the next apply")
	# ---------------------------------------------------------------- uninstall
	check(mgr.uninstall("hot_code"), "uninstall the script mod")
	s = await mods.apply_changes()
	check(not DB.WEAPONS.has("hot_code:probe") and mgr.registry.get_entry("hot_code") == null and s.removed == ["hot_code"], "applied: its code and content are gone")
	# ---------------------------------------------------------------- safe mode in the session
	s = await mods.apply_changes(true)
	check(mgr.safe_mode and mgr.active_ids().is_empty() and not DB.WEAPONS.has("hot_data:blade"), "safe mode at once: none of the player's mods")
	s = await mods.apply_changes(false)
	check(not mgr.safe_mode and mgr.is_active("hot_data") and mgr.is_active("hot_pack"), "safe mode off at once: the mods are back")
	# ---------------------------------------------------------------- a LAN room: the change waits
	mgr.set_enabled("hot_data", false)
	net.role = net.HOST
	s = await mods.apply_changes()
	check(not s.ok and str(s.get("message", "")).contains("LAN") and mgr.is_active("hot_data") and mgr.restart_required, "in a LAN room nothing changes: %s" % s.get("message", ""))
	mods.auto_apply = true
	mods._auto_apply()
	await process_frame
	check(mgr.is_active("hot_data"), "auto apply waits while the room is open")
	net.role = net.OFF
	mods._on_scene_changed()   # back in the menus
	for i in 6: await process_frame
	check(not mgr.is_active("hot_data") and not mgr.restart_required, "the room left: the waiting change applied by itself")
	# several changes in a row: one reload
	var applied := [0]
	var count := func(_s): applied[0] += 1
	mods.changes_applied.connect(count)
	mgr.set_enabled("hot_data", true)
	mgr.move("hot_data", 1)
	mgr.set_enabled("hot_pack", false)
	for i in 8: await process_frame
	mods.changes_applied.disconnect(count)
	check(applied[0] == 1 and mgr.is_active("hot_data") and not mgr.is_active("hot_pack"), "three changes in a row: applied by themselves in %d reload(s)" % applied[0])
	mods.auto_apply = false
	# ---------------------------------------------------------------- a pack reaching for other imports
	var bad := DIR + "/in/hot_bad.pck"
	var pk := PCKPacker.new()
	pk.pck_start(bad)
	_pack_text(pk, "mods/hot_bad/mod.json", JSON.stringify({"id": "hot_bad", "name": "Bad", "version": "1.0.0", "type": "content", "game_version": ">=0.19", "api_version": "^1"}))
	_pack_text(pk, "mods/hot_bad/skin.png.import", "[remap]\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\npath=\"res://.godot/imported/icon.png-0123456789abcdef0123456789abcdef.ctex\"\n")
	_pack_text(pk, ".godot/imported/icon.png-0123456789abcdef0123456789abcdef.ctex", "not a texture")
	pk.flush()
	r = mgr.import_mod(bad)
	check(not r.ok and str(r.message).contains("not an import of"), "a pack pointing at another file's import is refused: %s" % str(r.get("message", "")).get_slice("\n", 0))
	# ------------------------------------------------- an update bringing an import the game has
	var game_import := "res://.godot/imported/01L.png-42d2976d2386d6810f07cd57421527cd.s3tc.ctex"
	var game_bytes := FileAccess.get_file_as_bytes(game_import)
	var p3 := _pack(DIR + "/in/hot_pack_3.pck", "3.0.0", "PACK THREE", {
		"mods/hot_pack/01L.png.import": "[remap]\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\npath=\"%s\"\n" % game_import,
		game_import.trim_prefix("res://"): "not a texture"})
	r = mgr.import_mod(p3)
	check(r.ok and mgr.trust_package("hot_pack", str(r.path)), "an update whose import has the game's name passes the file checks")
	mgr.set_enabled("hot_pack", true)
	s = await mods.apply_changes()
	var hp: ModEntry = mgr.registry.get_entry("hot_pack")
	check(not game_bytes.is_empty() and not mgr.is_active("hot_pack") and "\n".join(hp.errors).contains("cannot replace") and FileAccess.get_file_as_bytes(game_import) == game_bytes,
		"...but it is not mounted over the game's import (%s)" % "; ".join(hp.errors))
	# ---------------------------------------------------------------- clean up
	mods.auto_apply = auto0
	mgr.shutdown_all()
	mgr.user_dir = user0
	mgr.data_dir = data0
	await mods.apply_changes(false)
	_rm(DIR)
	state.restore()
	print("MOD HOT APPLY TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

func _label(id: String) -> String:
	return str(DB.WEAPONS[id].get("TextName", "")) if DB.WEAPONS.has(id) else ""

## A .pck the way the Workshop ships script mods: files under mods/hot_pack/.
func _pack(path: String, version: String, label: String, extra := {}) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var pk := PCKPacker.new()
	pk.pck_start(path)
	_pack_text(pk, "mods/hot_pack/mod.json", JSON.stringify({"id": "hot_pack", "name": "Hot Pack", "version": version, "type": "script",
		"entry": "main.gd", "game_version": ">=0.19", "api_version": "^1"}))
	_pack_text(pk, "mods/hot_pack/main.gd", PACK_MAIN)
	_pack_text(pk, "mods/hot_pack/helper.gd", "extends RefCounted\nconst LABEL := \"%s\"\n" % label)
	for f in extra: _pack_text(pk, f, extra[f])
	pk.flush()
	return path

func _pack_text(pk: PCKPacker, res_path: String, text: String) -> void:
	var tmp := DIR + "/pack_tmp/%d_%s" % [Time.get_ticks_usec(), res_path.replace("/", "_")]   # read at flush: one file each
	DirAccess.make_dir_recursive_absolute(tmp.get_base_dir())
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	pk.add_file("res://" + res_path, ProjectSettings.globalize_path(tmp))

func _mod(dir: String, m: Dictionary, script := "", files := {}) -> void:
	var full := {"name": m.id, "version": "1.0.0", "game_version": ">=0.19", "api_version": "^1"}
	full.merge(m, true)
	_write(dir.path_join("mod.json"), JSON.stringify(full))
	if script != "": _write(dir.path_join("main.gd"), script)
	for f in files: _write(dir.path_join(f), files[f])

func _write(p: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _rm(p: String) -> void:
	var d := DirAccess.open(p)
	if d == null: return
	d.include_hidden = true
	for f in d.get_files(): DirAccess.remove_absolute(p.path_join(f))
	for sub in d.get_directories(): _rm(p.path_join(sub))
	DirAccess.remove_absolute(p)
