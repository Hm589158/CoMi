extends SceneTree
## G25 Zombies Z7 (Extended edition, Map011 Spaceport, the player and two bots): what the owner
## reported. The Mystery Box moves only to a spot in an open zone (it vanished into a shut wing on
## the third move) and says where it went; the Zombies damage table (ZombieArsenal.ZDPS: an upgraded
## gun kills past round 10, the bazooka's rocket hits hard); Second Wind revives a teammate twice as
## fast (Quick Revive); the bots play on their own (a post of their own, not the player's side), with
## a stick that eases and a strafe in a fight. No static class types (handoff lesson 9).
##   godot --headless --path . --script tools/zombies_z7_test.gd
var failures := 0
var game
var prof
var m
var zm
var p
var ARS

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func wait(t: float) -> void:
	await create_timer(t).timeout

func flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()

## A pooled zombie of `kind` standing (already risen) at `pos`, facing `face`.
func put(kind: String, pos: Vector3, face: Vector3, hp := -1.0):
	var zo = zm._pool.pop_back()
	zo.apply_kind(kind, zm.round_no, zm.crew_hp(zm.round_no) if hp < 0.0 else hp, zm.round_damage(zm.round_no), 0.0)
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
	await wait(0.2)
	for z in zm.zombies:
		if not z.alive: zm.recycle(z)

## One move of the box, start to finish (sped up): the zone it lands in.
func move_box(bx) -> String:
	bx.uses = 9
	bx._force_skull = true
	bx.state = bx.ROLLING; bx.t = 0.0
	bx._land()
	if bx.state != bx.MOVING: return "(stayed)"
	bx.t = 0.01
	while bx.state == bx.MOVING: await process_frame
	bx.t = 0.01
	while bx.state == bx.HIDDEN: await process_frame
	return bx._spot_zone(bx.spot_i)

func _init() -> void:
	await process_frame
	seed(2507)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	game = root.get_node("Game")
	prof = root.get_node("Profile")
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
	ARS = zm.ARS
	p = m.player
	p.invuln = 1e9
	p.get_node("Controller").process_mode = Node.PROCESS_MODE_DISABLED
	var bots: Array = zm.squad.bots()
	var b0 = bots[0]
	var b1 = bots[1]
	for b in bots:
		b.invuln = 1e9
		b.get_node("Controller")._shop_cool = 1e9   # no errands mid-test
	zm.state = zm.BREAK; zm.state_t = 1e9
	# ---------------- the Mystery Box
	var bx = zm.box
	var said: Array = []
	zm.announce.connect(func(title, sub): said.append(title + " " + sub))
	# Z8: fixed spots in the start zone, doors or no doors (Z7 moved it only into opened zones: shut,
	# it never moved; opened by a bot, it went off to a far wing and was "gone")
	var start: String = zm.layout.start
	check(bx.spots.size() >= 4 and range(bx.spots.size()).all(func(i): return bx._spot_zone(i) == start),
		"the box has %d spots, all in the start zone (%s)" % [bx.spots.size(), start])
	check(zm.doors().all(func(d): return not d.open) and bx.can_move(), "with every door shut it can still move")
	var landed: Array = []
	var bad: Array = []
	var prev: int = bx.spot_i
	var seen := {}
	for i in 8:
		said.clear()
		var zone: String = await move_box(bx)
		landed.append("%d:%s" % [bx.spot_i, zone])
		seen[bx.spot_i] = true
		var far: float = flat(bx.pos() - p.global_position)
		if zone != start or not bx._box.visible or bx.spot_i == prev or far > 60.0: bad.append(zone)
		prev = bx.spot_i
	check(bad.is_empty(), "doors shut: eight moves in a row, each to another spot of the start zone, the box in sight %s" % [landed])
	check(seen.size() >= 3, "picked at random (%d different spots)" % seen.size())
	check(bx.mark_t > bx.MARK_TIME - 1.0, "after a move the HUD marks the box (%.1f s)" % bx.mark_t)
	check(said.any(func(s): return s.begins_with("THE BOX HAS MOVED TO THE ")), "and the squad hears where it went %s" % [said])
	for d in zm.doors(): zm.open_door(d)
	landed.clear(); bad.clear()
	for i in 6:
		var zone: String = await move_box(bx)
		landed.append("%d:%s" % [bx.spot_i, zone])
		if zone != start or not bx._box.visible: bad.append(zone)
	check(bad.is_empty(), "with the map open: six more moves, still only to its spots %s" % [landed])
	bx._force_skull = false
	# ---------------- the Zombies damage table
	var missing: Array = ARS.ZDPS.keys().filter(func(id): return not DB.WEAPONS.has(id) or not ARS.RAW_DPS.has(id))
	check(missing.is_empty() and ARS.ZDPS.size() >= 20, "the table covers %d weapons, each with its measured rate %s" % [ARS.ZDPS.size(), missing])
	var dummy = put("walker", p.global_position + Vector3(30, 0, 0), p.global_position, 1e9)
	dummy.trigger = false
	var mul5: float = float(ARS.ZDPS["weapon_005"]) / float(ARS.RAW_DPS["weapon_005"])
	check(is_equal_approx(zm.damage_to_zombie(dummy, 100.0, "weapon_005"), 100.0 * mul5) and mul5 > 4.0,
		"the bazooka's rocket hits x%.1f in Zombies" % mul5)
	check(is_equal_approx(zm.damage_to_zombie(dummy, 100.0, "weapon_xyz"), 100.0), "a weapon not in the table is unchanged")
	# every wall / box gun twice upgraded kills a round-15 walker of a squad of 4 quickly
	var hp15: float = zm.round_hp(15) * (1.0 + 3.0 * zm.HP_PER_MATE)
	var hp10: float = zm.round_hp(10) * (1.0 + 3.0 * zm.HP_PER_MATE)
	var slow15: Array = []
	var slow10: Array = []
	for id in ARS.ZDPS:
		if ARS.is_knife_id(id) or id in ["weapon_002", "weapon_007"]: continue   # the start pistols
		var z: float = ARS.zdps(id)
		if hp15 / (z * 3.2) > 1.7: slow15.append("%s %.1fs" % [id, hp15 / (z * 3.2)])
		if hp10 / (z * 2.0) > 1.7: slow10.append("%s %.1fs" % [id, hp10 / (z * 2.0)])
	check(slow15.is_empty(), "twice upgraded, every wall / box gun kills a round-15 walker (%.0f health, 4 players) in 1.7 s or less %s" % [hp15, slow15])
	check(slow10.is_empty(), "once upgraded, a round-10 walker (%.0f) in 1.7 s or less %s" % [hp10, slow10])
	check(is_equal_approx(load("res://mods/comi_zombies/zombie_bot.gd").value("weapon_005"), ARS.zdps("weapon_005")),
		"a bot rates a gun by its Zombies damage (the bazooka: %.0f)" % ARS.zdps("weapon_005"))
	# a real rocket: the player fires the bazooka at a zombie 7 m off
	zm.recycle(dummy)
	var bz = ARS.give(p, "weapon_005")
	p._select(p.weapons.find(bz)); p._switch_t = 0.0
	bz.visible = true
	ARS.refill(bz)
	var fwd := Vector3(-sin(p.aim_yaw), 0.0, -cos(p.aim_yaw))
	var at: Vector3 = p.global_position + fwd * 7.0
	var tgt = put("walker", at, p.global_position, 1e6)
	tgt.trigger = false
	for i in 10: await physics_frame
	var hp0: float = tgt.hp
	var fired := false
	var t := 0.0
	while t < 2.5:
		await physics_frame
		t += 1.0 / 60.0
		tgt.global_position = at; tgt.velocity = Vector3.ZERO
		p.aim_from = p.eye()
		p.aim_to = tgt.global_position + Vector3.UP * 1.0
		p.trigger = not fired and t > 0.3
		if p.trigger: fired = true
	p.trigger = false
	var dealt: float = hp0 - tgt.hp
	var one: float = float(bz.data.AttrDMG) * mul5
	check(dealt >= one * 0.8, "one rocket takes %.0f off a zombie (its own %.0f x%.1f)" % [dealt, float(bz.data.AttrDMG), mul5])
	await clear_all()
	# ---------------- Second Wind: revives twice as fast
	var sq = zm.squad
	var st = zm.stations
	for b in bots:   # (their last stick would walk the one who is down away from the reviver)
		b.get_node("Controller").process_mode = Node.PROCESS_MODE_DISABLED
		b.move_input = Vector3.ZERO; b.velocity = Vector3.ZERO
	check(is_equal_approx(sq.revive_rate(p), 1.0), "a revive takes %.0f s without Second Wind" % sq.REVIVE_TIME)
	var times: Array = []
	for with_sw in [false, true]:
		if with_sw and not st.has_perk("second_wind", p): st.perks_of(p).append("second_wind")
		sq.go_down(b1)
		p.global_position = b1.global_position + Vector3(1.0, 0.0, 0.0)
		t = 0.0
		var kneel: Vector3 = b1.global_position + Vector3(1.0, 0.0, 0.0)
		while sq.is_down(b1) and t < 6.0:
			await physics_frame
			p.global_position = kneel; p.velocity = Vector3.ZERO
			t += 1.0 / 60.0
		times.append(t)
	check(times[1] < times[0] * 0.6 and absf(times[1] - sq.REVIVE_TIME / sq.QUICK_REVIVE) < 0.3,
		"with Second Wind it takes %.1f s (without: %.1f s)" % [times[1], times[0]])
	if not st.has_perk("second_wind", b0): st.perks_of(b0).append("second_wind")
	check(is_equal_approx(sq.revive_rate(b0), sq.QUICK_REVIVE), "a bot with Second Wind revives faster too")
	st.perks_of(b0).erase("second_wind")
	st.perks_of(p).erase("second_wind")
	# ---------------- the bots play on their own
	for d in zm.doors(): zm.open_door(d)
	for b in bots:
		b.get_node("Controller").process_mode = Node.PROCESS_MODE_INHERIT
		b.get_node("Controller").choose_post()
	# the player far off, in another part of the map
	var far = null
	for zid in zm._cands:
		for c in zm._cands[zid]:
			if flat(c - b0.global_position) > 40.0 and flat(c - b1.global_position) > 40.0: far = c; break
		if far != null: break
	if far != null: p.global_position = far + Vector3.UP * 0.1
	var start_p: float = minf(flat(b0.global_position - p.global_position), flat(b1.global_position - p.global_position))
	var max_step := 0.0
	var reached := [false, false]
	var yaws := [[], []]
	var last := [b0.move_input, b1.move_input]
	var near_p := INF
	t = 0.0
	while t < 14.0:
		await physics_frame
		t += 1.0 / 60.0
		for i in 2:
			var b = bots[i]
			max_step = maxf(max_step, (b.move_input - last[i]).length())
			last[i] = b.move_input
			var c = b.get_node("Controller")
			if flat(c.post - b.global_position) < 1.5:
				reached[i] = true
				yaws[i].append(b.aim_yaw)
			near_p = minf(near_p, flat(b.global_position - p.global_position))
	var c0 = b0.get_node("Controller")
	var c1 = b1.get_node("Controller")
	check(c0.post != Vector3.INF and c1.post != Vector3.INF and zm.zone_open(zm.zone_at(c0.post + Vector3.UP * 0.5)) and zm.zone_open(zm.zone_at(c1.post + Vector3.UP * 0.5)),
		"each bot holds a post of its own in an open zone")
	check(flat(c0.post - c1.post) > 5.0, "apart from each other (%.1f m)" % flat(c0.post - c1.post))
	check(c0.openness(c0.post) >= 5 and c1.openness(c1.post) >= 5, "open spots, no dead ends (%d / %d of 8 ways out)" % [c0.openness(c0.post), c1.openness(c1.post)])
	check(far == null or near_p > 12.0, "they do not walk over to the player %.0f m off (nearest %.0f m)" % [start_p, near_p])
	check(reached[0] and reached[1], "they walk to their posts")
	var looked := 0
	for i in 2:
		if yaws[i].size() > 60:
			var lo := INF
			var hi := -INF
			for y in yaws[i]:
				var dy: float = angle_difference(yaws[i][0], y)
				lo = minf(lo, dy); hi = maxf(hi, dy)
			if hi - lo > 0.3: looked += 1
	check(looked >= 1, "standing there they look round (%d of 2)" % looked)
	check(max_step <= c0.ACCEL_DANGER / 60.0 + 0.01, "their stick eases (at most %.2f a frame)" % max_step)
	# ---------------- a fight: it keeps its range and strafes
	b0.global_position = c0.post
	for i in 3: await physics_frame
	# a spot 7 m off it can see, on the floor
	var foe_at: Vector3 = b0.global_position + Vector3(-sin(b0.aim_yaw), 0.0, -cos(b0.aim_yaw)) * 7.0
	var space = b0.get_world_3d().direct_space_state
	for i in 16:
		var dir := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 16.0)
		var cand: Vector3 = b0.global_position + dir * 7.0
		var eye: Vector3 = b0.global_position + Vector3.UP * 1.4
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, cand + Vector3.UP * 1.4, 1 | 4 | 8)).is_empty(): continue
		var fl: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(cand + Vector3.UP * 1.0, cand + Vector3.DOWN * 2.0, 1 | 4))
		if fl.is_empty(): continue
		foe_at = fl.position
		break
	zm.state = zm.ACTIVE; zm.to_spawn = 0
	var fz = put("walker", foe_at, b0.global_position, 1e6)
	fz.trigger = false
	var b_from: Vector3 = b0.global_position
	var lat := 0.0
	var dmin := INF
	var hp_f: float = fz.hp
	t = 0.0
	while t < 5.0:
		await physics_frame
		t += 1.0 / 60.0
		fz.global_position = foe_at; fz.velocity = Vector3.ZERO
		var line: Vector3 = (foe_at - b_from); line.y = 0.0
		var off: Vector3 = b0.global_position - b_from; off.y = 0.0
		lat = maxf(lat, absf(off.dot(line.normalized().cross(Vector3.UP))))
		dmin = minf(dmin, flat(b0.global_position - foe_at))
	check(fz.hp < hp_f, "a bot shoots the zombie in front of it (%.0f damage)" % (hp_f - fz.hp))
	check(lat > 0.8, "and strafes across its line while it does (%.1f m)" % lat)
	check(dmin > 3.0, "keeping its distance (never closer than %.1f m)" % dmin)
	var kn = null
	for w in b0.weapons:
		if w.type == w.KNIFE: kn = w
	check(is_equal_approx(c0.fight_range(null), 8.5) and kn != null and c0.fight_range(kn) < 2.0,
		"it likes %.1f m with a gun, %.1f m with the knife" % [c0.fight_range(null), c0.fight_range(kn) if kn != null else -1.0])
	await clear_all()
	_finish(user_state)

func _finish(user_state) -> void:
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("ZOMBIES Z7 TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
