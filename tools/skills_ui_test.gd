extends SceneTree
# G7a real-input test (Arabic/RTL): shop SKILL card -> skill list -> unlock / buy / upgrade / equip,
# second skill slot unlock, then a match with both skills on the HUD and every skill object placed.
# Screenshots go to the folder given as a user arg ending in "/" (e.g. -- ar log/QA_G7/).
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

func yes() -> void:
	var p = popup()
	if p == null: print("  NO POPUP"); fails += 1; return
	await tap(p, "CommonPopPanel/Button_Yes")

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

func _init():
	await process_frame
	for a in OS.get_cmdline_user_args(): if a.ends_with("/"): out_dir = a
	if out_dir != "" and not out_dir.begins_with("/"): out_dir = ProjectSettings.globalize_path("res://" + out_dir)
	if out_dir != "": DirAccess.make_dir_recursive_absolute(out_dir)
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var prof = root.get_node("Profile"); var game = root.get_node("Game")
	prof.reset()
	prof.level = 8; prof.gold = 60000; prof.crystal = 500
	change_scene_to_file("res://game/ui/screens/shop.tscn")
	for i in 10: await process_frame
	var v = current_scene.view
	expect(v.node(v.find_path("Content_Normal/Skill2/Locked")).visible, "SKILL 2 card locked")
	await tap(v, "Content_Normal/Skill1/Unlocked/Button")
	expect(current_scene.state == "skill", "SKILL card -> skill list")
	expect(current_scene._list_items.size() == 6, "6 skills listed (%d)" % current_scene._list_items.size())
	expect(v.node(v.find_path("ShopSkill")).visible and not v.node(v.find_path("ShopMenu")).visible, "ShopSkill panel shown")
	await shot("skills_list.png")
	# Grenade (UnlockLevel 6 <= 8): buy for 5000 gold
	await tap_at(v._hit_rect(cell_of("3") + "/Button_Select").get_center())
	expect(current_scene.selected == "3", "tap Grenade cell selects it")
	var g0: int = prof.gold
	await tap(v, "ShopSkill/LeftGeneral/Button_Left_Buy/Button")
	await yes()
	expect(prof.has_skill("3") and prof.gold == g0 - 5000, "BUY Grenade for 5000 gold")
	expect(prof.skill_equip[0] == "3", "bought skill equipped in slot 1")
	await tap(v, "ShopSkill/LeftGeneral/Button_Left_Update/Button")
	await yes()
	expect(prof.skill_level("3") == 1, "UPGRADE Grenade to level 1")
	await shot("skills_grenade.png")
	# EM Force Field (UnlockLevel 11 > 8): UNLOCK early with 60 crystals
	await tap_at(v._hit_rect(cell_of("5") + "/Button_Locked_Select").get_center())
	expect(current_scene.selected == "5" and v.node(v.find_path("ShopSkill/LeftGeneral/Button_Left_Unlock")).visible, "locked skill shows UNLOCK")
	var c0: int = prof.crystal
	await tap(v, "ShopSkill/LeftGeneral/Button_Left_Unlock/Button")
	await yes()
	expect(prof.has_skill("5") and prof.crystal == c0 - 60, "UNLOCK EM Force Field for 60 crystals")
	# back to the menu, open slot 2 and equip the shield there
	await tap(v, "Button_Top_Back/Button")
	expect(current_scene.state == "menu", "Back -> shop menu")
	await tap(v, "Content_Normal/Skill2/Locked/Button")
	await yes()
	expect(prof.skill_slot2, "unlock skill slot 2 (49 crystals)")
	await tap(v, "Content_Normal/Skill2/Unlocked/Button")
	await tap_at(v._hit_rect(cell_of("5") + "/Button_Select").get_center())
	await tap(v, "ShopSkill/LeftGeneral/Button_Left_Equip/Button")
	expect(prof.skill_equip == ["3", "5"], "EQUIP EM Force Field in slot 2 (%s)" % [prof.skill_equip])
	await tap(v, "Button_Top_Back/Button")
	await shot("skills_menu.png")
	expect(v.node(v.find_path("Content_Normal/Skill2/Unlocked/Image_Shop_Icon")).visible, "menu shows the slot 2 skill icon")
	# ---- match with the HUD buttons and every placed object
	prof.skills["4"] = 0; prof.skills["7"] = 0; prof.skills["8"] = 0
	game.settings.map = "Map010_Net"; game.settings.mode = "Team Deathmatch"; game.settings.bots_per_team = 2
	game.settings.loadout = prof.loadout(); game.settings.weapon = game.settings.loadout[0]
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 40: await physics_frame
	var m = current_scene; var p = m.player
	for x in get_nodes_in_group("actors"):
		var c = x.get_node_or_null("Controller")
		if c and x != p: c.set_physics_process(false)
		x.invuln = 999.0
	var hud = m.hud
	expect(hud.view.nodes[hud.view.find_path("SkillMainRoot/Button_Hud_Skill_1")].visible, "HUD skill button 1")
	# tap the HUD skill button 2 (touch path) -> EM force field
	var b2: Control = hud.view.nodes[hud.view.find_path("SkillMainRoot/Button_Hud_Skill_2")]
	var tp := InputEventScreenTouch.new(); tp.index = 3; tp.pressed = true; tp.position = b2.get_node("_hit").get_global_rect().get_center()
	var was_touch: bool = hud._touch
	hud._touch = true
	hud._input(tp)
	tp = tp.duplicate(); tp.pressed = false; hud._input(tp)
	for i in 4: await physics_frame
	hud._touch = was_touch
	expect(is_instance_valid(p.skills.shield), "tapping HUD skill 2 raises the EM force field")
	# place a turret, portal pair and medical station around the player for the screenshot
	p.skills.setup(p, [["4", 0], ["8", 0]])
	p.skills.use(0)
	p.aim_yaw += PI * 0.5
	for i in 20: await physics_frame
	p.skills.use(1)
	p.skills.setup(p, [["7", 0], ["5", 0]])
	p.aim_yaw -= PI
	p.skills.use(0)
	await create_timer(0.2).timeout
	p.skills.use(0)
	p.aim_yaw += PI * 0.5
	var cam := Camera3D.new(); m.add_child(cam)
	cam.global_position = p.global_position + Vector3(0, 7, 9).rotated(Vector3.UP, p.aim_yaw)
	cam.look_at(p.global_position + Vector3.UP)
	cam.current = true
	for i in 30: await physics_frame
	await shot("skills_objects.png")
	cam.current = false
	p.get_node("Controller").cam.current = true
	p.skills.setup(p, [["3", 1], ["5", 0]])
	p.skills.use(0)
	for i in 20: await physics_frame
	await shot("skills_hud.png")
	prof.reset()
	game.settings.mode = "Team Deathmatch"; game.settings.map = "Map010_Net"; game.save_profile()
	print("SKILLS UI TEST: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
