extends SceneTree
## N1 LAN play, end to end with two processes on this machine (this one hosts; it starts
## tools/net_peer.gd as the second player and collects its CHECK lines):
##   godot --headless --path . --script tools/net_test.gd
## The room (beacon, join, teams, start), a Team Deathmatch match (the peer's movement reaches the
## host, its shots hurt a bot on the host, deaths and respawns reach the peer, the end and the results
## for both), back to the room, and a peer that leaves mid-match (a bot takes his fighter).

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
				if l.contains("ERROR") and not l.contains("leaked") and not l.contains("still in use") and not l.contains("PagedAllocator"):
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

func _init() -> void:
	await process_frame
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	load("res://game/core/edition.gd").force(0)
	net = root.get_node("Net")
	game = root.get_node("Game")
	var prof = root.get_node("Profile")
	prof.player_name = "HostP"
	# ---- the room
	change_scene_to_file("res://game/ui/screens/lan.tscn")
	await process_frame
	await process_frame
	var lan = current_scene
	check(lan.name == "lan" and net.searching(), "the LAN screen listens for rooms")
	lan._on_host()
	check(net.is_host() and net.players.size() == 1 and int(net.players[1].team) == 1, "HOST A ROOM: this player hosts, on blue")
	check(not net.searching(), "a host stops listening for other rooms")
	var pipes := OS.execute_with_pipe(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tools/net_peer.gd"], false)
	check(not pipes.is_empty(), "the second player starts")
	if pipes.is_empty():
		_finish(user_state); return
	_pipe = pipes.stdio; _err = pipes.stderr; _pid = pipes.pid
	check(await wait_until(func(): return net.players.size() == 2, 40.0), "the second player joins the room")
	var peer_id := 0
	for id in net.players:
		if id != 1: peer_id = id
	check(net.players.get(peer_id, {}).get("name", "") == "PeerP", "the room lists him by name")
	await wait_until(func(): return peer_said("CHECK ok   TEAM") or peer_said("CHECK FAIL TEAM"), 10.0)
	await wait_until(func(): return int(net.players[peer_id].team) == 0, 5.0)
	check(int(net.players[peer_id].team) == 0, "after his team changes he is red again (versus)")
	net.set_room("mode", "Duel")
	check(net.room.mode == "Duel" and int(net.players[1].team) != int(net.players[peer_id].team), "a Duel seats one per side")
	net.set_room("mode", "Team Deathmatch")
	net.set_room("map", 0)
	net.set_room("bots", true)
	var roster: Array = net.make_roster()
	check(roster.size() == 8 and roster.filter(func(r): return r.peer == 0).size() == 6, "the roster: 2 players and 6 bots")
	check(net.can_start(), "START is allowed with everyone in the room")
	# ---- the match
	net.start()
	check(await wait_until(func(): return current_scene != null and current_scene.get("net_match") == true and current_scene.can_process(), 60.0),
		"both load, the match starts")
	var m = current_scene
	var puppet = m.net.by_peer.get(peer_id)
	check(puppet != null and puppet.display_name == "PeerP" and puppet.net_puppet and not puppet.is_player, "his fighter follows his input here")
	check(m.player.display_name == "HostP" and m.player.team == 1, "this player's own fighter")
	var p0: Vector3 = puppet.global_position
	check(await wait_until(func(): return puppet.global_position.distance_to(p0) > 2.0, 15.0), "his walking reaches the host")
	await wait_until(func(): return peer_said("PEER moved"), 5.0)
	# park a red... an enemy bot in front of him with little health
	var bot = null
	for a in m.net.actors:
		if a.team != puppet.team and a.get_meta("net_peer", 0) == 0: bot = a; break
	var shot_by := [null]
	bot.died.connect(func(_v, k, _w, _h): shot_by[0] = k)
	bot.get_node("Controller").set_physics_process(false)
	bot.trigger = false
	bot.move_input = Vector3.ZERO
	# a floor spot 5 m from him that he can see (he may have walked up to a wall)
	var spot: Vector3 = puppet.global_position
	var space = puppet.get_world_3d().direct_space_state
	for k in 16:
		var c: Vector3 = puppet.global_position + Basis(Vector3.UP, k * TAU / 16.0) * Vector3(0, 0, -5.0)
		var q := PhysicsRayQueryParameters3D.create(puppet.eye(), c + Vector3.UP * 1.0, 1)
		if space.intersect_ray(q).is_empty() and m.spawn_ok(c): spot = c; break
	var t := 0.0
	while bot.alive and t < 25.0:
		bot.global_position = spot
		bot.invuln = 0.0
		bot.hp = minf(bot.hp, 25.0); bot.shield = 0.0
		await physics_frame
		_read_peer()
		t += 1.0 / 60.0
	print("host sent snaps=%d frames=%d t=%.1f" % [m.net.snaps, Engine.get_process_frames(), Time.get_ticks_msec() / 1000.0])
	check(not bot.alive and shot_by[0] == puppet, "his shots kill the bot on the host")
	check(puppet.kills == 1, "the kill counts for him")
	# kill him; he respawns
	for i in 30: await physics_frame
	puppet.invuln = 0.0
	var killer = null
	for a in m.net.actors:
		if a.team != puppet.team: killer = a; break
	puppet.take_damage(99999.0, killer, false, "weapon_001")
	check(not puppet.alive, "the host kills his fighter")
	check(await wait_until(func(): return puppet.alive, 10.0), "he respawns after the countdown")
	await wait_until(func(): return peer_said("PEER respawned"), 5.0)
	for i in 30: await physics_frame
	# the end
	m.time_left = 0.5
	check(await wait_until(func(): return m.over, 5.0), "the clock ends the match")
	check(not net.in_match and game.last_result.get("lan", false), "the host leaves the match state; the results are a LAN match")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "end", 10.0), "the results screen")
	current_scene._on_click("Button_Continue", "Button_Continue")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "lan" and net.all_in_room(), 20.0),
		"both are back in the room")
	# ---- a second match: he leaves in the middle of it
	await wait_until(func(): return false, 1.5)   # START a moment later, as a person would (his machine checks its room first)
	net.start()
	check(await wait_until(func(): return current_scene != null and current_scene.get("net_match") == true and current_scene.can_process(), 60.0),
		"a second match starts")
	m = current_scene
	puppet = m.net.by_peer.get(peer_id)
	check(await wait_until(func(): return net.players.size() == 1, 20.0), "his leaving reaches the host")
	await process_frame
	check(puppet != null and is_instance_valid(puppet) and puppet.get_node("Controller").get_script().resource_path.ends_with("bot_controller.gd") and not puppet.net_puppet,
		"a bot takes over his fighter")
	check(not m.over, "the match goes on")
	await wait_until(func(): return peer_said("PEER DONE"), 10.0)
	check(peer_said("PEER DONE fails=0"), "the second player's checks all passed")
	net.leave()
	m.queue_free()
	_finish(user_state)

func _finish(user_state) -> void:
	if _pid > 0 and OS.is_process_running(_pid): OS.kill(_pid)
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("NET TEST %s (%d failures)" % ["PASSED" if fails == 0 else "FAILED", fails])
	quit(1 if fails > 0 else 0)
