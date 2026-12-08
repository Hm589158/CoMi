extends SceneTree
## N3 LAN King of the Hill and Drop the Bomb, end to end with two processes on this machine (this
## one hosts blue; it starts tools/net_objective_peer.gd as the red player and collects its CHECK lines):
##   godot --headless --path . --script tools/net_objective_test.gd
## The room offers both modes and their own maps. KOH: his standing in the hill scores red on the
## host (and on his machine), a bag the host throws flies on both and pays him when he takes it,
## the hill moves on both at 150, red's 300 ends the match for both. BOMB: he touches it and the
## host makes him the carrier, it goes off in the blue base (red 1, his reward and his trip back to a
## spawn on his machine), back at its base, he takes it again and dies: it drops on both; time runs
## out: red wins 1-0 on both, back to the room.

var fails := 0
var net
var game
var _pipe: FileAccess
var _err: FileAccess
var _pid := 0
var _buf := ""
var peer_lines: Array = []

func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _read_peer() -> void:
	if _pipe == null: return
	while true:
		var b := _pipe.get_buffer(4096)
		if b.is_empty(): break
		_buf += b.get_string_from_utf8()
	if _err:
		while true:
			var e := _err.get_buffer(4096)
			if e.is_empty(): break
			for l in e.get_string_from_utf8().split("\n"):
				if (l.contains("ERROR") or l.contains("SCRIPT")) and not l.contains("leaked") and not l.contains("still in use") and not l.contains("PagedAllocator"):
					print("  peer-err: " + l)
	var lines := _buf.split("\n")
	_buf = lines[lines.size() - 1]
	for i in lines.size() - 1:
		var l: String = lines[i]
		if l.begins_with("CHECK") or l.begins_with("PEER"):
			print("  peer: " + l)
			peer_lines.append(l)
			if l.begins_with("CHECK FAIL"): fails += 1

func wait_until(cond: Callable, limit: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call() and Time.get_ticks_msec() - t0 < limit * 1000.0:
		await process_frame
		_read_peer()
	return cond.call()

func peer_said(prefix: String) -> bool:
	for l in peer_lines:
		if l.begins_with(prefix): return true
	return false

func in_match() -> bool:
	return current_scene != null and current_scene.get("net_match") == true and current_scene.can_process()

var guard := []
func _guard() -> void:
	for a in guard:
		if is_instance_valid(a) and a.alive: a.invuln = 999.0

var peer_id := 0

func _init() -> void:
	await process_frame
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	load("res://game/core/edition.gd").force(0)
	net = root.get_node("Net")
	game = root.get_node("Game")
	root.get_node("Profile").player_name = "HostO"
	change_scene_to_file("res://game/ui/screens/lan.tscn")
	await process_frame
	await process_frame
	current_scene._on_host()
	check(net.KOH in net.modes() and net.BOMB in net.modes(), "a LAN room offers King of the Hill and Drop the Bomb")
	check(net.maps_for(net.KOH)[0].id.ends_with("_ModeKOH") and net.maps_for(net.BOMB)[0].id.ends_with("_ModeBOMB"),
		"each with its own maps")
	var pipes := OS.execute_with_pipe(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tools/net_objective_peer.gd"], false)
	if pipes.is_empty():
		check(false, "the second player starts")
		_finish(user_state); return
	_pipe = pipes.stdio; _err = pipes.stderr; _pid = pipes.pid
	check(await wait_until(func(): return net.players.size() == 2, 40.0), "the second player joins the room")
	for id in net.players:
		if id != 1: peer_id = id
	await wait_until(func(): return peer_said("CHECK ok   ROOM") or peer_said("CHECK FAIL ROOM"), 10.0)
	await _koh()
	await _bomb()
	await wait_until(func(): return peer_said("PEER DONE"), 15.0)
	check(peer_said("PEER DONE fails=0"), "the second player's checks all passed")
	net.leave()
	_finish(user_state)

func _start(mode: String) -> Object:
	net.set_room("mode", mode)
	net.set_room("map", 0)
	net.set_room("bots", false)
	check(net.room.mode == mode and net.make_roster().size() == 2, "%s: 1 against 1 with bots off" % mode)
	net.start()
	check(await wait_until(in_match, 90.0), "%s: both load, the match starts" % mode)
	return current_scene

# ---------------------------------------------------------------- King of the Hill
func _koh() -> void:
	var m = await _start(net.KOH)
	var k = m.koh
	var puppet = m.net.by_peer.get(peer_id)
	check(m.is_koh and k != null and not k.net_view and m.net.ext == k and puppet != null and puppet.team == 0,
		"KOH: the host runs the hill; his fighter is red")
	guard = [m.player, puppet]
	m.player.get_node("Controller").set_physics_process(false)
	_away_from(m, m.player, k.center(), k.radius + 6.0)
	# ---- his skills (TURRET, CLOAK): his button asks, the host uses them, every machine plays them
	check(puppet.skills.count() == 2, "SKILLS: his skills are in the roster")
	check(await wait_until(func(): _guard(); return puppet.skills.turret != null and is_instance_valid(puppet.skills.turret), 15.0),
		"SKILLS: his turret is built here")
	var tur = puppet.skills.turret
	await wait_until(func(): _guard(); return peer_said("PEER turret up") or peer_said("CHECK FAIL SKILLS"), 10.0)
	tur.take_damage(99999.0, m.player)
	check(tur.dead, "SKILLS: it breaks here (blue's shots)")
	check(await wait_until(func(): _guard(); return puppet.cloaked, 15.0), "SKILLS: he cloaks here")
	check(await wait_until(func(): _guard(); return k.points[0] >= 10, 30.0), "KOH HOLD: his standing in the hill scores red here (%s)" % str(k.points))
	await wait_until(func(): _guard(); return peer_said("CHECK ok   KOH HOLD") or peer_said("CHECK FAIL KOH HOLD"), 10.0)
	# a red bag
	k._spawn_bag(2)
	check(k.bag_count() == 1, "KOH BAG: a red bag flies out of the tower")
	check(await wait_until(func(): _guard(); return k.bag_count() == 0, 30.0), "KOH BAG: he takes it here")
	await wait_until(func(): _guard(); return peer_said("PEER koh bag") or peer_said("CHECK FAIL KOH BAG"), 10.0)
	# red at 140: the next 10 points move the hill
	k.points[0] = 140
	check(await wait_until(func(): _guard(); return k.moved_count >= 1, 30.0), "KOH MOVE: at 150 the hill moves (to %d)" % k.cur_index)
	await wait_until(func(): _guard(); return peer_said("CHECK ok   KOH MOVE") or peer_said("CHECK FAIL KOH MOVE"), 10.0)
	k.points[0] = 300
	m.koh_finished()
	check(m.over and game.last_result.lan and not game.last_result.won and game.last_result.score[0] == 300, "KOH END: red 300 wins")
	await _back_to_room()

# ---------------------------------------------------------------- Drop the Bomb
func _bomb() -> void:
	var m = await _start(net.BOMB)
	var b = m.bomb
	var puppet = m.net.by_peer.get(peer_id)
	check(m.is_bomb and b != null and not b.net_view and m.net.ext == b and puppet != null, "BOMB: the host runs the bomb")
	guard = [m.player, puppet]
	m.player.get_node("Controller").set_physics_process(false)
	_away_from(m, m.player, b.born.global_position, 8.0)
	check(await wait_until(func(): _guard(); return b.state == b.CARRIED and b.carrier == puppet, 30.0), "BOMB PICK: he is the carrier here")
	check(await wait_until(func(): _guard(); return b.points[0] == 1, 20.0), "BOMB SCORE: red 1 here (%s)" % str(b.points))
	check(await wait_until(func(): _guard(); return b.state == b.IDLE, 12.0), "BOMB: back at its base")
	await wait_until(func(): _guard(); return peer_said("PEER carries again") or peer_said("CHECK FAIL BOMB"), 30.0)
	check(b.state == b.CARRIED and b.carrier == puppet, "BOMB: he carries it again")
	puppet.invuln = 0.0
	guard = [m.player]
	puppet.take_damage(99999.0, m.player, false, "weapon_001")
	check(b.state == b.DROPPED, "BOMB DROP: his death drops it")
	await wait_until(func(): _guard(); return peer_said("CHECK ok   BOMB DROP") or peer_said("CHECK FAIL BOMB DROP"), 10.0)
	m.time_left = 0.0
	check(await wait_until(func(): return m.over, 5.0) and game.last_result.lan and game.last_result.score == [1, 0],
		"BOMB END: time is up, red wins 1-0 (%s)" % str(game.last_result.get("score")))
	await _back_to_room()

## Park a fighter at the spawn point farthest from `p` (at least `d` away).
func _away_from(m, a, p: Vector3, d: float) -> void:
	var best = null
	var best_d := 0.0
	for team in 2:
		for s in m.spawns[team]:
			var e: float = s.global_position.distance_to(p)
			if e > best_d: best = s; best_d = e
	if best and a.global_position.distance_to(p) < d:
		a.global_position = best.global_position + Vector3.UP * 0.3
		a.reset_physics_interpolation()

func _back_to_room() -> void:
	check(await wait_until(func(): return current_scene != null and current_scene.name == "end", 15.0), "the results screen")
	current_scene._on_click("Button_Continue", "Button_Continue")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "lan" and net.all_in_room(), 20.0),
		"both are back in the room")

func _finish(user_state) -> void:
	if _pid > 0 and OS.is_process_running(_pid): OS.kill(_pid)
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("NET OBJECTIVE TEST %s (%d failures)" % ["PASSED" if fails == 0 else "FAILED", fails])
	quit(1 if fails > 0 else 0)
