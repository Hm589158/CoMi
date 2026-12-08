extends SceneTree
func _init():
	var path = OS.get_cmdline_user_args()[0]
	var ps: PackedScene = load(path)
	var root = ps.instantiate()
	var counts = {}
	var aabb := AABB()
	var first := true
	var stack = [root]
	while stack.size():
		var n = stack.pop_back()
		counts[n.get_class()] = counts.get(n.get_class(), 0) + 1
		if n is MeshInstance3D and n.mesh:
			var b = n.global_transform * n.get_aabb() if n.is_inside_tree() else n.get_aabb()
			if first: aabb = b; first = false
			else: aabb = aabb.merge(b)
		for c in n.get_children(): stack.append(c)
	print(path, " ", counts)
	quit()
