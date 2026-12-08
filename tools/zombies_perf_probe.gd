extends SceneTree
## Z3c Zombies CPU probe (a measurement, not a test): a squad on Map011 at the busiest moment of a
## late round (the zombie pool full, every zombie chasing), the fighters kept up. Prints process /
## physics ms (mean, p95), the zombies up and, under Vulkan, draw calls and primitives. `off=` turns
## one part off for the measurement (what it costs): rig (zombie animation), zai (zombie physics:
## path, move, attack), bots (squad bot brains), sep (zombie separation), hud (the Zombies HUD).
## `weapons`: instead, how long taking each weapon the run can give takes, the first time (cold) and
## again (warm), and the Mystery Box's display models.
##   godot --headless --path . --script tools/zombies_perf_probe.gd -- [squad=4] [secs=20] [low] [off=rig] [weapons]
var secs := 20.0
var squad_n := 4
var off := ""
var low := false
var weapons := false

func _init() -> void:
	await process_frame
	for a in OS.get_cmdline_user_args():
		if a.begins_with("secs="): secs = float(a.get_slice("=", 1))
		elif a.begins_with("squad="): squad_n = int(a.get_slice("=", 1))
		elif a.begins_with("off="): off = a.get_slice("=", 1)
		elif a == "low": low = true
		elif a == "weapons": weapons = true
	seed(77)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	var game = root.get_node("Game")
	var prof = root.get_node("Profile")
	load("res://game/core/edition.gd").force(1)
	if low: root.get_node("Perf").mode = "low"
	prof.level = 12
	game.settings.zombie_squad = squad_n
	game.settings.map = "Map011_Net"; game.settings.mode = "Zombies"
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	var m = current_scene
	var zm = m.zombies
	var p = m.player
	p.get_node("Controller").process_mode = Node.PROCESS_MODE_DISABLED
	var auto = load("res://mods/comi_zombies/zombie_bot.gd").new()
	auto.name = "Autopilot"
	p.add_child(auto)
	var keep_up := func():
		for a in zm.squad.members:
			if is_instance_valid(a) and a.alive: a.invuln = 999.0; a.hp = a.max_hp
	while zm.state == zm.INTRO:
		keep_up.call(); await process_frame
	if weapons:
		_weapons(zm, p)
		load("res://game/core/edition.gd").force(-1)
		current_scene = null; m.queue_free()
		for i in 10: await process_frame
		user_state.restore(); quit(0)
		return
	zm.round_no = 13   # round 14: plenty to rise, most of them running
	zm.to_spawn = 0
	for z in zm.zombies: if z.alive: z.take_damage(1e9, null, false, "weapon_001")
	zm._next_round()
	var t0 := Time.get_ticks_msec()
	while zm.alive_count() < zm.max_alive and Time.get_ticks_msec() - t0 < 60000:
		zm._spawn_t = 0.0
		keep_up.call(); await process_frame
	print("POOL %d up of %d (squad %d%s)" % [zm.alive_count(), zm.max_alive, squad_n, ", Low" if low else ""])
	for i in 60: keep_up.call(); await process_frame
	_turn_off(m, zm)
	var pr := []; var ph := []; var dc := 0; var prim := 0; var up := []
	t0 = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < secs * 1000.0:
		keep_up.call()
		zm.to_spawn = maxi(zm.to_spawn, 10)   # the pool stays full
		await process_frame
		pr.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		ph.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
		up.append(zm.alive_count())
		if DisplayServer.get_name() != "headless":
			dc = maxi(dc, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			prim = maxi(prim, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	pr.sort(); ph.sort()
	var mean := func(a: Array) -> float: return a.reduce(func(x, y): return x + y, 0.0) / maxf(1.0, a.size())
	print("PERF off=%s | PROCESS ms mean %.2f p95 %.2f | PHYSICS ms mean %.2f p95 %.2f | zombies up %.1f | draw calls %d primitives %d" % [
		off if off != "" else "-", mean.call(pr), pr[int(pr.size() * 0.95)], mean.call(ph), ph[int(ph.size() * 0.95)],
		mean.call(up), dc, prim])
	load("res://game/core/edition.gd").force(-1)
	current_scene = null; m.queue_free()
	for i in 10: await process_frame
	user_state.restore(); quit(0)

func _turn_off(m, zm) -> void:
	match off:
		"rig":
			for z in zm.zombies:
				z.rig.set_process(false)
				z.rig.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		"zai":
			for z in zm.zombies: z.set_physics_process(false)
		"bots":
			for a in zm.squad.members:
				for c in a.get_children():
					if c.get_script() and String(c.get_script().resource_path).ends_with("zombie_bot.gd"): c.process_mode = Node.PROCESS_MODE_DISABLED
		"sep":
			zm.set_physics_process(false)
		"hud":
			for n in m.find_children("*", "", true, false):
				if n.get_script() and String(n.get_script().resource_path).ends_with("zombie_hud.gd"): n.process_mode = Node.PROCESS_MODE_DISABLED

func _weapons(zm, p) -> void:
	var ids: Array = []
	for st in zm.stations.stations:   # the wall guns first (their display models load with the map)
		if st.kind == "wall" and not ids.has(st.id): ids.append(st.id)
	for id in zm.ARS.BOX_POOL:
		if not ids.has(id): ids.append(id)
	var total_cold := 0.0
	var worst := 0.0
	for id in ids:
		var t0 := Time.get_ticks_usec()
		zm.ARS.give(p, id)
		var cold := (Time.get_ticks_usec() - t0) / 1000.0
		t0 = Time.get_ticks_usec()
		zm.ARS.give(p, id)
		var warm := (Time.get_ticks_usec() - t0) / 1000.0
		t0 = Time.get_ticks_usec()
		var dm = zm.ARS.display_model(id)
		var disp := (Time.get_ticks_usec() - t0) / 1000.0
		if dm: dm.free()
		total_cold += cold
		worst = maxf(worst, cold)
		print("WEAPON %s cold %.0f ms, warm %.0f ms, display %.0f ms" % [id, cold, warm, disp])
	print("WEAPONS %d: cold total %.0f ms, worst %.0f ms | loaded ahead in %.0f ms (ZombieMode.warm_ms), static memory %.0f MB" % [
		ids.size(), total_cold, worst, float(zm.get("warm_ms") if zm.get("warm_ms") != null else -1.0), Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0])
