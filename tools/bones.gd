extends SceneTree
func _init():
	var root = load(OS.get_cmdline_user_args()[0]).instantiate()
	for sk in root.find_children("*", "Skeleton3D", true, false):
		for i in sk.get_bone_count(): print(i, " ", sk.get_bone_name(i), " parent=", sk.get_bone_parent(i))
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		print("MI ", mi.name, " skel=", mi.skeleton, " skin=", mi.skin)
	quit()
