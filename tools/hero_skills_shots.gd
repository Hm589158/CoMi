extends SceneTree
## G7c-2 screenshots (Vulkan, Arabic): heroes 1-4 using their skills in a match + the hero shop page.
## xvfb-run godot --path . --rendering-driver vulkan --resolution 2576x1189 --script tools/hero_skills_shots.gd -- ar log/QA_G7/
var failures := 0
var game
var prof
var m
var p

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func wait(t: float) -> void:
	await create_timer(t).timeout

func start_match(hero: String, lvl: int, skill := "") -> void:
	prof.reset()
	prof.level = 20
	prof.professions[hero] = {"a": lvl, "w": 0}
	prof.hero_sets[0] = {"prof": hero, "skill": skill}
	if skill != "": prof.skills[skill] = 0
	prof.set_battle_set(1)
	game.settings.map = "Map012_Net"; game.settings.mode = "Team Deathmatch"; game.settings.bots_per_team = 3; game.settings.kill_limit = 999
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	m = current_scene
	p = m.player
	for x in get_nodes_in_group("actors"):
		var c = x.get_node_or_null("Controller")
		if c and x != p: c.set_physics_process(false)   # the player's controller drives the camera
		x.invuln = 0.0
	p.invuln = 0.0

func enemies() -> Array:
	return get_nodes_in_group("actors").filter(func(x): return x.team != p.team)

## Puts an enemy `dist` m in front of the player (frozen, full health).
func place(e, dist: float, side := 0.0) -> void:
	var fwd := Vector3(-sin(p.aim_yaw), 0, -cos(p.aim_yaw))
	var right := fwd.cross(Vector3.UP)
	e.alive = true; e.hp = e.max_hp; e.shield = e.max_shield; e.invuln = 0.0
	e.collision_layer = 2
	e.rig.revive(); e.visible = true
	e.global_position = p.global_position + fwd * dist + right * side
	e.velocity = Vector3.ZERO
	e.set_physics_process(false)

func park_all() -> void:
	var k := 0
	for e in enemies():
		e.set_physics_process(false)
		e.global_position = p.global_position + Vector3(200 + k * 5, 0, 200)
		k += 1

func total(e) -> float: return e.hp + e.shield

var out_dir := ""

func shot(name: String) -> void:
	await process_frame
	root.get_texture().get_image().save_png(out_dir + name)
	print("shot ", name)

func _init() -> void:
	await process_frame
	for a in OS.get_cmdline_user_args(): if a.ends_with("/"): out_dir = a
	if not out_dir.begins_with("/"): out_dir = ProjectSettings.globalize_path("res://" + out_dir)
	DirAccess.make_dir_recursive_absolute(out_dir)
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	# Guardian: turrets + drones
	await start_match("1", 6, "3")
	park_all()
	var e = enemies()[0]
	place(e, 12.0, 1.0)
	p.use_skill_button(1)
	await wait(2.6)
	var pc = p.get_node("Controller")
	pc.set_physics_process(false)   # freeze the camera and step the hero out of the way
	var back: Vector3 = p.global_position
	p.global_position -= Vector3(-sin(p.aim_yaw), 0, -cos(p.aim_yaw)) * 4.0
	await wait(0.3)
	await shot("hero1_turrets.png")
	p.global_position = back
	pc.set_physics_process(true)
	p.hero._t += 5.0
	p.use_skill_button(2)
	await wait(1.08)
	await shot("hero1_skills.png")
	# Fireowl Assault: Fanaticism
	await start_match("2", 6)
	p.use_skill_button(1)
	await wait(0.5)
	await shot("hero2_fanaticism.png")
	# Breaker: Storm Fury
	await start_match("3", 6)
	park_all()
	place(enemies()[0], 3.0)
	p.use_skill_button(1)
	await wait(0.6)
	await shot("hero3_storm_fury.png")
	# Sarutobi: teleport (doll in flight / fake doll) and clones
	await start_match("4", 6)
	park_all()
	p.use_skill_button(1)
	await wait(0.62)
	await shot("hero4_teleport.png")
	while p.hero.busy != "": await wait(0.1)   # llvmpipe runs physics slower than real time
	await wait(1.0)
	var es: Array = enemies()
	place(es[0], 7.0, -2.5)
	place(es[1], 8.0, 2.5)
	p.hero._t += 30.0
	p.use_skill_button(2)
	await wait(0.5)
	await shot("hero4_clones.png")
	# Engi whisperer: charges on the HUD, gliding, Transform and the energy cannon
	await start_match("5", 6)
	park_all()
	place(enemies()[0], 14.0)
	await wait(3.0)
	await shot("hero5_charges.png")
	p.jump_request = true
	await wait(1.6)
	await shot("hero5_glide.png")
	p.jump_request = true
	while p.hero.hover != "": await wait(0.1)
	p.hero._t += 30.0
	p.use_skill_button(2)
	await wait(1.0)
	await shot("hero5_transform.png")
	while p.hero.transform_t > 0.0 or p.hero._cannon_t >= 0.0: await wait(0.1)
	await wait(1.1)
	await shot("hero5_cannon.png")
	# Pumpkin knight: pumpkins by the shoulders, flame dash
	await start_match("6", 6)
	park_all()
	place(enemies()[0], 9.0, -2.5)
	place(enemies()[1], 10.0, 2.5)
	await wait(0.2)
	p.use_skill_button(2)
	await wait(1.6)
	await shot("hero6_pumpkins.png")
	await wait(2.5)
	p.hero._t += 30.0
	p.use_skill_button(1)
	await wait(0.25)
	await shot("hero6_flame_dash.png")
	await wait(1.5)
	# Ginger soldier: skateboard, cakes
	await start_match("8", 6)
	park_all()
	place(enemies()[0], 14.0)
	await wait(0.2)
	p.use_skill_button(1)
	await wait(0.5)
	await shot("hero8_skateboard.png")
	while p.hero.busy != "": await wait(0.1)
	await wait(1.0)
	p.hero._t += 30.0
	p.use_skill_button(2)
	await wait(2.0)
	await shot("hero8_cakes.png")
	# Hunter: marked enemy, strafe
	await start_match("9", 6)
	park_all()
	place(enemies()[0], 10.0)
	await wait(0.2)
	p.use_skill_button(1)
	await wait(1.5)
	await shot("hero9_mark.png")
	p.hero._t += 30.0
	p.use_skill_button(2)
	await wait(0.6)
	await shot("hero9_strafe.png")
	# Sniper: energy shield, precision bombing with the stop button
	await start_match("10", 6)
	park_all()
	p.use_skill_button(1)
	await wait(0.6)
	await shot("hero10_shield.png")
	await wait(4.0)
	p.hero._t += 30.0
	p.use_skill_button(2)
	await wait(1.0)
	await shot("hero10_drone_stop.png")
	p.use_skill_button(2)
	await wait(0.5)
	await shot("hero10_bombing.png")
	await wait(2.0)
	# Mecha smith: steering the spider (camera follows it, stop buttons), then the plane
	await start_match("7", 6)
	park_all()
	place(enemies()[0], 9.0, 2.0)
	await wait(0.2)
	p.use_skill_button(1)
	var sp = p.hero.controlled_unit()
	await wait(0.5)
	await shot("hero7_spider.png")
	p.use_skill_button(1)
	await wait(1.0)
	p.hero._t += 30.0
	p.use_skill_button(2)
	await wait(0.8)
	await shot("hero7_plane.png")
	p.use_skill_button(2)
	await wait(0.5)
	# shop page with the hero skill rows
	prof.reset()
	prof.level = 8
	prof.professions["1"] = {"a": 3, "w": 0}
	prof.hero_sets[0].prof = "1"
	change_scene_to_file("res://game/ui/screens/shop.tscn")
	for i in 10: await process_frame
	var sc = current_scene
	sc.tab = 1
	sc._show("profession")
	sc._select_prof("1")
	for i in 5: await process_frame
	await shot("hero_shop_skills.png")
	prof.reset()
	game.settings.mode = "Team Deathmatch"; game.settings.map = "Map010_Net"
	game.settings.avatar = prof.avatar; game.settings.loadout = prof.loadout(); game.settings.weapon = prof.loadout()[0]; game.settings.secondary = ""
	game.save_profile()
	quit(0)
