extends SceneTree
## Modding M6-M8: play modes from the "modes" registry with Zombies as the built-in mod
## comi_zombies; its progress in its own save store; parking of the content of missing mods in the
## player's save (and its return); player.cfg version and backups; LAN fingerprints; dependency and
## compatibility rules on real mod folders with the game's own version.
##   godot --headless --path . --script tools/modding_modes_saves_test.gd

const TestState = preload("res://tools/test_state.gd")
const DIR := "user://modding_modes_test"
const ZDATA := "user://mod_data/comi_zombies"
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	var state := TestState.new(self)
	var zkeep := _snapshot(ZDATA)
	state.reset_fixture()
	var mods = root.get_node("Mods")
	var profile = root.get_node("Profile")
	var net = root.get_node("Net")
	var mgr: ModManager = mods.manager
	var edition = load("res://game/core/edition.gd")
	# ---- M6 modes: Zombies comes from the built-in mod
	var ze: ModEntry = mgr.registry.get_entry("comi_zombies")
	check(ze != null and ze.builtin and ze.state_name() == "ready" and ze.manifest.network == "mode", "comi_zombies is a built-in mod, ready (%s)" % (ze.state_name() if ze else "missing"))
	check(GameModes.table.has("comi_zombies:zombies") and GameModes.id_of("Zombies") == "comi_zombies:zombies", "the mod registered the Zombies mode")
	for m in ["Team Deathmatch", "Duel", "Shooting Range", "King of the Hill", "Drop the Bomb"]:
		if not GameModes.available(m): check(false, "original mode %s available" % m)
	edition.force(1)
	check(GameModes.available("Zombies") and GameModes.path("Zombies", "controller") == "res://mods/comi_zombies/zombie_mode.gd", "Extended: Zombies available, its controller from the registry")
	check(GameModes.maps("Zombies").map(func(m): return m.id) == ["Map011_Net", "Map012_Net"], "Zombies maps are those with a layout %s" % str(GameModes.maps("Zombies")))
	check(net.modes().has("Zombies"), "LAN rooms offer Zombies")
	edition.force(0)
	check(not GameModes.available("Zombies") and not net.modes().has("Zombies"), "Classic: the built-in copy is hidden (the player's own copy would show)")
	edition.force(1)
	# ---- the mod's progress store
	var zctx: ModContext = mgr.context_of("comi_zombies")
	profile.zombie_best = 7
	profile.zombie_overlord = true
	profile._save_changed()
	var st := zctx.save.load_slot("progress")
	check(int(st.get("best", 0)) >= 7 and st.get("overlord") == true, "progress kept in user://mod_data/comi_zombies/progress.json %s" % str(st))
	profile.zombie_best = 0
	profile.zombie_overlord = false
	profile._save_changed()
	check(int(zctx.save.load_slot("progress").get("best", 0)) >= 7, "a profile reset never lowers the mod's store")
	ze.instance._restore_progress()
	check(profile.zombie_best >= 7 and profile.zombie_overlord, "progress comes back into the profile from the mod's store")
	# ---- M8 parking: content of a missing mod is kept, then comes back
	var weapons: ModContentRegistry = mods.registry("weapons")
	var avatars: ModContentRegistry = mods.registry("avatars")
	weapons.register("ghost_mod", "gun", {"base": "weapon_005", "TextName": "GHOST GUN"})
	avatars.register("ghost_mod", "suit", {"base": "epuip_002", "TextName": "GHOST SUIT"})
	profile.weapons["ghost_mod:gun"] = 3
	profile.avatars["ghost_mod:suit"] = 1
	profile.equip[0] = "ghost_mod:gun"
	profile.avatar = "ghost_mod:suit"
	profile._backed_up = false
	profile.save_data()
	weapons.revert_owner("ghost_mod")
	avatars.revert_owner("ghost_mod")
	profile.load_data()
	check(not profile.weapons.has("ghost_mod:gun") and profile.equip[0] == "weapon_001" and profile.avatar == "epuip_002", "missing mod: its items leave the live lists, slots fall back to the starters")
	check(profile.parked.get("weapons", {}).get("ghost_mod:gun") == 3 and profile.parked.get("equip", {}).get("0") == "ghost_mod:gun" and profile.parked.get("avatar") == "ghost_mod:suit", "...and are parked, not deleted %s" % str(profile.parked))
	check(mods.missing_mods().get("ghost_mod", {}).get("items", 0) == 4, "the save names the missing mod %s" % str(mods.missing_mods()))
	profile.save_data()
	var cf := ConfigFile.new()
	cf.load("user://player.cfg")
	check(cf.get_value("meta", "save_version", 0) == 2 and (cf.get_value("p", "parked", {}) as Dictionary).has("weapons"), "player.cfg: save_version 2, parked items on disk")
	check(FileAccess.file_exists("user://player.cfg.bak1"), "player.cfg backed up before the first write of the run")
	weapons.register("ghost_mod", "gun", {"base": "weapon_005", "TextName": "GHOST GUN"})
	avatars.register("ghost_mod", "suit", {"base": "epuip_002", "TextName": "GHOST SUIT"})
	profile.load_data()
	check(profile.weapons.get("ghost_mod:gun") == 3 and profile.equip[0] == "ghost_mod:gun" and profile.avatar == "ghost_mod:suit" and profile.parked.is_empty(), "the mod is back: its items and slots return %s" % str(profile.parked))
	weapons.revert_owner("ghost_mod")
	avatars.revert_owner("ghost_mod")
	profile.load_data()   # park again so nothing points at the removed test content
	# ---- LAN
	check(mgr.fingerprint() == "none", "LAN: a mode-only mod (Zombies) does not split rooms")
	check(net.mods_diff([]) == "?" and net.mods_diff(["x@1.0.0"]).contains("X@1.0.0 (YOURS ONLY)"), "LAN: the refusal names the mods that differ")
	check(net.PROTOCOL == 7, "LAN protocol 7")
	# ---- M7 dependencies and compatibility with the game's real version
	await _deps(mgr)
	profile.parked = {}
	state.restore()
	_restore(ZDATA, zkeep)
	edition.force(-1)
	print("MODDING MODES SAVES TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

func _deps(game_mgr: ModManager) -> void:
	var dir := DIR + "/mods"
	_rm(DIR)
	var base := {"version": "1.0.0", "type": "data", "game_version": ">=0.19", "api_version": "^1"}
	_mod(dir, "lib_core", base.merged({"version": "2.3.0"}, true))
	_mod(dir, "uses_lib", base.merged({"dependencies": {"lib_core": "^2.1"}}, true))
	_mod(dir, "old_lib_user", base.merged({"dependencies": {"lib_core": "^1"}}, true))
	_mod(dir, "needs_ghost", base.merged({"dependencies": {"ghost": "*"}}, true))
	_mod(dir, "opt_user", base.merged({"optional_dependencies": {"lib_core": "^2", "nowhere": "*"}}, true))
	_mod(dir, "future_game", base.merged({"game_version": ">=9.0"}, true))
	_mod(dir, "future_api", base.merged({"api_version": "^2"}, true))
	_mod(dir, "cyc_a", base.merged({"dependencies": {"cyc_b": "*"}}, true))
	_mod(dir, "cyc_b", base.merged({"dependencies": {"cyc_a": "*"}}, true))
	_mod(dir, "rival", base.merged({"conflicts": {"lib_core": ">=2"}}, true))
	_mod(dir, "late", base.merged({"load_before": ["lib_core"], "priority": -5}, true))
	var m := ModManager.new()
	m.setup({"game_id": "comi", "game_version": game_mgr.game_version, "api_version": game_mgr.api_version, "builtin_dir": DIR + "/none",
		"user_dir": dir, "data_dir": DIR + "/data", "use_sentinel": false})
	root.add_child(m)
	m.boot(PackedStringArray())
	await process_frame
	var s := func(id): return m.registry.get_entry(id).state_name()
	var why := func(id): return "\n".join(m.registry.get_entry(id).errors)
	check(s.call("uses_lib") == "ready" and m.load_order.find("lib_core") < m.load_order.find("uses_lib"), "dependency in range loads first %s" % str(m.load_order))
	check(s.call("old_lib_user") == "blocked" and why.call("old_lib_user").contains("found 2.3.0"), "dependency out of range: %s" % why.call("old_lib_user"))
	check(s.call("needs_ghost") == "blocked" and why.call("needs_ghost").contains("not installed"), "missing dependency: %s" % why.call("needs_ghost"))
	check(s.call("opt_user") == "ready" and m.load_order.find("lib_core") < m.load_order.find("opt_user"), "optional dependency: loads after it, missing one ignored")
	check(s.call("future_game") == "invalid" and why.call("future_game").contains("game"), "needs a newer game: %s" % why.call("future_game"))
	check(s.call("future_api") == "invalid" and why.call("future_api").contains("API"), "needs another API: %s" % why.call("future_api"))
	check(s.call("cyc_a") == "blocked" and why.call("cyc_a").contains("circular"), "circular dependency: %s" % why.call("cyc_a"))
	check((s.call("rival") == "blocked") != (s.call("lib_core") == "blocked") and why.call("rival").contains("conflicts"), "conflict: one of the two is blocked: %s" % why.call("rival"))
	check(m.load_order.find("late") < m.load_order.find("lib_core") and m.load_order.find("late") >= 0, "load_before beats priority %s" % str(m.load_order))
	m.config.order = ["opt_user"]
	m.config.save_file()
	m.shutdown_all()
	m.boot(PackedStringArray())
	check(m.load_order.find("opt_user") > m.load_order.find("lib_core"), "the player's order never breaks a dependency %s" % str(m.load_order))
	m.queue_free()
	await process_frame
	_rm(DIR)

func _mod(dir: String, id: String, d: Dictionary) -> void:
	var full := d.duplicate(true)
	full.id = id
	full.name = id
	DirAccess.make_dir_recursive_absolute(dir.path_join(id))
	var f := FileAccess.open(dir.path_join(id).path_join("mod.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(full))
	f.close()

func _snapshot(p: String) -> Dictionary:
	var out := {}
	var d := DirAccess.open(p)
	if d == null: return out
	d.include_hidden = true
	for f in d.get_files(): out[f] = FileAccess.get_file_as_bytes(p.path_join(f))
	return out

func _restore(p: String, files: Dictionary) -> void:
	_rm(p)
	if files.is_empty(): return
	DirAccess.make_dir_recursive_absolute(p)
	for f in files:
		var fa := FileAccess.open(p.path_join(f), FileAccess.WRITE)
		fa.store_buffer(files[f])
		fa.close()

func _rm(p: String) -> void:
	var d := DirAccess.open(p)
	if d == null: return
	d.include_hidden = true
	for f in d.get_files(): d.remove(f)
	for s in d.get_directories(): _rm(p.path_join(s))
	DirAccess.remove_absolute(p)
