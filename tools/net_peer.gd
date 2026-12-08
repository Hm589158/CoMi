extends SceneTree
## N1 LAN test, the second player: started by tools/net_test.gd (do not run it alone). Finds the
## host's room by its beacon, joins, plays its side of the scripted match and prints CHECK lines the
## host test collects. It never writes the profile (Engine meta "no_save").

var fails := 0
var net
var game

func check(ok: bool, what: String) -> void:
	print(("CHECK ok   " if ok else "CHECK FAIL ") + what)
	if not ok: fails += 1

func wait_until(cond: Callable, limit: float) -> bool:
	var t := 0.0
	while not cond.call() and t < limit:
		await process_frame
		t += 1.0 / 60.0 if root.get_process_delta_time() <= 0.0 else root.get_process_delta_time()
	return cond.call()

func _init() -> void:
	Engine.set_meta("no_save", true)
	await process_frame
	net = root.get_node("Net")
	game = root.get_node("Game")
	var prof = root.get_node("Profile")
	prof.player_name = "PeerP"
	change_scene_to_file("res://game/ui/screens/lan.tscn")
	await process_frame
	check(await wait_until(func(): return not net.rooms.is_empty(), 15.0), "the host's room is found on the network (beacon)")
	if net.rooms.is_empty():
		_done(); return
	var ip: String = net.rooms.keys()[0]
	check(net.rooms[ip].name == "HostP" and int(net.rooms[ip].count) == 1, "the room shows the host's name and 1/4")
	current_scene._join(ip)
	check(await wait_until(func(): return net.players.size() == 2 and net.status == "", 10.0), "joined: the room lists both players")
	check(int(net.players[net.my_id()].team) == 0, "a new player takes the side with fewer players (red)")
	net.switch_team()
	check(await wait_until(func(): return int(net.players[net.my_id()].team) == 1, 5.0), "TEAM moves the player to blue")
	net.switch_team()
	await wait_until(func(): return int(net.players[net.my_id()].team) == 0, 5.0)
	# ---- the match
	check(await wait_until(func(): return current_scene != null and current_scene.get("net_match") == true and current_scene.can_process(), 60.0),
		"the host's START brings this player into the match")
	var m = current_scene
	var me = m.player
	check(me != null and me.is_player and me.team == 0 and me.display_name == "PeerP", "this player's own fighter is his (red, PeerP)")
	check(m.roster().size() == 8, "4 a side: the 2 players and 6 bots")
	var host_a = m.net.actors[0]
	check(host_a.display_name == "HostP" and host_a.get_node("Controller").get_script().resource_path.ends_with("net_controller.gd"),
		"the host's fighter follows the network here")
	# walk: the host must see it
	var pc = me.get_node("Controller")
	pc.set_physics_process(false)
	var p0: Vector3 = me.global_position
	for i in 90:
		me.move_input = -me.global_basis.z
		await physics_frame
	me.move_input = Vector3.ZERO
	print("PEER moved %.1f m" % me.global_position.distance_to(p0))
	# shoot the bot the host parks in front of this fighter (low HP) until it dies
	var found := []
	await wait_until(func():
		for a in m.net.actors:
			if a.team != me.team and a.alive and a.get_meta("net_peer", 0) == 0 and a.global_position.distance_to(me.global_position) < 9.0 and a.hp <= 30.0:
				found.append(a); return true
		return false, 20.0)
	var target = found[0] if not found.is_empty() else null
	check(target != null, "the host's parked bot shows up in front of this fighter")
	print("PEER snaps=%d events=%d frames=%d t=%.1f" % [m.net.snaps, m.net.events, Engine.get_process_frames(), Time.get_ticks_msec() / 1000.0])
	var hits := [0]
	if target:
		target.damaged.connect(func(amount, attacker, _h):
			if attacker == me and amount > 0.0: hits[0] += 1)
		var t := 0.0
		while target.alive and t < 15.0:
			me.aim_from = me.eye()
			me.aim_to = target.global_position + Vector3.UP * 1.0
			var d: Vector3 = me.aim_to - me.aim_from
			me.aim_yaw = atan2(-d.x, -d.z)
			me.trigger = not me.trigger if not me.weapon.is_auto() else true
			await physics_frame
			t += 1.0 / 60.0
		me.trigger = false
		check(hits[0] > 0, "the host's hits on the bot come back to this player (hit markers)")
		check(not target.alive, "the bot dies by this player's shots")
		check(await wait_until(func(): return me.kills >= 1, 3.0), "the host credits this player with the kill")
	# the host kills this fighter, then it respawns
	check(await wait_until(func(): return not me.alive, 20.0), "the host's word kills this player's fighter")
	print("PEER snaps=%d events=%d frames=%d t=%.1f" % [m.net.snaps, m.net.events, Engine.get_process_frames(), Time.get_ticks_msec() / 1000.0])
	var life: int = me.net_life
	var dead_at: Vector3 = me.global_position
	check(await wait_until(func(): return me.alive, 10.0), "this fighter respawns when the host says so")
	check(me.net_life == life + 1 and me.hp == me.max_hp, "a new life, full health")
	print("PEER respawned %.1f m away" % me.global_position.distance_to(dead_at))
	pc.set_physics_process(true)
	# the end
	check(await wait_until(func(): return m.over or not is_instance_valid(m), 30.0), "the match ends with the host's")
	check(game.last_result.get("lan", false), "the results are a LAN match")
	print("PEER score %s" % str(game.last_result.get("score", [])))
	check(await wait_until(func(): return current_scene != null and current_scene.name == "end", 10.0), "the results screen opens")
	current_scene._on_click("Button_Continue", "Button_Continue")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "lan" and net.active(), 5.0), "CONTINUE brings this player back to the room")
	# a second match; this player leaves in the middle of it
	check(await wait_until(func(): return current_scene != null and current_scene.get("net_match") == true and current_scene.can_process(), 60.0),
		"a second match starts")
	for i in 30: await physics_frame
	print("PEER leaving")
	net.leave()
	for i in 10: await process_frame
	_done()

func _done() -> void:
	print("PEER DONE fails=%d" % fails)
	quit(1 if fails > 0 else 0)
