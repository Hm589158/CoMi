extends SceneTree
## G25 Zombies Z4 (Extended edition, Map011 Spaceport): the squad. The lobby's squad size, the
## bots next to the player at the start with the start kit, the zombies scaled to the squad (more,
## tougher, faster, more up at once), the zombies going for the nearest member, the bots fighting
## (their own points), going down instead of dying (a teammate revives: half health, no perks), the
## player down and revived by a bot (no respawn screen, the HUD's down screen), bleeding out and
## coming back next round, the bots shopping with their own points (perks, ammo, wall guns, the
## box only for its buyer), power-ups for anyone, and the end when nobody is standing. No static
## class types (handoff lesson 9).
##   godot --headless --path . --script tools/zombies_z4_test.gd
var failures := 0
var game
var prof
var m
var zm
var p
var sq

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

## A pooled zombie of `kind` standing (already risen) at `pos`, facing `face`.
func put(kind: String, pos: Vector3, face: Vector3):
	var zo = zm._pool.pop_back()
	zo.apply_kind(kind, zm.round_no, zm.crew_hp(zm.round_no), zm.round_damage(zm.round_no), 0.0)
	var to: Vector3 = face - pos
	zo.spawn_at(Transform3D(Basis(Vector3.UP, atan2(-to.x, -to.z)), pos))
	zo.rising = 0.0
	return zo

func clear_all() -> void:
	for z in zm.zombies:
		if z.alive:
			z.blown = true
			z.take_damage(z.hp + 1.0, null, false, "test")
	await wait(0.2)
	for z in zm.zombies:
		if not z.alive: zm.recycle(z)

func knock_down(a) -> void:
	a.invuln = 0.0
	a.shield = 0.0
	a.take_damage(a.hp + 99999.0, null, false, "test")

func flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()

func _init() -> void:
	await process_frame
	seed(2504)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	# ---------------- the lobby's squad picker
	var lobby = load("res://game/ui/screens/lobby.gd")
	game.settings.zombie_squad = 1
	check(lobby.squad_line() == "Squad: SOLO", "lobby: solo by default (%s)" % lobby.squad_line())
	game.settings.zombie_squad = 3
	check(lobby.squad_line().begins_with("Squad: YOU + 2 BOTS"), "lobby: you + 2 bots (%s)" % lobby.squad_line())
	game.settings.zombie_squad = 9
	check(lobby.squad_line().begins_with("Squad: YOU + 3 BOTS"), "lobby: at most 4 with the player")
	# ---------------- the match, with the full squad, started the way the loading screen does
	game.settings.zombie_squad = 4
	load("res://game/core/edition.gd").force(1)
	game.settings.map = "Map011_Net"; game.settings.mode = "Zombies"
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	m = load("res://game/match.tscn").instantiate()
	m.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(m)
	await m.warm_up()
	current_scene = m
	m.process_mode = Node.PROCESS_MODE_INHERIT
	for i in 20: await physics_frame
	zm = m.zombies
	if zm == null:
		check(false, "Zombies did not start"); _finish(user_state); return
	p = m.player
	sq = zm.squad
	var bots: Array = sq.bots()
	check(sq.size() == 4 and bots.size() == 3 and sq.members[0] == p, "a squad of 4: the player and 3 bots")
	var names := bots.map(func(b): return b.display_name)
	check(names.size() == 3 and names[0] != names[1] and names[1] != names[2], "the bots have names %s" % [names])
	var brain_s = load("res://mods/comi_zombies/zombie_bot.gd")
	var ok_team := bots.all(func(b): return b.team == p.team and not b.is_player and b.get_node("Controller").get_script() == brain_s)
	check(ok_team, "the bots are on the player's side, each with a squad brain")
	var near_ok := 0
	for b in bots:
		var hit: Dictionary = zm._floor_hit(b.global_position + Vector3.UP * 0.5)
		if b.alive and flat(b.global_position - p.global_position) < 4.0 and not hit.is_empty() and absf(hit.position.y - b.global_position.y) < 0.3:
			near_ok += 1
	check(near_ok == 3, "they start next to the player, on the floor (%d/3)" % near_ok)
	check(bots.all(func(b): return b.weapons.size() >= 2 and zm.ARS.guns(b).size() >= 1), "each has the start kit (knife and pistol)")
	check(bots.all(func(b): return zm.purse(b) == zm.START_POINTS), "each has his own %d points" % zm.START_POINTS)
	# ---------------- scaling
	check(zm.crew_count(5) > zm.round_count(5) and zm.crew_count(5) == int(round(zm.round_count(5) * (1.0 + 3 * zm.COUNT_PER_MATE))),
		"round 5: %d zombies for 4 (solo %d)" % [zm.crew_count(5), zm.round_count(5)])
	check(zm.crew_hp(5) > zm.round_hp(5) * 1.3, "round 5: %d health for 4 (solo %d)" % [zm.crew_hp(5), zm.round_hp(5)])
	var solo_alive: int = zm.MAX_ALIVE_LOW if root.get_node("Perf").mode == "low" else zm.MAX_ALIVE
	check(zm.max_alive > solo_alive and zm._pool.size() + zm.zombies.filter(func(z): return z.alive).size() >= zm.max_alive,
		"more up at once: %d (solo %d), the pool holds them" % [zm.max_alive, solo_alive])
	# ---------------- targeting: the nearest standing member
	zm.state = zm.BREAK; zm.state_t = 99999.0   # the test places the zombies
	zm.round_no = 3
	while zm._cands.is_empty(): await process_frame
	await clear_all()
	var b0 = bots[0]
	for b in bots: b.process_mode = Node.PROCESS_MODE_DISABLED   # still, while placed
	var spot0: Vector3 = p.global_position
	var away := floor_at(spot0.x + 6.0, spot0.z)
	if not m.spawn_ok(away): away = floor_at(spot0.x - 6.0, spot0.z)
	b0.global_position = away
	var z1 = put("walker", b0.global_position + (b0.global_position - p.global_position).normalized() * 3.0, b0.global_position)
	z1.global_position = floor_at(z1.global_position.x, z1.global_position.z)
	await wait(1.0)
	check(z1.target == b0, "a zombie goes for the bot next to it, not the player further off")
	await clear_all()
	for b in bots:
		b.process_mode = Node.PROCESS_MODE_INHERIT
		zm.place_near(b, p.global_position)
	await wait(0.5)
	# ---------------- the bots fight, for their own points
	for b in bots: b.get_node("Controller")._shop_cool = 1e9   # no errands mid-test
	var pts0 := {}
	for b in bots: pts0[b] = zm.purse(b)
	var ppts: int = zm.points
	p.invuln = 9999.0   # the player only watches
	var drops0: int = zm.powerups.dropped_this_round
	zm.powerups.dropped_this_round = zm.powerups.MAX_PER_ROUND   # no Nuke paying everyone
	var base_kills := 0
	for b in bots: base_kills += int(sq.info[b].kills)
	var placed := 0
	for i in 6:
		var ang := TAU * i / 6.0
		var c := floor_at(p.global_position.x + sin(ang) * 9.0, p.global_position.z + cos(ang) * 9.0)
		if not m.spawn_ok(c): continue
		put("walker", c, p.global_position)
		placed += 1
	var t := 0.0
	while t < 40.0 and zm.zombies.any(func(z): return z.alive):
		await wait(0.5); t += 0.5
	var bk := 0
	for b in bots: bk += int(sq.info[b].kills)
	bk -= base_kills
	var gained := 0
	for b in bots: gained += zm.purse(b) - int(pts0[b])
	check(placed >= 4 and not zm.zombies.any(func(z): return z.alive), "the squad clears %d zombies in %.0f s" % [placed, t])
	check(bk >= 2 and gained > 0, "the bots kill them (%d kills) for their own points (+%d)" % [bk, gained])
	check(zm.points == ppts, "a bot's kill does not pay the player")
	check(bots.all(func(b): return b.alive), "no bot went down to walkers with the squad")
	zm.powerups.dropped_this_round = drops0
	# (no errands until the shopping part: a Second Wind bought now would get him back up)
	p.invuln = 0.0
	# ---------------- a bot goes down; another revives him
	var down_b = bots[1]
	zm.stations._buy_perk("fleet", down_b)
	check(zm.stations.has_perk("fleet", down_b) and not zm.stations.has_perk("fleet"), "a bot's perk is his own")
	knock_down(down_b)
	check(not down_b.alive and sq.is_down(down_b) and zm.state != zm.OVER and not m.over, "a bot whose health runs out goes down, the run goes on")
	check(not zm.stations.has_perk("fleet", down_b), "going down costs his perks")
	check(not zm.targets().has(down_b), "the zombies leave him alone while down")
	t = 0.0
	while t < 15.0 and sq.is_down(down_b):
		await wait(0.25); t += 0.25
	check(down_b.alive and not sq.is_down(down_b), "a teammate comes and revives him (%.1f s)" % t)
	check(down_b.alive and absf(down_b.hp - down_b.max_hp * sq.REVIVE_HP) < down_b.max_hp * 0.1, "back up with half his health (%d/%d)" % [down_b.hp, down_b.max_hp])
	var reviver_n := 0
	for b in bots: reviver_n += int(sq.info[b].revives)
	check(reviver_n >= 1, "the revive is counted for the bot who did it")
	# ---------------- the player goes down; a bot revives him
	await wait(2.0)
	var hud = zm.hud_node
	knock_down(p)
	await wait(0.3)
	check(sq.is_down(p) and zm.state != zm.OVER and not m.over, "the player goes down: no game over while the squad stands")
	check(not m.hud.hero_view.visible, "no respawn / hero pick screen while down")
	check(hud._down_title.visible and hud._down_title.text == "YOU ARE DOWN", "the HUD: YOU ARE DOWN")
	t = 0.0
	var saw_bar := false
	while t < 15.0 and sq.is_down(p):
		await wait(0.25); t += 0.25
		if hud._rev_bg.visible: saw_bar = true
	check(p.alive and not sq.is_down(p), "a bot revives the player (%.1f s)" % t)
	check(saw_bar, "the HUD shows the revive bar while a bot revives him")
	await wait(0.6)
	check(not hud._down_title.visible, "the down screen goes when he is up")
	# ---------------- the player revives a bot by standing by him
	await wait(2.0)
	var b2 = bots[2]
	for b in bots:
		if b != b2: b.process_mode = Node.PROCESS_MODE_DISABLED   # the others stay out of it
	knock_down(b2)
	await wait(0.2)
	var pc = p.get_node("Controller")
	p.global_position = b2.global_position + Vector3(0.8, 0.05, 0.0)
	p.velocity = Vector3.ZERO
	await wait(0.6)
	check(sq.info[b2].by == p and hud._rev_bg.visible and hud._rev_cap.text.begins_with("REVIVING"), "the player next to him revives him (the HUD: %s)" % hud._rev_cap.text)
	await wait(sq.REVIVE_TIME)
	check(b2.alive and not sq.is_down(b2), "...and he is back up")
	# ---------------- bleeding out, back next round
	await wait(2.0)
	knock_down(b2)
	p.global_position += Vector3(6.0, 0, 0) if m.spawn_ok(p.global_position + Vector3(6.0, 0, 0)) else Vector3(-6.0, 0, 0)
	sq.info[b2].bleed = 0.5
	await wait(1.0)
	check(sq.is_out(b2) and not b2.alive and not sq.is_down(b2), "left alone he bleeds out")
	check(hud._team.any(func(r): return r.a == b2 and r.pts.text == "OUT"), "the HUD's team panel says OUT")
	for b in bots: b.process_mode = Node.PROCESS_MODE_INHERIT
	var r0: int = zm.round_no
	zm._next_round()
	await wait(0.4)
	var mate_d := INF   # Z7: the bots roam on their own, so the teammate may be a bot far from the player
	for o in sq.up():
		if o != b2: mate_d = minf(mate_d, flat(b2.global_position - o.global_position))
	check(b2.alive and not sq.is_out(b2) and mate_d < 30.0, "next round he is back next to a teammate (round %d, %.0f m)" % [zm.round_no, mate_d])
	check(zm.ARS.guns(b2).size() >= 1, "...with the start kit")
	check(zm.to_spawn == zm.crew_count(r0 + 1) or zm.to_spawn > zm.round_count(r0 + 1), "the round's count is the squad's (%d)" % zm.to_spawn)
	zm.state = zm.BREAK; zm.state_t = 99999.0
	await clear_all()
	# ---------------- the bots shop with their own points
	zm.round_no = 5
	for b in bots:
		sq.info[b].points = 30000
		b.get_node("Controller").bought.clear()   # (the bled-out one rebought his gun with the start kit)
	var spent0 := {}
	for b in bots: spent0[b] = zm.purse(b)
	for b in bots: b.get_node("Controller")._shop_cool = 0.0
	var doors_shut: int = zm.doors().filter(func(d): return not d.open).size()
	t = 0.0
	while t < 60.0:
		await wait(1.0); t += 1.0
		var perks_n := 0
		for b in bots: perks_n += zm.stations.perks_of(b).size()
		if perks_n >= 3: break
	var bought_all: Array = []
	var flat_bought: Array = []
	for b in bots: flat_bought.append_array(b.get_node("Controller").bought)
	var perks_total := 0
	for b in bots: perks_total += zm.stations.perks_of(b).size()
	check(perks_total >= 2, "between rounds the bots buy perks (%d in %.0f s: %s)" % [perks_total, t, flat_bought])
	var spent := 0
	for b in bots: spent += int(spent0[b]) - zm.purse(b)
	check(spent > 0 and zm.points >= 0, "they pay with their own points (%d spent)" % spent)
	var twice := []
	for b in bots:
		var walls: Array = b.get_node("Controller").bought.filter(func(k): return String(k).begins_with("wall:"))
		for k in walls:
			if walls.count(k) > 1 and not twice.has(k): twice.append(k)
	check(twice.is_empty(), "no bot buys the same wall gun twice (a new gun replaces the weakest) %s" % [twice])
	# (a bot may open a barrier meanwhile: the perks behind it are then within reach)
	var shut_perk := []
	for b in bots:
		for id in zm.stations.perks_of(b):
			for s in zm.stations.stations:
				if s.kind == "perk" and s.id == id and not zm.zone_open(zm.zone_at(s.pos + Vector3.UP * 0.5)): shut_perk.append(id)
	check(shut_perk.is_empty(), "only perks they can walk to (the pool hall's Second Wind), none behind a shut barrier %s" % [shut_perk])
	# a barrier: with points to spare a bot opens the way on
	t = 0.0
	var door_by := ""
	while t < 50.0 and door_by == "":
		await wait(1.0); t += 1.0
		for b in bots:
			for k in b.get_node("Controller").bought:
				if String(k).begins_with("door:"): door_by = b.display_name
	check(door_by != "" and zm.doors().filter(func(d): return not d.open).size() < doors_shut,
		"a bot with points to spare opens a barrier (%s, %.0f s)" % [door_by, t])
	# the whole map open: Titan Brew, the perk they want most
	for d in zm.doors(): zm.open_door(d)
	for b in bots: sq.info[b].points = 30000
	t = 0.0
	while t < 90.0 and not bots.any(func(b): return zm.stations.has_perk("titan", b)):
		await wait(1.0); t += 1.0
	check(bots.any(func(b): return zm.stations.has_perk("titan", b)), "with the map open they walk to Titan Brew (%.0f s)" % t)
	var lost := bots.filter(func(b): return not zm.zone_open(zm.zone_at(b.global_position + Vector3.UP * 0.5)))
	check(lost.is_empty(), "every bot is somewhere it can be (an open zone)")
	check(bots.all(func(b): return zm.stations.perks_of(b).all(func(id): return zm.stations.perks_of(b).count(id) == 1)), "never a perk twice (Z5: no cap)")
	# ---------------- Z5: a drained energy gun is dry to a bot; the second Forge tier
	var b5 = bots[1]
	var c5 = b5.get_node("Controller")
	c5._shop_cool = 1e9
	if not b5.alive or sq.is_down(b5): sq.revive(b5)
	var eg = zm.ARS.give(b5, "weapon_055")
	for w in zm.ARS.guns(b5):
		if w != eg: b5._select(b5.weapons.find(w))
	var bg = zm.ARS.give(b5, "weapon_060")   # replaces the other gun: two strong energy guns
	eg.ammo = 0; eg.reserve = 0
	check(c5._best_gun(true) != b5.weapons.find(eg), "Z5: a bot passes over a drained energy gun")
	b5._select(b5.weapons.find(eg))
	c5._pick_gun(10.0)
	check(b5.weapon != eg or b5._switch_t > 0.0, "Z5: ...and switches away from it in a fight")
	for w in zm.ARS.guns(b5):
		if not zm.ARS.is_pap(w): zm.ARS.pap(w)
		zm.ARS.refill(w)
	for id in zm.stations.PERKS:
		if not zm.stations.has_perk(id, b5): zm.stations.perks_of(b5).append(id)
	zm.round_no = maxi(zm.round_no, 8)
	sq.info[b5].points = 30000
	var plan: Dictionary = c5._plan_shop()
	check(bg != null and plan.get("key", "") == "forge" and int(plan.get("cost", 0)) == zm.stations.FORGE_COST * 2,
		"Z5: from round 8 a bot puts an upgraded gun through the Forge again (%s %s)" % [plan.get("key", "-"), plan.get("cost", "-")])
	c5._shop_cool = 0.0
	# ---------------- the box: only its buyer takes the weapon
	var bx = zm.box
	if bx and bx._box.visible:
		var b3 = bots[0]
		bx.state = bx.IDLE
		sq.info[b3].points = 5000
		bx.open(b3)
		bx._force_skull = false
		while bx.state == bx.ROLLING: await process_frame
		if bx.state == bx.OFFER:
			var keys_p: Array = bx.prompts(bx.pos(), p).map(func(o): return String(o.get("key", "")))
			var keys_b: Array = bx.prompts(bx.pos(), b3).map(func(o): return String(o.get("key", "")))
			check(not keys_p.has("take") and keys_b.has("take"), "a bot's roll: only he can take it (player %s, bot %s)" % [keys_p, keys_b])
		else:
			check(true, "the box moved on that roll (no offer to check)")
	# ---------------- power-ups for anyone
	var pu = zm.powerups
	var b4 = bots[0]
	p.global_position = floor_at(b4.global_position.x + 12.0, b4.global_position.z) if m.spawn_ok(floor_at(b4.global_position.x + 12.0, b4.global_position.z)) else p.global_position
	for w in p.weapons:
		if w.reserve_max > 0: w.reserve = 0
	pu.spawn("max_ammo", b4.global_position - Vector3.UP * 1.0)
	await wait(1.0)
	check(pu.drops.is_empty() and p.weapons.all(func(w): return w.reserve_max <= 0 or w.reserve == w.reserve_max),
		"a bot picks up Max Ammo: the player's guns are full too")
	# ---------------- nobody standing: the end
	zm.state = zm.ACTIVE
	for b in bots:
		zm.stations.lose_perks(b)   # no Second Wind
		b.invuln = 0.0
		if b.alive: knock_down(b)
	check(zm.state != zm.OVER, "the bots down, the player still up: the run goes on")
	zm.stations.lose_perks()
	knock_down(p)
	await wait(0.5)
	check(zm.state == zm.OVER, "nobody standing: game over")
	_finish(user_state)

func _finish(user_state) -> void:
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("ZOMBIES Z4 TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
