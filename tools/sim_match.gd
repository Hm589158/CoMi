extends SceneTree
# Headless smoke test: runs a match for N seconds of game time with the player driven by a bot brain.
# godot --headless --path . --script tools/sim_match.gd -- Map010_Net 60
func _init():
	var a = OS.get_cmdline_user_args()
	await process_frame
	var game = root.get_node("Game")
	game.settings.map = a[0]
	game.settings.bots_per_team = 4
	game.settings.time_limit = 600
	game.settings.kill_limit = 999
	var m = load("res://game/match.tscn").instantiate()
	root.add_child(m)
	await process_frame
	await process_frame
	# swap the human controller for a bot brain so the test plays itself
	var p = m.player
	p.get_node("Controller").queue_free()
	var bc = load("res://game/core/bot_controller.gd").new(); bc.name = "AutoPilot"; p.add_child(bc)
	var secs := float(a[1])
	var t0 := Time.get_ticks_msec()
	var frames := 0
	Engine.time_scale = 1.0
	while frames < int(secs * 60):
		await physics_frame
		frames += 1
		if frames % 600 == 0:
			var alive := 0; var moving := 0
			for x in m.get_tree().get_nodes_in_group("actors"):
				if x.alive: alive += 1
				if Vector2(x.velocity.x, x.velocity.z).length() > 1.0: moving += 1
			for x in m.get_tree().get_nodes_in_group("actors"):
				var c = x.get_node_or_null("Controller")
				if c == null: c = x.get_node_or_null("AutoPilot")
				var nd := INF
				for o in m.get_tree().get_nodes_in_group("actors"):
					if o.team != x.team: nd = minf(nd, o.global_position.distance_to(x.global_position))
				print("   ", x.display_name, " t", x.team, " pos=", x.global_position.snapped(Vector3.ONE), " st=", c.state if "state" in c else "-", " nearest_enemy=", snappedf(nd, 0.1), " fin=", c.agent.is_navigation_finished() if "agent" in c and c.agent else "-")
			print("t=%ds score=%s alive=%d moving=%d player k/d=%d/%d" % [frames / 60, m.score, alive, moving, p.kills, p.deaths])
	print("RESULT score=", m.score, " roster=", m.roster().map(func(x): return "%s(%s) %d/%d" % [x.display_name, x.weapon_id, x.kills, x.deaths]))
	print("real ms ", Time.get_ticks_msec() - t0)
	quit()
