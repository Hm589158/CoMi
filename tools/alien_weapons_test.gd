extends SceneTree
## BEAM BAY (WeaponEnemy060), COURTROOM (WeaponEnemy053), Candy Cane (OnCandyKnifeShoot) and the
## Imp Handcannon's hold-to-charge, release-to-fire shot (WeaponEnemy052).
##   godot --headless --path . --script tools/alien_weapons_test.gd
##   (or Vulkan: ... --script tools/alien_weapons_test.gd -- ar log/QA_FX/ for screenshots)
var failures := 0
var game
var m
var p
var e
var out_dir := ""
var saved := {}

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func shot(name: String) -> void:
	if out_dir == "" or DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir + name)
	print("shot ", name)

func equip(wid: String) -> void:
	p.loadout_ids = [wid]
	p.equip(wid)
	p.weapon.ammo = p.weapon.mag
	for i in 3: await physics_frame

## Aim straight at a world point (the controller is off, so the test drives the aim).
func aim(at: Vector3) -> void:
	p.aim_from = p.eye()
	p.aim_to = at
	var d: Vector3 = at - p.global_position
	p.aim_yaw = atan2(-d.x, -d.z)
	p.rotation.y = p.aim_yaw

func hold(secs: float, trig := true) -> void:
	var t := 0.0
	while t < secs:
		p.trigger = trig
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second

func revive_enemy(at: Vector3) -> void:
	e.alive = true; e.hp = 5000.0; e.max_hp = 5000.0; e.shield = 0.0; e.invuln = 0.0
	e.rig.revive(); e.visible = true
	e.set_physics_process(false)
	e.global_position = at
	e.velocity = Vector3.ZERO

func _init() -> void:
	await process_frame
	for a in OS.get_cmdline_user_args(): if a.ends_with("/"): out_dir = a
	if out_dir != "" and not out_dir.begins_with("/"): out_dir = ProjectSettings.globalize_path("res://" + out_dir)
	if out_dir != "": DirAccess.make_dir_recursive_absolute(out_dir)
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	game = root.get_node("Game")
	for k in ["map", "mode", "bots_per_team", "kill_limit", "loadout", "weapon", "secondary", "avatar"]:
		saved[k] = game.settings.get(k)
	game.settings.map = "Map012_Net"; game.settings.mode = "Team Deathmatch"; game.settings.bots_per_team = 1; game.settings.kill_limit = 999
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	m = current_scene
	p = m.player
	p.get_node("Controller").set_physics_process(false)
	for x in get_nodes_in_group("actors"):
		var c = x.get_node_or_null("Controller")
		if c and x != p: c.set_physics_process(false)
		if x.team != p.team: e = x
	p.invuln = 0.0
	var fwd := Vector3(-sin(p.aim_yaw), 0, -cos(p.aim_yaw))
	var base: Vector3 = p.global_position

	# ---------------------------------------------------------------- BEAM BAY
	await equip("weapon_060")
	var w = p.weapon
	check(w.model.find_child("FireEffect", false, false) == null, "the imported FireEffect 'stick' is gone from the gun")
	check(w._beam != null and not w._beam.visible, "BEAM BAY: the laser is hidden while not firing")
	revive_enemy(base + fwd * 10.0)
	aim(e.global_position + Vector3.UP * 1.0)
	var projectiles_before: int = p.world.find_children("*", "Projectile", true, false).size()
	await hold(0.1)
	check(w._beam.visible and w._beam_on, "BEAM BAY: holding fire shows the laser")
	var stretch: float = w._beam_node.global_basis.z.length()
	var dist: float = w.muzzle.global_position.distance_to(w._beam_target())
	check(absf(stretch - dist / 4.0) < 0.2, "BEAM BAY: the 4 m beam is stretched to the target (%.2f vs %.2f)" % [stretch, dist / 4.0])
	var to_target: Vector3 = (w._beam_target() - w.muzzle.global_position).normalized()
	check(w._beam_node.global_basis.z.normalized().dot(to_target) > 0.99, "BEAM BAY: the beam points at the aim point")
	await shot("beam_bay_on.png")
	var hp0: float = e.hp
	await hold(1.05)
	check(e.hp < hp0 and p.world.find_children("*", "Projectile", true, false).size() == projectiles_before, "BEAM BAY: the target takes hitscan damage and no bullets are fired (%.0f)" % (hp0 - e.hp))
	await hold(0.1, false)
	check(not w._beam.visible, "BEAM BAY: releasing fire hides the laser")
	await hold(0.5, false)

	# ---------------------------------------------------------------- COURTROOM
	await equip("weapon_053")
	w = p.weapon
	revive_enemy(base + fwd * 60.0 + Vector3(0, -50, 0))   # out of the way
	var wall_hit: Dictionary = {}
	for k in 8:   # find a wall in some direction
		var dir := Basis(Vector3.UP, k * PI / 4.0) * fwd
		var q := PhysicsRayQueryParameters3D.create(p.eye(), p.eye() + dir * 25.0, 1, [p.get_rid()])
		wall_hit = p.get_world_3d().direct_space_state.intersect_ray(q)
		if wall_hit and p.eye().distance_to(wall_hit.position) > 4.0: break
	check(not wall_hit.is_empty(), "COURTROOM: found a wall to shoot at")
	aim(wall_hit.position)
	var before: int = p.world.find_children("*", "Projectile", true, false).size()
	w._fire()
	await physics_frame
	check(p.world.find_children("*", "Projectile", true, false).size() - before == 1, "COURTROOM fires one bullet (submachine-gun class), not a pellet spread")
	var bomb = null
	for i in 120:
		await physics_frame
		var bombs = p.world.find_children("*", "TimeBomb", true, false)
		if bombs.size() > 0: bomb = bombs[0]; break
	check(bomb != null, "COURTROOM: the bullet leaves a time bomb on the wall")
	if bomb:
		await shot("courtroom_bomb.png")
		revive_enemy(bomb.global_position + (p.eye() - bomb.global_position).normalized() * 3.0 - Vector3.UP * 0.7)
		var hp1: float = e.hp
		await hold(1.0, false)
		check(is_instance_valid(bomb) and e.hp == hp1, "COURTROOM: the bomb waits for its 3 s fuse")
		await hold(2.3, false)
		check(not is_instance_valid(bomb) and e.hp < hp1, "COURTROOM: the bomb explodes and hurts the enemy 3 m away (%.0f)" % (hp1 - e.hp))
		await shot("courtroom_explosion.png")

	# ---------------------------------------------------------------- Candy Cane
	await equip("weapon_010")
	w = p.weapon
	revive_enemy(base + fwd * 9.0)
	aim(e.global_position + Vector3.UP)
	var hp2: float = e.hp
	var before2: int = p.world.find_children("*", "Projectile", true, false).size()
	w._fire()
	await hold(0.1, false)
	var candies = p.world.find_children("*", "Projectile", true, false)
	check(candies.size() - before2 >= 1, "Candy Cane: the swing fires a candy bullet")
	check(candies.any(func(c): return c.fx_key == "weaponbullets/Weapon_010_Bullet" and c.no_head), "Candy Cane: the candy never headshots (OnCandyKnifeShoot headShot = false)")
	await shot("candy_cane.png")
	await hold(0.5, false)
	var dmg: float = hp2 - e.hp
	var base_dmg := float(w.data.AttrDMG)
	check(dmg > base_dmg * 0.7 * 0.7 and dmg < base_dmg * 0.7 * 1.3 * 1.75, "Candy Cane: the candy hits the enemy 9 m away for ~70 %% damage (%.0f)" % dmg)

	# ---------------------------------------------------------------- Imp Handcannon
	await equip("weapon_064")
	w = p.weapon
	check(w.gather_time > 0.0 and not w.is_auto(), "Handcannon: a hold-to-charge weapon (the controllers pass the held trigger)")
	var up: float = w.upgrade_mul
	check(is_equal_approx(w.cannon_bonus(0.4), 0.0) and is_equal_approx(w.cannon_bonus(1.2), 180.0 * up) and is_equal_approx(w.cannon_bonus(9.0), 450.0 * up),
		"Handcannon: +90 damage per full 0.5 s held, at most 5 steps (AttrDMGEx)")
	check(w.cannon_bullet(0.5) == "Weapon_052_Bullet_S" and w.cannon_bullet(1.5) == "Weapon_052_Bullet_M" and w.cannon_bullet(2.5) == "Weapon_052_Bullet_B",
		"Handcannon: small, medium and big bullets by charge time")
	revive_enemy(base + fwd * 60.0 + Vector3(0, -50, 0))
	aim(p.eye() + fwd * 20.0)
	var cb := func(): return p.world.find_children("*", "Projectile", true, false).filter(func(c): return c.weapon_id == "weapon_064")
	var n0: int = cb.call().size()
	var ammo0: int = w.ammo
	await hold(0.6)
	check(w.charging and cb.call().size() == n0 and w.ammo == ammo0, "Handcannon: holding the trigger charges without firing")
	check(is_instance_valid(w._charge_fx) and str(w._charge_fx.get_meta("fx_key")).ends_with("#Building"), "Handcannon: the Building glow plays while charging")
	await shot("handcannon_building.png")
	await hold(2.1)
	check(w.charging and is_instance_valid(w._charge_fx) and str(w._charge_fx.get_meta("fx_key")).ends_with("#StateKeeping"), "Handcannon: once full the StateKeeping glow replaces Building")
	await shot("handcannon_full.png")
	await hold(0.05, false)
	var shots_b: Array = cb.call()
	check(shots_b.size() == n0 + 1 and w.ammo == ammo0 - 1, "Handcannon: releasing fires exactly one bullet")
	if shots_b.size() == n0 + 1:
		var big = shots_b[-1]
		check(big.fx_key == "weaponbullets/Weapon_052_Bullet_B", "Handcannon: a full charge fires the big bullet (%s)" % big.fx_key)
		check(is_equal_approx(big.damage, float(w.data.AttrDMG) * up + 450.0 * up), "Handcannon: a full charge adds 5 x 90 damage (%.0f)" % big.damage)
	check(not w.charging and w._charge_fx == null, "Handcannon: firing removes the charge glow")
	await hold(0.6, false)
	await hold(0.05)
	await hold(0.05, false)
	var shots_s: Array = cb.call()
	check(shots_s.size() >= 1 and shots_s[-1].fx_key == "weaponbullets/Weapon_052_Bullet_S" and is_equal_approx(shots_s[-1].damage, float(w.data.AttrDMG) * up),
		"Handcannon: a tap fires the small bullet for base damage")
	await hold(0.6)
	w.cancel()
	check(not w.charging and w._charge_fx == null and not w.tick(0.0, false), "Handcannon: a cancelled charge does not fire and drops its glow")

	for k in saved: game.settings.set(k, saved[k])
	print("ALIEN WEAPONS TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
