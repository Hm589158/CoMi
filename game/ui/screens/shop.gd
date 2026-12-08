extends Screen
## Original ShopUI ("BASE"): ShopMenu equip overview -> ShopWeapon / ShopAvatar lists with
## buy / equip / upgrade, using Profile (original prices, 6 upgrade stars, 3 weapon slots).

var state := "menu"
var cur_slot := 0                 # weapon slot being edited (0..2)
var cur_skill_slot := 0           # skill slot being edited (0..1)
var tab := 0                      # ButtonSelect_Normal (0) / _Profession1 (1) / _Profession2 (2)
var prof_part := "a"              # ShopProfession: "a" avatar or "w" weapon selected
var item_tab := "Head"            # ShopItem PartLabelGroup: Head / Body / Misc (ItemUI.enBodyPartTab)
var selected := ""
var _list_items := {}             # path -> item id
const PREVIEW_SIZE := 512           # the preview's size in NGUI units (Texture - Icon)
var _preview_vp: SubViewport
var _preview_rig: Rig
var _preview_root: Node3D
var _preview_tr: TextureRect
var _panel_fades := {}

func _ready() -> void:
	open_view("res://game/ui/ngui/ShopUI_NGUI.json", "UI Root", ["Panels"])
	# The atlas background includes edge strips that become mismatched on wide phones.
	# Use one full-viewport colour behind the original panels and hologram artwork.
	background.color = Color("061b20")
	for path in view.widgets:
		if view.data[path].widget.get("sprite", "") == "ditu-2": view.show_node(path, false)
	for p in ["Button_Preview", "Button_UnPreview",
			"LeftGeneral/Voucher", "LeftGeneral/Label_Left_SpecialDesc", "LeftGeneral2/Button_Left_View",
			"LeftGeneral/Button_Left_Unlock", "LeftGeneral/Unlock_Price"]:
		for path in view.nodes.keys():
			if path.ends_with("/" + p): view.nodes[path].visible = false
	view.set_text(view.find_path("ButtonSelect_Normal/Own/Label"), "Soldier")
	view.dragged.connect(_on_preview_drag)
	_build_preview()
	_show("menu")

# ---------------------------------------------------------------- states
func _show(s: String) -> void:
	var previous := state
	if previous != s: view.cancel_input()
	state = s
	if _preview_vp:
		_preview_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if s == "menu" else SubViewport.UPDATE_DISABLED
		Perf.set_live_3d(s == "menu")
	view.show_node(view.find_path("ShopMenu"), s == "menu")
	view.show_node(view.find_path("ShopWeapon"), s == "weapon")
	view.show_node(view.find_path("ShopAvatar"), s == "avatar")
	view.show_node(view.find_path("ShopSkill"), s == "skill")
	view.show_node(view.find_path("ShopTalent"), s == "talent" or s == "evolve")
	view.show_node(view.find_path("ShopProfession"), s == "profession")
	view.show_node(view.find_path("ShopItem"), s == "item")
	view.show_node(view.find_path("PlayerShowUI"), s == "menu")
	if s == "menu": _refresh_menu()
	elif s == "profession": _fill_professions()
	elif s == "skill": _fill_skills()
	elif s == "talent" or s == "evolve": _fill_talents()
	elif s == "item": _fill_items()
	else: _fill_list()
	if previous != s:
		var panel := {"menu": "ShopMenu", "weapon": "ShopWeapon", "avatar": "ShopAvatar", "skill": "ShopSkill", "talent": "ShopTalent", "evolve": "ShopTalent", "profession": "ShopProfession", "item": "ShopItem"}
		_fade_panel(view.find_path(panel[s]))

## Short fades leave input live; retapping cancels the previous fade instead of queuing it.
func _fade_panel(path: String) -> void:
	if _panel_fades.has(path): _panel_fades[path].kill()
	var node: Control = view.nodes[path]
	node.modulate.a = 0.8
	var tween := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "modulate:a", 1.0, 0.12)
	_panel_fades[path] = tween

## LeftGeneralUI resets its scroll after changing text. Stack ResizeHeight labels from the
## clip's top so a long centered label cannot grow upward behind the item icon.
func _layout_description(box: String, labels: Array) -> void:
	var list := box + "/ScrollList"
	if not view.scrolls.has(list): return
	var sc: Dictionary = view.scrolls[list]
	var top: float = sc.clip.position.y
	var y := top + 10.0
	for name in labels:
		var path: String = list + "/" + name
		if not view.widgets.has(path): continue
		var label: Label = view.widgets[path]
		if label.text.is_empty(): continue
		var height := maxf(view.label_height(path), label.size.y)
		view.nodes[path].position.y = y + height * 0.5
		y += height + 12.0
	view.set_scroll_extent(list, y - top)
	view.reset_scroll(list)

func _icon(id: String) -> String:
	var d := Profile.item_data(id)
	return d.get("IconName", id)

## The set shown by the current tab: [avatar id, weapon id] (heroes fight with their own pair).
func _tab_look() -> Array:
	if tab > 0:
		var t: String = Profile.hero_sets[tab - 1].prof
		if t != "" and Profile.has_profession(t): return [Profile.prof_data(t).avatar, Profile.prof_data(t).weapon]
	return [Profile.avatar, Profile.loadout()[0]]

func _refresh_tabs() -> void:
	var m := "ShopMenu/"
	view.show_node(view.find_path(m + "ButtonSelect_Normal/Own/Checkmark"), tab == 0)
	for i in 2:
		var b := m + "ButtonSelect_Profession%d/" % (i + 1)
		var st := Profile.hero_set_state(i)
		view.show_node(view.find_path(b + "Lock"), st == "lock")
		view.show_node(view.find_path(b + "Own"), st == "own")
		view.show_node(view.find_path(b + "Own/Checkmark"), tab == i + 1)
		view.set_text(view.find_path(b + "Own/Label"), "Hero %d" % (i + 1))
		view.set_text(view.find_path(b + "Lock/Label"), "Lv %d" % int(DB.MISC.Slot2UnlockLevel if i == 0 else DB.MISC.Slot3UnlockLevel))
		if i == 1:
			view.show_node(view.find_path(b + "Unlock"), st == "unlock")
			view.set_text(view.find_path(b + "Unlock/value"), str(int(DB.MISC.Slot3UnlockCrystal)))
	view.show_node(view.find_path(m + "Content_Normal"), tab == 0)
	view.show_node(view.find_path(m + "Content_Profession1"), tab == 1)
	view.show_node(view.find_path(m + "Content_Profession2"), tab == 2)

func _refresh_hero_content() -> void:
	var base := "ShopMenu/Content_Profession%d/" % tab
	var hs: Dictionary = Profile.hero_sets[tab - 1]
	var t: String = hs.prof
	var has := t != "" and Profile.has_profession(t)
	var card := base + "Profession/Unlocked"
	view.show_node(view.find_path(card + "/Image_Shop_Icon"), has)
	view.show_node(view.find_path(card + "/Label_Shop_EMPTY"), not has)
	if has: view.set_sprite(view.find_path(card + "/Image_Shop_Icon"), "Equipments", Profile.prof_data(t).IconName)
	var sk: String = hs.skill
	var has_sk := sk != "" and Profile.has_skill(sk)
	card = base + "Skill1/Unlocked"
	view.show_node(view.find_path(card + "/Image_Shop_Icon"), has_sk)
	view.show_node(view.find_path(card + "/Label_Shop_EMPTY"), not has_sk)
	if has_sk: view.set_sprite(view.find_path(card + "/Image_Shop_Icon"), "Equipments", DB.SKILLS[sk].IconName + "-2")
	for n in ["Profession", "Skill1", "Item", "Talent", "Evolve"]:
		view.show_node(view.find_path(base + n + "/Unlocked/Image_Shop_Notice"), false)
	for pair in [["Talent", Profile.TALENT_CARD_LEVEL], ["Evolve", Profile.EVOLVE_CARD_LEVEL]]:
		var c2: String = base + pair[0]
		var open2: bool = Profile.level >= int(pair[1])
		view.show_node(view.find_path(c2 + "/Locked"), not open2)
		view.show_node(view.find_path(c2 + "/Unlocked"), open2)
		view.set_text(view.find_path(c2 + "/Locked/unlockPrice"), "Lv %d" % int(pair[1]))

func _refresh_menu() -> void:
	if tab > 0 and Profile.hero_set_state(tab - 1) != "own": tab = 0
	_refresh_tabs()
	if tab > 0: _refresh_hero_content()
	var base := "ShopMenu/Content_Normal/"
	for i in 3:
		var card := base + "Weapon%d" % (i + 1)
		var st := Profile.slot_state(i)
		var own := st == "own"
		view.show_node(view.find_path(card + "/Unlocked"), own)
		view.show_node(view.find_path(card + "/Locked"), not own)
		if own:
			var id: String = Profile.equip[i]
			var has := id != "" and Profile.owned(id)
			view.show_node(view.find_path(card + "/Unlocked/Image_Shop_Icon"), has)
			view.show_node(view.find_path(card + "/Unlocked/Label_Shop_EMPTY"), not has)
			if has: view.set_sprite(view.find_path(card + "/Unlocked/Image_Shop_Icon"), "Equipments", _icon(id))
		else:
			view.set_text(view.find_path(card + "/Locked/unlockPrice"),
				"X %d" % DB.MISC.WeaponSlotUnlockCrystal if st == "unlock" else "Lv %d" % DB.MISC.Slot2UnlockLevel)
	view.set_sprite(view.find_path(base + "Avatar/Unlocked/Image_Shop_Icon"), "Equipments", _icon(Profile.avatar))
	for i in 2:
		var card := base + "Skill%d" % (i + 1)
		var open := i < Profile.skill_slots()
		if view.find_path(card + "/Locked") != "": view.show_node(view.find_path(card + "/Locked"), not open)
		view.show_node(view.find_path(card + "/Unlocked"), open)
		if not open:
			view.set_text(view.find_path(card + "/Locked/unlockPrice"), "X %d" % Profile.SKILL_SLOT2_CRYSTAL)
			continue
		var t: String = Profile.skill_equip[i]
		var has := t != "" and Profile.has_skill(t)
		view.show_node(view.find_path(card + "/Unlocked/Image_Shop_Icon"), has)
		view.show_node(view.find_path(card + "/Unlocked/Label_Shop_EMPTY"), not has)
		if has: view.set_sprite(view.find_path(card + "/Unlocked/Image_Shop_Icon"), "Equipments", DB.SKILLS[t].IconName + "-2")
	# Hola_ShopUI_ForUser: TALENT opens at Lv 2, EVOLVE at Lv 5
	for pair in [["Talent", Profile.TALENT_CARD_LEVEL], ["Evolve", Profile.EVOLVE_CARD_LEVEL]]:
		var c2: String = base + pair[0]
		var open2: bool = Profile.level >= int(pair[1])
		view.show_node(view.find_path(c2 + "/Locked"), not open2)
		view.show_node(view.find_path(c2 + "/Unlocked"), open2)
		view.set_text(view.find_path(c2 + "/Locked/unlockPrice"), "Lv %d" % int(pair[1]))
	var look := _tab_look()
	var w: Dictionary = DB.WEAPONS[look[1]]
	var a: Dictionary = DB.AVATARS[look[0]]
	var wb := Profile.upgrade_bonus(look[1])
	var ab := Profile.upgrade_bonus(look[0])
	var dmg := "DAMAGE -- %d" % w.AttrDMG + ((" + %d" % roundi(w.AttrDMG * wb)) if wb > 0 else "")
	var pr: Array = Profile.prop_sets[tab]
	view.set_text(view.find_path("ShopMenu/PlayerInfo"), "%s\nSHIELD -- %d\nHP -- %d" % [dmg,
		roundi(a.Shield * (1 + ab) + Props.shield_add(pr)), roundi(a.HP * (1 + ab) + Props.hp_add(pr))])
	view.set_text(view.find_path("PlayerShowUI/Panel/PlayerUIShowLeft/Label_Left_Name"), Profile.player_name)
	_update_preview()

# ---------------------------------------------------------------- lists
func _items() -> Array:
	return Profile.shop_weapons() if state == "weapon" else Profile.shop_avatars()

func _fill_list() -> void:
	var panel := "ShopWeapon" if state == "weapon" else "ShopAvatar"
	var list := view.find_path(panel + "/ScrollList")
	view.remove_children(list)
	_list_items.clear()
	var ids := _items()
	var tpl := "res://game/ui/ngui/DataGroup_%s.json" % ("Weapon" if state == "weapon" else "Avatar")
	var rows := ceili(ids.size() / 3.0)
	var prefix := "WeaponData" if state == "weapon" else "AvatarData"
	for r in rows:
		var row := view.instantiate(tpl, list, Vector2(0, 150 - r * 170), "Row%d" % r)
		for j in 3:
			var k := r * 3 + j
			var cell := row + "/%s%d" % [prefix, j + 1]
			if k >= ids.size():
				view.show_node(cell, false); continue
			_list_items[cell] = ids[k]
			_fill_cell(cell, ids[k])
	view.set_scroll_extent(list, rows * 170.0 + 40.0)
	if selected == "" or not selected in ids:
		selected = Profile.equip[cur_slot] if state == "weapon" and Profile.equip[cur_slot] != "" else (Profile.avatar if state == "avatar" else ids[0])
	_select(selected)

func _locked(id: String) -> bool:
	return not Profile.owned(id) and Profile.level < Profile.unlock_level(id) and Profile.price(id, 0)[1] == 0

func _fill_cell(cell: String, id: String) -> void:
	var owned := Profile.owned(id)
	var locked := _locked(id)
	view.set_sprite(cell + "/Image_Icon", "Equipments", _icon(id))
	view.show_node(cell + "/Button_Select", not locked)
	view.show_node(cell + "/Button_Locked_Select", locked)
	if locked and view.nodes.has(cell + "/Button_Locked_Select/Label_Level"):
		view.set_text(cell + "/Button_Locked_Select/Label_Level", "LV %d" % Profile.unlock_level(id))
	var eq_slot := Profile.equip.find(id) if state == "weapon" else (0 if Profile.avatar == id else -1)
	if state == "weapon" and eq_slot >= 0 and not Profile.slot_unlocked[eq_slot]: eq_slot = -1
	view.show_node(cell + "/Image_State", eq_slot >= 0 or locked)
	if eq_slot >= 0: view.set_sprite(cell + "/Image_State", "ShopUI", "EQUIPPED")
	elif locked: view.set_sprite(cell + "/Image_State", "ShopUI", "LOCKED")
	if view.nodes.has(cell + "/Label_Weapon_State_EquipNum"):
		view.show_node(cell + "/Label_Weapon_State_EquipNum", eq_slot >= 0)
		view.set_text(cell + "/Label_Weapon_State_EquipNum", str(eq_slot + 1))
	view.show_node(cell + "/Label_Weapon_Duration", false)
	var pc := cell + "/Button_Select/PriceCenter"
	var pr := Profile.price(id, 0)
	view.show_node(pc, not owned and not locked and Profile.price_total(pr) > 0)
	if not owned:
		view.set_sprite(pc + "/Image_Price", "ShopUI", Profile.price_icon(pr))
		view.set_text(pc + "/Label_Price", str(Profile.price_value(pr)))
	view.show_node(cell + "/ShopSelectedEffect01", id == selected)

func _select(id: String) -> void:
	selected = id
	for cell in _list_items:
		view.show_node(cell + "/ShopSelectedEffect01", _list_items[cell] == id)
	var panel := "ShopWeapon" if state == "weapon" else "ShopAvatar"
	var locked := _locked(id)
	var lg := view.find_path(panel + "/LeftGeneral")
	var lg2 := view.find_path(panel + "/LeftGeneral2")
	view.show_node(lg, not locked or lg2 == "")
	if lg2 != "": view.show_node(lg2, locked)
	var d := Profile.item_data(id)
	var attr := ""
	if state == "weapon":
		var b := Profile.upgrade_bonus(id)
		# two lines, like the original Attribute1 label (SHIELD/HP)
		attr = "DAMAGE ------- %d%s\nFIRE RATE ---- %d" % [d.AttrDMG, (" + %d" % roundi(d.AttrDMG * b)) if b > 0 else "", d.AttrRPM]
	else:
		var b2 := Profile.upgrade_bonus(id)
		attr = "SHIELD ------- %d\nHP ----------- %d" % [roundi(d.Shield * (1 + b2)), roundi(d.HP * (1 + b2))]
	var desc: String = d.get("Desc", "")
	if state == "weapon":
		var ammo := "∞" if int(d.AmmoCapacity) <= 0 or int(d.AmmoCapacity) > 99999 else str(d.AmmoCapacity)
		desc = "Ammo %s   Reload %.1fs\n%s" % [ammo, float(d.ReloadTime), desc]

	var box := lg2 if locked and lg2 != "" else lg
	view.set_text(box + "/Label_Left_Name", d.TextName)
	view.set_text(box + "/ScrollList/Attribute1", attr)
	if state == "avatar":
		# original layout: Attribute2 = weakness line, Attribute3 = special description (empty here)
		var wk: String = d.get("WeaknessDesc", "")
		view.set_text(box + "/ScrollList/Attribute2", ("Weakness: " + wk) if wk != "" else d.get("Desc", ""))
		if view.nodes.has(box + "/ScrollList/Attribute3"): view.set_text(box + "/ScrollList/Attribute3", "")
	else:
		view.set_text(box + "/ScrollList/Attribute2", desc)
	_layout_description(box, ["Attribute1", "Attribute2", "Attribute3"])
	if locked:
		view.set_text(box + "/Lock/Label - Quest", "Reach level %d to unlock this %s" % [Profile.unlock_level(id), "weapon" if state == "weapon" else "armor"])
		return
	var owned := Profile.owned(id)
	var lvl := Profile.item_level(id) if owned else 0
	for i in range(1, 7):
		view.show_node(box + "/Left_Star/Image_Left_Star%d" % i, i <= lvl)
	var can_up: bool = owned and lvl < Profile.MAX_LEVEL_ITEM and Profile.price_total(Profile.price(id, lvl)) > 0
	view.show_node(box + "/Update_Price", can_up)
	if can_up:
		var p := Profile.price(id, lvl)
		view.set_sprite(box + "/Update_Price/Image", "ShopUI", Profile.price_icon(p))
		view.set_text(box + "/Update_Price/Value", "X %d" % Profile.price_value(p))
	var equipped: bool = (Profile.equip[cur_slot] == id) if state == "weapon" else (Profile.avatar == id)
	view.show_node(box + "/Button_Left_Buy", not owned)
	view.show_node(box + "/Button_Left_Equip", owned and not equipped)
	view.show_node(box + "/Button_Left_Update", can_up)

# ---------------------------------------------------------------- actions
func _price_text(p: Array) -> String:
	if Profile.price_obsidian(p) > 0: return "%d obsidian" % Profile.price_obsidian(p)
	return ("%d crystals" % p[1]) if p[1] > 0 else ("%d gold" % p[0])

func _buy() -> void:
	var id := selected
	var p := Profile.price(id, 0)
	confirm("BUY", "Buy %s for %s?" % [Profile.item_data(id).TextName, _price_text(p)], func():
		var err := Profile.buy(id)
		if err != "": msg("BUY", err)
		else: Sfx.play2d(self, "UI_buy")
		_fill_list())

func _upgrade() -> void:
	var id := selected
	var p := Profile.price(id, Profile.item_level(id))
	confirm("UPGRADE", "Upgrade %s to level %d for %s?" % [Profile.item_data(id).TextName, Profile.item_level(id) + 1, _price_text(p)], func():
		var err := Profile.upgrade(id)
		if err != "": msg("UPGRADE", err)
		else: Sfx.play2d(self, "UI_update")
		_fill_list())

func _equip() -> void:
	if state == "weapon": Profile.equip_weapon(selected, cur_slot)
	else: Profile.equip_avatar(selected)
	Sfx.play2d(self, "UI_weapon_equip")
	_fill_list()

func _on_click(name: String, path: String) -> void:
	var owner := Screen.owner_name(path)
	if _list_items.has(path.get_base_dir()):
		if state == "skill": _select_skill(_list_items[path.get_base_dir()])
		elif state == "item": _select_item(_list_items[path.get_base_dir()])
		elif state == "profession": _select_prof(_list_items[path.get_base_dir()])
		elif state == "talent" or state == "evolve": _select_talent(_list_items[path.get_base_dir()])
		else: _select(_list_items[path.get_base_dir()])
		return
	match name:
		"ButtonSelect_Normal", "ButtonSelect_Profession1", "ButtonSelect_Profession2", "Unlock":
			if name == "Unlock" and not path.contains("ButtonSelect_Profession2"): return
			_tab_click(0 if name == "ButtonSelect_Normal" else (1 if name == "ButtonSelect_Profession1" else 2))
		"Head", "Body", "Misc":
			if state == "item" and path.contains("PartLabelGroup"):
				item_tab = name
				selected = ""
				_fill_items()
		"IconButton_Avatar", "IconButton_Weapon":
			prof_part = "a" if name == "IconButton_Avatar" else "w"
			_select_prof(selected)
		"Button":
			match owner:
				"Button_Top_Back":
					if state != "menu": _show("menu")
					else: Game.goto("lobby")
				"Button_Top_Option": Game.goto("options")
				"Button_Top_Bank": _bank(0)
				"Unlocked", "Locked":
					var card := Screen.owner_name(path.get_base_dir())
					_menu_card(card, owner == "Locked")
				"Button_Left_Buy":
					if state == "skill": _skill_buy()
					elif state == "profession": _prof_buy()
					elif state == "item": _item_buy()
					else: _buy()
				"Button_Left_Equip":
					if state == "skill": _skill_equip()
					elif state == "profession": _prof_equip()
					elif state == "item": _item_equip(true)
					else: _equip()
				"Button_Left_Update":
					if state == "skill": _skill_upgrade()
					elif state == "profession": _prof_upgrade()
					elif state == "talent" or state == "evolve": _talent_upgrade()
					else: _upgrade()
				"Button_Left_Unlock":
					if state == "evolve": _evolve_unlock()
					else: _skill_unlock()
				"Button_Left_UnEquip":
					if state == "item": _item_equip(false)
				"Button_Right_BuyPoint": _buy_point()
				"Button_Right_Reset": _reset_talents()

func _menu_card(card: String, locked: bool) -> void:
	if card.begins_with("Weapon"):
		var slot := int(card.substr(6)) - 1
		if locked:
			var st := Profile.slot_state(slot)
			if st == "lock": msg("LOCKED", "Reach level %d to unlock this weapon slot." % DB.MISC.Slot2UnlockLevel)
			else: confirm("UNLOCK WEAPON SLOT", "Do you want to unlock this weapon slot for %d crystals?" % DB.MISC.WeaponSlotUnlockCrystal, func():
				var err := Profile.unlock_slot(slot)
				if err != "": msg("UNLOCK", err)
				_refresh_menu())
			return
		cur_slot = slot
		selected = ""
		_show("weapon")
	elif card == "Avatar":
		selected = ""
		_show("avatar")
	elif card == "Profession":
		selected = ""
		_show("profession")
	elif card.begins_with("Skill"):
		var sslot := int(card.substr(5)) - 1
		if locked and tab == 0:
			confirm("UNLOCK SKILL SLOT", "Do you want to unlock the second skill slot for %d crystals?" % Profile.SKILL_SLOT2_CRYSTAL, func():
				var err := Profile.unlock_skill_slot2()
				if err != "": msg("UNLOCK", err)
				_refresh_menu())
			return
		cur_skill_slot = sslot
		selected = ""
		_show("skill")
	elif card == "Talent" or card == "Evolve":
		var need := Profile.TALENT_CARD_LEVEL if card == "Talent" else Profile.EVOLVE_CARD_LEVEL
		if Profile.level < need:
			msg("LOCKED", "Reach level %d to unlock %s." % [need, card.to_upper()]); return
		selected = ""
		_show(card.to_lower())
	elif card == "Item":
		selected = ""
		item_tab = "Head"
		_show("item")
	else:
		offline_only(card)

# ---------------------------------------------------------------- 3D preview (replaces the original IconTexture render)
func _build_preview() -> void:
	var holder_path := view.find_path("PlayerShowUI/Panel/Texture - Icon")
	if holder_path == "": return
	_preview_vp = SubViewport.new()
	_preview_vp.size = Vector2i(PREVIEW_SIZE, PREVIEW_SIZE)   # _fit_preview: the on-screen pixel size
	_preview_vp.transparent_bg = true
	# SubViewports do not inherit project MSAA; match the host's 3D quality.
	_preview_vp.msaa_3d = get_viewport().msaa_3d
	_preview_vp.own_world_3d = true
	_preview_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_preview_vp)
	_preview_root = Node3D.new()
	_preview_vp.add_child(_preview_root)
	var cam := Camera3D.new(); cam.fov = 30
	_preview_root.add_child(cam)
	cam.look_at_from_position(Vector3(0, 1.18, -8.8), Vector3(0, 1.18, 0))
	var we := WorldEnvironment.new(); var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color(0.9, 0.9, 0.95)
	we.environment = env; _preview_root.add_child(we)
	var tr := TextureRect.new()
	tr.layout_direction = Control.LAYOUT_DIRECTION_LTR
	tr.texture = _preview_vp.get_texture()
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.size = Vector2(PREVIEW_SIZE, PREVIEW_SIZE); tr.position = -tr.size * 0.5
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.z_as_relative = false
	var ref = view.widgets.get(view.find_path("PlayerUIShowLeft/Image_Left_AvatarBG"))
	tr.z_index = (ref.z_index + 1) if ref else 500
	view.nodes[holder_path].add_child(tr)
	_preview_tr = tr
	view.relaid_out.connect(_fit_preview)
	_fit_preview.call_deferred()

func _exit_tree() -> void:
	Perf.set_live_3d(false)   # the scene changes before the next screen's _ready: back to the menu rate

## Render the preview at the pixels it covers on screen (a 512 render shown about 2x on a phone
## blurred and stair-stepped the model); 256..1024 keeps tiny and huge windows sane.
func _fit_preview() -> void:
	if _preview_tr == null or not _preview_tr.is_inside_tree(): return
	var xf := get_viewport().get_final_transform() * _preview_tr.get_global_transform_with_canvas()
	var px := clampi(roundi(absf(xf.get_scale().y) * PREVIEW_SIZE), 256, 1024)
	if _preview_vp.size.x != px: _preview_vp.size = Vector2i(px, px)

func _update_preview() -> void:
	if _preview_root == null: return
	if _preview_rig: _preview_rig.queue_free()
	_preview_rig = Rig.new()
	_preview_root.add_child(_preview_rig)
	var look := _tab_look()
	_preview_rig.setup(DB.AVATARS[look[0]].Model)
	var wid: String = look[1]
	var p := Game.prefab_path("weapons", DB.WEAPONS[wid].Model)
	if p != "": _preview_rig.mount_weapon(load(p).instantiate())
	_preview_rig.set_suffix(DB.WEAPONS[wid].AnimationSuffix)
	_preview_rig.mount_props((Profile.prop_sets[tab] as Array).filter(func(t): return Profile.has_prop(t)), true)
	_preview_rig.play("idle")
	_preview_rig.rotation.y = deg_to_rad(25)

## PlayerUIShow.RotatePlayer(Vector2): one degree per original NGUI pixel dragged.
func _on_preview_drag(path: String, delta: Vector2) -> void:
	if state == "menu" and _preview_rig and path.ends_with("/Image_Left_Move"):
		_preview_rig.rotation.y -= deg_to_rad(delta.x)

# ---------------------------------------------------------------- skills (original ShopSkill / SkillUI / DataGroup_Skill)
func _fill_skills() -> void:
	var list := view.find_path("ShopSkill/ScrollList")
	view.remove_children(list)
	_list_items.clear()
	var ids: Array = DB.SKILLS.keys()
	var rows := ceili(ids.size() / 3.0)
	for r in rows:
		var row := view.instantiate("res://game/ui/ngui/DataGroup_Skill.json", list, Vector2(0, 150 - r * 170), "Row%d" % r)
		for j in 3:
			var k := r * 3 + j
			var cell := row + "/SkillData%d" % (j + 1)
			if k >= ids.size():
				view.show_node(cell, false); continue
			_list_items[cell] = ids[k]
			_fill_skill_cell(cell, ids[k])
	view.set_scroll_extent(list, rows * 170.0 + 40.0)
	if selected == "" or not selected in ids:
		var eq: String = Profile.hero_sets[tab - 1].skill if tab > 0 else Profile.skill_equip[cur_skill_slot]
		selected = eq if eq != "" else ids[0]
	_select_skill(selected)

func _fill_skill_cell(cell: String, t: String) -> void:
	var d: Dictionary = DB.SKILLS[t]
	var owned := Profile.has_skill(t)
	var locked := Profile.skill_locked(t)
	view.set_sprite(cell + "/Image_Icon", "Equipments", d.IconName + "-2")
	view.show_node(cell + "/Button_Select", not locked)
	view.show_node(cell + "/Button_Locked_Select", locked)
	if locked: view.set_text(cell + "/Button_Locked_Select/Label_Level", "LV %d" % int(d.UnlockLevel))
	var eq := Profile.skill_equip.find(t)
	if eq >= Profile.skill_slots(): eq = -1
	if tab > 0: eq = 0 if Profile.hero_sets[tab - 1].skill == t else -1
	view.show_node(cell + "/Image_State", eq >= 0 or locked)
	if eq >= 0: view.set_sprite(cell + "/Image_State", "ShopUI", "EQUIPPED")
	elif locked: view.set_sprite(cell + "/Image_State", "ShopUI", "LOCKED")
	view.show_node(cell + "/Label_Medal_EquipNum", eq >= 0)
	view.set_text(cell + "/Label_Medal_EquipNum", str(eq + 1))
	var pc := cell + "/Button_Select/PriceCenter"
	var pr := Profile.skill_price(t, 0)
	view.show_node(pc, not owned and not locked and Profile.price_total(pr) > 0)
	if not owned:
		view.set_sprite(pc + "/Image_Price", "ShopUI", Profile.price_icon(pr))
		view.set_text(pc + "/Label_Price", str(Profile.price_value(pr)))
	view.show_node(cell + "/ShopSelectedEffect01", t == selected)

func _skill_text(t: String) -> String:
	var d: Dictionary = DB.SKILLS[t]
	var lvl := maxi(0, Profile.skill_level(t))
	var lines := [d.Desc, "", "Cooldown %ds" % int(d.CDTime[lvl])]
	if lvl < Profile.MAX_LEVEL_SKILL and d.LevelDesc.size() > lvl + 1 and Profile.has_skill(t):
		lines.append("Next level: " + String(d.LevelDesc[lvl + 1]).replace("\n", " "))
	return "\n".join(lines)

func _select_skill(t: String) -> void:
	selected = t
	for cell in _list_items:
		view.show_node(cell + "/ShopSelectedEffect01", _list_items[cell] == t)
	var d: Dictionary = DB.SKILLS[t]
	var box := view.find_path("ShopSkill/LeftGeneral")
	var owned := Profile.has_skill(t)
	var locked := Profile.skill_locked(t)
	var lvl := Profile.skill_level(t) if owned else 0
	view.set_text(box + "/Label_Left_Name", d.Name)
	view.set_sprite(box + "/Image_Left_Icon", "Equipments", d.IconName + "-2")
	view.set_text(box + "/ScrollList/Attribute1", _skill_text(t))
	_layout_description(box, ["Attribute1"])
	for i in range(1, 7):
		view.show_node(box + "/Left_Star/Image_Left_Star%d" % i, owned and i <= lvl)
	var can_up := owned and lvl < Profile.MAX_LEVEL_SKILL
	view.show_node(box + "/Update_Price", can_up or locked)
	if can_up:
		var p := Profile.skill_price(t, lvl + 1)
		view.set_text(box + "/Update_Price/Label_Update", "Update:")
		view.set_sprite(box + "/Update_Price/Image", "ShopUI", Profile.price_icon(p))
		view.set_text(box + "/Update_Price/Value", "X %d" % Profile.price_value(p))
	elif locked:
		var u := Profile.skill_unlock_price(t)
		view.set_text(box + "/Update_Price/Label_Update", "Unlock:")
		view.set_sprite(box + "/Update_Price/Image", "ShopUI", "SJ" if u[1] > 0 else "JB")
		view.set_text(box + "/Update_Price/Value", "X %d" % (u[1] if u[1] > 0 else u[0]))
	var equipped: bool = (Profile.hero_sets[tab - 1].skill if tab > 0 else Profile.skill_equip[cur_skill_slot]) == t
	view.show_node(box + "/Button_Left_Buy", not owned and not locked)
	view.show_node(box + "/Button_Left_Unlock", locked)
	view.show_node(box + "/Button_Left_Equip", owned and not equipped)
	view.show_node(box + "/Button_Left_Update", can_up)

func _skill_buy() -> void:
	var t := selected
	var p := Profile.skill_price(t, 0)
	confirm("BUY", "Buy %s for %s?" % [DB.SKILLS[t].Name, _price_text(p)], func():
		var err := Profile.buy_skill(t)
		if err != "": msg("BUY", err)
		else: Sfx.play2d(self, "UI_buy")
		_fill_skills())

func _skill_unlock() -> void:
	var t := selected
	var p := Profile.skill_unlock_price(t)
	confirm("UNLOCK", "Unlock %s now for %s?" % [DB.SKILLS[t].Name, _price_text(p)], func():
		var err := Profile.unlock_skill(t)
		if err != "": msg("UNLOCK", err)
		else: Sfx.play2d(self, "UI_buy")
		_fill_skills())

func _skill_upgrade() -> void:
	var t := selected
	var lvl := Profile.skill_level(t)
	var p := Profile.skill_price(t, lvl + 1)
	confirm("UPGRADE", "Upgrade %s to level %d for %s?" % [DB.SKILLS[t].Name, lvl + 1, _price_text(p)], func():
		var err := Profile.upgrade_skill(t)
		if err != "": msg("UPGRADE", err)
		else: Sfx.play2d(self, "UI_update")
		_fill_skills())

func _skill_equip() -> void:
	if tab > 0: Profile.equip_hero_skill(selected, tab - 1)
	else: Profile.equip_skill(selected, cur_skill_slot)
	Sfx.play2d(self, "UI_weapon_equip")
	_fill_skills()

# ---------------------------------------------------------------- talents & evolve (original ShopTalent / TalentUI / DataGroup_Talent)
func _talent_ids() -> Array:
	return Profile.TALENT_ORDER if state == "talent" else Profile.EVOLVE_ORDER

func _talent_locked(t: String) -> bool:
	return not Profile.talent_row_unlocked(t) if state == "talent" else not Profile.evolve_unlocked(t)

func _fill_talents() -> void:
	var list := view.find_path("ShopTalent/ScrollList")
	view.remove_children(list)
	_list_items.clear()
	view.set_text(view.find_path("ShopTalent/CategoryName"), state.to_upper())
	view.show_node(view.find_path("ShopTalent/Misc"), state == "talent")
	var ids := _talent_ids()
	var rows := ceili(ids.size() / 4.0)
	for r in rows:
		var row := view.instantiate("res://game/ui/ngui/DataGroup_Talent.json", list, Vector2(0, 120 - r * 100), "Row%d" % r)
		for j in 4:
			var k := r * 4 + j
			var cell := row + "/TalentData%d" % (j + 1)
			if k >= ids.size():
				view.show_node(cell, false); continue
			_list_items[cell] = ids[k]
			var t: String = ids[k]
			var d: Dictionary = DB.TALENTS[t]
			var locked := _talent_locked(t)
			view.set_sprite(cell + "/Image_Innate_Icon", "Equipments", d.IconName + "-2")
			view.show_node(cell + "/Image_Lock", locked)
			view.nodes[cell + "/Image_Innate_Icon"].modulate = Color(0.45, 0.45, 0.45) if locked else Color.WHITE
			view.set_text(cell + "/Label_Innate_Desc", "%d/%d" % [maxi(0, Profile.talent_level(t)), int(d.MaxLevel)])
			view.show_node(cell + "/Image_Shop_Notice", false)
	view.set_scroll_extent(list, rows * 100.0 + 40.0)
	view.set_text(view.find_path("ShopTalent/Misc/Label_Right_Point"), "Remaining Points: %d" % Profile.talent_points_left())
	view.set_text(view.find_path("ShopTalent/Misc/Label_Right_ExternPoint"), "Extern Points: [%d/%d]" % [Profile.bought_talent_points, Profile.MAX_BOUGHT_TALENT_POINTS])
	if selected == "" or not selected in ids: selected = ids[0]
	_select_talent(selected)

func _select_talent(t: String) -> void:
	selected = t
	for cell in _list_items:
		view.show_node(cell + "/ShopSelectedEffect01", _list_items[cell] == t)
	var d: Dictionary = DB.TALENTS[t]
	var box := view.find_path("ShopTalent/LeftGeneral")
	var lvl := maxi(0, Profile.talent_level(t))
	var max_lvl := int(d.MaxLevel)
	var locked := _talent_locked(t)
	view.set_text(box + "/Label_Left_Name", d.Name)
	view.set_sprite(box + "/Image_Left_Icon", "Equipments", d.IconName + "-2")
	var lines := [d.Desc, "", "Level %d/%d" % [lvl, max_lvl]]
	if lvl > 0 and lvl < d.LevelDesc.size(): lines.append("Now: " + String(d.LevelDesc[lvl]))
	if lvl < max_lvl and lvl + 1 < d.LevelDesc.size(): lines.append("Next: " + String(d.LevelDesc[lvl + 1]))
	if locked and state == "talent":
		lines.append("You must assign %d points to unlock." % (int(Profile.TALENT_ORDER.find(t) / 4) * 5))
	elif locked:
		lines.append("Unlocks at Lv %d" % int(d.UnlockLevel))
	view.set_text(box + "/ScrollList/Attribute", "\n".join(lines))
	_layout_description(box, ["Attribute"])
	var can_up := not locked and lvl < max_lvl
	view.show_node(box + "/Button_Left_Update", can_up)
	view.show_node(box + "/Button_Left_Unlock", locked and state == "evolve")
	var price_box := box + "/Unlock_Price"
	if state == "evolve" and (locked or can_up):
		view.show_node(price_box, true)
		var crystal := locked
		view.set_sprite(price_box + "/image", "ShopUI", "SJ" if crystal else "JB")
		view.set_text(price_box + "/value", "X %d" % (int(d.UnlockCrystal) if crystal else Profile.evolve_price(t)))
	else:
		view.show_node(price_box, false)

func _talent_upgrade() -> void:
	var t := selected
	var err := Profile.learn_talent(t) if state == "talent" else ""
	if state == "evolve":
		var g := Profile.evolve_price(t)
		confirm("EVOLVE", "Upgrade %s to level %d for %d gold?" % [DB.TALENTS[t].Name, Profile.talent_level(t) + 1, g], func():
			var e2 := Profile.upgrade_evolve(t)
			if e2 != "": msg("EVOLVE", e2)
			else: Sfx.play2d(self, "UI_update")
			_fill_talents())
		return
	if err != "": msg("TALENT", err)
	else: Sfx.play2d(self, "UI_update")
	_fill_talents()

func _evolve_unlock() -> void:
	var t := selected
	var c := int(DB.TALENTS[t].UnlockCrystal)
	confirm("UNLOCK", "Unlock %s now for %d crystals?" % [DB.TALENTS[t].Name, c], func():
		var err := Profile.unlock_evolve(t)
		if err != "": msg("UNLOCK", err)
		else: Sfx.play2d(self, "UI_buy")
		_fill_talents())

## TalentUI: "Spend N tCrystals to get 1 talent points?"
func _buy_point() -> void:
	if Profile.bought_talent_points >= Profile.MAX_BOUGHT_TALENT_POINTS:
		msg("TALENT", "No more talent points can be bought."); return
	confirm("+1 POINT", "Spend %d crystals to get 1 talent point?" % Profile.talent_point_price(), func():
		var err := Profile.buy_talent_point()
		if err != "": msg("TALENT", err)
		_fill_talents())

func _reset_talents() -> void:
	confirm("RESET", "Reset all talent points for %d crystals?" % Profile.TALENT_RESET_CRYSTAL, func():
		var err := Profile.reset_talents()
		if err != "": msg("RESET", err)
		_fill_talents())

# ---------------------------------------------------------------- heroes (original ShopProfession / DataGroup_Profession)
func _tab_click(i: int) -> void:
	if i > 0:
		var st := Profile.hero_set_state(i - 1)
		if st == "lock":
			msg("LOCKED", "Reach level %d to unlock this hero set." % int(DB.MISC.Slot2UnlockLevel if i == 1 else DB.MISC.Slot3UnlockLevel)); return
		if st == "unlock":
			confirm("UNLOCK HERO SET", "Do you want to unlock the second hero set for %d crystals?" % int(DB.MISC.Slot3UnlockCrystal), func():
				var err := Profile.unlock_hero_set2()
				if err != "": msg("UNLOCK", err)
				else: Sfx.play2d(self, "UI_buy")
				_refresh_menu())
			return
	tab = i
	_refresh_menu()

func _prof_ids() -> Array:
	var ids: Array = DB.PROFESSIONS.keys()
	ids.sort_custom(func(a, b): return int(a) < int(b))
	return ids

func _fill_professions() -> void:
	var list := view.find_path("ShopProfession/ScrollList")
	view.remove_children(list)
	_list_items.clear()
	view.set_text(view.find_path("ShopProfession/Panel/CategoryName"), "CHARACTER")
	view.show_node(view.find_path("ShopProfession/LeftGeneral/Left_Star"), false)
	var ids := _prof_ids()
	var rows := ceili(ids.size() / 3.0)
	for r in rows:
		var row := view.instantiate("res://game/ui/ngui/DataGroup_Profession.json", list, Vector2(0, 150 - r * 170), "Row%d" % r)
		for j in 3:
			var k := r * 3 + j
			var cell := row + "/ProfessionData%d" % (j + 1)
			if k >= ids.size():
				view.show_node(cell, false); continue
			_list_items[cell] = ids[k]
			_fill_prof_cell(cell, ids[k])
	view.set_scroll_extent(list, rows * 170.0 + 40.0)
	if selected == "" or not selected in ids:
		var cur: String = Profile.hero_sets[tab - 1].prof if tab > 0 else ""
		selected = cur if cur != "" else ids[0]
	_select_prof(selected)

## Which hero set (1-2) holds this hero, or 0.
func _prof_set_of(t: String) -> int:
	for i in 2:
		if Profile.hero_sets[i].prof == t and Profile.hero_set_state(i) == "own": return i + 1
	return 0

func _fill_prof_cell(cell: String, t: String) -> void:
	var d := Profile.prof_data(t)
	var a: Dictionary = DB.AVATARS[d.avatar]
	var owned := Profile.has_profession(t)
	var locked := Profile.prof_locked(t)
	view.set_sprite(cell + "/Image_Icon", "Equipments", d.IconName)
	view.show_node(cell + "/Button_Select", not locked)
	view.show_node(cell + "/Button_Locked_Select", locked)
	if locked: view.set_text(cell + "/Button_Locked_Select/Label_Level", "LV %d" % int(d.UnlockLevel))
	var in_set := _prof_set_of(t)
	view.show_node(cell + "/Image_State", in_set > 0 or locked)
	if in_set > 0: view.set_sprite(cell + "/Image_State", "ShopUI", "EQUIPPED")
	elif locked: view.set_sprite(cell + "/Image_State", "ShopUI", "LOCKED")
	view.show_node(cell + "/Label_State_EquipNum", in_set > 0)
	view.set_text(cell + "/Label_State_EquipNum", str(in_set))
	var disc: bool = not owned and a.get("IsDiscount", false)
	view.show_node(cell + "/Image_Discount", disc)
	if disc: view.set_text(cell + "/Image_Discount/Label_Bank_FreeContent", "%d%% off" % roundi((1.0 - float(a.Discount)) * 100.0))
	view.show_node(cell + "/Image_Shop_Notice", false)
	var pc := cell + "/Button_Select/PriceCenter"
	var pr := Profile.prof_price(t)
	view.show_node(pc, not owned and not locked)
	if not owned:
		view.set_sprite(pc + "/Image_Price", "ShopUI", Profile.price_icon(pr))
		view.set_text(pc + "/Label_Price", str(Profile.price_value(pr)) if Profile.price_total(pr) > 0 else "FREE")
	view.show_node(cell + "/ShopSelectedEffect01", t == selected)

func _stars(path: String, lvl: int) -> void:
	for i in range(1, 7): view.show_node(path + "/Image_Left_Star%d" % i, i <= lvl)

func _select_prof(t: String) -> void:
	selected = t
	for cell in _list_items:
		view.show_node(cell + "/ShopSelectedEffect01", _list_items[cell] == t)
	var d := Profile.prof_data(t)
	var a: Dictionary = DB.AVATARS[d.avatar]
	var w: Dictionary = DB.WEAPONS[d.weapon]
	var box := view.find_path("ShopProfession/LeftGeneral")
	var owned := Profile.has_profession(t)
	var al := Profile.prof_item_level(d.avatar) if owned else 0
	var wl := Profile.prof_item_level(d.weapon) if owned else 0
	view.set_text(box + "/Label_Left_Name", a.TextName)
	view.set_sprite(box + "/IconButton_Avatar/Icon_Avatar", "Equipments", d.IconName)
	var wi := view.sprite_tex("Equipments", w.IconName) != null
	view.show_node(box + "/IconButton_Weapon/Icon_Weapon", wi)
	if wi: view.set_sprite(box + "/IconButton_Weapon/Icon_Weapon", "Equipments", w.IconName)
	_stars(box + "/IconButton_Avatar/Left_Star", al)
	_stars(box + "/IconButton_Weapon/Left_Star", wl)
	view.show_node(box + "/IconButton_Avatar/Press", prof_part == "a")
	view.show_node(box + "/IconButton_Weapon/Press", prof_part == "w")
	_prof_attrs(box, d, owned, al)
	var lvl := al if prof_part == "a" else wl
	var can_up := owned and lvl < Profile.MAX_LEVEL_PROF
	view.show_node(box + "/Update_Price", can_up)
	if can_up:
		var p := Profile.prof_upgrade_price(t, prof_part)
		view.set_sprite(box + "/Update_Price/Image", "ShopUI", Profile.price_icon(p))
		view.set_text(box + "/Update_Price/Value", "X %d" % Profile.price_value(p))
	view.show_node(box + "/Button_Left_Buy", not owned and not Profile.prof_locked(t))
	view.show_node(box + "/Button_Left_Equip", owned and tab > 0 and Profile.hero_sets[tab - 1].prof != t)
	view.show_node(box + "/Button_Left_Update", can_up)

## LeftGeneralUI_Profession.UpdateAvatarAttr / UpdateWeaponAttr: labels and hero skill rows stacked
## in the scroll list from y = 10 with 20 px gaps (copies of Attribute1 and Skill_Desc_Root).
var _prof_extra: Array = []
const C_WEAK := Color8(0xbf, 0x01, 0x01)
const C_ON := Color8(0x64, 0xEB, 0xA1)
const C_OFF := Color8(0x42, 0x42, 0x42)
const C_ATTR := Color8(0x65, 0xae, 0xfd)

func _prof_attrs(box: String, d: Dictionary, owned: bool, al: int) -> void:
	var list := box + "/ScrollList"
	for pth in _prof_extra: view.remove_node(pth)
	_prof_extra.clear()
	view.show_node(list + "/Attribute1", false)
	view.show_node(list + "/Skill_Desc_Root", false)
	# the original stacks from y = 10 and then UIScrollView.ResetPosition shows the top: start at the
	# top of the 180 px clip instead (lambdas capture by value: the running y lives in a dictionary)
	var st := {"y": 85.0}
	var add_label := func(text: String, color: Color) -> void:
		var pth: String = view.clone(list + "/Attribute1", list, Vector2(0, 0), "Attr%d" % _prof_extra.size())
		_prof_extra.append(pth)
		view.set_text(pth, text)
		view.widgets[pth].add_theme_color_override("font_color", color)
		var h: float = view.label_height(pth)
		st.y -= h * 0.5
		view.nodes[pth].position.y = -st.y
		st.y -= h * 0.5 + 20.0
	if prof_part == "a":
		var a: Dictionary = DB.AVATARS[d.avatar]
		var b := Profile.upgrade_bonus(d.avatar) if owned else 0.0
		add_label.call("SHIELD ------- %d\nHP ------- %d" % [roundi(a.Shield * (1 + b)), roundi(a.HP * (1 + b))], C_ATTR)
		var ld: Array = a.get("LevelDesc", [])
		for i in ld.size():
			var tx := String(ld[i]).strip_edges()
			if not tx.is_valid_int(): continue
			var sk := _hero_skill_at(Profile.prof_data(selected), int(tx))
			if sk.is_empty(): continue
			st.y -= 20.0
			var row: String = view.clone(list + "/Skill_Desc_Root", list, Vector2(0, st.y), "SkillRow%d" % i)
			_prof_extra.append(row)
			view.set_sprite(row + "/icon", "Equipments", sk.IconName + "_03")
			view.set_text(row + "/name", sk.Name)
			view.set_text(row + "/lv", "Lv %d" % int(sk.AvatarLevel))
			view.set_text(row + "/Button/Label", "")
			var on := i < al
			view.show_node(row + "/lock", not on)
			for lb in ["/name", "/lv"]: view.widgets[row + lb].add_theme_color_override("font_color", Color.WHITE if on else C_OFF)
			st.y -= 70.0 * 0.5 + 20.0
		if String(a.get("WeaknessDesc", "")) != "": add_label.call("Weakness: " + a.WeaknessDesc, C_WEAK)
		for i in ld.size():
			var tx2 := String(ld[i]).strip_edges()
			if tx2 == "" or tx2.is_valid_int(): continue
			add_label.call("Lv %d: %s" % [i + 1, tx2], C_ON if i < al else C_OFF)
	else:
		var w: Dictionary = DB.WEAPONS[d.weapon]
		var b2 := Profile.upgrade_bonus(d.weapon) if owned else 0.0
		var t := "DAMAGE ------- %d%s\n" % [w.AttrDMG, (" + %d" % roundi(w.AttrDMG * b2)) if b2 > 0 else ""]
		t += "RPM ------- %d\n" % w.AttrRPM
		if int(w.AmmoCapacity) > 0 and int(w.AmmoCapacity) <= 200: t += "AMMO ------- %d\n" % w.AmmoCapacity
		if float(w.ReloadTime) > 0.0: t += "RELOAD ------- %s\n" % str(w.ReloadTime)
		if absf(float(w.AttrMoveSpeedFac)) > 0.0001: t += "SPEED ------- %d%%\n" % roundi(float(w.AttrMoveSpeedFac) * 100.0)
		add_label.call(t.strip_edges(), C_ATTR)
		if String(w.get("Desc", "")) != "": add_label.call(String(w.Desc).replace("\\n", "\n"), Color.WHITE)
	view.set_scroll_extent(list, 85.0 - float(st.y))

## DataConfig.GetAvatarIndividualSkills entry of this hero at that armour level.
func _hero_skill_at(pd: Dictionary, level: int) -> Dictionary:
	var t := str(pd.get("avatar", "")).trim_prefix("prof_")
	for k in DB.HERO_SKILLS:
		if DB.HERO_SKILLS[k].Prof == t and int(DB.HERO_SKILLS[k].AvatarLevel) == level: return DB.HERO_SKILLS[k]
	return {}

func _prof_buy() -> void:
	var t := selected
	var p := Profile.prof_price(t)
	var name: String = DB.AVATARS[Profile.prof_data(t).avatar].TextName
	confirm("BUY", "Buy %s for %s?" % [name, _price_text(p) if Profile.price_total(p) > 0 else "free"], func():
		var err := Profile.buy_profession(t)
		if err != "": msg("BUY", err)
		else:
			Sfx.play2d(self, "UI_buy")
			if tab > 0 and Profile.hero_sets[tab - 1].prof == "": Profile.equip_profession(t, tab - 1)
		_fill_professions())

func _prof_upgrade() -> void:
	var t := selected
	var d := Profile.prof_data(t)
	var id: String = d.avatar if prof_part == "a" else d.weapon
	var p := Profile.prof_upgrade_price(t, prof_part)
	confirm("UPGRADE", "Upgrade %s to level %d for %s?" % [Profile.item_data(id).TextName, Profile.prof_item_level(id) + 1, _price_text(p)], func():
		var err := Profile.upgrade_profession(t, prof_part)
		if err != "": msg("UPGRADE", err)
		else: Sfx.play2d(self, "UI_update")
		_fill_professions())

func _prof_equip() -> void:
	if tab > 0: Profile.equip_profession(selected, tab - 1)
	Sfx.play2d(self, "UI_weapon_equip")
	_fill_professions()

# ---------------------------------------------------------------- accessories (original ShopItem / ItemUI / DataGroup_Item)
const ITEM_PARTS := {"Head": [Props.PART_HEAD], "Body": [Props.PART_BODY], "Misc": [Props.PART_MISC, Props.PART_PET]}

func _fill_items() -> void:
	for n in ["Head", "Body", "Misc"]:
		view.show_node(view.find_path("ShopItem/PartLabelGroup/%s/Press" % n), n == item_tab)
	var list := view.find_path("ShopItem/ScrollList")
	view.remove_children(list)
	_list_items.clear()
	var ids := Profile.shop_props(ITEM_PARTS[item_tab])
	var rows := ceili(ids.size() / 3.0)
	for r in rows:
		var row := view.instantiate("res://game/ui/ngui/DataGroup_Item.json", list, Vector2(0, 150 - r * 170), "Row%d" % r)
		for j in 3:
			var k := r * 3 + j
			var cell := row + "/ItemData%d" % (j + 1)
			if k >= ids.size():
				view.show_node(cell, false); continue
			_list_items[cell] = ids[k]
			_fill_item_cell(cell, ids[k])
	view.set_scroll_extent(list, rows * 170.0 + 40.0)
	if ids.is_empty(): return
	if selected == "" or not selected in ids:
		selected = ids[0]   # ItemUI.ShowFirst: the equipped one of this part, else the first
		for t in Profile.prop_sets[tab]:
			if t in ids: selected = t; break
	_select_item(selected)

## ItemDataUI.UpdateIconShow
func _fill_item_cell(cell: String, t: String) -> void:
	var d := Profile.prop_data(t)
	var owned := Profile.has_prop(t)
	var equipped := Profile.prop_equipped(t, tab)
	view.set_sprite(cell + "/Image_Icon", "Equipments", d.IconName)
	view.show_node(cell + "/Image_State", owned)
	if owned: view.set_sprite(cell + "/Image_State", "ShopUI", "EQUIPPED" if equipped else "OWNED")
	var pc := cell + "/Button_Select/PriceCenter"
	view.show_node(pc, not owned)
	if not owned:
		var p := Profile.prop_price(t)
		view.set_sprite(pc + "/Image_Price", "ShopUI", Profile.price_icon(p))
		view.set_text(pc + "/Label_Price", "X %d" % Profile.price_value(p))
	for n in ["Image_Discount", "Image_Bank_Free", "LeftCount"]: view.show_node(cell + "/" + n, false)
	view.show_node(cell + "/ShopSelectedEffect01", t == selected)

## The description with the suit line "Have equipped: n/2" (ItemDataUI.UpdateData).
func _item_desc(t: String) -> String:
	var d := Profile.prop_data(t)
	var txt: String = d.Desc
	var partner := str(d.Partner)
	if partner != "0":
		var n := int(Profile.prop_equipped(t, tab)) + int(Profile.prop_equipped(partner, tab))
		txt += "\nHave equipped: %d/2\n\n%s" % [n, d.SuitDesc]
	return txt

func _select_item(t: String) -> void:
	selected = t
	for cell in _list_items:
		view.show_node(cell + "/ShopSelectedEffect01", _list_items[cell] == t)
	var d := Profile.prop_data(t)
	var box := view.find_path("ShopItem/LeftGeneral")
	var owned := Profile.has_prop(t)
	var equipped := Profile.prop_equipped(t, tab)
	view.set_text(box + "/Label_Left_Name", d.Name)
	view.set_sprite(box + "/Image_Left_Icon", "Equipments", d.IconName)
	view.set_text(box + "/ScrollList/Attribute1", _item_desc(t))
	_layout_description(box, ["Attribute1"])   # from the clip top, scroll reset (LeftGeneralUI)
	view.show_node(box + "/Buy_Price", not owned)
	if not owned:
		var p := Profile.prop_price(t)
		view.set_sprite(box + "/Buy_Price/image", "ShopUI", Profile.price_icon(p))
		view.set_text(box + "/Buy_Price/value", "X %d" % Profile.price_value(p))
	view.show_node(box + "/Button_Left_Buy", not owned)
	view.show_node(box + "/Button_Left_Equip", owned and not equipped)
	view.show_node(box + "/Button_Left_UnEquip", owned and equipped)

func _item_buy() -> void:
	var t := selected
	confirm("BUY", "Buy %s for %s?" % [Profile.prop_data(t).Name, _price_text(Profile.prop_price(t))], func():
		var err := Profile.buy_prop(t)
		if err != "": msg("BUY", err)
		else: Sfx.play2d(self, "UI_buy")
		_fill_items())

func _item_equip(on: bool) -> void:
	if on: Profile.equip_prop(selected, tab)
	else: Profile.unequip_prop(selected, tab)
	Sfx.play2d(self, "UI_weapon_equip")
	_fill_items()

## The original BANK (IapConfig Type 1): exchange tCrystals for gold; MORE shows the bigger pack.
func _bank(i: int) -> void:
	var pack: Array = Profile.BANK[i]
	var desc := "Get %d %s for %d crystals.\nYou have %d crystals." % [int(pack[1]), pack[2], int(pack[0]), Profile.crystal]
	var last := i == Profile.BANK.size() - 1
	NPopup.open(self, "BANK", desc, func():
		if Profile.bank_exchange(i):
			Sfx.play2d(self, "UI_buy")
			refresh_top()
		else: msg("BANK", "Not enough crystals."),
		Callable() if last else func(): _bank(i + 1), "EXCHANGE", "CLOSE" if last else "MORE")
