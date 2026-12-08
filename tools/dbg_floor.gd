extends SceneTree
func _init():
	var root = load("res://Assets/Scenes/CoMHalo_Map010_Net.scn").instantiate()
	get_root().add_child(root)
	await physics_frame
	await physics_frame
	var neg := 0; var tot := 0
	for cs in root.find_children("*", "CollisionShape3D", true, false):
		tot += 1
		var d: float = cs.global_transform.basis.determinant()
		var sh = cs.shape
		if d < 0: neg += 1
		var info := "%s/%s %s det=%.3f scale=%s" % [cs.get_parent().get_parent().name, cs.get_parent().name, sh.get_class() if sh else "null", d, cs.global_transform.basis.get_scale().snapped(Vector3.ONE*0.01)]
		if sh is ConcavePolygonShape3D: info += " backface=%s faces=%d" % [sh.backface_collision, sh.get_faces().size()/3]
		if d < 0 or tot < 6: print(info)
	print("total ", tot, " negative-det ", neg)
	var space = root.get_world_3d().direct_space_state
	for p in [Vector3(63.5, 9996, 58.5), Vector3(-16.5, 10002, -79)]:
		var h = space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 10))
		print("floor under ", p, " -> ", h.get("collider").get_parent().name if h else "none", " ", h.get("position", Vector3()).snapped(Vector3.ONE*0.01), " n=", h.get("normal", Vector3()))
	quit()
