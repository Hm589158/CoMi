extends SceneTree
## G10 Drop the Bomb screenshots (Vulkan, real match scene): guide, bomb at its base, carried bomb,
## countdown and explosions at the enemy base, shield wait.
## xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 --script tools/bomb_shots.gd -- ar log/QA_G10/

func _init() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	if args.has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var out: String = args[args.size() - 1]
	DirAccess.make_dir_recursive_absolute(out)
	var game = root.get_node("Game")
	var prof = root.get_node("Profile")
	var saved := FileAccess.get_file_as_bytes("user://player.cfg") if FileAccess.file_exists("user://player.cfg") else PackedByteArray()
	# lobby: the mode unlocks at level 6 (PlayModeConfig); the map panel of the first arena
	prof.level = maxi(prof.level, 6)
	change_scene_to_file("res://game/ui/screens/lobby.tscn")
	await scene_changed
	for i in 10: await process_frame
	var lobby = current_scene
	lobby._on_click("Button_DropBomb", lobby.view.find_path("Button_DropBomb"))
	for i in 10: await process_frame
	await _shot(out + "lobby_bomb_map.png")
	prof.bomb_guide_times = 1
	game.settings.map = "Map015_Net_ModeBOMB"
	game.settings.mode = "Drop the Bomb"
	game.settings.bots_per_team = 4
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	var m = current_scene
	var b = m.bomb
	var p = m.player
	var pc = p.get_node("Controller")
	var bots := get_nodes_in_group("actors").filter(func(a): return a != p)
	for a in bots:
		var c = a.get_node_or_null("Controller")
		if c: c.set_physics_process(false)
		a.set_physics_process(false)
	for i in 150: await process_frame
	await _shot(out + "bomb_guide.png")
	m.hud._on_bomb_guide_click("Image Button", "")
	# bots out of the way: frozen in their spawns
	for a in bots:
		a.global_position = m.spawns[a.team][randi() % m.spawns[a.team].size()].global_position
	p.invuln = 9999.0
	# 1. the bomb at its base, beam on
	var floor_c: Vector3 = b.born.global_position - Vector3.UP * 2.07
	await _look(p, pc, floor_c + Vector3(7, 0, 3), b.born.global_position)
	await _shot(out + "bomb_idle.png")
	# 2. carried: open, its effect on, floating beside the player
	p.global_position = floor_c
	for i in 150: await physics_frame
	await _look(p, pc, p.global_position, p.global_position + Vector3(-10, 0, 0))
	pc.yaw += 0.6
	for i in 10: await process_frame
	await _shot(out + "bomb_carried.png")
	# an enemy in range gets shot
	var e = get_nodes_in_group("actors").filter(func(x): return x.team != p.team)[0]
	e.global_position = p.global_position + (-p.global_basis.z) * 12.0
	for i in 40: await physics_frame
	await _shot(out + "bomb_shooting.png")
	e.global_position = m.spawns[e.team][0].global_position
	# 3. into the enemy base: countdown, then explosions
	var base: Node3D = b.base_of(1 - p.team)
	var away: Vector3 = (base.global_position - b.born.global_position).normalized()
	p.global_position = base.global_position - away * 6.0 - Vector3.UP
	await _look(p, pc, p.global_position, base.global_position)
	p.global_position = base.global_position - Vector3.UP
	for i in 12: await physics_frame
	await _shot(out + "bomb_countdown.png")
	for i in 70: await physics_frame
	await _shot(out + "bomb_explosions.png")
	# 4. back at its base behind the shield, the wait panel counting down
	for i in 120: await physics_frame
	await _look(p, pc, floor_c + Vector3(7, 0, 3), b.born.global_position)
	await _shot(out + "bomb_shield_wait.png")
	if saved.is_empty(): DirAccess.remove_absolute(ProjectSettings.globalize_path("user://player.cfg"))
	else:
		var f := FileAccess.open("user://player.cfg", FileAccess.WRITE); f.store_buffer(saved); f.close()
	quit()

func _look(p, pc, at: Vector3, target: Vector3) -> void:
	p.global_position = at
	var d := (target - (at + Vector3.UP * 1.6)).normalized()
	pc.yaw = atan2(-d.x, -d.z)
	pc.pitch = clampf(asin(d.y), -0.6, 0.4)
	for i in 20: await physics_frame

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved ", path)
