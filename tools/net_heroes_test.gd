extends SceneTree
## N4 LAN heroes, end to end with two processes on this machine (this one hosts blue as Sarutobi;
## it starts tools/net_heroes_peer.gd as the red player, a Mecha smith, and collects its CHECK lines):
##   godot --headless --path . --script tools/net_heroes_test.gd
## The room: each picks his hero set (SET button), the host sees it. The match: both fight as their
## heroes at their armour level. His Spider Landmine: built here when his button asks, it follows
## where his machine steers it, his stop button blows it up here (the host's hero takes the blast).
## His Unmanned plane: it shoots the host's hero here, the host breaks it here and on his machine.
## The host's Teleport and Replication play on his machine too. Time out, back to the room.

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
	var prof = root.get_node("Profile")
	prof.player_name = "HostH"
	prof.level = 10
	prof.professions["4"] = {"a": 6, "w": 6}   # Sarutobi, armour and weapon at level 6
	prof.hero_sets[0] = {"prof": "4", "skill": ""}
	prof.battle_set = 0
	change_scene_to_file("res://game/ui/screens/lan.tscn")
	await process_frame
	await process_frame
	current_scene._on_host()
	check(net.battle_sets() == [0, 1], "ROOM: the soldier and his hero set can be taken into the room")
	current_scene._next_set()
	check(prof.battle_profession() == "4" and net.players[1].has("hero") and net.shown_avatar(net.players[1]) == "prof_4"
		and current_scene.battle_set_label() == "SARUTOBI", "ROOM: SET picks his hero set (Sarutobi)")
	var pipes := OS.execute_with_pipe(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tools/net_heroes_peer.gd"], false)
	if pipes.is_empty():
		check(false, "the second player starts")
		_finish(user_state); return
	_pipe = pipes.stdio; _err = pipes.stderr; _pid = pipes.pid
	check(await wait_until(func(): return net.players.size() == 2, 40.0), "the second player joins the room")
	for id in net.players:
		if id != 1: peer_id = id
	check(await wait_until(func(): return net.players.has(peer_id) and net.shown_avatar(net.players[peer_id]) == "prof_7", 15.0),
		"ROOM: his SET shows here (Mecha smith)")
	var h: Dictionary = net.players[peer_id].get("hero", {})
	check(h.get("lv", -1) == 6 and h.get("loadout", []) == ["weapon_071"] and int(net.players[peer_id].ups.get("weapon_071", -1)) == 6,
		"ROOM: his hero comes with his armour level and his weapon level (%s)" % str(h))
	var e := {}
	for r in net.make_roster():
		if int(r.peer) == peer_id: e = r
	check(e.get("avatar") == "prof_7" and e.get("loadout") == ["weapon_071"] and int(e.get("hero_lv", -1)) == 6,
		"ROOM: the roster sends his hero to every machine")
	await _match()
	await wait_until(func(): return peer_said("PEER DONE"), 20.0)
	check(peer_said("PEER DONE fails=0"), "the second player's checks all passed")
	net.leave()
	_finish(user_state)

func _match() -> void:
	net.set_room("mode", "Team Deathmatch")
	net.set_room("map", 0)
	net.set_room("bots", false)
	check(net.make_roster().size() == 2, "TDM: 1 against 1 with bots off")
	net.start()
	check(await wait_until(in_match, 90.0), "TDM: both load, the match starts")
	var m = current_scene
	var me = m.player
	var puppet = m.net.by_peer.get(peer_id)
	check(puppet != null and puppet.hero != null and puppet.hero.prof == "7" and puppet.hero.lvl == 6 and puppet.avatar_id == "prof_7"
		and puppet.weapon_id == "weapon_071", "HEROES: his fighter is his Mecha smith here, at level 6")
	check(puppet.max_hp > float(DB.AVATARS["prof_7"].HP) * 2.0 and puppet._weapon_level() == 6,
		"HEROES: his armour and weapon levels count here (HP %.0f, weapon Lv %d)" % [puppet.max_hp, puppet._weapon_level()])
	check(me.hero != null and me.hero.prof == "4" and me.avatar_id == "prof_4", "HEROES: this player is Sarutobi")
	me.get_node("Controller").set_physics_process(false)
	guard = [me, puppet]
	var hits := []
	me.damaged.connect(func(amount, by, _h): if by == puppet: hits.append(amount))
	# ---- his Spider Landmine: built here, steered from his machine, blown up by his stop button
	check(await wait_until(func(): _guard(); return is_spider(puppet.hero.remote) and puppet.hero.manual_type == "112", 20.0),
		"SPIDER: his button asks; the host builds his spider and he steers it")
	var sp = puppet.hero.remote
	check(sp.net_key >= 0, "SPIDER: it has its network key (%d)" % sp.net_key)
	check(await wait_until(func(): _guard(); return is_instance_valid(sp) and sp.global_position.distance_to(me.global_position) < 2.5, 15.0),
		"SPIDER: here it walks where his machine steers it (next to this player)")
	guard = [puppet]
	me.invuln = 0.0
	check(await wait_until(func(): _guard(); return not is_instance_valid(sp) or sp.dead, 15.0), "SPIDER: his stop button blows it up here")
	check(not hits.is_empty(), "SPIDER: its blast hits this player (%s)" % str(hits))
	me.invuln = 999.0
	guard = [me, puppet]
	# ---- his Unmanned plane: shoots this player here; broken here, it breaks on his machine too
	check(await wait_until(func(): _guard(); return is_instance_valid(puppet.hero.remote) and is_plane(puppet.hero.remote), 25.0),
		"PLANE: his plane is up here")
	var ac = puppet.hero.remote
	hits.clear()
	guard = [puppet]
	me.invuln = 0.0
	check(await wait_until(func(): _guard(); return not hits.is_empty(), 15.0), "PLANE: its shots, aimed on his machine, hit this player here (%s)" % str(hits))
	me.invuln = 999.0
	guard = [me, puppet]
	ac.take_damage(99999.0, me)
	check(ac.dead, "PLANE: this player breaks it")
	await wait_until(func(): _guard(); return peer_said("PEER plane down") or peer_said("CHECK FAIL PLANE"), 15.0)
	# ---- the host's Teleport and Replication: played on his machine too
	check(await wait_until(func(): _guard(); return me.hero.can_use(0), 10.0) and me.use_skill_button(1), "TELEPORT: this player throws his doll")
	check(await wait_until(func(): _guard(); return me.hero.busy == "", 5.0), "TELEPORT: the dash ends here")
	check(await wait_until(func(): _guard(); return me.hero.can_use(1), 10.0) and me.use_skill_button(2) and me.hero.clones.size() == 2,
		"REPLICATION: his two clones")
	await wait_until(func(): _guard(); return peer_said("PEER saw skills") or peer_said("CHECK FAIL SAW"), 15.0)
	m.time_left = 0.0
	check(await wait_until(func(): return m.over, 5.0) and game.last_result.get("lan", false), "TDM END: time is up")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "end", 15.0), "the results screen")
	current_scene._on_click("Button_Continue", "Button_Continue")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "lan" and net.all_in_room(), 20.0),
		"both are back in the room")
	check(await wait_until(func(): return net.players[1].has("hero") and net.players.has(peer_id) and net.players[peer_id].has("hero"), 5.0),
		"ROOM: both keep their hero sets (%s / %s)" % [str(net.players[1].get("hero")), str(net.players.get(peer_id, {}).get("hero"))])

func _finish(user_state) -> void:
	if _pid > 0 and OS.is_process_running(_pid): OS.kill(_pid)
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("NET HEROES TEST %s (%d failures)" % ["PASSED" if fails == 0 else "FAILED", fails])
	quit(1 if fails > 0 else 0)

func is_spider(u) -> bool: return is_instance_valid(u) and u.has_method("burrow")
func is_plane(u) -> bool: return is_instance_valid(u) and u.has_method("recall")
