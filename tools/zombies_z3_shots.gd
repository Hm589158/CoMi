extends SceneTree
## G25 Zombies Z3 screenshots (Vulkan, phone resolution), in the Extended edition, Map011:
##   xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 \
##     --script tools/zombies_z3_shots.gd -- ar log/QA_xx/
## 1 lineup: walker, sprinter, exploder, brute and the boss side by side   2 exploder priming next
## to the player   3 its blast   4 the boss rising (a wide hole) with the HUD bar   5 the boss's
## charge   6 a mixed horde of round 12   7 (Z3e) the round's last two marked on the HUD
## 8 (Z3e) a headshot kill: the head pops in green goo
var game
var prof
var out := "log/QA_zombies_z3/"
var m
var zm
var p

func shot(name: String) -> void:
	for i in 3: await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + name + ".png")
	print("SHOT ", out + name + ".png")

func floor_at(x: float, z: float) -> Vector3:
	var space = p.get_world_3d().direct_space_state
	var from := Vector3(x, 10006.0, z)
	var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 14.0, 1))
	return hit.position if not hit.is_empty() else Vector3(x, 9997.97, z)

func put(kind: String, x: float, z: float, risen := true):
	var zo = zm._pool.pop_back()
	zo.apply_kind(kind, zm.round_no, zm.round_hp(zm.round_no), zm.round_damage(zm.round_no), 0.0)
	var pos := floor_at(x, z)
	var to: Vector3 = p.global_position - pos
	zo.spawn_at(Transform3D(Basis(Vector3.UP, atan2(-to.x, -to.z)), pos))
	if risen: zo.rising = 0.0
	else: zm.open_hole(pos, zo.size)
	return zo

func clear_all() -> void:
	for z in zm.zombies:
		z.set_physics_process(true)
		if z.alive:
			z.blown = true
			z.take_damage(z.hp + 1.0, null, false, "test")
	await create_timer(0.1).timeout
	for z in zm.zombies:
		if not z.alive: zm.recycle(z)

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
	game.settings.map = "Map011_Net"; game.settings.mode = "Zombies"
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	m = current_scene
	zm = m.zombies
	p = m.player
	p.invuln = 9999.0
	zm.state = zm.BREAK; zm.state_t = 99999.0
	zm.round_no = 12
	var pc = p.get_node("Controller")
	await create_timer(2.8).timeout   # past the opening banner
	# ---- 1 the lineup, in the pool hall's west half, seen from the east
	p.global_position = floor_at(0.0, 9.0) + Vector3.UP * 0.1
	pc.yaw = PI * 0.5   # facing west, along the ring
	pc.pitch = -0.08
	var line := []
	var kinds := ["walker", "sprinter", "exploder", "boss", "brute"]
	var zs := [0.5, 3.8, 7.0, 13.0, 17.0]   # the player's back hides the middle of the view
	for i in kinds.size():
		var z = put(kinds[i], -15.5, zs[i])
		z.set_physics_process(false)
		line.append(z)
	await create_timer(0.6).timeout
	await shot("1_lineup")
	await clear_all()
	# ---- 2 / 3 an exploder priming next to the player, its blast
	p.global_position = floor_at(-13.0, 12.0) + Vector3.UP * 0.1
	pc.yaw = 1.57
	pc.pitch = -0.12
	await create_timer(0.3).timeout
	var ex = put("exploder", -18.0, 12.0)
	var t := 0.0
	while ex._prime < 0.0 and t < 4.0:
		await physics_frame; t += 1.0 / 60.0
	await create_timer(0.45).timeout
	await shot("2_exploder_priming")
	while not ex.blown and t < 6.0:
		await physics_frame; t += 1.0 / 60.0
	await create_timer(0.12).timeout
	await shot("3_exploder_blast")
	await create_timer(1.0).timeout
	await clear_all()
	# ---- 4 the boss rising out of its hole, the HUD bar
	p.global_position = floor_at(-6.0, 14.0) + Vector3.UP * 0.1
	pc.yaw = 1.0
	pc.pitch = -0.1
	await create_timer(0.3).timeout
	var boss = put("boss", -17.0, 6.0, false)
	zm.announce.emit(zm.KINDS.BOSS_NAME, "HAS RISEN")
	await create_timer(1.1).timeout
	await shot("4_boss_rising")
	await create_timer(1.0).timeout
	# ---- 5 its charge
	boss.global_position = floor_at(-17.0, 6.0)
	boss._charge_cool = 0.0
	t = 0.0
	while boss._charge != 2 and t < 4.0:
		await physics_frame; t += 1.0 / 60.0
	await create_timer(0.25).timeout
	await shot("5_boss_charge")
	await create_timer(1.5).timeout
	await clear_all()
	# ---- 6 a round 12 horde
	p.global_position = floor_at(0.0, 16.0) + Vector3.UP * 0.1
	pc.yaw = 0.0
	pc.pitch = 0.0
	zm.state = zm.ACTIVE
	zm.to_spawn = 40
	for i in 18:
		zm._spawn_one()
	await create_timer(3.2).timeout
	await shot("6_horde_r12")
	await clear_all()
	# ---- 7 (Z3e) the round's last two, marked: one ahead, one behind the camera
	p.global_position = floor_at(0.0, 12.0) + Vector3.UP * 0.1
	pc.yaw = 0.0
	pc.pitch = -0.05
	zm.state = zm.ACTIVE
	zm.to_spawn = 0
	var la = put("walker", -4.0, -6.0)
	var lb = put("walker", 6.0, 26.0)
	for z in [la, lb]: z.set_physics_process(false)
	zm._last_t = zm.LAST_MARK + 1.0
	await create_timer(0.4).timeout
	await shot("7_last_marked")
	zm.to_spawn = 99                # the round goes on (no "survived" banner over shot 8)
	await clear_all()
	# ---- 8 (Z3e) a headshot kill: the head pops in green goo
	var hz = put("walker", 2.2, 6.5)
	hz.set_physics_process(false)
	await create_timer(0.3).timeout
	hz.take_damage(hz.hp + 1.0, p, true, "weapon_002")
	await create_timer(0.12).timeout
	await shot("8_headshot_pop")
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	quit()
