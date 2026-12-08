extends SceneTree
func _init():
	await process_frame
	root.get_node("Game").settings.map = OS.get_cmdline_user_args()[0]
	var m = load("res://game/match.tscn").instantiate()
	root.add_child(m)
	for f in 240:
		await physics_frame
		if f % 60 == 59:
			for x in m.get_tree().get_nodes_in_group("actors"):
				if x.is_player: continue
				var c = x.get_node("Controller")
				var cols := []
				for i in x.get_slide_collision_count():
					var k = x.get_slide_collision(i)
					cols.append("%s n=%s" % [k.get_collider().name if k.get_collider() else "?", k.get_normal().snapped(Vector3.ONE * 0.1)])
				print(x.display_name, " pos=", x.global_position.snapped(Vector3.ONE*0.1), " vel=", x.velocity.snapped(Vector3.ONE*0.1), " floor=", x.is_on_floor(), " next=", c.agent.get_next_path_position().snapped(Vector3.ONE*0.1), " tgt=", c.agent.target_position.snapped(Vector3.ONE), " cols=", cols)
			print("--")
	quit()
