extends SceneTree
## G25 Zombies Z2 (Extended edition): the economy of a run, played through the real prompts and
## the BUY action: the starting kit and reserves, wall buys and their ammo, the two-gun limit, the
## five perks and their effects, no perk limit (Z5), Second Wind, the Mystery Box (roll, take, the
## skull and the move), the Power Forge, the four power-ups and their drop rules, health regen, and
## every station standing on level floor. No static class types (handoff lesson 9).
##   godot --headless --path . --script tools/zombies_z2_test.gd
var failures := 0
var game
var prof
var m
var zm
var p
var ST
var ARS
var BOX

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func wait(t: float) -> void:
	await create_timer(t).timeout

func live() -> Array:
	return zm.zombies.filter(func(z): return z.alive)

func station(kind: String, id := "") -> Dictionary:
	for s in zm.stations.stations:
		if s.kind == kind and (id == "" or s.id == id): return s
	return {}

## Stands the player in front of a station node, facing it, and refreshes the prompt.
func stand_at(node: Node3D, back: float) -> void:
	var f: Vector3 = node.global_basis.z
	p.global_position = node.global_position + f * back + Vector3.UP * 0.1
	p.velocity = Vector3.ZERO
	p.aim_yaw = atan2(f.x, f.z)
	for i in 3: await physics_frame
	zm._update_prompt()

func gun_ids() -> Array:
	return ARS.guns(p).map(func(w): return w.id)

func _init() -> void:
	await process_frame
	seed(2502)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	ST = load("res://mods/comi_zombies/zombie_stations.gd")
	ARS = load("res://mods/comi_zombies/zombie_arsenal.gd")
	BOX = load("res://mods/comi_zombies/mystery_box.gd")
	load("res://game/core/edition.gd").force(1)
	game.settings.map = "Map011_Net"; game.settings.mode = "Zombies"
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	m = current_scene
	zm = m.zombies
	p = m.player
	if zm == null:
		check(false, "Zombies did not start")
		_finish(user_state); return
	p.invuln = 9999.0
	zm.state_t = 9999.0   # hold round 1 back while the stations are tested
	# ---------------- the starting kit
	var ids: Array = p.weapons.map(func(w): return w.id)
	check(ids == ARS.START, "starting kit: pistol and knife (%s)" % [ids])
	var pistol = ARS.owned(p, "weapon_002")
	var knife = ARS.owned(p, "weapon_007")
	check(pistol.reserve > 0 and pistol.reserve == pistol.reserve_max and pistol.reserve == ARS.reserve_for(pistol),
		"the pistol carries a reserve (%d)" % pistol.reserve)
	check(knife.reserve == -1, "the knife has no ammo")
	# reloading draws from the reserve
	p.weapon.ammo = 0
	pistol.reserve = 5
	pistol.start_reload()
	await wait(float(pistol.data.ReloadTime) + 0.4)
	check(pistol.ammo == 5 and pistol.reserve == 0, "a reload takes rounds from the reserve (%d in, %d left)" % [pistol.ammo, pistol.reserve])
	pistol.ammo = 0
	pistol.start_reload()
	check(not pistol.reloading, "no reload with an empty reserve")
	ARS.refill(pistol)
	check(pistol.ammo == pistol.mag and pistol.reserve == pistol.reserve_max, "refill: magazine and reserve full")
	# ---------------- stations: on level floor, all of them
	check(zm.stations.stations.filter(func(s): return s.kind == "wall").size() == 5 and
		zm.stations.stations.filter(func(s): return s.kind == "perk").size() == 5 and not station("forge").is_empty(),
		"Map011: five wall buys, five perk machines, the Power Forge")
	var space = p.get_world_3d().direct_space_state
	var tilted: Array = []
	var nodes: Array = zm.stations.stations.map(func(s): return s.node)
	for i in zm.box.spots.size():
		zm.box._place(i, zm.stations)
		var n3 := Node3D.new()
		m.add_child(n3)
		n3.global_transform = zm.box._box.global_transform
		nodes.append(n3)
	zm.box._place(int(zm.layout.get("box_start", 0)), zm.stations)
	for n in nodes:
		var o: Vector3 = n.global_position
		var h: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(o + Vector3.UP * 0.5, o + Vector3.DOWN * 0.5, 1))
		if h.is_empty() or h.normal.y < ST.LEVEL or absf(h.position.y - o.y) > 0.05: tilted.append(n.name)
	check(tilted.is_empty(), "every station and box spot stands on level floor %s" % [tilted])
	var loose: Array = []
	for n in nodes:
		var o: Vector3 = n.global_position + Vector3.UP * 1.0
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(o, o - n.global_basis.z * 1.0, 1)).is_empty(): loose.append(n.name)
	check(loose.is_empty(), "every station and box spot stands with its back to a wall %s" % [loose])
	# ---------------- wall buys
	zm.add_points(20000, false)
	var wb: Dictionary = station("wall", "weapon_006")
	await stand_at(wb.node, 1.4)
	check(zm.prompt.get("text", "") == "BUY " + ARS.name_of("weapon_006") and int(zm.prompt.cost) == 500, "wall prompt: %s / %s" % [zm.prompt.get("text", ""), zm.prompt.get("cost", "")])
	var pts: int = zm.points
	check(zm.try_buy() and ARS.owned(p, "weapon_006") != null and zm.points == pts - 500, "bought the Target Rifle off the wall (-500)")
	check(p.weapon.id == "weapon_006" and p.weapons.back().id == "weapon_007", "in hand, the knife stays last (%s)" % [p.weapons.map(func(w): return w.id)])
	var rifle = ARS.owned(p, "weapon_006")
	check(rifle.reserve == rifle.reserve_max and rifle.reserve > 0, "a bought gun comes with a full reserve")
	zm._update_prompt()
	check(zm.prompt.is_empty() or not zm.prompt.get("text", "").begins_with("AMMO"), "no ammo offer while full")
	rifle.ammo = 1; rifle.reserve = 0
	zm._update_prompt()
	check(zm.prompt.get("text", "").begins_with("AMMO") and int(zm.prompt.cost) == 250, "ammo for half price (%s)" % zm.prompt.get("cost", ""))
	pts = zm.points
	zm.try_buy()
	check(ARS.full(rifle) and zm.points == pts - 250, "ammo bought: magazine and reserve full")
	# two guns at most: a third replaces the gun in hand
	var wb2: Dictionary = station("wall", "weapon_001")
	await stand_at(wb2.node, 1.4)
	zm.try_buy()
	check(gun_ids().size() == 2 and ARS.owned(p, "weapon_001") != null and ARS.owned(p, "weapon_006") == null and ARS.owned(p, "weapon_002") != null,
		"two guns at most: the new one replaced the gun in hand (%s)" % [gun_ids()])
	# not enough points: nothing happens
	var keep: int = zm.points
	zm.points = 100
	await stand_at(wb.node, 1.4)
	check(not zm.try_buy() and ARS.owned(p, "weapon_006") == null and zm.points == 100, "too poor: the buy is refused")
	zm.points = keep
	# ---------------- perks
	var base_hp: float = p.max_hp
	var base_speed: float = p.speed()
	var base_fire: float = p.fire_interval_mul()
	for id in ["titan", "reload", "fleet", "overclock"]:
		await stand_at(station("perk", id).node, 1.3)
		pts = zm.points
		var ok: bool = zm.try_buy()
		check(ok and zm.stations.has_perk(id) and zm.points == pts - int(ST.PERKS[id].cost), "drank %s (-%d)" % [id, ST.PERKS[id].cost])
		await wait(ST.DRINK_TIME + 0.1)
	check(is_equal_approx(p.max_hp, base_hp * ST.TITAN_HP) and is_equal_approx(p.hp, p.max_hp), "Titan Brew: double health (%d -> %d)" % [base_hp, p.max_hp])
	check(is_equal_approx(p.mode_reload, ST.RELOAD_MUL), "Rapid Reload: reloads in half the time")
	check(is_equal_approx(p.speed(), base_speed * ST.FLEET_SPEED), "Fleet Foot: +15 %% speed (%.2f -> %.2f)" % [base_speed, p.speed()])
	check(is_equal_approx(p.fire_interval_mul(), base_fire * ST.OVERCLOCK_FIRE), "Overclock: shots come a third faster")
	var hud = zm.hud_node
	check(hud._perk_row.get_child_count() == 4, "HUD: four perk icons under the health bar")
	await stand_at(station("perk", "second_wind").node, 1.3)
	check(zm.prompt.get("ok", false) and zm.prompt.text.begins_with("DRINK SECOND WIND"), "Z5: a fifth perk is on offer: %s" % zm.prompt.get("text", ""))
	zm.try_buy()
	await wait(ST.DRINK_TIME + 0.1)
	await process_frame
	check(zm.stations.perks.size() == 5 and hud._perk_row.get_child_count() == 5, "Z5: all five perks at once, five icons")
	# ---------------- Second Wind
	zm.stations.lose_perks()
	check(is_equal_approx(p.max_hp, base_hp) and is_equal_approx(p.speed(), base_speed) and p.mode_reload == 1.0, "losing the perks takes their effects away")
	await stand_at(station("perk", "second_wind").node, 1.3)
	zm.try_buy()
	check(zm.stations.has_perk("second_wind"), "drank Second Wind (500)")
	await wait(ST.DRINK_TIME + 0.1)
	p.invuln = 0.0
	p.take_damage(999999.0, null, false, "zombie")
	await wait(0.2)
	check(p.alive and zm.state != zm.OVER and not m.over and not zm.stations.has_perk("second_wind") and zm.stations.perks.is_empty(),
		"Second Wind: back up where he fell, the perk spent")
	p.invuln = 9999.0
	# ---------------- the Mystery Box
	var bx = zm.box
	await stand_at(bx._box, 1.3)
	check(zm.prompt.get("text", "") == "MYSTERY BOX" and int(zm.prompt.cost) == BOX.COST, "box prompt: 950")
	pts = zm.points
	zm.try_buy()
	check(bx.state == bx.ROLLING and zm.points == pts - BOX.COST, "the box rolls (-950)")
	zm._update_prompt()
	check(zm.prompt.is_empty() or not zm.prompt.get("text", "").contains("MYSTERY"), "no second roll while it spins")
	await wait(BOX.ROLL_TIME + 0.3)
	check(bx.state == bx.OFFER and DB.WEAPONS.has(bx.result) and ARS.owned(p, bx.result) == null, "it offers %s, not one already carried" % bx.result)
	var got: String = bx.result
	zm._update_prompt()
	check(zm.prompt.get("text", "") == "TAKE " + ARS.name_of(got) and int(zm.prompt.cost) <= 0, "take prompt, free: %s" % zm.prompt.get("text", ""))
	zm.try_buy()
	check(ARS.owned(p, got) != null and bx.state == bx.IDLE, "took %s" % got)
	# an offer left alone goes back in the box
	zm._update_prompt()
	zm.try_buy()
	await wait(BOX.ROLL_TIME + 0.3)
	var left: String = bx.result
	bx.t = 0.05
	await wait(0.2)
	check(left != "" and bx.state == bx.IDLE and ARS.owned(p, left) == null, "an offer not taken is lost (%s)" % left)
	# the skull: the box moves, the points come back
	var spot0: int = bx.spot_i
	bx.uses = 9
	bx._force_skull = true
	pts = zm.points
	zm._update_prompt()
	zm.try_buy()
	check(bx.state == bx.ROLLING, "rolled again")
	await wait(BOX.ROLL_TIME + 0.3)
	check(bx.state == bx.MOVING and bx.result == BOX.SKULL and zm.points == pts, "the skull: refunded, the box lifts off")
	zm._update_prompt()
	check(zm.prompt.is_empty() or not zm.prompt.get("text", "").contains("MYSTERY"), "nothing to buy while it moves")
	await wait(BOX.MOVE_TIME + 1.4)
	check(bx.state == bx.IDLE and bx.spot_i != spot0 and bx._box.visible and bx.uses == 0, "it reappears at another spot (%d -> %d)" % [spot0, bx.spot_i])
	# the move chance: never before MIN_USES_BEFORE_MOVE rolls
	var moved := 0
	for i in 200:
		bx.uses = BOX.MIN_USES_BEFORE_MOVE - 1
		bx.state = bx.ROLLING; bx.t = 0.0
		bx._land()
		if bx.state == bx.MOVING: moved += 1
		bx._close()
	check(moved == 0, "the box never moves before %d rolls" % BOX.MIN_USES_BEFORE_MOVE)
	bx._place(bx.spot_i, zm.stations); bx._box.visible = true; bx._box.rotation = Vector3.ZERO
	# ---------------- the Power Forge
	var fg: Dictionary = station("forge")
	var gun = ARS.guns(p)[0]
	p._select(p.weapons.find(gun))
	var dmg0: float = gun.upgrade_mul
	var mag0: int = gun.mag
	var res0: int = gun.reserve_max
	await stand_at(fg.node, 2.6)
	check(zm.prompt.get("text", "") == "UPGRADE " + ARS.name_of(gun.id) and int(zm.prompt.cost) == ST.FORGE_COST, "forge prompt: %s" % zm.prompt.get("text", ""))
	pts = zm.points
	zm.try_buy()
	check(zm.stations.forge_busy > 0.0 and zm.points == pts - ST.FORGE_COST and not gun.visible, "the gun goes into the forge (-5000)")
	await wait(0.5)
	check(p._switch_t > 0.0, "no shooting while it is in the machine")
	await wait(ST.FORGE_TIME)
	check(ARS.is_pap(gun) and is_equal_approx(gun.upgrade_mul, dmg0 * ARS.PAP_DAMAGE), "upgraded: double damage")
	check(gun.energy or gun.mag == int(ceil(mag0 * ARS.PAP_MAG)), "bigger magazine (%d -> %d)" % [mag0, gun.mag])
	check(gun.energy or gun.reserve_max == int(ceil(res0 * ARS.PAP_RESERVE)) and ARS.full(gun), "bigger reserve, all full (%d -> %d)" % [res0, gun.reserve_max])
	var camo := false
	for g in gun.model.find_children("*", "MeshInstance3D", true, false):
		if g.material_overlay == ARS.camo_material(): camo = true
	check(camo and gun.visible, "camo on, back in hand")
	zm._update_prompt()
	check(zm.prompt.get("text", "") == "UPGRADE %s AGAIN" % ARS.name_of(gun.id) and int(zm.prompt.cost) == ST.FORGE_COST * 2, "Z5: the second tier on offer for 10000: %s" % zm.prompt.get("text", ""))
	var knife_i := -1
	for i in p.weapons.size():
		if p.weapons[i].type == p.weapons[i].KNIFE: knife_i = i   # weapon_007, or a knife the box gave
	p._select(knife_i)
	zm._update_prompt()
	check(knife_i >= 0 and zm.prompt.get("text", "") == "UPGRADE " + ARS.name_of(p.weapons[knife_i].id) and int(zm.prompt.cost) == ST.FORGE_COST, "Z5: the knife can go into the forge (%s)" % zm.prompt.get("text", "-"))
	# upgraded ammo costs 2500 at its wall
	p._select(p.weapons.find(gun))
	gun.reserve = 0
	var ap: Dictionary = zm.stations._wall_prompt({"id": gun.id, "cost": 1000})
	check(ap.get("text", "").begins_with("AMMO") and int(ap.get("cost", 0)) == ST.PAP_AMMO_COST, "upgraded ammo at its wall: 2500")
	ARS.refill(gun)
	# ---------------- power-ups
	var pu = zm.powerups
	pu.spawn("double", p.global_position)
	await wait(0.2)
	check(pu.active("double") and pu.points_mul() == 2, "Double Points taken by walking into it")
	var e0: int = zm.earned
	pts = zm.points
	zm.add_points(60)
	check(zm.points == pts + 120 and zm.earned == e0 + 120, "Double Points: 60 -> 120")
	zm.add_points(BOX.COST, false)
	check(zm.points == pts + 120 + BOX.COST, "a refund is not doubled")
	pu.timers["double"] = 0.05
	await wait(0.15)
	check(not pu.active("double") and pu.points_mul() == 1, "Double Points runs out")
	pu.spawn("insta", p.global_position)
	await wait(0.2)
	check(pu.active("insta"), "Insta-Kill taken")
	for w in p.weapons:
		if w.mag > 0: w.ammo = 0
		if w.reserve_max > 0: w.reserve = 0
	pu.spawn("max_ammo", p.global_position)
	await wait(0.2)
	check(p.weapons.all(func(w): return ARS.full(w)), "Max Ammo: every weapon full")
	# a power-up left alone fades away
	pu.spawn("nuke", p.global_position + Vector3(20, 0, 0))
	var d0 = pu.drops.back()
	d0.t = 0.05
	await wait(0.2)
	check(pu.drops.is_empty(), "an untaken power-up disappears")
	# drops: at most MAX_PER_ROUND a round, all four kinds dealt in turn
	pu.new_round()
	var kinds := {}
	for i in 4:
		var k: String = pu._deal()
		kinds[k] = true
	check(kinds.size() == 4, "the deck deals all four kinds before repeating")
	for i in 3000: pu.on_kill(p.global_position + Vector3(30, 0, 0))
	check(pu.drops.size() == pu.MAX_PER_ROUND, "at most %d drops a round (%d)" % [pu.MAX_PER_ROUND, pu.drops.size()])
	pu.clear()
	pu.new_round()
	# ---------------- the round: Insta-Kill and the Nuke on real zombies
	zm.state_t = 0.01
	var t := 0.0
	while live().filter(func(z): return z.rising <= 0.0).size() < 3 and t < 15.0:
		await wait(0.25); t += 0.25
	var up: Array = live().filter(func(z): return z.rising <= 0.0)
	check(up.size() >= 3, "round 1: zombies up (%d)" % up.size())
	pu.timers["insta"] = 10.0
	var z0 = up[0]
	var dealt: float = zm.damage_to_zombie(z0, 1.0)
	check(dealt > z0.hp, "Insta-Kill: any hit kills (%.0f vs %.0f hp)" % [dealt, z0.hp])
	pu.timers.erase("insta")
	check(is_equal_approx(zm.damage_to_zombie(z0, 7.0), 7.0), "without it, damage as usual")
	var k0: int = zm.kills
	pts = zm.points
	var before: Array = live().map(func(z): return [z, z._life_id])
	zm.to_spawn = 0   # no new ones rising meanwhile
	pu.spawn("nuke", p.global_position)
	await wait(1.4)
	check(before.all(func(e): return not e[0].alive or e[0]._life_id != e[1]) and live().is_empty(), "Nuke: all %d zombies down" % before.size())
	check(zm.points == pts + pu.NUKE_POINTS and zm.kills == k0, "Nuke: +400, the nuked zombies pay nothing")
	# ---------------- health comes back
	p.hp = p.max_hp * 0.3
	p._since_hit = zm.REGEN_DELAY + 0.1
	var hp0: float = p.hp
	await wait(0.6)
	check(p.hp > hp0, "health regenerates out of harm's way (%.0f -> %.0f)" % [hp0, p.hp])
	_finish(user_state)

func _finish(user_state) -> void:
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("ZOMBIES Z2 TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
