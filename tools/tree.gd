extends SceneTree
# godot --headless --path . --script tools/tree.gd -- res://x.scn [maxdepth]
func _init():
	var a = OS.get_cmdline_user_args()
	var root = load(a[0]).instantiate()
	var md = int(a[1]) if a.size() > 1 else 4
	_p(root, 0, md)
	quit()
func _p(n, d, md):
	var extra = ""
	if n is MeshInstance3D: extra = " mesh=%s skin=%s" % [n.mesh.resource_path.get_file() if n.mesh else "-", n.skeleton]
	if n is AnimationPlayer: extra = " anims=%d %s" % [n.get_animation_list().size(), str(n.get_animation_list().slice(0, 60))]
	if n is Skeleton3D: extra = " bones=%d" % n.get_bone_count()
	print("  ".repeat(d), n.name, " <", n.get_class(), ">", extra)
	if d < md:
		for c in n.get_children(): _p(c, d + 1, md)
