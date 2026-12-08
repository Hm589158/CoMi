extends SceneTree
## C3: a complete 4v4 TDM with Android touch HUD and the native autopilot camera.
## Vulkan Mobile, --resolution 2576x1189 -- ar --touch out=/tmp/comi-profile
var samples := []
var frames := []
var processes := []
var physics := []
var navigation := []
var output := "/tmp/comi-mobile-profile"
var warmup := 30.0
var player_level := 1

func distribution(values: Array) -> Dictionary:
	if values.is_empty(): return {}
	var sorted := values.duplicate(); sorted.sort()
	var sum := 0.0
	for value in sorted: sum += value
	return {"mean":sum / sorted.size(), "p50":sorted[int((sorted.size()-1)*0.5)],
		"p95":sorted[int((sorted.size()-1)*0.95)], "p99":sorted[int((sorted.size()-1)*0.99)], "max":sorted[-1]}

func scene_metrics() -> Dictionary:
	var casters := 0
	for n in root.find_children("*","GeometryInstance3D",true,false):
		if n.is_visible_in_tree() and n.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF: casters += 1
	return {"draw_calls":int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"rendered_objects":int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"primitives":int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"particle_emitters":root.find_children("*","CPUParticles3D",true,false).size(),
		"visible_shadow_casters":casters, "nodes":int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))}

func micro_profile(m) -> Dictionary:
	# Identical, bounded query workload. Does not advance FX or alter the HUD.
	var fx = load("res://game/core/unity_fx.gd").create("weaponbullethitparticles/Weapon_001_BulletHitParticle")
	var queries := 20000
	var start := Time.get_ticks_usec()
	for i in queries: fx._emitters()
	var emitter_us := float(Time.get_ticks_usec()-start) / queries
	fx.free()
	var corners := ["Image_Hud_LeftTop","Image_Hud_LeftBottom","Image_Hud_RightTop","Image_Hud_RightBottom"]
	start = Time.get_ticks_usec()
	for i in queries:
		for corner in corners: m.hud.view.find_path(corner)
	var hud_us := float(Time.get_ticks_usec()-start)/queries
	var controllers := []
	for actor in get_nodes_in_group("actors"):
		for child in actor.get_children():
			if child.has_method("_tune"): controllers.append(child)
	start = Time.get_ticks_usec()
	for i in queries:
		for controller in controllers: controller._tune()
	return {"iterations":queries,"fx_emitter_query_us":emitter_us,
		"four_hud_corner_queries_us":hud_us,"tuned_controllers":controllers.size(),
		"bot_retune_us":float(Time.get_ticks_usec()-start)/maxi(1,queries*controllers.size())}

func _init() -> void:
	await process_frame
	if DisplayServer.get_name() == "headless" or RenderingServer.get_rendering_device() == null:
		push_error("Mobile profile requires the Vulkan renderer")
		quit(1); return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("out="): output = arg.substr(4)
		if arg.begins_with("level="): player_level = clampi(int(arg.substr(6)),1,31)
	var state = load("res://tools/test_state.gd").new(self)
	state.reset_fixture()
	root.get_node("Profile").level = player_level
	Engine.time_scale = 1.0
	seed(6300)
	TranslationServer.set_locale("ar"); root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var game = root.get_node("Game")
	game.settings.map = "Map012_Net"; game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 4; game.settings.difficulty = 1
	game.settings.time_limit = 300; game.settings.kill_limit = 30
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	var m = current_scene
	var roster := get_nodes_in_group("actors")
	if roster.size() != 8:
		push_error("Expected 4v4 actors")
		state.restore(); quit(1); return
	# Existing debug autopilot keeps the actual player camera/HUD/damage numbers.
	m.player.get_node("Controller").autopilot = true
	var ai = load("res://game/core/bot_controller.gd").new()
	ai.name = "ProfileAI"; m.player.add_child(ai)
	DirAccess.make_dir_recursive_absolute(output)
	var micro := micro_profile(m)
	var start := Time.get_ticks_usec()
	var previous := start
	var next_sample := 0.0
	var screenshot := false
	while current_scene == m and not m.over:
		await process_frame
		var now := Time.get_ticks_usec()
		var elapsed := float(now-start)/1000000.0
		if elapsed >= warmup:
			frames.append(float(now-previous)/1000.0)
			processes.append(Performance.get_monitor(Performance.TIME_PROCESS)*1000.0)
			physics.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0)
			navigation.append(Performance.get_monitor(Performance.TIME_NAVIGATION_PROCESS)*1000.0)
		previous = now
		if elapsed >= next_sample:
			var sample := scene_metrics(); sample.seconds = elapsed; sample.score = m.score.duplicate()
			samples.append(sample); print("MOBILE SAMPLE ",JSON.stringify(sample))
			next_sample = elapsed + 30.0
		if elapsed >= warmup and not screenshot:
			screenshot = true
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(output.path_join("match.png"))
	var elapsed := float(Time.get_ticks_usec()-start)/1000000.0
	var summary := {"engine":Engine.get_version_info().string,"device":RenderingServer.get_rendering_device().get_device_name(),
		"renderer_setting":ProjectSettings.get_setting("rendering/renderer/rendering_method"),
		"viewport":str(root.get_visible_rect().size),"touch_hud":game.is_touch(),"seed":6300,
		"player_level":player_level,"wall_seconds":elapsed,"simulation_seconds":300.0-m.time_left,"full_match_ended":m.over,
		"score":m.score.duplicate(),"sampled_frames":frames.size(),"warmup_seconds":warmup,
		"frame_ms":distribution(frames),"process_ms":distribution(processes),
		"physics_ms":distribution(physics),"navigation_ms":distribution(navigation),
		"micro_queries":micro,"scene_samples":samples}
	var file := FileAccess.open(output.path_join("summary.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify(summary,"\t")); file.close()
	file = FileAccess.open(output.path_join("frame-times.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"frame_ms":frames,"process_ms":processes,"physics_ms":physics,"navigation_ms":navigation})); file.close()
	print("MOBILE PROFILE ",JSON.stringify(summary))
	current_scene = null; m.queue_free()
	for i in 15: await process_frame
	state.restore(); quit(0 if summary.full_match_ended and not frames.is_empty() else 1)
