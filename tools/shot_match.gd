extends SceneTree
# xvfb-run godot --path . --rendering-driver opengl3 --script tools/shot_match.gd -- Map010_Net out.png frames [bot_autopilot]
func _init():
	var a = OS.get_cmdline_user_args()
	await process_frame
	var game = root.get_node("Game")
	game.settings.map = a[0]
	game.settings.bots_per_team = 4
	var m = load("res://game/match.tscn").instantiate()
	root.add_child(m)
	await process_frame
	if a.size() > 3:
		var p = m.player
		var pc = p.get_node("Controller")
		var bc = load("res://game/core/bot_controller.gd").new(); bc.name = "AutoPilot"; p.add_child(bc)
		pc.autopilot = true
	for i in int(a[2]):
		await process_frame
	root.get_texture().get_image().save_png(a[1])
	print("SHOT score=", m.score)
	quit()
