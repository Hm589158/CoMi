extends SceneTree
## G11 tasks: mode tasks (TaskConfig 1-12), repeating tasks (1001-1012), the daily mission, and their
## lobby / HUD / end-screen display, on a real match scene.
## godot --headless --path . --script tools/tasks_test.gd [-- ar]
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	seed(11)
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var game = root.get_node("Game")
	var prof = root.get_node("Profile")
	# a caller with its own state and no save on disk: all of it must come back untouched
	var had_save := FileAccess.file_exists("user://player.cfg")
	var caller := {"gold": prof.gold, "level": prof.level, "daily_day": prof.daily_day, "mode_tasks": prof.mode_tasks.duplicate(true),
		"stats": game.stats.duplicate(true), "last_result": game.last_result.duplicate(true), "settings": game.settings.duplicate(true)}
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()

	# ---------------- data and rules (Profile)
	check(prof.task_info(1).Desc == "Get 10 kills." and prof.task_info(1).Gold == 100 and prof.task_info(1012).Desc == "Godlike!", "TaskConfig loaded")
	var db = load("res://game/data/db.gd")   # class scripts by load(): see AGENTS.md
	check(db.DAILY_TASKS[0].Stage1RewardCount == "2000" and db.DAILY_TASKS[0].Stage1RewardType == "1", "DailyTaskConfig: finish a game -> 2000 gold")
	prof.mode_tasks = {}
	var t: Dictionary = prof.mode_task("Team Deathmatch")
	check(int(t.type) >= 1 and int(t.type) <= 12 and int(t.count) == 0, "a mode gets a random task 1-12 (%d)" % int(t.type))
	check(prof.mode_task("Shooting Range").is_empty(), "the Shooting Range has no task (Local mode)")
	prof.mode_tasks["Team Deathmatch"] = {"type": 1, "count": 8}
	var g0: int = prof.gold
	var done: Array = prof.task_message("Team Deathmatch", "kill")
	check(done.is_empty() and int(prof.mode_tasks["Team Deathmatch"].count) == 9, "Get 10 kills: 9/10")
	done = prof.task_message("Team Deathmatch", "kill")
	check(done.size() == 1 and int(done[0].type) == 1 and not done[0].loop, "10/10 completes the task")
	check(prof.gold - g0 == 100, "and pays its 100 CASH (+%d)" % (prof.gold - g0))
	check(int(prof.mode_tasks["Team Deathmatch"].count) == 0, "a new random task replaces it")
	prof.mode_tasks["King of the Hill"] = {"type": 4, "count": 0}
	prof.task_message("King of the Hill", "kill")
	check(int(prof.mode_tasks["King of the Hill"].count) == 0, "a kill does not advance a headshot task")
	prof.task_message("King of the Hill", "headshot")
	check(int(prof.mode_tasks["King of the Hill"].count) == 1, "a headshot hit does (Task_Headshot50)")
	g0 = prof.gold
	done = prof.task_message("King of the Hill", "headshot_kill")
	check(done.size() == 1 and done[0].loop and done[0].desc == "Headshot!" and prof.gold - g0 == 10, "Headshot! pays 10 CASH at once (LoopTask 1001)")
	done = prof.task_message("King of the Hill", "headshot_kill")
	check(done.size() == 1, "repeating tasks renew at once")

	# ---------------- daily mission
	prof.daily_day = ""
	g0 = prof.gold
	check(prof.daily_finish_reward() == 2000 and prof.gold - g0 == 2000, "first finished match of the day: +2000 CASH")
	check(prof.daily_finish_reward() == 0, "only once a day")
	prof.daily_day = "2000-01-01"
	check(prof.daily_finish_reward() == 2000, "again on a new day")

	# ---------------- real match: every message from real combat events
	game.settings.map = "Map010_Net"
	game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 4
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 10: await physics_frame
	var m = current_scene
	var p = m.player
	check(m.tasks != null and m.tasks.mode == "Team Deathmatch", "the match tracks tasks")
	for a in get_nodes_in_group("actors"):
		var c = a.get_node_or_null("Controller")
		if c: c.set_physics_process(false)
		a.set_physics_process(false)
		a.invuln = 0.0
	var enemies: Array = get_nodes_in_group("actors").filter(func(a): return a.team != p.team)
	var got := []
	m.tasks.task_completed.connect(func(x): got.append(int(x.type)))
	var kill := func(e, raw: float, head: bool, wid: String, pierce := false):
		e.hp = e.max_hp
		e.take_damage(raw, p, head, wid, pierce)
		await process_frame
		await process_frame
	# headshot kill with a gun: Headshot! (1001), plus the headshot hit and the kill counters
	prof.mode_tasks["Team Deathmatch"] = {"type": 4, "count": 0}
	await kill.call(enemies[0], 9999.0, true, "weapon_001")
	check(1001 in got, "headshot kill -> Headshot!")
	check(1002 in got, "a killing blow over 1000 damage -> Crushing Blow!")
	check(int(prof.mode_tasks["Team Deathmatch"].count) == 1, "the headshot hit advances Task_Headshot50")
	got.clear()
	# knife kill, not a one-shot
	prof.mode_tasks["Team Deathmatch"] = {"type": 8, "count": 0}
	enemies[1].shield = 0.0
	enemies[1].hp = 10.0
	enemies[1].take_damage(50.0, p, false, "weapon_007")
	for i in 2: await process_frame
	check(int(prof.mode_tasks["Team Deathmatch"].count) == 1, "a knife kill advances Task_Kill6WithKnife (weapon_007, a knife)")
	check(not 1002 in got, "a 50-damage kill is not a Crushing Blow")
	check(1008 in got, "a second kill inside the combo window -> Double Kill!")
	got.clear()
	# killed on shield (piercing), with the player under 25 % HP
	p.hp = p.max_hp * 0.2
	enemies[2].hp = 20.0; enemies[2].shield = 50.0
	enemies[2].take_damage(30.0, p, false, "weapon_001", true)
	for i in 2: await process_frame
	check(1005 in got, "a kill through the shield -> Lethal Precision!")
	check(1003 in got, "a kill under 25 % HP -> Close One!")
	check(1009 in got, "third kill in the window -> Triple Kill!")
	p.hp = p.max_hp
	got.clear()
	# a fall after the player's hit: killed by the player (last attacker) but not a Crushing Blow
	got.clear()
	var ef = enemies[1]
	m._place(ef); ef.invuln = 0.0
	ef.take_damage(5.0, p, false, "weapon_001")
	ef.take_damage(99999.0, null, false, "fall")
	for i in 2: await process_frame
	check(not 1002 in got and ef.last_hit_raw == 0.0, "a fall is not a Crushing Blow (environmental damage)")
	# a task's EXP alone levelling the player shows on the end report
	var lv_before: int = prof.level
	prof.exp = prof.exp_to_next() - 1
	prof.add_reward(0, 5)
	check(prof.level == lv_before + 1, "task EXP can level up the player")
	got.clear()
	# revenge: an enemy kills the player, the player kills him back within 25 s
	var e3 = enemies[3]
	p.take_damage(99999.0, e3, false, "weapon_001")
	for i in 2: await process_frame
	m._place(p)
	p.invuln = 0.0
	await kill.call(e3, 9999.0, false, "weapon_001")
	check(1007 in got, "killing my killer within 25 s -> Sweet Revenge!")
	got.clear()
	m._place(e3)
	e3.invuln = 0.0
	await kill.call(e3, 9999.0, false, "weapon_001")
	check(1006 in got, "the same enemy twice in a row -> Getting Personal!")
	got.clear()
	# hitting a cloaked enemy
	var e4 = enemies[0]
	m._place(e4); e4.invuln = 0.0
	e4.cloaked = true
	e4.take_damage(5.0, p, false, "weapon_001")
	e4.cloaked = false
	check(1004 in got, "hitting a cloaked enemy -> Unbelievable!")
	# the shield comes back after breaking: Task_ShieldRestoreAfterBroken9
	prof.mode_tasks["Team Deathmatch"] = {"type": 7, "count": 0}
	p.shield = 0.0
	p._since_hit = 99.0
	p.set_physics_process(true)
	for i in 3: await physics_frame
	p.set_physics_process(false)
	check(int(prof.mode_tasks["Team Deathmatch"].count) == 1 and p.shield > 0.0, "the shield regenerating after a break counts once")
	for i in 3: await physics_frame
	check(int(prof.mode_tasks["Team Deathmatch"].count) == 1, "and only once while it keeps regenerating")
	# a partial break: regeneration resuming after a hit counts too (ShieldOn on every restart)
	p.set_physics_process(false)
	p.shield = p.max_shield * 0.5
	p._since_hit = 0.0
	p.set_physics_process(true)
	for i in 2: await physics_frame
	p._since_hit = 99.0
	for i in 3: await physics_frame
	p.set_physics_process(false)
	check(int(prof.mode_tasks["Team Deathmatch"].count) == 2, "a half-broken shield regenerating counts as well (%d)" % int(prof.mode_tasks["Team Deathmatch"].count))
	# completing a mode task in the match opens FinishTaskPopPanel; repeating ones print yellow text
	prof.mode_tasks["Team Deathmatch"] = {"type": 1, "count": 9}
	m._place(e4); e4.invuln = 0.0
	await kill.call(e4, 9999.0, true, "weapon_001")
	for i in 3: await process_frame
	check(m.hud.task_view != null and m.hud.task_view.visible, "a finished mode task opens FinishTaskPopPanel")
	await _shot("task_in_match.png")
	check(m.tasks.completed.size() >= 1 and int(m.tasks.completed[-1].type) == 1, "the match remembers it for the end screen")
	check(m.hud.get_children().any(func(c): return c is Label and c.text == "Headshot!" and c.modulate.a > 0.5), "repeating tasks show their text (Headshot!)")
	# a burst longer than the five rows (200..40): every event pays, each row keeps one readable text
	g0 = prof.gold
	var burst_gold := 0
	var burst := ["kill_on_shield", "headshot_kill", "seckill", "low_hp_kill", "kill_one_twice", "revenge", "hit_invisible"]
	prof.mode_tasks["Team Deathmatch"] = {"type": 1, "count": 0}
	for msg in burst: burst_gold += int(prof.task_info(prof.LOOP_TASKS[msg]).Gold)
	for msg in burst: m.tasks._send(msg)
	check(prof.gold - g0 == burst_gold, "a burst of 7 repeating tasks pays all of them (+%d of %d)" % [prof.gold - g0, burst_gold])
	await process_frame
	var ys := []
	for y in m.hud.task_rows:
		var l = m.hud.task_rows[y]
		if is_instance_valid(l) and not l.is_queued_for_deletion(): ys.append(int(round(l.position.y)))
	var live: Array = m.hud.get_children().filter(func(c): return c is Label and c.z_index == 2002 and not c.is_queued_for_deletion())
	var distinct := true
	for i in ys.size():
		for j in range(i + 1, ys.size()):
			if absi(ys[i] - ys[j]) < 20: distinct = false
	check(ys.size() == 5 and live.size() == 5 and distinct, "the wrapped burst keeps 5 distinct rows (%d labels at %s)" % [live.size(), str(ys)])
	await _shot("task_burst.png")
	# end of match: daily mission + task panel
	prof.daily_day = ""
	m._end()
	check(int(game.last_result.daily_gold) == 2000 and game.last_result.tasks_done.size() >= 1, "the match end pays the daily mission and reports the tasks")
	check(int(game.last_result.rewards.levels) >= 1, "level-ups from task rewards reach the end report (%d)" % int(game.last_result.rewards.levels))
	await create_timer(3.3).timeout
	for i in 5: await process_frame
	var end = current_scene
	var box: String = end.view.find_path("Panel - task info")
	check(box != "" and end.view.node(box).visible, "the end screen shows Panel - task info")
	await _shot("task_end_screen.png")
	check(end.view.widgets[box + "/Label - task desc"].text.begins_with("Get 10 kills.") and end.view.node(box + "/Sprite - kuang/Sprite - select").visible, "with the finished task ticked (%s)" % end.view.widgets[box + "/Label - task desc"].text)
	# lobby: MapPopPanel/TaskInfo shows the mode's task
	prof.level = maxi(prof.level, 3)
	change_scene_to_file("res://game/ui/screens/lobby.tscn")
	await scene_changed
	for i in 5: await process_frame
	var lobby = current_scene
	lobby._on_click("Button_KingOfHill", lobby.view.find_path("Button_KingOfHill"))
	for i in 3: await process_frame
	var tbox: String = lobby.view.find_path("MapPopPanel/TaskInfo")
	var kt: Dictionary = prof.mode_task("King of the Hill")
	check(lobby.view.node(tbox).visible and lobby.view.widgets[tbox + "/Label_Task_Desc"].text == prof.task_info(int(kt.type)).Desc, "the map panel shows the mode's task")
	check(lobby.view.widgets[tbox + "/Label_Task_MissionProgress"].text == "[%d/%d]" % [int(kt.count), prof.task_total(int(kt.type))], "with its progress")
	await _shot("task_lobby.png")

	# ---------------- Shooting Range: no tasks, but a finished run is a finished battle
	for case in [["finished", true, "", 2000], ["abandoned", false, "", 0], ["already rewarded today", true, "today", 0]]:
		prof.daily_day = Time.get_date_string_from_system() if case[2] == "today" else ""
		game.settings.mode = "Shooting Range"
		game.settings.map = "Map_Train"
		change_scene_to_file("res://game/match.tscn")
		await scene_changed
		for i in 5: await physics_frame
		var tm = current_scene
		check(tm.tasks == null, "%s range run: no task tracker (Local mode)" % case[0])
		g0 = prof.gold
		tm.end_training(case[1])
		var r: Dictionary = game.last_result
		check(int(r.daily_gold) == case[3] and r.tasks_done.is_empty(), "%s range run: daily mission %d" % [case[0], int(r.daily_gold)])
		check(prof.daily_day == Time.get_date_string_from_system() or not case[1], "%s range run: the day is %s" % [case[0], "claimed" if case[1] else "left open"])
		if not case[1]: check(prof.daily_day == "", "an abandoned run does not claim the day")
		await create_timer(3.3).timeout
		for i in 3: await process_frame

	# ---------------- restore
	user_state.restore()
	check(prof.gold == caller.gold and prof.level == caller.level and prof.daily_day == caller.daily_day and prof.mode_tasks == caller.mode_tasks, "the caller's profile is restored")
	check(game.stats == caller.stats and game.last_result == caller.last_result and game.settings == caller.settings, "the caller's stats, last result and settings are restored")
	check(FileAccess.file_exists("user://player.cfg") == had_save, "the caller's save file is restored (%s)" % ("present" if had_save else "absent"))
	print("TASKS TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

## Vulkan runs: screenshots into the folder given as the last argument (-- ar log/QA_G11/).
func _shot(name: String) -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless" or args.is_empty() or not args[-1].ends_with("/"): return
	DirAccess.make_dir_recursive_absolute(args[-1])
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[-1].path_join(name))
