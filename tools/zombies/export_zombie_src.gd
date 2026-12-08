extends SceneTree
## G25 Zombies (Extended): writes what the Blender scripts work from.
##  - tools/zombies/src/rig.json: the original Biped skeleton (Role02, shared by every soldier avatar):
##    bone name, parent, rest head position and rest basis in skeleton space (Godot axes);
##  - build/zombie_src/<mesh>.obj + .png: each mesh of the avatars that become zombies, in bind
##    space with its UVs, and its original texture (Blender bakes the zombie skin onto that layout).
##   godot --headless --path . --script tools/zombies/export_zombie_src.gd
const AVATARS := ["Role02", "Role04", "Role07", "Role18"]

func _init() -> void:
	await process_frame
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/zombie_src"))
	var first := true
	for m in AVATARS:
		var n: Node3D = load("res://Assets/Resources/avatars/%s.prefab.scn" % m).instantiate()
		root.add_child(n)
		var sk: Skeleton3D = n.get_node("Skeleton3D")
		if first:
			first = false
			var bones := []
			for i in sk.get_bone_count():
				var g := sk.get_bone_global_rest(i)
				bones.append({"name": sk.get_bone_name(i), "parent": sk.get_bone_parent(i),
					"head": [g.origin.x, g.origin.y, g.origin.z],
					"basis": [g.basis.x.x, g.basis.x.y, g.basis.x.z, g.basis.y.x, g.basis.y.y, g.basis.y.z, g.basis.z.x, g.basis.z.y, g.basis.z.z]})
			var f := FileAccess.open("res://tools/zombies/src/rig.json", FileAccess.WRITE)
			f.store_string(JSON.stringify({"avatar": m, "bones": bones}, "\t"))
		for mi in sk.get_children():
			if not mi is MeshInstance3D: continue
			var mat: ShaderMaterial = mi.get_active_material(0)
			var tex: Texture2D = mat.get_shader_parameter("main_tex")
			var base := "res://build/zombie_src/" + mi.name
			if FileAccess.file_exists(base + ".obj"): continue   # role_001 (the face) is shared
			tex.get_image().save_png(base + ".png")
			_obj(mi.mesh, base + ".obj")
			print(m, " ", mi.name, " ", tex.resource_path, " ", tex.get_size())
		n.queue_free()
	quit()

## Wavefront OBJ of surface 0 (positions, UVs; Godot axes, so Blender imports it with its usual Y-up).
func _obj(mesh: Mesh, path: String) -> void:
	var a := mesh.surface_get_arrays(0)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var s := PackedStringArray()
	for p in v: s.append("v %f %f %f" % [p.x, p.y, p.z])
	for t in uv: s.append("vt %f %f" % [t.x, 1.0 - t.y])
	for i in range(0, idx.size(), 3):
		# Godot winds clockwise; OBJ counter-clockwise
		var a0 := idx[i] + 1; var a1 := idx[i + 2] + 1; var a2 := idx[i + 1] + 1
		s.append("f %d/%d %d/%d %d/%d" % [a0, a0, a1, a1, a2, a2])
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("\n".join(s) + "\n")
