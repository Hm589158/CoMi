extends SceneTree
func _init():
	await process_frame
	var out = OS.get_cmdline_user_args()[0]
	var root := Node3D.new(); get_root().add_child(root)
	var we = WorldEnvironment.new(); var env = Environment.new()
	env.background_mode = Environment.BG_COLOR; env.background_color = Color(0.25,0.3,0.4)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color(0.8,0.8,0.8)
	we.environment = env; root.add_child(we)
	var ws := ["weapon_001", "weapon_003", "weapon_008"]
	var rigs := []
	for i in 3:
		var rig = Rig.new(); root.add_child(rig); rig.position = Vector3(-1.6 + i * 1.6, 0, 0)
		rig.rotation.y = PI * 0.5
		rig.setup("Role02")
		var w = load(get_root().get_node("Game").prefab_path("weapons", DB.WEAPONS[ws[i]].Model)).instantiate(); rig.socket.add_child(w)
		rig.set_suffix(DB.WEAPONS[ws[i]].AnimationSuffix); rig.play("idle", true)
		rigs.append(w)
	var cam := Camera3D.new(); root.add_child(cam)
	cam.look_at_from_position(Vector3(0.0, 1.3, -4.5), Vector3(0, 0.9, 0)); cam.current = true
	for i in 15: await process_frame
	Engine.time_scale = 0.01
	for w in rigs: FX.muzzle_flash(w.find_child("FirePoint", true, false))
	await process_frame; await process_frame
	get_root().get_texture().get_image().save_png(out)
	quit()
