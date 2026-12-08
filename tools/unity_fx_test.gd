extends SceneTree
## UnityFX/UnityTrail lifecycle (headless):
##   godot --headless --path . --script tools/unity_fx_test.gd
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func step(world: Node, secs: float) -> void:
	for i in roundi(secs / 0.01):
		for f in world.find_children("*", "UnityFX", true, false): f.advance(0.01)
		for tr in world.find_children("*", "UnityTrail", true, false):
			if tr._detached: tr._process(0.01)
		await process_frame

func _init() -> void:
	await process_frame
	var world := Node3D.new()
	root.add_child(world)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.current = true
	Engine.time_scale = 0.0
	# every weapon effect the game spawns builds and plays
	var keys := []
	for id in DB.WEAPONS:
		var w: Dictionary = DB.WEAPONS[id]
		if str(w.get("WeaponBullet", "")) != "": keys.append(["weaponbullets/" + str(w.WeaponBullet), ""])
		if str(w.get("WeaponHitParticle", "")) != "": keys.append(["weaponbullethitparticles/" + str(w.WeaponHitParticle), ""])
	for k in ["Weapon_001", "Weapon_002", "Weapon_003", "Weapon_004", "Weapon_005", "Weapon_070", "Weapon_072", "Weapon_073"]:
		keys.append(["weapons/" + k, "GunFire"])
	var missing := []
	for k in keys:
		var fx := UnityFX.create(k[0], k[1])
		if fx == null: missing.append(k)
		else: fx.free()
	check(missing.is_empty(), "every configured bullet, hit particle and GunFire builds %s" % [missing])
	# Object.Instantiate(prefab, pos, rot): the prefab root lands on the spawn point even when the
	# prefab was saved elsewhere (Weapon_053_Bullet at y 10025, Weapon_001_Bullet at y 10015...)
	var off := []
	UnityFX._load_data()
	for k in UnityFX._data:
		if str(k).begins_with("weapons/"): continue
		var fx := UnityFX.create(k)
		if fx and fx.get_child(0).position.length() > 0.001: off.append(k)
		if fx: fx.free()
	check(off.is_empty(), "every whole-prefab effect is rooted at its spawn point %s" % [off])
	# looping children end with the owning effect (ShowGunFire / HitParticlePool)
	for k in [["weaponbullethitparticles/Weapon_005_BulletHitParticle", ""], ["weapons/Weapon_070", "GunFire"]]:
		var fx := UnityFX.create(k[0], k[1])
		check(fx.duration < 0.0 and fx.owner_life > 0.0, "%s loops but has a finite owner life (%.2f s)" % [k[0] + "#" + k[1], fx.owner_life])
		world.add_child(fx)
		fx.play()
		var life := fx.owner_life
		await step(world, life + 3.0)
		check(not is_instance_valid(fx), "%s frees itself after its owner life" % (k[0] + "#" + k[1]))
	# Mesh render mode keeps the original geometry
	var big := UnityFX.create("weapons/Weapon_073", "GunFire_Big")
	var meshes := big.find_children("*", "CPUParticles3D", true, false).map(func(e): return e.mesh)
	check(meshes.any(func(m): return m is ArrayMesh), "Weapon_073 GunFire_Big draws its Box002 mesh particle")
	big.free()
	# duplicated trails draw independent ribbons
	var a := UnityFX.create("weaponbullets/Weapon_001_Bullet")
	var b := UnityFX.create("weaponbullets/Weapon_001_Bullet")
	world.add_child(a); world.add_child(b)
	a.play(); b.play()
	var ta = a.find_children("*", "UnityTrail", true, false)[0]
	var tb = b.find_children("*", "UnityTrail", true, false)[0]
	check(ta.mesh != null and ta.mesh != tb.mesh, "each bullet trail owns its ribbon mesh")
	a.free(); b.free()
	# a bullet flies to its target and its trail fades out after arriving
	var bl := UnityFX.bullet(world, "Weapon_001_Bullet", Vector3.ZERO, Vector3(0, 0, -30), 300.0)
	await step(world, 0.05)
	check(is_instance_valid(bl) and bl.global_position.distance_to(Vector3(0, 0, -15)) < 0.5, "bullet covers 15 m in 0.05 s at 300 m/s")
	await step(world, 0.3)
	check(not is_instance_valid(bl) and world.find_children("*", "UnityTrail", true, false).is_empty(), "bullet and its trail are gone 0.25 s after landing")
	Engine.time_scale = 1.0
	print("UNITY FX TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
