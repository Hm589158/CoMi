extends SceneTree
## Real Weapon.tick/_fire and physics rays, not a copy of the spread formula.
var failures := 0
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1
func _init() -> void:
	await process_frame
	var actor_script := load("res://game/core/actor.gd") as GDScript
	var weapon_script := load("res://game/core/weapon.gd") as GDScript
	var world := Node3D.new()
	root.add_child(world)
	var shooter = actor_script.new()
	shooter.is_player = true
	world.add_child(shooter)
	shooter.setup(1, "QA", "epuip_002", "weapon_001", world)
	shooter.set_physics_process(false)
	var target = actor_script.new()
	world.add_child(target)
	target.setup(0, "Target", "epuip_002", "weapon_002", world)
	target.set_physics_process(false)
	target.position = Vector3(0, 0, -20)
	target.hp = 1000000.0; target.shield = 0.0; target.invuln = 0.0
	shooter.aim_from = Vector3(0, 0.725, 0)
	shooter.aim_to = target.position + Vector3.UP * 0.725
	for i in 3: await physics_frame
	for id in ["weapon_001", "weapon_008"]:
		var w = weapon_script.new()
		shooter.add_child(w)
		w.setup(id, shooter)
		w.upgrade_mul = 1.0
		var initial: float = w.spread_deg()
		var shots := 0
		var hits := 0
		var peak := 0.0
		for i in 960:
			var health: float = target.hp
			if w.tick(1.0 / 120.0, true):
				shots += 1
				if target.hp < health: hits += 1
			peak = maxf(peak, w.spread_deg())
			if i % 120 == 0: await process_frame
		check(shots >= 30, id + " sustained fire exercised (%d shots)" % shots)
		check(float(hits) / maxi(1, shots) >= 0.95, id + " sustained fire hits stationary torso at 20 m (%d/%d)" % [hits, shots])
		check(peak <= 0.95 and peak > initial, id + " sustained spread stays bounded (%.3f degrees)" % peak)
		var new_hits := 0
		var old_hits := 0
		seed(4701)
		for i in 2000:
			var d: Vector3 = w._dir_with_spread(shooter.aim_dir(), peak)
			var hit: Dictionary = w._ray(shooter.aim_from, shooter.aim_from + d * 100.0)
			if hit.get("collider") == target: new_hits += 1
		seed(4701)
		for i in 2000:
			var d: Vector3 = w._dir_with_spread(shooter.aim_dir(), 5.5) # old full-bloom cone
			var hit: Dictionary = w._ray(shooter.aim_from, shooter.aim_from + d * 100.0)
			if hit.get("collider") == target: old_hits += 1
		check(new_hits >= 1900 and old_hits < 600, id + " matched-seed physics comparison new=%d/2000 old=%d/2000" % [new_hits, old_hits])
		w.tick(1.0, false)
		check(is_zero_approx(w.bloom) and is_equal_approx(w.spread_deg(), initial), id + " stops firing and returns to resting accuracy")
		w.queue_free()
		await process_frame
	# Also use the actual scoped camera's centre ray at long range.
	var controller = load("res://game/core/player_controller.gd").new()
	shooter.add_child(controller)
	controller.set_physics_process(false)
	for i in 3: await process_frame
	controller.yaw = 0.2; controller.pitch = -0.1
	shooter.zoomed = true
	controller._update_camera(1.0)
	target.position = controller.cam.global_position - controller.cam.global_basis.z * 80.0 - Vector3.UP * 0.725
	for i in 3: await physics_frame
	controller._update_camera(1.0)
	check(controller.cam.unproject_position(target.position + Vector3.UP * 0.725).distance_to(root.get_visible_rect().size * 0.5) < 0.1, "target is centred in the actual scope at 80 m")
	# Every sniper variant must hit the aim point even after sustained firing.
	for id in DB.WEAPONS:
		if DB.WEAPONS[id].Type != weapon_script.SNIPER: continue
		var sniper = weapon_script.new()
		shooter.add_child(sniper)
		sniper.setup(id, shooter)
		for scoped in [false, true]:
			shooter.zoomed = scoped
			sniper.bloom = 4.0   # previously enough to miss a scoped target
			check(is_zero_approx(sniper.spread_deg()), id + " zero spread, scoped=" + str(scoped))
			var hits := 0
			for i in 40:
				var health: float = target.hp
				sniper._fire()
				if target.hp < health: hits += 1
			check(hits == 40, id + " repeated real shots hit aim target: %d/40" % hits)
		sniper.queue_free()
		await process_frame
	controller.cam.queue_free()
	world.queue_free()
	await process_frame
	print("ACCURACY G4.7: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
