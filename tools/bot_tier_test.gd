extends SceneTree
## G12 bots grow with the player: gear and aim by level, dynamic balance by form and live kills,
## on real match scenes, plus the end screen's balance line.
## godot --headless --path . --script tools/bot_tier_test.gd [-- ar]  (Vulkan: -- ar log/QA_G12/ for screenshots)
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	seed(12)
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var game = root.get_node("Game")
	var prof = root.get_node("Profile")
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	var T = load("res://game/core/bot_tier.gd")   # class scripts by load(): see AGENTS.md
	var top: int = prof.max_player_level()

	# ---------------- rules: level -> aim, upgrades, gear
	check(top == 31 and T.progress(1) == 0.0 and T.progress(top) == 1.0, "progress 0 at Lv 1, 1 at the last level (%d)" % top)
	check(T.skill(1) == T.SKILL_FIRST and T.skill(top) == T.SKILL_LAST, "aim runs from the old Easy row to the old Hard row")
	var mono := true
	var prev: Dictionary = T.skill(1)
	for lv in range(2, top + 1):
		var s: Dictionary = T.skill(lv)
		if s.reaction > prev.reaction or s.err > prev.err or s.turn < prev.turn or s.view < prev.view: mono = false
		prev = s
	check(mono, "every level up sharpens aim, reaction, turning and sight")
	check(T.upgrades(1) == 0 and T.upgrades(16) == 3 and T.upgrades(top) == 6, "gear upgrades 0 / 3 / 6 at Lv 1 / 16 / %d" % top)
	check(T.weapons(1) == ["weapon_001", "weapon_002"] and T.avatars(1) == ["epuip_002"], "Lv 1 bots carry the starter kit (%s, %s)" % [T.weapons(1), T.avatars(1)])
	check(T.avatars(9).has("epuip_005") and not T.avatars(8).has("epuip_005"), "HEAVY BATTLESUIT from its original unlock level 9")
	# G14b: every shop item has a level placed by power, crystal items included; bots follow it
	check(T.unlock("weapon_003") == prof.unlock_level("weapon_003") and T.unlock("weapon_053") == 14 and T.unlock("epuip_007") == 27 and T.weapons(top).has("weapon_060"), "bots take items at their G14b shop level: COURTROOM Lv 14, SANGUINECHAOS Lv 27, BEAM BAY at the top")
	var melee := false
	for lv in range(1, top + 1):
		for id in T.weapons(lv): if int(prof.item_data(id).Type) == 0: melee = true
	check(not melee, "no level hands bots a melee primary")
	var power := []
	for lv in [1, 8, 16, 24, top]:
		var arm := 0.0
		for id in T.avatars(lv):
			var d: Dictionary = prof.item_data(id)
			arm += (float(d.HP) + float(d.Shield)) * (1.0 + T.upgrade_bonus(id, T.upgrades(lv)))
		arm /= T.avatars(lv).size()
		# weapons differ in role (rifle, shotgun, sniper, launcher), so their strength is their shop
		# tier (unlock level / price) and their upgrade bonus, not raw DPS
		var tier := 0.0
		for id in T.weapons(lv): tier += T.unlock(id) * (1.0 + T.upgrade_bonus(id, T.upgrades(lv)))
		tier /= T.weapons(lv).size()
		power.append([lv, int(arm), snappedf(tier, 0.1)])
	print("  bot gear by level [level, avg armour HP+shield, avg weapon tier x upgrade]: ", power)
	var grows := true
	for i in range(1, power.size()):
		if power[i][1] < power[i - 1][1] or power[i][2] < power[i - 1][2]: grows = false
	check(grows and power[-1][1] > power[0][1] * 2 and power[-1][2] > power[0][2] * 2, "armour and weapon tier only grow, the last level more than twice the first")

	# ---------------- rules: talents (G12b)
	var tal_ok := true
	var notes := []
	for lv in [1, 6, 16, 31]:
		for rep in 20:
			var d: Dictionary = T.talents(lv)
			var tree := 0
			for t in prof.TALENT_ORDER: tree += int(d.get(t, 0))
			var rows_ok := true
			var row_pts := [0, 0, 0]
			for t in prof.TALENT_ORDER: row_pts[int(prof.TALENT_ORDER.find(t) / 4)] += int(d.get(t, 0))
			if row_pts[1] > 0 and row_pts[0] < 5: rows_ok = false
			if row_pts[2] > 0 and row_pts[0] + row_pts[1] < 10: rows_ok = false
			var maxed := d.keys().all(func(t): return int(d[t]) <= int(DB.TALENTS[t].MaxLevel))
			if tree != lv - 1 or not rows_ok or not maxed or d.has("1004") or int(d.get("101", 0)) > 1: tal_ok = false; notes.append([lv, d])
	check(tal_ok, "bot talents: exactly level-1 tree points, rows open at 5 / 10, never dodge, Shields Up at most 1 %s" % (str(notes[0]) if notes else ""))
	var t31: Dictionary = T.talents(top)
	check(not T.talents(4).has("1001") and T.talents(5).get("1001", 0) == 0 and int(t31.get("1001", 0)) == 20 and int(t31.get("1003", 0)) == 20 and not t31.has("1004"), "EVOLVE: opens at its level, full 20 at Lv %d, no Enhanced Reflexes" % top)

	# ---------------- rules: dynamic balance
	check(is_equal_approx(T.match_performance(0, 0, false, true), 0.0) and is_equal_approx(T.match_performance(5, 5, false, true), 0.0), "an even draw reads 0")
	var dom: float = T.match_performance(20, 2, true)
	var crushed: float = T.match_performance(1, 15, false)
	check(dom > 0.9 and crushed < -0.9, "domination reads ~+1 (%.2f), being crushed ~-1 (%.2f)" % [dom, crushed])
	var f1: float = T.next_form(0.0, 20, 2, true)
	check(f1 > 0.3 and f1 < 0.4, "one dominant match moves the form only a step (%.2f)" % f1)
	var f := 0.0
	for i in 8: f = T.next_form(f, 20, 2, true)
	check(f > 0.9, "a winning run builds it up (%.2f after 8)" % f)
	for i in 3: f = T.next_form(f, 1, 12, false)
	check(f < 0.3, "and losses bring it back down (%.2f after 3)" % f)
	check(T.aim_progress(16, 1.0, false) == T.progress(16), "teammate bots ignore the form")
	check(is_equal_approx(T.aim_progress(16, 1.0, true), T.progress(16) + T.FORM_RANGE) and is_equal_approx(T.aim_progress(16, -1.0, true), T.progress(16) - T.FORM_RANGE), "enemy aim moves at most %.2f either way with form" % T.FORM_RANGE)
	check(is_equal_approx(T.aim_progress(16, 1.0, true, T.LIVE_CAP), T.progress(16) + T.FORM_RANGE) and is_equal_approx(T.aim_progress(16, -1.0, true, -T.LIVE_CAP), T.progress(16) - T.FORM_RANGE), "form and live balance together stay within %.2f" % T.FORM_RANGE)
	check(T.aim_progress(top, 1.0, true, 0.12) == 1.0 and T.aim_progress(1, -1.0, true, -0.12) == 0.0, "never past the last level's or below the first level's aim")
	check(T.live_bias(10, 0) == T.LIVE_CAP and T.live_bias(0, 10) == -T.LIVE_CAP and is_equal_approx(T.live_bias(3, 1), 2 * T.LIVE_STEP), "live balance: %.3f per kill ahead, capped at %.2f" % [T.LIVE_STEP, T.LIVE_CAP])

	# ---------------- real matches: each bot built for the player's level
	game.settings.map = "Map010_Net"
	game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 4
	for lv in [1, 16, top]:
		prof.level = lv
		prof.bot_form = 0.5
		change_scene_to_file("res://game/match.tscn")
		await scene_changed
		for i in 10: await physics_frame
		var m = current_scene
		var p = m.player
		var bots: Array = get_nodes_in_group("actors").filter(func(a): return a != p)
		var ups: int = T.upgrades(lv)
		check(bots.all(func(a): return a.bot_upgrades == ups and a.skills != null and int(a.skills.slots[0].level) == ups), "Lv %d: every bot's gear and common skill at upgrade %d" % [lv, ups])
		check(bots.all(func(a): return T.avatars(lv).has(a.avatar_id) and T.weapons(lv).has(a.weapons[0].id)), "Lv %d: bots wear and carry items open at their level" % lv)
		var a0 = bots[0]
		var av: Dictionary = prof.item_data(a0.avatar_id)
		check(is_equal_approx(a0.max_hp, float(av.HP) * (1.0 + T.upgrade_bonus(a0.avatar_id, ups)) * (1.0 + a0.tv("1001"))), "Lv %d: armour HP upgraded like the player's, plus Death-Resistant (%d)" % [lv, int(a0.max_hp)])
		check(is_equal_approx(a0.weapons[0].upgrade_mul, 1.0 + T.upgrade_bonus(a0.weapons[0].id, ups)), "Lv %d: weapon damage upgraded (x%.3f)" % [lv, a0.weapons[0].upgrade_mul])
		var mate = bots.filter(func(a): return a.team == p.team)[0]
		var foe = bots.filter(func(a): return a.team != p.team)[0]
		check(mate.get_node("Controller").skill == T.skill(lv), "Lv %d: teammates aim at the level's value" % lv)
		var tree_pts := 0
		for t in prof.TALENT_ORDER: tree_pts += int(a0.talents.get(t, 0))
		check(tree_pts == lv - 1 and not a0.talents.has("1004"), "Lv %d: bots bring %d talent points (%s)" % [lv, lv - 1, a0.talents])
		if lv == top: check(a0.tv("1001") == 0.2, "Lv %d: Death-Resistant 20 adds +20%% bot HP" % lv)
		check(foe.get_node("Controller").skill == T.skill_at(T.aim_progress(lv, 0.5, true)), "Lv %d: enemies add the player's form" % lv)
		if lv == 16:
			var err0: float = foe.get_node("Controller").skill.err
			p.kills = 6; p.deaths = 0
			for i in 15: await physics_frame
			check(foe.get_node("Controller").skill.err < err0, "a kill lead sharpens enemy aim live (%.2f -> %.2f deg)" % [err0, foe.get_node("Controller").skill.err])
			p.kills = 0; p.deaths = 6
			for i in 15: await physics_frame
			check(foe.get_node("Controller").skill.err > err0 and mate.get_node("Controller").skill == T.skill(lv), "a death streak eases it, teammates unchanged (%.2f deg)" % foe.get_node("Controller").skill.err)
			p.deaths = 0
			# an enemy under the crosshair: its name carries the bot level
			# third-person camera: put the enemy on the crosshair ray itself, chest high
			var cam: Camera3D = p.get_viewport().get_camera_3d()
			foe.get_node("Controller").set_physics_process(false); foe.set_physics_process(false)
			foe.global_position = cam.global_position - cam.global_basis.z * 9.0 - Vector3.UP * 1.0
			foe.aim_yaw = p.aim_yaw + PI
			for i in 10: await physics_frame
			check(m.hud.aim_target == foe, "aiming at an enemy bot shows its name")
			check(mate.get_node("Tag").text.ends_with("Lv 16"), "teammate tags carry the bot level (%s)" % mate.get_node("Tag").text)
			await _shot("bot_level_tag.png")
		m.over = true

	# ---------------- the match end records the form; the end screen shows the balance
	prof.level = 16
	prof.bot_form = 0.0
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 10: await physics_frame
	var me = current_scene
	me.player.kills = 18; me.player.deaths = 2
	me.score = [3, 25]
	me._end()
	check(prof.bot_form > 0.3 and is_equal_approx(prof.bot_form, T.next_form(0.0, 18, 2, true)), "a dominant win raises the form (%.2f)" % prof.bot_form)
	check(game.last_result.bot_level == 16 and game.last_result.bot_form_before == 0.0, "the result carries the bot level and the form change")
	await create_timer(3.3).timeout
	for i in 5: await process_frame
	var end = current_scene
	check(end.balance_label != null and end.balance_label.is_visible_in_tree() and end.balance_label.text.replace("\n", "   ") == "BOTS  LV 16   NEXT MATCH   TOUGHER", "end screen: %s" % (end.balance_label.text.replace("\n", " / ") if end.balance_label else "none"))
	var vr: Rect2 = root.get_visible_rect()
	var br: Rect2 = end.balance_label.get_global_rect() if end.balance_label else Rect2()
	var rows_r: Rect2 = end.view.node(end.view.find_path("Scroll View")).get_global_rect()
	var title_r: Rect2 = end.view.widgets[end.view.find_path("Label - Title")].get_global_rect()
	check(vr.encloses(br) and not br.intersects(rows_r) and not br.intersects(title_r), "the balance line is on screen, clear of the rows and the title (%s)" % ("side panel" if "\n" in end.balance_label.text else "title strip"))
	await _shot("end_bot_balance.png")

	# ---------------- in play: the same bot at Lv 1 and Lv 31 (same rifle, no skill, no form)
	var hits_by := []
	for lv in [1, 16, top]:
		prof.level = lv
		prof.bot_form = 0.0
		game.settings.bots_per_team = 1
		change_scene_to_file("res://game/match.tscn")
		await scene_changed
		for i in 10: await physics_frame
		var m = current_scene
		var p = m.player
		var bots: Array = get_nodes_in_group("actors").filter(func(a): return a != p)
		var enemy = bots.filter(func(a): return a.team != p.team)[0]
		for a in bots:
			if a != enemy:
				a.get_node("Controller").set_physics_process(false); a.set_physics_process(false)
				a.global_position = Vector3(300, 50, 300)
		p.get_node("Controller").set_physics_process(false)
		p.max_hp = 1e9; p.hp = 1e9; p.max_shield = 0.0; p.shield = 0.0; p.invuln = 0.0
		enemy.loadout_ids = []; enemy.secondary_id = ""
		enemy.equip("weapon_001")
		enemy.skills = null
		var hits := [0]
		p.damaged.connect(func(amount, attacker, _h): if attacker == enemy and amount > 0.0: hits[0] += 1)
		# Compare levels at identical range and initial combat state. Earlier trials left
		# ammo, reload/bloom, scan, tracking and burst timers live between samples.
		m.set_process(false); p.set_physics_process(false)
		var c = enemy.get_node("Controller")
		c.set_physics_process(false); enemy.set_physics_process(false)
		for trial in 5:
			enemy.hp = enemy.max_hp; enemy.invuln = 0.0
			enemy.weapon.reset_for_spawn()
			enemy.aim_yaw = 0.0; enemy.aim_pitch = 0.0; enemy.velocity = Vector3.ZERO
			c.target = p; c.state = c.FIGHT
			c._think = 0.0; c._seen_t = 0.0; c._err_t = 0.0; c._err = Vector2.ZERO
			c._burst_t = 0.0; c._strafe_t = 0.0; c._strafe = 0.0; c._stuck_t = 0.0
			p.global_position = m.spawns[p.team][0].global_position
			for step in Engine.physics_ticks_per_second * 6:
				await physics_frame
				# Pair the random input per physics step: a landed hit draws extra RNG
				# (damage/voice/FX), which must not change the other level's aim samples.
				seed(12000 + trial * 1000 + step)
				p.hp = 1e9
				enemy.global_position = p.global_position + Vector3(15.0, 0.0, 0.0)
				var dt := 1.0 / Engine.physics_ticks_per_second
				c._physics_process(dt)
				enemy.move_input = Vector3.ZERO   # the duel holds both fighters at 15 m
				enemy._physics_process(dt)
		hits_by.append(hits[0])
		print("  Lv %d bot: %d hits in 5 x 6 s at 15 m" % [lv, hits[0]])
		m.over = true
	# G13: shots land on the original body box and head sphere, a bigger target than the old capsule,
	# so every level hits more and the ratio narrows; the order and a clear gap must hold
	check(hits_by[2] > hits_by[0] * 1.3 and hits_by[1] >= hits_by[0], "the last level's bot hits clearly more than the first's (%s)" % str(hits_by))

	# ---------------- lobby: the map panel names the bots' level and the balance (G12b)
	prof.level = 12
	prof.bot_form = 0.6
	game.settings.mode = "Team Deathmatch"
	change_scene_to_file("res://game/ui/screens/lobby.tscn")
	await scene_changed
	for i in 5: await process_frame
	var lobby = current_scene
	lobby._on_click("Button_DeathMatch", lobby.view.find_path("Button_DeathMatch"))
	for i in 3: await process_frame
	var desc: String = lobby.view.widgets[lobby.view.find_path("Middle_Task/Label_Map_Desc")].text
	check(lobby.view.node(lobby.view.find_path("MapPopPanel")).visible and desc.ends_with("Bots: Lv 12   Balance: TOUGHER"), "lobby map panel: %s" % desc.get_slice("\n", desc.count("\n")))
	await _shot("lobby_bot_line.png")
	prof.bot_form = -0.5
	check(lobby.bot_line() == "Bots: Lv 12   Balance: EASIER", "a struggling player sees EASIER")

	user_state.restore()
	print("BOT TIER TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

func _shot(name: String) -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless" or args.is_empty() or not args[-1].ends_with("/"): return
	DirAccess.make_dir_recursive_absolute(args[-1])
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[-1].path_join(name))
