extends SceneTree
## G7c-2 hero skills, heroes 1-4 (Guardian X-78, Fireowl Assault, Fireowl Breaker, Sarutobi): unlock
## levels, HUD button layout, every active skill and passive in a real match against frozen bots.
## No static class types (handoff lesson 9). godot --headless --path . --script tools/hero_skills_test.gd [-- ar]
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

func _init() -> void:
	await process_frame
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	# ---------------- unlock levels and button layout
	check(DB.HERO_SKILLS.size() == 18, "18 hero skills in SkillConfig (%d)" % DB.HERO_SKILLS.size())
	await start_match("1", 1, "3")
	check(p.hero != null and p.hero.count() == 0, "Guardian Lv 1: no hero skill yet")
	check(p.skill_button(0) == [p.skills, 0] and p.skill_button(1).is_empty(), "button 1 = the set's common skill")
	await start_match("1", 6, "3")
	check(p.hero.count() == 2 and p.hero.slots[0].type == "120" and p.hero.slots[1].type == "103", "Guardian Lv 6: Autoturrets (button 2) + Flamethrower (button 3)")
	# ---------------- shared 3 s lockout
	check(p.use_skill_button(0), "grenade from button 1")
	check(not p.hero.ready(0) and p.hero.cd_factor(0) < 0.05, "other buttons locked for 3 s")
	await wait(3.1)
	check(p.hero.ready(0), "lockout over after 3 s")
	# ---------------- Defender L-1 auto-hit
	park_all()
	var e = enemies()[0]
	place(e, 10.0, 6.0)
	p.aim_from = p.eye(); p.aim_to = p.eye() + Vector3(-sin(p.aim_yaw), 0, -cos(p.aim_yaw)) * 50.0
	var t0: float = total(e)
	p.weapon.ammo = p.weapon.mag; p.weapon._cool = 0.0
	p.trigger = true
	await wait(0.1)
	p.trigger = false
	await wait(1.2)
	check(t0 - total(e) >= 26.0 * 2 - 1.0, "Defender shell's mini turret shot the enemy beside its path (%.0f dmg)" % (t0 - total(e)))
	check(p.weapon.mag == 10, "Defender magazine 10")
	# ---------------- 120 Autoturrets
	place(e, 12.0)
	p.hero._t += 5.0
	check(p.use_skill_button(1), "Autoturrets used")
	var towers: Array = p.hero.towers
	check(towers.size() == 3 and towers.all(func(t): return is_equal_approx(t.max_hp, 700.0) and is_equal_approx(t.damage, 52.0)), "3 turrets, 700 HP, 50 + 2 damage at Lv 4+")
	check(is_equal_approx(towers[0].attack_interval, 60.0 / 270.0), "turret fires every 60/270 s")
	t0 = total(e)
	await wait(3.0)
	check(t0 - total(e) > 100.0, "turrets hit the enemy (%.0f)" % (t0 - total(e)))
	towers[1].take_damage(9999.0, e)
	await process_frame
	check(towers.all(func(t): return not is_instance_valid(t) or t.dead), "one turret destroyed -> all three go")
	# ---------------- 103 Flamethrower
	place(e, 9.0)
	p.hero._t += 30.0
	t0 = total(e)
	check(p.use_skill_button(2), "Flamethrower used")
	check(p.hero.drones.size() == 4, "4 HW-07 drones")
	await wait(1.3)
	check(absf((t0 - total(e)) - 800.0) < 1.0 or not e.alive, "drones deal 800 once after 1 s (%.0f)" % (t0 - total(e)))
	# ---------------- Fireowl Assault
	await start_match("2", 6)
	check(p.hero.count() == 1 and p.hero.slots[0].type == "104" and not p.skill_button(1).is_empty(), "Fireowl Assault Lv 6: Fanaticism on button 2")
	park_all()
	e = enemies()[0]
	var hp0: float = p.hp
	var iv: float = p.weapon.interval
	p.use_skill_button(1)
	check(is_equal_approx(p.hp, hp0 - p.max_hp * 0.2), "Fanaticism costs 20 % HP")
	p.weapon._cool = 0.0
	p.weapon.tick(0.0, true)
	check(is_equal_approx(p.weapon._cool, iv * 0.5), "Fanaticism: fire interval x0.5")
	p.hp = 50.0; p.shield = 0.0
	p.on_kill()
	check(is_equal_approx(p.hp, 50.0 + p.max_hp * 0.35) and is_equal_approx(p.shield, p.max_shield), "kill during Fanaticism: +35 % HP; Lv 2: shield refilled")
	var s0: float = p.speed()
	p.shield = 10.0
	p.take_damage(50.0, e, false, "test")
	check(is_equal_approx(p.speed(), s0 * 1.4), "Lv 4: shield broken -> +40 % speed")
	# Firestorm vs shield
	place(e, 5.0)
	e.shield = e.max_shield
	var sh0: float = e.shield
	e.take_damage(10.0, p, false, "weapon_013")
	check(is_equal_approx(sh0 - e.shield, 13.0), "Firestorm: x1.3 damage to shields")
	# ---------------- Fireowl Breaker
	await start_match("3", 6)
	park_all()
	e = enemies()[0]
	check(is_equal_approx(p.crit_chance(), 0.15), "Breaker Lv 2: crit chance 15 %")
	p.hp = 100.0
	place(e, 2.0)
	e.shield = 0.0
	e.hp = 200.0   # survive 100 direct + 2 x 20 bleed, independent of the random bot avatar
	var h0: float = e.hp
	e.take_damage(100.0, p, false, "weapon_014")
	check(is_equal_approx(p.hp, 120.0), "Breaker Lv 4: heals 20 % of weapon damage")
	await wait(2.2)
	check(is_equal_approx(h0 - e.hp, 100.0 + 20.0 + 20.0), "Sawshark bleed: two ticks of 20 %% (%.0f)" % (h0 - e.hp))
	place(e, 2.5)
	t0 = total(e)
	p.weapon._cool = 0.0
	p.weapon.tick(0.0, true)
	await wait(0.7)
	check(total(e) < t0, "Sawshark slash hits 0.5 s after the swing")
	# Storm Fury
	place(e, 3.0)
	t0 = total(e)
	check(p.use_skill_button(1), "Storm Fury used")
	check(p.rig.special == "Spin01_Knife" and p.hero.blocks_fire(), "spinning (Spin01_Knife), cannot fire")
	await wait(1.0)
	var spin_dmg: float = 280.0 * 0.3
	check(t0 - total(e) >= spin_dmg * 4.0, "Storm Fury: %.0f per 0.2 s within 4 m (%.0f in 1 s)" % [spin_dmg, t0 - total(e)])
	await wait(2.3)
	check(p.hero.spin_t <= 0.0 and p.rig.special == "", "Storm Fury lasts 3 s")
	# ---------------- Sarutobi
	await start_match("4", 6)
	park_all()
	check(p.hero.count() == 2 and p.hero.slots[0].type == "106" and p.hero.slots[1].type == "107", "Sarutobi Lv 6: Teleport + Replication")
	var start_pos: Vector3 = p.global_position
	check(p.use_skill_button(1), "Teleport used")
	await wait(1.6)
	var moved: float = Vector2(p.global_position.x - start_pos.x, p.global_position.z - start_pos.z).length()
	check(moved > 3.0 and p.hero.busy == "" and p.rig.visible, "Teleport: dashed to the doll (%.1f m) and reappeared" % moved)
	# Replication
	var es: Array = enemies()
	place(es[0], 6.0, -2.0)
	place(es[1], 7.0, 2.0)
	var a0: float = total(es[0]); var b0: float = total(es[1])
	p.hero._t += 30.0
	check(p.use_skill_button(2), "Replication used")
	check(p.hero.clones.size() == 2, "two clones")
	await wait(3.0)
	check(a0 - total(es[0]) >= 799.0 or not es[0].alive, "clone 1 slashed enemy 1 for 800 at Lv 6 (%.0f)" % (a0 - total(es[0])))
	check(b0 - total(es[1]) >= 799.0 or not es[1].alive, "clone 2 slashed enemy 2 (%.0f)" % (b0 - total(es[1])))
	p.hero._t += 0.0
	p.hero.slots[0].last = p.hero._t
	p.on_kill()
	check(p.hero.ready(0), "Sarutobi Lv 6: a kill resets the hero skills")
	prof.reset()
	game.settings.mode = "Team Deathmatch"; game.settings.map = "Map010_Net"
	game.settings.avatar = prof.avatar; game.settings.loadout = prof.loadout(); game.settings.weapon = prof.loadout()[0]; game.settings.secondary = ""
	game.save_profile()
	print("HERO SKILLS TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
