extends SceneTree
## G7b talents & evolve: Profile rules + every effect in a real match.
## No static class types (handoff lesson 9). godot --headless --path . --script tools/talents_test.gd [-- ar]
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var game = root.get_node("Game")
	var prof = root.get_node("Profile")
	# ---------------- talent tree rules
	prof.reset()
	prof.level = 8
	check(prof.talent_points_total() == 7 and prof.talent_points_left() == 7, "level 8 -> 7 talent points")
	check(prof.learn_talent("201") != "", "row 2 locked before 5 points are spent")
	for i in 5: prof.learn_talent("101")
	check(prof.talent_level("101") == 5 and prof.learn_talent("101") == "Max level", "Shields Up max level 5")
	check(prof.talent_row_unlocked("201") and not prof.talent_row_unlocked("301"), "5 points open row 2, row 3 needs 10")
	prof.learn_talent("204"); prof.learn_talent("204")
	check(prof.talent_points_left() == 0 and prof.learn_talent("204") != "", "no points left")
	prof.crystal = 100
	check(prof.talent_point_price() == 10 and prof.buy_talent_point() == "" and prof.crystal == 90 and prof.talent_points_left() == 1, "buy +1 point for 10 crystals")
	check(prof.talent_point_price() == 20, "next point costs 20")
	check(prof.reset_talents() == "" and prof.talent_points_spent() == 0 and prof.crystal == 80, "RESET for 10 crystals")
	# ---------------- evolve rules
	prof.level = 5; prof.gold = 100000
	check(prof.evolve_unlocked("1001") and not prof.evolve_unlocked("1002"), "Death-Resistant unlocks at Lv 5, Kamikaze needs Lv 10")
	check(prof.unlock_evolve("1002") == "" and prof.crystal == 30, "unlock Kamikaze early for 50 crystals")
	check(prof.evolve_price("1001") == 300 and prof.upgrade_evolve("1001") == "" and prof.gold == 99700 and prof.talent_level("1001") == 1, "evolve level 1 for 300 gold (G14d: 15 %% of 2000)")
	# ---------------- in-match effects
	prof.reset()
	prof.level = 20
	prof.talents = {"101": 5, "102": 5, "103": 5, "104": 5, "201": 5, "202": 5, "203": 5, "204": 5, "301": 3, "302": 5, "303": 2, "304": 5}
	prof.evolve = {"1001": 10, "1002": 10, "1003": 20, "1004": 20}
	prof.weapons["weapon_001"] = 1
	game.settings.map = "Map012_Net"; game.settings.mode = "Team Deathmatch"; game.settings.bots_per_team = 2; game.settings.kill_limit = 999
	game.settings.loadout = ["weapon_001", "weapon_002"]; game.settings.weapon = "weapon_001"
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 30: await physics_frame
	var m = current_scene
	var p = m.player
	for x in get_nodes_in_group("actors"):
		var c = x.get_node_or_null("Controller")
		if c: c.set_physics_process(false)
		x.invuln = 0.0
	var av: Dictionary = DB.AVATARS[p.avatar_id]
	check(is_equal_approx(p.max_shield, av.Shield * 1.2), "Shields Up L5: shield x1.20 (%.0f)" % p.max_shield)
	check(is_equal_approx(p.max_hp, av.HP * 1.1), "Death-Resistant L10: HP x1.10 (%.0f)" % p.max_hp)
	var w0 = p.weapons[0]
	var cap := int(DB.WEAPONS["weapon_001"].AmmoCapacity)
	check(w0.mag == cap + int(floor(cap * 0.25)) + 3, "Long Mags L5: magazine %d -> %d" % [cap, w0.mag])
	w0.ammo = 0; w0.start_reload()
	check(is_equal_approx(w0._reload_t, float(DB.WEAPONS["weapon_001"].ReloadTime) * 0.7), "Reloaded L5: reload x0.70")
	var bots: Array = get_nodes_in_group("actors").filter(func(x): return x != p)
	var bot_points_ok := true
	for b in bots:
		var points := 0
		for t in prof.TALENT_ORDER: points += int(b.talents.get(t, 0))
		if points != prof.level - 1 or b.talents.has("1004"): bot_points_ok = false
	check(bot_points_ok, "bots have level-1 talent points and no dodge (G12b)")
	var enemy = bots.filter(func(b): return b.team != p.team)[0]
	# crit numbers
	check(is_equal_approx(p.crit_chance(), 0.1) and is_equal_approx(p.crit_ratio(), 1.25 * 1.5), "Retinal Implants / Deathblow: crit 10 %, ratio 1.25 x 1.5")
	p.weapon = p.weapons[1]
	check(p.weapon.type == 1 and is_equal_approx(p.crit_chance(), 0.1), "level-1 pistol adds no base crit")
	p.weapon = w0
	# Killer Instinct + Reaper
	var s0: float = p.speed()
	p.hp = 50.0
	p.on_kill()
	check(is_equal_approx(p.speed(), s0 * 1.25), "Killer Instinct L5: +25 % speed after a kill")
	check(is_equal_approx(p.hp, 100.0), "Reaper L5: +50 HP per kill")
	# Kamikaze
	p.shield = 0.0
	check(is_equal_approx(p.out_damage_mul(), 1.0 + float(DB.TALENTS["1002"].Values[10])), "Kamikaze: more damage with no shield")
	p.shield = p.max_shield
	# Enhanced Reflexes (20 %) + Death-Resistant damage reduction (10 %): average damage taken
	var dodged := 0
	var taken := 0.0
	for i in 400:
		p.hp = p.max_hp; p.shield = 0.0; p.alive = true; p.invuln = 0.0
		p.take_damage(10.0, enemy, false, "test")
		if is_equal_approx(p.hp, p.max_hp): dodged += 1
		else: taken = p.max_hp - p.hp
	check(dodged > 50 and dodged < 120, "Enhanced Reflexes L20: ~20 %% dodged (%d / 400)" % dodged)
	check(is_equal_approx(taken, 9.0), "Death-Resistant L10: 10 %% less damage taken (%.1f)" % taken)
	p.hp = p.max_hp; p.shield = p.max_shield
	# Piercing Rounds go straight to HP
	enemy.hp = enemy.max_hp; enemy.shield = enemy.max_shield; enemy.alive = true
	enemy.take_damage(30.0, p, false, "test", true)
	check(is_equal_approx(enemy.shield, enemy.max_shield) and enemy.hp < enemy.max_hp, "pierce ignores the shield")
	# Cloak: 30 % damage taken
	p.skills.setup(p, [["6", 0]])
	p.skills.use(0)
	p.shield = 0.0; p.hp = p.max_hp
	var trials := 0
	while trials < 20:
		var h0: float = p.hp
		p.take_damage(10.0, enemy, false, "test")
		if p.hp < h0: break
		trials += 1
	check(is_equal_approx(p.max_hp - p.hp, 10.0 * 0.9 * 0.3), "cloaked: 30 %% damage taken (%.2f)" % (p.max_hp - p.hp))
	p.skills._set_cloak(false)
	# Master Blaster: grenade cooldown 10 - 3 = 7 s
	p.skills.setup(p, [["3", 0]])
	p.skills.use(0)
	check(is_equal_approx(p.skills.slots[0].cd, 7.0), "Master Blaster L3: grenade cooldown 7 s")
	# Unbreakable L2: shield HP 1000 + 1000 x (0.2 + 0.4)
	p.skills.setup(p, [["5", 0]])
	p.skills.use(0)
	check(is_instance_valid(p.skills.shield) and is_equal_approx(p.skills.shield.max_hp, 1600.0), "Unbreakable L2: force field 1600 HP")
	p.skills.shield.die()
	# Missile Turrets L5: missiles every 4 s
	p.skills.setup(p, [["4", 0]])
	p.skills.use(0)
	check(is_instance_valid(p.skills.turret) and is_equal_approx(p.skills.turret.missile_interval, 4.0), "Missile Turrets L5: missile every 4 s")
	enemy.global_position = p.skills.turret.global_position + Vector3(0, 0.3, -8)
	enemy.set_physics_process(false)
	enemy.hp = enemy.max_hp; enemy.shield = enemy.max_shield
	await create_timer(4.6).timeout
	check(m.find_children("*", "Node3D", false, false).any(func(n): return n.get_script() and n.get_script().resource_path.ends_with("projectile.gd")) or enemy.hp + enemy.shield < enemy.max_hp + enemy.max_shield - 60.0, "turret fired a missile")
	# Pistolero: 40 % of pistol shots fire 3-4 bullets
	p.weapon = p.weapons[1]
	var multi := 0
	for i in 500:
		if p.weapon._bullets_per_shot() > 1: multi += 1
	check(multi > 150 and multi < 250, "Pistolero L5: ~40 %% multi-bullet pistol shots (%d / 500)" % multi)
	prof.reset()
	game.settings.mode = "Team Deathmatch"; game.settings.map = "Map010_Net"; game.save_profile()
	print("TALENTS TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
