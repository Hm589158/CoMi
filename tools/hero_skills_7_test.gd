extends SceneTree
## G7c-5 hero skills, hero 7 (Mecha smith): the remote spider landmine and the unmanned plane, the
## stop buttons and control handover, in a real match against frozen bots.
## No static class types (handoff lesson 9). godot --headless --path . --script tools/hero_skills_7_test.gd [-- ar]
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
		if c: c.set_physics_process(false)
		x.invuln = 0.0
	p.invuln = 0.0

func enemies() -> Array:
	return get_nodes_in_group("actors").filter(func(x): return x.team != p.team)

## Puts an enemy `dist` m in front of the player (frozen, full health).
func place(e, dist: float, side := 0.0) -> void:
	# Raw skill coefficients: neutral target; G12b talent effects are tested separately.
	e.talents = {}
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

func aim_at(e) -> void:
	p.aim_from = p.eye(); p.aim_to = e.global_position + Vector3.UP

func tough(e) -> void:
	e.max_hp = 5000.0; e.hp = 5000.0; e.shield = 0.0

func _init() -> void:
	await process_frame
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	await start_match("7", 6)
	park_all()
	check(p.hero.count() == 2 and p.hero.slots[0].type == "112" and p.hero.slots[1].type == "113", "Mecha smith Lv 6: Spider Landmine + Unmanned plane")
	check(is_equal_approx(p.hero.slots[0].cd, 10.0) and is_equal_approx(p.hero.slots[1].cd, 10.0), "Lv 6 cooldowns: 15 - 5 and 20 - 10 s")
	# ---- spider: steering, self-destruct
	var hero_pos: Vector3 = p.global_position
	check(p.use_skill_button(1), "Spider Landmine used")
	var sp = p.hero.controlled_unit()
	check(sp != null and p.hero.manual_active() and is_equal_approx(sp.max_hp, 150.0), "the player now steers a 150 HP spider")
	var s0: Vector3 = sp.global_position
	sp.move_input = Vector3(-sin(p.aim_yaw), 0, -cos(p.aim_yaw))
	await wait(1.0)
	sp.move_input = Vector3.ZERO
	var moved: float = Vector2(sp.global_position.x - s0.x, sp.global_position.z - s0.z).length()
	check(moved > 3.0 and moved < 5.0, "spider walks at 4 m/s (%.1f m)" % moved)
	check(p.global_position.distance_to(hero_pos) < 0.1, "the hero stays where he was")
	var e = enemies()[0]
	place(e, 0.0)
	tough(e)
	e.global_position = sp.global_position + Vector3(2.0, 0, 0)
	await wait(0.1)
	check(p.use_skill_button(1), "stop 1 = self-destruct")
	await wait(0.1)
	check(5000.0 - e.hp > 300.0, "spider blast (type 10) hit the enemy 2 m away (%.0f)" % (5000.0 - e.hp))
	check(p.hero.manual_active(), "control still with the (gone) spider for 0.5 s")
	await wait(0.6)
	check(not p.hero.manual_active(), "control back to the hero")
	# ---- spider: burrow into a mine
	p.hero._t += 30.0
	park_all()
	check(p.use_skill_button(1), "second spider")
	sp = p.hero.controlled_unit()
	check(p.use_skill_button(2), "stop 2 = burrow")
	await wait(1.2)
	check(not p.hero.manual_active() and is_instance_valid(sp) and sp.mine, "burrowed mine stays, control back after 1 s")
	e = enemies()[1]
	place(e, 0.0)
	tough(e)
	e.global_position = sp.global_position + Vector3(0.5, 0, 0)
	await wait(0.2)
	check(5000.0 - e.hp > 400.0, "an enemy stepping on the mine sets it off (%.0f)" % (5000.0 - e.hp))
	# ---- unmanned plane
	park_all()
	e = enemies()[2]
	place(e, 12.0)
	tough(e)
	await wait(0.1)
	p.hero._t += 30.0   # past the shared 3 s lockout from the spider buttons
	check(p.use_skill_button(2), "Unmanned plane used")
	var ac = p.hero.controlled_unit()
	check(ac != null and absf(ac.global_position.y - minf(p.global_position.y + 2.0, 10004.8)) < 0.05, "plane flies at min(hero + 2, base + 4.8)")
	check(is_equal_approx(ac.damage, 200.0) and is_equal_approx(ac.interval, 0.25), "100 damage x2 at Lv 6, every 0.25 s")
	ac.aim_from = ac.global_position; ac.aim_to = e.global_position + Vector3.UP
	ac.trigger = true
	await wait(1.05)
	ac.trigger = false
	var dealt: float = 5000.0 - e.hp
	check(dealt >= 200.0 * 4.0 - 1.0 and dealt <= 200.0 * 5.0 + 1.0, "plane shots hit the aimed enemy (%.0f)" % dealt)
	check(p.use_skill_button(2), "stop 2 = recall")
	await wait(0.1)
	check(not is_instance_valid(ac) and not p.hero.manual_active(), "plane recalled, control back at once")
	# out of the arena
	p.hero._t += 30.0
	p.use_skill_button(2)
	ac = p.hero.controlled_unit()
	ac.global_position = Vector3(200.0, ac.global_position.y, 0.0)
	await wait(1.0)
	check(not is_instance_valid(ac) or ac.dead, "plane lost beyond 110 m")
	await wait(0.6)
	check(not p.hero.manual_active(), "control back after the plane is lost")
	prof.reset()
	game.settings.mode = "Team Deathmatch"; game.settings.map = "Map010_Net"
	game.settings.avatar = prof.avatar; game.settings.loadout = prof.loadout(); game.settings.weapon = prof.loadout()[0]; game.settings.secondary = ""
	game.save_profile()
	print("HERO SKILLS 7 TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
