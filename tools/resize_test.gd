extends SceneTree
# Reproduces Android behaviour: the window size changes after the first screen is built.
# -- <screen> <out.png> <w> <h> [click1,click2]
func _init():
	await process_frame
	var a = OS.get_cmdline_user_args()
	change_scene_to_file("res://game/ui/screens/%s.tscn" % a[0])
	for i in 6: await process_frame
	root.size = Vector2i(int(a[2]), int(a[3]))
	for i in 10: await process_frame
	if a.size() > 4 and a[4] != "":
		for c in a[4].split(","):
			var p: String = current_scene.view.find_path(c)
			current_scene.view._on_click(p)
			for i in 8: await process_frame
	var v = current_scene.view
	print("view size=", v.size, " viewport=", root.get_visible_rect().size, " canvas scale=", v.canvas.scale)
	get_root().get_texture().get_image().save_png(a[1])
	quit()
