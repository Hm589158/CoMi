extends SceneTree
## G21: the camera is placed every rendered frame, not on the physics tick.
##  - it is not physics-interpolated itself; it follows where the player is drawn (interpolated);
##  - a drag on the screen turns the view in the same frame, with no physics tick in between;
##  - the shot still leaves through the centre of the screen, from the camera's tick pose;
##  - the camera runs before the HUD, which projects its markers through it.
##   godot --headless --path . --script tools/smooth_g21_test.gd
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	var state = load("res://tools/test_state.gd").new(self)
	state.reset_fixture()
	var game = root.get_node("Game")
	game.settings.map = "Map010_Net"
	game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 1
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	var m = current_scene
	var p = m.player
	var pc = p.get_node("Controller")
	for x in get_nodes_in_group("actors"):
		var c = x.get_node_or_null("Controller")
		if x != p and c: c.set_physics_process(false); c.set_process(false)
	var cam: Camera3D = pc.cam
	check(cam.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_OFF, "the camera is not interpolated between ticks")
	check(pc.process_priority < m.hud.process_priority, "the camera is placed before the HUD projects through it")

	# a drag turns the view this frame, without a physics tick
	for i in 5: await process_frame
	var yaw0: float = pc.yaw
	var fwd0 := -cam.global_basis.z
	m.hud._look_acc = Vector2(40.0, 0.0)
	pc._process(1.0 / 120.0)
	var fwd1 := -cam.global_basis.z
	check(not is_equal_approx(pc.yaw, yaw0) and fwd0.angle_to(fwd1) > 0.05, "a drag turns the camera in the same frame (%.1f degrees)" % rad_to_deg(fwd0.angle_to(fwd1)))
	check(m.hud.take_look() == Vector2.ZERO, "and is consumed there, not again on the tick")

	# the camera follows the drawn (interpolated) body, the aim the tick body
	pc._process(1.0 / 120.0)
	var drawn: Vector3 = p.get_global_transform_interpolated().origin
	var expect_pivot: Vector3 = drawn + Basis(Vector3.UP, pc.yaw) * pc.SHOULDER
	var back := Basis.from_euler(Vector3(pc.pitch, pc.yaw, 0)) * Vector3(0, 0, 1)
	check(cam.global_position.distance_to(expect_pivot + back * pc._cur_len) < 0.01, "the camera sits behind where the player is drawn")
	pc._aim(null)
	var dir: Vector3 = (p.aim_to - p.aim_from).normalized()
	check(dir.dot(-Basis.from_euler(Vector3(pc.pitch, pc.yaw, 0)).z) > 0.999, "the shot goes through the centre of the screen")

	# frames between ticks: the view keeps moving smoothly with the body
	m.hud.joy = Vector2(1, 0)   # run sideways
	Engine.physics_ticks_per_second = 20   # several frames per tick
	var ticks0 := Engine.get_physics_frames()
	var xs: Array[float] = []
	for i in 40:
		await process_frame
		xs.append(cam.global_position.x)
	var steps := 0
	for i in range(1, xs.size()):
		if not is_equal_approx(xs[i], xs[i - 1]): steps += 1
	var ticks := Engine.get_physics_frames() - ticks0
	check(steps >= 30 and ticks < steps, "while running the camera moves on (almost) every frame, also between ticks (%d of %d frames, %d ticks)" % [steps, xs.size() - 1, ticks])
	Engine.physics_ticks_per_second = 60
	m.hud.joy = Vector2.ZERO

	state.restore()
	await process_frame
	print("SMOOTH G21: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
