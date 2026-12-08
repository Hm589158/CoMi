extends SceneTree
## G25 Zombies Z8 (Extended edition, Map011 Spaceport, solo): what the owner asked for. The Mystery
## Box moves among fixed spots in the start zone whatever doors are open (it used to go behind a shut
## barrier, or with every door shut never move, and to the player it was gone); the Power Forge's
## third tier, ASCENDED, for 20000: x4.8 damage in all, more ammo, its own finish (gold over
## obsidian, not a tint) with embers on the gun, gold shots, and a gift by the weapon's kind:
## CHAIN SPARK (handguns, SMGs), FROSTBITE (heavy guns), DRAGONFIRE (shotguns), DEADEYE (snipers),
## SHOCKWAVE (launchers), BLOODLUST (blades). No static class types (handoff lesson 9).
##   godot --headless --path . --script tools/zombies_z8_test.gd
var failures := 0
var m
var zm
var p
var ARS
var WP

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func wait(t: float) -> void:
	await create_timer(t).timeout

func put(kind: String, pos: Vector3, hp := 1e6):
	var zo = zm._pool.pop_back()
	zo.apply_kind(kind, zm.round_no, zm.crew_hp(zm.round_no), zm.round_damage(zm.round_no), 0.0)
	zo.spawn_at(Transform3D(Basis.IDENTITY, pos))
	zo.rising = 0.0
	zo.max_hp = hp; zo.hp = hp
	zo.trigger = false
	return zo

func clear_all() -> void:
	for z in zm.zombies:
		if z.alive:
			z.blown = true
			z.take_damage(z.hp + 1.0, null, false, "test")
	for i in 12: await physics_frame
	for z in zm.zombies:
		if not z.alive: zm.recycle(z)

## A weapon of kind `t` the run can give (start kit, walls, box), or "".
func of_type(t: int) -> String:
	var walls := []
	for st in zm.stations.stations:
		if st.kind == "wall": walls.append(st.id)
	for id in ARS.run_ids(walls):
		if int(DB.WEAPONS[id].Type) == t and id != "weapon_068": return id
	return ""

## `id` in the player's hands, Ascended (three times through the Forge).
func ascended(id: String):
	var w = ARS.owned(p, id)
	if w == null: w = ARS.give(p, id)
	p._select(p.weapons.find(w)); p._switch_t = 0.0
	for i in 3: ARS.pap(w)
	return w

func _init() -> void:
	await process_frame
	seed(808)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	var game = root.get_node("Game")
	var prof = root.get_node("Profile")
	load("res://game/core/edition.gd").force(1)
	game.settings.zombie_squad = 1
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
	WP = load("res://game/core/weapon.gd")
	p = m.player
	p.invuln = 1e9
	p.get_node("Controller").process_mode = Node.PROCESS_MODE_DISABLED
	zm.state = zm.BREAK; zm.state_t = 1e9
	zm.round_no = 15
	# ---------------- the Mystery Box: fixed spots, doors or no doors
	var bx = zm.box
	var start: String = zm.layout.start
	check(bx.spots.size() >= 4 and range(bx.spots.size()).all(func(i): return bx._spot_zone(i) == start),
		"the box's %d spots all stand in the start zone (%s)" % [bx.spots.size(), start])
	var lay_all: Array = zm.layout.box.duplicate()
	lay_all.append({"pos": [-86.5, 0.0], "yaw": 90})   # a spot behind a barrier (the old west wing one)
	check(bx.start_spots(zm, {"box": lay_all, "start": start, "base_y": zm.layout.base_y}).size() == lay_all.size() - 1,
		"a spot behind a barrier is left out")
	check(zm.doors().all(func(d): return not d.open) and bx.can_move() and bx.open_spots().size() == bx.spots.size() - 1,
		"every door shut, it still has %d spots to move to" % bx.open_spots().size())
	# ---------------- the third tier
	var gid := of_type(WP.HANDGUN)
	var g = ARS.owned(p, gid)   # the start pistol is in hand already
	if g == null: g = ARS.give(p, gid)
	p._select(p.weapons.find(g)); p._switch_t = 0.0
	var base_mul: float = g.upgrade_mul
	var costs := []
	for i in 3:
		costs.append(ARS.forge_cost(g, zm.stations.FORGE_COST))
		ARS.pap(g)
	check(costs == [5000, 10000, 20000] and ARS.forge_cost(g, zm.stations.FORGE_COST) == -1,
		"the Forge: %s, then fully upgraded" % [costs])
	check(ARS.pap_level(g) == 3 and ARS.is_ascended(g) and is_equal_approx(g.upgrade_mul / base_mul, 4.8) and is_equal_approx(ARS.power(g), 4.8),
		"tier 3: x%.1f damage in all" % (g.upgrade_mul / base_mul))
	var mi: MeshInstance3D = null
	for n in g.model.find_children("*", "MeshInstance3D", true, false): mi = n; break
	check(mi != null and mi.material_overlay is ShaderMaterial and mi.material_overlay.shader.resource_path.ends_with("ascend_camo.gdshader"),
		"its own finish (ascend_camo), not the tier 1-2 glow")
	var aura = g.model.get_node_or_null("AscendAura")
	check(aura is CPUParticles3D and aura.emitting and aura.amount > 0, "embers rise off it")
	check(g.shot_tint.is_equal_approx(ARS.PAP_TINT[3]) and g.shot_tint.r > 0.9 and g.shot_tint.b < 0.4, "its shots turn gold")
	var said := []
	zm.weapon_bought.connect(func(id, up): said.append([id, up]))
	zm.notify_weapon(g.id, true)
	var hud = null
	for n in m.find_children("*", "", true, false):
		if n.get_script() and String(n.get_script().resource_path).ends_with("zombie_hud.gd"): hud = n
	check(hud != null and hud._banner_sub.text.begins_with("CHAIN SPARK"), "the HUD says what it gives: %s" % (hud._banner_sub.text if hud else "?"))
	# every kind has a gift
	var kinds := {WP.HANDGUN: "CHAIN SPARK", WP.SMG: "CHAIN SPARK", WP.HEAVY: "FROSTBITE", WP.SHOTGUN: "DRAGONFIRE",
		WP.SNIPER: "DEADEYE", WP.ROCKET: "SHOCKWAVE", WP.KNIFE: "BLOODLUST"}
	check(kinds.keys().all(func(k): return ARS.ASCEND.has(k) and ARS.ASCEND[k].name == kinds[k]), "a gift for every kind of weapon")
	var here: Vector3 = p.global_position + Vector3(0, 0, -6)
	# ---------------- CHAIN SPARK
	var z0 = put("walker", here)
	var z1 = put("walker", here + Vector3(2.5, 0, 0))
	var z2 = put("walker", here + Vector3(-2.5, 0, 0))
	var z3 = put("walker", here + Vector3(0, 0, 2.5))
	var far = put("walker", here + Vector3(30, 0, 0))
	for i in 40:
		p.set_meta("spark_ms", 0)
		z0.take_damage(10.0, p, false, g.id)
	var sparked: int = [z1, z2, z3].filter(func(z): return z.hp < 1e6).size()
	check(sparked == 3 and far.hp == 1e6, "CHAIN SPARK: hits arc to the %d zombies around it (none 30 m off)" % sparked)
	await clear_all()
	# ---------------- FROSTBITE
	var hid := of_type(WP.HEAVY)
	if hid != "":
		var hv = ascended(hid)
		var zf = put("walker", here)
		zf.take_damage(10.0, p, false, hv.id)
		check(zf._chill_t > 2.0 and is_equal_approx(zf._chill_mul, ARS.FROST_SLOW), "FROSTBITE (%s): slowed to x%.2f for %.1f s" % [ARS.name_of(hid), zf._chill_mul, zf._chill_t])
		var bz = put("boss", here + Vector3(6, 0, 0))
		bz.take_damage(10.0, p, false, hv.id)
		check(is_equal_approx(bz._chill_mul, ARS.FROST_BOSS), "the boss only to x%.2f" % bz._chill_mul)
		await wait(ARS.FROST_TIME + 0.3)
		check(is_equal_approx(zf._chill_mul, 1.0), "and it thaws")
		await clear_all()
	else:
		check(false, "no heavy gun in the run")
	# ---------------- DRAGONFIRE
	var sid := of_type(WP.SHOTGUN)
	if sid != "":
		var sg = ascended(sid)
		var zb = put("walker", here)
		zb.take_damage(100.0, p, false, sg.id)
		var after_hit: float = zb.hp
		await wait(1.0)
		check(zb._burn_t > 0.0 and zb.hp < after_hit - 50.0 and zb._fire != null and zb._fire.emitting,
			"DRAGONFIRE (%s): it burns on (%.0f more in a second), in flames" % [ARS.name_of(sid), after_hit - zb.hp])
		await clear_all()
	else:
		check(false, "no shotgun in the run")
	# ---------------- DEADEYE
	var nid := of_type(WP.SNIPER)
	if nid != "":
		var sn = ascended(nid)
		var zd = put("walker", here, 5000.0)
		zd.take_damage(1.0, p, true, sn.id)
		check(not zd.alive, "DEADEYE (%s): a headshot kills outright" % ARS.name_of(nid))
		var zbo = put("boss", here + Vector3(5, 0, 0), 1e6)
		zbo.take_damage(100.0, p, true, sn.id)
		check(zbo.alive and zbo.hp < 1e6 - 100.0 * ARS.zombie_mul(nid) * 1.9, "the boss takes it twice over instead")
		await clear_all()
	else:
		check(false, "no sniper in the run")
	# ---------------- SHOCKWAVE
	var rid := of_type(WP.ROCKET)
	if rid != "":
		var rk = ascended(rid)
		check(is_equal_approx(rk.splash_mul, ARS.SHOCK_SPLASH) and rk.blast_safe, "SHOCKWAVE (%s): x%.2f blast that spares the shooter" % [ARS.name_of(rid), rk.splash_mul])
		var hp0: float = p.hp
		var pj = load("res://game/core/projectile.gd").new()
		pj.shooter = p; pj.weapon_id = rk.id; pj.damage = 300.0; pj.splash = 4.0 * rk.splash_mul; pj.self_safe = rk.blast_safe
		var zs = put("walker", p.global_position + Vector3(5.5, 0, 0))
		m.add_child(pj)
		pj.global_position = p.global_position + Vector3(1.0, 0.7, 0)
		p.invuln = 0.0
		pj._explode(pj.global_position, Vector3.UP, null)
		p.invuln = 1e9
		check(p.hp == hp0, "its own blast at its feet: no damage (%.0f -> %.0f)" % [hp0, p.hp])
		check(zs.hp < 1e6, "a zombie 5.5 m off is caught in it")
		await clear_all()
	else:
		check(false, "no launcher in the run")
	# ---------------- BLOODLUST
	var kn = ascended(of_type(WP.KNIFE))
	p.hp = p.max_hp * 0.5
	var hp1: float = p.hp
	var zk = put("walker", here)
	zk.take_damage(10.0, p, false, kn.id)
	check(is_equal_approx(p.hp - hp1, p.max_hp * ARS.BLOOD_HEAL), "BLOODLUST: a hit heals %.0f (%.0f %% of health)" % [p.hp - hp1, ARS.BLOOD_HEAL * 100.0])
	await clear_all()
	_finish(user_state)

func _finish(user_state) -> void:
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("ZOMBIES Z8 TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
