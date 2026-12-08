extends SceneTree
## C2: 10 minutes each of live 4v4 TDM / KOH with heroes, common skills and props.
## Usage: godot --headless --path . --script tools/soak_test.gd
## Short fixture check only: -- seconds=15 warmup=10 drain=15 (not a full soak).
var failures := 0
var duration := 600.0
var warmup := 60.0
var drain := 30.0
var only := ""
var game
var prof
var db
var actors: Array = []
var hero_uses := 0
var common_uses := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func metrics() -> Dictionary:
	# UnityFX deliberately keeps prefab templates outside the tree. Count this cache
	# separately so the first use of a sound/skill is not mistaken for an orphan leak.
	var cache_nodes := 0
	var fx_script = load("res://game/core/unity_fx.gd")
	for template in fx_script._templates.values():
		if is_instance_valid(template): cache_nodes += 1 + template.find_children("*","",true,false).size()
	return {"nodes":int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"orphans":int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"tree_nodes":1 + root.find_children("*","",true,false).size(), "cache_nodes":cache_nodes,
		"memory":int(Performance.get_monitor(Performance.MEMORY_STATIC)),
		"resources":int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))}

func stopped_hero_timers() -> int:
	var count := 0
	for a in actors:
		for n in a.hero.get_children():
			if n is Timer and n.one_shot and n.is_stopped(): count += 1
	return count

func drive_heroes() -> void:
	for a in actors:
		if not a.alive: continue
		# Exercise valid human skill inputs too, including portals/stations that the
		# bot's combat heuristics might otherwise never place in a short fixture.
		for i in a.skills.count():
			if a.skills.use(i): break
		if a.hero.manual_active():
			a.hero.manual_stop(1)
			if a.hero.manual_active(): a.hero.manual_stop(0)
		for i in a.hero.count():
			if a.hero.use(i):
				hero_uses += 1
				break

func combat(m, seconds: float, label: String) -> void:
	var start := Time.get_ticks_msec()
	var simulation_start: float = m.time_left
	var next_skill := 0.0
	var next_sample := 0.0
	while float(Time.get_ticks_msec() - start) / 1000.0 < seconds:
		await process_frame
		var elapsed := float(Time.get_ticks_msec() - start) / 1000.0
		if current_scene != m or m.over:
			check(false, label + " match ended before the requested duration")
			return
		if elapsed >= next_skill:
			drive_heroes()
			if m.get("tasks") != null:
				# Lifetime stress uses the same dispatcher as real hits, in addition to
				# the fixture's live combat. Rewards remain confined to the QA profile.
				m.tasks._send("headshot_kill")
			next_skill = elapsed + 1.0
		if elapsed >= next_sample:
			var sample := metrics()
			sample.label = label; sample.seconds = snappedf(elapsed,0.1)
			sample.hero_uses = hero_uses; sample.common_uses = common_uses
			sample.stopped_hero_timers = stopped_hero_timers()
			print("SOAK SAMPLE ", JSON.stringify(sample))
			next_sample = elapsed + 30.0
	print("SOAK DURATION ",label," wall=",float(Time.get_ticks_msec()-start)/1000.0," simulation=",simulation_start-m.time_left)

func quiet(m) -> void:
	# Measure identical quiet states rather than comparing unrelated live FX bursts.
	# Death and explicit loadout cleanup preserve actors/rigs; unfinished one-shot timers
	# and leaked FX remain detectable. Uncollected KOH loot is legitimate persistent state.
	m.set_process(false)
	for a in actors:
		a.get_node("Controller").set_physics_process(false)
		if a.alive: a._die(null,"soak_cleanup",false)
		a.set_physics_process(false)
		a.skills.clear_objects()
		# Built Guardian turrets intentionally survive their owner's death. Use the
		# same explicit placed-object cleanup as for common skills before comparing
		# quiet states; this does not change their production lifetime.
		for tower in a.hero.towers:
			if is_instance_valid(tower) and not tower.dead: tower.die()
	m._respawn.clear()
	await create_timer(drain).timeout
	for i in 3: await process_frame

func retained_nodes(m) -> int:
	var count: int = metrics().tree_nodes
	if m.koh:
		for bag in m.koh._bags:
			if is_instance_valid(bag.node): count -= 1 + bag.node.find_children("*","",true,false).size()
	return count

func inventory(m, filename: String) -> void:
	var entries := []
	for n in m.find_children("*","",true,false):
		entries.append({"path":str(m.get_path_to(n)),"class":n.get_class(),"script":n.get_script().resource_path if n.get_script() else ""})
	var file := FileAccess.open("user://" + filename,FileAccess.WRITE)
	file.store_string(JSON.stringify(entries,"\t"))

func resume(m) -> void:
	m.time_left = duration + drain + 60.0
	m.set_process(true)
	for a in actors:
		a.set_physics_process(true)
		a.get_node("Controller").set_physics_process(true)
		m._place(a)

func run_mode(mode: String, map_id: String, professions: Array) -> void:
	seed(6200 + (1 if mode == "KOH" else 0))
	game.settings.map = map_id
	game.settings.mode = "King of the Hill" if mode == "KOH" else "Team Deathmatch"
	game.settings.bots_per_team = 4; game.settings.kill_limit = 99999
	game.settings.time_limit = duration + warmup + drain * 2.0 + 60.0
	game.settings.difficulty = 1
	var empty_nodes: int = metrics().tree_nodes
	var empty_orphans: int = metrics().orphans - metrics().cache_nodes
	var m = load("res://tools/soak_match.gd").new()
	root.add_child(m); current_scene = m
	m.time_left = game.settings.time_limit
	actors = get_nodes_in_group("actors")
	check(actors.size() == 8, mode + " has exactly 4v4 actors")
	var common := ["3","4","5","6","7","8","3","4"]
	var props := [["24","25"],["26","27"],["23"],["46"],["33","34"],["35","36"],["37","38"],["47","48"]]
	for i in actors.size():
		var a = actors[i]; var hero_id: String = professions[i]
		var d: Dictionary = db.PROFESSIONS[hero_id]
		a.alive = false
		a.change_equipment(d.avatar,[d.weapon],props[i])
		a.setup_skills([[common[i],4]])
		a.setup_hero(hero_id,4)
		a.skills.used.connect(func(_slot,_type): common_uses += 1)
		if a == m.player:
			var controller = a.get_node("Controller")
			a.remove_child(controller); controller.queue_free()
			var ai = load("res://tools/soak_bot_controller.gd").new()
			ai.name = "Controller"; a.add_child(ai)
		m._place(a)
	for i in 30: await physics_frame
	if m.koh:
		# One retained Electricity instance per roster actor is a bounded cache.
		# Warm every entry so later first visits cannot look like leaked transient FX.
		for a in actors:
			m.koh._show_beam(a,true)
			m.koh._show_beam(a,false)
	# Exercise the cached scoreboard before the warm-up baseline.
	Input.action_press("scoreboard")
	m.hud._update_board()
	Input.action_release("scoreboard")
	if m.hud.has_method("show_task"):
		# The achievement panel is reused lazily, like the scoreboard.
		m.hud.show_task({"type":1,"desc":"Soak warm-up","gold":0,"exp":0,"loop":false})
	await combat(m,warmup,mode + " warmup")
	await quiet(m)
	var baseline := metrics()
	var retained_baseline := retained_nodes(m)
	inventory(m,mode + "-baseline.json")
	check(stopped_hero_timers() == 0, mode + " warm-up leaves no finished hero timers")
	print("SOAK BASELINE ", mode, " ", JSON.stringify(baseline), " retained=",retained_baseline)
	var uses_before := hero_uses; var common_before := common_uses
	resume(m)
	await combat(m,duration,mode)
	await quiet(m)
	var final := metrics()
	var retained_final := retained_nodes(m)
	inventory(m,mode + "-final.json")
	print("SOAK FINAL ", mode, " ", JSON.stringify(final), " retained=",retained_final, " memory_delta=",final.memory-baseline.memory)
	check(hero_uses > uses_before and common_uses > common_before, mode + " exercises hero and common skills during the soak")
	check(stopped_hero_timers() == 0, mode + " no finished hero timers remain after the soak")
	check(retained_final <= retained_baseline, mode + " quiet retained nodes do not grow (%d -> %d; uncollected KOH loot excluded)" % [retained_baseline,retained_final])
	check(final.orphans-final.cache_nodes <= baseline.orphans-baseline.cache_nodes, mode + " non-cache orphan nodes do not grow after warm-up")
	current_scene = null; m.queue_free(); actors.clear()
	for i in 15: await process_frame
	var unloaded := metrics()
	print("SOAK UNLOADED ",mode," ",JSON.stringify(unloaded))
	check(unloaded.tree_nodes == empty_nodes and unloaded.orphans-unloaded.cache_nodes == empty_orphans, mode + " full scene unload returns tree/non-cache orphan counts to the caller")

func _init() -> void:
	await process_frame
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("seconds="): duration = maxf(1.0,float(arg.get_slice("=",1)))
		if arg.begins_with("warmup="): warmup = maxf(1.0,float(arg.get_slice("=",1)))
		if arg.begins_with("drain="): drain = maxf(1.0,float(arg.get_slice("=",1)))
		if arg.begins_with("only="): only = arg.get_slice("=",1)
	if only not in ["", "TDM", "KOH"]:
		push_error("only must be TDM or KOH")
		quit(1)
		return
	var state = load("res://tools/test_state.gd").new(self)
	state.reset_fixture()
	Engine.time_scale = 1.0
	game = root.get_node("Game"); prof = root.get_node("Profile")
	db = load("res://game/data/db.gd")
	TranslationServer.set_locale("ar"); root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	if only != "KOH": await run_mode("TDM","Map012_Net",["6","9","10","1","2","4","5","8"])
	if only != "TDM": await run_mode("KOH","Map010_Net_ModeKOH",["6","7","3","1","2","4","5","8"])
	state.restore()
	print("SOAK TEST: %s (%d failures; %.0f seconds per mode; %s)" % ["PASS" if failures == 0 else "FAIL",failures,duration,only if only != "" else "TDM + KOH"])
	quit(1 if failures else 0)
