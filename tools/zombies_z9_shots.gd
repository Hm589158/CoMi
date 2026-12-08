extends SceneTree
## G25 Zombies Z9 screenshots (Vulkan, phone resolution), Extended edition, Map011, solo:
##   xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 \
##     --script tools/zombies_z9_shots.gd -- ar log/QA_xx/
## 1 round 20: THE OVERLORD IS COMING   2 it rises   3 phase 1: bolts   4 phase 2: meteors
## 5 phase 3: the laser   6 phase 3: shockwave rings   7 slain: the run goes on   8 the next run: a
## slayer starts with 30000 points and every perk
var out := "log/QA_zombies_z9/"
var m
var zm
var p
var pc
var ov

func shot(name: String) -> void:
	for i in 3: await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + name + ".png")
	print("SHOT ", out + name + ".png")

func wait(t: float) -> void:
	await create_timer(t).timeout

## The camera on THE OVERLORD (it flies on its own: aim a few frames running).
func aim(frames := 6) -> void:
	for i in frames:
		var d: Vector3 = ov.chest() - (p.global_position + Vector3.UP * 1.6)
		pc.yaw = atan2(-d.x, -d.z) + 0.32   # (it to the right of the fighter, not behind him)
		pc.pitch = clampf(atan2(d.y, Vector2(d.x, d.z).length()) - 0.12, -1.2, 1.2)
		await process_frame

func shift_to(share: float) -> void:
	ov._end_act()
	ov.hp = ov.max_hp * share + 5.0
	ov.take_damage(10.0, p, false, "weapon_001")
	await wait(ov.SHIFT + 0.6)
	ov._next = 1e9
	ov._end_act()

func start(squad: int) -> void:
	var game = root.get_node("Game")
	var prof = root.get_node("Profile")
	game.settings.zombie_squad = squad
	game.settings.map = "Map011_Net"; game.settings.mode = "Zombies"
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	m = current_scene
	zm = m.zombies
	p = m.player
	pc = p.get_node("Controller")
	ov = zm.overlord
	p.invuln = 1e9

func _init() -> void:
	await process_frame
	seed(2020)
	for a in OS.get_cmdline_user_args():
		if a.ends_with("/"): out = a
	DirAccess.make_dir_recursive_absolute(out)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var prof = root.get_node("Profile")
	load("res://game/core/edition.gd").force(1)
	prof.level = 12
	prof.zombie_overlord = false
	await start(1)
	await wait(1.0)
	# ---- 1 round 20 starts: the banner
	zm.round_no = 19
	zm.state = zm.BREAK; zm.state_t = 0.0
	await wait(1.2)
	await shot("z9_1_round20_banner")
	zm.to_spawn = 0
	for z in zm.zombies:
		if z.alive and z != ov: z.take_damage(z.hp + 1.0, null, false, "test")
	# ---- 2 it rises
	zm._overlord_t = 0.01
	await wait(1.6)
	await aim()
	await shot("z9_2_rising")
	await wait(ov.RISE)
	ov._next = 1e9
	ov._end_act()
	await wait(0.8)
	# ---- 3 phase 1: bolts
	ov._start("bolts", p)
	await wait(0.42)
	await aim(3)
	await shot("z9_3_phase1_bolts")
	await wait(1.5)
	# ---- 4 phase 2: meteors on the player
	await shift_to(0.6)
	ov._start("meteors", p)
	await wait(0.9)
	await aim(3)
	pc.pitch -= 0.35   # (down to the marks round the player)
	await shot("z9_4_phase2_meteors")
	await wait(2.0)
	for z in zm.zombies:
		if z.alive and z != ov: z.take_damage(z.hp + 1.0, null, false, "test")
	# ---- 5 phase 3: the laser
	await shift_to(0.3)
	for z in zm.zombies:
		if z.alive and z != ov: z.take_damage(z.hp + 1.0, null, false, "test")
	ov._start("laser", p)
	await wait(ov.LASER_CHARGE + 0.7)
	await aim(3)
	await shot("z9_5_phase3_laser")
	await wait(ov.LASER_TIME)
	ov._end_act()
	await wait(0.5)
	# ---- 6 phase 3: shockwave rings
	ov._start("nova", p)
	await wait(1.1)
	await aim(3)
	pc.pitch -= 0.3
	await shot("z9_6_phase3_nova")
	await wait(3.0)
	# ---- 7 slain: the announcement, the run goes on
	ov._end_act()
	await aim()
	ov.hp = 10.0
	ov.take_damage(1000.0, p, false, "weapon_001")
	await wait(0.8)
	await shot("z9_7_slain")
	# ---- 8 the next run: 30000 points and every perk
	await start(1)
	await wait(2.0)
	await shot("z9_8_next_run_reward")
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	quit()
