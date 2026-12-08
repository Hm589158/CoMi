extends SceneTree
## Reproduce startup RTL and verify runtime locale/host switches preserve pixels.
var failures := 0
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1
func settle() -> void:
	for i in 5: await process_frame
	await RenderingServer.frame_post_draw
func set_language(locale: String) -> void:
	var translation := Translation.new()
	translation.locale = locale
	translation.add_message("_QA_ONLY", "_QA_ONLY")
	TranslationServer.add_translation(translation)
	TranslationServer.set_locale(locale)
func changed_pixels(a: Image, b: Image, excluded := Rect2()) -> int:
	var changed := 0
	for y in range(0, a.get_height(), 3):
		for x in range(0, a.get_width(), 3):
			if excluded.has_point(Vector2(x, y)): continue
			var p := a.get_pixel(x, y); var q := b.get_pixel(x, y)
			if absf(p.r-q.r)+absf(p.g-q.g)+absf(p.b-q.b) > 0.05: changed += 1
	return changed
func _init() -> void:
	await process_frame
	root.get_node("Profile").reset()
	root.size = Vector2i(1536, 709)
	set_language("en")
	root.set_layout_direction(Window.LAYOUT_DIRECTION_LOCALE)
	var scene := load("res://game/ui/screens/shop.tscn") as PackedScene
	var shop = scene.instantiate()
	root.add_child(shop)
	await settle()
	var preview_holder: Control = shop.view.node(shop.view.find_path("PlayerShowUI/Panel/Texture - Icon"))
	var preview: Control = preview_holder.get_child(preview_holder.get_child_count() - 1)
	var preview_rect := preview.get_global_rect()
	var xf := root.get_final_transform()
	var excluded := Rect2(xf * preview_rect.position, xf.basis_xform(preview_rect.size)).grow(2.0)
	var menu_reference := root.get_texture().get_image()
	shop._show("weapon")
	await settle()
	var reference := root.get_texture().get_image()
	var count := 0
	for locale in ["ar", "he", "fa", "en"]:
		set_language(locale)
		root.set_layout_direction(Window.LAYOUT_DIRECTION_LOCALE)
		await settle()
		check(root.is_layout_rtl() == (locale != "en"), locale + " natural locale direction is exercised")
		check(changed_pixels(reference, root.get_texture().get_image()) == 0, locale + " runtime switch preserves complete weapon screen pixels")
		# New Controls start as orphans. They must be LTR before writing any offsets.
		shop.queue_free()
		await process_frame
		shop = scene.instantiate()
		root.add_child(shop)
		await settle()
		preview_holder = shop.view.node(shop.view.find_path("PlayerShowUI/Panel/Texture - Icon"))
		preview = preview_holder.get_child(preview_holder.get_child_count() - 1)
		check(preview.get_global_rect().is_equal_approx(preview_rect), locale + " character preview stays in its original frame")
		check(changed_pixels(menu_reference, root.get_texture().get_image(), excluded) == 0, locale + " menu art/text/currencies keep original pixels")
		shop._show("weapon")
		await settle()
		check(changed_pixels(reference, root.get_texture().get_image()) == 0, locale + " startup preserves complete weapon screen pixels")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
		await settle()
		check(changed_pixels(reference, root.get_texture().get_image()) == 0, locale + " forced RTL host preserves complete weapon screen pixels")
		count += 1
	shop.queue_free()
	await process_frame
	print("LOCALE RENDER G4.6: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
