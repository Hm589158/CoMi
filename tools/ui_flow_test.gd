extends SceneTree
# title -> lobby -> START GAME -> Team Deathmatch -> map popup -> Start -> match scene
func _click(name: String) -> void:
	var s = current_scene
	var p: String = s.view.find_path(name)
	if p == "": print("MISSING ", name); return
	s.view._on_click(p)
	for i in 6: await process_frame
func _init():
	await process_frame
	change_scene_to_file("res://game/ui/screens/title.tscn")
	for i in 8: await process_frame
	await _click("Button - Start")
	for i in 8: await process_frame
	print("after title: ", current_scene.name)
	await _click("Button_Mode")
	await _click("Button_DeathMatch")
	print("mappop visible: ", current_scene.view.node(current_scene.view.find_path("MapPopPanel")).visible)
	await _click("Image_Middle_MapImg")
	await _click("MapPopPanel/Bottom_Task/Button_OK")
	for i in 30: await process_frame
	print("scene: ", current_scene.name, " map=", get_root().get_node("Game").settings.map, " mode=", get_root().get_node("Game").settings.mode)
	if current_scene.name == "Match":
		print("player loadout: ", current_scene.player.weapons.map(func(w): return w.id))
	quit()
