extends SceneTree
# G15 real-input test (optionally Arabic/RTL): lobby -> MODE -> Team Deathmatch -> popup shows the mode
# (not a map) and the map is random -> Start -> RoomUI (seats fill, countdown, back locked 2 s) ->
# Loading_NGUI holds the map art until the world is built and warmed up -> match with the room's bots.
# Screenshots go to the folder given as a user arg ending in "/" (e.g. -- ar log/QA_G15/).
var fails := 0
var out_dir := ""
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
func shot(name: String) -> void:
	if out_dir == "": return
	await process_frame
	root.get_texture().get_image().save_png(out_dir + name)
	print("  shot ", out_dir + name)
## share of sampled pixels that are the Godot default grey clear colour or near-white
func blank_share() -> float:
	var img := root.get_texture().get_image()
	var n := 0; var bad := 0
	for y in range(8, img.get_height(), img.get_height() / 12):
		for x in range(8, img.get_width(), img.get_width() / 16):
			var c := img.get_pixel(x, y); n += 1
			if (absf(c.r - 0.3) < 0.03 and absf(c.g - 0.3) < 0.03 and absf(c.b - 0.3) < 0.03) or (c.r > 0.92 and c.g > 0.92 and c.b > 0.92): bad += 1
	return float(bad) / n
func _init():
	await process_frame
	for a in OS.get_cmdline_user_args(): if a.ends_with("/"): out_dir = a
	if out_dir != "" and not out_dir.begins_with("/"): out_dir = ProjectSettings.globalize_path("res://" + out_dir)
	if out_dir != "": DirAccess.make_dir_recursive_absolute(out_dir)
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var headless := DisplayServer.get_name() == "headless"
	var user_state = load("res://tools/test_state.gd").new(self)   # AGENTS: leave the caller's save as found
	var prof = root.get_node("Profile"); var game = root.get_node("Game")
	prof.reset()
	game.settings.map = "Map010_Net"
	change_scene_to_file("res://game/ui/screens/lobby.tscn")
	for i in 10: await process_frame
	await tap("Button_Mode")
	await tap("Button_DeathMatch")
	var v = current_scene.view
	expect(v.node(v.find_path("MapPopPanel")).visible, "Team Deathmatch -> popup")
	var lab: String = v.widgets[v.find_path("Middle_Task/Label_Middle_MapName")].text
	expect(lab == "TEAM DEATHMATCH", "popup names the mode, not a map (%s)" % lab)
	var img = v.widgets[v.find_path("Middle_Task/Image_Middle_MapImg")]
	expect(img.texture.region == v.sprite_tex("MapUI", "4V4-mssm").region, "popup shows the PlayModeConfig icon 4V4-mssm")
	var m0: String = current_scene._cur_map().id
	await tap("Middle_Task/Image_Middle_MapImg")
	expect(current_scene._cur_map().id == m0, "tapping the picture no longer changes the map")
	# MiscData.RandomSelectMap: each mode draws from its own list
	var seen := {}
	for i in 80:
		current_scene._on_click("Button_DeathMatch", "SubMap/Button_DeathMatch")
		seen[current_scene._cur_map().id] = true
	expect(seen.size() == 6, "random TDM map covers all 6 maps (%s)" % ", ".join(seen.keys()))
	await shot("prematch_popup.png")
	# --- RoomUI ---
	var room_cls = load("res://game/ui/screens/room.gd")
	room_cls.seconds = 4.0
	await tap("MapPopPanel/Bottom_Task/Button_OK")
	for i in 4: await process_frame
	expect(current_scene.name == "room", "Start -> room (got %s)" % current_scene.name)
	var r = current_scene
	var rv = r.view
	expect(rv.widgets[rv.find_path("Label - PlayModeName")].text == "TEAM DEATHMATCH", "room shows the mode name")
	var me: String = rv.find_path("Blue Team/Item 1/RoomDataItem")
	expect(rv.widgets[me + "/Label - name"].text == prof.player_name and rv.node(me + "/Label - name").visible, "player sits in the first blue seat")
	expect(rv.widgets[me + "/Label - desc"].text == "LV %d" % prof.level, "seat shows LV n")
	expect(rv.widgets[me + "/BgStatus"].texture.region == rv.sprite_tex("RoomUI", "L1").region, "own seat uses L1")
	expect(r.joined_count() < 8, "bots still joining at the start (%d/8)" % r.joined_count())
	expect(rv.widgets[rv.find_path("Label - Wait")].text.begins_with("Start in"), "countdown label")
	await shot("room_joining.png")
	r.on_back()
	await process_frame
	expect(current_scene == r, "back is locked for the first 2 s")
	var t := 0
	while current_scene == r and r.joined_count() < 8 and t < 2000: await process_frame; t += 1
	expect(r.joined_count() == 8, "all 8 seats filled before the start")
	var red: String = rv.find_path("Red Team/Item 2/RoomDataItem")
	expect(rv.widgets[red + "/BgStatus"].texture.region == rv.sprite_tex("RoomUI", "H2").region, "other red seat uses H2")
	if current_scene == r: await shot("room_full.png")
	var roster: Array = game.get_meta("roster", []).duplicate()
	expect(roster.size() == 7, "room roster: 7 bots")
	# --- Loading_NGUI held until the world is ready ---
	t = 0
	while current_scene == r and t < 3000: await process_frame; t += 1
	expect(current_scene and current_scene.name == "loading", "room countdown -> loading")
	var ld = current_scene
	var shot_l := false
	var worst := 0.0
	var music_early := false
	t = 0
	while current_scene == ld and t < 3000:
		await process_frame; t += 1
		if not headless: worst = maxf(worst, blank_share())
		if not shot_l and t > 10: shot_l = true; await shot("loading_art.png")
		var held = get_root().get_node_or_null("Match")
		if held and held != current_scene and held.music and held.music.playing: music_early = true
	expect(current_scene and current_scene.name == "Match", "loading -> match")
	var m = current_scene
	expect(not music_early, "battle music stays off while the loading art is up")
	expect(m.music.stream == null or m.music.playing, "battle music starts at the reveal")
	expect(m.get_viewport().get_camera_3d() != null, "a camera is current when the world is revealed")
	var bots: Array = get_nodes_in_group("actors").filter(func(a): return a != m.player)
	var names := bots.map(func(a): return a.display_name)
	var want := roster.map(func(x): return x.name)
	expect(bots.size() == 7, "the match has the room's 7 bots")
	expect(want.all(func(n): return names.any(func(x): return str(x).contains(n))), "bot names match the room (%s)" % ", ".join(names))
	for i in 50:
		await process_frame
		if not headless: worst = maxf(worst, blank_share())
	if not headless: expect(worst < 0.25, "no grey/white blank frame during loading or reveal (worst %.2f)" % worst)
	await shot("match_reveal.png")
	room_cls.seconds = room_cls.ROOM_SECONDS
	if current_scene and current_scene.name == "Match": current_scene.queue_free()
	user_state.restore()
	print("PREMATCH TEST: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
