extends SceneTree
## G7c-4 hero skills, heroes 8-10 (Ginger soldier, Hunter, Sniper): weapons, every active skill and
## passive in a real match against frozen bots.
## No static class types (handoff lesson 9). godot --headless --path . --script tools/hero_skills_810_test.gd [-- ar]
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
	seed(8100 + int(hero))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://player.cfg"))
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
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	# ---------------- Ginger soldier
	await start_match("8", 6)
	park_all()
	check(p.hero.count() == 2 and p.hero.slots[0].type == "114" and p.hero.slots[1].type == "115", "Ginger Lv 6: Ginger Assault + Cake landmine")
	check(is_equal_approx(p.hero.slots[0].cd, 8.0), "Lv 6: Ginger Assault cooldown 13 - 5 = 8 s")
	var e = enemies()[0]
	place(e, 12.0)
	tough(e)
	await wait(0.1)
	var start: Vector3 = p.global_position
	check(p.use_skill_button(1), "Ginger Assault used")
	await wait(2.4)
	var moved: float = Vector2(p.global_position.x - start.x, p.global_position.z - start.z).length()
	check(moved > 8.0 and p.hero.busy == "", "skateboard dash %.1f m" % moved)
	check(5000.0 - e.hp > 500.0, "landing blast (type 8 x2) + side blasts hit the enemy (%.0f)" % (5000.0 - e.hp))
	# cakes
	park_all()
	p.hero._t += 30.0
	check(p.use_skill_button(2), "Cake landmine used")
	await wait(0.6)
	var cakes: Array = current_scene.get_children().filter(func(n): return n.get_script() and n.get_script().resource_path.ends_with("cake_mine.gd"))
	check(cakes.size() == 3, "three cakes thrown (%d)" % cakes.size())
	await wait(1.5)
	e = enemies()[1]
	place(e, 0.0)
	tough(e)
	e.global_position = cakes[0].global_position
	await wait(0.3)
	check(5000.0 - e.hp > 400.0, "a cake explodes when an enemy steps near it (%.0f)" % (5000.0 - e.hp))
	# ---------------- Hunter
	await start_match("9", 6)
	park_all()
	check(p.hero.slots[0].type == "116" and p.hero.slots[1].type == "117", "Hunter Lv 6: Mark + Strafe")
	check(is_equal_approx(p.crit_chance(), 0.3), "Hunter crit chance fixed at 30 %% (%.2f)" % p.crit_chance())
	e = enemies()[0]
	place(e, 12.0)
	tough(e)
	await wait(0.1)
	aim_at(e)
	check(p.use_skill_button(1), "Mark used")
	await wait(1.2)
	check(p.hero.marked == e, "the flare marked the enemy")
	# bolts home on the marked enemy even when aimed away, and heal
	p.aim_from = p.eye(); p.aim_to = p.eye() + Vector3(-sin(p.aim_yaw + 0.6), 0.3, -cos(p.aim_yaw + 0.6)) * 30.0
	p.hp = 50.0
	var h0: float = e.hp
	p.weapon.ammo = p.weapon.mag; p.weapon._cool = 0.0
	p.trigger = true
	await wait(0.1)
	p.trigger = false
	await wait(1.5)
	check(e.hp < h0, "bolt fired away still hit the marked enemy (%.0f)" % (h0 - e.hp))
	check(p.hp > 50.0, "hitting the marked enemy heals the hunter (%.0f HP)" % p.hp)
	# strafe
	place(e, 5.0)
	tough(e)
	p.hero._t += 30.0
	check(p.use_skill_button(2), "Strafe used")
	await wait(1.05)
	check(5000.0 - e.hp >= 15.0 * 5.0 - 1.0, "Strafe: 15 every 0.2 s within 8 m (%.0f in 1 s)" % (5000.0 - e.hp))
	await wait(2.2)
	p.hero.slots[0].last = p.hero._t
	p.on_kill()
	check(p.hero.ready(0), "Hunter Lv 4: a kill resets the hero skills")
	# ---------------- Sniper
	await start_match("10", 6)
	park_all()
	check(p.hero.slots[0].type == "118" and p.hero.slots[1].type == "119", "Sniper Lv 6: Energy shield + Precision Bombing")
	e = enemies()[0]
	place(e, 15.0)
	tough(e)
	await wait(0.1)
	p.aim_from = p.eye(); p.aim_to = e.global_position + Vector3.UP * 0.7
	var w = p.weapon
	p.trigger = true
	await wait(1.0)
	check(w.charging and e.hp == 5000.0, "holding the trigger charges without firing")
	await wait(2.2)
	p.trigger = false
	await wait(0.2)
	var dmg: float = 5000.0 - e.hp
	check(dmg > 380.0 * 1.5 * 0.7 and dmg < 380.0 * 1.5 * 1.3 * 1.75, "full charge on release: x1.5 damage (%.0f)" % dmg)
	# energy shield blocks enemy shots
	check(p.use_skill_button(1), "Energy shield used")
	var sh = p.hero.sniper_shield
	check(is_instance_valid(sh) and is_equal_approx(sh.max_hp, 3000.0) and is_equal_approx(sh.life, 4.0), "shield 3000 HP, 4 s at Lv 6")
	await wait(0.1)
	var ph: float = p.hp + p.shield
	e.aim_from = e.eye(); e.aim_to = p.global_position + Vector3.UP
	e.weapon._hitscan(e.eye(), (p.global_position + Vector3.UP - e.eye()).normalized(), 100.0)
	check(is_equal_approx(p.hp + p.shield, ph) and sh.hp < 3000.0, "enemy shot stopped by the shield")
	await wait(4.2)
	check(not is_instance_valid(sh), "shield gone after 4 s")
	# precision bombing (manual stop)
	park_all()
	e = enemies()[1]
	place(e, 6.0)
	tough(e)
	await wait(0.1)
	p.aim_from = p.eye(); p.aim_to = p.eye() + Vector3(-sin(p.aim_yaw), 0, -cos(p.aim_yaw)) * 30.0
	p.hero._t += 30.0
	check(p.use_skill_button(2), "Precision Bombing used")
	check(p.hero.manual_active(), "the stop buttons replace the skill buttons")
	await wait(0.3)
	check(p.use_skill_button(2), "stop button 2 calls the strike")
	check(not p.hero.manual_active(), "skill buttons back after the call")
	await wait(2.3)
	check(absf((5000.0 - e.hp) - 600.0) < 1.0, "600 damage within 10 m two seconds later (%.0f)" % (5000.0 - e.hp))
	p.hero.slots[0].last = p.hero._t
	p.on_kill()
	check(p.hero.ready(0), "Sniper Lv 6: a kill resets the hero skills")
	user_state.restore()
	print("HERO SKILLS 8-10 TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
