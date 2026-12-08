extends SceneTree
var failures := 0
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1
func mouse(down: bool, position: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT; event.pressed = down
	event.position = root.get_final_transform() * position; event.global_position = event.position
	root.push_input(event)
func motion(position: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = root.get_final_transform() * position; event.relative = Vector2(0,-60)
	root.push_input(event)
func settle() -> void:
	for i in 3: await process_frame
func _init() -> void:
	await process_frame
	var game = root.get_node("Game")
	var profile = root.get_node("Profile")
	var level_before: int = profile.level
	var evolve_before: Dictionary = profile.evolve.duplicate(true)
	profile.level = 31
	profile.evolve["1002"] = 0
	var settings_before: Dictionary = game.settings.duplicate(true)
	var mouse_before := Input.mouse_mode
	var layout_before := root.get_layout_direction()
	var locale_before := TranslationServer.get_locale()
	TranslationServer.set_locale("ar"); root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	change_scene_to_file("res://game/ui/screens/shop.tscn")
	await scene_changed; await settle()
	var shop = current_scene
	var view = shop.view
	for state in ["weapon","avatar","skill","talent","evolve"]:
		shop.selected = ""; shop._show(state); await settle()
		var page: String = {"weapon":"ShopWeapon","avatar":"ShopAvatar","skill":"ShopSkill","talent":"ShopTalent","evolve":"ShopTalent"}[state]
		var box: String = view.find_path(page + "/LeftGeneral")
		var names: Array = ["Attribute1","Attribute2","Attribute3"] if state in ["weapon","avatar"] else (["Attribute1"] if state == "skill" else ["Attribute"])
		var info: String = box + "/ScrollList"
		var clip: Control = view.scrolls[info].clip
		var icon: Control = view.widgets[box + "/Image_Left_Icon"] if view.widgets.has(box + "/Image_Left_Icon") else null
		var last_bottom := clip.get_global_rect().position.y
		for name in names:
			var label: Label = view.widgets.get(info + "/" + name)
			if label == null or label.text.is_empty(): continue
			var rect := label.get_global_rect()
			check(rect.position.y >= last_bottom - 1.0, state + " " + name + " follows previous row below clip top")
			if icon: check(rect.position.y >= icon.get_global_rect().end.y, state + " text starts below item icon")
			last_bottom = rect.end.y
	# Match the reported evolution, without altering the player's profile/economy.
	shop._show("evolve"); shop._select_talent("1002"); await settle()
	var info: String = view.find_path("ShopTalent/LeftGeneral/ScrollList")
	var sc: Dictionary = view.scrolls[info]
	var label: Label = view.widgets[info + "/Attribute"]
	check(label.get_global_rect().position.y >= sc.clip.get_global_rect().position.y, "evolution description first line is not clipped")
	if not OS.get_cmdline_user_args().has("baseline"):
		var original_text := label.text
		view.set_text(info + "/Attribute", ("Readable description below the icon. ").repeat(25))
		shop._layout_description(info.get_base_dir(), ["Attribute"]); await settle()
		check(sc.extent > sc.clip.size.y, "long description has scroll extent for every line")
		var lower: float = sc.base - (sc.extent - sc.clip.size.y)
		view._scroll_by(info,-10000)
		check(is_equal_approx(sc.content.position.y,lower), "description scroll reaches final lines without overshoot")
		view.reset_scroll(info)
		view.set_text(info + "/Attribute",original_text); shop._layout_description(info.get_base_dir(),["Attribute"])
		# Actual wheel events: interpolation rather than an instant 60px jump.
		view.set_scroll_extent(info,700.0); view.reset_scroll(info)
		var center: Vector2 = sc.clip.get_global_rect().get_center()
		var wheel := InputEventMouseButton.new()
		wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN; wheel.pressed = true
		wheel.position = root.get_final_transform() * center
		root.push_input(wheel)
		check(is_equal_approx(sc.content.position.y,sc.base), "wheel event starts a smooth target without jumping")
		view._step_scroll(1.0/60.0)
		check(sc.content.position.y < sc.base and sc.content.position.y > sc.base - 60.0, "wheel advances gradually")
		for i in 80: view._step_scroll(1.0/60.0)
		check(is_equal_approx(sc.content.position.y,sc.base - 60.0), "wheel settles exactly on target")
		view.reset_scroll(info)
		mouse(true,center); motion(center-Vector2(0,60)); mouse(false,center-Vector2(0,60))
		var released: float = sc.content.position.y
		view._step_scroll(1.0/60.0)
		check(sc.content.position.y < released, "released drag continues with decaying momentum")
		mouse(true,center)
		var stopped: float = sc.content.position.y
		view._step_scroll(0.2)
		check(is_equal_approx(sc.content.position.y,stopped), "new press immediately stops inertia")
		mouse(false,Vector2.ZERO)
		view.reset_scroll(info)
		view._scroll_motion[info] = {"velocity":-2400.0}
		for i in 180: view._step_scroll(1.0/60.0)
		check(sc.content.position.y >= sc.base - maxf(0.0,sc.extent-sc.clip.size.y) and view._scroll_motion.is_empty(), "fling clamps to bounds and settles")
		view._wheel_scroll(info,-60.0); shop._show("weapon"); view._step_scroll(0.1)
		check(not view._scroll_motion.has(info), "hidden pages discard old scrolling")
		shop._show("evolve"); shop._select_talent("1002"); await create_timer(0.25).timeout; await settle()
		check(is_equal_approx(view.nodes[view.find_path("ShopTalent")].modulate.a,1.0), "page fade finishes at normal opacity")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var args := OS.get_cmdline_user_args()
		if not args.is_empty(): check(root.get_texture().get_image().save_png(args[0]) == OK, "readable evolution phone screenshot saved")
	shop.queue_free(); await process_frame
	profile.level = level_before; profile.evolve = evolve_before
	game.settings = settings_before; Input.mouse_mode = mouse_before
	root.set_layout_direction(layout_before); TranslationServer.set_locale(locale_before)
	print("SHOP TOUCH POLISH: %s (%d failures)" % ["PASS" if not failures else "FAIL",failures])
	quit(1 if failures else 0)
