extends SceneTree
## CPU probe (a measurement, not a test): headless 4v4 TDM on Map012, player on autopilot; prints
## the nodes that process each frame by script and the mean / p95 process and physics time.
##   godot --headless --path . --script tools/cpu_probe.gd -- secs=30
var secs := 40.0

func _init() -> void:
	await process_frame
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("secs="): secs = float(arg.substr(5))
	var state = load("res://tools/test_state.gd").new(self)
	state.reset_fixture()
	seed(6300)
	var game = root.get_node("Game")
	game.settings.map = "Map012_Net"; game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 4; game.settings.difficulty = 1
	game.settings.time_limit = 300; game.settings.kill_limit = 300
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	var m = current_scene
	m.player.get_node("Controller").autopilot = true
	var ai = load("res://game/core/bot_controller.gd").new(); ai.name = "ProfileAI"; m.player.add_child(ai)
	var pr := []; var ph := []
	var t0 := Time.get_ticks_msec()
	var counted := false
	while (Time.get_ticks_msec() - t0) < secs * 1000.0:
		await process_frame
		if Time.get_ticks_msec() - t0 > 5000:
			pr.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
			ph.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
		if not counted and Time.get_ticks_msec() - t0 > 20000:
			counted = true
			var by := {}
			for n in m.find_children("*", "", true, false):
				var key: String = n.get_class()
				if n.get_script(): key = String(n.get_script().resource_path).get_file()
				var e: Array = by.get(key, [0, 0, 0])
				e[0] += 1
				if n.is_processing(): e[1] += 1
				if n.is_physics_processing(): e[2] += 1
				by[key] = e
			var keys := by.keys(); keys.sort_custom(func(a, b): return by[a][1] + by[a][2] > by[b][1] + by[b][2])
			for k in keys.slice(0, 25): print("NODES ", k, " ", by[k])
			print("TOTAL nodes ", Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	pr.sort(); ph.sort()
	print("PROCESS ms mean %.2f p95 %.2f | PHYSICS ms mean %.2f p95 %.2f | fps %.1f" % [
		pr.reduce(func(a, b): return a + b) / pr.size(), pr[int(pr.size() * 0.95)],
		ph.reduce(func(a, b): return a + b) / ph.size(), ph[int(ph.size() * 0.95)], Engine.get_frames_per_second()])
	current_scene = null; m.queue_free()
	for i in 10: await process_frame
	state.restore(); quit(0)
