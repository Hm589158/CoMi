extends SceneTree
## N4 LAN heroes, the second player: started by tools/net_heroes_test.gd (do not run it alone).
## Joins the host's room (red), picks his Mecha smith set, plays the match from its side and prints
## CHECK lines the host test collects. Never writes the profile.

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
	await process_frame
	net = root.get_node("Net")
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	prof.player_name = "PeerH"
	prof.level = 10
	prof.professions["7"] = {"a": 6, "w": 6}   # Mecha smith, armour and weapon at level 6
	prof.hero_sets[0] = {"prof": "7", "skill": ""}
	prof.battle_set = 0
	change_scene_to_file("res://game/ui/screens/lan.tscn")
	await process_frame
	if not await wait_until(func(): return not net.rooms.is_empty(), 15.0):
		check(false, "the host's room is found")
		_done(); return
	current_scene._join(net.rooms.keys()[0])
	await wait_until(func(): return net.players.size() == 2 and net.status == "", 10.0)
	check(int(net.players[net.my_id()].team) == 0, "ROOM: this player plays red")
	current_scene._next_set()
	check(prof.battle_profession() == "7" and current_scene.battle_set_label() == "MECHA SMITH", "ROOM: SET picks his Mecha smith")
	check(await wait_until(func(): return net.shown_avatar(net.players[1]) == "prof_4", 10.0), "ROOM: the host's hero shows here (Sarutobi)")
	await _match()
	_done()

func _match() -> void:
	check(await wait_until(in_match, 90.0), "TDM: the host's START brings this player in")
	var m = current_scene
	var me = m.player
	var host_a = null
	for a in m.net.actors:
		if a != me: host_a = a
	check(me.hero != null and me.hero.prof == "7" and me.hero.lvl == 6 and me.avatar_id == "prof_7" and me.weapon_id == "weapon_071",
		"HEROES: this player is his Mecha smith, level 6")
	check(host_a != null and host_a.hero != null and host_a.hero.prof == "4" and host_a.avatar_id == "prof_4", "HEROES: the host's Sarutobi here")
	me.get_node("Controller").set_physics_process(false)   # the test steers
	await pause(1.0)
	# ---- Spider Landmine: asks the host, steers it here, blows it up with stop 1
	check(me.use_skill_button(1), "SPIDER: pressed (asks the host)")
	check(await wait_until(func(): return is_spider(me.hero.remote) and me.hero.manual_type == "112", 5.0) and not me.hero.ready(0),
		"SPIDER: the host says so; his spider is here, under his control, the button cools down")
	var sp = me.hero.remote
	var to: Vector3 = host_a.global_position + Vector3(1.0, 0.2, 0.0)
	for k in 30:   # walk it next to the host's hero (this machine moves its own unit)
		sp.global_position = to
		await process_frame
	await pause(1.0)
	check(me.use_skill_button(1), "SPIDER: stop 1 pressed (asks the host)")
	check(await wait_until(func(): return not is_instance_valid(sp) or sp.dead, 5.0), "SPIDER: the host blows it up; it blows up here too")
	check(await wait_until(func(): return me.hero.manual_type == "", 3.0), "SPIDER: control comes back to the hero")
	# ---- Unmanned plane: fires at the host's hero from here; the host breaks it
	check(await wait_until(func(): return me.hero.can_use(1), 10.0) and me.use_skill_button(2), "PLANE: pressed (asks the host)")
	check(await wait_until(func(): return is_instance_valid(me.hero.remote) and is_plane(me.hero.remote), 5.0), "PLANE: it is up here")
	var ac = me.hero.remote
	check(await wait_until(func():
		if is_instance_valid(ac) and not ac.dead:
			ac.global_position = host_a.global_position + Vector3(2.0, 1.6, 0.0)
			ac.aim_from = ac.global_position
			ac.aim_to = host_a.global_position + Vector3.UP
			ac.trigger = true
		return not is_instance_valid(ac) or ac.dead, 20.0), "PLANE: the host breaks it; it breaks here too")
	check(await wait_until(func(): return me.hero.manual_type == "", 3.0), "PLANE: control comes back to the hero")
	print("PEER plane down")
	# ---- the host's Teleport and Replication play here
	var seen := {"busy": false}
	check(await wait_until(func():
		if host_a.hero.busy != "": seen.busy = true
		return seen.busy, 15.0), "SAW: the host's Teleport starts here")
	check(await wait_until(func(): return host_a.hero.busy == "", 5.0) and host_a.rig.visible, "SAW: his dash ends here, he shows again")
	check(await wait_until(func(): return host_a.hero.clones.size() == 2, 15.0), "SAW: his two clones here")
	print("PEER saw skills")
	check(await wait_until(func(): return m.over, 40.0), "TDM END: the match ends here too")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "end", 15.0), "the results screen opens")
	current_scene._on_click("Button_Continue", "Button_Continue")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "lan" and net.active(), 10.0),
		"CONTINUE brings this player back to the room")
	check(prof.battle_profession() == "7" and net.my_info().has("hero"), "ROOM: his hero set is still chosen")
	await pause(8.0)   # stay in the room while the host checks it (quitting leaves the room)

func _done() -> void:
	print("PEER DONE fails=%d" % fails)
	quit(1 if fails > 0 else 0)

func is_spider(u) -> bool: return is_instance_valid(u) and u.has_method("burrow")
func is_plane(u) -> bool: return is_instance_valid(u) and u.has_method("recall")
