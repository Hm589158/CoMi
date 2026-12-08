extends SceneTree
# G7c-1 real-input test (Arabic/RTL): shop hero tabs -> CHARACTER list (buy, upgrade avatar/weapon,
# equip, hero set skill, unlock set 2) -> lobby Select_Equip -> match as the hero. Screenshots to the "…/" user arg.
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

func vis(v, suffix: String) -> bool:
	var p: String = v.find_path(suffix)
	return p != "" and v.node(p).is_visible_in_tree()

func _init():
	await process_frame
	for a in OS.get_cmdline_user_args(): if a.ends_with("/"): out_dir = a
	if out_dir != "" and not out_dir.begins_with("/"): out_dir = ProjectSettings.globalize_path("res://" + out_dir)
	if out_dir != "": DirAccess.make_dir_recursive_absolute(out_dir)
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var prof = root.get_node("Profile")
	var game = root.get_node("Game")
	prof.reset()
	change_scene_to_file("res://game/ui/screens/shop.tscn")
	for i in 10: await process_frame
	var v = current_scene.view
	expect(vis(v, "ButtonSelect_Profession1/Lock") and vis(v, "ButtonSelect_Profession2/Lock"), "hero tabs locked at Lv 1")
	await tap(v, "ShopMenu/ButtonSelect_Profession1")
	await answer(true)
	expect(current_scene.tab == 0, "locked hero tab -> message, stays on Soldier")
	prof.level = 8; prof.crystal = 1000; prof.gold = 100000; prof.skills["3"] = 1
	current_scene._show("menu")
	await process_frame
	expect(vis(v, "ButtonSelect_Profession1/Own") and vis(v, "ButtonSelect_Profession2/Unlock"), "Lv 8: hero set 1 open, set 2 for crystals")
	await tap(v, "ShopMenu/ButtonSelect_Profession1")
	expect(current_scene.tab == 1 and vis(v, "Content_Profession1/Profession") and not vis(v, "Content_Normal/Weapon1"), "tab Hero 1 -> CHARACTER / SKILL / TALENT / EVOLVE cards")
	await tap(v, "Content_Profession1/Profession/Unlocked/Button")
	expect(current_scene.state == "profession" and current_scene._list_items.size() == 10, "CHARACTER -> 10 heroes")
	await tap_cell("1")
	expect(vis(v, "ShopProfession/LeftGeneral/Button_Left_Buy"), "Guardian X-78 shows BUY")
	await shot("heroes_list.png")
	var c0: int = prof.crystal
	await tap(v, "ShopProfession/LeftGeneral/Button_Left_Buy/Button")
	await answer(true)
	expect(prof.has_profession("1") and prof.crystal == c0 - 150, "BUY Guardian X-78 for 150 crystals")
	expect(prof.hero_sets[0].prof == "1", "first hero goes into the empty set")
	var g0: int = prof.gold
	var up_gold: int = prof.prof_upgrade_price("1", "a")[0]
	await tap(v, "ShopProfession/LeftGeneral/Button_Left_Update/Button")
	await answer(true)
	expect(prof.professions["1"].a == 1 and prof.gold == g0 - up_gold and up_gold == 3000, "UPGRADE armour to level 1 for %d gold (G14d: 60 %% of 5000)" % up_gold)
	await tap(v, "ShopProfession/LeftGeneral/IconButton_Weapon")
	expect(current_scene.prof_part == "w", "tap weapon icon -> weapon page")
	await tap(v, "ShopProfession/LeftGeneral/Button_Left_Update/Button")
	await answer(true)
	expect(prof.professions["1"].w == 1, "UPGRADE Defender L-1 to level 1")
	await shot("heroes_bought.png")
	await tap(v, "Button_Top_Back/Button")
	await tap(v, "Content_Profession1/Skill1/Unlocked/Button")
	expect(current_scene.state == "skill", "hero SKILL card -> skill list")
	await tap_cell("3")
	await tap(v, "ShopSkill/LeftGeneral/Button_Left_Equip/Button")
	expect(prof.hero_sets[0].skill == "3" and prof.skill_equip[0] != "3", "EQUIP grenade in hero set 1 only")
	await tap(v, "Button_Top_Back/Button")
	await for_frames(10)
	await shot("heroes_menu.png")
	c0 = prof.crystal
	await tap(v, "ShopMenu/ButtonSelect_Profession2")
	await answer(true)
	expect(prof.hero_set2 and prof.crystal == c0 - 150, "unlock hero set 2 for 150 crystals")
	await tap(v, "ShopMenu/ButtonSelect_Profession2")
	expect(current_scene.tab == 2 and vis(v, "Content_Profession2/Profession/Unlocked/Label_Shop_EMPTY"), "set 2 open and empty")
	await tap(v, "Button_Top_Back/Button")
	for i in 10: await process_frame
	expect(current_scene.name == "Lobby" or current_scene.scene_file_path.ends_with("lobby.tscn"), "BACK -> lobby")
	v = current_scene.view
	await tap(v, "Button_Mode")
	expect(vis(v, "SelectGroup/Button_Equip2") and vis(v, "Button_Equip2/Image") and vis(v, "Button_Equip1/press"), "Select_Equip: soldier selected, hero 1 shown")
	await tap(v, "SelectGroup/Button_Equip3")
	await answer(true)
	expect(prof.battle_set == 0, "empty hero set 2 cannot be chosen")
	await tap(v, "SelectGroup/Button_Equip2")
	expect(prof.battle_set == 1 and vis(v, "Button_Equip2/press"), "choose hero set 1")
	await shot("heroes_lobby.png")
	await tap(v, "SubMap/Button_DeathMatch")
	await tap(v, "MapPopPanel/Bottom_Task/Button_OK")
	var t := 0
	while (current_scene == null or current_scene.name != "Match") and t < 900:
		await process_frame; t += 1
	expect(current_scene and current_scene.name == "Match", "Start -> match")
	if current_scene and current_scene.name == "Match":
		for i in 60: await physics_frame
		var p = current_scene.player
		expect(p.avatar_id == "prof_1" and p.weapon.id == "weapon_017" and p.weapons.size() == 1, "playing as Guardian X-78 with Defender L-1")
		expect(p.skills.slots.size() == 1 and p.skills.slots[0].type == "3", "hero set skill on the HUD")
		await create_timer(1.0).timeout
		await shot("heroes_match.png")
	prof.reset()
	game.settings.mode = "Team Deathmatch"; game.settings.map = "Map010_Net"
	game.settings.avatar = prof.avatar; game.settings.loadout = prof.loadout(); game.settings.weapon = prof.loadout()[0]; game.settings.secondary = ""
	game.save_profile()
	print("HEROES UI TEST: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)

func for_frames(n: int) -> void:
	for i in n: await process_frame
