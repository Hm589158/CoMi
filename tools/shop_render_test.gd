extends SceneTree
## Pixel checks, not just node counts. Run with a graphical display.
## Covers normal, scaled, embedded and canvas-transformed viewports.
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func settle() -> void:
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw

func screen_rect(item: Control, viewport: Viewport) -> Rect2:
	var xf := viewport.get_final_transform() * item.get_global_transform_with_canvas()
	return Rect2(xf * Vector2.ZERO, xf.basis_xform(item.size)).abs()

func differences(a: Image, b: Image, area: Rect2) -> int:
	var r := Rect2i(area.grow(-3.0)).intersection(Rect2i(Vector2i.ZERO, a.get_size()))
	var changed := 0
	for y in range(r.position.y, r.end.y, 4):
		for x in range(r.position.x, r.end.x, 4):
			var p := a.get_pixel(x, y); var q := b.get_pixel(x, y)
			if absf(p.r-q.r) + absf(p.g-q.g) + absf(p.b-q.b) > 0.05: changed += 1
	return changed

func verify_shop(shop, vp: Viewport, tag: String, output: String) -> void:
	shop._show("menu")
	await settle()
	# Snow Man and the starter weapon use opaque shaders: intermediate alpha here
	# comes from resolved multisample coverage, not a translucent material.
	var preview: Image = shop._preview_vp.get_texture().get_image()
	var edge_pixels := 0
	for y in preview.get_height():
		for x in preview.get_width():
			var alpha := preview.get_pixel(x, y).a
			if alpha > 0.2 and alpha < 0.8: edge_pixels += 1
	check(edge_pixels > 20 if vp.msaa_3d != Viewport.MSAA_DISABLED else edge_pixels == 0,
		tag + " preview resolves the host's antialiasing quality (%d edge pixels)" % edge_pixels)
	for state in ["weapon", "avatar"]:
		shop._show(state)
		await settle()
		var panel: String = "ShopWeapon" if state == "weapon" else "ShopAvatar"
		var list: String = shop.view.find_path(panel + "/ScrollList")
		var info: String = shop.view.find_path(panel + "/LeftGeneral/ScrollList")
		var icon: Control = shop.view.widgets[shop._list_items.keys()[0] + "/Image_Icon"]
		var attr: Control = shop.view.widgets[info + "/Attribute1"]
		var rendered := vp.get_texture().get_image()
		if output != "": rendered.save_png(output + "/" + tag + "_" + state + ".png")
		shop.view.nodes[list].visible = false
		shop.view.nodes[info].visible = false
		await settle()
		var hidden := vp.get_texture().get_image()
		check(differences(rendered, hidden, screen_rect(icon, vp)) > 20, tag + " " + state + " icon pixels visible")
		check(differences(rendered, hidden, screen_rect(attr, vp)) > 10, tag + " " + state + " info pixels visible")
		var clip_rect := screen_rect(shop.view.scrolls[list].clip, vp)
		var outside := Rect2(clip_rect.position.x + 10, clip_rect.end.y + 3, clip_rect.size.x - 20, 24)
		check(differences(rendered, hidden, outside) == 0, tag + " " + state + " no pixels outside clip")
		shop.view.nodes[list].visible = true
		shop.view.nodes[info].visible = true
		shop.view._scroll_by(list, -170.0)
		await settle()
		check(is_equal_approx(shop.view.scrolls[list].content.position.y, shop.view.scrolls[list].base - 170.0), tag + " " + state + " scroll works")
	var strip: HBoxContainer = shop.currency_strip
	check(not shop.view.is_layout_rtl(), tag + " imported frame stays LTR under RTL host")
	var previous_right := -INF
	for kind in ["Obsidian", "Gold", "Crystal"]:
		var cell_rect: Rect2 = strip.get_node(kind).get_global_rect()
		check(cell_rect.position.x >= previous_right - 0.1, tag + " " + kind + " currency order")
		previous_right = cell_rect.end.x
	var bank: Control = shop.view.widgets[shop.view.find_path("Button_Top_Bank/Normal")]
	check(strip.get_global_rect().end.x <= bank.get_global_rect().position.x, tag + " balances leave bank icon clear")
	strip.set_amounts(123456, 1234567890, 987654321)
	await settle()
	for kind in ["Obsidian", "Gold", "Crystal"]:
		var cell: HBoxContainer = strip.get_node(kind)
		var icon: Control = cell.get_node("Icon")
		var label: Label = cell.get_node("Value")
		check(label.get_global_rect().position.x >= icon.get_global_rect().end.x + 8 * strip.get_global_transform().get_scale().x, tag + " " + kind + " icon/value gap")
		check(cell.get_global_rect().grow(0.01).encloses(label.get_global_rect()), tag + " " + kind + " value stays in cell")
	shop.refresh_top()

func _init() -> void:
	await process_frame
	var profile = root.get_node("Profile")
	var avatar_before: String = profile.avatar
	var equip_before: Array = profile.equip.duplicate()
	profile.avatar = "epuip_018"; profile.equip[0] = "weapon_001"
	var msaa_before: int = root.msaa_3d
	# Lavapipe supports 1x/4x, not 2x: use a supported non-default quality for pixel checks.
	root.msaa_3d = Viewport.MSAA_4X
	var args := OS.get_cmdline_user_args()
	var output: String = args[0] if args.size() > 0 else ""
	if args.size() > 1:
		TranslationServer.set_locale(args[1])
		# Test the real locale path AND an explicitly RTL host (embedded editor).
		var translation := Translation.new()
		translation.locale = args[1]
		TranslationServer.add_translation(translation)
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
		print("TEST LOCALE ", TranslationServer.get_locale(), " root RTL ", root.is_layout_rtl())
	var shop_scene := load("res://game/ui/screens/shop.tscn") as PackedScene
	for dimensions in [Vector2i(1536, 709), Vector2i(2772, 1280), Vector2i(1280, 720)]:
		root.size = dimensions
		var shop = shop_scene.instantiate()
		root.add_child(shop)
		await settle()
		check(root.size == dimensions, "window_%d requested dimensions are exercised" % dimensions.x)
		await verify_shop(shop, root, "window_%d" % dimensions.x, output)
		shop.queue_free()
		await process_frame
	# A SubViewport inside an offset, stretched container reproduces editor embedding.
	var holder := SubViewportContainer.new()
	holder.position = Vector2(84, 87)
	holder.size = Vector2(1100, 550)
	holder.stretch = true
	root.add_child(holder)
	var vp := SubViewport.new()
	vp.size = Vector2i(1100, 550)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	holder.add_child(vp)
	var embedded = shop_scene.instantiate()
	vp.add_child(embedded)
	await settle()
	await verify_shop(embedded, vp, "embedded", output)
	# This used to invalidate screen-relative uniforms; local clipping must be unchanged.
	vp.canvas_transform = Transform2D(Vector2(0.85, 0), Vector2(0, 0.85), Vector2(30, 20))
	await settle()
	await verify_shop(embedded, vp, "canvas_offset", output)
	holder.queue_free()
	await process_frame
	profile.avatar = avatar_before; profile.equip = equip_before
	root.msaa_3d = msaa_before
	print("SHOP RENDER G4.6: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
