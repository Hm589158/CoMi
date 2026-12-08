extends SceneTree
## G25 Zombies Z3 (Extended edition, Map011 Spaceport): the kinds of zombie. Their curves (which
## round brings which kind, caps, boss rounds and health), each kind's stats, size and tint on a
## pooled zombie (and back to a walker), the exploder going off next to the player and when shot in
## a crowd (the blast kills the zombies around it for the player's points, a chain of exploders),
## the brute not flinching, the boss (HUD bar, no Insta-Kill, no Nuke, its charge, its slam, the
## Max Ammo and bonus when it dies), where they rise (Z3d: near zones, by the walk, on the floor,
## not pushed out of the hole) and the boss rising in a boss round. No static class types
## (handoff lesson 9).
##   godot --headless --path . --script tools/zombies_z3_test.gd
var failures := 0
var game
var prof
var m
var zm
var p
var K

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func wait(t: float) -> void:
	await create_timer(t).timeout

func floor_at(x: float, z: float) -> Vector3:
	var space = p.get_world_3d().direct_space_state
	var from := Vector3(x, 10006.0, z)
	var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 14.0, 1))
	return hit.position if not hit.is_empty() else Vector3(x, 9997.97, z)

## A pooled zombie of `kind` standing (already risen) at x, z, facing the player.
func put(kind: String, x: float, z: float):
	var zo = zm._pool.pop_back()
	zo.apply_kind(kind, zm.round_no, zm.round_hp(zm.round_no), zm.round_damage(zm.round_no), 0.0)
	var pos := floor_at(x, z)
	var to: Vector3 = p.global_position - pos
	zo.spawn_at(Transform3D(Basis(Vector3.UP, atan2(-to.x, -to.z)), pos))
	zo.rising = 0.0
	return zo

func clear_all() -> void:
	for z in zm.zombies:
		if z.alive:
			z.blown = true   # no blasts while clearing
			z.take_damage(z.hp + 1.0, null, false, "test")
	await wait(0.2)
	for z in zm.zombies:
		if not z.alive: zm.recycle(z)

func heal() -> void:
	p.invuln = 0.0
	p.hp = p.max_hp
	p.shield = p.max_shield
	p._since_hit = 99.0

## Health and shield together (a hit takes the shield first).
func life() -> float:
	return p.hp + maxf(0.0, p.shield)

func _init() -> void:
	await process_frame
	seed(2503)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	K = load("res://mods/comi_zombies/zombie_kinds.gd")
	# ---------------- curves
	check(K.share("sprinter", 3) == 0.0 and K.share("sprinter", 4) > 0.0 and K.share("exploder", 4) == 0.0 and K.share("exploder", 5) > 0.0
		and K.share("brute", 5) == 0.0 and K.share("brute", 6) > 0.0, "sprinters from round 4, exploders from 5, brutes from 6")
	var early := 0
	for i in 300:
		if K.pick(3, {}) != "walker": early += 1
	check(early == 0, "rounds 1-3: walkers only")
	var tally := {}
	for i in 4000:
		var k: String = K.pick(12, {})
		tally[k] = int(tally.get(k, 0)) + 1
	check(tally.get("walker", 0) > 2400 and tally.get("sprinter", 0) > 350 and tally.get("exploder", 0) > 250 and tally.get("brute", 0) > 150,
		"round 12 mix %s" % tally)
	var capped := 0
	for i in 400:
		var k: String = K.pick(12, {"exploder": 3, "brute": 2})
		if k == "exploder" or k == "brute": capped += 1
	check(capped == 0, "at most 3 exploders and 2 brutes (round 12) on the map")
	check(K.is_boss_round(5) and K.is_boss_round(10) and not K.is_boss_round(4) and not K.is_boss_round(6) and K.boss_count(20) == 2 and K.boss_count(15) == 1,
		"boss rounds 5, 10, 15 (two bosses from round 20)")
	check(is_equal_approx(K.boss_hp(5), 5900.0), "boss health at round 5: 5900")
	# ---------------- the match
	load("res://game/core/edition.gd").force(1)
	game.settings.map = "Map011_Net"; game.settings.mode = "Zombies"
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	# Z3f: started the way the loading screen does (loading.gd): built disabled under its art (out of
	# the physics space, every ray misses), warmed up, then switched on
	m = load("res://game/match.tscn").instantiate()
	m.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(m)
	await m.warm_up()
	current_scene = m
	m.process_mode = Node.PROCESS_MODE_INHERIT
	for i in 20: await physics_frame
	zm = m.zombies
	p = m.player
	var st0: Array = zm.layout.player_start
	check(zm.zone_at(p.global_position) == "pool" and Vector2(p.global_position.x - st0[0], p.global_position.z - st0[1]).length() < 1.0,
		"Z3f: after the loading screen the run starts in the pool hall (%s)" % zm.zone_at(p.global_position))
	var floating := 0
	for st in zm.stations.stations:
		var hit: Dictionary = zm._floor_hit(st.node.global_position + Vector3.UP * 0.2) if st.has("node") else {}
		if hit.is_empty() or absf(hit.position.y - st.node.global_position.y) > 0.3: floating += 1
	check(zm.stations.stations.size() > 0 and floating == 0 and zm.box != null, "Z3f: the stations and the box stand on the floor (%d off it)" % floating)
	if zm == null:
		check(false, "Zombies did not start"); _finish(user_state); return
	zm.state = zm.BREAK; zm.state_t = 99999.0   # no rounds of their own: the test places every zombie
	zm.round_no = 8
	while zm._cands.is_empty(): await process_frame
	var pc = p.get_node("Controller")
	p.global_position = floor_at(0.0, 12.0) + Vector3.UP * 0.1
	pc.yaw = 0.0
	await wait(0.3)
	# ---------------- each kind on a pooled zombie
	var w8: float = zm.round_hp(8)
	var sp = put("sprinter", -10.0, -20.0)
	check(sp.kind == "sprinter" and sp.runner and sp.move_speed > 6.5 and is_equal_approx(sp.max_hp, w8 * 0.6) and sp.rig.scale.x < 1.0,
		"sprinter: %.1f m/s, %d hp (0.6 x), smaller" % [sp.move_speed, sp.max_hp])
	var br = put("brute", 10.0, -20.0)
	check(br.kind == "brute" and is_equal_approx(br.max_hp, w8 * 3.5) and is_equal_approx(br.rig.scale.x, 1.32) and br.damage > zm.round_damage(8) * 1.5
		and br._capsule.radius > 0.4, "brute: %d hp (3.5 x), 1.32 x as big, hits %d" % [br.max_hp, br.damage])
	var tint_ok := true
	for mi in br._skins:
		var c = mi.get_instance_shader_parameter("team_tint")
		if c == null or not c.is_equal_approx(K.KINDS.brute.tint): tint_ok = false
	check(tint_ok and br._skins.size() > 0, "brute: its skin tint on every mesh")
	br.take_damage(br.max_hp * 0.4, p, true, "weapon_002")
	await physics_frame
	check(br._flinch <= 0.0 and br.alive, "brute: a heavy headshot does not stagger it")
	var reach_ok: bool = br.reach() > sp.reach() * 1.2
	check(reach_ok, "the big ones reach further (brute %.2f, sprinter %.2f)" % [br.reach(), sp.reach()])
	await clear_all()
	# back to a walker: everything reset
	var wk = put("walker", 0.0, -20.0)
	var reset_ok: bool = wk.size == 1.0 and wk.rig.scale.is_equal_approx(Vector3.ONE) and is_equal_approx(wk._capsule.radius, 0.38) and wk.rig.visible
	for mi in wk._skins:
		var c = mi.get_instance_shader_parameter("team_tint")
		if c != null and not c.is_equal_approx(Color(1, 1, 1)): reset_ok = false
	check(reset_ok, "a pooled zombie rises as a walker again: size, capsule and tint reset")
	await clear_all()
	# spawning: a hole the size of the kind, a spot with room for it
	var pts := 0
	for i in 40:
		var c = zm._pick_spawn(1.75)
		if c != null and zm.spawn_clear(c, 1.75): pts += 1
	check(pts > 30, "the boss finds room to rise (%d of 40 picks)" % pts)
	# ---------------- exploder next to the player
	heal()
	var ex = put("exploder", 0.0, 8.5)
	var hp0: float = life()
	var t := 0.0
	while ex._prime < 0.0 and t < 4.0:
		await physics_frame; t += 1.0 / 60.0
	check(ex._prime >= 0.0, "exploder: primes next to the player (%.1f s)" % t)
	var b0: int = zm.blasts
	await wait(1.2)
	check(zm.blasts == b0 + 1 and not ex.alive and not ex.rig.visible, "exploder: goes off and is blown to bits")
	check(life() < hp0 - p.max_hp * 0.2 and p.alive, "exploder: the blast hurts the player (%d -> %d)" % [hp0, life()])
	await clear_all()
	# ---------------- exploder shot in a crowd, far from the player: a chain, the player's kills
	heal()
	var spots := [Vector2(-16.0, -14.0), Vector2(-13.0, -14.0), Vector2(-15.0, -12.5), Vector2(-17.0, -15.4), Vector2(-17.2, -12.6), Vector2(-12.0, -15.5)]
	var fixture_ok := true
	for s in spots:
		var f := floor_at(s.x, s.y)
		if not zm._blast_reaches(floor_at(-16.0, -14.0) + Vector3.UP * 0.9, f + Vector3.UP): fixture_ok = false
	check(fixture_ok, "test crowd: nothing between the blast and any of them")
	var ex1 = put("exploder", spots[0].x, spots[0].y)
	var ex2 = put("exploder", spots[1].x, spots[1].y)
	var crowd := []
	for o in spots.slice(2):
		crowd.append(put("walker", o.x, o.y))
	for z in crowd + [ex1, ex2]:
		z.set_physics_process(false)   # standing still for the test
	var k0: int = zm.kills
	var pts0: int = zm.points
	hp0 = life()
	ex1.take_damage(ex1.hp + 1.0, p, false, "weapon_002")
	await wait(0.6)
	check(not ex2.alive and zm.blasts == b0 + 3, "a chain: the second exploder goes off in the first one's blast")
	check(crowd.all(func(z): return not z.alive), "the blasts kill the walkers around them")
	check(zm.kills == k0 + 6 and zm.points > pts0 + 6 * zm.KILL_POINTS, "every blast kill is the player's (%d kills, +%d points)" % [zm.kills - k0, zm.points - pts0])
	check(life() == hp0, "a blast far from the player does not hurt him")
	for z in crowd + [ex1, ex2]: z.set_physics_process(true)
	await clear_all()
	# ---------------- boss
	heal()
	var boss = put("boss", 0.0, -1.0)
	boss._charge_cool = 99.0
	await wait(0.2)
	check(zm.boss() == boss and is_equal_approx(boss.max_hp, K.boss_hp(8) * zm.boss_scale()) and is_equal_approx(boss.rig.scale.x, 1.75), "boss: %d hp (x%.2f for the squad, Z3c), 1.75 x as big" % [boss.max_hp, zm.boss_scale()])
	check(zm.hud_node._boss_bg.visible and zm.hud_node._boss_name.text == K.BOSS_NAME, "HUD: the boss's name and health bar")
	zm.powerups.timers["insta"] = 30.0
	var bhp: float = boss.hp
	boss.take_damage(100.0, p, false, "weapon_002")
	var hit: float = 100.0 * zm.ARS.zombie_mul("weapon_002")   # Z7: the Zombies damage table
	check(boss.alive and absf(boss.hp - (bhp - hit)) < 1.0, "Insta-Kill does not one-shot the boss")
	zm.powerups.timers.clear()
	zm.nuke(0)
	await wait(1.1)
	check(boss.alive, "the Nuke does not kill the boss")
	await physics_frame
	var bar_w: float = zm.hud_node._boss_fill.size.x
	boss.take_damage(boss.max_hp * 0.5, p, false, "weapon_002")
	await process_frame; await process_frame
	check(zm.hud_node._boss_fill.size.x < bar_w * 0.7, "HUD: the bar drops with its health")
	# the charge: the player out in the open at mid range
	heal()
	boss.global_position = floor_at(0.0, -1.0)
	p.global_position = floor_at(0.0, 10.0) + Vector3.UP * 0.1
	boss._charge = 0; boss._charge_cool = 0.0; boss._swing = -1.0; boss._flinch = 0.0
	hp0 = life()
	var top := 0.0
	var wound := false
	t = 0.0
	while t < 3.0:
		await physics_frame; t += 1.0 / 60.0
		if boss._charge == 1: wound = true
		top = maxf(top, Vector2(boss.velocity.x, boss.velocity.z).length())
		if life() < hp0: break
	check(wound and top > 8.0, "boss: winds up and charges (%.1f m/s)" % top)
	check(life() < hp0 - 100.0 and p.last_hit_explode, "boss: the charge hits the player hard (%d -> %d)" % [hp0, life()])
	# the slam: a crater in front of it
	heal()
	var holes0: int = zm._holes.filter(func(h): return not h.free_for_reuse()).size()
	boss._charge = 0; boss._charge_cool = 99.0
	t = 0.0
	while t < 4.0 and not boss._hit_done:
		await physics_frame; t += 1.0 / 60.0
	await physics_frame
	var holes1: int = zm._holes.filter(func(h): return not h.free_for_reuse()).size()
	check(boss._hit_done and holes1 > holes0, "boss: its claw slams the ground (a crater)")
	# it dies: bonus, a Max Ammo
	var bk0: int = zm.boss_kills
	pts0 = zm.points
	boss.take_damage(boss.hp + 1.0, p, false, "weapon_002")
	await physics_frame
	check(zm.boss_kills == bk0 + 1 and zm.points >= pts0 + 1000, "boss slain: +%d points" % (zm.points - pts0))
	check(zm.powerups.drops.any(func(d): return d.kind == "max_ammo"), "boss slain: a Max Ammo where it fell")
	await wait(0.2)
	check(not zm.hud_node._boss_bg.visible, "HUD: the boss bar goes")
	await clear_all()
	for d in zm.powerups.drops.duplicate(): d.node.queue_free()
	zm.powerups.drops.clear()
	# ---------------- Z3e: the round's last few run and get marked; the camera fade
	await clear_all()
	var lw1 = put("walker", -6.0, -4.0)
	var lw2 = put("walker", 6.0, -4.0)
	var lw3 = put("walker", 0.0, -8.0)
	for z in [lw1, lw2, lw3]:
		z.runner = false; z.move_speed = 2.2
	zm.to_spawn = 0
	zm.state = zm.ACTIVE
	await wait(0.2)
	check(not lw1.runner and not lw2.runner and not lw3.runner, "three left: the walkers still walk")
	check(zm.marked().is_empty(), "not marked at once")
	lw3.blown = true
	lw3.take_damage(lw3.hp + 1.0, null, false, "test")
	await wait(0.2)
	check(lw1.runner and lw2.runner and lw1.move_speed >= 5.0, "the last two break into a run (%.1f m/s)" % lw1.move_speed)
	zm._last_t = zm.LAST_MARK + 0.1
	await physics_frame
	check(zm.marked().size() == 2 and lw1 in zm.marked(), "after %d s the HUD marks the last two" % int(zm.LAST_MARK))
	zm.state = zm.BREAK; zm.state_t = 99999.0
	check(zm.marked().is_empty(), "no marks between rounds")
	await clear_all()
	# a headshot kill pops the head (green goo); a body shot or the boss keeps it; it is back on the next rise
	var hz = put("walker", 0.0, 2.0)
	var bz2 = put("walker", 3.0, 2.0)
	# the modifier's pose is only readable inside skeleton_updated (outside it the animated pose shows)
	var hidx: int = hz.rig.head_pop.head
	var seen := [1.0, -1.0]
	var on_h := func(): seen[0] = hz.rig.skeleton.get_bone_pose_scale(hidx).x
	var on_b := func(): seen[1] = bz2.rig.skeleton.get_bone_pose_scale(hidx).x
	hz.rig.skeleton.skeleton_updated.connect(on_h)
	bz2.rig.skeleton.skeleton_updated.connect(on_b)
	hz.take_damage(hz.hp + 1.0, p, true, "weapon_002")
	bz2.take_damage(bz2.hp + 1.0, p, false, "weapon_002")
	for i in 20: await process_frame
	hz.rig.skeleton.skeleton_updated.disconnect(on_h)
	bz2.rig.skeleton.skeleton_updated.disconnect(on_b)
	check(hidx >= 0 and hz.rig.head_popped() and seen[0] < 0.05, "a headshot kill: the head pops (scale %.2f)" % seen[0])
	check(not bz2.rig.head_popped() and seen[1] > 0.9, "a body shot kill keeps the head (%.2f)" % seen[1])
	await wait(0.2)
	zm.recycle(hz)
	var again = put("walker", 0.0, 2.0)
	var seen2 := [0.0]
	var on_a := func(): seen2[0] = again.rig.skeleton.get_bone_pose_scale(hidx).x
	again.rig.skeleton.skeleton_updated.connect(on_a)
	for i in 5: await process_frame
	again.rig.skeleton.skeleton_updated.disconnect(on_a)
	var hs2: float = seen2[0]
	check(not again.rig.head_popped() and hs2 > 0.95, "the next zombie from the pool has its head again (%.2f)" % hs2)
	await clear_all()
	var cam_c = p.get_node("Controller")
	cam_c._cur_len = 0.4
	cam_c._fade_self()
	var meshes: Array = p.rig.find_children("*", "GeometryInstance3D", true, false)
	check(meshes.size() > 0 and meshes.all(func(g): return g.transparency > 0.5), "camera pressed against the fighter: the fighter fades (Extended)")
	cam_c._cur_len = 3.0
	cam_c._fade_self()
	check(meshes.all(func(g): return is_equal_approx(g.transparency, 0.0)), "camera back: the fighter is solid again")
	# ---------------- Z3d: where they rise (the player's zone and the open ones next to it, by the walk)
	p.global_position = floor_at(0.0, 12.0) + Vector3.UP * 0.1
	await wait(0.2)
	zm.open_door(zm.doors()[0])   # west wing
	zm.open_door(zm.doors()[4])   # northwest: the north deck opens from the west wing, the pool's north door stays shut
	var nz: Array = zm._near_zones("pool")
	nz.sort()
	check(nz == ["pool", "west"], "rise zones from the pool hall: the pool and the west wing, not the north deck behind it (%s)" % [nz])
	var north_spot := floor_at(-0.3, -44.0)
	var wl: float = zm.walk_len(north_spot, "north", p.global_position, "pool")
	check(wl == INF and north_spot.distance_to(p.global_position) < 60.0,
		"a north deck spot behind the shut north door is no walk at all from the pool (%.0f m in a line)" % north_spot.distance_to(p.global_position))
	var west_spot := floor_at(-40.0, 0.0)
	var ww: float = zm.walk_len(west_spot, "west", p.global_position, "pool")
	check(ww > west_spot.distance_to(p.global_position) and ww < 70.0, "a west wing spot: the walk through its door (%.0f m, %.0f m in a line)" % [ww, west_spot.distance_to(p.global_position)])
	var picks := 0
	var near_ok := 0
	var walk_ok := 0
	for i in 60:
		var c = zm._pick_spawn()
		if c == null: continue
		picks += 1
		var cz: String = zm.zone_at(c)
		if cz in nz: near_ok += 1
		if zm.walk_len(c, cz, p.global_position, "pool") <= zm.SPAWN_MAX * 1.6: walk_ok += 1
	check(picks >= 55 and near_ok == picks and walk_ok == picks, "60 picks: %d spots, %d in the near zones, %d a short walk away" % [picks, near_ok, walk_ok])
	# risen onto the floor (the navmesh floats above it), the blob shadow there at once, not pushed out
	# of its hole by the zombie next to it
	await clear_all()
	zm.to_spawn = 5
	var r0 := {}
	for z in zm.zombies: r0[z] = z.alive
	check(zm._spawn_one(), "a zombie rises")
	var nzb = null
	for z in zm.zombies:
		if z.alive and not r0[z]: nzb = z
	var fl := floor_at(nzb.global_position.x, nzb.global_position.z)
	check(absf(nzb.global_position.y - fl.y) < 0.1, "it rises from the floor, not from the navmesh above it (%.2f m up)" % (nzb.global_position.y - fl.y))
	check(Vector2(nzb._shadow.global_position.x - fl.x, nzb._shadow.global_position.z - fl.z).length() < 0.05 and absf(nzb._shadow.global_position.y - fl.y) < 0.1,
		"its blob shadow is under it from the first frame")
	var twin = zm._pool.pop_back()
	twin.apply_kind("walker", 8, zm.round_hp(8), zm.round_damage(8), 0.0)
	twin.spawn_at(Transform3D(Basis.IDENTITY, nzb.global_position + Vector3(0.15, 0.0, 0.0)))
	var na0: Vector3 = nzb.global_position
	var nb0: Vector3 = twin.global_position
	for i in 30: await physics_frame
	var moved := maxf(Vector2(nzb.global_position.x - na0.x, nzb.global_position.z - na0.z).length(), Vector2(twin.global_position.x - nb0.x, twin.global_position.z - nb0.z).length())
	check(nzb.rising > 0.0 and moved < 0.03, "two climbing out side by side stay in their holes (%.2f m)" % moved)
	for i in 120: await physics_frame
	moved = maxf(Vector2(nzb.global_position.x - na0.x, nzb.global_position.z - na0.z).length(), Vector2(twin.global_position.x - nb0.x, twin.global_position.z - nb0.z).length())
	check(moved > 0.1, "out of their holes, they move on (%.2f m)" % moved)
	await clear_all()
	zm.to_spawn = 0
	# ---------------- a boss round: one boss rises after the first share of the round
	p.invuln = 9999.0
	zm.round_no = 4
	zm._next_round()
	var n: int = zm.to_spawn
	var bosses := 0
	var boss_index := -1
	var spawned := 0
	t = 0.0
	while zm.to_spawn > 0 and t < 30.0:
		if zm._spawn_one():
			spawned += 1
			for z in zm.zombies:
				if z.alive and z.kind == "boss" and boss_index < 0: boss_index = spawned; bosses += 1
			# keep the pool free: the risen ones die at once (no points needed)
			for z in zm.zombies:
				if z.alive and z.kind != "boss":
					z.blown = true
					z.take_damage(z.hp + 1.0, null, false, "test")
		await physics_frame
		for z in zm.zombies:
			if not z.alive and not z in zm._pool: zm.recycle(z)
		t += 1.0 / 60.0
	check(bosses == 1 and boss_index > int(n * 0.25) and boss_index < n, "round 5: one boss, rising as zombie %d of %d" % [boss_index, n])
	_finish(user_state)

func _finish(user_state) -> void:
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("ZOMBIES Z3 TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
