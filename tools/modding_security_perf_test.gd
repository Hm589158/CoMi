extends SceneTree
## Modding M10: what the mod runtime does about mods that misbehave, and what modding costs.
##
## Security / robustness (the honest model: code mods are NOT sandboxed; these are guards against
## mistakes and bad packages, not a defence against a hostile mod the player trusted):
##   - a code mod the player has not trusted never runs (its _mod_init leaves no trace);
##   - a modifier that returns the wrong type is ignored and charged to its mod;
##   - a mod that keeps raising errors is switched off for the run (hooks and listeners removed,
##     content kept), and the game's values go back to normal;
##   - a data mod hiding a script, and a package escaping its folder, are refused at import;
##   - --no-user-mods / allow_user_mods=false loads only the built-in mods.
## Performance (numbers printed; budgets generous enough for a slow CI machine):
##   - a hook point nobody uses, an event nobody listens to: one dictionary lookup;
##   - a three-modifier chain; booting 40 data mods with 20 weapons each; undoing them;
##   - a real match: frame time with no player mods vs. with a mod on every hook point.
##   godot --headless --path . --script tools/modding_security_perf_test.gd

const TestState = preload("res://tools/test_state.gd")
const DIR := "user://modding_secperf_test"
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: failures += 1

const FAULTY := """extends RefCounted
func _mod_init(c) -> void:
	c.modify("actor.max_hp", func(v, a): return "lots")
	c.modify("combat.damage_dealt", func(v, a):
		var none = null
		return v * none.factor)
	c.on("actor.damaged", func(p): pass)
	c.register("weapons", "spike", {"base": "weapon_005", "TextName": "SPIKE"})
"""

const SNEAKY := """extends RefCounted
func _mod_init(c) -> void:
	var f := FileAccess.open("%s", FileAccess.WRITE)
	f.store_string("ran")
"""

## Identity handlers on every hook point and listeners on every event (worst-case overhead).
const EVERYWHERE := """extends RefCounted
var n := 0
func _mod_init(c) -> void:
	for h in GameHooks.POINTS:
		c.modify(h, func(v, a): return v)
	for e in GameHooks.EVENTS:
		c.on(e, func(p): n += 1)
"""

func _init() -> void:
	await process_frame
	var state := TestState.new(self)
	state.reset_fixture()
	var mods = root.get_node("Mods")
	var game = root.get_node("Game")
	var mgr: ModManager = mods.manager
	var user0 := mgr.user_dir
	var data0 := mgr.data_dir
	var budget0 := mgr.error_budget
	_rm(DIR)
	# ================================================================ security / robustness
	var ran_flag := DIR + "/sneaky_ran.txt"
	_mod(DIR + "/mods/sneaky", {"id": "sneaky", "type": "script", "entry": "main.gd"}, SNEAKY % ran_flag)
	_mod(DIR + "/mods/faulty", {"id": "faulty", "type": "script", "entry": "main.gd"}, FAULTY)
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(mgr.registry.get_entry("sneaky").state_name() == "needs trust" and not FileAccess.file_exists(ran_flag), "an untrusted code mod never runs")
	mgr.set_trusted("faulty", true)
	mgr.error_budget = 5
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	var fe: ModEntry = mgr.registry.get_entry("faulty")
	check(fe.state_name() == "ready", "the faulty mod loads (%s)" % fe.state_name())
	var hp: float = mods.hooks.modify("actor.max_hp", 120.0, {})
	check(hp == 120.0 and fe.runtime_errors == 1 and "\n".join(fe.logger.recent(5).map(func(l): return l.msg)).contains("returned String"), "a wrong-type result is ignored and charged to the mod")
	var dmg := 0.0
	for i in 6: dmg = mods.hooks.modify("combat.damage_dealt", 10.0, {})
	check(dmg == 10.0, "a modifier that errors leaves the value as it was (%.1f)" % dmg)
	await process_frame
	mgr._drain_errors()
	check(fe.runtime_errors >= 5 and fe.muted, "past the error budget the mod is switched off (%d errors)" % fe.runtime_errors)
	check(not mods.hooks.active("actor.max_hp") and not mods.hooks.active("combat.damage_dealt") and not mods.events.has_listeners("actor.damaged"), "...its hooks and listeners are gone")
	check(DB.WEAPONS.has("faulty:spike") and fe.is_active(), "...its content stays until the restart (items in use do not vanish)")
	check("\n".join(fe.errors).contains("switched off"), "...and the Mod Manager says why")
	mgr.error_budget = budget0
	# import guards end to end
	var z := DIR + "/hidden_script.zip"
	_zip(z, {"mod.json": JSON.stringify({"id": "hidden", "name": "Hidden", "version": "1.0.0", "type": "data", "game_version": "*", "api_version": "*"}),
		"payload.gd": "extends Node\nfunc _ready(): OS.shell_open('x')\n"})
	var r1 := mgr.import_mod(z)
	check(not r1.ok and str(r1.message).to_lower().contains("script"), "a data mod hiding a script is refused: %s" % str(r1.message).get_slice("\n", 0))
	var z2 := DIR + "/escape.zip"
	_zip(z2, {"mod.json": JSON.stringify({"id": "escape", "name": "Escape", "version": "1.0.0", "type": "data", "game_version": "*", "api_version": "*"}),
		"../../escaped.txt": "x"})
	var r2 := mgr.import_mod(z2)
	check(not r2.ok and not FileAccess.file_exists(DIR + "/escaped.txt") and not FileAccess.file_exists("user://escaped.txt"), "a package escaping its folder is refused: %s" % str(r2.get("message")).get_slice("\n", 0))
	var only := ModManager.new()
	only.setup({"game_version": mgr.game_version, "api_version": mgr.api_version, "builtin_dir": "res://mods", "user_dir": DIR + "/mods",
		"data_dir": DIR + "/data2", "allow_user_mods": false, "use_sentinel": false})
	only.boot(PackedStringArray())
	check(only.registry.ids().is_empty(), "--no-user-mods: only the built-in mods are seen (the game ships none) %s" % str(only.registry.ids()))
	only.shutdown_all()
	only.free()
	# ================================================================ performance
	await _reboot(mgr, DIR + "/empty", DIR + "/data")
	var hb: ModHookBus = mods.hooks
	var t := Time.get_ticks_usec()
	var n := 1000000
	for i in n: if hb.active("combat.damage_taken"): pass
	var ns_active := (Time.get_ticks_usec() - t) * 1000.0 / n
	t = Time.get_ticks_usec()
	for i in n: mods.emit("actor.damaged", {})
	var ns_emit := (Time.get_ticks_usec() - t) * 1000.0 / n
	print("perf: unused hook check %.0f ns, unheard event %.0f ns (with the payload dictionary)" % [ns_active, ns_emit])
	check(ns_active < 1000.0 and ns_emit < 3000.0, "unused hook points and events cost under a microsecond or so")
	var bench := ModHookBus.new()
	for k in 3: bench.add("x", ModHookBus.Phase.MODIFY, func(v, a): return v * 1.01, 0, "m%d" % k)
	n = 100000
	t = Time.get_ticks_usec()
	for i in n: bench.modify("x", 1.0, {})
	var us_chain := float(Time.get_ticks_usec() - t) / n
	print("perf: three-modifier chain %.2f us" % us_chain)
	check(us_chain < 20.0, "a three-modifier chain costs a few microseconds")
	# 40 data mods x 20 weapons
	for m in 40:
		var entries := {}
		for w in 20: entries["w%d" % w] = {"base": "weapon_00%d" % (1 + w % 9), "TextName": "BULK %d-%d" % [m, w], "AttrDMG": 10 + w}
		_mod(DIR + "/bulk/bulk_%02d" % m, {"id": "bulk_%02d" % m, "type": "data", "data": ["c.json"]}, "", {"c.json": JSON.stringify([{"registry": "weapons", "entries": entries}])})
	var w0: int = DB.WEAPONS.size()
	t = Time.get_ticks_usec()
	await _reboot(mgr, DIR + "/bulk", DIR + "/data")
	var boot_ms := mgr.boot_usec / 1000.0
	check(DB.WEAPONS.size() == w0 + 800 and mgr.active_ids().size() == 40, "40 data mods, 800 weapons registered (%d active)" % mgr.active_ids().size())
	t = Time.get_ticks_usec()
	mgr.shutdown_all()
	var undo_ms := (Time.get_ticks_usec() - t) / 1000.0
	print("perf: boot of 40 data mods %.1f ms, undo %.1f ms" % [boot_ms, undo_ms])
	check(boot_ms < 4000.0 and undo_ms < 2000.0 and DB.WEAPONS.size() == w0, "boot and undo stay well under the start-up budget")
	# a real match: no player mods vs. a mod on every hook point and event
	await _reboot(mgr, DIR + "/empty", DIR + "/data")
	var base_ms: float = await _match_ms(game)
	_mod(DIR + "/every/everywhere", {"id": "everywhere", "type": "script", "entry": "main.gd"}, EVERYWHERE)
	await _reboot(mgr, DIR + "/every", DIR + "/data")
	mgr.set_trusted("everywhere", true)
	await _reboot(mgr, DIR + "/every", DIR + "/data")
	check(mgr.is_active("everywhere") and GameHooks.POINTS.keys().all(func(h): return mods.hooks.active(h)), "a mod on every hook point is running")
	mods.hooks.profiling = true
	mods.events.profiling = true
	mods.hooks.stats = {}
	mods.events.stats = {}
	var mod_ms: float = await _match_ms(game)
	mods.hooks.profiling = false
	mods.events.profiling = false
	var calls := 0
	var usec := 0
	for st in mods.hooks.stats.values() + mods.events.stats.values():
		calls += st[0]
		usec += st[1]
	var inst = mgr.registry.get_entry("everywhere").instance
	print("perf: a mod on every hook and event: %d calls, %.3f ms per frame in mod code (match work %.2f ms without player mods, %.2f ms with: headless frame times vary from run to run)" % [calls, usec / 1000.0 / 240.0, base_ms, mod_ms])
	check(inst.n > 0 and calls > 240 and usec / 240.0 < 250.0, "hooking everything costs under 0.25 ms of a frame")
	# ---- clean up
	await _reboot(mgr, user0, data0)
	game.refresh_maps()
	state.restore()
	_rm(DIR)
	print("MODDING SECURITY PERF TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	Edition.force(-1)
	quit(1 if failures else 0)

## Average process + physics time per frame of a 4-bot match over 240 frames after it settles.
func _match_ms(game) -> float:
	game.settings.map = "Map010_Net"
	game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 2
	game.settings.kill_limit = 1000
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 30: await physics_frame
	var ms := 0.0
	for i in 240:   # the game's own work per frame (the frame itself is capped by the FPS limit)
		await process_frame
		ms += (Performance.get_monitor(Performance.TIME_PROCESS) + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0
	ms /= 240.0
	change_scene_to_file("res://game/ui/screens/lobby.tscn")
	await scene_changed
	for i in 3: await process_frame
	return ms

func _reboot(mgr: ModManager, user_dir: String, data_dir: String) -> void:
	mgr.shutdown_all()
	mgr.user_dir = user_dir
	mgr.data_dir = data_dir
	mgr.boot(PackedStringArray())
	await process_frame
	await process_frame

func _mod(dir: String, m: Dictionary, script := "", files := {}) -> void:
	var full := {"name": m.id, "version": "1.0.0", "game_version": ">=0.19", "api_version": "^1"}
	full.merge(m, true)
	_write(dir.path_join("mod.json"), JSON.stringify(full))
	if script != "": _write(dir.path_join("main.gd"), script)
	for f in files: _write(dir.path_join(f), files[f])

func _zip(p: String, files: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var zp := ZIPPacker.new()
	zp.open(p)
	for f in files:
		zp.start_file(f)
		zp.write_file(str(files[f]).to_utf8_buffer())
		zp.close_file()
	zp.close()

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
