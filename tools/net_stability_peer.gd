extends SceneTree
## N5 LAN stability, the other machine: started by tools/net_stability_test.gd (do not run it alone)
## with a mode after "--":
##   load  joins the host's room and stays put while the match loads (the host kills this process)
##   hero  joins as a Mecha smith, flies his Unmanned plane, then waits (the host kills this process)
##   host  hosts a room, starts when the test joins, closes the room when the test asks (a file)
## Prints CHECK / PEER lines the test collects. Never writes the profile.

const LEAVE_FILE := "user://net_stability_leave"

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
	var args := OS.get_cmdline_user_args()
	var mode: String = args[0] if not args.is_empty() else "load"
	prof.player_name = "Peer" + mode.capitalize()
	prof.level = 10
	prof.professions["7"] = {"a": 6, "w": 6}
	prof.hero_sets[0] = {"prof": "7", "skill": ""}
	prof.battle_set = 0
	change_scene_to_file("res://game/ui/screens/lan.tscn")
	await process_frame
	await process_frame
	match mode:
		"host": await _host()
		_:
			if not await wait_until(func(): return not net.rooms.is_empty(), 15.0):
				check(false, "the host's room is found")
				_done(); return
			current_scene._join(net.rooms.keys()[0])
			check(await wait_until(func(): return net.players.size() >= 2 and net.status == "", 10.0), "ROOM: joined")
			print("PEER joined")
			if mode == "hero": await _hero()
			else:
				await wait_until(func(): return net.in_match, 60.0)
				print("PEER loading")
				await pause(60.0)
	_done()

## Flies his plane, then waits to be killed (the host checks the bot takes over).
func _hero() -> void:
	current_scene._next_set()
	check(prof.battle_profession() == "7", "ROOM: his Mecha smith")
	check(await wait_until(in_match, 90.0), "HERO: the match starts")
	var m = current_scene
	var me = m.player
	me.get_node("Controller").set_physics_process(false)
	check(await wait_until(func(): return m.hud.net_indicator_color() == Color.GREEN, 3.0) and net.ping_ms() >= 0,
		"LIGHT: the network light is green here (ping %d ms)" % net.ping_ms())
	check(await wait_until(func(): return me.hero.can_use(1), 15.0) and me.use_skill_button(2), "PLANE: pressed (asks the host)")
	check(await wait_until(func(): return is_instance_valid(me.hero.remote) and me.hero.remote.has_method("recall"), 5.0), "PLANE: it is up")
	print("PEER plane up")
	await pause(60.0)

## Hosts; the test joins, the match starts; it closes the room when the test writes LEAVE_FILE.
func _host() -> void:
	current_scene._on_host()
	net.set_room("mode", "Team Deathmatch")
	net.set_room("map", 0)
	net.set_room("bots", true)
	print("PEER hosting")
	check(await wait_until(func(): return net.players.size() == 2 and net.all_in_room(), 40.0), "HOST: the test joins")
	await pause(0.5)
	net.start()
	check(await wait_until(in_match, 90.0), "HOST: the match starts")
	print("PEER in match")
	await wait_until(func(): return FileAccess.file_exists(LEAVE_FILE), 120.0)
	net.leave()
	print("PEER closed the room")
	await pause(1.0)

func _done() -> void:
	print("PEER DONE fails=%d" % fails)
	quit(1 if fails > 0 else 0)
