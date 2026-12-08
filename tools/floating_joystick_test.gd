extends SceneTree
var failures := 0
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1
func touch(index: int, down: bool, pos: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index; event.pressed = down; event.position = root.get_final_transform() * pos
	root.push_input(event)
func drag(index: int, pos: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index; event.position = root.get_final_transform() * pos; event.relative = Vector2(25, 0)
	root.push_input(event)
func _init() -> void:
	await process_frame
	var game = root.get_node("Game")
	var before: Dictionary = game.settings.duplicate(true)
	var mouse_before := Input.mouse_mode
	var layout_before := root.get_layout_direction()
	var locale_before := TranslationServer.get_locale()
	TranslationServer.set_locale("ar"); root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	game.settings.map = "Map010_Net"; game.settings.mode = "Team Deathmatch"
	game.settings.avatar = "epuip_002"; game.settings.loadout = ["weapon_001"]
	game.settings.bots_per_team = 1; game.settings.kill_limit = 999
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 6: await physics_frame
	current_scene.set_process(false)
	for actor in get_nodes_in_group("actors"):
		actor.set_physics_process(false); actor.get_node("Controller").set_physics_process(false)
	var hud = current_scene.hud
	hud._touch = true; hud.set_process(false)
	for key in ["joy_root", "btn_fire"]: hud.view.show_node(hud.p[key], true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for dimensions in [Vector2i(1280,720), Vector2i(2576,1189)]:
		if DisplayServer.get_name() != "headless": root.size = dimensions
		for i in 3: await process_frame
		hud.view.relayout(); hud._process(0.0)
		var pad: Control = hud.view.nodes[hud.p.joy_root]
		var thumb: Control = hud.view.nodes[hud.p.joy_thumb]
		var xf := pad.get_global_transform()
		var center := xf.origin
		check(is_equal_approx(pad.scale.x, 1.15), "pad is 15% larger")
		check(hud._role_at(center) == "joy", "home pad accepts its center")
		var start := Vector2(hud.overlay.size.x * 0.35, hud.overlay.size.y * 0.6)
		check(hud._role_at(start) == "joy", "left region accepts touches away from home pad")
		check(hud._role_at(Vector2(hud.overlay.size.x * 0.75, hud.overlay.size.y * 0.5)) == "look", "right side remains camera aiming")
		touch(1,true,start); hud._update_joystick_visual()
		check(hud.joy.is_zero_approx() and pad.get_global_transform().origin.is_equal_approx(start), "press relocates base to finger with neutral movement")
		drag(1,pad.get_global_transform() * Vector2(21,0)); hud._update_joystick_visual()
		check(hud.joy.is_equal_approx(Vector2(0.5,0)), "half-radius drag yields proportional movement")
		drag(1,pad.get_global_transform() * Vector2(200,0)); hud._update_joystick_visual()
		check(hud.joy.is_equal_approx(Vector2.RIGHT) and pad.get_global_transform().origin.is_equal_approx(start), "long drag clamps movement around the pressed centre")
		check(thumb.position.length() <= 42.01, "thumb remains inside enlarged ring")
		touch(2,true,center); touch(2,false,center)
		check(hud.joy.is_equal_approx(Vector2.RIGHT), "second movement finger cannot steal or release pad")
		touch(3,true,hud._btn_rect("btn_fire").get_center())
		check(hud.fire_held and hud.joy.length() > 0.9, "movement and fire remain simultaneous")
		if dimensions.x == 2576 and DisplayServer.get_name() != "headless":
			for i in 3: await process_frame
			await RenderingServer.frame_post_draw
			var args := OS.get_cmdline_user_args()
			if not args.is_empty(): check(root.get_texture().get_image().save_png(args[0]) == OK, "floating joystick phone screenshot saved")
		touch(1,false,Vector2.ZERO); touch(3,false,Vector2.ZERO); hud._update_joystick_visual()
		check(hud.joy.is_zero_approx() and thumb.position.is_zero_approx() and pad.global_position.is_equal_approx(center), "release outside resets thumb and returns base home")
		touch(4,true,start); hud._update_joystick_visual()
		current_scene.on_app_paused()
		check(paused and hud.joy.is_zero_approx() and thumb.position.is_zero_approx() and pad.global_position.is_equal_approx(center), "focus loss immediately recenters thumb and restores home")
		current_scene.toggle_pause()
	touch(5,true,Vector2(hud.overlay.size.x * 0.3,hud.overlay.size.y * 0.6))
	drag(5,Vector2(hud.overlay.size.x * 0.3+50,hud.overlay.size.y * 0.6))
	current_scene.over = true; hud._process(0.0)
	check(hud.joy.is_zero_approx() and hud._touches.is_empty() and hud.view.nodes[hud.p.joy_root].position == hud._joy_home, "match end cancels a held movement finger and restores home")
	current_scene.queue_free(); await process_frame
	game.settings = before; Input.mouse_mode = mouse_before
	root.set_layout_direction(layout_before); TranslationServer.set_locale(locale_before)
	print("FLOATING JOYSTICK: %s (%d failures)" % ["PASS" if not failures else "FAIL",failures])
	quit(1 if failures else 0)
