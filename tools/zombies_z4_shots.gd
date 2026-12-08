extends SceneTree
## G25 Zombies Z4 screenshots (Vulkan, phone resolution), Extended edition, Map011, a squad of 4:
##   xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 \
##     --script tools/zombies_z4_shots.gd -- ar log/QA_xx/
## 1 the squad at the start (the team panel)   2 the squad holding off a round-6 horde
## 3 a bot down: the green cross on the HUD, a teammate on his way   4 a bot kneeling by him
## 5 the player down (the red screen, a bot reviving him)   6 the bots shopping between rounds
var game
var prof
var out := "log/QA_zombies_z4/"
var m
var zm
var p
var pc

func shot(name: String) -> void:
	for i in 3: await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + name + ".png")
	print("SHOT ", out + name + ".png")

func wait(t: float) -> void:
	await create_timer(t).timeout

func look_at_pt(at: Vector3) -> void:
	var d: Vector3 = at - p.global_position
	pc.yaw = atan2(-d.x, -d.z)
	pc.pitch = -0.12

func knock_down(a) -> void:
	a.invuln = 0.0
	a.shield = 0.0
	a.take_damage(a.hp + 99999.0, null, false, "test")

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
	game.settings.zombie_squad = 4
	game.settings.map = "Map011_Net"; game.settings.mode = "Zombies"
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	m = current_scene
	zm = m.zombies
	p = m.player
	pc = p.get_node("Controller")
	var bots: Array = zm.squad.bots()
	await wait(1.0)
	# ---- 1 the squad at the start, seen from behind the player
	pc.yaw = p.aim_yaw + PI
	pc.pitch = -0.1
	await shot("1_squad_start")
	pc.yaw = p.aim_yaw
	# ---- 2 a round-6 horde
	p.invuln = 9999.0
	await wait(2.0)
	zm.round_no = 5
	zm._next_round()
	await wait(16.0)
	var near = null
	for z in zm.zombies:
		if z.alive and z.rising <= 0.0 and (near == null or z.global_position.distance_to(p.global_position) < near.global_position.distance_to(p.global_position)): near = z
	if near: look_at_pt(near.global_position)
	await shot("2_squad_fight")
	# ---- 3 a bot down, a teammate on his way (the others still)
	for z in zm.zombies:
		if z.alive:
			z.blown = true
			z.take_damage(z.hp + 1.0, null, false, "test")
	zm.state = zm.BREAK; zm.state_t = 99999.0
	await wait(0.3)
	for z in zm.zombies:
		if not z.alive: zm.recycle(z)
	var dn = bots[0]
	knock_down(dn)
	pc.yaw = p.aim_yaw + PI * 0.75
	await wait(0.8)
	await shot("3_bot_down_marker")
	var t := 0.0
	while t < 10.0 and not bots.any(func(b): return b.has_meta("z_reviving")):
		await wait(0.2); t += 0.2
	await wait(1.0)
	look_at_pt(dn.global_position)
	await shot("4_bot_reviving")
	while zm.squad.is_down(dn): await wait(0.2)
	# ---- 5 the player down
	await wait(1.5)
	knock_down(p)
	t = 0.0
	while t < 10.0 and zm.squad.info[p].by == null:
		await wait(0.2); t += 0.2
	await wait(1.2)
	await shot("5_player_down")
	while zm.squad.is_down(p): await wait(0.2)
	# ---- 6 the bots shopping between rounds
	p.invuln = 9999.0
	for b in bots: zm.squad.info[b].points = 20000
	await wait(5.0)
	var shopper = null
	for b in bots:
		if b.get_node("Controller").task.get("kind", "") == "shop": shopper = b
	if shopper: look_at_pt(shopper.global_position)
	await shot("6_bots_shopping")
	var log := []
	for b in bots: log.append("%s: %s" % [b.display_name, b.get_node("Controller").bought])
	print("BOUGHT ", log)
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	quit(0)
