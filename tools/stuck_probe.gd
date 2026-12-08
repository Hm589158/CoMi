extends SceneTree
## G17: drop a fighter at a map position and report what holds it (floor, slide collisions, normals).
##   godot --headless --path . --fixed-fps 60 --script tools/stuck_probe.gd -- Map012_Net 40.9,10002.1,-26.7 [more x,y,z]
##   (with a renderer and an output folder ending in "/", also a picture of each spot)
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	await process_frame
	var game = root.get_node("Game")
	var state = load("res://tools/test_state.gd").new(self)
	game.settings.map = args[0]
	game.settings.bots_per_team = 1
	var out := ""
	for a in args: if a.ends_with("/"): out = a
	var m = load("res://game/match.tscn").instantiate()
	root.add_child(m); current_scene = m
	await process_frame; await process_frame
	var p = m.player
	for a in get_nodes_in_group("actors"):
		a.get_node("Controller").set_physics_process(false)
		if a != p: a.global_position = Vector3(0, -5000, 0); a.set_physics_process(false)
	var k := 0
	for spec in args.slice(1):
		if spec.ends_with("/"): continue
		var v := spec.split(",")
		var pos := Vector3(float(v[0]), float(v[1]), float(v[2]))
		for dir in [Vector3.ZERO, Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT, Vector3(-0.96, 0, -0.27), Vector3(0.92, 0, 0.38)]:
			p.spawn_at(Transform3D(Basis.IDENTITY, pos))
			p.invuln = 99.0
			p.move_input = dir
			var stuck_frames := 0
			var start: Vector3 = p.global_position
			var trace := []
			for f in 90:
				if f == 45: p.jump_request = true   # what the bots do when they stop
				await physics_frame
				if f >= 44 and f <= 52: trace.append("%.2f/%.1f/%s" % [p.global_position.y, p.velocity.y, "F" if p.is_on_floor() else "-"])
			var info := []
			for i in p.get_slide_collision_count():
				var c: KinematicCollision3D = p.get_slide_collision(i)
				var col = c.get_collider()
				info.append("%s n=%s angle=%.0f" % [col.get_parent().name + "/" + col.name if col else "?", c.get_normal().snapped(Vector3.ONE * 0.01), rad_to_deg(c.get_angle())])
			print("%s dir %s: moved %.2f m, floor=%s wall=%s vy=%.1f pos=%s jump=%s hits=%s" % [spec, dir, start.distance_to(p.global_position), p.is_on_floor(), p.is_on_wall(), p.velocity.y, p.global_position.snapped(Vector3.ONE * 0.01), trace, info])
		if out != "" and DisplayServer.get_name() != "headless":
			p.spawn_at(Transform3D(Basis.IDENTITY, pos)); p.move_input = Vector3.ZERO
			for f in 10: await physics_frame
			var cam := Camera3D.new(); m.add_child(cam)
			cam.look_at_from_position(pos + Vector3(3.5, 2.5, 3.5), pos + Vector3.UP * 0.8)
			cam.current = true
			await RenderingServer.frame_post_draw; await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_jpg(out + "stuck_%s_%d.jpg" % [args[0], k], 0.88)
			cam.queue_free()
		k += 1
	m.queue_free()
	for i in 5: await process_frame
	state.restore()
	quit()
