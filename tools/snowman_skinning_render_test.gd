extends SceneTree
## Reproduce the reported Snow Man preview streaks using the real shop and GPU readback.
## CPU-skinned bounds are an independent oracle for triangles stretching across the viewport.
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func settle() -> void:
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw

func projected_bounds(rig, camera: Camera3D) -> Rect2:
	var bounds := Rect2()
	var first := true
	var valid := true
	for mesh in rig.find_children("*", "MeshInstance3D", true, false):
		if not mesh.is_visible_in_tree() or mesh.mesh == null: continue
		var skeleton = mesh.get_node_or_null(mesh.skeleton) if mesh.skin != null else null
		for surface in mesh.mesh.get_surface_count():
			var arrays: Array = mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var skinned: bool = skeleton is Skeleton3D and arrays[Mesh.ARRAY_WEIGHTS] != null
			valid = valid and (mesh.skin == null or skinned)
			var stride: int = arrays[Mesh.ARRAY_WEIGHTS].size() / vertices.size() if skinned else 0
			for v in vertices.size():
				var point: Vector3 = mesh.global_transform * vertices[v]
				if skinned:
					point = Vector3.ZERO
					var total := 0.0
					for j in stride:
						var weight: float = arrays[Mesh.ARRAY_WEIGHTS][v * stride + j]
						valid = valid and is_finite(weight) and weight >= 0.0
						total += weight
						if weight <= 0.0: continue
						var bind: int = arrays[Mesh.ARRAY_BONES][v * stride + j]
						if bind < 0 or bind >= mesh.skin.get_bind_count():
							valid = false; continue
						var name: StringName = mesh.skin.get_bind_name(bind)
						var bone: int = skeleton.find_bone(name) if name != &"" else mesh.skin.get_bind_bone(bind)
						if bone < 0 or bone >= skeleton.get_bone_count():
							valid = false; continue
						point += weight * (skeleton.get_bone_global_pose(bone) * mesh.skin.get_bind_pose(bind) * vertices[v])
					valid = valid and absf(total - 1.0) < 0.001 and point.is_finite()
					# All fixtures are ordinary idle/run/fire poses, with no jump or root motion.
					valid = valid and point.length() < 2.0 * maxf(mesh.mesh.get_aabb().end.length(), 1.0)
					point = skeleton.global_transform * point
				var pixel := camera.unproject_position(point)
				if first:
					bounds = Rect2(pixel, Vector2.ZERO); first = false
				else: bounds = bounds.expand(pixel)
	check(valid and not first, "finite skin poses, normalized weights and valid bone bindings")
	return bounds.grow(4.0) # Rasterization/MSAA edge tolerance in the 512-pixel preview.

func verify_pixels(rendered: Image, bounds: Rect2, tag: String) -> void:
	var visible := 0
	var outside := 0
	for y in rendered.get_height():
		for x in rendered.get_width():
			if rendered.get_pixel(x, y).a < 0.05: continue
			visible += 1
			if not bounds.has_point(Vector2(x, y)): outside += 1
	check(visible > 1000, tag + " actually renders the character (%d pixels)" % visible)
	check(outside == 0, tag + " has no GPU pixels beyond CPU-skinned bounds (%d outside)" % outside)

func _init() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Snow Man pixel checks need a graphical display, not --headless.")
		quit(2); return
	await process_frame
	var args := OS.get_cmdline_user_args()
	var output: String = args[0] if args.size() > 0 else ""
	var method := RenderingServer.get_current_rendering_method()
	print("SKINNING RENDERER: ", method)
	if args.size() > 1: check(method == args[1], "requested renderer is active (no silent fallback)")
	if output != "": check(DirAccess.make_dir_recursive_absolute(output) == OK, "screenshot directory available")
	var profile = root.get_node("Profile")
	var avatar_before: String = profile.avatar
	var equip_before: Array = profile.equip.duplicate()
	var locale_before := TranslationServer.get_locale()
	var direction_before: int = root.get_layout_direction()
	var size_before: Vector2i = root.size
	var arabic := Translation.new(); arabic.locale = "ar"
	TranslationServer.add_translation(arabic)
	TranslationServer.set_locale("ar")
	root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	root.size = Vector2i(2576, 1189)
	await settle() # Apply the window resize before the shop creates screen-space clip uniforms.
	profile.avatar = "epuip_018"; profile.equip[0] = "weapon_001"
	var shop = load("res://game/ui/screens/shop.tscn").instantiate()
	root.add_child(shop)
	shop.set_process(false) # Keep each sampled rotation fixed; animations still run.
	await settle()
	check(root.size == Vector2i(2576, 1189) and root.is_layout_rtl(), "phone dimensions and Arabic RTL host exercised")
	var camera: Camera3D = shop._preview_vp.get_camera_3d()
	for angle in [25, 55, 85, 115, 145, 175, 205, 235, 265, 295, 325, 355]:
		shop._preview_rig.rotation.y = deg_to_rad(angle)
		await settle()
		verify_pixels(shop._preview_vp.get_texture().get_image(), projected_bounds(shop._preview_rig, camera), "idle %d degrees" % angle)
		if output != "" and angle in [25, 175, 265]:
			check(root.get_texture().get_image().save_png(output.path_join("snowman_%d.png" % angle)) == OK, "shop screenshot saved")
	# Exercise freeing/re-registering a shared imported Skin resource on distinct skeletons.
	for avatar_id in ["epuip_002", "epuip_018", "epuip_018"]:
		profile.avatar = avatar_id
		shop._update_preview()
		await process_frame
		await RenderingServer.frame_post_draw
		verify_pixels(shop._preview_vp.get_texture().get_image(), projected_bounds(shop._preview_rig, camera), avatar_id + " first frame")
		for pose in ["idle", "run", "fire"]:
			shop._preview_rig.play("run" if pose == "run" else "idle", pose == "fire")
			await settle()
			verify_pixels(shop._preview_vp.get_texture().get_image(), projected_bounds(shop._preview_rig, camera), avatar_id + " " + pose)
	shop.queue_free()
	await process_frame
	profile.avatar = avatar_before; profile.equip = equip_before
	TranslationServer.set_locale(locale_before)
	TranslationServer.remove_translation(arabic)
	root.set_layout_direction(direction_before); root.size = size_before
	print("SNOWMAN SKINNING RENDER: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
