extends SceneTree
## Exercise real HUD handlers, pause/focus lifecycle, audio routing and label fitting.
class CountingView extends "res://game/ui/ngui_view.gd":
	var fits := 0
	func _fit_label(label: Label) -> void:
		fits += 1
		super._fit_label(label)

var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func press(hud, index: int, pos: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index; event.position = pos; event.pressed = true
	hud._input(event)

func drag(hud, index: int, pos: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index; event.position = pos; event.relative = Vector2(40, 20)
	hud._input(event)

func _init() -> void:
	await process_frame
	var game = root.get_node("Game")
	var settings_before: Dictionary = game.settings.duplicate(true)
	game.settings.map = "Map010_Net"; game.settings.mode = "Team Deathmatch"
	game.settings.avatar = "epuip_002"
	game.settings.bots_per_team = 1; game.settings.kill_limit = 999
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 10: await physics_frame
	var match_node = current_scene
	for actor in get_nodes_in_group("actors"):
		actor.set_physics_process(false)
		actor.get_node("Controller").set_physics_process(false)
	var hud = match_node.hud
	hud._touch = true
	for key in ["btn_fire", "joy_root"]: hud.view.show_node(hud.p[key], true)
	var fire_pos: Vector2 = hud._btn_rect("btn_fire").get_center()
	press(hud, 1, fire_pos)
	check(hud.fire_held, "touch starts firing")
	var pad: Control = hud.view.nodes[hud.p.joy_root]
	press(hud, 2, pad.global_position)
	drag(hud, 2, pad.get_global_transform() * Vector2(30, 0))
	check(hud.joy.length() > 0.0, "touch joystick drives movement")
	hud._reload = true; hud._skill_taps.append(0)
	match_node.toggle_pause()
	check(not hud.fire_held and hud.joy == Vector2.ZERO and hud._touches.is_empty(), "pause releases held fire and movement even without touch-up")
	check(not hud.take_reload() and hud.take_skills().is_empty(), "pause clears queued reload and skill taps")
	hud.take_look()
	drag(hud, 1, fire_pos + Vector2(40, 20))
	check(hud.take_look() == Vector2.ZERO, "dragging while paused cannot queue camera movement")
	hud._hit_t = 0.18
	hud._process(0.1)
	check(is_equal_approx(hud._hit_t, 0.18), "pause preserves hit feedback lifetime")
	match_node.toggle_pause()
	check(not hud.fire_held and hud.joy == Vector2.ZERO, "resume requires a fresh gameplay gesture")
	press(hud, 3, fire_pos)
	check(hud.fire_held, "fresh fire gesture works after resume")
	match_node.on_app_paused()
	check(paused and not hud.fire_held, "application focus loss pauses and releases touch input")
	match_node.toggle_pause()
	# G7c-4 Sniper fires on release: discarding a held touch must also cancel charge.
	match_node.player.loadout_ids = ["weapon_073"]
	match_node.player.equip("weapon_073")
	var rifle = match_node.player.weapon
	rifle.tick(0.5, true)
	match_node.toggle_pause()
	check(not rifle.charging, "pause cancels a held Sniper charge")
	match_node.toggle_pause()
	check(not rifle.tick(0.0, false), "resume cannot fire from a discarded Sniper gesture")
	game.settings.music = false
	game.apply_audio()
	check(match_node.music.bus == "Music" and AudioServer.is_bus_mute(AudioServer.get_bus_index(match_node.music.bus)), "music setting mutes the match music bus")
	game.settings.music = true; game.apply_audio()
	var view := CountingView.new()
	root.add_child(view)
	view.load_json("res://game/ui/ngui/HudPopPanel.json")
	await process_frame
	var path := view.find_path("Top/Label_Hud_Timer")
	view.set_text(path, "01:23")
	var before := view.fits
	for i in 1000: view.set_text(path, "01:23")
	check(view.fits == before, "1000 unchanged HUD values require no additional font fitting")
	view.set_text(path, "01:24")
	check(view.fits == before + 1, "changed HUD value is fitted")
	var label: Label = view.widgets[path]
	label.set_meta("req_size", Vector2(30, 12))
	view.set_text(path, "01:24")
	check(view.fits == before + 2, "same text is refitted when available geometry changes")
	view.queue_free()
	match_node.queue_free()
	await process_frame
	game.settings = settings_before
	game.apply_audio()
	print("HUD INPUT POLISH: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
