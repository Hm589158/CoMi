extends SceneTree
# G7b real-input test (Arabic/RTL): shop TALENT card -> tree (learn, locked row, +1 POINT, RESET)
# and EVOLVE card -> unlock early / upgrade with gold. Screenshots to the "…/" user arg.
var fails := 0
var out_dir := ""

func tap_at(canvas_pos: Vector2) -> void:
	var pos: Vector2 = root.get_final_transform() * canvas_pos
	var d := InputEventMouseButton.new()
	d.button_index = MOUSE_BUTTON_LEFT; d.pressed = true; d.position = pos; d.global_position = pos
	Input.parse_input_event(d)
	await process_frame
	var u := d.duplicate(); u.pressed = false
	Input.parse_input_event(u)
	for i in 6: await process_frame

func tap(view, suffix: String) -> bool:
	var p: String = view.find_path(suffix)
	if p == "": print("  MISSING ", suffix); fails += 1; return false
	var r: Rect2 = view._hit_rect(p)
	if r.size == Vector2.ZERO: print("  NO HIT AREA ", suffix); fails += 1; return false
	await tap_at(r.get_center())
	return true

func popup():
	var l = current_scene.get_children().filter(func(c): return c is NPopup and not c.is_queued_for_deletion())
	return l[0] if l.size() > 0 else null

func answer(yes_button: bool) -> void:
	var p = popup()
	if p == null: print("  NO POPUP"); fails += 1; return
	if p.nodes[p.find_path("CommonPopPanel/Button_OK")].visible: await tap(p, "CommonPopPanel/Button_OK")
	else: await tap(p, "CommonPopPanel/Button_Yes" if yes_button else "CommonPopPanel/Button_No")

func expect(c: bool, w: String) -> void:
	print(("  ok   " if c else "  FAIL ") + w)
	if not c: fails += 1

func shot(name: String) -> void:
	if out_dir == "": return
	await process_frame
	root.get_texture().get_image().save_png(out_dir + name)
	print("  shot ", name)

func cell_of(id: String) -> String:
	for c in current_scene._list_items:
		if current_scene._list_items[c] == id: return c
	return ""

func tap_cell(id: String) -> void:
	await tap_at(current_scene.view._hit_rect(cell_of(id) + "/Button_Select").get_center())

func _init():
	await process_frame
	for a in OS.get_cmdline_user_args(): if a.ends_with("/"): out_dir = a
	if out_dir != "" and not out_dir.begins_with("/"): out_dir = ProjectSettings.globalize_path("res://" + out_dir)
	if out_dir != "": DirAccess.make_dir_recursive_absolute(out_dir)
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var prof = root.get_node("Profile")
	prof.reset()
	change_scene_to_file("res://game/ui/screens/shop.tscn")
	for i in 10: await process_frame
	var v = current_scene.view
	expect(v.node(v.find_path("Content_Normal/Talent/Locked")).visible, "TALENT card locked at Lv 1 (opens at Lv 2)")
	prof.level = 8; prof.crystal = 200; prof.gold = 50000
	current_scene._show("menu")
	await process_frame
	expect(v.node(v.find_path("Content_Normal/Talent/Unlocked")).visible and v.node(v.find_path("Content_Normal/Evolve/Unlocked")).visible, "TALENT and EVOLVE open at Lv 8")
	await tap(v, "Content_Normal/Talent/Unlocked/Button")
	expect(current_scene.state == "talent" and v.node(v.find_path("ShopTalent")).visible, "TALENT card -> talent tree")
	expect(current_scene._list_items.size() == 12, "12 talents (%d)" % current_scene._list_items.size())
	expect(v.widgets[v.find_path("ShopTalent/Misc/Label_Right_Point")].text == "Remaining Points: 7", "7 remaining points at Lv 8")
	await shot("talents_tree.png")
	await tap_cell("101")
	for i in 5: await tap(v, "ShopTalent/LeftGeneral/Button_Left_Update/Button")
	expect(prof.talent_level("101") == 5, "UPGRADE Shields Up 5 times")
	expect(v.widgets[cell_of("101") + "/Label_Innate_Desc"].text == "5/5", "card shows 5/5")
	await tap_cell("301")
	expect(not v.node(v.find_path("ShopTalent/LeftGeneral/Button_Left_Update")).visible, "row 3 locked (needs 10 points)")
	await tap_cell("202")
	await tap(v, "ShopTalent/LeftGeneral/Button_Left_Update/Button")
	expect(prof.talent_level("202") == 1, "row 2 open after 5 points: Deathblow 1")
	var c0: int = prof.crystal
	await tap(v, "ShopTalent/Misc/Button_Right_BuyPoint/Button")
	await answer(true)
	expect(prof.bought_talent_points == 1 and prof.crystal == c0 - 10, "+1 POINT for 10 crystals")
	expect(v.widgets[v.find_path("ShopTalent/Misc/Label_Right_ExternPoint")].text == "Extern Points: [1/8]", "Extern Points [1/8]")
	await shot("talents_learned.png")
	await tap(v, "ShopTalent/Misc/Button_Right_Reset/Button")
	await answer(true)
	expect(prof.talent_points_spent() == 0 and prof.talent_points_left() == 8, "RESET returns every point")
	await tap(v, "Button_Top_Back/Button")
	await tap(v, "Content_Normal/Evolve/Unlocked/Button")
	expect(current_scene.state == "evolve" and current_scene._list_items.size() == 4, "EVOLVE card -> 4 evolve items")
	expect(not v.node(v.find_path("ShopTalent/Misc")).visible, "no talent points on the evolve page")
	await tap_cell("1001")
	var g0: int = prof.gold
	var ev_price: int = prof.evolve_price("1001")
	await tap(v, "ShopTalent/LeftGeneral/Button_Left_Update/Button")
	await answer(true)
	expect(prof.talent_level("1001") == 1 and prof.gold == g0 - ev_price, "Death-Resistant level 1 for %d gold" % ev_price)
	await tap_cell("1003")
	expect(v.node(v.find_path("ShopTalent/LeftGeneral/Button_Left_Unlock")).visible, "Piercing Rounds locked (Lv 15) shows UNLOCK")
	c0 = prof.crystal
	await tap(v, "ShopTalent/LeftGeneral/Button_Left_Unlock/Button")
	await answer(true)
	expect(prof.evolve.has("1003") and prof.crystal == c0 - 100, "UNLOCK Piercing Rounds for 100 crystals")
	await shot("evolve.png")
	prof.reset()
	print("TALENTS UI TEST: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
