extends SceneTree
# Renders a rig with weapon in several poses: godot --path . --script tools/rig_test.gd -- out.png avatar clipsuffix state
func _init():
	var a = OS.get_cmdline_user_args()
	var root := Node3D.new(); get_root().add_child(root)
	var we = WorldEnvironment.new(); var env = Environment.new()
	env.background_mode = Environment.BG_COLOR; env.background_color = Color(0.35,0.4,0.5)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color(0.8,0.8,0.8)
	we.environment = env; root.add_child(we)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-45, 30, 0); root.add_child(sun)
	var xs := [-1.2, 0.0, 1.2]
	var states := ["idle", "run", "fire"]
	for i in 3:
		var rig = load("res://game/core/rig.gd").new()
		root.add_child(rig)
		rig.position = Vector3(xs[i], 0, 0)
		rig.setup(a[1])
		rig.set_suffix(a[2])
		var w = load("res://Assets/Resources/weapons/Weapon_001.prefab.scn").instantiate()
		rig.socket.add_child(w)
		rig.play("run" if states[i] == "run" else "idle", states[i] == "fire")
	var cam := Camera3D.new(); root.add_child(cam)
	cam.look_at_from_position(Vector3(0.0, 1.2, -4.0), Vector3(0, 0.8, 0)); cam.current = true
	for i in 20: await process_frame
	get_root().get_texture().get_image().save_png(a[0])
	quit()
