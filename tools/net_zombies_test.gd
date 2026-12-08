extends SceneTree
## N2 LAN Zombies co-op, end to end with two processes on this machine (this one hosts; it starts
## tools/net_zombies_peer.gd as the second player and collects its CHECK lines):
##   godot --headless --path . --script tools/net_zombies_test.gd
## A Zombies room (Extended edition, one squad, its own maps), both load, round 1 on both machines
## (the zombies there follow the host's), the player's shots kill a zombie on the host and the points
## are his, his purchases go through the host (a perk, a wall gun, a door: the same weapons on both
## machines, the door open on both), he goes down and the host's player revives him, then nobody is
## left standing: the run ends for both with the LAN results, and back to the room.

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

## Keeps the squad out of the zombies' reach while the test runs its steps.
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
	var prof = root.get_node("Profile")
	prof.player_name = "HostZ"
	change_scene_to_file("res://game/ui/screens/lan.tscn")
	await process_frame
	await process_frame
	current_scene._on_host()
	check(net.is_host() and "Zombies" in net.modes(), "the Extended edition offers Zombies in a LAN room")
	var pipes := OS.execute_with_pipe(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tools/net_zombies_peer.gd"], false)
	if pipes.is_empty():
		check(false, "the second player starts")
		_finish(user_state); return
	_pipe = pipes.stdio; _err = pipes.stderr; _pid = pipes.pid
	check(await wait_until(func(): return net.players.size() == 2, 40.0), "the second player joins the room")
	var peer_id := 0
	for id in net.players:
		if id != 1: peer_id = id
	check(net.players[peer_id].get("ext", false), "he runs the Extended edition too")
	net.set_room("mode", "Zombies")
	net.set_room("bots", false)
	check(net.room.mode == "Zombies" and net.map_id() == "Map011_Net", "Zombies: its own maps (Spaceport first)")
	check(int(net.players[1].team) == 1 and int(net.players[peer_id].team) == 1, "one squad: everyone on the same side")
	var roster: Array = net.make_roster()
	check(roster.size() == 2, "bots off: the squad is the two players")
	net.set_room("bots", true)
	check(net.make_roster().size() == 4 and net.make_roster()[3].peer == 0, "bots on: squad bots fill it to four")
	net.set_room("bots", false)
	await wait_until(func(): return peer_said("CHECK ok   ROOM") or peer_said("CHECK FAIL ROOM"), 10.0)
	# ---- the run
	net.start()
	check(net.start_data.get("zmax", 0) > 0, "the host decides the zombie pool for everyone")
	check(await wait_until(func(): return current_scene != null and current_scene.get("net_match") == true and current_scene.can_process(), 90.0),
		"both load, the run starts")
	var m = current_scene
	var zm = m.zombies
	check(zm != null and zm.net_host and zm.squad.size() == 2, "the host runs the run; the squad is the two players")
	check(zm.zombies.size() == int(net.start_data.zmax) + 1, "the pool is the size the host decided (+ THE OVERLORD)")
	var puppet = m.net.by_peer.get(peer_id)
	check(puppet != null and zm.is_member(puppet) and not zm.squad.is_bot(puppet), "his fighter is in the squad, as a person")
	guard = [m.player, puppet]
	check(await wait_until(func(): _guard(); return zm.round_no == 1 and zm.alive_count() > 0, 30.0), "round 1: zombies rise")
	await wait_until(func(): _guard(); return peer_said("CHECK ok   ROUND") or peer_said("CHECK FAIL ROUND"), 20.0)
	# ---- his shots: every zombie dies to one hit (the peer aims at the nearest)
	var kills0: int = zm.squad.info[puppet].kills
	check(await wait_until(func():
		_guard()
		for z in zm.zombies:
			if z.alive: z.hp = minf(z.hp, 5.0)
		return zm.squad.info[puppet].kills > kills0, 40.0), "his shots kill a zombie here; the kill is his")
	check(zm.purse(puppet) > zm.START_POINTS, "the points are his")
	await wait_until(func(): _guard(); return peer_said("CHECK ok   KILL") or peer_said("CHECK FAIL KILL"), 15.0)
	# ---- he shops (the host checks his purse and his place)
	zm.squad.info[puppet].points = 9000
	check(await wait_until(func(): _guard(); return zm.stations.has_perk("second_wind", puppet), 30.0), "his perk is bought here")
	check(await wait_until(func(): _guard(); return puppet.weapons.any(func(w): return w.id == "weapon_006"), 30.0),
		"his wall gun is bought here")
	var west = null
	for d in zm.doors():
		if d.id == "west": west = d
	check(await wait_until(func(): _guard(); return west != null and west.open, 30.0), "his door opens here")
	await wait_until(func(): _guard(); return peer_said("CHECK ok   SHOP") or peer_said("CHECK FAIL SHOP"), 20.0)
	var ids := []
	for w in puppet.weapons: ids.append(w.id)
	print("host sees his weapons ", ids)
	# ---- he goes down; the host's player revives him
	for z in zm.zombies:
		if z.alive: z.take_damage(z.hp + 1.0, null, false, "nuke")
	zm.to_spawn = 0
	await wait_until(func(): _guard(); return peer_said("PEER ready to fall"), 20.0)
	zm.stations.lose_perks(puppet)   # SECOND WIND would get him back up on his own
	puppet.invuln = 0.0
	puppet.take_damage(99999.0, null, false, "zombie")
	check(zm.squad.is_down(puppet), "his health runs out: he is down, not dead (the host is still up)")
	var at: Vector3 = puppet.global_position
	check(await wait_until(func():
		_guard()
		m.player.global_position = at + Vector3(0.8, 0.3, 0)
		return puppet.alive and not zm.squad.is_down(puppet), 15.0), "the host's player stands by him: revived")
	await wait_until(func(): _guard(); return peer_said("CHECK ok   REVIVED") or peer_said("CHECK FAIL REVIVED"), 15.0)
	# ---- nobody left standing: the run ends for both
	guard = []
	puppet.invuln = 0.0
	puppet.take_damage(99999.0, null, false, "zombie")
	m.player.invuln = 0.0
	zm.stations.lose_perks(m.player)
	m.player.take_damage(99999.0, null, false, "zombie")
	check(await wait_until(func(): return m.over, 10.0), "the run is over when nobody stands")
	check(game.last_result.get("lan", false) and game.last_result.get("zombies", {}).get("round", 0) >= 1, "the host's results: a LAN Zombies run")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "end", 15.0), "the results screen")
	current_scene._on_click("Button_Continue", "Button_Continue")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "lan" and net.all_in_room(), 20.0),
		"both are back in the room")
	await wait_until(func(): return peer_said("PEER DONE"), 15.0)
	check(peer_said("PEER DONE fails=0"), "the second player's checks all passed")
	net.leave()
	_finish(user_state)

func _finish(user_state) -> void:
	if _pid > 0 and OS.is_process_running(_pid): OS.kill(_pid)
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("NET ZOMBIES TEST %s (%d failures)" % ["PASSED" if fails == 0 else "FAILED", fails])
	quit(1 if fails > 0 else 0)
