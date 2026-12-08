extends SceneTree
# godot --path . --script tools/screen_shot.gd -- <screen> <out.png> [click1,click2,...]
# a click is a node path suffix, e.g. "Button_Mode" or "Button_Top_Back/Button"
func _init():
	await process_frame
	var a = OS.get_cmdline_user_args()
	change_scene_to_file("res://game/ui/screens/%s.tscn" % a[0])
	for i in 8: await process_frame
	if a.size() > 2 and a[2] != "":
		for c in a[2].split(","):
			var scr = current_scene
			var p: String = scr.view.find_path(c)
			if p == "": print("NO NODE ", c); continue
			scr.view._on_click(p)
			for i in 6: await process_frame
			if current_scene != scr:
				for i in 8: await process_frame
	for i in 4: await process_frame
	get_root().get_texture().get_image().save_png(a[1])
	print("SCENE ", current_scene.name)
	quit()
