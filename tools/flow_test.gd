extends SceneTree
# Plays a short TDM with the player driven by bot AI, waits for the EndUI screen, checks Profile rewards.
func _init():
	await process_frame
	var game = get_root().get_node("Game")
	var prof = get_root().get_node("Profile")
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else ""
	var g0: int = prof.gold; var e0: int = prof.exp; var m0: int = prof.matches
	game.settings.map = "Map012_Net"; game.settings.kill_limit = 4; game.settings.time_limit = 120
	game.settings.bots_per_team = 3; game.settings.loadout = prof.loadout()
	game.settings.weapon = game.settings.loadout[0]
	change_scene_to_file("res://game/match.tscn")
	await process_frame; await process_frame
	var m = current_scene
	var p = m.player
	print("player weapons=", p.weapons.map(func(w): return w.id), " hp=", p.max_hp)
	p.get_node("Controller").queue_free()
	var bc = load("res://game/core/bot_controller.gd").new(); bc.name = "Controller"; p.add_child(bc)
	var t := 0.0
	while current_scene == m or current_scene == null:
		await physics_frame
		t += 1.0 / 60.0
		if t > 150.0: print("TIMEOUT"); break
	for i in 20: await process_frame
	print("scene=", current_scene.name if current_scene else "null", " after ", int(t), "s")
	print("result=", game.last_result.get("score"), " won=", game.last_result.get("won"), " rewards=", game.last_result.get("rewards"))
	print("profile gold ", g0, "->", prof.gold, " exp ", e0, "->", prof.exp, " lvl ", prof.level, " matches ", m0, "->", prof.matches)
	if out != "": get_root().get_texture().get_image().save_png(out)
	quit()
