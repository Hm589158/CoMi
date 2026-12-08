extends SceneTree
## G20 hit feel from the original: SceneHitParticleManager's full-screen hit effect (blue when the
## shield soaks the hit, red when HP is hit with no shield, nothing when the shield breaks), the
## camera's HittedRotate / ExplodeRotate roll and the dead player's wide FOV.
##   godot --headless --path . --script tools/hit_feel_g20_test.gd
##   (with a renderer: ... --rendering-driver vulkan --resolution 2576x1189 --script tools/hit_feel_g20_test.gd -- log/QA_G20/)
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	seed(20)
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else ""
	var state = load("res://tools/test_state.gd").new(self)
	state.reset_fixture()
	var HSF = load("res://game/ui/hit_screen_fx.gd")
	# the clip: camera_shield _Color.a
	check(is_zero_approx(HSF.clip_alpha(0.0)) and is_equal_approx(HSF.clip_alpha(1.0 / 6.0), 1.0)
		and HSF.clip_alpha(0.999) < 0.01, "the clip fades in to 1 at 1/6 s and out to 0 at 1 s")
	check(HSF.clip_alpha(0.08) > 0.5 and HSF.clip_alpha(0.6) > 0.2, "it holds visibly through the second")
	var game = root.get_node("Game")
	game.settings.map = "Map010_Net"
	game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 1
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	var m = current_scene
	var p = m.player
	var hud = m.hud
	var pc = p.get_node("Controller")
	var e = get_nodes_in_group("actors").filter(func(x): return x.team != p.team)[0]
	for x in get_nodes_in_group("actors"):
		var c = x.get_node_or_null("Controller")
		if x != p and c: c.set_physics_process(false); c.set_process(false)
		x.invuln = 0.0
	var fx = hud.hit_fx
	check(fx != null and fx.get_index() == 0, "the effect draws under the HUD widgets")
	var screen: Vector2 = root.get_visible_rect().size
	check(fx.size.is_equal_approx(screen) and fx._corners[3].get_rect().end.is_equal_approx(screen)
		and is_equal_approx(fx._corners[0].size.y, screen.y * 0.5),
		"the effect covers the screen, half-height quads in the corners (%s)" % fx.size)
	var corners_hidden := true
	for path in hud.view.nodes:
		if hud.view.data[path].name == "GameObject_Hud_Shield": corners_hidden = not hud.view.nodes[path].is_visible_in_tree()
	check(corners_hidden, "the unused NGUI shield corners stay hidden")

	var hit := func(dmg: float, shield: float, pierce := false, explode := false) -> void:
		p.hp = p.max_hp; p.shield = shield; p.invuln = 0.0
		fx.t = fx.LIFE; pc._roll_t = -1.0
		p.take_damage(dmg, e, false, "weapon_001", pierce, explode)
	hit.call(5.0, 50.0)
	check(fx.active() and fx.shield and fx.visible, "a hit the shield soaks plays the blue effect")
	check(fx.tint().b > fx.tint().r, "blue tint (camera_shield01_01)")
	hit.call(5.0, 0.0)
	check(fx.active() and not fx.shield, "a hit on HP with no shield plays the red effect")
	check(fx.tint().r > 0.2 and is_zero_approx(fx.tint().g), "red tint (camera_blood01_02)")
	hit.call(30.0, 10.0)
	check(not fx.active(), "a hit that breaks the shield plays neither")
	check(pc._roll_t >= 0.0, "but still rolls the camera")
	hit.call(5.0, 50.0, true)
	check(fx.active() and not fx.shield, "a piercing round past the shield is an HP hit: red")
	# the effect plays out in one second
	hit.call(5.0, 0.0)
	for i in 70: fx._process(1.0 / 60.0)
	check(not fx.active() and not fx.visible, "the effect is gone after its one-second life")
	hit.call(5.0, 0.0)
	fx._process(0.5)
	hit.call(5.0, 0.0)
	check(is_zero_approx(fx.t), "a new hit restarts the clip")

	# camera roll
	hit.call(5.0, 0.0)
	check(is_equal_approx(pc._roll_max, pc.HIT_ROLL), "a bullet rolls the camera 1 degree")
	pc._roll_t = 0.05
	check(is_equal_approx(pc.hit_roll(), 1.0), "the roll peaks at a quarter of its 0.2 s (%.2f)" % pc.hit_roll())
	pc._roll_t = -1.0
	hit.call(5.0, 0.0, false, true)
	check(is_equal_approx(pc._roll_max, pc.EXPLODE_ROLL), "an explosion rolls it 3 degrees")
	var cam: Camera3D = pc.cam
	pc._roll_t = 0.0
	pc._update_camera(0.05)
	var roll := rad_to_deg(cam.global_basis.get_euler().z)
	var aim_dir: Vector3 = (p.aim_to - p.aim_from).normalized()
	check(absf(roll) > 2.0, "the view rolls (%.2f degrees)" % roll)
	check(aim_dir.dot(-cam.global_basis.z) > 0.999, "the aim keeps pointing through the screen centre")
	for i in 20: pc._update_camera(0.05)
	check(is_zero_approx(rad_to_deg(cam.global_basis.get_euler().z)), "the roll is over after 0.2 s")

	# a splash kill: no new roll on the corpse, the view widens to the original dead FOV
	if out != "": await _shot(out.path_join("hit_red.png"), fx, p, e, 0.0)
	if out != "": await _shot(out.path_join("hit_blue.png"), fx, p, e, 50.0)
	p.hp = 1.0; p.shield = 0.0
	p.take_damage(50.0, e, false, "weapon_005", false, true)
	check(not p.alive, "the player is dead")
	for i in 40: pc._update_camera(0.05)
	check(absf(cam.fov - pc.DEAD_FOV) < 0.5, "the dead view widens to 90 degrees (%.1f)" % cam.fov)

	state.restore()
	await process_frame
	print("HIT FEEL G20: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

## Save the screen at the clip's peak (1/6 s) for the eyes.
func _shot(path: String, fx, p, e, shield: float) -> void:
	p.hp = p.max_hp; p.shield = shield; p.invuln = 0.0
	p.take_damage(5.0, e, false, "weapon_001")
	fx.t = 1.0 / 6.0; fx._apply()
	fx.set_process(false)
	for i in 3: await process_frame
	root.get_texture().get_image().save_png(path)
	fx.set_process(true)
	fx.t = fx.LIFE; fx._apply()
