extends SceneTree
# Real PlayerController camera + HUD screenshot: -- <out.png> <map> [--touch]
func _init():
	await process_frame
	var a = OS.get_cmdline_user_args()
	var game = get_root().get_node("Game")
	game.settings.map = a[1]; game.settings.bots_per_team = 4
	change_scene_to_file("res://game/match.tscn")
	for i in 90: await physics_frame
	get_root().get_texture().get_image().save_png(a[0])
	print("VIEW ok")
	quit()
