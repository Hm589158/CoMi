extends SceneTree
# G6 real-input test (optionally Arabic/RTL): lobby -> MODE -> King of the Hill -> random map (G15) -> room -> loading -> KOH match.
# Saves screenshots to the folder given as a user arg ending in "/" (e.g. -- ar log/QA_G6/).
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
func _init():
	await process_frame
	for a in OS.get_cmdline_user_args(): if a.ends_with("/"): out_dir = a
	if out_dir != "": DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + out_dir) if not out_dir.begins_with("/") else out_dir)
	if out_dir != "" and not out_dir.begins_with("/"): out_dir = ProjectSettings.globalize_path("res://" + out_dir)
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var prof = root.get_node("Profile"); var game = root.get_node("Game")
	prof.reset()
	change_scene_to_file("res://game/ui/screens/lobby.tscn")
	for i in 10: await process_frame
	await tap("Button_Mode")
	var v = current_scene.view
	var lock: String = v.find_path("SubMap/Button_KingOfHill/Lock")
	expect(v.node(lock).visible, "KOH locked at level 1 (original UnlockLevel 3)")
	expect(v.widgets[v.find_path("SubMap/Button_KingOfHill/Lock/DisableLabel")].text == "Lv 3", "lock label shows Lv 3")
	await tap("Button_KingOfHill")
	expect(current_scene.get_children().any(func(c): return c is NPopup), "locked mode -> popup")
	for c in current_scene.get_children():
		if c is NPopup: c.queue_free()
	prof.level = 3
	current_scene._update_mode_locks()
	await process_frame
	expect(not v.node(lock).visible, "KOH unlocked at level 3 (no SOON)")
	await shot("koh_modes.png")
	await tap("Button_KingOfHill")
	expect(v.node(v.find_path("MapPopPanel")).visible, "KOH -> map confirm panel")
	var name0: String = v.widgets[v.find_path("Middle_Task/Label_Middle_MapName")].text
	expect(name0 == "KING OF THE HILL", "popup names the mode (MapUI_ForUser.ShowModeInfo) (%s)" % name0)
	var koh_ids: Array = game.KOH_MAPS.map(func(x): return x.id)
	expect(current_scene._cur_map().id in koh_ids, "random map from the KOH list (%s)" % current_scene._cur_map().id)
	current_scene._map_idx = 0   # pin Communications for the tower shots below
	load("res://game/ui/screens/room.gd").seconds = 2.0
	await shot("koh_confirm.png")
	await tap("MapPopPanel/Bottom_Task/Button_OK")
	var t := 0
	var loading_shot := false
	while (current_scene == null or current_scene.name != "Match") and t < 4000:
		if not loading_shot and current_scene and current_scene.name == "loading":
			loading_shot = true
			for i in 3: await process_frame
			await shot("koh_loading.png")
		await process_frame; t += 1
	expect(current_scene and current_scene.name == "Match" and current_scene.is_koh and game.settings.map == "Map010_Net_ModeKOH",
		"Start -> KOH match on Map010_Net_ModeKOH")
	if current_scene and current_scene.name == "Match":
		var m = current_scene
		for i in 30: await physics_frame
		# look at the tower from where the player stands on the hill
		var k = m.koh
		for a in get_nodes_in_group("actors"):
			a.invuln = 999.0
			if a != m.player:
				var c = a.get_node_or_null("Controller")
				if c: c.set_physics_process(false)
		m.player.global_position = k.center() + Vector3(7, 0.5, 6)
		var d: Vector3 = k.tower_beam_point() - m.player.eye()
		m.player.aim_yaw = atan2(-d.x, -d.z)
		m.player.aim_pitch = asin(clampf(d.normalized().y, -1, 1)) - 0.12
		var reds: Array = get_nodes_in_group("actors").filter(func(a): return a.team == 0)
		reds[0].global_position = k.center() + Vector3(-4, 0.5, 3)
		for i in 90: await physics_frame
		await shot("koh_hill.png")
		k.points = [40, 140]; k.last_status = -1
		k._tick_t = 4.9
		for i in 20: await physics_frame
		await shot("koh_hud.png")
		expect(m.hud.view.nodes[m.hud.view.find_path("TopCenterInfo_KOH")].visible, "KOH score panel visible in the match")
		for i in 120: await physics_frame
		await shot("koh_tower_state.png")
	load("res://game/ui/screens/room.gd").seconds = 10.0
	prof.reset()
	game.settings.mode = "Team Deathmatch"; game.settings.map = "Map010_Net"; game.save_profile()   # leave settings clean
	print("KOH LOBBY TEST: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
