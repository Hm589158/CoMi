extends SceneTree
## Real actors, weapon timers and damage signals in an isolated physics world.
var failures := 0
var reported_damage := 0.0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	var world := Node3D.new()
	root.add_child(world)
	var shooter = load("res://game/core/actor.gd").new()
	world.add_child(shooter)
	shooter.setup(1, "Shooter", "epuip_002", "weapon_014", world, "weapon_002")
	shooter.set_physics_process(false)
	var target = load("res://game/core/actor.gd").new()
	world.add_child(target)
	target.setup(0, "Target", "epuip_002", "weapon_001", world)
	target.set_physics_process(false)
	target.position = Vector3(0, 0, -2)
	target.damaged.connect(func(amount, _attacker, _headshot): reported_damage = amount)
	target.hp = 10.0; target.shield = 100.0; target.invuln = 0.0
	target.take_damage(50.0, shooter, false, "weapon_001", true)
	check(is_equal_approx(reported_damage, 10.0), "piercing lethal hit reports only 10 HP actually lost")
	check(is_equal_approx(target.shield, 100.0), "piercing damage preserves shield")
	check(is_zero_approx(target.hp), "lethal damage leaves health at zero")
	target.spawn_at(Transform3D(Basis(), Vector3(0, 0, -2)))
	target.invuln = 0.0
	target.hp = 20.0; target.shield = 30.0
	target.take_damage(80.0, shooter, false, "weapon_001")
	check(is_equal_approx(reported_damage, 50.0), "ordinary lethal hit reports combined HP and shield lost")
	target.spawn_at(Transform3D(Basis(), Vector3(0, 0, -2)))
	target.invuln = 0.0
	var health: float = target.hp + target.shield
	shooter.weapon._hero_knife()
	shooter.switch_weapon()
	await create_timer(0.6).timeout
	check(is_equal_approx(target.hp + target.shield, health), "switching weapon cancels pending hero slash")
	# A new slash on the equipped blade must still connect.
	shooter._switch_t = 0.0
	shooter.switch_weapon()
	shooter.weapon._hero_knife()
	await create_timer(0.6).timeout
	check(target.hp + target.shield < health, "equipped hero blade still deals delayed damage")
	# Respawn early to prove old damage-over-time cannot cross a life boundary.
	target.spawn_at(Transform3D(Basis(), Vector3(0, 0, -2)))
	target.invuln = 0.0
	health = target.hp + target.shield
	await create_timer(2.2).timeout
	check(is_equal_approx(target.hp + target.shield, health), "old Sawshark wounds cannot damage a new life")
	shooter.weapon._cool = 99.0
	shooter.weapon._trigger_prev = true
	shooter.weapon.bloom = 2.0
	shooter.trigger = true; shooter.jump_request = true; shooter.zoomed = true
	shooter.move_input = Vector3.RIGHT
	shooter.spawn_at(Transform3D.IDENTITY)
	check(not shooter.trigger and not shooter.jump_request and not shooter.zoomed and shooter.move_input == Vector3.ZERO, "respawn clears stale controller input")
	check(is_zero_approx(shooter.weapon.bloom), "respawn starts with resting crosshair accuracy")
	shooter.aim_from = shooter.eye(); shooter.aim_to = Vector3(0, 1.25, -100)
	check(shooter.weapon.tick(0.0, true), "respawned weapon accepts a fresh trigger immediately")
	var former_attacker = load("res://game/core/actor.gd").new()
	former_attacker.free()
	target.invuln = 0.0
	health = target.hp + target.shield
	target.take_damage(10.0, former_attacker, false, "weapon_001")
	check(is_equal_approx(health - target.hp - target.shield, 10.0), "damage safely accepts a freed attacker")
	# Preserve Player.OnCreateDamage's 20% healing from hit damage, including overkill.
	shooter.setup_hero("3", 4)
	shooter.hp = 10.0
	target.hp = 10.0; target.shield = 100.0; target.invuln = 0.0
	target.take_damage(50.0, shooter, false, "weapon_014", true)
	check(is_equal_approx(shooter.hp, 20.0) and is_equal_approx(reported_damage, 10.0), "original Breaker healing remains separate from actual damage feedback")
	var engi = load("res://game/core/actor.gd").new()
	world.add_child(engi)
	engi.setup(1, "Engi", "epuip_002", "weapon_068", world, "weapon_002")
	engi.set_physics_process(false)
	engi.weapon.ammo = 5; engi.weapon._restore_t = engi.weapon._energy_iv * 0.9
	engi.spawn_at(Transform3D.IDENTITY)
	check(engi.weapon.ammo == 0, "Engi starts a new life without charges")
	engi.weapon.tick(engi.weapon._energy_iv * 0.5, false)
	check(engi.weapon.ammo == 0, "Engi cannot inherit a previous life's charge timer")
	engi.weapon.tick(engi.weapon._energy_iv * 0.6, false)
	check(engi.weapon.ammo == 1, "Engi still gains a charge after the original interval")
	engi.weapon.ammo = 5
	engi.aim_from = engi.eye(); engi.aim_to = Vector3(0, 1.25, -100)
	engi.weapon.tick(0.0, true)
	engi.switch_weapon()
	await create_timer(0.4).timeout
	var projectile_script = load("res://game/core/projectile.gd")
	check(not world.get_children().any(func(node): return node.get_script() == projectile_script), "cancelling Engi's firing animation cannot launch delayed projectiles")
	var sniper = load("res://game/core/actor.gd").new()
	world.add_child(sniper)
	sniper.setup(1, "Sniper", "epuip_002", "weapon_073", world)
	sniper.set_physics_process(false)
	sniper.weapon.tick(0.5, true)
	check(sniper.weapon.charging, "Sniper still charges while holding the trigger")
	sniper.weapon.cancel()
	check(not sniper.weapon.charging and not sniper.weapon.tick(0.0, false), "cancelled Sniper charge cannot fire on release")
	sniper.weapon.tick(0.5, true)
	sniper.spawn_at(Transform3D.IDENTITY)
	check(not sniper.weapon.charging and not sniper.weapon.tick(0.0, false), "Sniper respawn cancels a previous life's charge")
	world.queue_free()
	await process_frame
	print("COMBAT LIFECYCLE: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
