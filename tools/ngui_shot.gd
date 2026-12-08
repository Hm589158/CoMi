extends SceneTree
# godot --path . --script tools/ngui_shot.gd -- <json> <root_name> <out.png> [show1,show2] [hide1,hide2]
func _init():
	await process_frame
	var a = OS.get_cmdline_user_args()
	var bg := ColorRect.new(); bg.color = Color(0.1, 0.1, 0.1); bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	get_root().add_child(bg)
	var v = load("res://game/ui/ngui_view.gd").new()
	get_root().add_child(v)
	v.load_json(a[0], a[1])
	await process_frame
	if a.size() > 3 and a[3] != "":
		for s in a[3].split(","): v.show_node(s, true)
	if a.size() > 4 and a[4] != "":
		for s in a[4].split(","): v.show_node(s, false)
	v.relayout()
	for i in 6: await process_frame
	get_root().get_texture().get_image().save_png(a[2])
	print("nodes=", v.nodes.size(), " widgets=", v.widgets.size())
	quit()
