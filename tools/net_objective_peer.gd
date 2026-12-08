extends SceneTree
## N3 LAN King of the Hill and Drop the Bomb, the second player: started by
## tools/net_objective_test.gd (do not run it alone). Joins the host's room (red), plays both
## matches from its side and prints CHECK lines the host test collects. Never writes the profile.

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

func in_match() -> bool:
	return current_scene != null and current_scene.get("net_match") == true and current_scene.can_process()

## Stand at `p` (this machine moves its own fighter; the host follows his input).
func stand(me, p: Vector3) -> void:
	me.global_position = p
	me.velocity = Vector3.ZERO
	me.reset_physics_interpolation()

func _init() -> void:
	Engine.set_meta("no_save", true)
	await process_frame
	net = root.get_node("Net")
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	prof.player_name = "PeerO"
	prof.skills = {"4": 3, "6": 2}   # TURRET and CLOAK on his two slots
	prof.skill_equip = ["4", "6"]
	prof.skill_slot2 = true
	change_scene_to_file("res://game/ui/screens/lan.tscn")
	await process_frame
	if not await wait_until(func(): return not net.rooms.is_empty(), 15.0):
		check(false, "the host's room is found")
		_done(); return
	current_scene._join(net.rooms.keys()[0])
	await wait_until(func(): return net.players.size() == 2 and net.status == "", 10.0)
	check(int(net.players[net.my_id()].team) == 0, "ROOM: this player plays red")
	await _koh()
	await _bomb()
	_done()

# ---------------------------------------------------------------- King of the Hill
func _koh() -> void:
	check(await wait_until(in_match, 90.0), "KOH: the host's START brings this player into King of the Hill")
	var m = current_scene
	var k = m.koh
	var me = m.player
	check(m.is_koh and k != null and k.net_view and m.net.ext == k, "KOH: this machine shows the host's hill")
	me.get_node("Controller").set_physics_process(false)
	# ---- his skills: pressed here, used by the host, played on both
	check(me.skills.count() == 2 and me.skills.slots[0].type == "4" and me.skills.slots[1].type == "6", "SKILLS: his two skills came with him")
	check(me.use_skill_button(0), "SKILLS: TURRET pressed (asks the host)")
	check(await wait_until(func(): return me.skills.turret != null and is_instance_valid(me.skills.turret), 5.0) and not me.skills.ready(0),
		"SKILLS: the host builds his turret; it stands here too, the button cools down")
	print("PEER turret up")
	check(await wait_until(func(): return not is_instance_valid(me.skills.turret) or me.skills.turret.dead, 15.0),
		"SKILLS: the host breaks it; it breaks here too")
	await wait_until(func(): return me.skills.ready(1), 5.0)
	check(me.use_skill_button(1) and await wait_until(func(): return me.cloaked, 5.0), "SKILLS: CLOAK through the host")
	var scored := [0]
	k.scored.connect(func(team, amount): if team == 0: scored[0] += amount)
	var picked := []
	k.bag_picked.connect(func(a, kind, amount): picked.append([a, kind, amount]))
	# into the hill: the host counts him after 5 s, then every 5 s
	check(await wait_until(func():
		if k.cur_index == 0: stand(me, k.center() + Vector3(1.0, 0.3, 0.0))
		return k.points[0] >= 10, 30.0), "KOH HOLD: standing in the hill scores for red (%s)" % str(k.points))
	check(scored[0] >= 10 and m.score[0] == k.points[0], "KOH: the score and its call-out here")
	print("PEER koh scored")
	# the host throws a red bag: it flies here too; he picks it up and is paid here
	check(await wait_until(func(): return k.bag_count() > 0, 20.0), "KOH BAG: the host's bag flies out here too")
	await wait_until(func(): return not k._bags.is_empty() and not k._bags[0].flying, 10.0)
	var gold0: int = prof.gold
	var crystal0: int = prof.crystal
	var bag_at: Vector3 = k._bags[0].node.global_position - Vector3.UP * k.BAG_Y_OFFSET if not k._bags.is_empty() else me.global_position
	check(await wait_until(func():
		stand(me, bag_at + Vector3.UP * 0.2)
		return not picked.is_empty(), 15.0) and k.bag_count() == 0,
		"KOH BAG: he takes it; the host says so and pays him on his machine (%s)" % str(picked))
	check(prof.gold > gold0 or prof.crystal > crystal0, "KOH BAG: his gold or crystals rose")
	print("PEER koh bag")
	# the host gives red 140: at 150 the hill moves (here too)
	check(await wait_until(func(): return k.moved_count >= 1 and k.cur_index != 0, 30.0), "KOH MOVE: the hill moves here when the host moves it")
	check(await wait_until(func(): return m.over, 40.0), "KOH END: the match ends here too")
	check(game.last_result.get("lan", false) and game.last_result.won and int(game.last_result.score[0]) == 300,
		"KOH END: red wins 300 here (%s)" % str(game.last_result.get("score")))
	await _back_to_room()

# ---------------------------------------------------------------- Drop the Bomb
func _bomb() -> void:
	check(await wait_until(in_match, 90.0), "BOMB: the host's START brings this player into Drop the Bomb")
	var m = current_scene
	var b = m.bomb
	var me = m.player
	check(m.is_bomb and b != null and b.net_view and m.net.ext == b, "BOMB: this machine shows the host's bomb")
	me.get_node("Controller").set_physics_process(false)
	# to the bomb: the host gives it to him
	check(await wait_until(func():
		if b.state != b.CARRIED: stand(me, b.born.global_position + Vector3(0.0, 0.2, 0.6))
		return b.state == b.CARRIED and b.carrier == me, 20.0), "BOMB PICK: he touches it; the host makes him the carrier")
	await wait_until(func(): return b.bomb.global_position.distance_to(me.global_transform * b.CARRY_OFFSET) < 0.5, 3.0)
	check(b.bomb.global_position.distance_to(me.global_transform * b.CARRY_OFFSET) < 0.5, "BOMB: it floats beside him here")
	# into the blue base
	var base: Vector3 = b.base_of(1).global_position
	var gold0: int = prof.gold
	var scored := []
	b.scored.connect(func(team, who): scored.append([team, who]))
	check(await wait_until(func():
		if b.state == b.CARRIED: stand(me, base - me.global_basis * b.CARRY_OFFSET + Vector3.UP * 0.1)
		return b.state == b.EXPLODING, 15.0), "BOMB SCORE: in the blue base the bomb goes off")
	check(b.points[0] == 1 and not scored.is_empty() and scored[0][1] == me, "BOMB SCORE: red 1, his score (%s)" % str(b.points))
	check(prof.gold >= gold0 + b.REWARD_GOLD, "BOMB SCORE: his reward is paid on his machine (%d -> %d)" % [gold0, prof.gold])
	check(await wait_until(func(): return me.global_position.distance_to(base) > 6.0, 4.0), "BOMB SCORE: he is sent back to a red spawn point")
	check(await wait_until(func(): return b.state == b.IDLE and b._explode_left == 0, 12.0), "BOMB: back at its base when the host says")
	print("PEER bomb scored")
	# again, then the host kills him: it drops where he fell
	check(await wait_until(func():
		if b.state != b.CARRIED and b.pickable(): stand(me, b.born.global_position + Vector3(0.0, 0.2, 0.6))
		return b.state == b.CARRIED and b.carrier == me, 20.0), "BOMB: he takes it again once the shield is down")
	print("PEER carries again")
	check(await wait_until(func(): return b.state == b.DROPPED and not me.alive, 15.0), "BOMB DROP: he dies, it drops here too")
	check(await wait_until(func(): return m.over, 40.0), "BOMB END: the match ends here too")
	check(game.last_result.get("lan", false) and game.last_result.won and game.last_result.score == [1, 0],
		"BOMB END: red wins 1-0 here (%s)" % str(game.last_result.get("score")))
	await _back_to_room()

func _back_to_room() -> void:
	check(await wait_until(func(): return current_scene != null and current_scene.name == "end", 15.0), "the results screen opens")
	current_scene._on_click("Button_Continue", "Button_Continue")
	check(await wait_until(func(): return current_scene != null and current_scene.name == "lan" and net.active(), 10.0),
		"CONTINUE brings this player back to the room")
	print("PEER in room")

func _done() -> void:
	print("PEER DONE fails=%d" % fails)
	quit(1 if fails > 0 else 0)
