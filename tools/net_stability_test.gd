extends SceneTree
## N5 LAN stability, end to end with two processes on this machine (it starts
## tools/net_stability_peer.gd three times and collects its CHECK lines):
##   godot --headless --path . --script tools/net_stability_test.gd
## LIST: a room from another version shows "OTHER VERSION" and cannot be joined.
## LOAD: a player whose phone dies while the match loads: the host starts without waiting the
##   45 s load timeout (ENet lets him go within 8 s), a bot takes his fighter.
## HERO: a Mecha smith flying his plane, killed mid-match: the host lets him go within 8 s, a bot
##   takes his hero, the plane goes home, the bot can shoot; the network light, the ping, the size
##   of a snapshot.
## HOST: this machine joins a room; the host's phone freezes: the light goes red and "WAITING FOR
##   THE HOST..."; it wakes: green again; the host closes the room: "THE HOST CLOSED THE ROOM".

const LEAVE_FILE := "user://net_stability_leave"

var fails := 0
var net
var game
var prof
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
		"--script", "res://tools/net_stability_peer.gd", "--", mode], false)
	if pipes.is_empty(): return false
	_pipe = pipes.stdio; _err = pipes.stderr; _pid = pipes.pid
	return true

func _kill_peer() -> void:
	if _pid > 0 and OS.is_process_running(_pid): OS.kill(_pid)
	_pid = 0
	_pipe = null; _err = null

func other_peer() -> int:
	for id in net.players:
		if id != 1: return id
	return 0

func _is_bot(a) -> bool:
	var c = a.get_node_or_null("Controller")
	return c != null and c.get_script() != null and c.get_script().resource_path.ends_with("bot_controller.gd") and not a.net_puppet

var guard := []
func _guard() -> void:
	for a in guard:
		if is_instance_valid(a) and a.alive: a.invuln = 999.0

func _init() -> void:
	await process_frame
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	load("res://game/core/edition.gd").force(0)
	net = root.get_node("Net")
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	prof.player_name = "HostS"
	prof.level = 10
	prof.battle_set = 0
	if FileAccess.file_exists(LEAVE_FILE): DirAccess.remove_absolute(LEAVE_FILE)
	change_scene_to_file("res://game/ui/screens/lan.tscn")
	await process_frame
	await process_frame
	var only := OS.get_cmdline_user_args()   # e.g. -- host: that part alone (debugging)
	_list_test()
	if only.is_empty() or only.has("load") or only.has("hero"):
		current_scene._on_host()
		check(net.is_host(), "this machine hosts")
		if only.is_empty() or only.has("load"): await _load_test()
		if only.is_empty() or only.has("hero"): await _hero_test()
		net.leave()
	if only.is_empty() or only.has("host"): await _host_test()
	_finish(user_state)

func _list_test() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	net.rooms = {"10.9.9.9": {"tag": net.TAG, "v": net.PROTOCOL - 1, "name": "Old", "mode": "Team Deathmatch", "map": "x",
		"count": 1, "cap": 4, "busy": false, "seen": now}}
	current_scene._show_rooms()
	var b = current_scene._list.get_child(current_scene._list.get_child_count() - 1)
	check(b is Button and b.text.contains("OTHER VERSION") and b.disabled, "LIST: a room from another version cannot be joined (%s)" % b.text)
	net.rooms = {}

func _back_to_room(m) -> void:
	m.time_left = 0.0
	check(await wait_until(func(): return m.over, 5.0), "the match ends")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "end", 15.0), "the results screen")
	current_scene._on_click("Button_Continue", "Button_Continue")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "lan" and net.is_host(), 20.0), "back in the room")

# ---------------------------------------------------------------- LOAD
func _load_test() -> void:
	net.set_room("mode", "Team Deathmatch")
	net.set_room("map", 0)
	net.set_room("bots", true)
	check(_start_peer("load"), "LOAD: the other player starts")
	check(await wait_until(func(): return net.players.size() == 2 and peer_said("PEER joined") and net.all_in_room(), 40.0), "LOAD: he joins")
	var pid := other_peer()
	var t0 := Time.get_ticks_msec()
	net.start()
	check(await wait_until(func(): return peer_said("PEER loading"), 20.0), "LOAD: his match loads")
	_kill_peer()   # his phone dies while loading
	check(await wait_until(in_match, net.LOAD_TIMEOUT + 15.0), "LOAD: the match starts here")
	var secs := (Time.get_ticks_msec() - t0) / 1000.0
	check(secs < 30.0, "LOAD: without waiting the %d s load timeout (%.1f s)" % [int(net.LOAD_TIMEOUT), secs])
	var m = current_scene
	var his = null
	for a in m.net.actors:
		if a.display_name == "PeerLoad": his = a
	check(his != null and not m.net.by_peer.has(pid) and not net.players.has(pid), "LOAD: he is gone from the room")
	check(his != null and _is_bot(his), "LOAD: a bot plays his fighter")
	await pause(1.0)
	await _back_to_room(m)

# ---------------------------------------------------------------- HERO
func _hero_test() -> void:
	net.set_room("bots", false)
	check(_start_peer("hero"), "HERO: the other player starts")
	check(await wait_until(func(): return net.players.size() == 2 and net.all_in_room(), 40.0), "HERO: he joins")
	var pid := other_peer()
	check(await wait_until(func(): return net.players.has(pid) and net.shown_avatar(net.players[pid]) == "prof_7", 15.0), "HERO: his Mecha smith")
	await pause(0.5)
	net.start()
	check(await wait_until(in_match, 90.0), "HERO: the match starts")
	var m = current_scene
	var me = m.player
	var puppet = m.net.by_peer.get(pid)
	me.get_node("Controller").set_physics_process(false)
	guard = [me, puppet]
	check(await wait_until(func(): _guard(); return m.hud.net_indicator_color() == Color.GREEN, 3.0) and net.ping_ms() >= 0,
		"LIGHT: the network light is green here (ping %d ms)" % net.ping_ms())
	var bytes := var_to_bytes(m.net._snapshot()).size()
	print("     a snapshot with 2 fighters: %d bytes" % bytes)
	check(bytes < 1200, "SNAP: a snapshot fits one packet (%d bytes)" % bytes)
	check(await wait_until(func(): _guard(); return puppet.hero.controlled_unit() != null and peer_said("PEER plane up"), 25.0),
		"HERO: he flies his plane")
	var plane = puppet.hero.controlled_unit()
	check(puppet.hero.blocks_fire(), "HERO: steering it, his hero holds fire")
	_kill_peer()   # his phone dies mid-match
	var t0 := Time.get_ticks_msec()
	check(await wait_until(func(): _guard(); return not net.players.has(pid), 15.0), "HERO: the host lets him go")
	var secs := (Time.get_ticks_msec() - t0) / 1000.0
	# 8 s at most by the clock, but ENet only looks when it resends, and the resends back off (x2): seen up to ~12 s
	check(secs < 15.0, "HERO: within the ENet timeout (%.1f s, ENet's own default is up to 30 s)" % secs)
	check(m.hud.notice.ends_with("LEFT"), "HERO: the notice (%s)" % m.hud.notice)
	check(_is_bot(puppet) and not m.net.by_peer.has(pid), "HERO: a bot plays his hero")
	check(not is_instance_valid(plane) or plane.dead, "HERO: his plane goes home")
	check(puppet.hero.controlled_unit() == null and puppet.hero.manual_type == "" and not puppet.hero.blocks_fire(),
		"HERO: the bot's hero is free to fight")
	var shots := [0]
	puppet.weapon_fired.connect(func(): shots[0] += 1)
	me.global_position = puppet.global_position + Vector3(4.0, 0.0, 0.0)
	check(await wait_until(func(): _guard(); return shots[0] > 0, 15.0), "HERO: the bot shoots")
	await _back_to_room(m)

# ---------------------------------------------------------------- HOST
func _host_test() -> void:
	check(_start_peer("host"), "HOST: the other machine starts")
	check(await wait_until(func(): return peer_said("PEER hosting"), 30.0), "HOST: it hosts a room")
	change_scene_to_file("res://game/ui/screens/lan.tscn")
	await process_frame
	await process_frame
	check(await wait_until(func(): return not net.rooms.is_empty(), 15.0), "HOST: its room is found here")
	current_scene._join(net.rooms.keys()[0])
	check(await wait_until(func(): return net.is_client() and net.players.size() == 2 and net.status == "", 10.0), "HOST: joined")
	check(await wait_until(in_match, 90.0), "HOST: the match starts here")
	var m = current_scene
	m.player.get_node("Controller").set_physics_process(false)
	m.player.invuln = 999.0
	check(await wait_until(func(): return m.hud.net_indicator_color() == Color.GREEN and m.net.quiet < 0.5, 3.0) and net.ping_ms() >= 0,
		"LIGHT: green on a player's machine (ping %d ms)" % net.ping_ms())
	OS.execute("kill", ["-STOP", str(_pid)])   # the host's phone freezes
	check(await wait_until(func(): return m.hud.net_indicator_color() == Color.RED and m.hud.notice == "WAITING FOR THE HOST...", 4.0),
		"QUIET: no word from the host: red light, WAITING FOR THE HOST...")
	OS.execute("kill", ["-CONT", str(_pid)])
	check(await wait_until(func(): return m.net.quiet < 0.5, 4.0) and not m.over and net.active(),
		"QUIET: it wakes up, the match goes on")
	# ENet's round trip is an average: the light comes back to green as it settles after the stall
	check(await wait_until(func(): return m.hud.net_indicator_color() == Color.GREEN, 12.0), "QUIET: the light is green again")
	var f := FileAccess.open(LEAVE_FILE, FileAccess.WRITE)
	f.store_string("1"); f.close()
	check(await wait_until(func(): return m.over and not net.active(), 10.0), "HOST: the host closes the room")
	check(net.last_reason == "THE HOST CLOSED THE ROOM", "HOST: the reason (%s)" % net.last_reason)
	var pop := false
	for c in m.get_children():
		if c.get_script() and c.get_script().resource_path.ends_with("popup.gd"): pop = true
	check(pop, "HOST: the popup says so")
	await wait_until(func(): return peer_said("PEER DONE"), 10.0)
	check(peer_said("PEER DONE fails=0"), "HOST: the other machine's checks all passed")

func _finish(user_state) -> void:
	_kill_peer()
	if FileAccess.file_exists(LEAVE_FILE): DirAccess.remove_absolute(LEAVE_FILE)
	net.leave()
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("NET STABILITY TEST %s (%d failures)" % ["PASSED" if fails == 0 else "FAILED", fails])
	quit(1 if fails > 0 else 0)
