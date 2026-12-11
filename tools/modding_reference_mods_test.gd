extends SceneTree
## Modding platform: the SDK's reference mods (sdk/examples), built only with the public API, played
## together in the real game:
##   wave_kit       a library: the service wave_kit.waves, its own registry, hook point and events
##   shadow_army    fallen enemies rise as the player's shadows (faction, brain, component, ability,
##                  status effect, its own service)
##   nemesis        the bot that kills the player comes back in the next match (profile data, its
##                  own registry and hook, actor.death, optional service of shadow_army)
##   tower_defense  a mode with no bots and no clock: waves from wave_kit, a core, towers, gold
##   iron_frontier  a total conversion: its own main menu and armory, Siege mode, systems off
## They are copied as folders, trusted, booted together; then the menus, a deathmatch (twice, for
## the nemesis), Tower Defense and a Siege started from the conversion's own menu. Shutting them
## down gives the original game back.
## (Tool scripts must not name the Actor type: it compiles before the autoloads exist.)
##   godot --headless --path . --script tools/modding_reference_mods_test.gd

const TestState = preload("res://tools/test_state.gd")
const DIR := "user://modding_reference_test"
const EX := "res://sdk/examples/"
const IDS := ["wave_kit", "shadow_army", "nemesis", "tower_defense", "iron_frontier"]
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	var state := TestState.new(self)
	state.reset_fixture()
	var mods = root.get_node("Mods")
	var game = root.get_node("Game")
	var profile = root.get_node("Profile")
	var mgr: ModManager = mods.manager
	var api = mods.api
	var user0 := mgr.user_dir
	var data0 := mgr.data_dir
	_rm(DIR)
	for id in IDS: _copy(EX + id, DIR + "/mods/" + id)
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	for id in IDS: mgr.set_trusted(id, true)
	var t0 := Time.get_ticks_usec()
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	var boot_ms := (Time.get_ticks_usec() - t0) / 1000.0
	for id in IDS:
		var e := mgr.registry.get_entry(id)
		check(e != null and e.state_name() == "ready", "%s ready (%s)" % [id, "; ".join(PackedStringArray(e.errors)) if e else "missing"])
	check(mgr.load_order.find("wave_kit") < mgr.load_order.find("tower_defense") and mgr.load_order.find("shadow_army") < mgr.load_order.find("nemesis"),
		"providers load before the mods that use their services %s" % str(mgr.load_order))
	check(boot_ms < 1500.0, "boot with the five reference mods: %.1f ms" % boot_ms)
	check(mods.services.answering("comi.bot_brain") == "iron_frontier" and not mods.services.enabled("comi.tasks"), "the conversion switched systems and replaced the bot brain")
	var nem = mgr.registry.get_entry("nemesis").instance
	check(nem.shadow_legion() != null, "nemesis found shadow_army's service (optional integration)")
	# ---- the conversion's menus
	game.goto("lobby")
	await scene_changed
	await process_frame
	var menu = current_scene
	check(api.game.current_screen() == "lobby" and menu.get_node_or_null("Menu/Title") != null and menu.get_node("Menu/Title").text == "IRON FRONTIER", "the main menu is the conversion's")
	api.economy.add("iron_frontier:scrap", 100)
	menu.get_node("Menu/Armory").pressed.emit()
	await scene_changed
	await process_frame
	check(api.game.current_screen() == "iron_frontier:armory", "its armory screen")
	_press(current_scene, "Buy_plating")
	var armory = mods.services.get_impl("iron_frontier.armory")
	check(armory.level("plating") == 1 and api.economy.balance("iron_frontier:scrap") == 70, "an upgrade bought with scrap (in the profile data)")
	# ---- a deathmatch with Shadow Army, Nemesis and the conversion's bots
	game.settings.map = "Map010_Net"
	game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 3
	game.settings.kill_limit = 100
	mgr.context_of("nemesis").set_setting("delay", 0.0)
	var m = await _match()
	var p = m.player
	var bots: Array = api.entity.actors().filter(func(a): return not a.is_player)
	check(bots.all(func(b): return b.get_node("Controller").get_script().resource_path.ends_with("brains/raider.gd")), "every bot is the conversion's raider")
	check(is_equal_approx(float(mods.hooks.modify("actor.max_hp", 100.0, {"actor": p, "is_player": true})), 110.0)
		and is_equal_approx(float(mods.hooks.modify("actor.max_hp", 100.0, {"actor": bots[0], "is_player": false})), 100.0), "the armory's plating: +10% health, for the player only")
	check(api.abilities.has(p, "shadow_army:command"), "the player has COMMAND")
	var enemies: Array = bots.filter(func(b): return api.factions.hostile(b, p))
	enemies[0].invuln = 0.0
	api.combat.kill(enemies[0], p)
	await create_timer(1.6).timeout
	var legion = mods.services.get_impl("shadow_army.legion")
	check(legion.count() == 1, "a fallen enemy rose as a shadow")
	var shade = legion.shadows()[0]
	check(api.factions.of(shade) == "shadow_army:shadows" and not api.factions.hostile(shade, p) and api.factions.hostile(shade, enemies[1]), "the shadow plays for the player's side")
	check(api.entity.component(shade, "shadow_army:tag") != null and api.ai.brain_of(shade).follow_node == p and api.status.has(shade, "shadow_army:shade"), "its component, brain orders and effect")
	check(api.abilities.use(p, "shadow_army:command") and api.ai.brain_of(shade).forced_target != null, "COMMAND sends it at an enemy")
	check(api.progression.counter("shadow_army:raised") == 1, "counted for the Legion achievement")
	# the nemesis rises: an enemy takes the player down
	p.invuln = 0.0
	api.combat.kill(p, enemies[1])
	var rec: Dictionary = nem.record()
	check(rec.get("rank") == 1 and str(rec.get("name", "")).begins_with(enemies[1].display_name) and (rec.get("traits", []) as Array).size() == 1, "the killer became the nemesis %s" % str(rec))
	check(profile.mod_data.get("nemesis", {}).has("nemesis"), "kept in the player's profile")
	await create_timer(0.3).timeout
	check(legion.count() == 0, "the shadow fades when its master falls")
	api.world.end_match(false)
	await _to_end_screen()
	# ---- the nemesis comes back
	m = await _match()
	p = m.player
	for i in 6: await physics_frame
	var boss = nem.boss
	check(boss != null and is_instance_valid(boss) and boss.display_name == rec.name and api.factions.hostile(boss, p), "the nemesis came back for the player: %s" % (boss.display_name if boss else "none"))
	check(api.status.has(boss, "nemesis:marked") and api.ai.brain_of(boss).forced_target == p, "marked, and hunting the player")
	boss.invuln = 0.0
	for i in 3:
		if boss.alive: api.combat.kill(boss, p)
	check(not boss.alive and nem.record().is_empty() and api.economy.balance("nemesis:trophies") == 5, "taken down: the record is cleared, 5 trophies")
	check(api.progression.unlocked("nemesis:slayer"), "achievement Nemesis Slayer")
	api.world.end_match(true)
	await _to_end_screen()
	# ---- Tower Defense
	game.settings.mode = "Tower Defense"
	m = await _match()
	p = m.player
	var td = m.mod_mode
	check(td != null and td.get_script().resource_path.ends_with("tower_defense/mode.gd"), "the Tower Defense mode runs")
	check(api.entity.actors().size() == 1 and m.timeless, "no deathmatch bots, no clock (mode entry)")
	check(api.economy.balance("tower_defense:gold") == 150 and is_instance_valid(td.core) and td.core.hp == 100, "start gold and the core")
	p.global_position = td.core.global_position + Vector3(0, 0.3, 4)
	check(api.abilities.use(p, "tower_defense:build") and td.towers.size() == 1 and api.economy.balance("tower_defense:gold") == 100, "BUILD: a tower for 50 gold")
	td.run.spec["interval"] = 0.5
	td.run.spec["spawn_gap"] = 0.15
	var t_end := Time.get_ticks_msec() + 15000
	while td.run.alive_count() < 3 and Time.get_ticks_msec() < t_end: await physics_frame
	var creeps: Array = td.run.alive.duplicate()
	check(creeps.size() == 3 and creeps.all(func(c): return api.factions.of(c) == "tower_defense:creeps" and api.factions.hostile(c, p)), "wave 1 from Wave Kit: 3 creeps of a third faction")
	check(api.ai.brain_of(creeps[0]).get_script().resource_path.ends_with("creep_brain.gd"), "creeps have the mode's brain")
	var tower = td.towers[0]
	var c0 = creeps[0]
	c0.invuln = 0.0
	api.movement.teleport(c0, tower.global_position + Vector3(5, 0.2, 0))
	var hp_c: float = c0.hp + c0.shield
	await create_timer(1.3).timeout
	check(not c0.alive or c0.hp + c0.shield < hp_c, "the tower shoots a creep in range (%.0f -> %.0f)" % [hp_c, c0.hp + c0.shield])
	var c1 = creeps[1]
	api.movement.teleport(c1, td.core.global_position + Vector3(1, 0.2, 0))
	await create_timer(0.6).timeout
	check(td.core.hp == 90 and not is_instance_valid(c1) or (is_instance_valid(c1) and not c1.is_inside_tree()), "a creep at the core hurts it and is gone (core %d)" % td.core.hp)
	var gold0: int = api.economy.balance("tower_defense:gold")
	t_end = Time.get_ticks_msec() + 60000
	while not m.over and Time.get_ticks_msec() < t_end:
		for c in td.run.alive.duplicate():
			if is_instance_valid(c) and c.alive:
				c.invuln = 0.0
				api.combat.kill(c, p)
		await physics_frame
	check(m.over and game.last_result.get("won") == true and int(game.last_result.get("waves", 0)) == 5, "five waves cleared: Tower Defense won %s" % str(game.last_result.get("waves")))
	check(api.economy.balance("tower_defense:gold") > gold0, "creeps the player took down dropped gold")
	await _to_end_screen()
	# ---- a Siege started from the conversion's own menu (through the loading screen)
	game.goto("lobby")
	await scene_changed
	await process_frame
	var scrap0: int = api.economy.balance("iron_frontier:scrap")
	current_scene.get_node("Menu/Siege").pressed.emit()
	t_end = Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < t_end and not (current_scene != null and current_scene.get("mod_mode") != null and current_scene.get("player") != null):
		await process_frame
	m = current_scene
	for i in 10: await physics_frame
	check(m.get("mod_mode") != null and str(game.settings.mode) == "Iron Frontier Siege", "SIEGE from its menu starts its mode")
	p = m.player
	check(api.factions.of(p) == "iron_frontier:wardens" and api.entity.actors().filter(func(a): return a.team != p.team).all(func(a): return api.factions.of(a) == "iron_frontier:raiders"), "wardens and raiders")
	check(m.mod_mode.run != null and not m.timeless and m.time_left > 100.0, "raider waves from Wave Kit; a three-minute clock")
	m.time_left = 0.4
	t_end = Time.get_ticks_msec() + 5000
	while not m.over and Time.get_ticks_msec() < t_end: await process_frame
	check(m.over and game.last_result.get("won") == true and game.last_result.get("siege_won") == true, "holding to the end wins the siege")
	check(api.economy.balance("iron_frontier:scrap") > scrap0 and api.progression.unlocked("iron_frontier:first_siege") and api.progression.exp("iron_frontier:rank") > 0,
		"scrap, rank and the First Siege achievement")
	await _to_end_screen()
	check(api.game.current_screen() == "end", "the end screen after the siege")
	# ---- shutdown: the original game
	var refs := {}
	for id in IDS: refs[id] = weakref(mgr.registry.get_entry(id).instance)
	nem = null
	armory = null
	legion = null
	td = null
	mgr.shutdown_all()
	await process_frame
	var kept: Array = IDS.filter(func(id): return refs[id].get_ref() != null)
	check(kept.is_empty(), "the five mods' scripts are freed once they stop (kept: %s)" % str(kept))
	check(Screens.table.lobby.has("scene") and not Screens.table.lobby.has("script"), "the game's main menu is back")
	check(mods.services.enabled("comi.tasks") and mods.services.answering("comi.bot_brain") == "comi", "systems and services back")
	check(GameModes.table.keys().all(func(k): return not ":" in k) and Factions.table.size() == 2 and Economy.table.size() == 3, "modes, factions and currencies back")
	await _reboot(mgr, user0, data0)
	state.restore()
	_rm(DIR)
	print("MODDING REFERENCE MODS TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

## A match with the current settings (built directly, as the other match tests do).
func _match() -> Node:
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 5: await physics_frame
	return current_scene

## A match that ended goes to the end screen by itself (3 s later): wait for it.
func _to_end_screen() -> void:
	var t_end := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < t_end and current_scene != null and current_scene.scene_file_path == "res://game/match.tscn":
		await process_frame
	await process_frame

func _press(n: Node, node_name: String) -> void:
	var b := n.find_child(node_name, true, false)
	if b is Button: (b as Button).pressed.emit()

func _reboot(mgr: ModManager, user_dir: String, data_dir: String) -> void:
	mgr.shutdown_all()
	mgr.user_dir = user_dir
	mgr.data_dir = data_dir
	mgr.boot(PackedStringArray())
	await process_frame
	await process_frame

func _copy(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	for f in DirAccess.get_files_at(from):
		if f.ends_with(".uid") or f.ends_with(".import"): continue
		DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for d in DirAccess.get_directories_at(from): _copy(from.path_join(d), to.path_join(d))

func _rm(p: String) -> void:
	var d := DirAccess.open(p)
	if d == null: return
	d.include_hidden = true
	for f in d.get_files(): d.remove(f)
	for s in d.get_directories(): _rm(p.path_join(s))
	DirAccess.remove_absolute(p)
