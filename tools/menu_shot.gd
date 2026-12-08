extends SceneTree
func _init():
	await process_frame
	change_scene_to_file("res://game/main.tscn")
	for i in 40: await process_frame
	get_root().get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	quit()
