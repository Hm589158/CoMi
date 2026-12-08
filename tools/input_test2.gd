extends SceneTree
# Real-input test for the in-match pause panel and the EndUI CONTINUE button.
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
func expect(c: bool, w: String) -> void:
	print(("  ok   " if c else "  FAIL ") + w)
	if not c: fails += 1
func _init():
	await process_frame
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var game = root.get_node("Game")
	game.settings.sound = true
	game.settings.map = "Map011_Net"; game.settings.bots_per_team = 2
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 30: await physics_frame
	var m = current_scene
	m.toggle_pause()
	for i in 4: await process_frame
	expect(paused and m.hud.pause_view.visible, "pause panel shown")
	var pv = m.hud.pause_view
	await tap_at(pv._hit_rect(pv.find_path("Button_Pause_Sound")).get_center())
	expect(game.settings.sound == false, "pause: SOUND toggles off")
	await tap_at(pv._hit_rect(pv.find_path("Button_Pause_Sound")).get_center())
	await tap_at(pv._hit_rect(pv.find_path("Button_Pause_Resume")).get_center())
	expect(not paused, "pause: RESUME unpauses")
	game.last_result = {"won": true, "score": [3, 5], "rows": [{"name": "Player", "team": 1, "kills": 5, "deaths": 1, "me": true, "avatar": "epuip_002", "win": true, "cash": 250, "exp": 130}], "rewards": {"levels": 0}}
	change_scene_to_file("res://game/ui/screens/end.tscn")
	for i in 10: await process_frame
	var v = current_scene.view
	await tap_at(v._hit_rect(v.find_path("Button_Continue")).get_center())
	for i in 10: await process_frame
	expect(current_scene.name == "lobby", "EndUI CONTINUE -> lobby (got %s)" % current_scene.name)
	print("INPUT TEST 2: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
