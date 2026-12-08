extends SceneTree
## G25 Zombies Survival (Extended edition) on Map011 Spaceport: edition gating, the round curve,
## the start in the pool hall, zombies rising (out of a hole in the floor, never inside a wall) and
## chasing through the open zones only, claws, points, buying a barrier, routing through open
## passages, stuck and left-behind zombies moved, rounds advancing, the pool, a bot-driven player
## fighting the horde, and game over with the end report. No static class types (handoff lesson 9).
##   godot --headless --path . --script tools/zombies_test.gd [-- ar]
var failures := 0
var game
var prof
var m
var zm
var p

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func wait(t: float) -> void:
	await create_timer(t).timeout

func start(mode: String) -> void:
	game.settings.map = "Map011_Net"; game.settings.mode = mode; game.settings.bots_per_team = 4
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	m = current_scene
	zm = m.zombies
	p = m.player

func live() -> Array:
	return zm.zombies.filter(func(z): return z.alive)

func _init() -> void:
	await process_frame
	seed(2500)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	var edition = load("res://game/core/edition.gd")
	var zmode = load("res://mods/comi_zombies/zombie_mode.gd")
	# ---------------- the round curve (README_AR G25)
	check(zmode.round_count(1) == 6 and zmode.round_count(5) == 17 and zmode.round_count(10) == 36 and zmode.round_count(20) == 88,
		"zombies a round: 6 / 17 / 36 / 88 at rounds 1 / 5 / 10 / 20")
	check(zmode.round_hp(1) == 150.0 and zmode.round_hp(9) == 950.0 and is_equal_approx(zmode.round_hp(10), 1045.0),
		"health: 150, +100 a round to 950 at round 9, then x1.1")
	check(zmode.runner_share(2) == 0.0 and zmode.runner_share(3) > 0.0 and zmode.runner_share(9) >= 0.9, "runners from round 3, most from round 9")
	# ---------------- Classic: the mode does not exist
	edition.force(0)
	await start("Zombies")
	check(not m.is_zombies and m.zombies == null and game.settings.mode == "Team Deathmatch" and get_nodes_in_group("actors").size() == 8,
		"Classic: a stale Zombies setting plays Team Deathmatch")
	# ---------------- Extended
	edition.force(1)
	await start("Zombies")
	check(m.is_zombies and zm != null and m.tasks == null, "Extended: Zombies starts on Map011 Spaceport (no mode tasks)")
	if zm == null:
		_finish(user_state); return
	check(zm._pool.size() == zm.max_alive and zm.zombies.size() == zm.max_alive + 1 and zm.max_alive == zm.MAX_ALIVE and live().is_empty(), "%d pooled zombies (+ THE OVERLORD, parked), none risen before round 1" % zm._pool.size())
	check(get_nodes_in_group("actors").filter(func(a): return a.get_node_or_null("Controller") != null).size() == 1, "no bots: the player alone")
	check(zm.zone_at(p.global_position) == "pool" and Vector2(p.global_position.x, p.global_position.z).distance_to(Vector2(0, 14)) < 0.5,
		"the player starts in the pool hall (%s %s)" % [zm.zone_at(p.global_position), p.global_position])
	check(zm.points == 500, "500 points to start")
	var hud = m.hud
	var tci: Control = hud.view.nodes[hud.view.find_path("TopCenterInfo")]
	check(not tci.visible and zm.hud_node.is_inside_tree(), "HUD: zombies layer replaces the team score")
	var vs: Vector2 = root.get_visible_rect().size
	var pts_box: Rect2 = zm.hud_node._points_bg.get_rect()
	check(pts_box.position.x < vs.x * 0.1 and pts_box.end.y < vs.y * 0.3, "HUD: the points sit top left, under the health bar (%s)" % pts_box)
	check(zm.doors().size() == 8 and zm.doors().all(func(d): return not d.open), "eight closed doors")
	var space = p.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(Vector3(-29.0, 10001.2, 0.0), Vector3(-35.0, 10001.2, 0.0), 1)
	var hit: Dictionary = space.intersect_ray(ray)
	check(not hit.is_empty() and String(hit.collider.name).begins_with("Barrier_west"), "the west barrier stops shots and sight")
	var nray := PhysicsRayQueryParameters3D.create(Vector3(-0.3, 10001.2, -35.0), Vector3(-0.3, 10001.2, -41.0), 1)
	hit = space.intersect_ray(nray)
	check(not hit.is_empty() and String(hit.collider.name).begins_with("Barrier_north"), "the north barrier (across z) stops shots too")
	# every barrier waypoint is open floor (the zombies' route through each door)
	var bad_wp := []
	for d in zm.doors():
		for b in d.barriers:
			for w in [b.pa, b.pb]:
				var fh: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(w + Vector3.UP * 3.0, w + Vector3.DOWN * 3.0, 1))
				if fh.is_empty() or not m.spawn_ok(fh.position): bad_wp.append([d.id, w])
	check(bad_wp.is_empty(), "every barrier waypoint is open floor %s" % [bad_wp])
	# walking into the closed barrier does not get through
	p.invuln = 9999.0
	p.global_position = Vector3(-29.0, 10000.2, 0.0)
	p.aim_yaw = PI * 0.5
	var pc = p.get_node("Controller")
	pc.set_physics_process(false)
	p.move_input = Vector3(-1, 0, 0)
	await wait(1.5)
	p.move_input = Vector3.ZERO
	check(p.global_position.x > -31.6, "a closed barrier blocks the player (x %.1f)" % p.global_position.x)
	p.global_position = Vector3(0.0, 9998.2, 10.0)
	# ---------------- round 1: rise and chase
	var t := 0.0
	while zm.round_no < 1 and t < 6.0:
		await wait(0.1); t += 0.1
	check(zm.round_no == 1 and zm.remaining() == 6, "round 1 starts with 6 zombies (round %d, %d)" % [zm.round_no, zm.remaining()])
	t = 0.0
	while live().size() < 3 and t < 12.0:
		await wait(0.2); t += 0.2
	var zs := live()
	check(zs.size() >= 3, "zombies rise one after another (%d up)" % zs.size())
	check(zs.all(func(z): return zm.zone_at(z.global_position) == "pool"), "they rise in open zones only")
	var holes: Array = m.get_children().filter(func(n): return n.name.begins_with("SpawnHole"))
	var holed := zs.filter(func(z): return holes.any(func(h): return h.visible and Vector2(h.global_position.x - z.global_position.x, h.global_position.z - z.global_position.z).length() < 1.0))
	check(holed.size() >= 1 and holes.size() <= zm.max_alive, "a hole opens in the floor where a zombie rises (%d of %d, %d holes)" % [holed.size(), zs.size(), holes.size()])
	# spawn spots: room for a zombie, on the walkable floor, none inside a wall or crate
	var n_c := 0
	var bad_c := 0
	for zid in zm._cands:
		for c in zm._cands[zid]:
			n_c += 1
			if not zm.spawn_clear(c) and not zm._crowded(c): bad_c += 1
	check(n_c > 150 and bad_c == 0 and zm._cands.get("pool", []).size() > 10,
		"%d spawn spots (%d in the pool hall), all clear of walls (%d bad)" % [n_c, zm._cands.get("pool", []).size(), bad_c])
	var wall_spot := Vector3(-24.2, 9997.97, 9.0)   # against the pool hall's west wall: no room
	check(not zm.spawn_clear(wall_spot) and zm.spawn_clear(Vector3(0.0, 9997.97, 22.5)), "a spot against a wall is refused, open floor is fine")
	var on_glass := 0
	for c in zm._cands.get("pool", []):
		if Vector2(c.x, c.z).length() < 21.0: on_glass += 1
	check(on_glass == 0 and not zm.spawn_clear(Vector3(0.0, 9997.97, -4.0)), "no zombie rises on the pool's see-through glass (%d)" % on_glass)
	check(zs.all(func(z): return z.max_hp == 150.0 and z.hp > 0.0 and not z.runner), "round 1: 150 HP walkers")
	var z0 = zs[0]
	check(z0.rising > 0.0 or z0.rig.clip in ["ZRise", "ZWalk", "ZIdle"], "a new zombie climbs out of the floor (ZRise)")
	var d0: float = z0.global_position.distance_to(p.global_position)
	await wait(4.0)
	var d1: float = z0.global_position.distance_to(p.global_position)
	check(d1 < d0 - 3.0 or d1 < 2.5, "the zombie walks at the player (%.1f -> %.1f m)" % [d0, d1])
	check(z0.rig.clip in ["ZWalk", "ZAttack", "ZIdle", "ZHit"], "walk cycle while chasing (%s)" % z0.rig.clip)
	# ---------------- claws
	p.invuln = 0.0
	p.hp = p.max_hp; p.shield = p.max_shield
	var before: float = p.hp + p.shield
	z0.global_position = p.global_position + Vector3(0.0, 0.05, -1.2)
	z0._cool = 0.0
	await wait(1.6)
	check(p.hp + p.shield < before - 30.0, "a swing claws the player (%.0f -> %.0f)" % [before, p.hp + p.shield])
	p.invuln = 9999.0
	# ---------------- points
	var pts0: int = zm.points
	z0.take_damage(20.0, p, false, "weapon_002")
	check(zm.points == pts0 + 10, "+10 for a hit (%d)" % (zm.points - pts0))
	pts0 = zm.points
	z0.take_damage(9999.0, p, true, "weapon_002")
	check(not z0.alive and zm.points == pts0 + 100 and zm.headshots == 1 and zm.kills == 1, "+100 for a headshot kill, no hit points on the killing shot (%d)" % (zm.points - pts0))
	var z1 = live()[0]
	pts0 = zm.points
	z1.take_damage(9999.0, p, false, "weapon_007")
	check(zm.points == pts0 + 130 and zm.knife_kills == 1, "+130 for a knife kill")
	await wait(z0.CORPSE_TIME + 0.4)
	check(z0 in zm._pool and not z0.visible, "a corpse goes back to the pool")
	# ---------------- a zombie that cannot get anywhere rises again elsewhere
	t = 0.0
	while live().is_empty() and t < 10.0:
		await wait(0.2); t += 0.2
	var zst = live()[0]
	zst.rising = 0.0
	var spd: float = zst.move_speed
	zst.move_speed = 0.0
	var at: Vector3 = zst.global_position
	var life: int = zst._life_id
	t = 0.0
	while zst._life_id == life and t < 8.0:
		await wait(0.1); t += 0.1
	check(zst._life_id != life and zst.global_position.distance_to(at) > 1.0 and zst.alive,
		"a stuck zombie climbs out somewhere else after %.1f s" % t)
	zst.move_speed = spd
	# ---------------- buying the west wing
	zm.points = 600
	p.global_position = Vector3(-29.5, 10000.0, 0.0)
	await wait(0.2)
	check(not zm.prompt.is_empty() and zm.prompt.cost == 750 and not zm.prompt.ok and zm.prompt.text == "OPEN WEST WING",
		"at the barrier: OPEN WEST WING 750, short of points")
	check(not zm.try_buy() and zm.points == 600, "not enough points: nothing bought")
	zm.points = 1000
	await wait(0.1)
	check(zm.try_buy() and zm.points == 250, "bought for 750")
	check(zm.doors()[0].open and zm.zone_open("west") and not zm.zone_open("east") and not zm.zone_open("north"),
		"the west wing is open, the east wing and the north deck still closed")
	await wait(0.8)
	check(space.intersect_ray(ray).is_empty(), "the barrier is gone")
	p.move_input = Vector3(-1, 0, 0)
	await wait(1.0)
	p.move_input = Vector3.ZERO
	check(zm.zone_at(p.global_position) == "west", "the player walks into the west wing (%s)" % zm.zone_at(p.global_position))
	# ---------------- routing through open passages only
	zm.open_door(zm.doors()[4])   # northwest: the north deck opens from the west wing; the pool's north door stays shut
	check(zm.zone_open("north") and not zm.doors()[2].open, "the northwest door opens the north deck")
	p.global_position = Vector3(0.0, 9998.2, 10.0)
	var probe = live()[0] if not live().is_empty() else zm.zombies[0]
	var keep: Vector3 = probe.global_position
	probe.global_position = Vector3(-20, 10000.2, -46)
	var goal: Vector3 = zm.route_goal(probe)
	check(goal.distance_to(Vector3(-39.94, 10000, -31.5)) < 0.5, "a zombie on the north deck heads round through the west wing, not the shut north door (%s)" % goal)
	probe.global_position = Vector3(-40, 10000.2, 0)
	goal = zm.route_goal(probe)
	check(goal.distance_to(Vector3(-28.5, 10000, 0.0)) < 0.5, "from the west wing it heads into the pool hall (%s)" % goal)
	probe.global_position = keep
	# left far behind, out of sight: it rises again nearer the player
	if probe.alive:
		var lf: int = probe._life_id
		probe.rising = 0.0
		probe._swing = -1.0; probe._flinch = 0.0
		probe.global_position = Vector3(-20, 10000.2, -46)
		probe.reset_physics_interpolation()
		probe._far_t = probe.FAR_TIME + 1.0
		await wait(0.3)
		check(probe._life_id != lf and probe.global_position.distance_to(p.global_position) <= zm.SPAWN_MAX + 1.0,
			"a zombie left far behind out of sight comes back nearer (%.0f m)" % probe.global_position.distance_to(p.global_position))
	# ---------------- the round ends, the next one is harder
	for z in live(): z.take_damage(99999.0, p, false, "weapon_002")
	zm.to_spawn = 0
	await wait(0.3)
	check(zm.state == zm.BREAK, "round 1 cleared: a break")
	zm.state_t = 0.1
	await wait(0.4)
	check(zm.round_no == 2 and zm.remaining() == 8, "round 2: 8 zombies (%d)" % zm.remaining())
	t = 0.0
	while live().is_empty() and t < 8.0:
		await wait(0.2); t += 0.2
	check(not live().is_empty() and live()[0].max_hp == 250.0, "round 2 zombies have 250 HP")
	# ---------------- a bot-driven player fights the horde
	pc.queue_free()
	var bc = load("res://game/core/bot_controller.gd").new(); bc.name = "Controller"; p.add_child(bc)
	var k0: int = zm.kills
	var e0: int = zm.earned
	t = 0.0
	while t < 45.0 and not m.over:
		p.hp = p.max_hp   # the fight is under test here, not the bot's survival (pistol and knife only)
		await physics_frame
		t += 1.0 / 60.0
	check(zm.kills > k0 and zm.earned > e0, "the player's bot fights them: %d kills, +%d points in 45 s (round %d)" % [zm.kills - k0, zm.earned - e0, zm.round_no])
	var stuck := 0
	for z in live():
		if z.rising <= 0.0 and z._stuck_n >= 2: stuck += 1
	check(stuck == 0, "no zombie stuck (%d)" % stuck)
	check(live().size() <= zm.max_alive, "never more than %d up" % zm.max_alive)
	# ---------------- game over
	var gold0: int = prof.gold
	p.invuln = 0.0
	p.take_damage(999999.0, live()[0] if not live().is_empty() else null, false, "zombie")
	await wait(0.3)
	check(m.over and game.last_result.get("mode", "") == "Zombies", "down = game over")
	var res: Dictionary = game.last_result.get("zombies", {})
	check(int(res.get("round", 0)) == zm.round_no and int(res.get("kills", -1)) == zm.kills and int(res.get("points", -1)) == zm.earned,
		"the report: round %d, %d kills, %d points" % [int(res.get("round", 0)), int(res.get("kills", 0)), int(res.get("points", 0))])
	check(prof.gold > gold0 and prof.zombie_best == zm.round_no, "rewards paid (+%d gold), best round saved (%d)" % [prof.gold - gold0, prof.zombie_best])
	await wait(4.5)
	var end = current_scene
	check(end.scene_file_path.ends_with("end.tscn"), "the battle report opens")
	if end.scene_file_path.ends_with("end.tscn"):
		var title: String = end.view.widgets[end.view.find_path("Label - Title")].text
		check(title.begins_with("GAME OVER  ROUND"), "report title: %s" % title)
		check(end.balance_label != null and end.balance_label.text.contains("KILLS"), "the run in numbers beside the report")
	_finish(user_state)

func _finish(user_state) -> void:
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("ZOMBIES TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
