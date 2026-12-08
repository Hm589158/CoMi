extends SceneTree
# Screenshots of the pause panel and the sniper scope: -- <pause.png> <sniper.png>
func _init():
	await process_frame
	var a = OS.get_cmdline_user_args()
	var game = get_root().get_node("Game")
	game.settings.map = "Map011_Net"; game.settings.bots_per_team = 2
	game.settings.loadout = ["weapon_004"]; game.settings.weapon = "weapon_004"
	change_scene_to_file("res://game/match.tscn")
	for i in 40: await physics_frame
	var m = current_scene
	m.player.zoomed = true
	for i in 20: await process_frame
	get_root().get_texture().get_image().save_png(a[1])
	m.player.zoomed = false
	m.toggle_pause()
	for i in 10: await process_frame
	get_root().get_texture().get_image().save_png(a[0])
	print("STATES ok paused=", paused)
	quit()
