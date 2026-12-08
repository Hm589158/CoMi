extends SceneTree
## Vulkan: readable native panels and actual hit-marker fade pixels at Android sizes, in RTL.
var failures := 0
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1
func settle() -> void:
	for i in 5: await process_frame
	await RenderingServer.frame_post_draw
func energy(a: Image, b: Image, area: Rect2i) -> float:
	var total := 0.0
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var p := a.get_pixel(x,y); var q := b.get_pixel(x,y)
			total += absf(p.r-q.r) + absf(p.g-q.g) + absf(p.b-q.b)
	return total
func _init() -> void:
	await process_frame
	var game = root.get_node("Game")
	var saved: Dictionary = game.settings.duplicate(true)
	var mouse := Input.mouse_mode
	var locale := TranslationServer.get_locale()
	var arabic := Translation.new(); arabic.locale = "ar"
	TranslationServer.add_translation(arabic); TranslationServer.set_locale("ar")
	check(root.is_layout_rtl(), "Arabic RTL host is exercised")
	game.settings.map = "Map010_Net"; game.settings.mode = "Team Deathmatch"
	game.settings.avatar = "epuip_002"; game.settings.loadout = ["weapon_001"]
	game.settings.bots_per_team = 2; game.settings.kill_limit = 999
	change_scene_to_file("res://game/match.tscn"); await scene_changed
	for i in 6: await physics_frame
	var m = current_scene
	m.set_process(false)
	for a in get_nodes_in_group("actors"):
		a.set_physics_process(false); a.get_node("Controller").set_physics_process(false)
	var hud = m.hud
	hud.set_process(false); hud.damage_numbers.set_process(false)
	hud._touch = true
	for key in ["joy_root", "btn_fire", "btn_jump"]: hud.view.show_node(hud.p[key], true)
	var player = m.player
	var enemy = m.roster().filter(func(a): return a.team != player.team)[0]
	var old_name: String = enemy.display_name
	enemy.display_name = "A VERY LONG ENEMY NAME THAT MUST STAY INSIDE THE KILL FEED"
	for i in 8: hud.kill_feed(player, enemy, "weapon_073", i == 7)
	enemy.display_name = old_name
	for row in hud.feed.get_children(): row.get_child(0).paused = true
	player.kills = 7; player.deaths = 3
	var out := OS.get_cmdline_user_args()
	for dims in [Vector2i(960,540), Vector2i(1280,960), Vector2i(2576,1189)]:
		root.size = dims; await settle()
		hud._process(0.0); await settle()
		var k := NGUIView.ui_scale(root)
		var vis := root.get_visible_rect()
		check(vis.encloses(hud.feed.get_global_rect()), "%s feed stays inside viewport" % dims)
		check(hud.feed.get_child_count() == 5, "%s burst feed stays bounded" % dims)
		for row in hud.feed.get_children():
			check(vis.encloses(row.get_global_rect()), "%s long feed row stays inside viewport" % dims)
			check(row.get_theme_font_size("font_size") == maxi(1, roundi(17.0*k)), "%s feed text resizes with HUD" % dims)
			check(row.clip_text and row.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS, "%s long names use ellipsis" % dims)
		Input.action_press("scoreboard"); hud._update_board(); await settle()
		check(vis.encloses(hud.board.get_global_rect()), "%s scoreboard stays centred and onscreen" % dims)
		check(is_equal_approx(hud.board.scale.x,k), "%s scoreboard matches NGUI scale" % dims)
		if dims.x == 2576 and not out.is_empty():
			root.get_texture().get_image().save_png(out[0].path_join("live_scoreboard_2576_ar.png"))
		Input.action_release("scoreboard"); hud._update_board()
		hud.hit_fx.t = hud.hit_fx.LIFE; hud._dmg_dirs.clear()
		hud._hit_t = 0.0; hud.overlay.queue_redraw(); await settle()
		var off := root.get_texture().get_image()
		var c: Vector2 = hud.overlay.size * 0.5
		var xf := root.get_final_transform()
		var area := Rect2i(Rect2(xf * (c - Vector2.ONE*30.0*k), xf.basis_xform(Vector2.ONE*60.0*k))).intersection(Rect2i(Vector2i.ZERO,off.get_size()))
		hud._hit_head = false; hud._hit_t = 0.18
		hud.overlay.queue_redraw(); await settle()
		var strong := root.get_texture().get_image()
		hud._hit_t = 0.045; hud.overlay.queue_redraw(); await settle()
		var weak := root.get_texture().get_image()
		var high := energy(strong, off, area); var low := energy(weak, off, area)
		check(high > 20.0 and low > 0.0 and high > low * 1.8, "%s marker pixels fade instead of disappearing abruptly (%.1f/%.1f)" % [dims,high,low])
		if dims.x == 2576 and not out.is_empty():
			hud._hit_t = 0.18; hud._hit_head = true
			player.invuln = 0.0; player.take_damage(1.0, enemy, false, "weapon_001")
			hud._process(0.0); await settle()
			root.get_texture().get_image().save_png(out[0].path_join("combat_feedback_2576_ar.png"))
	Input.action_release("scoreboard")
	m.queue_free(); await process_frame
	game.settings = saved; Input.mouse_mode = mouse
	TranslationServer.set_locale(locale); TranslationServer.remove_translation(arabic)
	print("HUD COMBAT RENDER: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL",failures])
	quit(1 if failures else 0)
