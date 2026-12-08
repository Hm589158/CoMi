extends SceneTree
## Render the level at both ends of the XP bar in both shared front-end screens.
var failures := 0
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1
func settle() -> void:
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
func _init() -> void:
	await process_frame
	var profile = root.get_node("Profile")
	var old_level: int = profile.level
	var locale := TranslationServer.get_locale()
	var ar := Translation.new(); ar.locale = "ar"
	TranslationServer.add_translation(ar); TranslationServer.set_locale("ar")
	check(root.is_layout_rtl(), "Arabic RTL host")
	for screen_name in ["lobby", "shop"]:
		var screen = load("res://game/ui/screens/%s.gd" % screen_name).new()
		root.add_child(screen)
		var view = screen.view
		var label: Label = view.widgets[view.find_path("Label_Top_Level")]
		var badge: Control = view.widgets[view.find_path("Image_Top_BP")]
		var xp: Control = view.widgets[view.find_path("Slider_Top_Exp/Image_Top_BloodBG")]
		var fill: Control = view.widgets[view.find_path("Slider_Top_Exp/Image_Top_Blood")]
		for dimensions in [Vector2i(1280,720), Vector2i(2772,1280), Vector2i(2576,1189)]:
			root.size = dimensions
			await settle()
			for level in [1, 31]:
				profile.level = level; screen.refresh_top()
				for fraction in [0.0, 0.5, 1.0]:
					view.set_bar(view.find_path("Slider_Top_Exp/Image_Top_Blood"), fraction)
					await settle()
					var rect := label.get_global_rect()
					var tag := "%s %s Lv%d XP%.1f" % [screen_name,dimensions,level,fraction]
					check(not rect.intersects(xp.get_global_rect()) and not rect.intersects(badge.get_global_rect()), tag + " level fits between badge and XP")
					check(root.get_visible_rect().encloses(rect), tag + " stays onscreen")
					# G22: the fill grows from the background's left edge (a wide screen used to scale it
					# around its own shortened centre and push it right)
					var fr := fill.get_global_rect(); var br := xp.get_global_rect()
					if fraction > 0.0:
						check(absf(fr.position.x - br.position.x) < 1.5 and fr.end.x <= br.end.x + 1.5, tag + " XP fill starts on the bar's left edge (%s in %s)" % [fr, br])
					var on := root.get_texture().get_image()
					if dimensions.x == 2576 and fraction == 1.0 and not OS.get_cmdline_user_args().is_empty():
						on.save_png(OS.get_cmdline_user_args()[0].path_join("%s_level%d_2576_ar.png" % [screen_name,level]))
					label.visible = false; await settle()
					var off := root.get_texture().get_image()
					var xf := root.get_final_transform() * label.get_global_transform_with_canvas()
					var area := Rect2i(Rect2(xf * Vector2.ZERO, xf.basis_xform(label.size)).abs()).intersection(Rect2i(Vector2i.ZERO,on.get_size()))
					var changed := 0
					for y in range(area.position.y,area.end.y):
						for x in range(area.position.x,area.end.x):
							var a := on.get_pixel(x,y); var b := off.get_pixel(x,y)
							if absf(a.r-b.r)+absf(a.g-b.g)+absf(a.b-b.b)>0.2: changed += 1
					check(changed > 20, tag + " has visible text pixels (%d)" % changed)
					label.visible = true
		screen.queue_free(); await process_frame
	profile.level = old_level
	TranslationServer.set_locale(locale); TranslationServer.remove_translation(ar)
	print("TOP LEVEL RENDER: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL",failures])
	quit(1 if failures else 0)
