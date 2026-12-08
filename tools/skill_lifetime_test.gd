extends SceneTree
## Repeated Pumpkin missiles must not retain completed animation timers between casts/deaths.
var failures := 0
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1
func _init() -> void:
	await process_frame
	seed(6200)
	var state = load("res://tools/test_state.gd").new(self)
	state.reset_fixture()
	var game = root.get_node("Game")
	game.settings.map = "Map012_Net"; game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 1; game.settings.kill_limit = 99999
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	var m = current_scene; var p = m.player
	for a in get_nodes_in_group("actors"):
		a.get_node("Controller").set_physics_process(false)
		a.set_physics_process(false)
	p.setup_hero("6",4)
	# scene_changed resumes inside the load frame; align both timers at frame start.
	await process_frame
	for i in 6:
		# Direct invocation isolates object lifetime; cooldown/grounding are covered separately.
		p.hero._pumpkin_missiles()
		await create_timer(0.6).timeout
		# process_frame resumes before Node timers; cross a complete idle frame
		# before checking callbacks and deferred deletion (also at low frame rates).
		await process_frame
		await process_frame
		check(p.hero.get_children().filter(func(n): return n is Timer).is_empty(), "cast %d frees its finished timer" % [i+1])
		check(p.rig.special != "Halloween012_Skill02", "cast %d still stops its animation" % [i+1])
	p.hero._pumpkin_missiles(); p.hero.on_death()
	await create_timer(0.6).timeout
	await process_frame
	await process_frame
	check(p.hero.get_children().filter(func(n): return n is Timer).is_empty(), "interrupted cast also frees its timer")
	# Cancel each kind of thrown doll mid-flight. Without cleanup, a later cast
	# overwrites _doll and leaves the earlier prefab in the match permanently.
	for hero_id in ["4", "6"]:
		p.setup_hero(hero_id,4)
		for i in 3:
			if hero_id == "4": p.hero._teleport()
			else: p.hero._flame_dash()
			p.hero._throw_doll()
			var doll = p.hero._doll
			check(is_instance_valid(doll), "%s cast %d creates its flying doll" % [hero_id,i+1])
			p.hero.on_death()
			await process_frame
			await process_frame
			check(not is_instance_valid(doll), "%s interrupted cast %d frees its doll" % [hero_id,i+1])
			check(p.hero.busy == "" and p.rig.visible, "%s interruption resets the dash and visibility" % hero_id)
	current_scene = null; m.queue_free()
	for i in 15: await process_frame
	state.restore()
	print("SKILL LIFETIME: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL",failures])
	quit(1 if failures else 0)
