extends SceneTree
# Shooting Range test: player auto-aims at the nearest target and fires; checks spawns, hits, score,
# multiplier, stage weapons, pickups, end screen and rewards. -- [shot.png] [seconds]
var fails := 0
func expect(c: bool, w: String) -> void:
	print(("  ok   " if c else "  FAIL ") + w)
	if not c: fails += 1
func _init():
	await process_frame
	var a = OS.get_cmdline_user_args()
	var shot: String = a[0] if a.size() > 0 else ""
	var secs: float = float(a[1]) if a.size() > 1 else 45.0
	var game = root.get_node("Game"); var prof = root.get_node("Profile")
	# G24: a fixture save, the player's own restored at the end (the test used to reset and save over it)
	var state = load("res://tools/test_state.gd").new(self)
	state.reset_fixture()
	# the day's first finished match also pays the daily mission (Profile.daily_finish_reward, 2000
	# gold); it is not a shooting range reward, so it is taken as already claimed here
	prof.daily_day = Time.get_date_string_from_system()
	game.settings.mode = "Shooting Range"; game.settings.map = "Map_Train"; game.settings.difficulty = 0
	game.settings.loadout = ["weapon_001"]; game.settings.weapon = "weapon_001"
	change_scene_to_file("res://game/match.tscn")
	for i in 10: await physics_frame
	var m = current_scene
	expect(m.name == "Match" and m.is_training and m.training != null, "match runs in Shooting Range mode")
	var p = m.player
	p.get_node("Controller").queue_free()
	await process_frame
	Engine.time_scale = 3.0
	var t := 0.0; var max_targets := 0; var shot_done := false; var stage_weapons := {}
	var picked := false
	var picked_weapon := ""
	var weapon_after_pickup := ""
	var pick_t := -1.0
	while t < secs and not m.over:
		await physics_frame
		t += 1.0 / 60.0 * Engine.time_scale
		var tr = m.training
		var best = null; var bd := INF
		for x in tr.targets:
			if is_instance_valid(x) and not x._falling:
				var dd: float = p.global_position.distance_to(x.global_position)
				if dd < bd: bd = dd; best = x
		max_targets = maxi(max_targets, tr.targets.size())
		for pk in tr.pickups: stage_weapons[pk.weapon] = true
		if best:
			var aim: Vector3 = best.global_position + Vector3.UP * 1.0
			var d: Vector3 = (aim - p.eye()).normalized()
			p.aim_yaw = atan2(-d.x, -d.z); p.aim_pitch = asin(d.y)
			p.aim_from = p.eye(); p.aim_to = aim + d * 2.0
			p.trigger = true
		else:
			p.trigger = false
		if not picked and t > 8.0 and tr.pickups.size() > 0:
			picked_weapon = tr.pickups[0].weapon
			p.global_position = tr.pickups[0].node.global_position   # walk onto a pedestal
			picked = true
			pick_t = t
		if picked and weapon_after_pickup == "" and t > pick_t + 0.5:
			weapon_after_pickup = p.weapon_id
		if shot != "" and not shot_done and t > 12.0:
			shot_done = true
			root.get_texture().get_image().save_png(shot)
	var tr2 = m.training
	# the pedestal check must look at the weapon right after pickup, later stages may give another one

	print("targets max=", max_targets, " hits=", tr2.hits, " total=", tr2.total, " level=", tr2.level, " stage=", tr2.stage, " weapon=", p.weapon_id, " stage_weapons=", stage_weapons.keys())
	expect(max_targets > 0, "targets spawn")
	expect(tr2.hits > 0 and tr2.total > 0, "targets are destroyed and score counts (%d hits, %d pts)" % [tr2.hits, tr2.total])
	expect(stage_weapons.size() > 0, "stage weapons appear on pedestals")
	expect(picked and picked_weapon != "" and weapon_after_pickup == picked_weapon, "walking onto a pedestal gives its weapon (%s -> %s)" % [picked_weapon, weapon_after_pickup])
	Engine.time_scale = 1.0
	var g0: int = prof.gold
	var final_total: float = tr2.total
	m.end_training(true)
	for i in 240: await process_frame
	expect(current_scene and current_scene.name == "end", "end screen shown")
	var rw: Dictionary = game.last_result.rewards
	var expected_gold: int = 150 + ceili(int(ceil(final_total)) / 75.0)
	expect(rw.gold == expected_gold and prof.gold == g0 + expected_gold, "reward = 150 + ceil(score/75) = %d (got %d, profile +%d, rewards %s)" % [expected_gold, rw.gold, prof.gold - g0, rw])
	expect(rw.exp == 200, "finish exp = 200")
	expect(prof.train_runs_left() == 2, "daily rewarded runs left = 2/3")
	state.restore()
	print("TRAIN TEST: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
