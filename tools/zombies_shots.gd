extends SceneTree
## G25 Zombies screenshots (Vulkan, phone resolution), in the Extended edition:
##   xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 \
##     --script tools/zombies_shots.gd -- ar log/QA_xx/
## Map011 Spaceport. 1 horde: zombies coming at the player   2 barrier: the buy prompt at the west
## wing door   3 close: zombies at arm's length   4 lobby: the ZOMBIES card   5 game over   6 the run
## report   7 holes: zombies climbing out of the floor   8 the holes fading after they are out
var game
var prof
var out := "log/QA_zombies/"

func shot(name: String) -> void:
	for i in 3: await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + name + ".png")
	print("SHOT ", out + name + ".png")

func _init() -> void:
	await process_frame
	for a in OS.get_cmdline_user_args():
		if a.ends_with("/"): out = a
	DirAccess.make_dir_recursive_absolute(out)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	load("res://game/core/edition.gd").force(1)
	prof.level = 12
	# ---- lobby card
	game.set_meta("open_submap", true)
	game.goto("lobby")
	await create_timer(1.5).timeout
	await shot("4_lobby")
	# ---- match
	game.settings.map = "Map011_Net"; game.settings.mode = "Zombies"
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	var m = current_scene
	var zm = m.zombies
	var p = m.player
	p.invuln = 9999.0
	var pc = p.get_node("Controller")
	p.global_position = Vector3(-13.0, 9998.1, 9.0)
	pc.yaw = 1.79   # facing the pool hall's west wall: zombies rise from the ring round the glass
	await create_timer(1.0).timeout
	# ---- spawn holes: two zombies climbing out in front of the player
	pc.pitch = -0.35   # looking down at the holes
	await create_timer(0.3).timeout
	for spot in [Vector3(-21.5, 9997.97, 6.0), Vector3(-18.0, 9997.97, 14.0)]:
		var z = zm._pool.pop_back()
		z.max_hp = 150.0
		var to: Vector3 = p.global_position - spot
		z.spawn_at(Transform3D(Basis(Vector3.UP, atan2(-to.x, -to.z)), spot))
		zm.open_hole(spot)
	await create_timer(0.35).timeout
	await shot("7_spawn_holes")
	await create_timer(2.6).timeout
	await shot("8_holes_fading")
	pc.pitch = 0.0
	p.global_position = Vector3(0.0, 9998.1, 16.0)
	pc.yaw = 0.0   # facing north, across the pool hall
	await create_timer(1.0).timeout
	zm._spawn_t = 0.0
	# let a crowd gather
	for z in zm._pool.duplicate():
		if zm.to_spawn <= 0: break
		zm._spawn_one()
	await create_timer(5.0).timeout
	await shot("1_horde")
	for z in zm.zombies:
		if z.alive and z.global_position.distance_to(p.global_position) > 6.0:
			var dir: Vector3 = (z.global_position - p.global_position).normalized()
			z.global_position = p.global_position + Vector3(dir.x, 0, dir.z) * randf_range(2.5, 5.0)
	await create_timer(0.8).timeout
	await shot("3_close")
	# ---- barrier with the buy prompt
	for z in zm.zombies:
		if z.alive: z.take_damage(99999.0, p, randf() < 0.5, "weapon_002")
	zm.points = 1340
	p.global_position = Vector3(-29.6, 10000.0, 0.6)
	pc.yaw = PI * 0.5 + 0.3   # facing west; the controller writes its yaw into the actor every frame
	await create_timer(2.6).timeout   # past the round banner
	await shot("2_barrier")
	# ---- game over -> report
	p.invuln = 0.0
	p.take_damage(999999.0, null, false, "zombie")
	await create_timer(1.5).timeout
	await shot("5_game_over")
	await create_timer(3.5).timeout
	await create_timer(1.0).timeout
	await shot("6_end")
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	quit()
