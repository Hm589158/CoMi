extends SceneTree
## Modding M12, exported build end to end: runs INSIDE the exported game pack (no tools/, no mods/,
## no SDK) and, given the Zombies package of the community registry (a code mod), installs it the way
## a player's IMPORT does, trusts it, plays a Zombies match and removes it. Started by
## tools/exported_build_test.sh:
##   godot --headless --main-pack build/e2e/classic.pck --script <abs>/tools/exported_pack_check.gd \
##     -- --mods-dir=<tmp>/mods --mod-data-dir=<tmp>/data [--zombies-pck=<abs>/comi_zombies.pck]
##        [--reference-mods=<abs dir of .zip>]
## Without --zombies-pck the Zombies part is skipped (and says so). --reference-mods: the five
## platform reference mods (sdk/examples, exported by the SDK's CLI) installed by IMPORT, trusted,
## the conversion's menu, a Tower Defense match on Wave Kit's waves, then uninstalled.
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
	var game = root.get_node("Game")
	var mgr: ModManager = mods.manager
	var zpck := ""
	var refs := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--zombies-pck="): zpck = a.get_slice("=", 1)
		if a.begins_with("--reference-mods="): refs = a.get_slice("=", 1)
	# ---- the exported Classic build
	check(not OS.has_feature("extended") and mods.api.game.edition() == "CLASSIC", "running the Classic build (%s)" % mods.api.game.edition())
	check(not DirAccess.dir_exists_absolute("res://tools"), "running from the pack: no tools/ inside")
	check(not DirAccess.dir_exists_absolute("res://mods") and not DirAccess.dir_exists_absolute("res://sdk"), "the game pack carries no built-in mods and no SDK")
	check(mgr.registry.ids().is_empty() and not GameModes.available("Zombies") and GameModes.rules_modes().is_empty(), "no mods, no Zombies mode")
	check(mgr.user_dir.ends_with("/mods") and not mgr.user_dir.begins_with("user://mods"), "player mods in the test folder %s" % mgr.user_dir)
	if zpck == "":
		print("SKIP the Zombies package (no --zombies-pck): install, trust, a match, uninstall")
	else:
		await _zombies(mgr, game, zpck)
	if refs == "":
		print("SKIP the platform reference mods (no --reference-mods)")
	else:
		await _reference(mgr, game, refs)
	mgr.shutdown_all()
	for p in SAVES:
		if keep[p] == null: DirAccess.remove_absolute(p)
		else:
			var f := FileAccess.open(p, FileAccess.WRITE)
			f.store_buffer(keep[p])
			f.close()
	print("EXPORTED BUILD TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

## The Zombies package of the registry, as a player installs it.
func _zombies(mgr: ModManager, game, zpck: String) -> void:
	# ---- IMPORT the Zombies pack, TRUST, applied in the session (no restart)
	var r: Dictionary = mgr.import_mod(zpck)
	check(r.ok and r.id == "comi_zombies", "IMPORT %s: %s" % [zpck.get_file(), r.get("message", "")])
	await _reboot(mgr)
	var e: ModEntry = mgr.registry.get_entry("comi_zombies")
	check(e != null and not e.builtin and e.state_name() == "needs trust", "applied: it waits for trust (%s)" % (e.state_name() if e else "missing"))
	mgr.set_trusted("comi_zombies", true)
	await _reboot(mgr)
	e = mgr.registry.get_entry("comi_zombies")
	check(e != null and e.state_name() == "ready", "trusted: Zombies loads from the pack (%s)" % ("; ".join(e.errors) if e else "missing"))
	check(FileAccess.file_exists("res://mods/comi_zombies/zombie_mode.gd") and GameModes.available("Zombies"), "the pack is mounted at res://mods/comi_zombies/ and the game offers Zombies")
	check(GameModes.maps("Zombies").size() == 2, "its map layouts come from the pack %s" % str(GameModes.maps("Zombies").map(func(m): return m.id)))
	check(mgr.fingerprint() == "none", "a mode mod does not split LAN rooms")
	# ---- a Zombies match in the Classic build
	game.settings.mode = "Zombies"
	game.settings.map = GameModes.maps("Zombies")[0].id
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	var t0 := Time.get_ticks_msec()
	var m = current_scene
	while Time.get_ticks_msec() - t0 < 12000 and get_nodes_in_group("actors").size() < 2:
		await physics_frame
	check(m != null and m.is_zombies and m.player != null and m.player.alive, "a Zombies match starts from the registry's package")
	var foes: Array = get_nodes_in_group("actors").filter(func(a): return not a.is_player)
	check(foes.size() >= 1, "zombies come (%d after %.1f s)" % [foes.size(), (Time.get_ticks_msec() - t0) / 1000.0])
	m.queue_free()
	await process_frame
	# ---- uninstall, applied in the session
	check(mgr.uninstall("comi_zombies"), "uninstall")
	await _reboot(mgr)
	check(mgr.registry.get_entry("comi_zombies") == null and not GameModes.available("Zombies"), "uninstalled and applied: no Zombies mode")

## The platform's reference mods (sdk/examples), as a player installs them.
func _reference(mgr: ModManager, game, dir: String) -> void:
	var ids := ["wave_kit", "shadow_army", "nemesis", "tower_defense", "iron_frontier"]
	var api = root.get_node("Mods").api
	for id in ids:
		var r: Dictionary = mgr.import_mod(dir.path_join(id + ".zip"))
		check(r.ok and r.id == id, "IMPORT %s.zip: %s" % [id, r.get("message", "")])
	await _reboot(mgr)
	check(ids.all(func(id): return mgr.registry.get_entry(id) != null and mgr.registry.get_entry(id).state_name() == "needs trust"), "applied: the five wait for trust")
	for id in ids: mgr.set_trusted(id, true)
	await _reboot(mgr)
	for id in ids:
		var e: ModEntry = mgr.registry.get_entry(id)
		check(e != null and e.state_name() == "ready", "%s loads in the exported build (%s: %s)" % [id, e.state_name() if e else "missing", ("; ".join(e.errors) if e else "")])
	check(root.get_node("Mods").services.answering("comi.bot_brain") == "iron_frontier" and api.systems.provider("wave_kit.waves") == "wave_kit", "services: the conversion's brain, Wave Kit's waves")
	game.goto("lobby")
	await scene_changed
	await process_frame
	check(current_scene.get_node_or_null("Menu/Title") != null, "the main menu is Iron Frontier's")
	game.settings.mode = "Tower Defense"
	game.settings.map = "Map010_Net"
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	var m = current_scene
	for i in 5: await physics_frame
	var td = m.mod_mode
	check(td != null and is_instance_valid(td.core) and api.entity.actors().size() == 1, "a Tower Defense match: the core, no deathmatch bots")
	if td != null:
		td.run.spec["first_delay"] = 0.2
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 15000 and td.run.alive_count() < 3: await physics_frame
		check(td.run.alive_count() == 3 and api.factions.of(td.run.alive[0]) == "tower_defense:creeps", "wave 1 of Wave Kit: 3 creeps")
	game.goto("lobby")
	await scene_changed
	for id in ids: mgr.uninstall(id)
	await _reboot(mgr)
	check(mgr.registry.ids().is_empty() and not GameModes.available("Tower Defense") and Screens.table.lobby.has("scene"), "uninstalled: the original game back")

## Applies the changes in this session, the way the menus do (Mods.apply_changes: no restart).
func _reboot(_mgr: ModManager) -> void:
	await root.get_node("Mods").apply_changes()
	await process_frame
