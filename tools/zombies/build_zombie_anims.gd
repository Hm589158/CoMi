extends SceneTree
## G25 Zombies (Extended): tools/zombies/src/zombie_anims.json (evaluated in Blender by
## tools/blender/zombie_anims.py: per frame, each bone's rotation from its rest pose about skeleton
## axes, and the hip offset) -> AnimationLibrary for the original avatar rig
## (game/zombies/anims/zombie_anims.res, tracks "Skeleton3D:<bone>" like game/anim/player_anims.res).
## For each frame: posed global = delta * rest global (skeleton space), local = parent posed^-1 * posed.
##   godot --headless --path . --script tools/zombies/build_zombie_anims.gd
func _init() -> void:
	await process_frame
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/zombies/src/zombie_anims.json"))
	var n: Node3D = load("res://Assets/Resources/avatars/Role02.prefab.scn").instantiate()
	root.add_child(n)
	var sk: Skeleton3D = n.get_node("Skeleton3D")
	var order := []   # parents before children
	var seen := {}
	while order.size() < sk.get_bone_count():
		for i in sk.get_bone_count():
			var p := sk.get_bone_parent(i)
			if not seen.has(i) and (p < 0 or seen.has(p)): order.append(i); seen[i] = true
	var fps: float = data.fps
	var lib := AnimationLibrary.new()
	for name in data.anims:
		var a: Dictionary = data.anims[name]
		var anim := Animation.new()
		anim.length = a.length
		anim.loop_mode = Animation.LOOP_LINEAR if a.loop else Animation.LOOP_NONE
		var tr := {}
		for i in order:
			var t := anim.add_track(Animation.TYPE_ROTATION_3D)
			anim.track_set_path(t, "Skeleton3D:" + sk.get_bone_name(i))
			tr[i] = t
		var hip := sk.find_bone("Bip01")
		var tp := anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(tp, "Skeleton3D:Bip01")
		var frames: int = a.hips.size()
		for f in frames:
			var glob := {}
			for i in order:
				var q: Array = a.bones[sk.get_bone_name(i)][f]
				var delta := Basis(Quaternion(q[0], q[1], q[2], q[3]))
				var g := delta * sk.get_bone_global_rest(i).basis.orthonormalized()
				glob[i] = g
				var p := sk.get_bone_parent(i)
				var local := (glob[p] as Basis).inverse() * g if p >= 0 else g
				anim.rotation_track_insert_key(tr[i], f / fps, local.get_rotation_quaternion())
			var h: Array = a.hips[f]
			anim.position_track_insert_key(tp, f / fps, sk.get_bone_rest(hip).origin + Vector3(h[0], h[1], h[2]))
		lib.add_animation(name, anim)
		print("ANIM ", name, " ", frames, " frames ", anim.length, " s")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://mods/comi_zombies/anims"))
	print("SAVE ", ResourceSaver.save(lib, "res://mods/comi_zombies/anims/zombie_anims.res"))
	quit()
