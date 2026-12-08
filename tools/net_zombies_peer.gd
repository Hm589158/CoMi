extends SceneTree
## N2 LAN Zombies test, the second player: started by tools/net_zombies_test.gd (do not run it alone).
## Joins the host's room, plays its side of the scripted run and prints CHECK lines the host test
## collects. It never writes the profile (Engine meta "no_save").

var fails := 0
var net
var game

func check(ok: bool, what: String) -> void:
	print(("CHECK ok   " if ok else "CHECK FAIL ") + what)
	if not ok: fails += 1

func wait_until(cond: Callable, limit: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call() and Time.get_ticks_msec() - t0 < limit * 1000.0:
		await process_frame
	return cond.call()

func _init() -> void:
	Engine.set_meta("no_save", true)
	load("res://game/core/edition.gd").force(1)
	await process_frame
	net = root.get_node("Net")
	game = root.get_node("Game")
	root.get_node("Profile").player_name = "PeerZ"
	change_scene_to_file("res://game/ui/screens/lan.tscn")
	await process_frame
	if not await wait_until(func(): return not net.rooms.is_empty(), 15.0):
		check(false, "the host's room is found")
		_done(); return
	current_scene._join(net.rooms.keys()[0])
	await wait_until(func(): return net.players.size() == 2 and net.status == "", 10.0)
	check(await wait_until(func(): return net.room.mode == "Zombies" and int(net.players[net.my_id()].team) == 1, 10.0),
		"ROOM: the room plays Zombies; this player is in the one squad")
	# ---- the run
	check(await wait_until(func(): return current_scene != null and current_scene.get("net_match") == true and current_scene.can_process(), 90.0),
		"the host's START brings this player into the run")
	var m = current_scene
	var zm = m.zombies
	var me = m.player
	check(zm != null and zm.net_view and not zm.net_host and zm.squad.size() == 2, "this machine shows the host's run (a squad of two)")
	check(zm.zombies.size() == int(net.start_data.zmax) + 1, "the same zombie pool as the host (+ THE OVERLORD)")
	check(me.weapons.size() == 2 and me.weapons[0].id == "weapon_002", "the start kit (pistol, knife)")
	var pc = me.get_node("Controller")
	pc.set_physics_process(false)
	check(await wait_until(func(): return zm.round_no == 1 and zm.alive_count() > 0, 40.0),
		"ROUND 1 here too: the host's zombies rise on this machine")
	# ---- shoot the nearest zombie in sight until the host pays a kill
	var space = me.get_world_3d().direct_space_state
	var p0: int = zm.points
	var t0 := Time.get_ticks_msec()
	while zm.points < p0 + zm.KILL_POINTS and Time.get_ticks_msec() - t0 < 40000:
		var best = null
		var best_d := INF
		for z in zm.zombies:
			if not z.alive or z.rising > 0.0: continue
			var d: float = z.global_position.distance_to(me.global_position)
			if d > 30.0 or d >= best_d: continue
			var q := PhysicsRayQueryParameters3D.create(me.eye(), z.global_position + Vector3.UP * 1.0, 1)
			if not space.intersect_ray(q).is_empty(): continue
			best = z; best_d = d
		if best:
			me.aim_from = me.eye()
			me.aim_to = best.global_position + Vector3.UP * 1.0
			var dv: Vector3 = me.aim_to - me.aim_from
			me.aim_yaw = atan2(-dv.x, -dv.z)
			me.trigger = not me.trigger
		else:
			me.trigger = false
		await physics_frame
	me.trigger = false
	check(zm.points >= p0 + zm.KILL_POINTS, "KILL: the host pays this player for his kill (%d -> %d)" % [p0, zm.points])
	print("PEER kills done, alive zombies %d, round %d" % [zm.alive_count(), zm.round_no])
	# ---- shopping: the host set his purse to 9000
	await wait_until(func(): return zm.points >= 9000, 10.0)
	var perk = _station(zm, "perk", "second_wind")
	var wall = _station(zm, "wall", "weapon_006")
	var ok_perk: bool = await _buy_at(zm, me, perk.pos + perk.face * 1.2, "perk:second_wind",
		func(): return zm.stations.has_perk("second_wind"))
	var ok_wall: bool = await _buy_at(zm, me, wall.pos + wall.face * 1.1, "wall:weapon_006",
		func(): return me.weapons.any(func(w): return w.id == "weapon_006"))
	var west = null
	for d in zm.doors():
		if d.id == "west": west = d
	var b: Dictionary = west.barriers[0]
	var ok_door: bool = await _buy_at(zm, me, b.pos + Vector3(1.6, 0.2, 0.0), "door:west", func(): return west.open)
	await wait_until(func(): return zm.points == 9000 - 500 - 500 - 750, 5.0)
	check(ok_perk and ok_wall and ok_door and zm.points == 9000 - 500 - 500 - 750,
		"SHOP: a perk, a wall gun and a door, through the host (points %d)" % zm.points)
	var ids := []
	for w in me.weapons: ids.append(w.id)
	print("PEER weapons ", ",".join(ids))
	# ---- down, then revived by the host's player
	me.global_position = me.global_position   # stays where he is
	print("PEER ready to fall")
	check(await wait_until(func(): return not me.alive and zm.squad.is_down(me), 20.0), "DOWN: the host's word puts this player down")
	var life: int = me.net_life
	check(await wait_until(func(): return me.alive and not zm.squad.is_down(me), 20.0) and me.net_life > life,
		"REVIVED: the host's player gets him back up")
	print("PEER revived hp %.0f / %.0f" % [me.hp, me.max_hp])
	# ---- the end
	check(await wait_until(func(): return m.over, 30.0), "the run ends here too")
	var res: Dictionary = game.last_result.get("zombies", {})
	check(game.last_result.get("lan", false) and int(res.get("kills", 0)) >= 1 and int(res.get("points", 0)) > 0,
		"his results: a LAN run, his own kills and points (%s)" % str(res))
	check(await wait_until(func(): return current_scene != null and current_scene.name == "end", 15.0), "the results screen opens")
	current_scene._on_click("Button_Continue", "Button_Continue")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "lan" and net.active(), 10.0),
		"CONTINUE brings this player back to the room")
	_done()

func _station(zm, kind: String, id: String) -> Dictionary:
	for st in zm.stations.stations:
		if st.kind == kind and st.id == id: return st
	return {}

## Stand at `pos`, wait for the prompt `key`, press BUY, wait until `got`.
func _buy_at(zm, me, pos: Vector3, key: String, got: Callable) -> bool:
	me.global_position = pos
	me.velocity = Vector3.ZERO
	if not await wait_until(func(): return String(zm.prompt.get("key", "")) == key, 5.0):
		print("PEER no prompt %s at %s (prompt %s)" % [key, str(pos), str(zm.prompt.get("key", ""))])
		return false
	for i in 10: await physics_frame   # the host has him there too
	zm.try_buy()
	return await wait_until(got, 5.0)

func _done() -> void:
	print("PEER DONE fails=%d" % fails)
	quit(1 if fails > 0 else 0)
