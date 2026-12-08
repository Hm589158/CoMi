extends SceneTree
## Graphical integration: native settings input, persisted economy, real combat damage,
## projected text pixels, animation, pause, rejected hits, overkill and lifetime limits.
var failures := 0
var backups := {}
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1
func settle() -> void:
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
func tap_native(item: Control) -> void:
	var point := root.get_final_transform() * item.get_global_rect().get_center()
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT; event.pressed = true
	event.position = point; event.global_position = point
	Input.parse_input_event(event)
	await process_frame
	var release := event.duplicate()
	release.pressed = false
	Input.parse_input_event(release)
	await settle()
func difference(a: Image, b: Image, area: Rect2) -> int:
	var r := Rect2i(area.grow(3)).intersection(Rect2i(Vector2i.ZERO, a.get_size()))
	var count := 0
	for y in range(r.position.y, r.end.y, 2):
		for x in range(r.position.x, r.end.x, 2):
			var p := a.get_pixel(x, y); var q := b.get_pixel(x, y)
			if absf(p.r-q.r)+absf(p.g-q.g)+absf(p.b-q.b) > 0.10: count += 1
	return count
func rect_in_pixels(item: Control) -> Rect2:
	var xf := root.get_final_transform() * item.get_global_transform_with_canvas()
	return Rect2(xf * Vector2.ZERO, xf.basis_xform(item.size)).abs()
func finish() -> void:
	for path in backups:
		if backups[path] == null: DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		else:
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_buffer(backups[path])
	print("FEATURES G4.7: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
func _init() -> void:
	await process_frame
	for path in ["user://player.cfg", "user://profile.cfg"]:
		backups[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null
	var profile = root.get_node("Profile")
	var game = root.get_node("Game")
	profile.reset()
	TranslationServer.set_locale("ar")
	root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var args := OS.get_cmdline_user_args()
	DisplayServer.window_set_size(Vector2i(2772, 1280) if args.has("--wide") else Vector2i(1536, 709))
	var output: String = args[0] if args.size() > 0 and not args[0].begins_with("--") else ""
	change_scene_to_file("res://game/ui/screens/options.tscn")
	await scene_changed
	await settle()
	var toggle: CheckButton = current_scene._developer_toggle
	check(not toggle.button_pressed and not profile.developer_mode, "developer mode defaults OFF on normal profile")
	await tap_native(toggle)
	check(profile.developer_mode and toggle.button_pressed, "actual settings tap enables developer mode under RTL")
	check(profile.gold >= 1000000000 and profile.crystal >= 1000000000 and profile.obsidian >= 1000000000, "developer mode grants gold, gems and obsidian")
	check(profile.level == profile.max_player_level() and profile.level == 31, "developer level comes from highest supported progression entry")
	check(profile.exp_to_next() == 0 and is_equal_approx(profile.exp_fraction(), 1.0), "max level experience bar is valid")
	if output != "": root.get_texture().get_image().save_png(output + "/developer_mode.png")
	check(profile.buy("weapon_006") == "" and profile.buy("epuip_003") == "", "developer can purchase level-gated weapon and armor")
	check(profile.gold >= 1000000000, "developer balance replenishes after purchase")
	profile.gold = 0; profile.crystal = 0; profile.level = 1; profile.developer_mode = false
	profile.load_data()
	check(profile.developer_mode and profile.level == 31 and profile.gold >= 1000000000, "developer flag and boosted balances survive profile reload")
	await tap_native(toggle)
	check(not profile.developer_mode and not toggle.button_pressed, "actual settings tap disables developer mode")
	check(profile.owned("weapon_006") and profile.owned("epuip_003") and profile.level == 31, "disabling keeps purchases and progress")
	var before: int = profile.gold
	var hmg: int = profile.price("weapon_008", 0)[0]
	check(profile.buy("weapon_008") == "" and profile.gold == before - hmg, "disabled mode stops automatic balance refill")
	profile.load_data()
	check(not profile.developer_mode, "disabled mode persists after reload")
	# Start a real match with real HUD and actor signals. Stop AI only to make
	# screenshots and damage/lifetime assertions deterministic.
	profile.reset()
	game.settings.map = "Map010_Net"; game.settings.bots_per_team = 1
	game.settings.kill_limit = 999; game.settings.time_limit = 300
	game.settings.weapon = "weapon_001"; game.settings.secondary = "weapon_002"
	game.settings.avatar = "epuip_002"; game.settings.loadout = []
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 4: await physics_frame
	await settle()
	var m = current_scene
	var player = m.player
	var enemy
	for actor in get_nodes_in_group("actors"):
		actor.set_physics_process(false)
		actor.get_node("Controller").set_physics_process(false)
		actor.invuln = 0.0
		if actor.team != player.team: enemy = actor
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var placed := false
	for direction in [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK, Vector3.LEFT]:
		for distance in [4.0, 6.0, 9.0]:
			var probe: Vector3 = player.global_position + direction * distance
			var floor_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(probe + Vector3.UP * 4.0, probe + Vector3.DOWN * 10.0, 1))
			if floor_hit.is_empty(): continue
			var point: Vector3 = floor_hit.position + Vector3.UP * 0.05
			var sight := space.intersect_ray(PhysicsRayQueryParameters3D.create(player.eye(), point + Vector3.UP * 0.8, 1))
			if not sight.is_empty(): continue
			enemy.global_position = point; placed = true; break
		if placed: break
	check(placed, "real map contains a visible target placement")
	if not placed: finish(); return
	var cam: Camera3D = player.get_node("Controller").cam
	var backwards: Vector3 = (player.global_position - enemy.global_position).normalized()
	cam.look_at_from_position(player.global_position + backwards * 4.0 + Vector3.UP * 2.5, enemy.global_position + Vector3.UP * 0.8)
	cam.current = true
	var numbers: Control = m.hud.damage_numbers
	numbers.set_process(false)
	for i in 3: await physics_frame
	enemy.hp = 200.0; enemy.shield = 15.0
	var origin: Vector3 = player.eye()
	var direction: Vector3 = (enemy.global_position + Vector3.UP * 0.75 - origin).normalized()
	player.weapon._hitscan(origin, direction, 25.0)
	check(numbers.entries.size() == 1, "real hitscan damage spawns a floating number")
	if numbers.entries.is_empty(): finish(); return
	check(numbers.entries[0].label.text == "25" and is_equal_approx(enemy.hp, 190.0), "number includes actual shield and health damage")
	var body: Label = numbers.entries[0].label
	var initial_y := body.position.y
	numbers._process(0.12)
	check(body.position.y < initial_y and body.scale.x < 1.35, "number floats upward and pop scale settles")
	enemy.take_damage(54.0, player, true, player.weapon_id)
	check(numbers.entries.size() == 2 and numbers.entries[1].label.text == "54!", "headshot receives distinct text")
	check(numbers.entries[1].label.get_theme_color("font_color").g < 0.8, "headshot receives gold highlight")
	await settle()
	var bounds := rect_in_pixels(body).merge(rect_in_pixels(numbers.entries[1].label))
	var shown := root.get_texture().get_image()
	if output != "": shown.save_png(output + "/damage_numbers.png")
	numbers.visible = false
	await settle()
	var hidden := root.get_texture().get_image()
	check(difference(shown, hidden, bounds) > 20, "floating numbers produce actual visible pixels in the game")
	numbers.visible = true
	var count: int = numbers.entries.size()
	player.weapon._hitscan(origin, Vector3.UP, 25.0)
	check(numbers.entries.size() == count, "missed hitscan produces no damage feedback")
	numbers.spawn(50.0, cam.global_position + cam.global_basis.z * 2.0, false)
	check(numbers.entries.size() == count, "hits behind camera do not create misplaced numbers")
	var screen_before := body.position
	cam.global_position += cam.global_basis.x * 0.4
	numbers._process(0.0)
	check(body.position.distance_to(screen_before) > 1.0, "number projection follows camera movement")
	cam.global_position -= cam.global_basis.x * 0.4
	numbers._process(0.0)
	enemy.invuln = 1.0
	enemy.take_damage(100.0, player, false, player.weapon_id)
	check(numbers.entries.size() == count, "invulnerable enemy produces no false damage feedback")
	enemy.invuln = 0.0
	var ally = load("res://game/core/actor.gd").new()
	m.add_child(ally)
	ally.setup(player.team, "QA Ally", "epuip_002", "weapon_002", m)
	ally.set_physics_process(false)
	player.take_damage(100.0, ally, false, player.weapon_id)
	check(numbers.entries.size() == count, "friendly fire produces no damage numbers")
	ally.queue_free()
	var age: float = numbers.entries[0].age
	paused = true
	numbers._process(1.0)
	check(numbers.entries[0].age == age, "pause freezes number animation")
	paused = false
	enemy.hp = 20.0; enemy.shield = 0.0
	enemy.take_damage(1000.0, player, false, player.weapon_id)
	check(numbers.entries.back().label.text == "20" and not enemy.alive, "killing hit reports actual remaining damage, not overkill")
	for i in 80: numbers.spawn(10, enemy.global_position + Vector3.UP, false)
	check(numbers.entries.size() <= 32, "rapid damage feedback remains bounded")
	numbers._process(0.75)
	check(numbers.entries[0].label.modulate.a > 0.0 and numbers.entries[0].label.modulate.a < 0.5, "numbers fade before expiry")
	numbers._process(0.25)
	await process_frame
	check(numbers.entries.is_empty() and numbers.get_child_count() == 0, "expired numbers are freed")
	numbers.spawn(10, player.global_position + Vector3.UP, false)
	m.hud.show_end(false)
	check(numbers.entries.is_empty(), "match end clears pending damage numbers")
	finish()
