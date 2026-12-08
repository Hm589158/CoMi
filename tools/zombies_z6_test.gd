extends SceneTree
## G25 Zombies Z6 (Extended edition, Map011 Spaceport, the player and one bot): what the autoplay
## playtest (tools/zombies_playtest.gd) found. A claw stops growing at round 8 (three hits down a
## fighter at any round), no zombie hit takes more than 80% of a fighter's health (the boss's claw
## and charge, a brute's claw), the squad bots save for the Power Forge from round 5 (they drank
## every perk and were overrun at round 10 with wall guns) and draw the knife only when it kills in
## two swings. No static class types (handoff lesson 9).
##   godot --headless --path . --script tools/zombies_z6_test.gd
var failures := 0
var game
var prof
var m
var zm
var p
var b
var c

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func wait(t: float) -> void:
	await create_timer(t).timeout

## A pooled zombie of `kind` standing (already risen) at `pos`, facing `face`.
func put(kind: String, pos: Vector3, face: Vector3):
	var zo = zm._pool.pop_back()
	zo.apply_kind(kind, zm.round_no, zm.crew_hp(zm.round_no), zm.round_damage(zm.round_no), 0.0)
	var to: Vector3 = face - pos
	zo.spawn_at(Transform3D(Basis(Vector3.UP, atan2(-to.x, -to.z)), pos))
	zo.rising = 0.0
	return zo

func clear_all() -> void:
	for z in zm.zombies:
		if z.alive:
			z.blown = true
			z.take_damage(z.hp + 1.0, null, false, "test")
	await wait(0.2)
	for z in zm.zombies:
		if not z.alive: zm.recycle(z)

func _init() -> void:
	await process_frame
	seed(2506)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	load("res://game/core/edition.gd").force(1)
	game.settings.zombie_squad = 2
	game.settings.map = "Map011_Net"; game.settings.mode = "Zombies"
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	m = current_scene
	zm = m.zombies
	if zm == null:
		check(false, "Zombies did not start"); _finish(user_state); return
	p = m.player
	b = zm.squad.bots()[0]
	c = b.get_node("Controller")
	zm.state = zm.BREAK; zm.state_t = 99999.0
	c._shop_cool = 1e9
	# ---------------- the claw
	check(is_equal_approx(zm.round_damage(1), 60.0) and is_equal_approx(zm.round_damage(5), 80.0), "a claw grows 60 -> 80 over the first rounds")
	check(is_equal_approx(zm.round_damage(8), zm.MAX_CLAW) and is_equal_approx(zm.round_damage(20), zm.MAX_CLAW) and zm.MAX_CLAW < 100.0,
		"and stops at %.0f from round 8 (round 20: %.0f)" % [zm.MAX_CLAW, zm.round_damage(20)])
	var base_hp: float = p.max_hp
	check(int(ceil(base_hp / zm.round_damage(9))) == 3 and int(ceil(base_hp / zm.round_damage(30))) == 3,
		"three walker hits down a fighter at round 9 and at round 30 (%.0f health)" % base_hp)
	# ---------------- no hit downs a fighter at full health
	zm.round_no = 10
	var ZO = load("res://mods/comi_zombies/zombie.gd")
	var KINDS = load("res://mods/comi_zombies/zombie_kinds.gd")
	var spot: Vector3 = p.global_position
	var boss = put("boss", spot + Vector3(30, 0, 0), spot)
	boss.trigger = false
	check(boss.damage > base_hp, "round 10: a boss claw is %.0f (more than the %.0f health)" % [boss.damage, base_hp])
	check(is_equal_approx(ZO.hit_on(p, boss.damage), base_hp * KINDS.HIT_CAP) and is_equal_approx(ZO.hit_on(p, boss.damage * KINDS.CHARGE_DMG), base_hp * KINDS.HIT_CAP),
		"its claw and its charge take %.0f%% of the health at most" % (KINDS.HIT_CAP * 100.0))
	var walker = put("walker", spot + Vector3(30, 0, 3), spot)
	check(is_equal_approx(ZO.hit_on(p, walker.damage), walker.damage), "a walker's claw is not cut (%.0f)" % walker.damage)
	p.max_hp = base_hp * 2.0
	check(is_equal_approx(ZO.hit_on(p, boss.damage), boss.damage), "with Titan Brew health the boss claw is not cut (%.0f)" % boss.damage)
	p.max_hp = base_hp
	await clear_all()
	# the boss swings at the player at full health: he is still up
	p.hp = p.max_hp; p.shield = 0.0; p.invuln = 0.0
	p.get_node("Controller").process_mode = Node.PROCESS_MODE_DISABLED
	var fwd := Vector3(-sin(p.aim_yaw), 0.0, -cos(p.aim_yaw))
	zm.state = zm.ACTIVE; zm.to_spawn = 0
	var bz = put("boss", spot + fwd * 1.6, spot)
	bz._charge_cool = 999.0
	var t := 0.0
	while t < 6.0 and p.hp >= p.max_hp - 0.5 and p.alive:
		await physics_frame; t += 1.0 / 60.0
		p.shield = 0.0
	check(p.alive and p.hp > 0.0 and p.hp < p.max_hp, "a boss claw at full health leaves the player up (%.0f / %.0f after %.1f s)" % [p.hp, p.max_hp, t])
	p.invuln = 9999.0
	await clear_all()
	zm.state = zm.BREAK; zm.state_t = 99999.0
	# ---------------- the bot's knife
	if not b.alive: zm.squad.revive(b)
	var knife = null
	var gun = null
	for w in b.weapons:
		if w.type == w.KNIFE: knife = w
		elif gun == null: gun = w
	b._select(b.weapons.find(gun)); b._switch_t = 0.0
	gun.ammo = 0
	gun.reserve = maxi(gun.reserve, 20)
	gun.start_reload()
	var tough = put("walker", b.global_position + Vector3(1.4, 0, 0), b.global_position)
	tough.trigger = false
	c.foe = tough
	check(not c._knife_worth(knife), "a %.0f-health walker on top of it: the knife is not worth it while its gun reloads" % tough.hp)
	c._pick_gun(1.4)
	check(b.weapon == gun, "it keeps its gun and reloads")
	tough.hp = float(knife.data.AttrDMG) * knife.upgrade_mul * 1.5
	check(c._knife_worth(knife), "a walker the knife kills in two swings (%.0f health): it is" % tough.hp)
	b._switch_t = 0.0
	c._pick_gun(1.4)
	check(b.weapon == knife or b._switch_t > 0.0, "it draws the knife")
	tough.hp = tough.max_hp
	zm.powerups.timers["insta"] = 10.0
	check(c._knife_worth(knife), "with Insta-Kill the knife is worth it")
	zm.powerups.timers.erase("insta")
	for w in zm.ARS.guns(b):
		w.ammo = 0; w.reserve = 0
	check(c._knife_worth(knife), "with no round left in any gun it is too")
	await clear_all()
	for w in zm.ARS.guns(b): zm.ARS.refill(w)
	# ---------------- saving for the Forge
	var st = zm.stations
	zm.ARS.give(b, "weapon_006")
	zm.ARS.give(b, "weapon_001")
	for w in zm.ARS.guns(b): zm.ARS.refill(w)
	zm.round_no = 4
	check(c.savings() == 0, "round 4: it keeps no savings")
	zm.round_no = 6
	check(c.savings() == st.FORGE_COST + 500, "round 6 with no upgraded gun: it keeps %d for the Forge" % c.savings())
	if not st.has_perk("titan", b): st.perks_of(b).append("titan")
	st._crew_of(b).sw = 1
	zm.squad.info[b].points = 4500
	var plan: Dictionary = c._plan_shop()
	var key: String = plan.get("key", "")
	check(not key in ["perk:fleet", "perk:overclock", "perk:reload", "box"] and not key.begins_with("wall:"),
		"with 4500 it buys no perk, box or wall gun (plan: %s)" % (key if key != "" else "nothing"))
	for d in zm.doors(): zm.open_door(d)
	zm.squad.info[b].points = st.FORGE_COST + 600
	plan = c._plan_shop()
	check(plan.get("key", "") == "forge" and int(plan.get("cost", 0)) == st.FORGE_COST, "with %d and the way open it goes for the Forge, not a wall gun (%s)" % [st.FORGE_COST + 600, plan.get("key", "nothing")])
	zm.ARS.pap(zm.ARS.guns(b)[0])
	check(c.savings() == 0, "with an upgraded gun it saves no more")
	zm.squad.info[b].points = 4500
	plan = c._plan_shop()
	check(String(plan.get("key", "")).begins_with("perk:"), "and spends on perks again (%s)" % plan.get("key", "nothing"))
	_finish(user_state)

func _finish(user_state) -> void:
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("ZOMBIES Z6 TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
