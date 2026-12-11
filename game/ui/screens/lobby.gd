extends Screen
## Original MapUI: main lobby (MainMap), mode select (SubMap) and map confirm (MapPopPanel).

const MODE_BUTTONS := {"Button_DeathMatch": "Team Deathmatch", "Button_Duel": "Duel", "Button_KingOfHill": "King of the Hill",
	"Button_DropBomb": "Drop the Bomb", "Button_FightForCash": "Fight for Cash", "Button_Train": "Shooting Range"}
const PORTED_MODES := ["Team Deathmatch", "Duel", "King of the Hill", "Drop the Bomb", "Shooting Range"]
## PlayModeConfig keys differ from the button captions for some modes
const MODE_CFG := {"Shooting Range": "Train Enemy"}
const TRAIN_ART := "loading_d"   # LoadingUI art used by the original for CoMHalo_Map_Train
## G25: the Zombies mod, when installed, puts Zombies Survival on the unported Fight for Cash card.
const ZOMBIES := "Zombies"
const ZOMBIES_BUTTON := "Button_FightForCash"
const ZOMBIES_MAP := "Map011_Net"

func _mode_of(button: String) -> String:
	if button == ZOMBIES_BUTTON and GameModes.available(ZOMBIES): return ZOMBIES
	if button == ZOMBIES_BUTTON and not GameModes.rules_modes().is_empty():   # modding: the mods' rules modes
		var rm := GameModes.rules_modes()
		return rm[_rules_idx % rm.size()]
	return MODE_BUTTONS.get(button, "")

func _ported(mode: String) -> bool:
	return mode in PORTED_MODES or (mode == ZOMBIES and GameModes.available(ZOMBIES)) or GameModes.is_rules_mode(mode)

var _rules_idx := 0

func _need(mode: String) -> int:
	return int(DB.PLAY_MODES.get(MODE_CFG.get(mode, mode), {}).get("UnlockLevel", "1"))

var _map_idx := 0
var _mode := "Team Deathmatch"

func _ready() -> void:
	Mods.mark_boot_ok()   # the menu is up: this start worked (modding safe-mode sentinel)
	open_view("res://game/ui/ngui/MapUI_NGUI.json", "UI Root", ["Panels", "PopPanelForUser", "DailyAwardPopPanel",
		"NameChangePopPanel", "WeaponUpdatePopPanel", "PromotionPopPanel", "NewVersionPopPanel"])
	# N1: the original Search Room button opens the LAN room (play with friends on the same Wi-Fi)
	view.set_text(view.find_path("Button_SearchRoom/Label"), "LAN\nGAME")
	view.show_node(view.find_path("Button_Promotion"), false)
	for b in ["Button_Mail", "Button_KamcordVideo"]:
		for sub in ["Bg - MailCount", "Label - MailCount", "Bg - KamcordRecordCount"]:
			view.show_node(view.find_path(b + "/" + sub), false)
	_update_mode_locks()
	_update_sets()
	var img := view.find_path("Middle_Task/Image_Middle_MapImg")
	if img != "": view.add_hit(img, Vector2(view.data[img].widget.w, view.data[img].widget.h))
	view.show_node(view.find_path("MapPopPanel/TaskInfo"), false)   # shown per mode in _show_map_pop
	_mods_card()
	_mod_entries()
	if Game.has_meta("open_submap"):
		Game.remove_meta("open_submap")
		_show_sub(true)

## Modding: the MODS card in the original's empty event slot beside BASE (Button_Halloween, hidden in
## the original), with the port's card art (tools/gen_mods_card.gd) and a badge when the mods need
## the player: "!" for a restart, safe mode or a code mod waiting for trust, else the active count.
const MODS_CARD := "Button_Halloween"
var _mods_badge: Label

func _mods_card() -> void:
	var card := view.find_path(MODS_CARD)
	if card == "": return
	view.show_node(card, true)
	var bg: TextureRect = view.widgets.get(card + "/Background")
	if bg: bg.texture = load("res://game/ui/textures/mods_card.png")
	view.set_text(card + "/Label", "MODS")
	var info := mods_badge()
	if info == "": return
	_mods_badge = Label.new()
	_mods_badge.layout_direction = Control.LAYOUT_DIRECTION_LTR
	_mods_badge.name = "ModsBadge"
	_mods_badge.text = info
	_mods_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mods_badge.z_as_relative = false
	_mods_badge.z_index = 1900
	_mods_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mods_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_mods_badge.size = Vector2(44, 44)
	_mods_badge.position = Vector2(56, -104)
	_mods_badge.pivot_offset = _mods_badge.size * 0.5
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 0.55, 0.1) if info == "!" else Color(0.1, 0.55, 0.9)
	sb.border_color = Color(1, 1, 1, 0.9)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(22)
	_mods_badge.add_theme_stylebox_override("normal", sb)
	_mods_badge.add_theme_font_override("font", NGUIView.font("res://game/ui/fonts/BN Elements.ttf"))
	_mods_badge.add_theme_font_size_override("font_size", 22)
	_mods_badge.add_theme_color_override("font_outline_color", Color(0.02, 0.1, 0.25))
	_mods_badge.add_theme_constant_override("outline_size", 5)
	view.node(card).add_child(_mods_badge)
	if info == "!":
		var tw := _mods_badge.create_tween().set_loops()
		tw.tween_property(_mods_badge, "scale", Vector2(1.15, 1.15), 0.5).set_trans(Tween.TRANS_SINE)
		tw.tween_property(_mods_badge, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_SINE)

## Modding: the main-menu buttons of the "menu_entries" registry (Screens.entries), in a column on
## the left edge; each opens its screen. None: nothing is added.
var mod_entry_buttons: Array[Button] = []
func _mod_entries() -> void:
	var list := Screens.entries()
	if list.is_empty(): return
	var layer := CanvasLayer.new()
	layer.name = "ModMenuEntries"
	layer.layer = 5
	add_child(layer)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	box.position = Vector2(24, get_viewport().get_visible_rect().size.y * 0.5 - list.size() * 37)
	layer.add_child(box)
	for e in list:
		var b := Button.new()
		b.name = "Entry_" + str(e.id).replace(":", "_")
		b.text = str(e.label)
		b.custom_minimum_size = Vector2(190, 64)
		b.focus_mode = Control.FOCUS_NONE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color.html(e.color) if Color.html_is_valid(e.color) else Color(0.16, 0.42, 0.85)
		sb.border_color = Color(1, 1, 1, 0.85)
		sb.set_border_width_all(3)
		sb.set_corner_radius_all(12)
		b.add_theme_stylebox_override("normal", sb)
		var hv := sb.duplicate() as StyleBoxFlat
		hv.bg_color = sb.bg_color.lightened(0.15)
		b.add_theme_stylebox_override("hover", hv)
		b.add_theme_stylebox_override("pressed", hv)
		b.add_theme_font_override("font", NGUIView.font("res://game/ui/fonts/BN Elements.ttf"))
		b.add_theme_font_size_override("font_size", 24)
		b.add_theme_color_override("font_outline_color", Color(0.02, 0.06, 0.15))
		b.add_theme_constant_override("outline_size", 5)
		var to := str(e.screen)
		b.pressed.connect(func():
			Sfx.play2d(get_tree().root, "UI_click", -6.0)
			Game.goto(to))
		box.add_child(b)
		mod_entry_buttons.append(b)

## "!" when the mods need the player, the number of active player mods otherwise, "" for none.
static func mods_badge() -> String:
	var mgr: ModManager = Mods.manager
	if mgr == null: return ""
	if mgr.restart_required or mgr.safe_mode: return "!"
	var n := 0
	for e: ModEntry in mgr.registry.all():
		if e.state == ModEntry.State.UNTRUSTED and mgr.config.is_enabled(e.id, true): return "!"
		if not e.builtin and e.is_active(): n += 1
	return str(n) if n > 0 else ""

func _update_mode_locks() -> void:
	for b in MODE_BUTTONS:
		var mode: String = _mode_of(b)
		var need := _need(mode)
		var lock := view.find_path("SubMap/%s/Lock" % b)
		if lock == "": continue
		if mode == ZOMBIES: _zombies_card(b)
		elif GameModes.is_rules_mode(mode): view.set_text(view.find_path("SubMap/%s/Text" % b), "MOD MODES" if GameModes.rules_modes().size() > 1 else mode.to_upper())
		var locked := Profile.level < need
		view.show_node(lock, locked or not _ported(mode))
		view.show_node(lock + "/DisableLabel", true)
		view.set_text(lock + "/DisableLabel", ("Lv %d" % need) if locked else "SOON")
	var daily := view.find_path("SubMap/Button_Train/DailyLeft")
	if daily != "": view.set_text(daily, "%d/%d" % [Profile.train_runs_left(), Profile.TRAIN_RUNS_PER_DAY])

## Select_Equip: soldier set + the two hero sets (GameData.CurrentEquipSlot).
func _update_sets() -> void:
	if battle_set_invalid(): Profile.set_battle_set(0)
	for i in 3:
		var b := "Select_Equip/SelectGroup/Button_Equip%d" % (i + 1)
		var open := i == 0 or Profile.hero_set_state(i - 1) == "own"
		var icon := ""
		if i == 0: icon = DB.AVATARS[Profile.avatar].IconName
		elif open and Profile.hero_sets[i - 1].prof != "" and Profile.has_profession(Profile.hero_sets[i - 1].prof):
			icon = Profile.prof_data(Profile.hero_sets[i - 1].prof).IconName
		view.set_text(view.find_path(b + "/Label"), "")   # exported caption is the placeholder "None"
		view.show_node(view.find_path(b + "/Lock"), not open)
		view.show_node(view.find_path(b + "/Image"), icon != "")
		if icon != "": view.set_sprite(view.find_path(b + "/Image"), "Equipments", icon)
		view.show_node(view.find_path(b + "/press"), Profile.battle_set == i)

func battle_set_invalid() -> bool:
	return Profile.battle_set > 0 and Profile.battle_profession() == ""

func _pick_set(i: int) -> void:
	if i > 0 and Profile.hero_set_state(i - 1) != "own":
		msg("LOCKED", "Reach level %d to unlock this hero set." % int(DB.MISC.Slot2UnlockLevel)); return
	if not Profile.set_battle_set(i):
		msg("HERO", "Choose a hero for this set in the shop first."); return
	_update_sets()

func _show_sub(on: bool) -> void:
	view.show_node(view.find_path("MainMap"), not on)
	view.show_node(view.find_path("SubMap"), on)
	view.set_text(view.find_path("BackGround/Panel/MapLable"), "MODE" if on else "MAP")

## MiscData.RandomSelectMap: the maps a mode is played on (KOH and BOMB have their own scenes).
func _maps() -> Array:
	if _mode == "Drop the Bomb": return Game.BOMB_MAPS
	return Game.KOH_MAPS if _mode == "King of the Hill" else Game.MAPS

func _cur_map() -> Dictionary:
	var l := _maps()
	return l[_map_idx % l.size()]

## MapUI_ForUser.ShowModeInfo: the popup shows the play mode (PlayModeConfig IconName / name / desc),
## never the map: OnClickPlayMode picks the map at random and the player first sees it on the
## loading screen.
func _show_map_pop() -> void:
	if _mode == "Shooting Range":
		_show_train_pop(); return
	if _mode == ZOMBIES:
		_show_zombies_pop(); return
	if GameModes.is_rules_mode(_mode):
		_show_rules_pop(); return
	var cfg: Dictionary = DB.PLAY_MODES.get(_mode, {})
	view.set_sprite(view.find_path("Middle_Task/Image_Middle_MapImg"), "MapUI", cfg.get("IconName", "4V4-mssm"))
	view.set_text(view.find_path("Middle_Task/Label_Middle_MapName"), _mode.to_upper())
	view.set_text(view.find_path("Middle_Task/Label_Map_Desc"), String(cfg.get("Desc", "")) + "\n\n" + bot_line())
	view.set_text(view.find_path("Bottom_Task/Label_Bottom_Name"), Profile.player_name)
	view.set_text(view.find_path("Bottom_Task/Label_Bottom_KD"), Profile.kd())
	view.set_sprite(view.find_path("Bottom_Task/Image_Bottom_HeadImg"), "Equipments", DB.AVATARS[Profile.battle_avatar()].IconName)
	_show_mode_task()
	view.show_node(view.find_path("MapPopPanel"), true)

## Hola_MapUI_ForUser.ShowModeInfo: the mode's current task, its progress and its CASH / EXP reward.
func _show_mode_task() -> void:
	var t := Profile.mode_task(_mode)
	var box := view.find_path("MapPopPanel/TaskInfo")
	view.show_node(box, not t.is_empty())
	if t.is_empty(): return
	var info := Profile.task_info(int(t.type))
	view.set_text(box + "/Label_Task_Desc", info.Desc)
	view.set_text(box + "/Label_Task_MissionProgress", "[%d/%d]" % [int(t.count), Profile.task_total(int(t.type))])
	view.set_text(box + "/Label_Task_RewardCashText", str(info.Gold))
	view.set_text(box + "/Label_Task_RewardExpText", str(info.Exp))

## Shooting Range confirm: original training art; tapping the picture changes the difficulty.
func _show_train_pop() -> void:
	var diff: String = Game.DIFFICULTY[clampi(int(Game.settings.difficulty), 0, 2)]
	view.set_sprite(view.find_path("Middle_Task/Image_Middle_MapImg"), "LoadingUI", TRAIN_ART)
	view.set_text(view.find_path("Middle_Task/Label_Middle_MapName"), "SHOOTING RANGE")
	view.show_node(view.find_path("MapPopPanel/TaskInfo"), false)   # Local mode has no tasks
	var best := int(Profile.train_best.get(diff, 0))
	var left := Profile.train_runs_left()
	var t := "Destroy targets for 2 minutes. Hits fill the energy bar and raise the score multiplier up to X3. Walk onto the pedestals to take the stage weapons."
	t += "\n\nDifficulty: %s   Best: %d   (tap the picture to change)" % [diff.to_upper(), best]
	t += "\nRewarded runs today: %d/%d" % [left, Profile.TRAIN_RUNS_PER_DAY]
	view.set_text(view.find_path("Middle_Task/Label_Map_Desc"), t)
	view.set_text(view.find_path("Bottom_Task/Label_Bottom_Name"), Profile.player_name)
	view.set_text(view.find_path("Bottom_Task/Label_Bottom_KD"), Profile.kd())
	view.set_sprite(view.find_path("Bottom_Task/Image_Bottom_HeadImg"), "Equipments", DB.AVATARS[Profile.battle_avatar()].IconName)
	view.show_node(view.find_path("MapPopPanel"), true)

## The card's caption and the original MapUI "COM_Zombies" icon (Triniti's Call of Mini: Zombies,
## from the original cross-promotion strip) in place of the 4VS4 art.
func _zombies_card(b: String) -> void:
	view.set_text(view.find_path("SubMap/%s/Text" % b), "ZOMBIES")
	var bg := view.find_path("SubMap/%s/Background" % b)
	view.set_sprite(bg, "MapUI", "COM_Zombies")
	var w = view.widgets.get(bg)
	if w is TextureRect: w.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED

## G25 Zombies (the mod): the run's rules and the best round so far, on the New Cassandra art.
func _show_zombies_pop() -> void:
	view.set_sprite(view.find_path("Middle_Task/Image_Middle_MapImg"), "LoadingUI", "loading_c")   # Map011 Spaceport (loading.gd MAP_ART)
	view.set_text(view.find_path("Middle_Task/Label_Middle_MapName"), "ZOMBIES SURVIVAL")
	view.show_node(view.find_path("MapPopPanel/TaskInfo"), false)
	var t := "Survive endless rounds of the dead on New Cassandra. Hits and kills earn points; spend them on the force-field barriers to open the skybridges and the east wing. Every round brings more, tougher and faster zombies."
	t += "\n\nBest round: %d" % Profile.zombie_best
	if Profile.zombie_overlord: t += "   OVERLORD SLAYER: every run starts with 30000 points and every perk"
	t += "\n" + squad_line() + "   (tap the picture to change)"
	view.set_text(view.find_path("Middle_Task/Label_Map_Desc"), t)
	view.set_text(view.find_path("Bottom_Task/Label_Bottom_Name"), Profile.player_name)
	view.set_text(view.find_path("Bottom_Task/Label_Bottom_KD"), Profile.kd())
	view.set_sprite(view.find_path("Bottom_Task/Image_Bottom_HeadImg"), "Equipments", DB.AVATARS[Profile.battle_avatar()].IconName)
	view.show_node(view.find_path("MapPopPanel"), true)

## Modding: a mod's rules mode, on the deathmatch art, with its text and the mod that adds it.
func _show_rules_pop() -> void:
	var e := GameModes.entry(_mode)
	var id := GameModes.id_of(_mode)
	view.set_sprite(view.find_path("Middle_Task/Image_Middle_MapImg"), "MapUI", DB.PLAY_MODES.get("Team Deathmatch", {}).get("IconName", "4V4-mssm"))
	view.set_text(view.find_path("Middle_Task/Label_Middle_MapName"), _mode.to_upper())
	view.show_node(view.find_path("MapPopPanel/TaskInfo"), false)
	var t := str(e.get("desc", "A mode added by a mod.")) + "\n\nMod: " + id.get_slice(":", 0)
	var n := GameModes.rules_modes().size()
	if n > 1: t += "   (%d of %d mod modes: tap the picture for the next)" % [_rules_idx % n + 1, n]
	view.set_text(view.find_path("Middle_Task/Label_Map_Desc"), t + "\n" + bot_line())
	view.set_text(view.find_path("Bottom_Task/Label_Bottom_Name"), Profile.player_name)
	view.set_text(view.find_path("Bottom_Task/Label_Bottom_KD"), Profile.kd())
	view.set_sprite(view.find_path("Bottom_Task/Image_Bottom_HeadImg"), "Equipments", DB.AVATARS[Profile.battle_avatar()].IconName)
	view.show_node(view.find_path("MapPopPanel"), true)

## Z4: "Squad: SOLO" or "Squad: YOU + 2 BOTS"; with bots the dead come in greater numbers.
static func squad_line() -> String:
	var n := clampi(int(Game.settings.get("zombie_squad", 1)), 1, 4)
	if n == 1: return "Squad: SOLO"
	return "Squad: YOU + %d BOT%s (more and tougher zombies)" % [n - 1, "S" if n > 2 else ""]

func _on_click(name: String, path: String) -> void:
	var owner := Screen.owner_name(path)
	if MODE_BUTTONS.has(name):
		var mode: String = _mode_of(name)
		var need := _need(mode)
		if Profile.level < need: msg(mode.to_upper(), "Reach level %d to unlock this mode." % need)
		elif not _ported(mode): msg(mode.to_upper(), "This mode is not ported to the offline edition yet.")
		else:
			_mode = mode
			_map_idx = randi() % _maps().size()   # MiscData.RandomSelectMap
			_show_map_pop()
		return
	match name:
		"Button_Equip1", "Button_Equip2", "Button_Equip3": _pick_set(int(name.substr(12)) - 1)
		"Button_Mode": _show_sub(true)
		"Button_Shop": Game.goto("shop")
		"Image_Middle_MapImg":
			if _mode == "Shooting Range":   # port: the range has no room, the picture picks the difficulty
				Game.settings.difficulty = (int(Game.settings.difficulty) + 1) % 3
				_show_map_pop()
			elif GameModes.is_rules_mode(_mode) and GameModes.rules_modes().size() > 1:   # the next mod mode
				_rules_idx += 1
				_mode = _mode_of(ZOMBIES_BUTTON)
				_show_map_pop()
			elif _mode == ZOMBIES:   # Z4: the picture picks the squad size (1..4, the player included)
				Game.settings.zombie_squad = clampi(int(Game.settings.get("zombie_squad", 1)), 1, 4) % 4 + 1
				_show_map_pop()
		"Button_OK":
			if path.contains("MapPopPanel"): _start()
		"Button_Cancel": view.show_node(view.find_path("MapPopPanel"), false)
		MODS_CARD: Game.goto("mods")   # modding: the Mod Manager
		"Button_SearchRoom": Game.goto("lan")   # N1: LAN play
		"Button_Event", "Button_Guild", "Button_TeamBattle", "Button_Glory", "Button_Mail", "Button_Support", "Button_KamcordVideo":
			offline_only(view.data[path].name.trim_prefix("Button_"))
		"Button":
			match owner:
				"Button_Top_Back":
					if view.node(view.find_path("MapPopPanel")).visible: view.show_node(view.find_path("MapPopPanel"), false)
					elif view.node(view.find_path("SubMap")).visible: _show_sub(false)
					else: Game.goto("title")
				"Button_Top_Option": Game.goto("options")
				"Button_Top_Bank": msg("BANK", "Earn gold and crystals by winning offline matches.")

func _start() -> void:
	Game.settings.map = "Map_Train" if _mode == "Shooting Range" else (ZOMBIES_MAP if _mode == ZOMBIES else _cur_map().id)
	Game.settings.mode = _mode
	Game.settings.bots_per_team = 1 if _mode == "Duel" else 4
	var lo := Profile.battle_loadout()
	Game.settings.weapon = lo[0]
	Game.settings.secondary = lo[1] if lo.size() > 1 else ""
	Game.settings.loadout = lo
	Game.settings.avatar = Profile.battle_avatar()
	Game.settings.player_name = Profile.player_name
	if _mode == "Shooting Range" or _mode == ZOMBIES or GameModes.is_rules_mode(_mode): Game.start_match()   # StartGame_Train: straight to Loading
	else: Game.goto("room")                              # MapUI -> RoomUI -> Loading

## G12b: the bots this match will bring: the player's level and how the dynamic balance leans.
func bot_line() -> String:
	var lean: String = ["EASIER", "EVEN", "TOUGHER"][BotTier.trend(Profile.bot_form) + 1]
	return "Bots: Lv %d   Balance: %s" % [Profile.level, lean]
