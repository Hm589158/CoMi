extends SceneTree
## G16/G21 optimization system (Perf autoload): quality presets, frame pacing and the frame-rate
## choice, auto quality (GPU- vs CPU-bound, settling, no retry of a slow level), effect particle
## density, the FPS readout, bot animation LOD and the GRAPHICS panel with real taps.
##   godot --headless --path . --script tools/perf_test.gd
##   (Vulkan: ... --script tools/perf_test.gd -- ar log/QA_G16/ for the options screenshot)
var fails := 0
var out_dir := ""

func check(c: bool, w: String) -> void:
	print(("PASS " if c else "FAIL ") + w)
	if not c: fails += 1

func shot(name: String) -> void:
	if out_dir == "" or DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir + name)
	print("shot ", name)

func tap_at(canvas_pos: Vector2) -> void:
	var pos: Vector2 = root.get_final_transform() * canvas_pos
	var d := InputEventMouseButton.new()
	d.button_index = MOUSE_BUTTON_LEFT; d.pressed = true; d.position = pos; d.global_position = pos
	Input.parse_input_event(d)
	await process_frame
	var u := d.duplicate(); u.pressed = false
	Input.parse_input_event(u)
	for i in 4: await process_frame

func _fx_amount(fx: Node) -> int:
	var n := 0
	for c in fx.find_children("*", "CPUParticles3D", true, false): n += c.amount
	return n

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args: if a.ends_with("/"): out_dir = a
	if args.has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	await process_frame
	var game = root.get_node("Game")
	var perf = root.get_node("Perf")
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	var FX = load("res://game/core/unity_fx.gd")
	var vp := root.get_viewport()
	var gui := DisplayServer.get_name() != "headless"
	if not gui: root.size = Vector2i(1280, 720)   # the headless window is 64x64: lay the menus out on a 16:9 screen

	# ---------------------------------------------------------------- presets
	check(game.settings.has("graphics") and perf.mode in perf.MODES, "graphics is a saved setting (%s)" % perf.mode)
	perf.set_mode("low", false)
	check(vp.msaa_3d == Viewport.MSAA_DISABLED and FX.density == 0.5 and perf.height == 540 and vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_BILINEAR, "low: 540 lines upscaled bilinearly, no MSAA, half the particles")
	check(is_equal_approx(vp.scaling_3d_scale, clampf(540.0 / root.size.y, 0.35, 1.0)), "the render scale is the line count over the window height (%.3f at %d)" % [vp.scaling_3d_scale, root.size.y])
	perf.set_mode("high", false)
	check(vp.msaa_3d == Viewport.MSAA_4X and FX.density == 1.0 and perf.height == 1080, "high: 1080 lines, MSAA 4x, every particle")
	perf.set_mode("medium", false)
	check(perf.height == 720 and vp.msaa_3d == Viewport.MSAA_2X and FX.density == 0.75 and game.settings.graphics == "medium", "medium: 720 lines, MSAA 2x, 3/4 of the particles")
	perf.set_mode("nonsense", false)
	check(perf.mode == "auto" and perf.height == 720, "an unknown value falls back to auto (starts at medium)")

	# ---------------------------------------------------------------- effect density
	FX.density = 1.0
	var full = FX.create("weaponbullethitparticles/Weapon_001_BulletHitParticle")
	FX.density = 0.5
	var half = FX.create("weaponbullethitparticles/Weapon_001_BulletHitParticle")
	var a_full := _fx_amount(full); var a_half := _fx_amount(half)
	check(a_full > 0 and a_half < a_full and a_half * 2 >= a_full - 4, "low builds the hit effect with about half the particles (%d -> %d)" % [a_full, a_half])
	full.free(); half.free()
	perf.set_mode("auto", false)

	# ---------------------------------------------------------------- frame pacing (G21)
	check(perf.cap_for(60, 60) == 0 and perf.cap_for(60, 120) == 62 and perf.cap_for(30, 60) == 32 and perf.cap_for(120, 120) == 0,
		"V-Sync / Swappy pace the frames: the sleep cap sits 2 FPS above the target, none at the panel rate")
	perf.set_fps(30, false)
	check(perf.fps_choice == 30 and game.settings.fps == 30 and perf.target_fps() == 30, "30 FPS can be chosen")
	perf.set_fps(0, false)
	check(perf.target_fps() == mini(perf.refresh_rate(), perf.MENU_MAX_FPS), "MAX follows the panel (%d Hz), menus stay at most 60" % perf.refresh_rate())
	perf.set_fps(45, false)
	check(perf.fps_choice == 60, "an unknown frame rate falls back to 60")
	perf.set_fps(60, false)

	# ---------------------------------------------------------------- auto quality (G21)
	perf.set_mode("auto", false)
	perf.in_match = true
	var b: float = 1000.0 / perf.target_fps()
	perf.auto_step(40.0, b * 0.95)
	check(perf.height == 720, "one slow second does not change anything")
	perf.auto_step(40.0, b * 0.95)
	check(perf.height == 720 - perf.AUTO_STEP and is_equal_approx(perf.fx, 0.75), "two slow seconds with a busy GPU drop the resolution a step (%d)" % perf.height)
	perf.auto_step(40.0, b * 0.95); perf.auto_step(40.0, b * 0.95)
	check(perf.height == 720 - perf.AUTO_STEP, "then it waits to settle before judging again")
	perf.auto_step(40.0, b * 0.95)   # the last settling second
	perf.auto_step(40.0, b * 0.3); perf.auto_step(40.0, b * 0.3)
	check(perf.height == 720 - perf.AUTO_STEP and perf.fx < 0.75 and is_equal_approx(FX.density, perf.fx),
		"slow with an idle GPU (CPU-bound): the picture stays sharp, the particles thin out (%.2f)" % perf.fx)
	for i in 60: perf.auto_step(30.0, b)
	check(perf.height == perf.AUTO_MIN_H and is_equal_approx(perf.fx, perf.FX_MIN), "it never goes below %d lines or %.2f of the particles" % [perf.AUTO_MIN_H, perf.FX_MIN])
	perf.set_mode("auto", false)
	for i in 2: perf.auto_step(40.0, b)
	for i in 3: perf.auto_step(60.0, b * 0.3)   # settling
	for i in 4: perf.auto_step(60.0, b * 0.3)
	check(perf.height == 720 - perf.AUTO_STEP, "four fast seconds are not enough to go back up")
	perf.auto_step(60.0, b * 0.3)
	check(perf.height == 720 - perf.AUTO_STEP, "and the height that proved too slow (720) is not tried again this match")
	perf.set_mode("auto", false)
	for i in 8: perf.auto_step(60.0, b * 0.3)
	check(perf.height == 720 + perf.AUTO_STEP, "five seconds of GPU headroom raise it a step (%d)" % perf.height)
	for i in 8: perf.auto_step(60.0, 0.0)
	check(perf.height == 720 + perf.AUTO_STEP, "without a GPU timer a capped 60 FPS is not taken as headroom")
	for i in 200: perf.auto_step(60.0, b * 0.3)
	check(perf.height == perf.AUTO_MAX_H, "it never goes above %d lines" % perf.AUTO_MAX_H)
	perf.in_match = false
	perf.set_mode("auto", false)

	# ---------------------------------------------------------------- FPS readout
	perf.set_show_fps(true, false)
	perf.stats = {"fps": 59.6, "frame_ms": 16.8, "gpu_ms": 7.2}
	perf._update_readout()
	check(perf._overlay.visible and perf.readout().begins_with("60 FPS  16.8 ms  GPU 7.2") and perf.readout().ends_with("p"),
		"SHOW FPS puts up a readout (%s)" % perf.readout())
	perf.set_show_fps(false, false)
	check(not perf._overlay.visible, "and hides it again")

	# ---------------------------------------------------------------- menus / match frame cap, bot LOD
	game.settings.map = "Map012_Net"; game.settings.mode = "Team Deathmatch"; game.settings.bots_per_team = 2; game.settings.kill_limit = 999
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	check(perf.in_match and (not gui or Engine.max_fps == perf.cap_for(perf.target_fps(), perf.refresh_rate())), "a match runs at %d FPS (cap %d)" % [perf.target_fps(), Engine.max_fps])
	var p = current_scene.player
	for i in 30: await process_frame
	await shot("match_auto_720p.png")
	var bots := get_nodes_in_group("actors").filter(func(x): return x != p)
	check(not p.rig.lod and p.rig.tree.callback_mode_process != AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL, "the player's own rig animates every frame")
	check(bots.size() > 0 and bots.all(func(x): return x.rig.lod and x.rig.tree.callback_mode_process == AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL), "every bot rig has animation LOD")
	var bot = bots[0]
	bot.global_position = Vector3(400, 60, 400)   # far off the screen
	bot.set_physics_process(false)
	var sk: Skeleton3D = bot.rig.skeleton
	var bone := sk.find_bone("Bip01 Spine1")
	for i in 3: await process_frame
	var last := sk.get_bone_pose(bone)
	var n0: int = bot.rig.lod_poses
	var moved := false
	for i in 24:
		await process_frame
		moved = moved or not sk.get_bone_pose(bone).is_equal_approx(last)
	var updates: int = bot.rig.lod_poses - n0
	check(updates >= 5 and updates <= 7 and moved, "off the screen a bot is posed every %d frames (%d updates in 24 frames), and its clock keeps running" % [bot.rig.LOD_EVERY, updates])
	if gui:
		var cam: Camera3D = vp.get_camera_3d()
		bot.global_position = cam.global_position + (-cam.global_basis.z) * 6.0 + Vector3.DOWN * 1.0
		for i in 3: await process_frame
		n0 = bot.rig.lod_poses
		for i in 12: await process_frame
		updates = bot.rig.lod_poses - n0
		check(bot.rig._lod_vis.is_on_screen() and updates == 12, "on the screen it is posed every frame (%d of 12)" % updates)

	# G22: in a match the readout sits under the round timer, centred
	perf.set_show_fps(true, false)
	await process_frame
	var hud = current_scene.hud
	var timer: Control = hud.view.widgets.get(hud.p.timer)
	var rr: Rect2 = perf._readout.get_global_rect()
	var tr: Rect2 = timer.get_global_rect() if timer else Rect2()
	check(timer != null and absf(rr.get_center().x - root.get_visible_rect().size.x * 0.5) < 1.0 and rr.position.y >= tr.end.y - 4.0 and rr.position.y < tr.end.y + 30.0,
		"in a match the FPS readout sits centred under the timer (%s, timer %s)" % [rr, tr])
	perf.set_show_fps(false, false)

	# ---------------------------------------------------------------- GRAPHICS option, real taps
	game.goto("options")
	for i in 15: await process_frame
	perf.set_fps(0, false)
	check(not perf.in_match and perf.target_fps() <= perf.MENU_MAX_FPS and (not gui or Engine.max_fps == perf.cap_for(perf.target_fps(), perf.refresh_rate())),
		"menus run at most at %d FPS (cap %d)" % [perf.MENU_MAX_FPS, Engine.max_fps])
	perf.set_fps(60, false)
	var opt: Control = current_scene._graphics_option
	check(opt != null and opt.is_visible_in_tree(), "the options screen shows the GRAPHICS panel")
	check(opt.get_global_rect().end.x <= root.get_visible_rect().size.x and opt.get_global_rect().position.y > 100.0,
		"the panel sits on the screen, under the top bar (%s)" % opt.get_global_rect())
	var low: Button = opt.get_node("Content/Quality/Buttons/low")
	await tap_at(low.get_global_rect().get_center())
	check(perf.mode == "low" and low.button_pressed and game.settings.graphics == "low", "tapping LOW selects it (%s)" % perf.mode)
	var cf := ConfigFile.new(); cf.load(game.PROFILE_PATH)
	check(cf.get_value("settings", "graphics", "") == "low", "and saves it")
	await shot("options_graphics_low.png")
	var r30: Button = opt.get_node("Content/FrameRate/Buttons/30")
	await tap_at(r30.get_global_rect().get_center())
	check(perf.fps_choice == 30 and r30.button_pressed, "tapping 30 sets the frame rate")
	var show: CheckButton = opt.get_node("Content/ShowFps")
	await tap_at(show.get_global_rect().get_center())
	check(perf.show_fps and show.button_pressed and perf._overlay.visible, "tapping SHOW FPS shows the readout")
	var mr: Rect2 = perf._readout.get_global_rect()
	var ver: Control = current_scene.get_node_or_null("BuildVersion")
	var vsz := root.get_visible_rect().size
	check(mr.position.x > vsz.x * 0.5 and mr.end.y <= vsz.y and mr.end.y > vsz.y - 60.0 and ver != null and mr.end.x < ver.get_global_rect().position.x,
		"in the menus it sits bottom right, left of the build version (%s)" % mr)
	cf.load(game.PROFILE_PATH)
	check(cf.get_value("settings", "fps", 0) == 30 and cf.get_value("settings", "show_fps", false) == true, "both are saved")
	await shot("options_graphics_30fps.png")
	var r60: Button = opt.get_node("Content/FrameRate/Buttons/60")
	await tap_at(r60.get_global_rect().get_center())
	await tap_at(show.get_global_rect().get_center())
	var auto_b: Button = opt.get_node("Content/Quality/Buttons/auto")
	await tap_at(auto_b.get_global_rect().get_center())
	check(perf.mode == "auto" and not low.button_pressed and perf.fps_choice == 60 and not perf.show_fps
		and opt.get_node("Content/Description").text == "Sharpness adapts to hold 60 FPS", "tapping AUTO, 60 and SHOW FPS again switches back")
	await shot("options_graphics_auto.png")

	user_state.restore()
	print("PERF TEST: ", "PASS" if fails == 0 else "FAIL (%d failures)" % fails)
	quit(1 if fails else 0)
