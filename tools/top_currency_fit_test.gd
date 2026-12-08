extends SceneTree
## Issue #26: the balances, the level and the bank "+" never overlap on narrow (4:3), 16:9 and wide
## phones, after the first layout and after a resize, with ordinary and large balances.
var failures := 0
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func settle() -> void:
	for i in 4: await process_frame

## On-screen rect of the glyphs (a Label's box can be wider than its text).
func glyph_rect(l: Label) -> Rect2:
	var font := l.get_theme_font("font")
	var fs := l.get_theme_font_size("font_size")
	var w := font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var x := 0.0
	if l.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER: x = (l.size.x - w) * 0.5
	elif l.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT: x = l.size.x - w
	var xf := l.get_global_transform()
	return Rect2(xf * Vector2(x, 0), xf.basis_xform(Vector2(w, l.size.y))).abs()

func _init() -> void:
	await process_frame
	var profile = root.get_node("Profile")
	var saved := [profile.obsidian, profile.gold, profile.crystal, profile.level]
	for screen_name in ["shop", "lobby"]:
		for first in [Vector2i(1280, 960), Vector2i(2576, 1189)]:
			root.size = first   # the first layout happens at this size, later ones after a resize
			var screen = load("res://game/ui/screens/%s.gd" % screen_name).new()
			root.add_child(screen)
			var view = screen.view
			var bank: Control = view.widgets[view.find_path("Button_Top_Bank/Normal")]
			var badge: Control = view.widgets[view.find_path("Image_Top_BP")]
			var xp: Control = view.widgets[view.find_path("Slider_Top_Exp/Image_Top_BloodBG")]
			var level: Label = view.widgets[view.find_path("Label_Top_Level")]
			for dims in [first, Vector2i(1280, 960), Vector2i(1280, 720), Vector2i(2576, 1189)]:
				root.size = dims
				await settle()
				for amounts in [[0, 1000, 50], [999999, 99999999, 999999]]:
					profile.obsidian = amounts[0]; profile.gold = amounts[1]; profile.crystal = amounts[2]; profile.level = 31
					screen.refresh_top()
					await settle()
					var tag := "%s first=%s now=%s %s" % [screen_name, first, dims, amounts]
					var vis: Rect2 = root.get_visible_rect()
					var rects := []
					for kind in ["Obsidian", "Gold", "Crystal"]:
						var r := glyph_rect(screen.currency_strip.get_node(kind + "/Value")).grow(-0.5)   # touching is not overlapping
						var icon: Control = screen.currency_strip.get_node(kind + "/Icon")
						rects.append(r); rects.append(icon.get_global_rect())
					var clear := true
					for i in rects.size():
						var r: Rect2 = rects[i]
						if r.intersects(bank.get_global_rect()): clear = false; print("  #%d %s hits bank %s" % [i, r, bank.get_global_rect()])
						if r.intersects(xp.get_global_rect()): clear = false; print("  #%d %s hits XP %s" % [i, r, xp.get_global_rect()])
						if not vis.encloses(r): clear = false; print("  #%d %s offscreen" % [i, r])
						for j in range(i + 1, rects.size()):
							if r.intersects(rects[j]): clear = false; print("  #%d %s hits #%d %s" % [i, r, j, rects[j]])
					check(clear, tag + " balances clear of the bank, the XP strip and each other")
					var lr := glyph_rect(level)
					check(not lr.intersects(badge.get_global_rect()) and not lr.intersects(xp.get_global_rect()), tag + " level clear of badge and XP")
					check(is_equal_approx(view.canvas.scale.x, view.canvas.scale.y) and view.vw >= NGUIView.FRAME_W - 0.5, tag + " uniform scale, full design width")
			screen.queue_free()
			await process_frame
	# The match HUD keeps the 720 design height on 4:3: only front-end screens fit the 1136 width.
	root.size = Vector2i(1280, 960)
	var hud_view := NGUIView.new()
	root.add_child(hud_view)
	hud_view.load_json("res://game/ui/ngui/HudPopPanel.json", "", [])
	await settle()
	check(is_equal_approx(hud_view.canvas.scale.x, root.get_visible_rect().size.y / 720.0) and is_equal_approx(hud_view.vh, 720.0), "4:3 match HUD keeps the 720 height (scale %.3f)" % hud_view.canvas.scale.x)
	# KOH / bomb coins: UIAnchor side Right of their score bar (the container is the bar's GameObject)
	for side in ["Blue", "Red"]:
		var bar: Rect2 = hud_view.widgets[hud_view.find_path("Slider_Hud_Score_%s/Image_Hud_LeftScore" % side)].get_global_rect()
		var coin: Rect2 = hud_view.widgets[hud_view.find_path("Slider_Hud_Score_%s/Image_%s_Coin" % [side, side])].get_global_rect()
		var c := coin.get_center()
		check(absf(c.x - bar.end.x) < 2.0 and absf(c.y - bar.get_center().y) < 2.0,
			"%s KOH coin sits on its score bar's right end (coin %s, bar %s)" % [side, c, bar])
	hud_view.queue_free()
	await process_frame
	profile.obsidian = saved[0]; profile.gold = saved[1]; profile.crystal = saved[2]; profile.level = saved[3]
	print("TOP CURRENCY FIT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
