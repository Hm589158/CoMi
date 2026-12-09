extends SceneTree
## Original weapon effects (UnityFX): every gun shows its GunFire particles, a flying bullet with
## its trail, and its WeaponHitParticle where the shot lands; knives show their hit particle on
## the victim. Saves screenshots mid-flight with a slowed clock.
##   xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan \
##     --resolution 2576x1189 --script tools/weapon_fx_test.gd -- ar log/QA_FX/
var failures := 0
var game
var prof
var m
var p
var out_dir := ""

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func shot(name: String) -> void:
	if out_dir == "": return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir + name)
	print("shot ", name)

## Live UnityFX nodes whose prefab key ends with `suffix` (in the world, on the gun or on actors).
func fx_nodes(suffix: String) -> Array:
	return p.world.find_children("*", "UnityFX", true, false).filter(func(n): return str(n.get_meta("fx_key", "")).ends_with(suffix))

## Advance bullets, projectiles, particles and trails by `dt` while Engine.time_scale is 0.
func step(dt: float) -> void:
	var t := 0.0
	while t < dt - 0.0001:
		var h := minf(0.004, dt - t)
		for pr in p.world.find_children("*", "Projectile", true, false): pr._physics_process(h)
		for f in p.world.find_children("*", "UnityFX", true, false): f.advance(h)
		for tr in p.world.find_children("*", "UnityTrail", true, false):
			if tr._detached: tr._process(h)
		t += h
	for i in 2: await process_frame

func _init() -> void:
	await process_frame
	seed(2400)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	for a in OS.get_cmdline_user_args(): if a.ends_with("/"): out_dir = a
	if out_dir != "" and not out_dir.begins_with("/"): out_dir = ProjectSettings.globalize_path("res://" + out_dir)
	if out_dir != "": DirAccess.make_dir_recursive_absolute(out_dir)
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	game.settings.map = "Map012_Net"; game.settings.mode = "Team Deathmatch"; game.settings.bots_per_team = 1; game.settings.kill_limit = 999
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	m = current_scene
	p = m.player
	var enemy = null
	for x in get_nodes_in_group("actors"):
		var c = x.get_node_or_null("Controller")
		if c and x != p: c.set_physics_process(false)
		if x.team != p.team: enemy = x
	var fwd := Vector3(-sin(p.aim_yaw), 0, -cos(p.aim_yaw))
	var cases := [["weapon_001", "Weapon_001_Bullet", "Weapon_001_BulletHitParticle"],
		["weapon_002", "Weapon_002_Bullet", "Weapon_001_BulletHitParticle"],
		["weapon_003", "Weapon_001_Bullet", "Weapon_003_BulletHitParticle"],
		["weapon_004", "Weapon_001_Bullet", "Weapon_004_BulletHitParticle"],
		["weapon_008", "Weapon_001_Bullet", "Weapon_001_BulletHitParticle"],
		["weapon_073", "Weapon_020_Bullet", "Weapon_020_BulletHitParticle"],
		["weapon_005", "Weapon_005_Bullet", "Weapon_005_BulletHitParticle"],
		["weapon_051", "Weapon_051_Bullet", "Weapon_051_BulletHitParticle"],
		["weapon_072", "Weapon_072_Bullet", "Weapon_072_BulletHitParticle"],
		["weapon_007", "", "Weapon_007_BulletHitParticle_01"]]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="): cases = cases.filter(func(c): return c[0] == a.substr(5))
	for cs in cases:
		var wid: String = cs[0]
		if wid == "weapon_007":
			# A live shooter can slide/fall away during shader warm-up while the target
			# is frozen. Keep both bodies fixed for the melee range/effect assertion.
			p.set_physics_process(false)
			p.get_node("Controller").set_physics_process(false)
		p.loadout_ids = [wid]
		p.equip(wid)
		p.alive = true; p.hp = p.max_hp
		enemy.alive = true; enemy.hp = enemy.max_hp; enemy.shield = enemy.max_shield; enemy.invuln = 0.0
		enemy.rig.revive(); enemy.visible = true
		enemy.set_physics_process(false)
		var dist := 2.0 if wid == "weapon_007" else 14.0
		enemy.global_position = p.global_position + fwd * dist
		enemy.velocity = Vector3.ZERO
		for i in 6: await physics_frame
		var pc = p.get_node_or_null("Controller")
		if pc: pc.pitch = -atan2(1.2, dist)   # aim at the body, not over the head
		for i in 3: await physics_frame
		# warm-up shot: the first use of each effect compiles its shaders (seconds under llvmpipe)
		p.weapon.ammo = maxi(1, p.weapon.mag)
		p.weapon._fire()
		await create_timer(1.5).timeout
		for i in 10: await process_frame
		enemy.alive = true; enemy.hp = enemy.max_hp; enemy.shield = enemy.max_shield
		var hit_key: String = "weaponbullethitparticles/" + cs[2]
		var hits_before := int(UnityFX.spawn_count.get(hit_key, 0))
		# the measured shot: the clock is frozen and everything is stepped by exact amounts
		Engine.time_scale = 0.0
		for i in 2: await process_frame   # the frame in progress still runs with the old scale
		p.weapon.ammo = maxi(1, p.weapon.mag)
		p.weapon._fire()
		await step(0.012)
		if cs[1] != "":
			check(int(UnityFX.spawn_count.get("weaponbullets/" + cs[1], 0)) > 0 and (fx_nodes("/" + cs[1]).size() > 0 or p.world.find_children("*", "UnityTrail", true, false).size() > 0), wid + " shows its bullet " + cs[1])
		if wid != "weapon_007":
			check(fx_nodes("#GunFire").size() > 0, wid + " plays its GunFire particles")
			# a gun's flames keep their cone: no emitter of an aimed GunFire sprays in every direction
			var wild := []
			for g in fx_nodes("#GunFire"):
				for e in g.find_children("*", "CPUParticles3D", true, false):
					var cone: bool = e.emission_shape in [CPUParticles3D.EMISSION_SHAPE_POINT, CPUParticles3D.EMISSION_SHAPE_RING]   # spheres spray by design
					if cone and e.spread >= 179.0: wild.append(str(g.get_path_to(e)))
			check(wild.is_empty(), wid + " GunFire flames follow the barrel (random direction on: %s)" % [wild])
			# every trail starts at the gun, not at the map origin (one ribbon per shot, not two)
			var mz: Vector3 = p.weapon.muzzle.global_position
			var far := []
			for tr in p.world.find_children("*", "UnityTrail", true, false):
				if not tr._pts.is_empty() and tr._pts[0][0].distance_to(mz) > 6.0: far.append(tr._pts[0][0])
			check(far.is_empty(), wid + " bullet trails start at the muzzle (%s)" % [far])
		await shot("fx_%s_a.png" % wid)
		var landed := false
		for i in 30:   # projectiles (30-40 m/s) land within ~1 s
			landed = int(UnityFX.spawn_count.get(hit_key, 0)) > hits_before
			if landed: break
			await step(0.04)
		check(landed, wid + " spawns " + cs[2])
		await step(0.02)
		await shot("fx_%s_b.png" % wid)
		Engine.time_scale = 1.0
		for i in 30: await physics_frame
	check(p.world.find_children("*", "UnityFX", true, false).size() < 40, "finished effects free themselves")
	user_state.restore()
	print("WEAPON FX TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
