extends SceneTree
# Starts a match through the loading screen; screenshots it and checks we reach the Match scene.
func _init():
	await process_frame
	var game = get_root().get_node("Game")
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else ""
	game.settings.map = OS.get_cmdline_user_args()[1] if OS.get_cmdline_user_args().size() > 1 else "Map011_Net"
	game.start_match()
	for i in 4: await process_frame
	print("first scene: ", current_scene.name if current_scene else "null")
	if out != "": get_root().get_texture().get_image().save_png(out)
	var t := 0
	while (current_scene == null or current_scene.name != "Match") and t < 900:
		await process_frame; t += 1
	print("reached: ", current_scene.name if current_scene else "null", " after ", t, " frames")
	quit()
