extends SceneTree
## Real match events: live scores, confirmed damage feedback and burst/pause feed lifecycle.
var failures := 0
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	var game = root.get_node("Game")
	var saved: Dictionary = game.settings.duplicate(true)
	var mouse := Input.mouse_mode
	game.settings.map = "Map010_Net"; game.settings.mode = "Team Deathmatch"
	game.settings.avatar = "epuip_002"; game.settings.loadout = ["weapon_001"]
	game.settings.bots_per_team = 1; game.settings.kill_limit = 999
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 6: await physics_frame
	var m = current_scene
	m.set_process(false)
	for a in get_nodes_in_group("actors"):
		a.set_physics_process(false); a.get_node("Controller").set_physics_process(false)
	var hud = m.hud
	hud.set_process(false)
	var player = m.player
	var enemy = m.roster().filter(func(a): return a.team != player.team)[0]
	player.invuln = 0.0
	enemy.invuln = 0.0
	Input.action_press("scoreboard")
	hud._update_board()
	var grid: GridContainer = hud.board.get_child(0)
	var index: int = m.roster().find(player)
	var kills: Label = grid.get_child(4 + index * 4 + 2)
	var deaths: Label = grid.get_child(4 + index * 4 + 3)
	player.kills = 7; player.deaths = 3
	hud._update_board()
	check(kills.text == "7" and deaths.text == "3", "open scoreboard updates live kills and deaths")
	check(hud.board.get_child(0) == grid, "unchanged roster keeps existing scoreboard controls")
	Input.action_release("scoreboard"); hud._update_board()
	check(not hud.board.visible, "scoreboard closes on release")
	await process_frame
	Input.action_press("scoreboard"); hud._update_board()
	check(hud.board.visible and is_instance_valid(grid) and hud.board.get_child(0) == grid, "reopening scoreboard reuses rows")
	Input.action_release("scoreboard"); hud._update_board()
	hud._process(0.0); hud.hit_fx.t = hud.hit_fx.LIFE
	player.take_damage(0.25, enemy, false, "weapon_001")
	hud._process(0.0)
	check(hud.hit_fx.active(), "confirmed sub-half-point hit gives immediate feedback")
	hud.hit_fx.t = hud.hit_fx.LIFE
	var shield_before: float = player.shield
	player.take_damage(5.0, enemy, false, "weapon_001")
	player.shield = shield_before   # shield restore in the same display frame
	hud._process(0.0)
	check(hud.hit_fx.active(), "same-frame restoration cannot hide a confirmed hit")
	hud.hit_fx.t = hud.hit_fx.LIFE
	player.hp -= 5.0   # max-health buff expiry, not a damage event
	hud._process(0.0)
	check(not hud.hit_fx.active(), "stat adjustment does not create a false hit flash")
	hud.hit_fx.t = hud.hit_fx.LIFE
	player.invuln = 2.0
	player.take_damage(10.0, enemy, false, "weapon_001")
	hud._process(0.0)
	check(not hud.hit_fx.active(), "spawn protection produces no damage feedback")
	player.invuln = 0.0
	hud._hit_t = 0.0
	enemy.take_damage(1.0, player, true, "weapon_001")
	check(hud._hit_t > 0.0 and hud._hit_head, "confirmed outgoing headshot keeps its hit marker")
	for i in 14: hud.kill_feed(player, enemy, "weapon_001", false)
	check(hud.feed.get_child_count() == 5, "same-frame kill burst keeps only five feed rows")
	await process_frame
	var row: Label = hud.feed.get_child(hud.feed.get_child_count() - 1)
	var timer: Timer = row.get_child(0)
	timer.start(0.12)
	paused = true
	await create_timer(0.25, true).timeout
	check(is_instance_valid(row) and not row.is_queued_for_deletion(), "paused game preserves kill-feed lifetime")
	paused = false
	await create_timer(0.2).timeout
	await process_frame
	check(not is_instance_valid(row), "feed timer resumes and removes its row")
	m.queue_free(); await process_frame
	game.settings = saved; Input.mouse_mode = mouse
	Input.action_release("scoreboard")
	print("HUD COMBAT FEEDBACK: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
