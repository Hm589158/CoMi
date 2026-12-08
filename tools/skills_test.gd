extends SceneTree
## G7a common skills: shop rules (Profile) + every skill's effect in a real match.
## No static class types here: they would compile Actor before the autoloads exist (handoff lesson 9).
## godot --headless --path . --script tools/skills_test.gd [-- ar]
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	seed(7100)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var game = root.get_node("Game")
	var prof = root.get_node("Profile")
	# ---------------- shop rules
	prof.reset()
	check(prof.skill_locked("3"), "Grenade locked at level 1 (UnlockLevel 6)")
	check(prof.buy_skill("3") != "", "cannot buy a locked skill")
	var c0: int = prof.crystal
	check(prof.unlock_skill("3") == "" and prof.skill_level("3") == 0 and prof.crystal == c0 - 30, "UNLOCK early for 30 crystals")
	check(prof.skill_equip[0] == "3", "first skill goes to slot 1")
	prof.gold = 100000
	check(prof.buy_skill("6") != "", "Cloaking costs 150 crystals (not enough)")
	prof.crystal = 1000
	check(prof.buy_skill("6") == "" and prof.crystal == 1000 - 150, "buy Cloaking for 150 crystals")
	check(prof.skill_equip == ["3", ""] and prof.skill_slots() == 1, "second slot still locked")
	check(prof.unlock_skill_slot2() == "" and prof.crystal == 1000 - 150 - 49, "unlock skill slot 2 for 49 crystals")
	prof.equip_skill("6", 1)
	check(prof.skill_equip == ["3", "6"], "equip Cloaking in slot 2")
	var g0: int = prof.gold
	check(prof.upgrade_skill("3") == "" and prof.skill_level("3") == 1 and prof.gold == g0 - prof.skill_price("3", 1)[0] and prof.skill_price("3", 1)[0] == 600, "upgrade Grenade to level 1 for 600 gold (G14d: 30 %% of 2000)")
	check(prof.skill_loadout() == [["3", 1], ["6", 0]], "match loadout %s" % [prof.skill_loadout()])
	prof.equip_skill("3", 1)
	check(prof.skill_equip == ["6", "3"], "equip swaps like the weapon slots")
	# ---------------- in-match effects
	game.settings.map = "Map012_Net"; game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 2; game.settings.kill_limit = 999; game.settings.difficulty = 1
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 30: await physics_frame
	var m = current_scene
	var p = m.player
	check(p.skills != null and p.skills.count() == 2, "player has the 2 equipped skills")
	var bots: Array = get_nodes_in_group("actors").filter(func(x): return x != p)
	check(bots.all(func(b): return b.skills != null and b.skills.count() == 1), "bots carry one skill each")
	for x in get_nodes_in_group("actors"):
		var c = x.get_node_or_null("Controller")
		if c: c.set_physics_process(false)
		x.invuln = 0.0
	var enemy = bots.filter(func(b): return b.team != p.team)[0]
	var ally: Array = bots.filter(func(b): return b.team == p.team)
	var hud = m.hud
	for i in 3: await process_frame
	check(hud.view.nodes[hud.view.find_path("SkillMainRoot/Button_Hud_Skill_1")].visible and hud.view.nodes[hud.view.find_path("SkillMainRoot/Button_Hud_Skill_2")].visible
		and not hud.view.nodes[hud.view.find_path("SkillMainRoot/Button_Hud_Skill_3")].visible, "HUD shows skill buttons 1 and 2")

	# helper: put the player on open floor facing +X with the enemy `dist` m ahead
	var place := func(dist: float):
		if not enemy.alive:
			m._respawn.erase(enemy)
			enemy.spawn_at(Transform3D())
		enemy.invuln = 0.0
		p.global_position = m.spawns[p.team][0].global_position + Vector3.UP * 0.1
		p.aim_yaw = 0.0; p.aim_pitch = 0.0; p.rotation.y = 0.0
		enemy.global_position = p.global_position + Vector3(0, 0, -dist)
		enemy.hp = enemy.max_hp; enemy.shield = enemy.max_shield; enemy.alive = true
		enemy.velocity = Vector3.ZERO; p.velocity = Vector3.ZERO
		enemy.set_physics_process(false)            # stays exactly where it is put (no sliding on slopes)
		enemy.aim_yaw = PI; enemy.rotation.y = PI   # facing the player
	# ---- grenade (level 6: 3 grenades, 320 damage each). 19 m/s, 10 degrees up, 1.5 s fuse: lands ~18 m out
	p.skills.setup(p, [["3", 6]])
	place.call(18.0)
	for i in 10: await physics_frame
	p.aim_yaw = 0.0; p.aim_pitch = 0.0
	var before: float = enemy.hp + enemy.shield
	check(p.skills.use(0), "throw grenades")
	check(not p.skills.can_use(0), "grenade on cooldown (10 s)")
	for i in 6: await physics_frame
	check(m.find_children("*", "RigidBody3D", false, false).size() == 3, "3 grenades at level 6")
	await create_timer(1.25).timeout
	var gs: Array = m.find_children("*", "RigidBody3D", false, false)
	if gs.size() > 0: enemy.global_position = gs[0].global_position + Vector3(1.5, 0.2, 0)   # stand where they land
	await create_timer(0.6).timeout
	check(enemy.hp + enemy.shield < before, "grenade explosion damages the enemy (%.0f -> %.0f)" % [before, enemy.hp + enemy.shield])
	check(hud.view.nodes[hud.view.find_path("Button_Hud_Skill_1/Sector_Hud_Skill")].visible, "HUD cooldown sector visible")
	# ---- turret
	p.skills.setup(p, [["4", 0]])
	place.call(8.0)
	before = enemy.hp + enemy.shield
	check(p.skills.use(0) and is_instance_valid(p.skills.turret), "build the auto turret")
	check(is_equal_approx(p.skills.turret.max_hp, 400.0) and is_equal_approx(p.skills.turret.damage, 10.0), "turret HP 400, damage 10 at level 0")
	await create_timer(3.2).timeout
	check(enemy.hp + enemy.shield < before, "turret shoots the enemy after its 2 s delay (%.0f -> %.0f)" % [before, enemy.hp + enemy.shield])
	var t_hp: float = p.skills.turret.hp
	enemy.weapon._apply_hit({"collider": p.skills.turret.find_children("*", "CollisionObject3D", true, false)[0], "position": p.skills.turret.global_position, "normal": Vector3.UP}, 50.0)
	check(p.skills.turret.hp < t_hp, "enemy bullets damage the turret")
	p.skills.turret.take_damage(99999.0, enemy)
	await process_frame
	check(not is_instance_valid(p.skills.turret) or p.skills.turret.dead, "turret destroyed at 0 HP")
	# ---- EM force field
	p.skills.setup(p, [["5", 2]])
	place.call(8.0)
	check(p.skills.use(0) and is_instance_valid(p.skills.shield), "raise the EM force field")
	check(is_equal_approx(p.skills.shield.max_hp, 2000.0) and is_equal_approx(p.skills.shield.avoid_chance, 0.1), "shield HP 1000 x (1 + 0.5 x 2), 10 % avoid")
	for i in 3: await physics_frame
	var q := PhysicsRayQueryParameters3D.create(enemy.eye(), p.eye(), 3, [enemy.get_rid()])
	var h: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(q)
	check(not h.is_empty() and h.collider.get_meta("skill_item", null) == p.skills.shield, "enemy shots hit the shield, not the player")
	var ex: Array[RID] = [p.get_rid()]; ex.append_array(load("res://game/core/skill_item.gd").friendly_rids(self, p.team))
	ex.append_array(p.shot_exclude())   # G13: shots resolve on the bone hitboxes through Weapon.cast
	var h2: Dictionary = load("res://game/core/weapon.gd").cast(p, p.eye(), enemy.eye() + (enemy.eye() - p.eye()).normalized(), ex, p.team)
	check(not h2.is_empty() and h2.collider == enemy, "the owner's shots pass through his own shield")
	p.skills.shield.die()
	# ---- cloaking
	p.skills.setup(p, [["6", 2]])
	place.call(10.0)
	check(p.skills.use(0) and p.cloaked, "cloak (4 s at level 2)")
	var bc = enemy.get_node("Controller")
	bc.target = null; bc.state = 0
	bc._scan()
	check(bc.target != p, "bots cannot see a cloaked enemy")
	await create_timer(4.3).timeout
	check(not p.cloaked, "cloak ends after 3 + 0.5 x level seconds")
	bc._scan()
	check(bc.target == p, "visible again after the cloak")
	# ---- portal
	p.skills.setup(p, [["7", 0]])
	place.call(30.0)
	for i in 10: await physics_frame
	var p0: Vector3 = p.global_position
	check(p.skills.use(0) and p.skills.portals.size() == 1, "first portal")
	await create_timer(0.2).timeout
	p.aim_yaw = PI
	check(p.skills.use(0) and p.skills.portals.size() == 2 and p.skills.portals[0].partner == p.skills.portals[1], "second portal right after (0.1 s), pair linked")
	check(not p.skills.ready(0), "full cooldown after the pair")
	var a_p = p.skills.portals[0]
	var b_p = p.skills.portals[1]
	p.global_position = a_p.global_position
	for i in 3: await process_frame
	check(p.global_position.distance_to(b_p.global_position) < 1.0, "walking into a portal comes out of its partner")
	enemy.global_position = a_p.global_position
	for i in 3: await process_frame
	check(enemy.global_position.distance_to(a_p.global_position) < 0.5, "enemies cannot use the portal")
	a_p.take_damage(99999.0, enemy)
	await process_frame
	check(not is_instance_valid(b_p) or b_p.dead, "a destroyed portal takes its partner with it")
	# ---- medical station
	p.skills.setup(p, [["8", 3]])
	place.call(30.0)
	for i in 10: await physics_frame
	p.hp = 50.0; p.shield = 0.0
	check(p.skills.use(0) and is_instance_valid(p.skills.station), "place the healing machine")
	await create_timer(2.2).timeout
	check(p.hp >= 50.0 + 2.0 * roundf(p.max_hp * 0.05) - 0.1, "heals 5 %% max HP per second at level 3 (hp %.0f)" % p.hp)
	enemy.global_position = p.skills.station.global_position + Vector3(1, 0, 0)
	var ehp: float = enemy.hp
	enemy.hp = 50.0
	await create_timer(1.2).timeout
	check(is_equal_approx(enemy.hp, 50.0), "does not heal the enemy team")
	enemy.hp = ehp
	await create_timer(8.0).timeout
	check(not is_instance_valid(p.skills.station) or p.skills.station.dead, "station disappears after its 10 s life")
	# ---- bots use their skills in a real fight
	var uses := [0]
	for b in bots: b.skills.used.connect(func(_i, _t): uses[0] += 1)
	for x in get_nodes_in_group("actors"):
		var c = x.get_node_or_null("Controller")
		if c: c.set_physics_process(true)
		x.set_physics_process(true)
		if x.skills: x.skills.slots[0].last = -100.0
	p.get_node("Controller").queue_free()
	var bcp = load("res://game/core/bot_controller.gd").new(); bcp.name = "Controller"; p.add_child(bcp)
	var t := 0.0
	while t < 45.0 and uses[0] == 0:
		await physics_frame
		t += 1.0 / 60.0
	check(uses[0] > 0, "bots use their skills in a fight (%d uses in %.0f s)" % [uses[0], t])
	user_state.restore()
	print("SKILLS TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
