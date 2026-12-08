extends SceneTree
## G24: the original respawn effects (Player.CreatePlayerSubEffectObjects / ShowRevivalEffect).
##  - ReviveEffect_Blue|Red: the local player's team chevron at 2.6 m, bobbing to 3.0 m on the
##    UpsideDown clip, for 3 s at the match start and after every respawn; bots get none; it hides
##    when the player dies; the shooting range (local play) has none;
##  - Misc/RevivalEffect: the particle ring at 0.65 m on every fighter's respawn (not the first
##    spawn), kept for the spawn protection and stopped when it ends (or a shot ends it early);
##  - the effect keeps all three of its systems at their prefab places (UnityFX builds the child
##    nodes from fx.json when the prefab has no imported scene);
##  - both run in a real match, and the death clears the effect.
##   godot --headless --path . --script tools/revive_fx_test.gd
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func wait(t: float) -> void:
	await create_timer(t).timeout

func _init() -> void:
	await process_frame
	var state = load("res://tools/test_state.gd").new(self)
	state.reset_fixture()
	var game = root.get_node("Game")
	var RM = load("res://game/fx/revive_marker.gd")

	# ---- the clip curve
	check(is_equal_approx(RM.height(0.0), 2.6) and is_equal_approx(RM.height(0.6666667), 3.0), "UpsideDown: 2.6 m at 0 s, 3.0 m at 0.67 s")
	check(is_equal_approx(RM.height(1.3333334), 2.6) and absf(RM.height(1.3333334 + 0.6666667) - 3.0) < 0.001, "the clip loops every 1.33 s")
	var mono := true
	for i in 20: mono = mono and RM.height(i * 0.0333) <= RM.height((i + 1) * 0.0333) + 0.0001
	check(mono, "it rises smoothly to the top")

	# ---- a match
	game.settings.map = "Map010_Net"; game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 3; game.settings.kill_limit = 999
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 10: await physics_frame
	var m = current_scene
	var p = m.player
	var mk = p.get_node_or_null("ReviveMarker")
	check(mk != null and mk.visible and mk.playing(), "the player's chevron shows at the match start")
	check(mk != null and mk.position.y >= 2.6 and mk.position.y <= 3.0, "it floats 2.6 - 3.0 m above the player (%.2f)" % (mk.position.y if mk else -1.0))
	var col: Color = mk.material_override.albedo_color if mk else Color.BLACK
	check(col.is_equal_approx(RM.BLUE if p.team == 1 else RM.RED), "it wears the player's team colour (team %d)" % p.team)
	var bots_clear := true
	for a in get_nodes_in_group("actors"):
		if a != p: bots_clear = bots_clear and a.get_node_or_null("ReviveMarker") == null
	check(bots_clear, "bots get no chevron (the original shows it to the local player only)")
	check(not p.revival_fx_active(), "no revival ring on the first spawn")
	await wait(3.2)
	check(not mk.visible and not mk.playing(), "the chevron hides after 3 s")

	# ---- a bot's respawn
	var bot = null
	for a in get_nodes_in_group("actors"):
		if a != p and a.team != p.team: bot = a; break
	bot.invuln = 0.0
	bot.take_damage(99999.0, p, false, "test")
	check(not bot.alive, "the bot died")
	var t := 0.0
	while not bot.alive and t < 8.0:
		await physics_frame; t += 1.0 / 60.0
	check(bot.alive and bot.revival_fx_active(), "a respawned bot wears the revival ring")
	var fx = bot._revival_fx
	check(fx != null and fx.get_parent() == bot and fx.position.is_equal_approx(Vector3(0, 0.65, 0)), "the ring sits 0.65 m up on the fighter")
	check(fx != null and fx.find_children("*", "CPUParticles3D", true, false).size() >= 3, "all three systems of the original effect are built (glow, rising ring, sparks)")
	var ring = fx.find_child("resurrection_02", true, false) if fx else null
	check(ring != null and ring.position.is_equal_approx(Vector3(0, -1, 0)) and (ring.basis * Vector3.BACK).is_equal_approx(Vector3.UP),
		"the ring starts at the feet and rises (its prefab transform: 1 m down, turned to emit upwards)")
	check(bot.get_node_or_null("ReviveMarker") == null, "still no chevron on the bot")
	t = 0.0
	while bot.invuln > 0.0 and t < 4.0:
		await physics_frame; t += 1.0 / 60.0
	await physics_frame
	check(not bot.revival_fx_active(), "the ring stops when the spawn protection ends (%.2f s)" % t)
	await wait(2.5)
	check(not is_instance_valid(fx), "its particles finish and the effect frees itself")

	# ---- the player's respawn, a shot ends the protection and the ring
	p.invuln = 0.0
	p.take_damage(99999.0, bot, false, "test")
	check(not p.alive and not mk.visible, "the player died; the chevron is hidden")
	t = 0.0
	while not p.alive and t < 9.0:
		await physics_frame; t += 1.0 / 60.0
	await physics_frame
	check(p.alive and mk.visible and mk.playing(), "the chevron shows again after the respawn")
	check(p.revival_fx_active(), "the player wears the revival ring too")
	p.weapon.ammo = maxi(p.weapon.ammo, 5)
	p.trigger = true
	for i in 6: await physics_frame
	p.trigger = false
	check(p.invuln == 0.0 and not p.revival_fx_active(), "firing ends the protection and the ring")
	# ---- death mid-protection
	await wait(5.5)
	var b2 = null
	for a in get_nodes_in_group("actors"):
		if a != p and a.alive and a.team != p.team: b2 = a; break
	b2.invuln = 0.0
	b2.take_damage(99999.0, p, false, "test")
	t = 0.0
	while not b2.alive and t < 8.0:
		await physics_frame; t += 1.0 / 60.0
	await physics_frame
	var f2 = b2._revival_fx
	b2.invuln = 0.0
	b2._die(p, "test", false)
	check(not b2.revival_fx_active() and is_instance_valid(f2) and f2._stopped, "dying ends the ring at once")

	# ---- the shooting range is local play in the original: no chevron
	game.settings.map = "Map_Train"; game.settings.mode = "Shooting Range"
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 10: await physics_frame
	var tm = current_scene
	check(tm.is_training and tm.player.get_node_or_null("ReviveMarker") == null, "no chevron in the shooting range (local play)")
	game.settings.map = "Map010_Net"; game.settings.mode = "Team Deathmatch"

	state.restore()
	print("REVIVE FX TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
