extends SceneTree
func _init():
	var root = load("res://Assets/Scenes/CoMHalo_Map010_Net.scn").instantiate()
	get_root().add_child(root)
	for cfg in [[0.4, 0.001, 6], [0.0, 0.001, 6], [0.4, 0.05, 6]]:
		var b := CharacterBody3D.new()
		var cs := CollisionShape3D.new(); var cap := CapsuleShape3D.new(); cap.radius = 0.38; cap.height = 1.45
		cs.shape = cap; cs.position.y = 0.725; b.add_child(cs)
		b.floor_snap_length = cfg[0]; b.safe_margin = cfg[1]; b.max_slides = cfg[2]
		b.floor_max_angle = deg_to_rad(50)
		root.add_child(b)
		b.global_position = Vector3(63.5, 9994.4, 58.5)
		await physics_frame
		var p0 = b.global_position
		for i in 60:
			b.velocity = Vector3(-3.1, b.velocity.y - 22.0/60.0, -6.5)
			if b.is_on_floor(): b.velocity.y = 0
			b.move_and_slide()
			await physics_frame
		var names := []
		for i in b.get_slide_collision_count():
			var k = b.get_slide_collision(i)
			names.append("%s@%s" % [k.get_collider().get_parent().name, k.get_position().snapped(Vector3.ONE*0.01)])
		print(cfg, " moved ", p0.distance_to(b.global_position), " end=", b.global_position.snapped(Vector3.ONE*0.01), " ", names)
		b.queue_free()
	quit()
