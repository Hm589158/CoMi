extends SceneTree
## Real NGUI pointer events drive the original PlayerUIShow drag surface.
var failures := 0
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1
func settle() -> void:
	for i in 4: await process_frame
func mouse(down: bool, pos: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT; e.pressed = down
	e.position = root.get_final_transform() * pos
	root.push_input(e)
func motion(pos: Vector2, delta: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = root.get_final_transform() * pos
	e.relative = root.get_final_transform().basis_xform(delta)
	root.push_input(e)
func capture(name: String) -> void:
	if DisplayServer.get_name() == "headless" or OS.get_cmdline_user_args().is_empty(): return
	await settle(); await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(name + ".png")) == OK, "saved " + name)
func _init() -> void:
	await process_frame
	var layout := root.get_layout_direction(); var locale := TranslationServer.get_locale()
	root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL); TranslationServer.set_locale("ar")
	var before := Input.mouse_mode; Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var emulate: bool = ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	change_scene_to_file("res://game/ui/screens/shop.tscn")
	await scene_changed; await settle()
	var shop = current_scene
	var view = shop.view
	var hit: Control = view.nodes[view.find_path("Image_Left_Move")].get_node("_hit")
	for dimensions in [Vector2i(1280,720),Vector2i(2576,1189)]:
		if DisplayServer.get_name() != "headless": root.size = dimensions
		await settle()
		var base: float = shop._preview_rig.rotation.y
		for i in 30: await process_frame
		check(is_equal_approx(shop._preview_rig.rotation.y,base), "preview remains stationary while idle")
		var center := hit.get_global_rect().get_center()
		var delta: Vector2 = Vector2(90,0) * view.canvas.scale
		mouse(true,center); motion(center+delta,delta)
		check(is_equal_approx(shop._preview_rig.rotation.y,base-deg_to_rad(90)), "mouse drag rotates 90 degrees independent of resolution")
		mouse(false,Vector2.ZERO)
		base = shop._preview_rig.rotation.y
		motion(center,delta)
		check(is_equal_approx(shop._preview_rig.rotation.y,base), "release outside preview stops rotation")
		if dimensions.x == 2576: await capture("preview_rotated_2576_ar")
		# Direct touch route is also supported when mouse emulation is disabled.
		ProjectSettings.set_setting("input_devices/pointing/emulate_mouse_from_touch", false)
		var touch := InputEventScreenTouch.new()
		touch.index = 2; touch.position = root.get_final_transform() * center; touch.pressed = true
		root.push_input(touch)
		var drag := InputEventScreenDrag.new()
		drag.index = 2; drag.position = root.get_final_transform() * (center+delta)
		drag.relative = root.get_final_transform().basis_xform(delta)
		root.push_input(drag)
		check(is_equal_approx(shop._preview_rig.rotation.y,base-deg_to_rad(90)), "screen-touch drag rotates preview")
		touch.pressed = false; touch.position = Vector2.ZERO; root.push_input(touch)
		ProjectSettings.set_setting("input_devices/pointing/emulate_mouse_from_touch", emulate)
		# Leaving the preview while held must cancel the gesture.
		mouse(true,center); shop._show("weapon")
		check(view._pressed == "", "switching shop page cancels held preview input")
		shop._show("menu"); base = shop._preview_rig.rotation.y
		motion(center+delta,delta)
		check(is_equal_approx(shop._preview_rig.rotation.y,base), "returning to menu requires a fresh press")
		if dimensions.x == 2576: await capture("preview_home_2576_ar")
	current_scene.queue_free(); await process_frame
	ProjectSettings.set_setting("input_devices/pointing/emulate_mouse_from_touch", emulate)
	Input.mouse_mode = before; TranslationServer.set_locale(locale); root.set_layout_direction(layout)
	print("SHOP PREVIEW ROTATION: %s (%d failures)" % ["PASS" if not failures else "FAIL",failures])
	quit(1 if failures else 0)
