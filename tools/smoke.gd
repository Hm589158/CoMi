extends SceneTree
# Headless/visual smoke test: runs a match for N seconds, player is driven like a bot, reports stats.
func _init():
	var a = OS.get_cmdline_user_args()
	var secs := float(a[0]) if a.size() > 0 else 20.0
	var shot: String = a[1] if a.size() > 1 else ""
	await process_frame
	var game = get_root().get_node("Game")
	game.settings.map = a[2] if a.size() > 2 else "Map010_Net"
	game.settings.bots_per_team = 4
	change_scene_to_file("res://game/match.tscn")
	await process_frame; await process_frame
	var m = current_scene
	# make the player autonomous for the test
	var p = m.player
	p.get_node("Controller").queue_free()
	var bc = load("res://game/core/bot_controller.gd").new(); bc.name = "Controller"; p.add_child(bc)
	var cam := Camera3D.new(); m.add_child(cam); cam.current = true
	var t := 0.0
	while t < secs:
		await physics_frame
		t += 1.0 / 60.0
		if is_instance_valid(p):
			var back := Basis(Vector3.UP, p.aim_yaw) * Vector3(0.6, 2.2, 3.5)
			cam.look_at_from_position(p.global_position + back, p.global_position + Vector3.UP * 1.2 + Basis(Vector3.UP, p.aim_yaw) * Vector3(0, 0, -6))
	var alive := 0; var moved := 0
	for x in m.get_tree().get_nodes_in_group("actors"):
		if x.alive: alive += 1
	print("SMOKE score=", m.score, " time_left=", int(m.time_left), " actors=", m.get_tree().get_nodes_in_group("actors").size(), " alive=", alive)
	for x in m.roster(): print("  ", x.display_name, " team=", x.team, " k=", x.kills, " d=", x.deaths, " w=", x.weapon_id, " pos=", x.global_position.snapped(Vector3.ONE * 0.1))
	if shot != "":
		await process_frame
		get_root().get_texture().get_image().save_png(shot)
	quit()
