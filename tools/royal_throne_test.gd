extends SceneTree
## Royal Throne (sdk/examples/royal_throne) in the real game: the mod is copied as a plain folder
## (no imported assets: its glTF models, textures and sounds are read from the raw files), trusted
## and booted; its button on the main menu opens the hall; the palace is built from its glTF file
## in the game's own map textures; the king and the guard are the game's own fighters in the mod's
## liveries, with the mod's clips, the king crowned and holding his sceptre; two full ceremonies run
## (fast-forwarded): the sliding doors, march in formation, halt on the mark, salute, kneel, rise,
## about-face, march out, doors shut; nobody walks through a wall, a door or another soldier; every formation fits the doors and
## the nave for 4 to 24 men; the three camera modes; BACK returns to the main menu and everything the
## screen changed (audio bus, viewport) is put back; shutting the mod down gives the original game.
##   godot --headless --path . --script tools/royal_throne_test.gd [-- <exported .zip or .pck>]
## With a package (sdk: mod_cli export examples/royal_throne zip|pck) it is installed instead of the
## folder: its imported sounds and textures are then loaded from the pack.

const TestState = preload("res://tools/test_state.gd")
const DIR := "user://royal_throne_test"
const SRC := "res://sdk/examples/royal_throne"
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	var state := TestState.new(self)
	state.reset_fixture()
	var mods = root.get_node("Mods")
	var game = root.get_node("Game")
	var mgr: ModManager = mods.manager
	var api = mods.api
	var user0 := mgr.user_dir
	var data0 := mgr.data_dir
	_rm(DIR)
	var pkg := ""
	for a in OS.get_cmdline_user_args(): if a.ends_with(".zip") or a.ends_with(".pck"): pkg = a
	if pkg != "":
		DirAccess.make_dir_recursive_absolute(DIR + "/mods")
		check(DirAccess.copy_absolute(pkg, DIR + "/mods/" + pkg.get_file()) == OK, "the package %s installed" % pkg.get_file())
	else:
		_copy(SRC, DIR + "/mods/royal_throne")
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	mgr.set_trusted("royal_throne", true)
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	var e := mgr.registry.get_entry("royal_throne")
	check(e != null and e.state_name() == "ready", "royal_throne ready (%s)" % ("; ".join(PackedStringArray(e.errors)) if e else "missing"))
	check(Screens.table.has("royal_throne:hall") and Screens.menu_entries.has("royal_throne:open_hall"), "its screen and its main-menu button are registered")
	var buses0 := AudioServer.bus_count
	var vp := root.get_viewport()
	var view0 := [vp.msaa_3d, vp.screen_space_aa, vp.scaling_3d_scale]
	# ---- the main menu's button opens the hall
	game.goto("lobby")
	await scene_changed
	await process_frame
	var btn := current_scene.find_child("Entry_royal_throne_open_hall", true, false) as Button
	check(btn != null and btn.text == "ROYAL THRONE", "the ROYAL THRONE button on the main menu")
	if btn == null:
		_finish(mgr, user0, data0, state)
		return
	var ctx := mgr.context_of("royal_throne")
	ctx.set_setting("soldiers", 16)
	ctx.set_setting("quality", "low")
	btn.pressed.emit()
	await scene_changed
	var hall = current_scene
	var t0 := Time.get_ticks_msec()
	while not hall.ready_to_run and Time.get_ticks_msec() - t0 < 60000: await process_frame
	var build_ms := Time.get_ticks_msec() - t0
	check(api.game.current_screen() == "royal_throne:hall" and hall.ready_to_run, "the hall screen opens and is built (%d ms, models read from the glTF files)" % build_ms)
	var cer = hall.ceremony
	while cer._pending > 0 and Time.get_ticks_msec() - t0 < 60000: await process_frame
	check(hall.find_child("Palace", true, false) != null and hall.find_children("*", "MultiMeshInstance3D", true, false).size() >= 7, "the palace and its instanced columns, pilasters, banners, torches, chandeliers and braziers")
	var door_l := hall.find_child("DoorL", true, false) as Node3D
	check(door_l != null and hall.find_child("DoorR", true, false) != null, "the great doors")
	var floor_mi := hall.find_child("Hall_Floor", true, false) as MeshInstance3D
	var game_tex := false
	if floor_mi:
		for i in floor_mi.mesh.get_surface_count():
			var m := floor_mi.mesh.surface_get_material(i) as StandardMaterial3D
			if m and m.resource_name.begins_with("Game_") and m.albedo_texture and m.albedo_texture.resource_path.begins_with("res://Assets/Texture2D/"): game_tex = true
	check(game_tex, "the hall wears the game's own map textures")
	check(cer.soldiers.size() == 16 and cer.guards.size() == 4 and cer.king != null, "the king, four guards of the throne and a company of 16 (the setting)")
	var ap: AnimationPlayer = cer.soldiers[0].ap
	var clips := ["march", "mark_time", "stand", "guard_idle", "salute", "kneel", "kneel_idle", "rise"]
	check(ap != null and clips.all(func(c): return ap.has_animation(c)), "the soldier's clips: %s" % ", ".join(clips))
	check(cer.king_ap != null and ["sit_idle", "sit_nod", "sit_raise", "sit_greet"].all(func(c): return cer.king_ap.has_animation(c)), "the king's clips: sit_idle, sit_nod, sit_raise, sit_greet")
	var dressed := func(n: Node) -> bool:
		var ms: Array = hall.troops.meshes(n)
		return not ms.is_empty() and ms.all(func(g): return not (g is MeshInstance3D) or g.name in ["Crown", "Sceptre"] or g.get_surface_override_material(0) is ShaderMaterial)
	check(dressed.call(cer.soldiers[0].node) and dressed.call(cer.king) and cer.soldiers[0].node.find_child("Rifle", true, false) != null,
		"the game's fighters in the mod's liveries, the soldiers with their rifles")
	check(cer.king.find_child("Crown", true, false) != null and cer.king.find_child("Sceptre", true, false) != null, "the king's crown and sceptre")
	check(AudioServer.get_bus_index("RoyalHall") >= 0 and hall.sound.music.stream != null and hall.sound._streams.size() == 16, "the hall's reverb bus, the anthem and the 16 sounds")
	check(vp.msaa_3d == Viewport.MSAA_DISABLED and is_equal_approx(vp.scaling_3d_scale, 0.8), "low quality: no MSAA, 80% resolution")
	# ---- two ceremonies, fast-forwarded
	var cues := {}
	cer.cue.connect(func(n: String, _d: Dictionary) -> void: cues[n] = int(cues.get(n, 0)) + 1)
	var seen: Array[String] = []
	var formations: Array[String] = [cer.formation]
	var worst_gap := INF
	var outside := 0
	var through_doors := 0
	var halt_err := 0.0
	var door_max := 0.0
	var door_x0 := door_l.position.x if door_l else 0.0
	var slid := 0.0
	Engine.time_scale = 6.0
	t0 = Time.get_ticks_msec()
	while cer.cycle < 2 and Time.get_ticks_msec() - t0 < 240000:
		await process_frame
		if seen.is_empty() or seen[-1] != cer.phase:
			seen.append(cer.phase)
			if cer.phase == "halt":
				for s in cer.soldiers: halt_err = maxf(halt_err, s.node.position.distance_to(s.to))
			if not cer.formation in formations: formations.append(cer.formation)
		door_max = maxf(door_max, cer.doors)
		if door_l: slid = maxf(slid, door_x0 - door_l.position.x)
		if cer.phase in ["enter", "exit"]:
			for i in cer.soldiers.size():
				var p: Vector3 = cer.soldiers[i].node.position
				if absf(p.x) > 6.9 or p.z > 55.0 or p.z < -16.0: outside += 1
				# the doorway: 6 m wide between the leaves at z 30..31.2
				if p.z > 27.0 and p.z < 31.5 and absf(p.x) > 2.6: through_doors += 1
				for j in range(i + 1, cer.soldiers.size()):
					worst_gap = minf(worst_gap, Vector2(p.x, p.z).distance_to(Vector2(cer.soldiers[j].node.position.x, cer.soldiers[j].node.position.z)))
	Engine.time_scale = 1.0
	var order := ["open", "enter", "halt", "salute", "kneel", "homage", "rise", "ready", "turn", "exit", "close"]
	var first := seen.slice(seen.find("open"), seen.find("open") + order.size())
	check(cer.cycle >= 2 and first == order, "a whole ceremony in order: %s" % " > ".join(PackedStringArray(first)))
	check(formations.size() >= 3, "a new formation for each company: %s" % ", ".join(PackedStringArray(formations)))
	check(halt_err < 0.05, "every man halts on his mark (worst %.3f m)" % halt_err)
	check(outside == 0 and through_doors == 0, "nobody walks through a wall, a column or a door leaf (%d, %d)" % [outside, through_doors])
	check(worst_gap > 0.75, "nobody walks through another soldier (closest %.2f m)" % worst_gap)
	check(door_max > 0.99 and cer.doors < 0.5 and slid > 2.9, "the doors slide wide open (%.2f m) and shut again" % slid)
	check(int(cues.get("step", 0)) > 40 and int(cues.get("salute", 0)) >= 1 and int(cues.get("kneel", 0)) >= 1 and int(cues.get("rise", 0)) >= 1
		and int(cues.get("doors_open", 0)) >= 1 and int(cues.get("doors_close", 0)) >= 1, "the sound cues: %s" % str(cues))
	# ---- every formation fits the doors and the nave, for any company size
	var bad: Array[String] = []
	for kind in cer.FORMATIONS:
		for n in [4, 7, 12, 16, 24]:
			var sl: Dictionary = cer.slots(kind, n)
			for i in n:
				var a: Vector2 = sl.entry[i]
				var b: Vector2 = sl.final[i]
				if absf(a.x) > 2.3 or a.y > 20.0 or absf(b.x) > 4.6: bad.append("%s/%d #%d" % [kind, n, i])
				for j in range(i + 1, n):
					if a.distance_to(sl.entry[j]) < 1.15 or b.distance_to(sl.final[j]) < 1.15: bad.append("%s/%d %d-%d" % [kind, n, i, j])
	check(bad.is_empty(), "the five formations for 4..24 men: in through the doors, apart, inside the nave %s" % str(bad.slice(0, 4)))
	# ---- the camera modes
	var cam_ok := true
	for m in ["king", "free", "cinematic"]:
		hall.get_node("UI/CameraMode").pressed.emit()
		for k in 5: await process_frame
		var c: Camera3D = hall.cam
		cam_ok = cam_ok and hall.cinema.mode == m and c.global_position.is_finite() and absf(c.global_position.x) < 12.0 and c.global_position.y > 0.0
	check(cam_ok, "the camera button: the king's eyes, free, cinematic")
	# ---- back to the main menu; the screen leaves nothing behind
	hall.get_node("UI/Back").pressed.emit()
	await scene_changed
	await process_frame
	check(api.game.current_screen() == "lobby", "BACK: the main menu")
	check(AudioServer.bus_count == buses0 and AudioServer.get_bus_index("RoyalHall") < 0, "the hall's audio bus is removed")
	check([vp.msaa_3d, vp.screen_space_aa, vp.scaling_3d_scale] == view0, "the viewport's anti-aliasing and resolution are put back")
	_finish(mgr, user0, data0, state)

func _finish(mgr: ModManager, user0: String, data0: String, state) -> void:
	await _reboot(mgr, user0, data0)
	check(not Screens.table.has("royal_throne:hall") and not Screens.menu_entries.has("royal_throne:open_hall"), "shut down: the game's own screens and menu again")
	state.restore()
	_rm(DIR)
	print("ROYAL THRONE TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)

func _reboot(mgr: ModManager, user_dir: String, data_dir: String) -> void:
	mgr.shutdown_all()
	mgr.user_dir = user_dir
	mgr.data_dir = data_dir
	mgr.boot(PackedStringArray())
	await process_frame
	await process_frame

func _copy(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	for f in DirAccess.get_files_at(from):
		if f.ends_with(".uid") or f.ends_with(".import"): continue
		DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for d in DirAccess.get_directories_at(from): _copy(from.path_join(d), to.path_join(d))

func _rm(p: String) -> void:
	var d := DirAccess.open(p)
	if d == null: return
	d.include_hidden = true
	for f in d.get_files(): d.remove(f)
	for s in d.get_directories(): _rm(p.path_join(s))
	DirAccess.remove_absolute(p)
