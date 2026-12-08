extends SceneTree
func _init():
	var a = OS.get_cmdline_user_args()
	var root = load(a[0]).instantiate()
	var n = root.find_child(a[1], true, false)
	print("NODE ", root.get_path_to(n), " ", n.get_class(), " meta=", n.get_meta_list())
	for k in n.get_meta_list(): print("  ", k, " = ", str(n.get_meta(k)).substr(0, 300))
	if n is MeshInstance3D: print(" mesh=", n.mesh, " gt=", n.transform)
	quit()
