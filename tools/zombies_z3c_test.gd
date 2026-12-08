extends SceneTree
## Z3c Zombies balance + perf (Extended edition, Map011 Spaceport, the player and two bots): the
## boss's health follows the squad (alone it was a wall: 0.6 of it solo, +0.25 a teammate); every
## weapon the run can give is loaded before round 1 (taking one mid-fight hitched up to 274 ms);
## a bot never fires a launcher at a zombie inside its own blast (in the 4-player playtest a bot went
## down 15 times to its own rockets) and takes the other gun instead. No static class types (handoff
## lesson 9).
##   godot --headless --path . --script tools/zombies_z3c_test.gd
var failures := 0
var m
var zm
var p

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()

func put(kind: String, pos: Vector3, face: Vector3, hp := -1.0):
	var zo = zm._pool.pop_back()
	zo.apply_kind(kind, zm.round_no, zm.crew_hp(zm.round_no), zm.round_damage(zm.round_no), 0.0)
	var to: Vector3 = face - pos
	zo.spawn_at(Transform3D(Basis(Vector3.UP, atan2(-to.x, -to.z)), pos))
	zo.rising = 0.0
	if hp >= 0.0: zo.max_hp = hp; zo.hp = hp
	return zo

func clear_all() -> void:
	for z in zm.zombies:
		if z.alive:
			z.blown = true
			z.take_damage(z.hp + 1.0, null, false, "test")
	for i in 12: await physics_frame
	for z in zm.zombies:
		if not z.alive: zm.recycle(z)

## A floor spot `d` m from `b` that it can see.
func seen_spot(b, d: float) -> Vector3:
	var space = b.get_world_3d().direct_space_state
	var eye: Vector3 = b.global_position + Vector3.UP * 1.4
	for i in 24:
		var cand: Vector3 = b.global_position + Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 24.0) * d
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, cand + Vector3.UP * 1.4, 1 | 4 | 8)).is_empty(): continue
		var fl: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(cand + Vector3.UP * 1.0, cand + Vector3.DOWN * 2.0, 1 | 4))
		if not fl.is_empty(): return fl.position
	return Vector3.INF

func _init() -> void:
	await process_frame
	seed(3303)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	var game = root.get_node("Game")
	var prof = root.get_node("Profile")
	load("res://game/core/edition.gd").force(1)
	game.settings.zombie_squad = 3
	game.settings.map = "Map011_Net"; game.settings.mode = "Zombies"
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	m = current_scene
	zm = m.zombies
	if zm == null:
		check(false, "Zombies did not start"); _finish(user_state); return
	var ARS = zm.ARS
	var KINDS = load("res://mods/comi_zombies/zombie_kinds.gd")
	p = m.player
	p.invuln = 1e9
	p.get_node("Controller").process_mode = Node.PROCESS_MODE_DISABLED
	var bots: Array = zm.squad.bots()
	for b in bots:
		b.invuln = 1e9
		b.get_node("Controller")._shop_cool = 1e9
	zm.state = zm.BREAK; zm.state_t = 1e9
	# ---------------- the boss follows the squad
	var sc := []
	for k in 4: sc.append(zm.BOSS_SOLO + zm.BOSS_PER_MATE * k)
	check(is_equal_approx(sc[0], 0.6) and is_equal_approx(sc[1], 0.85) and is_equal_approx(sc[2], 1.1) and is_equal_approx(sc[3], 1.35),
		"the boss's health: x%.2f alone, x%.2f / x%.2f / x%.2f with 1 / 2 / 3 teammates" % sc)
	check(zm.mates() == 2 and is_equal_approx(zm.boss_scale(), 1.1), "with two bots: x%.2f" % zm.boss_scale())
	zm.round_no = 10
	var bz = put("boss", p.global_position + Vector3(40, 0, 0), p.global_position)
	bz.trigger = false
	check(is_equal_approx(bz.max_hp, KINDS.boss_hp(10) * 1.1),
		"a round 10 boss has %.0f (%.0f x1.1)" % [bz.max_hp, KINDS.boss_hp(10)])
	var wz = put("walker", p.global_position + Vector3(44, 0, 0), p.global_position)
	wz.trigger = false
	check(is_equal_approx(wz.max_hp, zm.crew_hp(10)), "the other kinds are as they were (a walker %.0f)" % wz.max_hp)
	await clear_all()
	# ---------------- every weapon of the run loaded up front
	var walls := []
	for st in zm.stations.stations:
		if st.kind == "wall" and not walls.has(st.id): walls.append(st.id)
	var ids: Array = ARS.run_ids(walls)
	var with_model := ids.filter(func(id): return game.prefab_path("weapons", DB.WEAPONS[id].Model) != "")
	check(zm.warm_ms > 0.0 and zm._warm_held.size() == with_model.size() and with_model.size() >= 15,
		"%d weapons (walls, Mystery Box, start) loaded before round 1 in %.0f ms" % [zm._warm_held.size(), zm.warm_ms])
	check(walls.all(func(id): return ids.has(id)) and ARS.BOX_POOL.keys().all(func(id): return ids.has(id)) and ARS.START.all(func(id): return ids.has(id)),
		"the list covers the walls, the box and the start guns")
	var worst := 0.0
	var worst_id := ""
	for id in ARS.BOX_POOL:
		var t0 := Time.get_ticks_usec()
		ARS.give(p, id)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		if ms > worst: worst = ms; worst_id = id
		await process_frame
	check(worst < 60.0, "taking any box weapon the first time costs at most %.0f ms (%s)" % [worst, worst_id])
	# ---------------- a bot and its launcher
	var b0 = bots[0]
	var c0 = b0.get_node("Controller")
	var la = ARS.give(b0, "weapon_011")
	b0._select(b0.weapons.find(la)); b0._switch_t = 0.0
	check(b0.weapon == la and la.type == la.ROCKET and is_equal_approx(c0.fight_range(la), 10.0),
		"a bot with the launcher likes %.0f m (its blast is 4 m)" % c0.fight_range(la))
	for i in 3: await physics_frame
	var near_at: Vector3 = seen_spot(b0, 3.0)
	check(near_at != Vector3.INF, "a spot 3 m off the bot in sight")
	zm.state = zm.ACTIVE; zm.to_spawn = 0
	var ammo0: int = la.ammo + la.reserve
	var fz = put("walker", near_at, b0.global_position, 1e6)
	fz.trigger = false
	var fired_close := false
	var t := 0.0
	while t < 2.5:
		await physics_frame
		t += 1.0 / 60.0
		fz.global_position = b0.global_position + (near_at - b0.global_position).normalized() * 3.0
		fz.velocity = Vector3.ZERO
		if is_instance_valid(la) and la.ammo + la.reserve < ammo0: fired_close = true
	check(not fired_close, "a zombie 3 m off: the bot holds its rocket")
	check(b0.weapon != la and b0.weapon.type != la.KNIFE and b0.weapon.type != la.ROCKET,
		"and shoots it with its other gun (%s)" % b0.weapon.id)
	check(fz.hp < 1e6, "which hits (%.0f damage)" % (1e6 - fz.hp))
	await clear_all()
	_finish(user_state)

func _finish(user_state) -> void:
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("ZOMBIES Z3C TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
