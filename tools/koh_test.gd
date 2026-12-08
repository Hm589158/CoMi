extends SceneTree
## G6 King of the Hill: loads every KOH map and checks the original rules on the real match scene.
## godot --headless --path . --script tools/koh_test.gd [-- ar]
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	seed(6100)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var game = root.get_node("Game")
	var prof = root.get_node("Profile")
	game.settings.bots_per_team = 4
	game.settings.mode = "King of the Hill"
	for entry in game.KOH_MAPS:
		game.settings.map = entry.id
		change_scene_to_file("res://game/match.tscn")
		await scene_changed
		for i in 30: await physics_frame   # let the navigation map finish its first sync
		var m = current_scene
		var k = m.koh
		check(not m.over and m.player != null and m.is_koh and k != null, entry.id + " starts as KOH")
		if k == null: continue
		check(m.spawns[0].size() > 0 and m.spawns[1].size() > 0, entry.id + " team spawns")
		check(k.tower != null and k.tower_mesh != null and k.tower_anim != null, entry.id + " tower, mesh and animations")
		check(is_equal_approx(k.radius, 15.0), entry.id + " hill radius 15 (KOHRadius)")
		check(m.time_left > 238.0 and m.time_left <= 240.0, entry.id + " 240 s timer (%.1f)" % m.time_left)
		check(k.tower_mesh.material_override.resource_path.ends_with("qdd_g.material"), entry.id + " tower starts neutral")
		var hud = m.hud
		var panel: Control = hud.view.nodes[hud.view.find_path("TopCenterInfo_KOH")]
		var tdm: Control = hud.view.nodes[hud.view.find_path("TopCenterInfo")]
		check(panel.visible and not tdm.visible, entry.id + " HUD shows TopCenterInfo_KOH")
		var ray := PhysicsRayQueryParameters3D.create(k.center() + Vector3.UP * 2.0, k.center() + Vector3.DOWN * 6.0, 1 | 4)
		check(not m.player.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(), entry.id + " floor under the hill")
		var nav_p: Vector3 = k.bot_goal()
		check(nav_p.distance_to(k.center()) < k.radius + 3.0, entry.id + " bots get a navigable goal on the hill (%.1f m)" % nav_p.distance_to(k.center()))
		if entry.id != "Map010_Net_ModeKOH": continue
		# ---------------- scoring rules, deterministic (bots frozen far away, player teleported)
		var far: Vector3 = m.spawns[0][0].global_position
		for a in get_nodes_in_group("actors"):
			var c = a.get_node_or_null("Controller")
			if c: c.set_physics_process(false)
			a.set_physics_process(false)
			a.invuln = 999.0
			if a != m.player: a.global_position = far + Vector3(randf_range(-2, 2), 0, randf_range(-2, 2))
		k.set_process(false)
		m.player.global_position = k.center() + Vector3(2, 0.5, 0)
		var steps := func(sec: float):
			for i in int(sec * 10.0): k._process(0.1)
		k._tick_t = 0.0
		steps.call(4.0)
		check(k.points == [0, 0], "no points before holding 5 s")
		# exchanges run every 5 s from the match clock (original), so the first one that sees
		# the player held for 5 s comes 5..10 s after entering
		steps.call(6.2)
		check(k.points[1] == 10 and k.points[0] == 0, "BLUE +10 after holding the hill for 5 s (got %s)" % [k.points])
		check(k.state == 1 and k.last_status < 0, "tower state blue, blue coin on")
		check(absf(k.tower_anim.get_animation("change").length - 3.0) < 0.01, "Down_Up keeps its 3 s length (G18)")
		await create_timer(3.4).timeout   # Down_Up (3 s, the event at its end) then qdd_b
		check(k.tower_mesh.material_override.resource_path.ends_with("qdd_b.material"), "tower turns blue after Down_Up")
		check(hud.view.widgets[hud._koh_paths.Label_Hud_BlueScore].text == "10", "HUD blue score label")
		check(hud.view.nodes[hud._koh_paths.Image_Blue_Coin].is_visible_in_tree() and not hud.view.nodes[hud._koh_paths.Image_Red_Coin].visible,
			"HUD: only the blue coin shows on blue's bar")
		# two reds against one blue -> red +10
		var reds: Array = get_nodes_in_group("actors").filter(func(a): return a.team == 0)
		reds[0].global_position = k.center() + Vector3(-2, 0.5, 0)
		reds[1].global_position = k.center() + Vector3(0, 0.5, 2)
		steps.call(12.0)
		check(k.points[0] >= 10 and k.state == 2, "RED majority scores (diff x10) and takes the tower (%s)" % [k.points])
		check(k.find_children("*", "Node3D", false, false).filter(func(n): return n.visible).size() >= 3, "electricity arcs for actors on the hill")
		for r in reds: r.global_position = far
		# kills never score in KOH
		var before: Array = k.points.duplicate()
		var ms: Array = m.score.duplicate()
		var kills0: int = m.player.kills
		reds[2].invuln = 0.0
		reds[2].take_damage(99999.0, m.player, false, "weapon_001")
		check(m.player.kills == kills0 + 1 and m.score == ms and k.points == before, "kills do not add KOH points")
		# gift: blue crossing a multiple of 50 throws a bag; the player picks it up
		k.points[1] = 50
		var bags0: int = k.bags_spawned
		steps.call(5.2)
		check(k.bags_spawned == bags0 + 1, "KOH bag thrown when BLUE passes 50 (score %d)" % k.points[1])
		# G24: the bag spins on its own PickupItemSwing clip (one turn a second, looped)
		var bn: Node3D = k._bags[-1].node if not k._bags.is_empty() else null
		var ap = bn.get_node_or_null("Animation") if bn else null
		var spin_ok := false
		if ap and ap.is_playing() and ap.current_animation == "PickupItemSwing":
			var q0: Quaternion = bn.quaternion
			ap.advance(0.25)
			var turn := rad_to_deg(q0.angle_to(bn.quaternion))
			spin_ok = absf(turn - 90.0) < 3.0 and ap.get_animation("PickupItemSwing").loop_mode == Animation.LOOP_LINEAR
		check(spin_ok, "the bag spins on PickupItemSwing: 90 deg in 0.25 s, looped")
		var g0: int = prof.gold; var c0: int = prof.crystal
		for i in 60: k._process(0.05)
		for bag in k._bags:
			if not bag.flying: m.player.global_position = bag.node.global_position - Vector3.UP * k.BAG_Y_OFFSET
		for i in 5: k._process(0.05)
		check(prof.gold > g0 or prof.crystal > c0, "bag pays gold/crystal to the player (gold %d->%d, crystal %d->%d)" % [g0, prof.gold, c0, prof.crystal])
		m.player.global_position = k.center() + Vector3(2, 0.5, 0)
		# hill moves at 150 (Map010 has three positions)
		var c_before: Vector3 = k.center()
		k.points[1] = 140
		steps.call(10.4)   # the player may have left the hill for the bag: allow a full 5 s hold + one exchange
		check(k.moved_count == 1 and k.center().distance_to(c_before) > 5.0, "hill moves when BLUE reaches 150")
		check(hud.view.nodes[hud._koh_paths.settle_accounts].visible, "HUD 'Hill has been moved'")
		k.points[1] = 200
		m.player.global_position = k.center() + Vector3(2, 0.5, 0)
		steps.call(10.4)
		check(k.moved_count == 1, "hill moves only once per team")
		# win at 300
		k.points[1] = 295
		steps.call(5.2)
		check(k.points[1] == 300 and m.over, "BLUE wins at 300 (capped)")
		for i in 240: await process_frame
		check(game.last_result.get("won", false) and game.last_result.get("mode", "") == "King of the Hill" and game.last_result.score[1] == 300,
			"EndUI result: victory, KOH score %s" % [game.last_result.get("score")])
	# ---------------- bots alone play for 40 s and must contest the hill
	game.settings.map = "Map013_Net_ModeKOH"
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	var m2 = current_scene
	# Contested majority rules are tested above. This phase checks real bot navigation
	# and holding the hill; an accidental 4v4 tie is a valid outcome, not an AI failure.
	for a in get_nodes_in_group("actors"):
		if a.team != m2.player.team:
			a.get_node("Controller").set_physics_process(false)
			a.set_physics_process(false)
			a.global_position = m2.koh.center() + Vector3(200,0,200)
	m2.player.get_node("Controller").queue_free()
	var bc = load("res://game/core/bot_controller.gd").new(); bc.name = "Controller"; m2.player.add_child(bc)
	var t := 0.0
	while t < 40.0 and current_scene == m2:
		await physics_frame
		t += 1.0 / 60.0
	if m2.koh.points[m2.player.team] == 0:
		for a in get_nodes_in_group("actors"):
			if a.team == m2.player.team:
				var controller = a.get_children().filter(func(n): return n.get_script() and n.get_script().resource_path.ends_with("bot_controller.gd"))[0]
				print("KOH BOT ",a.display_name," pos=",a.global_position," hill=",m2.koh.center()," goal=",controller.agent.target_position," state=",controller.state," velocity=",a.velocity," move=",a.move_input)
	check(m2.koh.points[m2.player.team] > 0, "bots navigate to and capture an uncontested hill in 40 s (score %s)" % [m2.koh.points])
	user_state.restore()
	print("KOH TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
