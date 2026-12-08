extends SceneTree
# godot --path . --rendering-driver opengl3 --script tools/shot.gd -- res://scene.scn out.png [yaw_deg] [pitch_deg] [dist_mul]
func _init():
	var a = OS.get_cmdline_user_args()
	var root = load(a[0]).instantiate()
	get_root().add_child(root)
	await process_frame
	var aabb := AABB(); var first := true
	var stack = [root]
	while stack.size():
		var n = stack.pop_back()
		if n is Camera3D: n.current = false
		if n is MeshInstance3D and n.mesh and n.visible:
			var b = n.global_transform * n.get_aabb()
			if first: aabb = b; first = false
			else: aabb = aabb.merge(b)
		for c in n.get_children(): stack.append(c)
	var yaw = deg_to_rad(float(a[2]) if a.size() > 2 else 35.0)
	var pitch = deg_to_rad(float(a[3]) if a.size() > 3 else 35.0)
	var dm = float(a[4]) if a.size() > 4 else 1.0
	var cam := Camera3D.new(); get_root().add_child(cam)
	var c = aabb.get_center(); var r = aabb.size.length() * 0.6 * dm
	cam.far = r * 10.0
	cam.global_position = c + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * r
	cam.look_at(c)
	cam.current = true
	if not root.find_children("*", "WorldEnvironment", true).size():
		var we = WorldEnvironment.new(); var env = Environment.new()
		env.background_mode = Environment.BG_COLOR; env.background_color = Color(0.35,0.4,0.5)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color(0.7,0.7,0.7)
		we.environment = env; get_root().add_child(we)
	for i in 30: await process_frame
	get_root().get_texture().get_image().save_png(a[1])
	print("AABB ", aabb)
	quit()
