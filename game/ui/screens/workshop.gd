extends Screen
## Workshop: the community mods (WorkshopService, Mods.workshop), opened from the Mod Manager's
## WORKSHOP button. Built on the same RoomUI frame and widgets as the Mod Manager (mods.gd).
##
## Top: BROWSE / INSTALLED / UPDATES / FAVORITES, and the list's source and age (or why it is old).
## Then search, TYPE, TAG, SORT and COMPATIBLE ONLY. Left: the mods as cards (icon, name, version,
## type, state). Right: the selected mod: header (icon, name, authors, type, state, review, RUNS
## CODE), what stops or warns, the download (progress, CANCEL, RETRY), the description, screenshots,
## details (licence, game and API versions, dependencies and conflicts, links), and VERSIONS (each
## with its date, size, review and changelog; INSTALL an older one, RESTORE a kept copy). The main
## action: INSTALL, UPDATE, ENABLE / DISABLE; then FAVORITE, UNINSTALL, REPORT. Bottom: REFRESH,
## PUBLISH A MOD, MOD MANAGER, APPLY.
##
## Installs go through the mod manager (one install path with IMPORT) and apply in this session as
## soon as they finish (Mods.apply_changes): the mod is on without restarting the game.
## A mod that runs code asks first, with the honest warning: no check can prove code safe.
## There are no ratings or download counts: the registry has no server to keep them.
##
## Every Control is made left-to-right before it is placed (Arabic layout), as in mods.gd.

const M := preload("res://game/ui/screens/mods.gd")
const C := Vector2(480, 320)
const LIST_W := 392.0
const ROW_H := 66.0
const PANEL_W := 462.0
const TABS := ["browse", "installed", "updates", "favorites"]
const TYPE_CHOICES := [["ALL TYPES", ""], ["DATA", "data"], ["CONTENT", "content"], ["SCRIPT", "script"], ["OVERHAUL", "overhaul"],
	["TOTAL CONVERSION", "total_conversion"], ["RUNS CODE", "code"]]
const SORT_CHOICES := [["UPDATED", "updated"], ["NEWEST", "newest"], ["NAME", "name"], ["SMALLEST", "size"]]
const REPORT_REASONS := ["Malicious or harmful code", "Crashes or breaks the game", "Does not match its description",
	"Stolen or unlicensed content", "Offensive content", "Other"]
const STATUS_COLOR := {"installed": Color8(110, 225, 110), "update": Color8(90, 170, 255), "newer": Color8(150, 200, 255),
	"incompatible": Color8(160, 168, 178), "blocked": Color8(255, 90, 80), "builtin": Color8(150, 190, 230),
	"withdrawn": Color8(255, 140, 80), "not_installed": Color8(190, 200, 210)}

var ws: WorkshopService
var tab := "browse"
var query := WorkshopQuery.new()
var _selected := ""
var _ui: Control
var _status: Label
var _tabs: Dictionary = {}           # tab -> Button
var _search: LineEdit
var _type: OptionButton
var _tag: OptionButton
var _sort: OptionButton
var _compat: CheckButton
var _list: VBoxContainer
var _head_icon: Control
var _head_name: Label
var _head_sub: Label
var _head_chips: HBoxContainer
var _notice_box: PanelContainer
var _notice: RichTextLabel
var _progress_box: VBoxContainer
var _progress_text: Label
var _progress: ProgressBar
var _progress_btn: Button
var _desc: RichTextLabel
var _shots: HBoxContainer
var _info: RichTextLabel
var _versions: VBoxContainer
var _primary: Button
var _actions: HBoxContainer
var _restart_btn: Button
var _restart_tw: Tween
var _overlay: Control
var _row_subs := {}                  # mod id -> the card's second line (download progress)
var _job_states := {}                # mod id -> last state seen (a change rebuilds the screen)
var layout_w := 880.0                # the layout's width in _ui units (mods.gd fit_ui)
var list_w := LIST_W
var panel_w := PANEL_W

func _ready() -> void:
	ws = Mods.workshop
	open_view("res://game/ui/ngui/RoomUI.json", "UI Root", ["Panel - MacOSLoading", "CommonPopPanel"])
	view.show_node(view.find_path("Label - Wait"), false)
	for p in ["Panel - Middle_Room/Blue Team", "Panel - Middle_Room/Red Team", "Label - PlayModeName"]:
		view.show_node(view.find_path(p), false)
	query.compatible_only = true
	_build()
	if ws == null:
		_status.text = "THE WORKSHOP IS NOT AVAILABLE IN THIS START."
		return
	ws.index_changed.connect(_refresh)
	ws.status_changed.connect(_on_status)
	ws.downloader.job_changed.connect(_on_job)
	ws.downloader.queue_finished.connect(_on_queue_finished)
	Mods.manager.restart_required_changed.connect(_on_restart_changed)
	Mods.changes_applied.connect(_on_applied)
	_refresh()
	if not ws.refreshing: ws.refresh()   # the network is used when the Workshop is opened, not before

# ---------------------------------------------------------------- layout
func _build() -> void:
	var mid := view.node(view.find_path("Panel - Middle_Room"))
	M.hide_room_frame(view)
	_ui = M._ltr(Control.new())
	_ui.name = "WorkshopUI"
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.z_as_relative = false
	_ui.z_index = 1500
	_ui.size = C * 2.0
	(mid if mid else self).add_child(_ui)
	layout_w = M.fit_ui(_ui, self)
	view.relaid_out.connect(func(): M.fit_ui(_ui, self))
	var extra := layout_w - 880.0
	list_w = roundf(LIST_W + extra * 0.4)
	panel_w = layout_w - list_w - 26.0
	var hw := layout_w * 0.5
	_ui.add_child(M._label("WORKSHOP", 28, C + Vector2(-hw, -262), Vector2(176, 40)))
	var tab_w := 116.0 + minf(30.0, extra / 8.0)
	var tabs := M._ltr(HBoxContainer.new()) as HBoxContainer
	tabs.position = C + Vector2(-hw + 182.0, -262)
	tabs.size = Vector2(tab_w * 4.0 + 18.0, 40)
	tabs.add_theme_constant_override("separation", 6)
	_ui.add_child(tabs)
	for t in TABS:
		var b := M._button(t.to_upper(), tab_w, _set_tab.bind(t), 40)
		b.name = "Tab_" + t
		b.add_theme_font_size_override("font_size", 15)
		_tabs[t] = b
		tabs.add_child(b)
	var status_x := -hw + 182.0 + tabs.size.x + 12.0
	_status = M._label("", 12, C + Vector2(status_x, -266), Vector2(hw - status_x, 52), HORIZONTAL_ALIGNMENT_RIGHT)
	_status.clip_text = false
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.max_lines_visible = 3
	_ui.add_child(_status)
	# search and filters
	var row := M._ltr(HBoxContainer.new()) as HBoxContainer
	row.position = C + Vector2(-hw, -214)
	row.size = Vector2(layout_w, 40)
	row.add_theme_constant_override("separation", 8)
	_ui.add_child(row)
	_search = M._ltr(LineEdit.new()) as LineEdit
	_search.name = "Search"
	_search.placeholder_text = "search mods"
	_search.custom_minimum_size = Vector2(220.0 + extra * 0.5, 40)
	_search.clear_button_enabled = true
	_search.add_theme_font_override("font", NGUIView.font(null))
	_search.add_theme_font_size_override("font_size", 17)
	var sbox := M._box(Color(0.02, 0.05, 0.1, 0.85), Color(0.35, 0.6, 0.85, 0.7), 6, 2)
	sbox.content_margin_left = 10
	sbox.content_margin_right = 6
	_search.add_theme_stylebox_override("normal", sbox)
	_search.add_theme_stylebox_override("focus", M._box(Color(0.02, 0.05, 0.1, 0.9), Color(0.95, 0.75, 0.3, 0.9), 6, 2))
	_search.text_changed.connect(func(t: String):
		query.text = t
		_refresh())
	row.add_child(_search)
	_type = _option(TYPE_CHOICES.map(func(c): return c[0]), 136.0 + extra * 0.1, func(i: int):
		query.type = TYPE_CHOICES[i][1]
		_refresh())
	_type.name = "Type"
	row.add_child(_type)
	_tag = _option(["ALL TAGS"], 130.0 + extra * 0.1, func(i: int):
		query.tag = "" if i == 0 else _tag.get_item_text(i).to_lower()
		_refresh())
	_tag.name = "Tag"
	row.add_child(_tag)
	_sort = _option(SORT_CHOICES.map(func(c): return c[0]), 150.0 + extra * 0.1, func(i: int):
		query.sort = SORT_CHOICES[i][1]
		_refresh())
	_sort.name = "Sort"
	row.add_child(_sort)
	_compat = M._ltr(CheckButton.new()) as CheckButton
	_compat.name = "Compatible"
	_compat.text = "COMPATIBLE ONLY"
	_compat.button_pressed = query.compatible_only
	_compat.focus_mode = Control.FOCUS_NONE
	_compat.add_theme_font_override("font", NGUIView.font(null))
	_compat.add_theme_font_size_override("font_size", 14)
	_compat.toggled.connect(func(on: bool):
		query.compatible_only = on
		_refresh())
	row.add_child(_compat)
	# left: the cards
	var lp := M._panel(C + Vector2(-hw, -166), Vector2(list_w + 16, 384))
	_ui.add_child(lp)
	var ls := M._ltr(ScrollContainer.new()) as ScrollContainer
	ls.position = Vector2(8, 8)
	ls.size = Vector2(list_w, 368)
	ls.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ls.scroll_deadzone = 10
	lp.add_child(ls)
	_list = M._ltr(VBoxContainer.new()) as VBoxContainer
	_list.custom_minimum_size = Vector2(list_w - 12, 0)
	_list.add_theme_constant_override("separation", 6)
	ls.add_child(_list)
	# right: the selected mod
	var dp := M._panel(C + Vector2(-hw + list_w + 26.0, -166), Vector2(panel_w, 384))
	_ui.add_child(dp)
	_head_icon = M._ltr(Control.new())
	_head_icon.position = Vector2(12, 10)
	_head_icon.size = Vector2(64, 64)
	_head_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dp.add_child(_head_icon)
	_head_name = M._label("", 22, Vector2(86, 2), Vector2(panel_w - 98.0, 30))
	dp.add_child(_head_name)
	_head_sub = M._label("", 14, Vector2(86, 30), Vector2(panel_w - 98.0, 20))
	_head_sub.modulate = Color(0.72, 0.82, 0.95)
	dp.add_child(_head_sub)
	_head_chips = M._ltr(HBoxContainer.new()) as HBoxContainer
	_head_chips.position = Vector2(86, 52)
	_head_chips.size = Vector2(panel_w - 98.0, 22)
	_head_chips.add_theme_constant_override("separation", 5)
	_head_chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dp.add_child(_head_chips)
	var sc := M._ltr(ScrollContainer.new()) as ScrollContainer
	sc.name = "DetailScroll"
	sc.position = Vector2(10, 82)
	sc.size = Vector2(panel_w - 20, 200)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.scroll_deadzone = 10
	dp.add_child(sc)
	var col := M._ltr(VBoxContainer.new()) as VBoxContainer
	col.custom_minimum_size = Vector2(panel_w - 36, 0)
	col.add_theme_constant_override("separation", 8)
	sc.add_child(col)
	_notice_box = M._ltr(PanelContainer.new()) as PanelContainer
	_notice = M._rich(15, panel_w - 60)
	_notice_box.add_child(_notice)
	col.add_child(_notice_box)
	_progress_box = M._ltr(VBoxContainer.new()) as VBoxContainer
	_progress_box.name = "Progress"
	_progress_text = M._label("", 15, Vector2.ZERO, Vector2(panel_w - 40, 22))
	_progress_text.custom_minimum_size = _progress_text.size
	_progress_box.add_child(_progress_text)
	var pr := M._ltr(HBoxContainer.new()) as HBoxContainer
	pr.add_theme_constant_override("separation", 8)
	_progress = M._ltr(ProgressBar.new()) as ProgressBar
	_progress.custom_minimum_size = Vector2(panel_w - 170, 24)
	_progress.max_value = 1.0
	_progress.show_percentage = false
	_progress.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := M._box(Color8(80, 170, 255), Color(0, 0, 0, 0), 5)
	_progress.add_theme_stylebox_override("fill", fill)
	_progress.add_theme_stylebox_override("background", M._box(Color(0.05, 0.1, 0.18, 0.9), Color(0.35, 0.6, 0.85, 0.7), 5, 1))
	pr.add_child(_progress)
	_progress_btn = M._button("CANCEL", 116, _on_progress_btn, 40)
	pr.add_child(_progress_btn)
	_progress_box.add_child(pr)
	col.add_child(_progress_box)
	_desc = M._rich(16, panel_w - 44)
	col.add_child(_desc)
	_shots = M._ltr(HBoxContainer.new()) as HBoxContainer
	_shots.name = "Screenshots"
	_shots.add_theme_constant_override("separation", 6)
	col.add_child(_shots)
	_info = M._rich(14, panel_w - 44)
	_info.meta_clicked.connect(_on_link)
	col.add_child(_info)
	_versions = M._ltr(VBoxContainer.new()) as VBoxContainer
	_versions.name = "Versions"
	_versions.add_theme_constant_override("separation", 4)
	col.add_child(_versions)
	_primary = M._button("", panel_w - 20, _on_primary, 46)
	_primary.name = "Primary"
	dp.add_child(_primary)
	_primary.position = Vector2(10, 288)
	_actions = M._ltr(HBoxContainer.new()) as HBoxContainer
	_actions.position = Vector2(10, 338)
	_actions.size = Vector2(panel_w - 20, 40)
	_actions.add_theme_constant_override("separation", 6)
	dp.add_child(_actions)
	# bottom
	var bottom := M._ltr(HBoxContainer.new()) as HBoxContainer
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.position = C + Vector2(-hw - 10.0, 226)
	bottom.size = Vector2(layout_w + 20.0, 56)
	bottom.add_theme_constant_override("separation", 10)
	_ui.add_child(bottom)
	bottom.add_child(M._button("REFRESH", 170, _on_refresh))
	bottom.add_child(M._button("PUBLISH A MOD", 210, _on_publish))
	bottom.add_child(M._button("MOD MANAGER", 200, func(): Game.goto("mods")))
	_restart_btn = M._button("APPLY", 170, _on_restart)
	bottom.add_child(_restart_btn)

func _option(items: Array, w: float, cb: Callable) -> OptionButton:
	var o := M._ltr(OptionButton.new()) as OptionButton
	o.custom_minimum_size = Vector2(w, 40)
	o.focus_mode = Control.FOCUS_NONE
	o.fit_to_longest_item = false
	o.clip_text = true
	o.add_theme_font_override("font", NGUIView.font(null))
	o.add_theme_font_size_override("font_size", 13)
	for t in items: o.add_item(str(t))
	o.get_popup().add_theme_font_override("font", NGUIView.font(null))
	o.get_popup().add_theme_font_size_override("font_size", 18)
	o.item_selected.connect(cb)
	return o

# ---------------------------------------------------------------- content
## The cards of the current tab, filters applied.
func visible_items() -> Array[WorkshopItem]:
	var q := WorkshopQuery.new()
	q.text = query.text
	q.type = query.type
	q.tag = query.tag
	q.sort = query.sort
	q.compatible_only = query.compatible_only and tab == "browse"
	match tab:
		"installed": for id in ws.installed_ids(): q.ids[id] = true
		"updates": for id in ws.updates(): q.ids[id] = true
		"favorites": for id in ws.favorites: q.ids[id] = true
	if tab != "browse" and q.ids.is_empty(): return []
	return ws.query(q)

func _set_tab(t: String) -> void:
	tab = t
	_refresh()

func _refresh() -> void:
	if ws == null: return
	_update_status()
	var n := ws.updates().size()
	(_tabs.updates as Button).text = "UPDATES" + (" (%d)" % n if n > 0 else "")
	for t in TABS: (_tabs[t] as Button).modulate = Color(0.7, 1.3, 0.7) if t == tab else Color.WHITE
	# tags of the whole list
	var tags := WorkshopQuery.all_tags(ws.items())
	var keep := query.tag
	_tag.clear()
	_tag.add_item("ALL TAGS")
	for t in tags:
		_tag.add_item(t.to_upper())
		if t == keep: _tag.select(_tag.item_count - 1)
	if keep != "" and not keep in tags: query.tag = ""
	_compat.disabled = tab != "browse"
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_row_subs.clear()
	var shown := visible_items()
	if shown.filter(func(it: WorkshopItem) -> bool: return it.id == _selected).is_empty():
		_selected = shown[0].id if not shown.is_empty() else ""
	for it in shown: _list.add_child(_row(it))
	if shown.is_empty():
		var l := M._label(empty_text(), 15, Vector2.ZERO, Vector2(list_w - 12, 150))
		l.name = "Empty"
		l.custom_minimum_size = l.size
		l.clip_text = false
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_list.add_child(l)
	_show_detail()

## Why the list is empty, honestly (never filled with examples).
func empty_text() -> String:
	if ws.items().is_empty():
		if ws.refreshing: return "Getting the list of community mods..."
		return "The list of community mods could not be read yet.\n%s\nPress REFRESH when you are online." % ws.status_line()
	match tab:
		"installed": return "No mods from the Workshop are installed."
		"updates": return "Everything you installed is up to date."
		"favorites": return "No favourites yet: open a mod and press FAVORITE."
	return "No mod matches the search and filters."

func _update_status() -> void:
	var att := M.attention_text(Mods.manager)
	var jobs := ws.downloader.jobs.filter(func(j: WorkshopDownloader.Job) -> bool: return not j.finished()).size()
	var t := ws.status_line() if not ws.refreshing else "Updating the mod list..."
	if jobs > 0: t = "%d DOWNLOAD%s IN PROGRESS.  " % [jobs, "S" if jobs > 1 else ""] + t
	if att != "": t = att + "  " + t
	_status.text = t
	_status.modulate = Color(1, 0.86, 0.55) if att != "" else Color(0.8, 0.9, 1)
	_pulse_restart(Mods.manager.restart_required)

func _on_status(_t: String) -> void:
	_update_status()

func _row(it: WorkshopItem) -> Button:
	var sel := it.id == _selected
	var row := M._ltr(Button.new()) as Button
	row.name = "Row_" + it.id
	row.custom_minimum_size = Vector2(list_w - 12, ROW_H)
	row.focus_mode = Control.FOCUS_NONE
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	for st in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxTexture.new()
		sb.texture = NGUIView.sprite_tex("CommonUI", "PUTONG-1" if sel or st == "pressed" else "PUTONG")
		for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]: sb.set_texture_margin(side, 15)
		if not sel and st == "normal": sb.modulate_color = Color(0.82, 0.88, 0.95)
		row.add_theme_stylebox_override(st, sb)
	row.pressed.connect(func():
		Sfx.play2d(self, "UI_click", -6.0)
		_selected = it.id
		_refresh())
	var ic := _tile(it, 48)
	ic.position = Vector2(10, 9)
	row.add_child(ic)
	var nm := M._label(it.name, 20, Vector2(68, 5), Vector2(list_w - 200, 28))
	if ws.is_favorite(it.id): nm.add_theme_color_override("font_color", Color(1, 0.85, 0.4))
	row.add_child(nm)
	var sub := M._label(card_sub(it), 14, Vector2(68, 37), Vector2(list_w - 90, 20))
	sub.modulate = Color(0.78, 0.88, 1.0)
	row.add_child(sub)
	_row_subs[it.id] = sub
	var st := ws.status(it)
	var label := status_label(ws, it)
	if label != "":
		var chip := M._chip(label, STATUS_COLOR.get(st, Color.WHITE), 12)
		chip.name = "Status"
		row.add_child(chip)
		chip.reset_size()
		chip.position = Vector2(list_w - 24 - chip.size.x, 8)
	if it.runs_code():
		var code := M._chip("CODE", Color8(255, 190, 70), 11)
		row.add_child(code)
		code.reset_size()
		code.position = Vector2(list_w - 24 - code.size.x, 36)
	return row

## The card's second line: version, type, authors, or the download's progress.
func card_sub(it: WorkshopItem) -> String:
	var j := ws.downloader.job_of(it.id)
	if j and not j.finished(): return job_text(j)
	var r := it.latest_compatible(Mods.manager.game_version, Mods.manager.api_version)
	if r == null: r = it.latest()
	return "v%s    %s    by %s" % [r.version if r else "?", it.type.replace("_", " ").to_upper(), it.display_authors()]

static func job_text(j: WorkshopDownloader.Job) -> String:
	match j.state:
		"queued": return "WAITING..."
		"downloading": return "DOWNLOADING %d%%  (%s / %s)" % [int(j.fraction() * 100.0), size_text(j.received), size_text(j.total)]
		"verifying": return "CHECKING THE FILE..."
		"installing": return "INSTALLING..."
		"done": return ("INSTALLED %s. TURNING IT ON..." if Mods.manager.restart_required or Mods.applying else "INSTALLED %s. IT IS ON.") % j.release.version
		"failed": return "FAILED: " + j.error.get_slice("\n", 0)
		"cancelled": return "CANCELLED" + (": " + j.error if j.error != "cancelled" else "")
	return j.state.to_upper()

static func status_label(service: WorkshopService, it: WorkshopItem) -> String:
	var st := service.status(it)
	if st == "update": return "UPDATE " + it.latest_compatible(service.manager.game_version, service.manager.api_version).version
	if st in ["installed", "newer"]: return "INSTALLED " + service.have_version(it.id)
	return WorkshopService.STATUS_TEXT.get(st, "")

static func size_text(b: int) -> String:
	if b >= 1048576: return "%.1f MB" % (b / 1048576.0)
	if b >= 1024: return "%d KB" % int(ceil(b / 1024.0))
	return "%d B" % b

## The icon (downloaded once, then from the cache) over a tile in the type's colour with initials.
func _tile(it: WorkshopItem, sz: float) -> Control:
	var tile := M._ltr(Panel.new()) as Panel
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.size = Vector2(sz, sz)
	tile.custom_minimum_size = tile.size
	var col: Color = M.TYPE_COLOR.get(it.type, Color8(120, 130, 140))
	tile.add_theme_stylebox_override("panel", M._box(col.darkened(0.45), col.lightened(0.2), int(sz * 0.18), 2))
	var words := it.name.split(" ", false)
	var ini := (words[0].left(1) + (words[1].left(1) if words.size() > 1 else words[0].substr(1, 1))).to_upper() if not words.is_empty() else "?"
	var l := M._label(ini, int(sz * 0.4), Vector2.ZERO, Vector2(sz, sz), HORIZONTAL_ALIGNMENT_CENTER)
	l.add_theme_color_override("font_color", col.lightened(0.55))
	tile.add_child(l)
	if it.icon_url != "": _load_image(it.icon_url, it, tile, Vector2(sz - 6, sz - 6), Vector2(3, 3))
	return tile

func _load_image(url: String, it: WorkshopItem, into: Control, sz: Vector2, pos := Vector2.ZERO) -> void:
	var tex := await ws.image(url, it)
	if tex == null or not is_instance_valid(into): return
	var tr := M._ltr(TextureRect.new()) as TextureRect
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.position = pos
	tr.size = sz
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in into.get_children():
		if c is Label: c.visible = false
	into.add_child(tr)

# ---------------------------------------------------------------- the selected mod
func _show_detail() -> void:
	for box in [_head_chips, _head_icon, _actions, _shots, _versions]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	var it := ws.item(_selected) if _selected != "" else null
	_primary.visible = it != null
	_notice_box.visible = false
	_progress_box.visible = false
	if it == null:
		_head_name.text = "No mod selected"
		_head_sub.text = ""
		_desc.text = ""
		_info.text = ""
		return
	_head_icon.add_child(_tile(it, 64))
	_head_name.text = it.name
	var have := ws.have_version(it.id)
	var latest := it.latest()
	_head_sub.text = "v%s    by %s%s" % [latest.version if latest else "?", it.display_authors(), ("    updated " + it.updated()) if it.updated() != "" else ""]
	_head_chips.add_child(M._chip(it.type.replace("_", " ").to_upper(), M.TYPE_COLOR.get(it.type, Color.GRAY)))
	var sl := status_label(ws, it)
	if sl != "": _head_chips.add_child(M._chip(sl, STATUS_COLOR.get(ws.status(it), Color.WHITE)))
	var rv := review_chip(it, latest)
	if not rv.is_empty(): _head_chips.add_child(M._chip(rv.text, rv.color))
	if ws.is_favorite(it.id): _head_chips.add_child(M._chip("FAVORITE", Color(1, 0.85, 0.4)))
	var n := notice(ws, it)
	_notice_box.visible = n.text != ""
	_notice.text = n.text
	var nc: Color = n.color
	var sb := M._box(Color(nc.r * 0.22, nc.g * 0.22, nc.b * 0.22, 0.9), nc, 6, 2)
	sb.set_content_margin_all(8)
	_notice_box.add_theme_stylebox_override("panel", sb)
	_show_job(ws.downloader.job_of(it.id))
	_desc.text = (it.description if it.description != "" else it.summary)
	for url in it.screenshots:
		var b := M._ltr(Button.new()) as Button
		b.custom_minimum_size = Vector2(132, 74)
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_filter = Control.MOUSE_FILTER_PASS
		b.add_theme_stylebox_override("normal", M._box(Color(0.05, 0.1, 0.18, 0.9), Color(0.35, 0.6, 0.85, 0.7), 4, 1))
		b.pressed.connect(_show_shot.bind(url, it))
		_shots.add_child(b)
		_load_image(url, it, b, Vector2(128, 70), Vector2(2, 2))
	_shots.visible = not it.screenshots.is_empty()
	_info.text = info_text(ws, it)
	_build_versions(it)
	var act := primary_action(ws, it)
	_primary.text = act
	_primary.disabled = not act in ["INSTALL", "ENABLE", "DISABLE"] and not act.begins_with("UPDATE")
	_primary.modulate = Color(0.7, 1.3, 0.7) if act == "INSTALL" or act.begins_with("UPDATE") else Color.WHITE
	_actions.add_child(M._button("UNFAVORITE" if ws.is_favorite(it.id) else "FAVORITE", 126, func():
		ws.set_favorite(it.id, not ws.is_favorite(it.id))
		_refresh(), 40))
	if have != "" and act.begins_with("UPDATE"):
		var on: bool = Mods.manager.config.is_enabled(it.id, true)
		_actions.add_child(M._button("DISABLE" if on else "ENABLE", 100, func(): Mods.manager.set_enabled(it.id, not on), 40))
	if have != "" and ws.status(it) != "builtin":
		_actions.add_child(M._button("UNINSTALL", 112, _confirm_uninstall.bind(it), 40))
	_actions.add_child(M._button("REPORT", 92, _open_report.bind(it), 40))

## The main action for a listed mod.
static func primary_action(service: WorkshopService, it: WorkshopItem) -> String:
	var j := service.downloader.job_of(it.id)
	if j and not j.finished(): return "DOWNLOADING..."
	match service.status(it):
		"builtin": return "BUILT INTO THE GAME"
		"blocked": return "BLOCKED"
		"update": return "UPDATE TO " + it.latest_compatible(service.manager.game_version, service.manager.api_version).version
		"installed", "newer": return "DISABLE" if service.manager.config.is_enabled(it.id, true) else "ENABLE"
		"withdrawn": return "WITHDRAWN"
		"incompatible": return "NOT FOR THIS GAME VERSION"
	return "INSTALL"

## The review of a release, as a chip: data mods carry no code; code mods are reviewed or not.
static func review_chip(it: WorkshopItem, r: WorkshopItem.Release) -> Dictionary:
	if r == null: return {}
	if not it.runs_code(): return {"text": "NO CODE", "color": Color8(110, 225, 110)}
	match r.review_status:
		"reviewed": return {"text": "REVIEWED", "color": Color8(110, 225, 110)}
		"rejected": return {"text": "REVIEW FAILED", "color": Color8(255, 90, 80)}
	return {"text": "RUNS CODE, NOT REVIEWED", "color": Color8(255, 190, 70)}

## What stops the mod or what the player should know, coloured. {text, color}
static func notice(service: WorkshopService, it: WorkshopItem) -> Dictionary:
	var mgr := service.manager
	var st := service.status(it)
	var latest := it.latest_compatible(mgr.game_version, mgr.api_version)
	var r := latest if latest else it.latest()
	if st == "blocked":
		var why := service.blocked_reason(it, r) if r else ""
		if why == "": why = WorkshopIndex.match_blocklist(service.blocklist(), it.id, service.have_version(it.id), str(service.installed.get(it.id, {}).get("sha256", "")))
		return {"text": "[b]Blocked by the Workshop's moderators:[/b] %s\nIt cannot be installed%s." % [why, ", and the copy you have is switched off at the next start" if service.have_version(it.id) != "" else ""], "color": Color8(255, 106, 90)}
	if st == "withdrawn": return {"text": "[b]Withdrawn by its author or the moderators:[/b] %s" % (r.withdrawn if r else ""), "color": Color8(255, 140, 80)}
	if st == "incompatible" and r:
		return {"text": "[b]Not for this game version.[/b] It needs game %s and API %s; this is %s, API %s." % [r.game_version, r.api_version, mgr.game_version, mgr.api_version], "color": Color8(160, 168, 178)}
	if it.runs_code():
		var t := "[b]Runs its own code.[/b] Code mods are not sandboxed: they can read and change your files and saves and use the network, like the game can. "
		match r.review_status if r else "":
			"reviewed": t += "A moderator (%s) read the code of version %s%s. That is a person's reading, not a guarantee." % [r.review_by, r.version, (": " + r.review_notes) if r.review_notes != "" else ""]
			"rejected": t += "[color=#ff6a5a]A moderator's review of version %s found a problem%s.[/color]" % [r.version, (": " + r.review_notes) if r.review_notes != "" else ""]
			_: t += "Nobody has reviewed this version. The Workshop's automatic checks only prove the file matches its listing, not that its code is safe. Install it only if you trust its author."
		return {"text": t, "color": Color8(255, 190, 70)}
	if service.pending.has(it.id) and mgr.restart_required:
		var why := Mods.apply_blocker()
		return {"text": "[b]%s[/b]" % ("The change waits: " + why if why != "" else ("Applying the change..." if Mods.applying or Mods.auto_apply else "Not applied yet: press APPLY.")), "color": Color8(90, 170, 255)}
	return {"text": "", "color": Color.WHITE}

## Details: id, licence, versions it needs, what it requires / works with / conflicts with (and
## whether the player has them), links.
static func info_text(service: WorkshopService, it: WorkshopItem) -> String:
	var mgr := service.manager
	var r := it.latest_compatible(mgr.game_version, mgr.api_version)
	if r == null: r = it.latest()
	var t := "[color=#9fb7d0]Id: %s    Licence: %s\n" % [it.id, it.license if it.license != "" else "not given"]
	if r:
		t += "Needs game %s, API %s    Download: %s\n" % [r.game_version, r.api_version, size_text(r.size)]
		if not r.dependencies.is_empty(): t += "Requires: " + _deps(service, r.dependencies) + "\n"
		if not r.optional_dependencies.is_empty(): t += "Works with: " + _deps(service, r.optional_dependencies) + "\n"
		if not r.conflicts.is_empty(): t += "Conflicts with: " + M._pairs(r.conflicts) + "\n"
	if not it.tags.is_empty(): t += "Tags: " + ", ".join(it.tags) + "\n"
	var p := service.provider(it.provider_id)
	t += "Source list: %s\n" % (p.title if p else it.provider_id)
	t += "[/color]"
	var links := []
	if it.source != "": links.append("[url=%s]Source code[/url]" % it.source)
	if it.homepage != "": links.append("[url=%s]Homepage[/url]" % it.homepage)
	var page := p.page_url(service.index_of(it), it) if p else ""
	if page != "": links.append("[url=%s]Registry entry[/url]" % page)
	if not links.is_empty(): t += "[color=#7fc8ff]" + "    ".join(PackedStringArray(links)) + "[/color]\n"
	t += "[color=#8090a0]No ratings or download counts: the community registry has no server to keep them.[/color]"
	return t.strip_edges()

static func _deps(service: WorkshopService, d: Dictionary) -> String:
	var out := []
	for id in d:
		var have := service.have_version(str(id))
		var where := ("you have %s" % have) if have != "" else ("in the Workshop" if service.item(str(id)) else "not in the Workshop")
		out.append("%s %s (%s)" % [id, d[id], where])
	return ", ".join(PackedStringArray(out))

## VERSIONS: every listed version (date, size, review, changelog; INSTALL an older one) and the
## copies the mod manager kept at updates (RESTORE, no network).
func _build_versions(it: WorkshopItem) -> void:
	var head := M._label("VERSIONS", 17, Vector2.ZERO, Vector2(200, 26))
	head.custom_minimum_size = head.size
	_versions.add_child(head)
	var have := ws.have_version(it.id)
	var busy := ws.downloader.job_of(it.id) != null and not ws.downloader.job_of(it.id).finished()
	for r in it.releases:
		var row := M._ltr(HBoxContainer.new()) as HBoxContainer
		row.name = "V_" + r.version.replace(".", "_")
		row.add_theme_constant_override("separation", 6)
		var bits := ["%s    %s    %s" % [r.version, r.released, size_text(r.size)]]
		if it.runs_code(): bits.append({"reviewed": "reviewed", "rejected": "review failed"}.get(r.review_status, "not reviewed"))
		if r.is_withdrawn(): bits.append("withdrawn")
		if not r.compatible(Mods.manager.game_version, Mods.manager.api_version): bits.append("not for this game")
		var why := ws.blocked_reason(it, r)
		if why != "": bits.append("blocked")
		var l := M._label("    ".join(PackedStringArray(bits)), 13, Vector2.ZERO, Vector2(panel_w - 160, 34))
		l.custom_minimum_size = l.size
		row.add_child(l)
		if r.version == have:
			row.add_child(M._chip("INSTALLED", STATUS_COLOR.installed, 11))
		elif not r.is_withdrawn() and why == "" and r.compatible(Mods.manager.game_version, Mods.manager.api_version) and not busy and ws.status(it) != "builtin":
			var b := M._button("INSTALL", 100, _install.bind(it, r.version), 34)
			b.add_theme_font_size_override("font_size", 14)
			row.add_child(b)
		_versions.add_child(row)
		if r.changelog != "" or r.is_withdrawn():
			var cl := M._rich(14, panel_w - 60)
			cl.text = "[color=#b8c8d8]%s[/color]%s" % [r.changelog, ("\n[color=#ff8c50]Withdrawn: %s[/color]" % r.withdrawn) if r.is_withdrawn() else ""]
			_versions.add_child(cl)
	for k in ws.backups(it.id):
		var row := M._ltr(HBoxContainer.new()) as HBoxContainer
		row.name = "Kept_" + str(k.version).replace(".", "_")
		var l := M._label("%s    kept copy from %s" % [k.version, Time.get_date_string_from_unix_time(int(k.time))], 13, Vector2.ZERO, Vector2(panel_w - 160, 34))
		l.custom_minimum_size = l.size
		row.add_child(l)
		var b := M._button("RESTORE", 100, _restore.bind(it, str(k.path), str(k.version)), 34)
		b.add_theme_font_size_override("font_size", 14)
		row.add_child(b)
		_versions.add_child(row)

func _show_job(j: WorkshopDownloader.Job) -> void:
	_progress_box.visible = j != null and j.state != "done"
	if not _progress_box.visible: return
	_progress_text.text = job_text(j)
	_progress.value = j.fraction() if j.state == "downloading" else (1.0 if j.state in ["verifying", "installing"] else 0.0)
	_progress_btn.text = "RETRY" if j.state in ["failed", "cancelled"] else "CANCEL"
	_progress_btn.disabled = j.state in ["verifying", "installing"]

func _on_job(j: WorkshopDownloader.Job) -> void:
	if _job_states.get(j.item.id) != j.state:
		_job_states[j.item.id] = j.state
		_refresh()
		return
	if _row_subs.has(j.item.id) and is_instance_valid(_row_subs[j.item.id]): (_row_subs[j.item.id] as Label).text = job_text(j)
	if j.item.id == _selected: _show_job(j)

func _on_queue_finished() -> void:
	_refresh()
	# the installs apply by themselves (Mods.auto_apply); the list shows them on once they have

func _on_restart_changed(_r: bool) -> void:
	_refresh()

# ---------------------------------------------------------------- actions
func _on_primary() -> void:
	var it := ws.item(_selected)
	if it == null: return
	var act := primary_action(ws, it)
	if act == "INSTALL" or act.begins_with("UPDATE"): _install(it, "")
	elif act == "ENABLE": Mods.manager.set_enabled(it.id, true)
	elif act == "DISABLE": Mods.manager.set_enabled(it.id, false)

## INSTALL / UPDATE / an older version: plans it (dependencies, conflicts), says what stops it,
## asks before any mod that runs code, then queues the downloads.
func _install(it: WorkshopItem, version: String) -> void:
	var plan := ws.plan_install(it.id, version)
	if not plan.ok:
		msg("CANNOT INSTALL", "\n".join(plan.problems))
		return
	var lines := PackedStringArray()
	for s in plan.steps: lines.append("%s %s (%s)" % [(s.item as WorkshopItem).name, (s.release as WorkshopItem.Release).version, size_text((s.release as WorkshopItem.Release).size)])
	var what := ("This installs:\n" + "\n".join(lines) + "\n") if plan.steps.size() > 1 else ""
	if not plan.code.is_empty():
		confirm("THIS MOD RUNS CODE", install_warning(ws, plan) + ("\n" + what if what != "" else ""),
			func(): _queue(plan, true), "TRUST & INSTALL", "CANCEL")
	elif what != "":
		confirm("INSTALL", what + "Total %s." % size_text(plan.bytes), func(): _queue(plan, false), "INSTALL ALL", "CANCEL")
	else:
		_queue(plan, false)

## The warning before installing code (also used by tests).
static func install_warning(service: WorkshopService, plan: Dictionary) -> String:
	var names := []
	var reviews := []
	for s in plan.steps:
		var sit: WorkshopItem = s.item
		if not sit.runs_code(): continue
		var r: WorkshopItem.Release = s.release
		names.append("%s %s" % [sit.name, r.version])
		reviews.append("%s: %s" % [sit.name, {"reviewed": "reviewed by " + r.review_by, "rejected": "a review found a problem"}.get(r.review_status, "not reviewed")])
	return ("%s runs its own code. Mods are not sandboxed: code can read and change your files and saves and use the network, like the game can. " +
		"The Workshop's checks prove the file is the one listed, not that its code is safe.\nReview: %s.\nInstall only if you trust the author. Trust applies to this exact version.") % [
		", ".join(PackedStringArray(names)), "; ".join(PackedStringArray(reviews))]

func _queue(plan: Dictionary, trust: bool) -> void:
	ws.downloader.enqueue(plan, trust)
	_refresh()

func _on_progress_btn() -> void:
	var j := ws.downloader.job_of(_selected)
	if j == null: return
	if j.state in ["failed", "cancelled"]: ws.downloader.retry(j)
	else: ws.downloader.cancel(j)
	_refresh()

func _confirm_uninstall(it: WorkshopItem) -> void:
	confirm("UNINSTALL?", "%s moves to the mods' .trash folder. Its saved data stays, and items of it in your save are kept until it comes back. It is removed at the next start." % it.name,
		func():
			ws.uninstall(it.id)
			_refresh(), "UNINSTALL", "KEEP")

func _restore(it: WorkshopItem, path: String, version: String) -> void:
	confirm("RESTORE %s?" % version, "Puts back the copy of %s %s the game kept when it was updated (no download). The current version is kept in its turn." % [it.name, version],
		func():
			var res := ws.restore_backup(it.id, path)
			if res.get("ok", false): _refresh()
			else: msg("RESTORE", str(res.get("message", "")))
			_refresh(), "RESTORE", "CANCEL")

## REPORT: the reasons, then the registry's report form in the browser (filled in). The game sends
## nothing by itself; the player needs a GitHub account.
func _open_report(it: WorkshopItem) -> void:
	_close_overlay()
	var v := _overlay_box("REPORT %s" % it.name.to_upper(), "Why? This opens the community registry's report form in your browser, filled in; you send it with a GitHub account. The game sends nothing by itself.")
	for reason in REPORT_REASONS:
		v.add_child(M._button(reason.to_upper(), 520, func():
			var url := report_url(ws, it, reason)
			_close_overlay()
			if url == "": msg("REPORT", "This source has no report form.")
			else: OS.shell_open(url), 40))
	v.add_child(M._button("CANCEL", 160, _close_overlay, 40))

static func report_url(service: WorkshopService, it: WorkshopItem, reason: String) -> String:
	var p := service.provider(it.provider_id)
	if p == null: return ""
	var have := service.have_version(it.id)
	return p.report_url(service.index_of(it), it, have if have != "" else (it.latest().version if it.latest() else ""), reason)

func _on_publish() -> void:
	var urls := []
	for p in ws.providers:
		var u := p.publish_url(ws.indexes.get(p.id))
		if u != "": urls.append(u)
	if urls.is_empty():
		msg("PUBLISH A MOD", "No source here takes submissions.")
		return
	confirm("PUBLISH A MOD", "Mods are published with the CoMI Mod SDK (sdk/ in the game's repository) and a pull request to the community registry on GitHub. This opens the guide in your browser.",
		func(): OS.shell_open(str(urls[0])), "OPEN THE GUIDE", "CANCEL")

func _on_refresh() -> void:
	if not ws.refreshing: ws.refresh()
	_update_status()

func _on_link(meta: Variant) -> void:
	var u := str(meta)
	if u.begins_with("https://"): OS.shell_open(u)

func _show_shot(url: String, it: WorkshopItem) -> void:
	_close_overlay()
	var b := M._ltr(Button.new()) as Button
	b.name = "Shot"
	b.position = C + Vector2(-420, -250)
	b.size = Vector2(840, 480)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("normal", M._box(Color(0, 0, 0, 0.92), Color(0.35, 0.6, 0.85, 0.9), 8, 2))
	b.add_theme_stylebox_override("hover", b.get_theme_stylebox("normal"))
	b.add_theme_stylebox_override("pressed", b.get_theme_stylebox("normal"))
	b.pressed.connect(_close_overlay)
	_overlay = b
	_ui.add_child(b)
	_load_image(url, it, b, Vector2(824, 464), Vector2(8, 8))

func _overlay_box(title: String, text: String) -> VBoxContainer:
	var box := M._ltr(PanelContainer.new()) as PanelContainer
	box.name = "Overlay"
	box.position = C + Vector2(-290, -230)
	box.custom_minimum_size = Vector2(580, 0)
	var sb := M._box(Color(0.02, 0.05, 0.1, 0.97), Color(0.95, 0.65, 0.2, 0.9), 8, 3)
	sb.set_content_margin_all(16)
	box.add_theme_stylebox_override("panel", sb)
	var v := M._ltr(VBoxContainer.new()) as VBoxContainer
	v.add_theme_constant_override("separation", 6)
	box.add_child(v)
	var head := M._label(title, 20, Vector2.ZERO, Vector2(540, 30))
	head.custom_minimum_size = head.size
	v.add_child(head)
	var t := M._rich(14, 540)
	t.text = text
	v.add_child(t)
	_overlay = box
	_ui.add_child(box)
	return v

func _close_overlay() -> void:
	if _overlay and is_instance_valid(_overlay): _overlay.queue_free()
	_overlay = null

func _pulse_restart(on: bool) -> void:
	if _restart_tw: _restart_tw.kill()
	_restart_tw = null
	_restart_btn.modulate = Color.WHITE
	for st in ["normal", "hover"]:
		var sb := _restart_btn.get_theme_stylebox(st).duplicate() as StyleBoxTexture
		sb.texture = NGUIView.sprite_tex("CommonUI", "PUTONG-1" if on else "PUTONG")
		_restart_btn.add_theme_stylebox_override(st, sb)
	if not on: return
	_restart_tw = _restart_btn.create_tween().set_loops()
	_restart_tw.tween_property(_restart_btn, "modulate", Color(1.3, 1.3, 1.3), 0.55).set_trans(Tween.TRANS_SINE)
	_restart_tw.tween_property(_restart_btn, "modulate", Color.WHITE, 0.55).set_trans(Tween.TRANS_SINE)

## APPLY: applies pending changes now (installs also apply by themselves when they finish).
func _on_restart() -> void:
	Mods.apply_changes()

## Installs, updates and on/off applied (or waiting, or a mod that failed to load: said once).
func _on_applied(s: Dictionary) -> void:
	_refresh()
	if s.has("message"): msg("MODS", str(s.message))
	elif not (s.get("failed", []) as Array).is_empty():
		msg("MODS", "Could not load: %s. The Mod Manager shows why." % ", ".join(PackedStringArray(s.failed)))

func _on_click(name: String, path: String) -> void:
	if name == "Button" and Screen.owner_name(path) == "Button_Top_Back": on_back()

func on_back() -> void:
	if _overlay and is_instance_valid(_overlay):
		_close_overlay()
		return
	Game.goto("mods")
