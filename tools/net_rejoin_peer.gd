extends SceneTree
## N6 LAN rejoin, the other machine: started by tools/net_rejoin_test.gd (do not run it alone) with a
## mode after "--":
##   drop   joins the TDM room; the test freezes this process past the timeout; on waking it knocks
##          again by itself and takes its fighter back (dead, then back when the host says), steers it
##   zjoin  joins the Zombies room and plays until the test kills this process
##   zback  a new run of the game with the same name: REJOIN in the room list, back in the run with
##          what the host has (the open door, his Forge gun, his perk)
##   late   a new run of the game: REJOIN, but the match ends while it loads: back in the room
## Prints CHECK / PEER lines the test collects. Never writes the profile.

var fails := 0
var net
var game
var prof

func check(ok: bool, what: String) -> void:
	print(("CHECK ok   " if ok else "CHECK FAIL ") + what)
	if not ok: fails += 1

func wait_until(cond: Callable, limit: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call() and Time.get_ticks_msec() - t0 < limit * 1000.0:
		await process_frame
	return cond.call()

func pause(secs: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < secs * 1000.0: await process_frame

func in_match() -> bool:
	return current_scene != null and current_scene.get("net_match") == true and current_scene.can_process()

func _init() -> void:
	Engine.set_meta("no_save", true)
	load("res://game/core/edition.gd").force(1)
	await process_frame
	net = root.get_node("Net")
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	var args := OS.get_cmdline_user_args()
	var mode: String = args[0] if not args.is_empty() else "drop"
	prof.player_name = "PeerD" if mode == "drop" else "PeerZ"
	change_scene_to_file("res://game/ui/screens/lan.tscn")
	await process_frame
	await process_frame
	if not await wait_until(func(): return not net.rooms.is_empty(), 15.0):
		check(false, "the host's room is found")
		_done(); return
	var ip: String = net.rooms.keys()[0]
	if mode == "zback":
		await _zback(ip)
		_done(); return
	if mode == "late":
		await _late(ip)
		_done(); return
	current_scene._join(ip)
	check(await wait_until(func(): return net.players.size() >= 2 and net.status == "", 10.0), "ROOM: joined")
	print("PEER joined")
	check(await wait_until(in_match, 90.0), "the match starts")
	var m = current_scene
	m.player.get_node("Controller").set_physics_process(false)
	print("PEER in match %d" % m.player.net_index)
	if mode == "zjoin":
		await pause(120.0)   # the test kills this process
	else:
		await _drop(m)
	_done()

## Frozen past the timeout by the test (SIGSTOP); on waking: the popup, a new connection, the fighter.
func _drop(m) -> void:
	var idx: int = m.player.net_index
	check(await wait_until(func(): return net.reconnecting, 60.0), "DROP: the connection is lost: this machine knocks again")
	check(is_instance_valid(m._recon_popup) and m.reconnect_wait and not m.over and m.hud.net_indicator_color() == Color.RED,
		"DROP: RECONNECTING... on screen, the match frozen behind it, the network light red")
	var t_left: float = m.time_left
	var old_id: int = m.get_instance_id()   # (the old match is freed when the new one comes)
	for k in 5: await process_frame
	check(not is_instance_valid(m) or m.time_left == t_left, "DROP: its clock stands still meanwhile")
	print("PEER reconnecting")
	check(await wait_until(func(): return in_match() and current_scene.get_instance_id() != old_id, 60.0), "BACK: the host gives the match back")
	var m2 = current_scene
	var me = m2.player
	check(me.net_index == idx and not net.reconnecting and net.is_client(), "BACK: the same fighter (#%d)" % me.net_index)
	check(not me.alive and m2.respawn_in(me) > 3.0, "BACK: dead on the host, dead here, the countdown runs (%.1f s)" % m2.respawn_in(me))
	print("PEER back")
	me.get_node("Controller").set_physics_process(false)
	check(await wait_until(func(): return me.alive, 30.0), "BACK: up again when the host says")
	var host_a = null
	for a in m2.net.actors:
		if int(a.get_meta("net_peer", 0)) == 1: host_a = a
	check(host_a != null and absf(m2.time_left - 300.0) > 5.0, "BACK: the clock as the host has it (%.0f s left)" % m2.time_left)
	var to: Vector3 = host_a.global_position + Vector3(2.0, 0.2, 0.0)
	for k in 90:   # this machine steers its fighter again
		me.global_position = to
		await process_frame
	print("PEER steered")
	check(await wait_until(func(): return m2.over, 60.0), "END: the match ends here too")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "end", 15.0), "END: the results screen")
	current_scene._on_click("Button_Continue", "Button_Continue")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "lan" and net.active(), 10.0), "END: back in the room")
	await pause(4.0)

## A new run of the game: REJOIN in the list, then the run as the host has it.
func _zback(ip: String) -> void:
	check(await wait_until(func():
		current_scene._show_rooms()
		for b in current_scene._list.get_children():
			if b is Button and b.text.contains("REJOIN") and not b.disabled: return true
		return false, 10.0), "REJOIN: his room offers REJOIN (%s)" % str(net.rooms.get(ip, {}).get("back")))
	current_scene._join(ip)
	check(await wait_until(in_match, 90.0), "REJOIN: back in the run")
	var m = current_scene
	var zm = m.zombies
	var me = m.player
	me.get_node("Controller").set_physics_process(false)
	var west = null
	for d in zm.doors():
		if d.id == "west": west = d
	check(west != null and west.open, "CATCH-UP: the door opened while he was away is open here")
	var gun = null
	for w in me.weapons:
		if w.id == "weapon_006": gun = w
	check(gun != null and zm.ARS.pap_level(gun) == 1, "CATCH-UP: his gun from the wall, Forged once")
	check(zm.stations.has_perk("fleet", me) and me.mode_speed > 1.0, "CATCH-UP: his perk")
	check(zm.squad.size() == 2 and zm.round_no >= 1, "CATCH-UP: the squad, round %d" % zm.round_no)
	print("PEER caught up")
	check(await wait_until(func(): return m.over, 60.0), "END: the run ends here too")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "end", 15.0), "END: the results screen")
	current_scene._on_click("Button_Continue", "Button_Continue")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "lan" and net.active(), 10.0), "END: back in the room")
	await pause(4.0)

## The match he comes back to ends while his machine loads it.
func _late(ip: String) -> void:
	check(await wait_until(func():
		current_scene._show_rooms()
		for b in current_scene._list.get_children():
			if b is Button and b.text.contains("REJOIN") and not b.disabled: return true
		return false, 10.0), "LATE: his room offers REJOIN")
	current_scene._join(ip)
	check(await wait_until(func(): return net.in_match or (current_scene != null and current_scene.name == "loading"), 20.0),
		"LATE: the host takes him back (his match loads)")
	var t0 := Time.get_ticks_msec()
	check(await wait_until(func(): return current_scene != null and current_scene.name == "lan" and net.active() and not net.in_match, 30.0),
		"LATE: the match ended meanwhile: back in the room (after %.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0))
	check(not in_match(), "LATE: no match on screen")
	await pause(3.0)

func _done() -> void:
	print("PEER DONE fails=%d" % fails)
	quit(1 if fails > 0 else 0)
