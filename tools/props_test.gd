extends SceneTree
## G9a accessories (PropsConfig / Props.MountProps / ItemUI): profile rules, every prop mounted on its
## bone, avatar exceptions, flat HP / shield in a match, and the shop ITEM panel with real taps.
##   godot --headless --path . --script tools/props_test.gd
##   (Vulkan: ... --script tools/props_test.gd -- ar log/QA_PROPS/ for screenshots)
var fails := 0
var out_dir := ""

func expect(c: bool, w: String) -> void:
	print(("PASS " if c else "FAIL ") + w)
	if not c: fails += 1

func shot(name: String) -> void:
	if out_dir == "" or DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir + name)
	print("shot ", name)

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

func answer_yes() -> void:
	var p = popup()
	if p == null: print("  NO POPUP"); fails += 1; return
	if p.nodes[p.find_path("CommonPopPanel/Button_OK")].visible: await tap(p, "CommonPopPanel/Button_OK")
	else: await tap(p, "CommonPopPanel/Button_Yes")

func cell_of(id: String) -> String:
	for c in current_scene._list_items:
		if current_scene._list_items[c] == id: return c
	return ""

## Real mouse-wheel input on the item list until the cell is inside its clip, then tap it.
func tap_cell(id: String) -> void:
	var v = current_scene.view
	var cell: String = cell_of(id) + "/Button_Select"
	var list: String = v.find_path("ShopItem/ScrollList")
	var clip: Rect2 = v.scrolls[list].clip.get_global_rect().abs()
	for i in 30:
		var cy: float = v._hit_rect(cell).get_center().y
		if cy > clip.position.y + 60 and cy < clip.end.y - 60: break
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_WHEEL_DOWN if cy > clip.end.y - 60 else MOUSE_BUTTON_WHEEL_UP
		e.pressed = true; e.position = root.get_final_transform() * clip.get_center(); e.global_position = e.position
		Input.parse_input_event(e)
		await process_frame
	await tap_at(v._hit_rect(cell).get_center())

func vis(v, suffix: String) -> bool:
	var p: String = v.find_path(suffix)
	return p != "" and v.node(p).is_visible_in_tree()

func _init() -> void:
	await process_frame
	for a in OS.get_cmdline_user_args(): if a.ends_with("/"): out_dir = a
	if out_dir != "" and not out_dir.begins_with("/"): out_dir = ProjectSettings.globalize_path("res://" + out_dir)
	if out_dir != "": DirAccess.make_dir_recursive_absolute(out_dir)
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var prof = root.get_node("Profile")
	var game = root.get_node("Game")
	# keep the real saved profile: the test resets it, and puts it back byte for byte at the end
	var had_save := FileAccess.file_exists(prof.PATH)
	var save_bytes: PackedByteArray = FileAccess.get_file_as_bytes(prof.PATH) if had_save else PackedByteArray()
	var saved := {}
	for k in ["map", "mode", "bots_per_team", "kill_limit", "loadout", "weapon", "secondary", "avatar"]: saved[k] = game.settings.get(k)
	var props_cls = load("res://game/core/props.gd")

	# ---------------------------------------------------------------- data and profile rules
	expect(DB.PROPS.size() == 48, "PropsConfig: 48 accessories (%d)" % DB.PROPS.size())
	prof.reset()
	prof.crystal = 2000; prof.gold = 50000
	expect(prof.prop_price("1") == [0, 149, 0], "Flame Mask costs 149 crystals")
	expect(prof.prop_price("48") == [20000, 0, 0], "JingJu wing costs 20000 gold")
	expect(prof.prop_price("24") == [0, 0, 150], "Death Mask: 150 obsidian, paid in obsidian since G14c")
	expect(prof.prop_price("33") == [prof.PROP_FALLBACK_GOLD, 0, 0] and prof.prop_price("46") == [0, 299, 0] and prof.prop_price("5") == [0, 199, 0], "gift accessories: head/body for gold (G14d), pets and wings for crystals")
	expect(prof.buy_prop("33") == "" and prof.gold == 50000 - prof.PROP_FALLBACK_GOLD and prof.has_prop("33"), "buy Clown Helmet")
	expect(prof.buy_prop("33") != "", "cannot buy twice")
	for t in ["34", "35", "1", "4", "23", "41"]: prof.buy_prop(t)
	prof.equip_prop("33", 0); prof.equip_prop("34", 0)
	prof.equip_prop("35", 0)
	expect(not prof.prop_equipped("33", 0) and prof.prop_equipped("35", 0) and prof.prop_equipped("34", 0), "one head per set: Devil Helmet replaces Clown Helmet, the bag stays")
	prof.equip_prop("1", 0); prof.equip_prop("4", 0)
	expect(prof.prop_equipped("1", 0) and prof.prop_equipped("4", 0), "misc accessories stack")
	prof.equip_prop("23", 0); prof.equip_prop("41", 0)
	expect(prof.prop_equipped("41", 0) and not prof.prop_equipped("23", 0), "one pet per set")
	prof.equip_prop("33", 1)
	expect(prof.prop_equipped("33", 1) and not prof.prop_equipped("33", 0), "each set has its own accessories")
	prof.unequip_prop("4", 0)
	expect(not prof.prop_equipped("4", 0), "unequip")
	prof.equip_prop("2", 0)
	expect(not prof.prop_equipped("2", 0), "an accessory not owned cannot be equipped")
	prof.save_data(); var saved_set: Array = prof.prop_sets[0].duplicate()
	prof.props = {}; prof.prop_sets = [[], [], []]
	prof.load_data()
	expect(prof.prop_sets[0] == saved_set and prof.has_prop("35"), "accessories are saved")

	# ---------------------------------------------------------------- mounting (Props.MountProps)
	var holder := Node3D.new()
	root.add_child(holder)
	var all_ok := true
	for t in DB.PROPS:
		var m: Dictionary = props_cls.mount_info(t, "Role02")
		if m.is_empty() or not ResourceLoader.exists("res://Assets/Resources/%s.prefab.scn" % m.scene):
			all_ok = false; print("  no mount for ", t)
	expect(all_ok, "every accessory has a mount and an imported prefab on the default armour")
	var rig = Rig.new()
	holder.add_child(rig)
	rig.setup("Role02")
	rig.mount_props(DB.PROPS.keys())
	expect(rig.props.size() == 48, "Rig mounts all 48 accessories (%d)" % rig.props.size())
	var sk: Skeleton3D = rig.skeleton
	var ly = rig.props["1"]
	expect(ly.get_parent() is BoneAttachment3D and ly.get_parent().bone_name == "Bip01 HeadNub", "Flame Mask sits on Bip01 HeadNub")
	expect(rig.props["34"].get_parent().bone_name == "Bip01 Spine1", "Clown Bag sits on Bip01 Spine1")
	expect(rig.props["23"].get_parent() == rig.avatar, "the pet follows the avatar root")
	expect(rig.props["4"].find_children("*", "CPUParticles3D", true, false).size() > 0, "Light Treads: its glow particles are rebuilt")
	var helm: Array = rig.avatar.find_children("helmet_*", "GeometryInstance3D", true, false)
	expect(helm.size() > 0 and not helm[0].visible, "a face-covering head hides the armour helmet")
	rig.mount_props(["34"])
	expect(rig.props.size() == 1 and helm[0].visible, "remounting clears the old accessories and shows the helmet again")
	# head placement: Unity localPosition (-0.21, -0.02, 0) on HeadNub -> mirrored X in Godot
	rig.mount_props(["1"])
	ly = rig.props["1"]
	expect(ly.position.is_equal_approx(Vector3(0.21, -0.02, 0)), "Unity offsets are mirrored like the import (%s)" % ly.position)
	var kb: Dictionary = props_cls.mount_info("2", "Role26")
	expect(kb.pos == Vector3(-0.93, 0.247, 0), "Scary Mask: Ginger soldier offset")
	expect(props_cls.mount_info("33", "Role18").is_empty() and props_cls.mount_info("17", "Role17").is_empty(), "Snow Man shows no head props, Santa no Christmas hats")
	holder.queue_free()

	# ---------------------------------------------------------------- stats in a match
	prof.reset()
	prof.crystal = 5000; prof.obsidian = 1000   # the Diving set costs obsidian (G14c)
	for t in ["28", "29", "1", "4"]:
		prof.buy_prop(t); prof.equip_prop(t, 0)
	game.settings.map = "Map012_Net"; game.settings.mode = "Team Deathmatch"; game.settings.bots_per_team = 1; game.settings.kill_limit = 999
	game.settings.loadout = ["weapon_001"]; game.settings.weapon = "weapon_001"; game.settings.avatar = "epuip_002"
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	var p = current_scene.player
	var av: Dictionary = DB.AVATARS["epuip_002"]
	expect(is_equal_approx(p.max_hp, float(av.HP) + 150 + 200), "HpAdd: Diving Helmet +150, Oxygen Tank +200 (%.0f)" % p.max_hp)
	expect(is_equal_approx(p.max_shield, float(av.Shield) + 100 + 100 + 200), "shield: Flame Mask +100, Light Treads +100, Diving suit +200 (%.0f)" % p.max_shield)
	expect(is_equal_approx(p.shield_delay, float(av.ShieldRestoreTimeLimit) - 0.5), "Light Treads: shield regen 0.5 s sooner")
	expect(p.rig.props.size() == 4 and p.hp == p.max_hp, "the player wears all four and spawns at full HP")
	var bot = get_nodes_in_group("actors").filter(func(a): return a != p)[0]
	expect(bot.props.is_empty(), "bots wear none")
	if out_dir != "":
		var cam: Camera3D = p.get_viewport().get_camera_3d()
		if cam:
			p.get_node("Controller").set_physics_process(false)
			p.rig.rotation.y = PI   # face the camera
			for i in 20: await process_frame
			await shot("props_match.png")
			p.rig.rotation.y = 0.0

	# ---------------------------------------------------------------- shop ITEM panel (real taps)
	prof.reset()
	prof.crystal = 1000; prof.gold = 50000
	change_scene_to_file("res://game/ui/screens/shop.tscn")
	for i in 10: await process_frame
	var v = current_scene.view
	expect(vis(v, "ShopMenu/Content_Normal/Item"), "ITEM card on the Soldier set")
	await tap(v, "ShopMenu/Content_Normal/Item/Unlocked/Button")
	expect(current_scene.state == "item" and vis(v, "ShopItem/ScrollList"), "ITEM card opens the ShopItem panel")
	expect(current_scene._list_items.size() == prof.shop_props([1]).size(), "HEAD tab lists every head accessory (%d)" % current_scene._list_items.size())
	await shot("props_shop_head.png")
	await tap_cell("33")
	expect(current_scene.selected == "33" and v.widgets[v.find_path("ShopItem/LeftGeneral/Label_Left_Name")].text == "Clown Helmet", "tap selects Clown Helmet")
	expect(vis(v, "ShopItem/LeftGeneral/Button_Left_Buy") and not vis(v, "ShopItem/LeftGeneral/Button_Left_Equip"), "not owned: BUY")
	await tap(v, "ShopItem/LeftGeneral/Button_Left_Buy/Button")
	await answer_yes()
	expect(prof.has_prop("33") and prof.gold == 50000 - prof.PROP_FALLBACK_GOLD and prof.crystal == 1000, "bought for %d gold (G14d)" % prof.PROP_FALLBACK_GOLD)
	expect(vis(v, "ShopItem/LeftGeneral/Button_Left_Equip"), "owned: EQUIP")
	await tap(v, "ShopItem/LeftGeneral/Button_Left_Equip/Button")
	expect(prof.prop_equipped("33", 0) and vis(v, "ShopItem/LeftGeneral/Button_Left_UnEquip"), "equipped; UNEQUIP shown")
	expect(current_scene._item_desc("33").contains("Have equipped: 1/2"), "suit line 1/2")
	await tap(v, "ShopItem/PartLabelGroup/Body")
	expect(current_scene.item_tab == "Body" and current_scene._list_items.size() == prof.shop_props([2]).size(), "BODY tab")
	await tap_cell("34")
	await tap(v, "ShopItem/LeftGeneral/Button_Left_Buy/Button")
	await answer_yes()
	await tap(v, "ShopItem/LeftGeneral/Button_Left_Equip/Button")
	expect(current_scene._item_desc("34").contains("Have equipped: 2/2"), "suit complete 2/2")
	await shot("props_shop_body.png")
	await tap(v, "ShopItem/PartLabelGroup/Misc")
	expect(current_scene.item_tab == "Misc" and current_scene._list_items.size() == prof.shop_props([0, 3]).size(), "OTHER tab: misc and pets")
	await tap(v, "Button_Top_Back/Button")
	expect(current_scene.state == "menu", "back to the menu")
	expect(current_scene._preview_rig.props.size() == 2, "the shop preview wears the equipped accessories")
	for i in 30: await process_frame
	await shot("props_shop_menu.png")

	prof.reset()   # leave the saved profile and settings as they were
	if had_save:
		var f := FileAccess.open(prof.PATH, FileAccess.WRITE)
		f.store_buffer(save_bytes)
		f.close()
		prof.load_data()
	elif FileAccess.file_exists(prof.PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(prof.PATH))   # there was no save before
	for k in saved: game.settings.set(k, saved[k])
	print("PROPS TEST: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
