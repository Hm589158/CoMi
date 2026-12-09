extends SceneTree
## N6 LAN rejoin, end to end with two processes on this machine (it starts tools/net_rejoin_peer.gd):
##   godot --headless --path . --script tools/net_rejoin_test.gd
## DROP (Team Deathmatch): his machine freezes past the timeout: here a bot takes his fighter and the
##   room's beacon names him; it wakes: it knocks again by itself (RECONNECTING...), the host gives
##   his fighter back (dead here: dead there, the countdown runs), he steers it again; the end.
## REJOIN (Zombies): his game is killed; meanwhile a door opens and his fighter gets a Forged gun and a
##   perk; a new run of his game finds REJOIN in the room list and comes back with all of it.
## LATE (Team Deathmatch): he comes back, but the match ends while his machine still loads it: his
##   loading screen takes him back to the room (not a wait for a match that is gone).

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
				if (l.contains("ERROR") or l.contains("SCRIPT") or l.contains("GDScript") or l.contains("res://")) and not l.contains("leaked") and not l.contains("still in use") and not l.contains("PagedAllocator"):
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

func pause(secs: float) -> void:
	await wait_until(func(): return false, secs)

func peer_said(prefix: String) -> bool:
	for l in peer_lines:
		if l.begins_with(prefix): return true
	return false

func in_match() -> bool:
	return current_scene != null and current_scene.get("net_match") == true and current_scene.can_process()

func _start_peer(mode: String) -> bool:
	_kill_peer()
	peer_lines = []
	_buf = ""
	var pipes := OS.execute_with_pipe(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tools/net_rejoin_peer.gd", "--", mode], false)
	if pipes.is_empty(): return false
	_pipe = pipes.stdio; _err = pipes.stderr; _pid = pipes.pid
	return true

func _kill_peer() -> void:
	if _pid > 0 and OS.is_process_running(_pid): OS.kill(_pid)
	_pid = 0

func other_peer() -> int:
	for id in net.players:
		if id != 1: return id
	return 0

func _is_bot(a) -> bool:
	var c = a.get_node_or_null("Controller")
	return c != null and c.get_script() != null and not c.get_script().resource_path.ends_with("net_controller.gd") and not a.net_puppet \
		and int(a.get_meta("net_peer", 0)) == 0

var guard := []
func _guard() -> void:
	for a in guard:
		if is_instance_valid(a) and a.alive: a.invuln = 999.0

func _init() -> void:
	await process_frame
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	load("res://game/core/edition.gd").force(1)
	net = root.get_node("Net")
	game = root.get_node("Game")
	root.get_node("Profile").player_name = "HostR"
	change_scene_to_file("res://game/ui/screens/lan.tscn")
	await process_frame
	await process_frame
	current_scene._on_host()
	check(net.is_host(), "this machine hosts")
	await _drop_test()
	if GameModes.available("Zombies"): await _zombies_test()   # Zombies is a Workshop mod: run when it is installed
	else: print("SKIP the Zombies rejoin: the comi_zombies mod is not installed")
	await _late_test()
	_finish(user_state)

func _back_to_room(m) -> void:
	check(await wait_until(func(): return current_scene != null and current_scene.name == "end", 15.0), "the results screen")
	current_scene._on_click("Button_Continue", "Button_Continue")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "lan" and net.is_host(), 20.0), "back in the room")

# ---------------------------------------------------------------- DROP (auto-reconnect)
func _drop_test() -> void:
	net.set_room("mode", "Team Deathmatch")
	net.set_room("map", 0)
	net.set_room("bots", true)
	check(_start_peer("drop"), "DROP: the other player starts")
	check(await wait_until(func(): return net.players.size() == 2 and peer_said("PEER joined") and net.all_in_room(), 40.0), "DROP: he joins")
	var pid := other_peer()
	await pause(0.5)
	net.start()
	check(await wait_until(func(): return in_match() and peer_said("PEER in match"), 90.0), "DROP: the match starts")
	var m = current_scene
	var me = m.player
	me.get_node("Controller").set_physics_process(false)
	var his = m.net.by_peer.get(pid)
	guard = [me, his]
	await wait_until(func(): _guard(); return false, 2.0)
	OS.execute("kill", ["-STOP", str(_pid)])   # his phone freezes (Wi-Fi gone)
	check(await wait_until(func(): _guard(); return not net.players.has(pid), 12.0), "DROP: the host lets him go")
	check(_is_bot(his), "DROP: a bot plays his fighter meanwhile")
	check(net.sync.dropped_names() == ["PeerD"] and net._beacon_text().contains("PeerD"), "DROP: the room's beacon names him (he may come back)")
	# his fighter dies while he is away; its countdown is long enough to still run when he is back
	guard = [me]
	his.invuln = 0.0
	his.take_damage(99999.0, null, false, "weapon_001")
	check(not his.alive, "DROP: his fighter dies meanwhile")
	m._respawn[his] = 60.0
	await pause(1.0)
	OS.execute("kill", ["-CONT", str(_pid)])   # it wakes up
	check(await wait_until(func(): _guard(); return peer_said("PEER reconnecting"), 20.0), "DROP: his machine knocks again")
	var pid2 := 0
	check(await wait_until(func():
		_guard()
		pid2 = other_peer()
		return pid2 != 0 and pid2 != pid and m.net.by_peer.get(pid2) == his and his.net_puppet, 60.0),
		"BACK: the same fighter is his again (a new connection)")
	check(m.hud.notice == "PEERD IS BACK" or m.hud.notice.ends_with("IS BACK"), "BACK: the notice (%s)" % m.hud.notice)
	check(net.sync.dropped_names().is_empty(), "BACK: no one left to come back")
	check(await wait_until(func(): _guard(); return peer_said("PEER back") or peer_said("CHECK FAIL BACK"), 30.0), "BACK: his match is up")
	m._respawn[his] = 0.3   # now he may come back to life
	check(await wait_until(func(): _guard(); return his.alive, 10.0), "BACK: up again")
	guard = [me, his]
	check(await wait_until(func(): _guard(); return peer_said("PEER steered") and his.global_position.distance_to(me.global_position) < 4.0, 30.0),
		"BACK: his machine steers his fighter again (%.1f m from this player)" % his.global_position.distance_to(me.global_position))
	m.time_left = 0.0
	check(await wait_until(func(): return m.over, 5.0), "END: time is up")
	await _back_to_room(m)
	await wait_until(func(): return peer_said("PEER DONE"), 30.0)
	check(peer_said("PEER DONE fails=0"), "DROP: his checks all passed")

# ---------------------------------------------------------------- REJOIN (Zombies, a new run of his game)
func _zombies_test() -> void:
	net.set_room("mode", "Zombies")
	net.set_room("bots", false)
	check(_start_peer("zjoin"), "REJOIN: the other player starts")
	check(await wait_until(func(): return net.players.size() == 2 and peer_said("PEER joined") and net.all_in_room(), 40.0), "REJOIN: he joins")
	var pid := other_peer()
	await pause(0.5)
	net.start()
	check(await wait_until(func(): return in_match() and peer_said("PEER in match"), 90.0), "REJOIN: the run starts")
	var m = current_scene
	var zm = m.zombies
	var me = m.player
	me.get_node("Controller").set_physics_process(false)
	var his = m.net.by_peer.get(pid)
	guard = [me, his]
	await wait_until(func(): _guard(); return false, 2.0)
	_kill_peer()   # his game is closed
	check(await wait_until(func(): _guard(); return not net.players.has(pid), 12.0), "REJOIN: the host lets him go")
	# meanwhile: a door opens, his fighter gets a gun from the wall, Forged once, and a perk
	var west = null
	for d in zm.doors():
		if d.id == "west": west = d
	zm.open_door(west)
	var gun = zm.ARS.give(his, "weapon_006")
	zm.ARS.pap(gun)
	zm.stations._buy_perk("fleet", his)
	check(west.open and zm.stations.has_perk("fleet", his) and zm.ARS.pap_level(gun) == 1, "REJOIN: meanwhile a door, his gun, his perk")
	check(_start_peer("zback"), "REJOIN: a new run of his game")
	var pid2 := 0
	check(await wait_until(func():
		_guard()
		pid2 = other_peer()
		return pid2 != 0 and m.net.by_peer.get(pid2) == his and his.net_puppet, 60.0), "REJOIN: he comes back to his fighter")
	check(await wait_until(func(): _guard(); return peer_said("PEER caught up") or peer_said("CHECK FAIL"), 40.0), "REJOIN: his machine has caught up")
	# nobody left standing: the run ends for both
	guard = []
	for a in [his, me]:
		a.invuln = 0.0
		zm.stations.lose_perks(a)
		a.take_damage(99999.0, null, false, "zombie")
	check(await wait_until(func(): return m.over, 15.0), "END: the run is over")
	await _back_to_room(m)
	await wait_until(func(): return peer_said("PEER DONE"), 30.0)
	check(peer_said("PEER DONE fails=0"), "REJOIN: his checks all passed")

# ---------------------------------------------------------------- LATE (the match ends while he loads it)
func _late_test() -> void:
	net.set_room("mode", "Team Deathmatch")
	net.set_room("bots", true)
	check(_start_peer("zjoin"), "LATE: the other player starts")
	check(await wait_until(func(): return net.players.size() == 2 and peer_said("PEER joined") and net.all_in_room(), 40.0), "LATE: he joins")
	var pid := other_peer()
	await pause(0.5)
	net.start()
	check(await wait_until(func(): return in_match() and peer_said("PEER in match"), 90.0), "LATE: the match starts")
	var m = current_scene
	m.player.get_node("Controller").set_physics_process(false)
	guard = [m.player]
	_kill_peer()
	check(await wait_until(func(): _guard(); return not net.players.has(pid), 12.0), "LATE: the host lets him go")
	check(_start_peer("late"), "LATE: a new run of his game")
	check(await wait_until(func(): _guard(); return not net._rejoining.is_empty(), 60.0), "LATE: he knocks, his match loads")
	m.time_left = 0.0   # the match ends before his is loaded
	check(await wait_until(func(): return m.over, 5.0), "LATE: time is up meanwhile")
	await _back_to_room(m)
	check(await wait_until(func(): return peer_said("PEER DONE"), 40.0) and peer_said("PEER DONE fails=0"), "LATE: his checks all passed")

func _finish(user_state) -> void:
	_kill_peer()
	net.leave()
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("NET REJOIN TEST %s (%d failures)" % ["PASSED" if fails == 0 else "FAILED", fails])
	quit(1 if fails > 0 else 0)
