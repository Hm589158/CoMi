extends SceneTree
# Real input test: injects mouse press/release at the on-screen centre of NGUI buttons
# (the same path as a finger on Android with emulate_mouse_from_touch).
var fails := 0

func tap_at(canvas_pos: Vector2) -> void:
	# real events arrive in window pixels; convert from canvas (stretched) coordinates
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

func expect(cond: bool, what: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + what)
	if not cond: fails += 1

func screen() -> Node: return current_scene

func _init():
	await process_frame
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var prof = root.get_node("Profile")
	prof.reset()
	change_scene_to_file("res://game/ui/screens/title.tscn")
	for i in 10: await process_frame
	print("view size ", screen().view.size, " viewport ", root.get_visible_rect().size)
	expect(screen().view.size == root.get_visible_rect().size, "NGUI view covers the screen (not 0x0)")
	await tap_at(root.get_visible_rect().size * 0.5)
	for i in 10: await process_frame
	expect(screen().name == "lobby", "title tap -> lobby")
	# popup OK must work (Image_Block used to swallow it)
	await tap(screen().view, "Button_Guild")
	var pop = screen().get_children().filter(func(c): return c is NPopup)
	expect(pop.size() == 1, "offline popup opens")
	if pop.size() == 1:
		await tap(pop[0], "CommonPopPanel/Button_OK")
		expect(screen().get_children().filter(func(c): return c is NPopup and not c.is_queued_for_deletion()).size() == 0, "popup OK closes it")
	await tap(screen().view, "Button_Mode")
	expect(screen().view.node(screen().view.find_path("SubMap")).visible, "START GAME -> mode select")
	await tap(screen().view, "Button_Top_Back/Button")
	expect(screen().view.node(screen().view.find_path("MainMap")).visible, "Back -> main lobby")
	await tap(screen().view, "Button_Mode")
	await tap(screen().view, "Button_DeathMatch")
	expect(screen().view.node(screen().view.find_path("MapPopPanel")).visible, "Team Deathmatch -> map popup")
	await tap(screen().view, "MapPopPanel/Bottom_Task/Button_Cancel")
	expect(not screen().view.node(screen().view.find_path("MapPopPanel")).visible, "map popup Cancel")
	await tap(screen().view, "Button_DeathMatch")
	await tap(screen().view, "MapPopPanel/Bottom_Task/Button_OK")
	for i in 6: await process_frame
	# A threaded scene change can leave current_scene null until the frame ends.
	if current_scene == null: await scene_changed
	expect(screen().name in ["room", "loading", "Match"], "map popup Start -> room (got %s)" % screen().name)
	# shop
	change_scene_to_file("res://game/ui/screens/shop.tscn")
	for i in 10: await process_frame
	await tap(screen().view, "Content_Normal/Weapon2/Locked/Button")
	pop = screen().get_children().filter(func(c): return c is NPopup)
	expect(pop.size() == 1, "locked slot -> popup")
	if pop.size() == 1: await tap(pop[0], "CommonPopPanel/Button_OK")
	# G14b: the HW-45 opens at level 2 for gold
	prof.level = prof.unlock_level("weapon_003"); prof.gold = prof.price("weapon_003", 0)[0] + 500
	prof.changed.emit()
	await tap(screen().view, "Content_Normal/Weapon1/Unlocked/Button")
	expect(screen().state == "weapon", "WEAPON card -> weapon list")
	expect(screen()._list_items.size() == 16, "weapon list filled (%d items)" % screen()._list_items.size())
	var cell := ""
	for c in screen()._list_items:
		if screen()._list_items[c] == "weapon_003": cell = c
	var r: Rect2 = screen().view._hit_rect(cell + "/Button_Select")
	await tap_at(r.get_center())
	expect(screen().selected == "weapon_003", "tap weapon cell selects it (got %s)" % screen().selected)
	await tap(screen().view, "ShopWeapon/LeftGeneral/Button_Left_Buy/Button")
	pop = screen().get_children().filter(func(c): return c is NPopup)
	expect(pop.size() == 1, "BUY -> confirm popup")
	if pop.size() == 1: await tap(pop[0], "CommonPopPanel/Button_Yes")
	expect(prof.owned("weapon_003") and prof.gold == 500, "confirm YES buys weapon (gold %d)" % prof.gold)
	await tap(screen().view, "ShopWeapon/LeftGeneral/Button_Left_Equip/Button")
	expect(prof.equip[0] == "weapon_003", "weapon equip button works")
	await tap(screen().view, "Button_Top_Back/Button")
	expect(screen().state == "menu", "Back -> shop menu")
	# Unlock a first-row armor in this isolated test profile, then use real input.
	prof.level = 7; prof.gold = 10000
	prof.changed.emit()
	await tap(screen().view, "Content_Normal/Avatar/Unlocked/Button")
	expect(screen().state == "avatar", "ARMOR card -> armor list")
	for c in screen()._list_items:
		if screen()._list_items[c] == "epuip_003": cell = c
	await tap_at(screen().view._hit_rect(cell + "/Button_Select").get_center())
	expect(screen().selected == "epuip_003", "tap armor cell selects it")
	var price_label: Label = screen().view.widgets[cell + "/Button_Select/PriceCenter/Label_Price"]
	var armor_price: int = prof.price("epuip_003", 0)[0]
	expect(price_label.text == str(armor_price), "armor purchase price displayed (%s)" % price_label.text)
	await tap(screen().view, "ShopAvatar/LeftGeneral/Button_Left_Buy/Button")
	pop = screen().get_children().filter(func(c): return c is NPopup)
	expect(pop.size() == 1, "armor BUY -> confirm popup")
	if pop.size() == 1: await tap(pop[0], "CommonPopPanel/Button_Yes")
	expect(prof.owned("epuip_003") and prof.gold == 10000 - armor_price, "armor purchase deducts displayed price")
	await tap(screen().view, "ShopAvatar/LeftGeneral/Button_Left_Equip/Button")
	expect(prof.avatar == "epuip_003", "armor equip button works")
	await tap(screen().view, "Button_Top_Back/Button")
	expect(screen().state == "menu", "armor Back -> shop menu")
	await tap(screen().view, "Button_Top_Back/Button")
	for i in 8: await process_frame
	expect(screen().name == "lobby", "Back -> lobby")
	prof.reset()
	print("INPUT TEST: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
