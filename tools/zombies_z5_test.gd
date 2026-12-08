extends SceneTree
## G25 Zombies Z5 (Extended edition, Map011 Spaceport): the zombies' own navmesh reaching the end
## pods (the Power Forge room was a safe spot: the deathmatch navmesh stopped short of it), the
## Power Forge taking blades and a second tier (10000, more damage, a crimson camo), the upgraded
## shots recoloured per tier, energy guns running dry on a limited charge reserve (shown on the HUD,
## refilled by Max Ammo, endless outside Zombies) and no cap on perks (the bots' side of it is in
## zombies_z4_test). No static class types (handoff lesson 9).
##   godot --headless --path . --script tools/zombies_z5_test.gd
var failures := 0
var game
var prof
var m
var zm
var p
var ST
var ARS

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func wait(t: float) -> void:
	await create_timer(t).timeout

func station(kind: String, id := "") -> Dictionary:
	for s in zm.stations.stations:
		if s.kind == kind and (id == "" or s.id == id): return s
	return {}

func floor_at(x: float, z: float) -> Vector3:
	var space = p.get_world_3d().direct_space_state
	var from := Vector3(x, 10006.5, z)
	var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 10.5, 1))
	return hit.position if not hit.is_empty() else Vector3(x, 9997.97, z)

func stand_at(node: Node3D, back: float) -> void:
	var f: Vector3 = node.global_basis.z
	p.global_position = node.global_position + f * back + Vector3.UP * 0.1
	p.velocity = Vector3.ZERO
	p.aim_yaw = atan2(f.x, f.z)
	for i in 3: await physics_frame
	zm._update_prompt()

func clear_all() -> void:
	for z in zm.zombies:
		if z.alive:
			z.blown = true
			z.take_damage(z.hp + 1.0, null, false, "test")
	await wait(0.2)
	for z in zm.zombies:
		if not z.alive: zm.recycle(z)

func hold(w) -> void:
	p._select(p.weapons.find(w))
	p._switch_t = 0.0
	w.visible = true

## Every recoloured particle / trail material under `n` carries `c`.
func recolored(n: Node, c: Color) -> bool:
	var any := false
	for g in n.find_children("*", "GeometryInstance3D", true, false):
		var mt = g.material_override
		if mt is ShaderMaterial and mt.get_shader_parameter("recolor") != null:
			if mt.get_shader_parameter("recolor") != c: return false
			any = true
	return any

func forge_once(w) -> void:
	hold(w)
	await stand_at(station("forge").node, 2.6)
	zm.try_buy()
	await wait(ST.FORGE_TIME + 0.3)

func _init() -> void:
	await process_frame
	seed(2505)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	ST = load("res://mods/comi_zombies/zombie_stations.gd")
	ARS = load("res://mods/comi_zombies/zombie_arsenal.gd")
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
	p = m.player
	if zm == null:
		check(false, "Zombies did not start")
		_finish(user_state); return
	p.invuln = 9999.0
	zm.state_t = 9999.0
	zm.points = 100000
	# ---------------- the zombies' navmesh reaches the Power Forge room
	var nmap: RID = p.get_world_3d().navigation_map
	var fg: Dictionary = station("forge")
	var spot: Vector3 = floor_at(fg.pos.x + fg.face.x * 1.3, fg.pos.z + fg.face.z * 1.3)
	var near: Vector3 = NavigationServer3D.map_get_closest_point(nmap, spot)
	check(Vector2(near.x - spot.x, near.z - spot.z).length() < 0.5, "the navmesh covers the Forge room (%.2f m off)" % Vector2(near.x - spot.x, near.z - spot.z).length())
	var path: PackedVector3Array = NavigationServer3D.map_get_path(nmap, floor_at(0.0, 0.0), spot, true)
	var end: Vector3 = path[path.size() - 1] if path.size() > 0 else Vector3.INF
	check(path.size() > 1 and Vector2(end.x - spot.x, end.z - spot.z).length() < 0.6, "a path from the middle of the map ends at the Forge (%s)" % end)
	for d in zm.doors(): zm.open_door(d)
	# camping at the Forge: the zombies come in
	p.global_position = spot; p.velocity = Vector3.ZERO
	zm.round_no = 6
	zm.state = zm.ACTIVE; zm.to_spawn = 10; zm._spawn_t = 0.0
	var rel0: int = zm.relocations
	var t := 0.0
	var best := INF
	while t < 30.0 and best > 1.6:
		await wait(0.5); t += 0.5
		p.global_position = spot
		for z in zm.zombies:
			if z.alive and z.rising <= 0.0: best = minf(best, Vector2(z.global_position.x - spot.x, z.global_position.z - spot.z).length())
	check(best <= 1.6, "camping at the Forge: a zombie reaches the player (%.1f m in %.1f s)" % [best, t])
	check(zm.relocations - rel0 <= 2, "...without being stuck on the way (%d relocations)" % (zm.relocations - rel0))
	zm.state = zm.BREAK; zm.state_t = 99999.0
	await clear_all()
	# ---------------- a blade through the Forge, twice
	var knife = null
	for w in p.weapons:
		if w.type == w.KNIFE: knife = w
	var k0: float = knife.upgrade_mul
	hold(knife)
	await stand_at(fg.node, 2.6)
	check(zm.prompt.get("text", "") == "UPGRADE " + ARS.name_of(knife.id) and int(zm.prompt.get("cost", 0)) == ST.FORGE_COST, "the knife on offer: %s" % zm.prompt.get("text", "-"))
	var pts: int = zm.points
	zm.try_buy()
	check(zm.points == pts - ST.FORGE_COST and zm.stations.forge_busy > 0.0, "the knife goes in (-5000)")
	await wait(ST.FORGE_TIME + 0.3)
	check(ARS.pap_level(knife) == 1 and is_equal_approx(knife.upgrade_mul, k0 * ARS.PAP_DAMAGE), "tier 1 knife: double damage")
	var camo1 = null
	for g in knife.model.find_children("*", "MeshInstance3D", true, false): camo1 = g.material_overlay
	check(camo1 == ARS.camo_material(1), "tier 1 knife: the violet camo")
	zm._update_prompt()
	check(zm.prompt.get("text", "") == "UPGRADE %s AGAIN" % ARS.name_of(knife.id) and int(zm.prompt.get("cost", 0)) == ST.FORGE_COST * 2, "the second tier: %s for %d" % [zm.prompt.get("text", "-"), int(zm.prompt.get("cost", 0))])
	pts = zm.points
	zm.try_buy()
	check(zm.points == pts - 10000, "the second tier costs 10000")
	await wait(ST.FORGE_TIME + 0.3)
	check(ARS.pap_level(knife) == 2 and is_equal_approx(knife.upgrade_mul, k0 * ARS.PAP_DAMAGE * ARS.PAP2_DAMAGE), "tier 2 knife: x%.1f damage in all" % (ARS.PAP_DAMAGE * ARS.PAP2_DAMAGE))
	var camo2 = null
	for g in knife.model.find_children("*", "MeshInstance3D", true, false): camo2 = g.material_overlay
	check(camo2 == ARS.camo_material(2) and camo2 != camo1 and camo2.get_shader_parameter("col_a") != camo1.get_shader_parameter("col_a"), "tier 2 knife: a different (crimson) camo")
	check(knife.shot_tint == ARS.PAP_TINT[2] and ARS.PAP_TINT[2] != ARS.PAP_TINT[1], "tier 2: its own hit colour")
	zm._update_prompt()
	check(zm.prompt.get("text", "") == "ASCEND %s" % ARS.name_of(knife.id) and int(zm.prompt.get("cost", 0)) == ST.FORGE_COST * 4, "Z8: then the third tier: %s for %d" % [zm.prompt.get("text", "-"), int(zm.prompt.get("cost", 0))])
	var banner: String = zm.hud_node._banner_sub.text
	check(banner == "UPGRADED  II", "HUD: the second tier's banner (%s)" % banner)
	# the knife's hit effect in the tier colour
	var dummy := Node3D.new()
	m.add_child(dummy)
	knife._knife_fx(dummy)
	var kfx = null
	for c in dummy.get_children(): if c is UnityFX: kfx = c
	check(kfx == null or recolored(kfx, ARS.PAP_TINT[2]), "the knife's hit effect takes the crimson")
	dummy.queue_free()
	# ---------------- a gun through both tiers: magazine, reserve, the shots' colour
	var gun = ARS.give(p, "weapon_001")
	var mag0: int = gun.mag
	var res0: int = gun.reserve_max
	var dmg0: float = gun.upgrade_mul
	check(gun.shot_tint.a == 0.0, "a plain gun's shots keep their own colour")
	await forge_once(gun)
	check(ARS.pap_level(gun) == 1 and gun.mag == int(ceil(mag0 * ARS.PAP_MAG)) and gun.reserve_max == int(ceil(res0 * ARS.PAP_RESERVE)), "tier 1 gun: magazine %d -> %d, reserve %d -> %d" % [mag0, gun.mag, res0, gun.reserve_max])
	var mag1: int = gun.mag
	var res1: int = gun.reserve_max
	hold(gun)
	var before: Array = p.world.get_children()
	gun._bullet_fx(gun.muzzle.global_position - p.global_basis.z * 20.0)
	var fx1 = null
	var tracer1 = null
	for c in p.world.get_children():
		if c in before: continue
		if c is UnityFX: fx1 = c
		elif c is MeshInstance3D and c.material_override is StandardMaterial3D: tracer1 = c
	check(fx1 != null and recolored(fx1, ARS.PAP_TINT[1]), "tier 1 bullet: recoloured violet")
	check(tracer1 != null and tracer1.material_override.albedo_color.r == ARS.PAP_TINT[1].r and tracer1.material_override.albedo_color.b == ARS.PAP_TINT[1].b and tracer1.mesh.size.x > 0.05, "tier 1: a violet tracer along the shot")
	await forge_once(gun)
	check(ARS.pap_level(gun) == 2 and gun.mag == int(ceil(mag1 * ARS.PAP2_MAG)) and gun.reserve_max == int(ceil(res1 * ARS.PAP2_RESERVE)) and ARS.full(gun), "tier 2 gun: magazine %d -> %d, reserve %d -> %d, all full" % [mag1, gun.mag, res1, gun.reserve_max])
	check(is_equal_approx(gun.upgrade_mul, dmg0 * ARS.power(gun)) and is_equal_approx(ARS.power(gun), ARS.PAP_DAMAGE * ARS.PAP2_DAMAGE), "tier 2 gun: x3.2 damage")
	hold(gun)
	before = p.world.get_children()
	gun._bullet_fx(gun.muzzle.global_position - p.global_basis.z * 20.0)
	var fx2 = null
	for c in p.world.get_children():
		if c not in before and c is UnityFX: fx2 = c
	check(fx2 != null and recolored(fx2, ARS.PAP_TINT[2]), "tier 2 bullet: recoloured crimson")
	var ap: Dictionary = zm.stations._wall_prompt({"id": gun.id, "cost": 1000})
	check(ap.is_empty() or int(ap.get("cost", 0)) == ST.PAP_AMMO_COST, "upgraded ammo is still 2500 at the wall")
	# ---------------- energy guns: a limited charge reserve
	var en = ARS.give(p, "weapon_055")   # MAGMA SPITTER
	hold(en)
	check(en.energy and en.reserve_max == ARS.reserve_for(en) and en.reserve_max > 0 and en.reserve == en.reserve_max, "an energy gun carries %d spare charges" % en.reserve_max)
	en.ammo = 0
	en.reserve = 5
	en._since_fire = 9.0
	for i in 40: en.tick(0.1, false)
	check(en.ammo == 5 and en.reserve == 0, "the recharge draws from the reserve (ammo %d, reserve %d)" % [en.ammo, en.reserve])
	for i in 40: en.tick(0.1, false)
	check(en.ammo == 5, "an empty reserve: no more charge")
	en.ammo = 0
	for i in 3: await process_frame
	var hud = m.hud
	var lbl = hud.view.widgets.get(hud.p.ammo)
	if not (lbl is Label): lbl = hud.view._label_under(hud.p.ammo)
	check(lbl != null and lbl.is_visible_in_tree() and lbl.text == "EMPTY", "HUD: the energy gun reads EMPTY (%s)" % (lbl.text if lbl else "-"))
	en.ammo = 3; en.reserve = 12
	for i in 2: await process_frame
	check(lbl != null and lbl.text == "03/12", "HUD: charge and reserve (%s)" % (lbl.text if lbl else "-"))
	# a bot sees a drained energy gun as dry
	en.ammo = 0; en.reserve = 0
	var fired: bool = en.tick(0.1, true)
	check(not fired, "a drained energy gun does not fire")
	var pu = zm.powerups
	pu.spawn("max_ammo", p.global_position)
	for i in 10: await physics_frame
	check(en.reserve == en.reserve_max and en.ammo == en.mag, "Max Ammo refills the energy gun")
	# the Forge enlarges the charge reserve too
	var eres: int = en.reserve_max
	ARS.pap(en)
	check(en.reserve_max == int(ceil(eres * ARS.PAP_RESERVE)), "Forge: a bigger charge reserve (%d -> %d)" % [eres, en.reserve_max])
	# outside Zombies the charge stays endless
	en.reserve = -1; en.reserve_max = -1; en.ammo = 0
	for i in 200: en.tick(0.1, false)
	check(en.ammo == en.mag, "reserve -1 (other modes): the recharge never runs out")
	# ---------------- no cap on perks
	for id in ["titan", "reload", "fleet", "overclock", "second_wind"]:
		zm.stations._buy_perk(id)
	check(zm.stations.perks.size() == 5, "all five perks at once (%d)" % zm.stations.perks.size())
	_finish(user_state)

func _finish(user_state) -> void:
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("ZOMBIES Z5 TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
