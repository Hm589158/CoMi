extends Screen
## Original EndUI "BATTLE REPORT": one EndDataItem row per player, rewards, CONTINUE.

func _ready() -> void:
	music_family = "Mus_win" if Game.last_result.get("won", false) else "Mus_lose"
	open_view("res://game/ui/ngui/EndUI.json", "EndUIMain", ["Panel - level up", "Panel - MacOSLoading",
		"Panel - ItemUnlock", "Panel - common", "PopPanelForUser", "EndDataItem"])
	var r: Dictionary = Game.last_result
	view.show_node(view.find_path("TitleGroup 2"), false)
	view.show_node(view.find_path("Panel - Middle/Button_Back"), false)
	for lab in ["Label - Glory", "Label - Bp"]: view.show_node(view.find_path("TitleGroup 1/" + lab), false)
	var sc: Array = r.get("score", [0, 0])
	var mine: int = 1   # player is always BLUE in the offline match
	if r.get("mode", "") == "Shooting Range":
		# original local-mode report: SCORE column instead of KILLS
		view.show_node(view.find_path("TitleGroup 1/Label - Kill"), false)
		view.show_node(view.find_path("TitleGroup 1/Label - Points"), true)
		var head := "COMPLETE" if r.get("won", false) else "FAILED"
		if r.get("best", false): head += "  NEW BEST"
		view.set_text(view.find_path("Label - Title"), "%s  %d" % [head, sc[1]])
	elif r.has("zombies"):
		var z: Dictionary = r.zombies
		var head := "GAME OVER  ROUND %d" % int(z.round)
		if r.get("best", false): head += "  NEW BEST"
		view.set_text(view.find_path("Label - Title"), head)
		_show_side(_zombie_report(z), Color(1.0, 0.82, 0.4))
	else:
		view.set_text(view.find_path("Label - Title"), "%s  %d : %d" % ["VICTORY" if r.get("won", false) else "DEFEAT", sc[mine], sc[1 - mine]])
		if r.has("bot_level"): _show_bot_balance(r)
	var grid := view.find_path("Scroll View")
	var rows: Array = r.get("rows", [])
	for i in rows.size():
		var row: Dictionary = rows[i]
		var p := view.instantiate("res://game/ui/ngui/EndDataItem.json", grid, Vector2(0, 150 - i * 62), "Row%d" % i)
		view.set_text(p + "/Label - Name", row.name)
		view.set_text(p + "/Label - Kill", str(row.kills))
		view.set_text(p + "/Label - Exp", str(row.exp))
		view.set_text(p + "/Label - Cash", str(row.cash))
		for hide in ["Button", "Sprite - bp", "Label - Glory", "Label - DeltaBp"]: view.show_node(p + "/" + hide, false)
		view.show_node(p + "/Sprite - win", row.win)
		view.set_sprite(p + "/Sprite - icon bg", "EndUI", "HONG" if row.team == 0 else "LAN")
		view.set_sprite(p + "/Sprite - bg", "EndUI", "MINGZIFAGUANGLAN_Bluelight" if row.me else "MINGZIFAGUANGLAN_blueNomal")
		var icon: String = DB.AVATARS.get(row.avatar, {}).get("IconName", "epuip_002")
		view.set_sprite(p + "/Sprite - icon", "Equipments", icon)
		if row.team == 0: view.nodes[p + "/Sprite - bg"].modulate = Color(1.0, 0.6, 0.55)
	view.set_scroll_extent(grid, rows.size() * 62.0 + 40.0)
	_show_task(r)
	var rw: Dictionary = r.get("rewards", {})
	var notes := []
	var title := ""
	if r.get("mode", "") == "Shooting Range" and not r.get("rewarded", true):
		title = "SHOOTING RANGE"
		notes.append("No rewards: the 3 rewarded runs for today are used up.")
	if int(r.get("daily_gold", 0)) > 0:
		title = "DAILY MISSION"
		var d: Dictionary = DB.DAILY_TASKS[0]
		notes.append("%s: %s\n+%d CASH" % [d.Title.to_upper(), d.Desc, int(r.daily_gold)])
	if int(rw.get("obsidian", 0)) > 0:
		title = "DAILY CHALLENGE"
		notes.append("Win %d of %d today: +%d OBSIDIAN" % [Profile.CHALLENGE_WINS - Profile.challenge_left(), Profile.CHALLENGE_WINS, int(rw.obsidian)])
	if rw.get("levels", 0) > 0:
		title = "LEVEL UP"
		Sfx.play2d(self, "UI_update_character")
		var lu: Dictionary = rw.get("level_up", {})
		notes.append("You reached level %d!\n+%d CASH  +%d CRYSTALS" % [Profile.level, int(lu.get("gold", 0)), int(lu.get("crystal", 0))])
	if not notes.is_empty():
		msg(title, "\n\n".join(notes))

## Hola_EndUI_ForUser.GetEndInfo + EndTaskInfoPanel.SetParam: the task completed in this match, or the
## mode's current task with its progress; finished ones are blue with a tick, the rest grey.
func _show_task(r: Dictionary) -> void:
	var box := view.find_path("Panel - task info")
	var done: Array = r.get("tasks_done", [])
	var t := Profile.mode_task(String(r.get("mode", "")))
	view.show_node(box, not done.is_empty() or not t.is_empty())
	if done.is_empty() and t.is_empty(): return
	var finished := not done.is_empty()
	var type: int = int(done[0].type) if finished else int(t.type)
	var info := Profile.task_info(type)
	var total := Profile.task_total(type)
	var progress := "%d/%d" % [total, total] if finished else "%d/%d" % [int(t.count), total]
	view.set_text(box + "/Label - task desc", "%s [%s]" % [info.Desc, progress])
	view.set_text(box + "/Label - task gold/Label - task gold value", str(info.Gold))
	view.set_text(box + "/Label - task exp/Label - task exp value", str(info.Exp))
	view.set_sprite(box + "/Sprite - bg", "EndUI", "TESHUCHENGJIU-LAN" if finished else "TESHUCHENGJIU-AN")
	view.set_sprite(box + "/Sprite - kuang", "EndUI", "gouxuankuang1" if finished else "GOUXUANKUANG-AN")
	view.show_node(box + "/Sprite - kuang/Sprite - select", finished)
	var grey := Color(167 / 255.0, 167 / 255.0, 167 / 255.0)
	var gold := Color(1.0, 168 / 255.0, 0.0)
	for pair in [["Label - task desc", Color(101 / 255.0, 174 / 255.0, 253 / 255.0)], ["Label - task gold", gold], ["Label - task exp", gold],
			["Label - task gold/Label - task gold value", Color.WHITE], ["Label - task exp/Label - task exp value", Color.WHITE]]:
		var w = view.widgets.get(box + "/" + pair[0])
		if w: w.modulate = pair[1] if finished else grey

func on_back() -> void:
	_leave()

## N1: after a LAN match the room comes back (or why it closed).
func _leave() -> void:
	if Game.last_result.get("lan", false): Game.goto("lan")
	else: Game.goto("lobby")

func _on_click(name: String, path: String) -> void:
	match name:
		"Button_Continue":
			if Game.last_result.get("lan", false):
				Game.goto("lan"); return
			Game.set_meta("open_submap", true)
			Game.goto("lobby")
		"Button":
			match Screen.owner_name(path):
				"Button_Top_Back": _leave()
				"Button_Top_Option": Game.goto("options")

## G12: the bots' level and where the dynamic balance moved after this match (BotTier form), in the
## free space right of the report table.
const BALANCE_STEP := 0.02
var balance_label: Label
func _show_bot_balance(r: Dictionary) -> void:
	var delta := float(r.get("bot_form", 0.0)) - float(r.get("bot_form_before", 0.0))
	var lean := "TOUGHER" if delta > BALANCE_STEP else ("EASIER" if delta < -BALANCE_STEP else "STEADY")
	var col := Color(1.0, 0.55, 0.3) if lean == "TOUGHER" else (Color(0.45, 0.95, 0.5) if lean == "EASIER" else Color(0.55, 0.85, 1.0))
	_show_side("BOTS  LV %d\nNEXT MATCH\n%s" % [int(r.bot_level), lean], col)

## G25 Zombies: the run in numbers (the original EndUI has no such panel; it goes where the bot
## balance goes in the other modes).
func _zombie_report(z: Dictionary) -> String:
	var t := int(z.get("time", 0))
	return "ROUNDS SURVIVED\n%d\nKILLS  %d\nHEADSHOTS  %d\nPOINTS  %d\nTIME  %d:%02d\nBEST ROUND  %d" % [int(z.survived),
		int(z.kills), int(z.headshots), int(z.points), t / 60, t % 60, Profile.zombie_best]

## A text panel in the free space right of the report frame (or in its title strip when narrow).
func _show_side(text: String, col: Color) -> void:
	balance_label = Label.new()
	balance_label.name = "BotBalance"
	balance_label.layout_direction = Control.LAYOUT_DIRECTION_LTR
	balance_label.text_direction = Control.TEXT_DIRECTION_LTR
	balance_label.text = text
	balance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	balance_label.add_theme_font_override("font", NGUIView.font(null))
	balance_label.add_theme_color_override("font_color", col)
	balance_label.add_theme_color_override("font_outline_color", Color.BLACK)
	balance_label.add_theme_constant_override("outline_size", 8)
	balance_label.z_as_relative = false
	balance_label.z_index = 3000
	add_child(balance_label)
	_place_balance.call_deferred()

## Wide screens (phones): a three-line panel in the free space right of the report frame.
## Narrower ones: one line in the frame's title strip, right of VICTORY / DEFEAT, above the rows.
const BALANCE_MIN_SIDE := 170.0
func _place_balance() -> void:
	if balance_label == null: return
	var frame: Control = view.widgets.get(view.find_path("Panel - Middle/Sprite - bg"))   # the report frame
	var title: Control = view.widgets.get(view.find_path("Label - Title"))
	var vr := get_viewport().get_visible_rect()
	var fr: Rect2 = frame.get_global_rect() if frame else Rect2(vr.size * Vector2(0.1, 0.25), vr.size * Vector2(0.8, 0.5))
	var side := vr.end.x - fr.end.x - 24.0
	if side >= BALANCE_MIN_SIDE:
		var fs := int(clampf(side / 9.0, 14.0, 30.0))
		var f: Font = balance_label.get_theme_font("font")
		var longest := 0.0
		for line in balance_label.text.split("\n"): longest = maxf(longest, f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
		if longest > side * 0.92: fs = maxi(12, int(fs * side * 0.92 / longest))   # long lines (G25 zombies report) fit the space
		balance_label.add_theme_font_size_override("font_size", fs)
		balance_label.size = Vector2(side, 0)
		balance_label.global_position = Vector2(fr.end.x + 12.0, fr.position.y + 20.0)
		return
	var tr: Rect2 = title.get_global_rect() if title else Rect2(fr.position, Vector2(fr.size.x * 0.3, 36.0))
	balance_label.text = balance_label.text.replace("\n", "   ")
	balance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	balance_label.add_theme_font_size_override("font_size", int(clampf(tr.size.y * 0.55, 12.0, 22.0)))
	balance_label.size = Vector2(fr.end.x - tr.end.x - 40.0, tr.size.y)
	balance_label.global_position = Vector2(tr.end.x + 10.0, tr.position.y)
