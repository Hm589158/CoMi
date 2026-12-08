extends SceneTree
func _init():
	var root = load(OS.get_cmdline_user_args()[0]).instantiate()
	var c := {}
	for b in root.find_children("*", "CollisionObject3D", true, false):
		var k := "%s L=%d M=%d" % [b.get_class(), b.collision_layer, b.collision_mask]
		c[k] = c.get(k, 0) + 1
	print(c)
	quit()
