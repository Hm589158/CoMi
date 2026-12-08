extends SceneTree
## Real equipped weapons: original mutually exclusive count/bar/cell/knife displays.
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func settle() -> void:
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw

func pixel_difference(a: Image, b: Image, area: Rect2i) -> int:
	var changed := 0
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var p := a.get_pixel(x, y); var q := b.get_pixel(x, y)
			if absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b) > 0.1: changed += 1
	return changed

func _init() -> void:
	await process_frame
	var game = root.get_node("Game")
	var settings_before: Dictionary = game.settings.duplicate(true)
	var locale_before := TranslationServer.get_locale()
	var arabic := Translation.new()
	arabic.locale = "ar"
	TranslationServer.add_translation(arabic)
	TranslationServer.set_locale("ar")
	check(root.is_layout_rtl(), "Arabic RTL host layout is exercised")
	game.settings.map = "Map010_Net"; game.settings.mode = "Team Deathmatch"
	game.settings.avatar = "epuip_002"
	game.settings.weapon = "weapon_001"; game.settings.secondary = "weapon_002"
	game.settings.loadout = ["weapon_001"]
	game.settings.kill_limit = 999; game.settings.time_limit = 300
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 6: await physics_frame
	var hud = current_scene.hud
	current_scene.set_process(false)
	for actor in get_nodes_in_group("actors"):
		actor.set_physics_process(false)
		actor.get_node("Controller").set_physics_process(false)
	hud._touch = true
	hud.set_process(false)
	var label: Label = hud.view.widgets[hud.p.ammo]
	var bar: Control = hud.view.nodes[hud.view.find_path("GameObject_Hud_Gun/Slider_Hud_Bullet")]
	var icon: Control = hud.view.nodes[hud.view.find_path("GameObject_Hud_Gun/Image_Hud_Bullet")]
	var protoss: Control = hud.view.nodes[hud.view.find_path("GameObject_Hud_Gun/Bullet_Protoss")]
	var arrow: Control = hud.view.nodes[hud.view.find_path("GameObject_Hud_Gun/Bullet_Arrow")]
	var player = current_scene.player
	var args := OS.get_cmdline_user_args()
	for dimensions in [Vector2i(1280, 720), Vector2i(1536, 709), Vector2i(960, 540), Vector2i(2576, 1189)]:
		root.size = dimensions
		await settle()
		check(root.size == dimensions, "%s window dimensions are exercised" % dimensions)
		for fixture in [["weapon_001", "text"], ["weapon_001", "reload"], ["weapon_060", "bar"], ["weapon_068", "protoss"], ["weapon_072", "arrow"], ["weapon_067", "knife"], ["weapon_070", "text"], ["weapon_071", "text"], ["weapon_073", "text"]]:
			var id: String = fixture[0]; var mode: String = fixture[1]
			player.loadout_ids = [id]
			player.equip(id)
			var weapon = player.weapon
			weapon.ammo = mini(7, weapon.mag)
			if mode == "protoss" or mode == "arrow": weapon.ammo = 2
			weapon.reloading = mode == "reload"
			hud._process(0.0)
			await settle()
			var tag := "%s %s %s" % [dimensions, id, mode]
			var text_mode := mode == "text" or mode == "reload"
			check(label.is_visible_in_tree() == text_mode and icon.is_visible_in_tree() == text_mode, tag + " count/icon visibility")
			check(bar.is_visible_in_tree() == (mode == "bar"), tag + " bar visibility excludes count")
			check(protoss.is_visible_in_tree() == (mode == "protoss") and arrow.is_visible_in_tree() == (mode == "arrow"), tag + " charge/bolt visibility")
			if mode == "knife":
				check(label.text == "", tag + " has no ammunition display")
			elif text_mode:
				check(label.text == ("RELOAD" if mode == "reload" else "%02d/%02d" % [mini(7, weapon.mag), weapon.mag]), tag + " preserves original zero padding or reload message")
			else:
				if mode == "protoss" or mode == "arrow":
					for i in weapon.mag:
						var cell: Control = hud.view.nodes[hud.view.find_path("%s/Bullet%d" % ["Bullet_Protoss" if mode == "protoss" else "Bullet_Arrow", i + 1])]
						check(cell.is_visible_in_tree() == (i < 2), tag + " cell %d reflects actual ammo" % (i + 1))
			var image_on := root.get_texture().get_image()
			if dimensions.x == 2576 and not args.is_empty():
				check(image_on.save_png(args[0].path_join("ammo_2576_%s_%s.png" % [id, mode])) == OK, "phone ammo screenshot is saved")
			if mode == "knife": continue
			var visible_widget: Control = label if text_mode else (hud.view.widgets[hud.p.ammo_bar] if mode == "bar" else hud.view.widgets[hud.view.find_path("%s/Bullet1" % ["Bullet_Protoss" if mode == "protoss" else "Bullet_Arrow"])])
			check(root.get_visible_rect().encloses(visible_widget.get_global_rect()), tag + " stays within viewport")
			visible_widget.visible = false
			await settle()
			var image_off := root.get_texture().get_image()
			var xf := root.get_final_transform() * visible_widget.get_global_transform_with_canvas()
			var area := Rect2i(Rect2(xf * Vector2.ZERO, xf.basis_xform(visible_widget.size)).abs()).intersection(Rect2i(Vector2i.ZERO, image_on.get_size()))
			var changed := pixel_difference(image_on, image_off, area)
			check(changed > 30, tag + " has visible rendered pixels (%d)" % changed)
			visible_widget.visible = true
	current_scene.queue_free()
	await process_frame
	game.settings = settings_before
	game.save_profile()
	TranslationServer.set_locale(locale_before)
	TranslationServer.remove_translation(arabic)
	print("HUD AMMO RENDER: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
