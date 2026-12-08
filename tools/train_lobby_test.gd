extends SceneTree
# Real-input test (optionally Arabic/RTL): lobby -> Shooting Range -> difficulty -> Start -> training match.
var fails := 0
func tap_at(canvas_pos: Vector2) -> void:
	var pos: Vector2 = root.get_final_transform() * canvas_pos
	var d := InputEventMouseButton.new()
	d.button_index = MOUSE_BUTTON_LEFT; d.pressed = true; d.position = pos; d.global_position = pos
	Input.parse_input_event(d)
	await process_frame
	var u := d.duplicate(); u.pressed = false
	Input.parse_input_event(u)
	for i in 6: await process_frame
func tap(suffix: String) -> void:
	var v = current_scene.view
	var p: String = v.find_path(suffix)
	if p == "": print("  MISSING ", suffix); fails += 1; return
	await tap_at(v._hit_rect(p).get_center())
func expect(c: bool, w: String) -> void:
	print(("  ok   " if c else "  FAIL ") + w)
	if not c: fails += 1
func _init():
	await process_frame
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var prof = root.get_node("Profile"); var game = root.get_node("Game")
	prof.reset()
	change_scene_to_file("res://game/ui/screens/lobby.tscn")
	for i in 10: await process_frame
	await tap("Button_Mode")
	var v = current_scene.view
	expect(v.node(v.find_path("SubMap/Button_Train/Lock")).visible, "Shooting Range locked at level 1 (original: Lv 15)")
	await tap("Button_Train")
	expect(current_scene.get_children().any(func(c): return c is NPopup), "locked mode -> popup")
	for c in current_scene.get_children():
		if c is NPopup: c.queue_free()
	prof.level = 15
	current_scene._update_mode_locks()
	await process_frame
	expect(not v.node(v.find_path("SubMap/Button_Train/Lock")).visible, "unlocked at level 15")
	var daily: String = v.widgets[v.find_path("SubMap/Button_Train/DailyLeft")].text
	expect(daily == "3/3", "daily rewarded runs shown (%s)" % daily)
	await tap("Button_Train")
	expect(v.node(v.find_path("MapPopPanel")).visible, "Shooting Range -> confirm panel")
	var desc: String = v.widgets[v.find_path("Middle_Task/Label_Map_Desc")].text
	var d0 := int(game.settings.difficulty)
	await tap("Middle_Task/Image_Middle_MapImg")
	expect(int(game.settings.difficulty) == (d0 + 1) % 3, "tap picture changes difficulty")
	await tap("MapPopPanel/Bottom_Task/Button_OK")
	var t := 0
	while (current_scene == null or current_scene.name != "Match") and t < 600:
		await process_frame; t += 1
	expect(current_scene and current_scene.name == "Match" and current_scene.is_training and game.settings.map == "Map_Train", "Start -> Shooting Range match on Map_Train")
	if current_scene and current_scene.name == "Match":
		for i in 30: await physics_frame
		var out: String = ""
		for a in OS.get_cmdline_user_args(): if a.ends_with(".png"): out = a
		if out != "": root.get_texture().get_image().save_png(out)
		expect(current_scene.training.stage >= 0, "training stage started")
	prof.reset()
	game.settings.mode = "Team Deathmatch"; game.settings.map = "Map010_Net"; game.save_profile()   # leave settings clean
	print("TRAIN LOBBY TEST: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit()
