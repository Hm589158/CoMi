extends SceneTree
## Real viewport touch events; actual HUD art, multi-touch ownership and cancellation.
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func touch(index: int, held: bool, pos: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index; event.pressed = held
	event.position = root.get_final_transform() * pos
	root.push_input(event)

func capture(name: String) -> Image:
	if DisplayServer.get_name() == "headless": return null
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	var result := root.get_texture().get_image()
	var args := OS.get_cmdline_user_args()
	if not args.is_empty(): check(result.save_png(args[0].path_join(name + ".png")) == OK, "saved " + name)
	return result

func different_pixels(a: Image, b: Image, rect: Rect2) -> int:
	var area := Rect2i(root.get_final_transform() * rect).intersection(Rect2i(Vector2i.ZERO, a.get_size()))
	var different := 0
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var p := a.get_pixel(x, y); var q := b.get_pixel(x, y)
			if absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b) > 0.08: different += 1
	return different

func _init() -> void:
	await process_frame
	var game = root.get_node("Game")
	var settings_before: Dictionary = game.settings.duplicate(true)
	var mouse_before := Input.mouse_mode
	var layout_before := root.get_layout_direction()
	var locale_before := TranslationServer.get_locale()
	TranslationServer.set_locale("ar"); root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	game.settings.map = "Map010_Net"; game.settings.mode = "Team Deathmatch"
	game.settings.avatar = "epuip_002"; game.settings.bots_per_team = 1
	game.settings.loadout = ["weapon_001"]; game.settings.weapon = "weapon_001"
	game.settings.kill_limit = 999
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 8: await physics_frame
	current_scene.set_process(false)
	for actor in get_nodes_in_group("actors"):
		actor.set_physics_process(false)
		actor.get_node("Controller").set_physics_process(false)
	var hud = current_scene.hud
	hud._touch = true; hud._process(0.0); hud.set_process(false)
	for key in ["btn_fire", "btn_jump", "joy_root"]: hud.view.show_node(hud.p[key], true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await process_frame
	var view = hud.view
	var fire: Control = view.nodes[hud.p.btn_fire]
	var jump: Control = view.nodes[hud.p.btn_jump]
	var fire_rect: Rect2 = hud._btn_rect("btn_fire")
	var jump_rect: Rect2 = hud._btn_rect("btn_jump")
	var fire_color := fire.modulate
	var jump_color := jump.modulate
	var normal := await capture("hud_buttons_normal_2576_ar")
	touch(1, true, fire_rect.get_center())
	check(hud.fire_held and fire.modulate != fire_color, "fire touch immediately has visual and gameplay feedback")
	touch(2, true, jump_rect.get_center())
	check(hud.take_jump() and jump.modulate != jump_color, "jump touch has feedback despite missing original pressed sprite")
	check(hud._btn_rect("btn_fire") == fire_rect and hud._btn_rect("btn_jump") == jump_rect, "feedback leaves button positions and hit areas unchanged")
	var held := await capture("hud_buttons_held_2576_ar")
	if normal != null and held != null:
		check(different_pixels(normal, held, fire_rect) > 100, "fire press visibly changes rendered pixels")
		check(different_pixels(normal, held, jump_rect) > 100, "jump press visibly changes rendered pixels")
	touch(3, true, fire_rect.get_center())
	touch(1, false, Vector2.ZERO)
	check(hud.fire_held and fire.modulate != fire_color, "releasing one of two firing fingers keeps held feedback")
	var drag := InputEventScreenDrag.new()
	drag.index = 3; drag.position = Vector2.ZERO; drag.relative = Vector2(30, 20)
	root.push_input(drag)
	check(hud.take_look() != Vector2.ZERO and fire.modulate != fire_color, "dragging fire outside button still aims and retains feedback")
	touch(3, false, Vector2.ZERO)
	check(not hud.fire_held and fire.modulate == fire_color, "last fire release outside button restores artwork")
	touch(2, false, Vector2.ZERO)
	check(jump.modulate == jump_color, "jump release outside button restores artwork")
	var reload: Control = view.nodes[hud.p.btn_reload]
	var reload_color := reload.modulate
	touch(4, true, hud._btn_rect("btn_reload").get_center())
	check(hud.take_reload() and reload.modulate != reload_color, "reload with identical normal/pressed sprites uses visible feedback")
	touch(4, false, Vector2.ZERO)
	check(reload.modulate == reload_color, "reload feedback resets on release")
	view.show_node(hud.p.btn_skill1, true)
	var skill: Control = view.nodes[hud.p.btn_skill1]
	var skill_color := skill.modulate
	touch(9, true, hud._btn_rect("btn_skill1").get_center())
	check(hud.take_skills() == [0] and skill.modulate != skill_color, "skill button keeps its action and adds pressed feedback")
	touch(9, false, Vector2.ZERO)
	check(skill.modulate == skill_color, "skill button restores on release")
	view.show_node(hud.p.btn_skill1, false)
	touch(10, true, fire_rect.get_center())
	current_scene.over = true; hud._process(0.0)
	check(not hud.fire_held and fire.modulate == fire_color, "match completion clears held button feedback")
	current_scene.over = false
	fire.modulate = Color(0.8, 0.7, 0.6, 0.4)
	touch(5, true, fire_rect.get_center())
	check(is_equal_approx(fire.modulate.a, 0.4), "pressed feedback preserves existing opacity")
	touch(5, false, Vector2.ZERO)
	check(fire.modulate == Color(0.8, 0.7, 0.6, 0.4), "release restores original tint rather than forcing white")
	fire.modulate = fire_color
	touch(6, true, fire_rect.get_center()); touch(7, true, jump_rect.get_center())
	current_scene.on_app_paused()
	check(paused and not hud.fire_held and fire.modulate == fire_color and jump.modulate == jump_color, "focus loss clears all held button visuals without touch-up")
	current_scene.toggle_pause()
	check(not hud.fire_held and not hud.take_jump(), "resume requires a new gesture")
	# Exercise the original UIImageButton branch using a distinct, existing atlas sprite.
	var image_button: Dictionary = view.data[hud.p.btn_jump].image_button
	var pressed_before: String = image_button.pressed
	image_button.pressed = "ZT-DIANJI"
	var target: String = view._image_button_target(hud.p.btn_jump)
	var normal_texture = view.widgets[target].texture
	touch(8, true, jump_rect.get_center())
	check(view.widgets[target].texture != normal_texture and jump.modulate == jump_color, "valid original pressed sprite takes precedence over tint fallback")
	touch(8, false, Vector2.ZERO)
	check(view.widgets[target].texture == normal_texture, "original sprite returns on release")
	image_button.pressed = pressed_before
	current_scene.queue_free()
	await process_frame
	game.settings = settings_before
	Input.mouse_mode = mouse_before
	root.set_layout_direction(layout_before); TranslationServer.set_locale(locale_before)
	print("HUD BUTTON FEEDBACK: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
