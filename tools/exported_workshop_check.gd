extends SceneTree
## Workshop, exported build end to end: runs INSIDE the exported Classic pack and installs mods from
## the demo registry (workshop/registry/, the SDK's examples published with `mod_cli.gd -- publish`)
## served on 127.0.0.1, as a player does from the Workshop screen. Started by
## tools/exported_build_test.sh:
##   godot --headless --main-pack build/e2e/classic.pck --script <abs>/tools/exported_workshop_check.gd \
##     -- --mods-dir=<tmp>/mods --mod-data-dir=<tmp>/data --workshop-dir=<tmp>/ws --registry=<abs registry dir>
## Self-contained (tools/ is not in the pack). The player's save files are put back at the end.

const SAVES := ["user://player.cfg", "user://player.cfg.bak1", "user://player.cfg.bak2", "user://player.cfg.bak3", "user://profile.cfg"]
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	var keep := {}
	for p in SAVES: keep[p] = FileAccess.get_file_as_bytes(p) if FileAccess.file_exists(p) else null
	var mods = root.get_node("Mods")
	var mgr: ModManager = mods.manager
	var reg := ""
	var wdir := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--registry="): reg = a.get_slice("=", 1)
		if a.begins_with("--workshop-dir="): wdir = a.get_slice("=", 1)
	check(not DirAccess.dir_exists_absolute("res://tools") and not DirAccess.dir_exists_absolute("res://workshop"), "running from the pack: no tools/, no registry template inside")
	# ---- the game's own Workshop: the community registry, and no network until it is opened
	var own: WorkshopService = mods.workshop
	check(own != null and own.providers.size() >= 1 and own.providers[0].id == "community" and (own.providers[0] as WorkshopRegistryProvider).index_url == "https://raw.githubusercontent.com/Hm589158/CoMI-Mod-Registry/main/index.json",
		"the Workshop reads the community registry on GitHub")
	check(not own.refreshing and own.meta.is_empty() and own.net.get_child_count() == 0, "nothing was downloaded at start")
	check(ResourceLoader.exists("res://game/ui/screens/workshop.tscn"), "the Workshop screen is in the build")
	# ---- the demo registry, served locally (its links pointed at the server, as `serve` does)
	var srv := WorkshopDevServer.new()
	srv.root = reg
	root.add_child(srv)
	check(srv.start() > 0, "a local server for the demo registry")
	var ix = JSON.parse_string(FileAccess.get_file_as_string(reg.path_join("index.json")))
	for m in ix.mods:
		for v in m.versions: v.url = srv.url("packages/" + str(v.url).get_file())
		if m.has("icon"): m.icon = srv.url("icons/" + str(m.icon).get_file())
	srv.override["index.json"] = JSON.stringify(ix).to_utf8_buffer()
	var ws := WorkshopService.new()
	ws.setup(mgr, [{"kind": "url", "url": srv.url("index.json"), "id": "dev", "title": "Demo registry", "local": true}], wdir.path_join("dev"))
	root.add_child(ws)
	mods.workshop = ws
	await ws.refresh()
	check(ws.items().size() == 4, "the demo registry is read (%s)" % ws.status_line())
	# ---- the screen, in the exported build
	change_scene_to_file("res://game/ui/screens/workshop.tscn")
	await scene_changed
	for i in 4: await process_frame
	var scr = current_scene
	await _until(func(): return not ws.refreshing)
	scr._refresh()
	var rows: Array = scr._list.get_children().filter(func(c): return str(c.name).begins_with("Row_"))
	check(rows.size() == 4, "the Workshop screen lists them (%d cards)" % rows.size())
	# ---- install 1.0.0, update to 1.1.0, applied in the session: the update is in the game
	await _install(ws, "workshop_hello", "1.0.0")
	await _install(ws, "workshop_hello", "")
	check(ws.have_version("workshop_hello") == "1.1.0" and not ws.backups("workshop_hello").is_empty(), "installed 1.0.0, updated to 1.1.0, the old copy kept")
	await _install(ws, "neon_arsenal_plus", "")
	check(ws.have_version("neon_arsenal") == "1.0.0", "a dependency comes with the mod that needs it")
	var plan := ws.plan_install("streak_hud")
	check(plan.code == ["streak_hud"], "a script mod is named before its install")
	ws.downloader.enqueue(plan, true)
	await _until(func(): return not ws.downloader.busy())
	await _reboot(mgr)
	check(mgr.is_active("workshop_hello") and mgr.registry.get_entry("workshop_hello").version() == "1.1.0", "applied in the session: Workshop Hello 1.1.0 runs")
	var rifle: Dictionary = DB.WEAPONS.get("workshop_hello:hello_rifle", {})
	check(str(rifle.get("Desc", "")).contains("1.1"), "its weapon is in the game, as updated (%s)" % str(rifle.get("Desc", "")))
	check(mgr.is_active("neon_arsenal") and mgr.is_active("neon_arsenal_plus") and DB.WEAPONS.has("neon_arsenal_plus:plasma_carbine_mk2"), "the pack mods with a dependency load from the build")
	var sh: ModEntry = mgr.registry.get_entry("streak_hud")
	check(sh != null and sh.trusted and sh.state_name() == "ready", "the script mod trusted at install runs (%s)" % (sh.state_name() if sh else "missing"))
	# ---- roll back from the kept copy
	ws.pending.clear()
	var back := ws.restore_backup("workshop_hello", ws.backups("workshop_hello")[0].path)
	await _reboot(mgr)
	check(back.ok and mgr.registry.get_entry("workshop_hello").version() == "1.0.0" and str(DB.WEAPONS.get("workshop_hello:hello_rifle", {}).get("Desc", "")).contains("1.0"), "RESTORE: 1.0.0 is back, applied in the session")
	# ---- a blocklist entry switches a mod off at the next start
	ix.blocklist = [{"id": "workshop_hello", "versions": "<1.1", "reason": "test block", "date": "2026-12-08"}]
	srv.override["index.json"] = JSON.stringify(ix).to_utf8_buffer()
	await ws.refresh()
	mgr.blocklist = WorkshopService.blocklist_for_boot(wdir.path_join("dev"))
	await _reboot(mgr)
	var wh: ModEntry = mgr.registry.get_entry("workshop_hello")
	check(wh != null and not mgr.is_active("workshop_hello") and "\n".join(wh.errors).contains("test block"), "a blocked version is switched off at start, with the reason")
	check(not DB.WEAPONS.has("workshop_hello:hello_rifle"), "...and its content is not in the game")
	# ---- clean up
	change_scene_to_file("res://game/ui/screens/mods.tscn")
	await scene_changed
	mods.workshop = own
	ws.queue_free()
	srv.stop()
	mgr.blocklist = []
	mgr.shutdown_all()
	for p in SAVES:
		if keep[p] == null: DirAccess.remove_absolute(p)
		else:
			var f := FileAccess.open(p, FileAccess.WRITE)
			f.store_buffer(keep[p])
			f.close()
	print("EXPORTED WORKSHOP TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

func _install(ws: WorkshopService, id: String, version: String) -> void:
	var plan := ws.plan_install(id, version)
	if not plan.ok:
		check(false, "plan %s %s: %s" % [id, version, "; ".join(plan.problems)])
		return
	var jobs := ws.downloader.enqueue(plan, false)
	await _until(func(): return not ws.downloader.busy())
	for j in jobs: check(j.state == "done", "install %s %s (%s)" % [j.item.id, j.release.version, j.error if j.error != "" else j.message])

func _until(cond: Callable, frames := 1800) -> void:
	for i in frames:
		if cond.call(): return
		await process_frame

## Applies the changes in this session, the way the menus do (Mods.apply_changes: no restart).
func _reboot(_mgr: ModManager) -> void:
	await root.get_node("Mods").apply_changes()
	await process_frame
