extends Screen
## Modding M9: the Mod Manager (a port addition, opened from the MODS card of the main map). Built
## on the original RoomUI frame like the LAN screen, with the menus' buttons (CommonUI PUTONG) and font.
##
## Bottom-left: WORKSHOP opens the community mods (workshop.gd).
## Left: every mod found (built-in and the player's), in load order, as cards: icon, name, version,
## type and a coloured state. Right: the selected mod: a header (icon, name, author, type), what it
## needs from the player (trust, why it cannot load), one main action (TRUST & ENABLE, ENABLE or
## DISABLE), the details, its settings, and UP / DOWN (order), LOG, UNTRUST, DELETE. Top: a banner
## when something waits (changes being applied, safe mode, missing mods). Bottom: IMPORT (the system
## file picker on Android, the file dialog on PC), PROFILES, SAFE MODE and APPLY.
##
## ON/OFF, order, trust, import, delete, profiles and safe mode apply in this session, a frame after
## they are made (Mods.apply_changes reloads every mod): no restart. APPLY does it at once by hand.
## During a match or in a LAN room changes wait, and apply when the player is back in the menus.
##
## Every Control here is made left-to-right before it is placed: in an RTL locale (Arabic) Godot
## mirrors positions and box order of controls that inherit the locale's direction.

const C := Vector2(480, 320)
const LIST_W := 392.0
const ROW_H := 66.0
const PANEL_W := 470.0
const LAYOUT_TOP := 52.0       # _ui y of the title row (the layouts here span y 52..604, x C.x +-W/2)
const LAYOUT_BOTTOM := 604.0   # _ui y under the bottom buttons
const LAYOUT_MAX_W := 1240.0
const STATE_COLOR := {"ready": Color8(110, 225, 110), "loaded": Color8(110, 225, 110), "disabled": Color8(160, 168, 178),
	"needs trust": Color8(255, 190, 70), "blocked": Color8(255, 140, 80), "invalid": Color8(255, 90, 80),
	"failed": Color8(255, 90, 80), "shut down": Color8(160, 168, 178), "discovered": Color8(190, 200, 210),
	"resolved": Color8(150, 200, 255), "mounted": Color8(150, 200, 255)}
const TYPE_COLOR := {"data": Color8(70, 200, 110), "content": Color8(40, 170, 240), "script": Color8(250, 150, 40),
	"overhaul": Color8(170, 110, 250), "total_conversion": Color8(240, 80, 90)}
const RED := "ff6a5a"
const AMBER := "ffcc66"

var _ui: Control
var _status: Label
var _banner: Panel
var _list: VBoxContainer
var _list_scroll: ScrollContainer
var _head_icon: Control
var _head_name: Label
var _head_sub: Label
var _head_chips: HBoxContainer
var _notice: RichTextLabel
var _notice_box: PanelContainer
var _detail: RichTextLabel
var _settings: VBoxContainer
var _primary: Button
var _actions: HBoxContainer
var _bottom: HBoxContainer
var _restart_btn: Button
var _restart_tw: Tween
var _selected := ""
var _picker: FileDialog
var _profile_box: Control
var _icons := {}   # id -> Texture2D or null (the mod's own icon, read once)
var layout_w := 880.0          # the layout's width in _ui units: the screen's width allows more
var list_w := LIST_W
var panel_w := PANEL_W

func _ready() -> void:
	open_view("res://game/ui/ngui/RoomUI.json", "UI Root", ["Panel - MacOSLoading", "CommonPopPanel"])
	view.show_node(view.find_path("Label - Wait"), false)
	for p in ["Panel - Middle_Room/Blue Team", "Panel - Middle_Room/Red Team", "Label - PlayModeName"]:
		view.show_node(view.find_path(p), false)
	_build()
	Mods.manager.restart_required_changed.connect(func(_r): _refresh())
	Mods.manager.mod_changed.connect(func(_id): _refresh())
	Mods.changes_applied.connect(_on_applied)
	_refresh()

# ---------------------------------------------------------------- widgets
## Left-to-right before anything else (see the header).
static func _ltr(c: Control) -> Control:
	c.layout_direction = Control.LAYOUT_DIRECTION_LTR
	return c

static func _box(bg: Color, border := Color(0, 0, 0, 0), radius := 8, width := 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width if border.a > 0.0 else 0)
	sb.set_corner_radius_all(radius)
	return sb

## Places a screen's _ui (laid out around C, LAYOUT_TOP..LAYOUT_BOTTOM high) in the space under the
## top bar, scaled up to fill its height (text grows with it), and returns how wide the layout may
## be in _ui units: the room's frame is hidden, the panels use the screen's width.
static func fit_ui(ui: Control, scr: Screen) -> float:
	var vs := scr.get_viewport_rect().size
	var px := vs.y / maxf(scr.view.vh, 1.0)        # viewport units per NGUI pixel
	var top := 104.0 * px                           # under the top bar
	var k := clampf((vs.y - 8.0 * px - top) / (LAYOUT_BOTTOM - LAYOUT_TOP), 1.0, 1.25)
	var origin := Vector2(vs.x * 0.5 - C.x * k, top - LAYOUT_TOP * k)   # where _ui's (0, 0) goes
	var parent := ui.get_parent() as Control
	var pt := parent.get_global_transform() if parent else Transform2D()
	var ps := pt.get_scale()
	ui.scale = Vector2(k / ps.x, k / ps.y)
	ui.position = pt.affine_inverse() * origin
	return clampf((vs.x - 72.0 * px) / k, 880.0, LAYOUT_MAX_W)

## Hides RoomUI's 960-wide frame the screens used to sit in: the panels draw their own boxes.
static func hide_room_frame(v: NGUIView) -> void:
	var frame := v.find_path("Panel - Middle_Room/Sprite - bg")
	if frame != "": v.show_node(frame, false)

func _build() -> void:
	var mid := view.node(view.find_path("Panel - Middle_Room"))
	hide_room_frame(view)
	_ui = _ltr(Control.new())
	_ui.name = "ModsUI"
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.z_as_relative = false
	_ui.z_index = 1500
	_ui.size = C * 2.0
	(mid if mid else self).add_child(_ui)
	layout_w = fit_ui(_ui, self)
	view.relaid_out.connect(func(): fit_ui(_ui, self))
	list_w = roundf(LIST_W + (layout_w - 880.0) * 0.4)
	panel_w = layout_w - list_w - 18.0
	var hw := layout_w * 0.5
	_ui.add_child(_label("MODS", 28, C + Vector2(-hw, -256), Vector2(150, 40)))
	# the banner: what waits for the player (restart, safe mode, missing mods), else a summary
	_banner = _ltr(Panel.new())
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.position = C + Vector2(-hw + 160.0, -258)
	_banner.size = Vector2(layout_w - 160.0, 44)
	_ui.add_child(_banner)
	_status = _label("", 15, Vector2(12, 0), Vector2(layout_w - 184.0, 44), HORIZONTAL_ALIGNMENT_RIGHT)
	_status.clip_text = false
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.max_lines_visible = 2
	_banner.add_child(_status)
	# left: the mods, as cards in a scrolling list
	var lp := _panel(C + Vector2(-hw, -208), Vector2(list_w + 16, 424))
	_ui.add_child(lp)
	_list_scroll = _ltr(ScrollContainer.new())
	_list_scroll.position = Vector2(8, 8)
	_list_scroll.size = Vector2(list_w, 408)
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_scroll.scroll_deadzone = 10   # a tap selects, a drag scrolls (touch)
	lp.add_child(_list_scroll)
	_list = _ltr(VBoxContainer.new())
	_list.custom_minimum_size = Vector2(list_w - 12, 0)
	_list.add_theme_constant_override("separation", 6)
	_list_scroll.add_child(_list)
	# right: the selected mod
	var dp := _panel(C + Vector2(-hw + list_w + 18.0, -208), Vector2(panel_w, 424))
	_ui.add_child(dp)
	_head_icon = _ltr(Control.new())
	_head_icon.position = Vector2(14, 12)
	_head_icon.size = Vector2(64, 64)
	_head_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dp.add_child(_head_icon)
	_head_name = _label("", 24, Vector2(90, 6), Vector2(panel_w - 104.0, 32))
	dp.add_child(_head_name)
	_head_sub = _label("", 15, Vector2(90, 36), Vector2(panel_w - 104.0, 20))
	_head_sub.modulate = Color(0.72, 0.82, 0.95)
	dp.add_child(_head_sub)
	_head_chips = _ltr(HBoxContainer.new())
	_head_chips.position = Vector2(90, 58)
	_head_chips.size = Vector2(panel_w - 104.0, 22)
	_head_chips.add_theme_constant_override("separation", 6)
	_head_chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dp.add_child(_head_chips)
	var scroll := _ltr(ScrollContainer.new())
	scroll.position = Vector2(12, 88)
	scroll.size = Vector2(panel_w - 24, 214)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_deadzone = 10
	dp.add_child(scroll)
	var col := _ltr(VBoxContainer.new())
	col.custom_minimum_size = Vector2(panel_w - 40, 0)
	col.add_theme_constant_override("separation", 8)
	scroll.add_child(col)
	_notice_box = _ltr(PanelContainer.new())
	_notice = _rich(16, panel_w - 64)
	_notice_box.add_child(_notice)
	col.add_child(_notice_box)
	_detail = _rich(16, panel_w - 64)
	col.add_child(_detail)
	_settings = _ltr(VBoxContainer.new())
	_settings.add_theme_constant_override("separation", 6)
	col.add_child(_settings)
	_primary = _button("", panel_w - 24, _on_primary, 50)
	dp.add_child(_primary)
	_primary.position = Vector2(12, 308)
	_actions = _ltr(HBoxContainer.new())
	_actions.position = Vector2(12, 364)
	_actions.size = Vector2(panel_w - 24, 46)
	_actions.add_theme_constant_override("separation", 6)
	dp.add_child(_actions)
	# bottom: the whole collection
	_bottom = _ltr(HBoxContainer.new())
	_bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	_bottom.position = C + Vector2(-hw - 10.0, 226)
	_bottom.size = Vector2(layout_w + 20.0, 56)
	_bottom.add_theme_constant_override("separation", 10)
	_ui.add_child(_bottom)
	var workshop := _button("WORKSHOP", 150, func(): Game.goto("workshop"))
	workshop.name = "WorkshopButton"
	_bottom.add_child(workshop)
	_bottom.add_child(_button("IMPORT", 150, _on_import))
	_bottom.add_child(_button("PROFILES", 150, _toggle_profiles))
	_bottom.add_child(_button("SAFE MODE", 150, _on_safe_mode))
	_restart_btn = _button("APPLY", 150, _on_restart)
	_bottom.add_child(_restart_btn)
	if not OS.has_feature("mobile"): _bottom.add_child(_button("FOLDER", 150, func(): OS.shell_open(ProjectSettings.globalize_path(Mods.manager.user_dir))))

## Shared with the Workshop screen (workshop.gd), as are _label, _rich, _chip and _button.
static func _panel(pos: Vector2, sz: Vector2) -> Panel:
	var p := _ltr(Panel.new()) as Panel
	p.position = pos
	p.size = sz
	p.add_theme_stylebox_override("panel", _box(Color(0.02, 0.05, 0.1, 0.74), Color(0.35, 0.6, 0.85, 0.7), 8, 2))
	return p

static func _label(t: String, fs: int, pos: Vector2, sz: Vector2, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := _ltr(Label.new()) as Label
	l.clip_text = true
	l.text = t
	l.position = pos
	l.size = sz
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", NGUIView.font(null))
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 5)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

static func _rich(fs: int, w := PANEL_W - 64) -> RichTextLabel:
	var r := _ltr(RichTextLabel.new()) as RichTextLabel
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.mouse_filter = Control.MOUSE_FILTER_PASS
	r.custom_minimum_size = Vector2(w, 0)
	r.add_theme_font_override("normal_font", NGUIView.font(null))
	r.add_theme_font_override("bold_font", NGUIView.font(null))
	r.add_theme_font_size_override("normal_font_size", fs)
	r.add_theme_font_size_override("bold_font_size", fs + 2)
	return r

## A small coloured tag ("OVERHAUL", "NEEDS TRUST").
static func _chip(t: String, col: Color, fs := 12) -> PanelContainer:
	var p := _ltr(PanelContainer.new()) as PanelContainer
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := _box(Color(col.r * 0.25, col.g * 0.25, col.b * 0.25, 0.9), col, 6, 1)
	sb.content_margin_left = 7; sb.content_margin_right = 7
	sb.content_margin_top = 1; sb.content_margin_bottom = 1
	p.add_theme_stylebox_override("panel", sb)
	var l := _ltr(Label.new()) as Label
	l.text = t
	l.add_theme_font_override("font", NGUIView.font(null))
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col.lightened(0.25))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	return p

## The mod's own icon (its manifest "icon", read from its package) or a tile in its type's colour
## with its initials.
func _icon(e: ModEntry, sz: float) -> Control:
	var tile := _ltr(Panel.new()) as Panel
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.size = Vector2(sz, sz)
	tile.custom_minimum_size = tile.size
	var col: Color = TYPE_COLOR.get(e.manifest.type if e.manifest else "", Color8(120, 130, 140))
	tile.add_theme_stylebox_override("panel", _box(col.darkened(0.45), col.lightened(0.2), int(sz * 0.18), 2))
	var tex := _mod_texture(e)
	if tex:
		var tr := _ltr(TextureRect.new()) as TextureRect
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.position = Vector2(3, 3)
		tr.size = Vector2(sz - 6, sz - 6)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(tr)
	else:
		var words := mod_name(e).split(" ", false)
		var ini := (words[0].left(1) + (words[1].left(1) if words.size() > 1 else words[0].substr(1, 1))).to_upper() if not words.is_empty() else "?"
		var l := _label(ini, int(sz * 0.4), Vector2.ZERO, Vector2(sz, sz), HORIZONTAL_ALIGNMENT_CENTER)
		l.add_theme_color_override("font_color", col.lightened(0.55))
		tile.add_child(l)
	return tile

func _mod_texture(e: ModEntry) -> Texture2D:
	if _icons.has(e.id): return _icons[e.id]
	var tex: Texture2D = null
	var inside := ""
	if e.manifest and e.manifest.icon != "" and e.package:   # a pack keeps its files under mods/<id>/
		inside = e.package.manifest_rel.get_base_dir().path_join(e.manifest.icon) if e.package.manifest_rel.contains("/") else e.manifest.icon
	if inside != "" and e.package.has_file(inside):
		var bytes := e.package.read_bytes(inside, 2097152)
		var img := Image.new()
		var ext := e.manifest.icon.get_extension().to_lower()
		var err := ERR_FILE_UNRECOGNIZED
		match ext:
			"png": err = img.load_png_from_buffer(bytes)
			"jpg", "jpeg": err = img.load_jpg_from_buffer(bytes)
			"webp": err = img.load_webp_from_buffer(bytes)
		if err == OK and not img.is_empty(): tex = ImageTexture.create_from_image(img)
	_icons[e.id] = tex
	return tex

## A CommonUI button (PUTONG, pressed PUTONG-1) with the menus' font, as on the LAN screen.
static func _button(t: String, w: float, cb: Callable, h := 52.0) -> Button:
	var b := _ltr(Button.new()) as Button
	b.text = t
	b.custom_minimum_size = Vector2(w, h)
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = true
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := StyleBoxTexture.new()
		sb.texture = NGUIView.sprite_tex("CommonUI", "PUTONG-1" if st == "pressed" else "PUTONG")
		for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]: sb.set_texture_margin(side, 15)
		sb.content_margin_left = 8; sb.content_margin_right = 8
		if st == "disabled": sb.modulate_color = Color(0.5, 0.5, 0.5)
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_font_override("font", NGUIView.font(null))
	b.add_theme_font_size_override("font_size", 18 if h >= 48 else 16)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(0.6, 0.6, 0.6))
	b.add_theme_color_override("font_outline_color", Color(0.05, 0.1, 0.2))
	b.add_theme_constant_override("outline_size", 4)
	b.pressed.connect(func():
		Sfx.play2d(b.get_tree().current_scene if b.is_inside_tree() and b.get_tree().current_scene else b, "UI_click", -6.0)   # outlives a rebuilt button
		cb.call())
	return b

# ---------------------------------------------------------------- content
## The mods in load order first, then the others by id.
func entries() -> Array:
	return Mods.manager.registry.all()

## What waits for the player, for the banner ("" when nothing does).
static func attention_text(mgr: ModManager) -> String:
	var bits := []
	if mgr.safe_mode: bits.append("SAFE MODE (%s): YOUR MODS ARE OFF THIS TIME." % mgr.safe_reason.to_upper())
	var muted: Array = mgr.registry.all().filter(func(x: ModEntry) -> bool: return x.muted)
	if not muted.is_empty(): bits.append("SWITCHED OFF FOR ERRORS: " + ", ".join(PackedStringArray(muted.map(func(x): return mod_name(x)))).to_upper() + ".")
	if Mods.applying: bits.append("APPLYING THE CHANGES...")
	elif mgr.restart_required:
		var why := Mods.apply_blocker()
		bits.append(("CHANGES WAIT: " + why.to_upper()) if why != "" else "CHANGES NOT APPLIED YET: PRESS APPLY.")
	var missing: Dictionary = Mods.missing_mods()
	if not missing.is_empty(): bits.append("NOT LOADED, THEIR SAVED ITEMS AND DATA ARE KEPT: " + ", ".join(PackedStringArray(missing.keys())).to_upper())
	return "   ".join(PackedStringArray(bits))

func _refresh() -> void:
	var mgr: ModManager = Mods.manager
	var att := attention_text(mgr)
	var all := entries()
	if att != "":
		_status.text = att
		_status.modulate = Color(1, 0.86, 0.55)
		_banner.add_theme_stylebox_override("panel", _box(Color(0.35, 0.18, 0.02, 0.85), Color(1, 0.65, 0.2, 0.9), 8, 2))
	else:
		_status.text = "%d MODS, %d ACTIVE" % [mgr.registry.size(), mgr.active_ids().size()]
		_status.modulate = Color(0.8, 0.9, 1)
		_banner.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_pulse_restart(mgr.restart_required)
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	if all.filter(func(x: ModEntry) -> bool: return x.id == _selected).is_empty(): _selected = all[0].id if not all.is_empty() else ""
	for e: ModEntry in all: _list.add_child(_row(e))
	if all.is_empty():
		var l := _label("No mods yet.\nIMPORT a .zip or .pck, or put mods in\n" + ProjectSettings.globalize_path(mgr.user_dir), 15, Vector2.ZERO, Vector2(list_w - 12, 140))
		l.custom_minimum_size = l.size
		l.clip_text = false
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_list.add_child(l)
	_show_detail()

## One mod as a card: icon, name, version and type, state on the right; the selected one is green.
func _row(e: ModEntry) -> Button:
	var sel := e.id == _selected
	var row := _ltr(Button.new()) as Button
	row.name = "Row_" + e.id
	row.custom_minimum_size = Vector2(list_w - 12, ROW_H)
	row.focus_mode = Control.FOCUS_NONE
	row.mouse_filter = Control.MOUSE_FILTER_PASS   # drags reach the list (touch scrolling)
	for st in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxTexture.new()
		sb.texture = NGUIView.sprite_tex("CommonUI", "PUTONG-1" if sel or st == "pressed" else "PUTONG")
		for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]: sb.set_texture_margin(side, 15)
		if not sel and st == "normal": sb.modulate_color = Color(0.82, 0.88, 0.95)
		row.add_theme_stylebox_override(st, sb)
	row.pressed.connect(func():
		Sfx.play2d(self, "UI_click", -6.0)
		_select(e.id))
	var ic := _icon(e, 48)
	ic.position = Vector2(10, 9)
	row.add_child(ic)
	var nm := _label(mod_name(e), 20, Vector2(68, 6), Vector2(list_w - 200, 28))
	row.add_child(nm)
	var sub := _label("v%s    %s%s" % [e.version(), type_name(e), "    BUILT-IN" if e.builtin else ""], 14, Vector2(68, 38), Vector2(list_w - 90, 20))
	sub.modulate = Color(0.78, 0.88, 1.0)
	row.add_child(sub)
	var chip := _chip(state_label(e), STATE_COLOR.get(e.state_name(), Color.WHITE), 13)
	chip.name = "State"
	row.add_child(chip)
	chip.reset_size()
	chip.position = Vector2(list_w - 24 - chip.size.x, 10)
	return row

func _select(id: String) -> void:
	_selected = id
	_refresh()

## The state as the player reads it (a trusted code mod not loaded yet says so).
static func state_label(e: ModEntry) -> String:
	if e.state == ModEntry.State.UNTRUSTED and e.trusted: return "PENDING"
	return e.state_name().to_upper()

static func type_name(e: ModEntry) -> String:
	return (e.manifest.type if e.manifest else "?").replace("_", " ").to_upper()

func _show_detail() -> void:
	for c in _settings.get_children(): c.queue_free()
	for c in _actions.get_children():
		_actions.remove_child(c)
		c.queue_free()
	for c in _head_chips.get_children(): c.queue_free()
	for c in _head_icon.get_children(): c.queue_free()
	var e: ModEntry = Mods.manager.registry.get_entry(_selected)
	_primary.visible = e != null
	if e == null:
		_head_name.text = "No mod selected"
		_head_sub.text = ""
		_notice_box.visible = false
		_detail.text = ""
		return
	_head_icon.add_child(_icon(e, 64))
	_head_name.text = mod_name(e)
	var by := ""
	if e.manifest and not e.manifest.authors.is_empty(): by = "    by " + ", ".join(PackedStringArray(e.manifest.authors))
	_head_sub.text = "v" + e.version() + by
	_head_chips.add_child(_chip(type_name(e), TYPE_COLOR.get(e.manifest.type if e.manifest else "", Color.GRAY)))
	_head_chips.add_child(_chip(state_label(e), STATE_COLOR.get(e.state_name(), Color.WHITE)))
	if e.builtin: _head_chips.add_child(_chip("BUILT-IN", Color8(150, 190, 230)))
	if e.runs_code(): _head_chips.add_child(_chip("RUNS CODE", Color8(255, 190, 70)))
	var n := notice(e, Mods.manager)
	_notice_box.visible = n.text != ""
	_notice.text = n.text
	var nc: Color = n.color
	var sb := _box(Color(nc.r * 0.22, nc.g * 0.22, nc.b * 0.22, 0.9), nc, 6, 2)
	sb.set_content_margin_all(8)
	_notice_box.add_theme_stylebox_override("panel", sb)
	_detail.text = detail_text(e)
	# the main action
	var act := primary_action(e, Mods.manager)
	_primary.text = act
	_primary.disabled = act == "CANNOT LOAD"
	for st in ["normal", "hover"]:   # trust: the menus' gold button; enable: green; disable: plain
		var sb2 := _primary.get_theme_stylebox(st).duplicate() as StyleBoxTexture
		sb2.texture = NGUIView.sprite_tex("CommonUI", "PUTONG-1" if act == "TRUST & ENABLE" else "PUTONG")
		_primary.add_theme_stylebox_override(st, sb2)
	_primary.modulate = Color(0.7, 1.3, 0.7) if act == "ENABLE" else Color.WHITE
	# the rest
	_actions.add_child(_button("UP", 62, func(): Mods.manager.move(e.id, -1), 44))
	_actions.add_child(_button("DOWN", 82, func(): Mods.manager.move(e.id, 1), 44))
	_actions.add_child(_button("LOG", 62, func(): msg(mod_name(e).to_upper() + " LOG", log_text(e)), 44))
	if e.runs_code() and not e.builtin and e.trusted:
		_actions.add_child(_button("UNTRUST", 108, func(): Mods.manager.set_trusted(e.id, false), 44))
	if not e.builtin:
		_actions.add_child(_button("DELETE", 94, _confirm_delete.bind(e), 44))
	_build_settings(e)

## The one thing to do with the mod: trust a code mod (it then also turns on), turn it on or off.
static func primary_action(e: ModEntry, mgr: ModManager) -> String:
	if e.state == ModEntry.State.INVALID: return "CANNOT LOAD"
	var on: bool = mgr.config.is_enabled(e.id, true)
	if e.runs_code() and not e.builtin and not e.trusted: return "TRUST & ENABLE"
	return "DISABLE" if on else "ENABLE"

func _on_primary() -> void:
	var e: ModEntry = Mods.manager.registry.get_entry(_selected)
	if e == null: return
	match primary_action(e, Mods.manager):
		"TRUST & ENABLE": _confirm_trust(e)
		"ENABLE": Mods.manager.set_enabled(e.id, true)
		"DISABLE": Mods.manager.set_enabled(e.id, false)

## What the mod needs from the player, coloured: why it cannot load (red), trust (amber), a
## change not applied yet (blue). {text, color}; text is "" when nothing is needed.
static func notice(e: ModEntry, mgr: ModManager) -> Dictionary:
	var on: bool = mgr.config.is_enabled(e.id, true)
	var t := ""
	var col := Color8(90, 170, 255)
	if e.state in [ModEntry.State.INVALID, ModEntry.State.BLOCKED, ModEntry.State.FAILED] and not e.errors.is_empty():
		col = Color8(255, 106, 90)
		t = "[b]%s[/b]\n" % {ModEntry.State.INVALID: "This mod cannot load:", ModEntry.State.BLOCKED: "Blocked:", ModEntry.State.FAILED: "It failed to start:"}[e.state]
		for err in e.errors: t += "[color=#%s]• %s[/color]\n" % [RED, err]
	elif e.runs_code() and not e.builtin and not e.trusted:
		col = Color8(255, 190, 70)
		t = "[b]Needs your trust.[/b] It runs its own code, and code mods are not sandboxed: it can do anything the game can. Trust it only if you trust its author: it loads as soon as you do."
	elif e.muted:
		col = Color8(255, 106, 90)
		t = "[color=#%s]Its hooks were switched off after %d errors (until the mods are applied again).[/color]" % [RED, e.runtime_errors]
	var hint := play_hint(e)
	if t == "" and hint != "":
		col = Color8(110, 225, 110)
		t = hint
	if mgr.restart_required and on != e.is_active() and e.state != ModEntry.State.INVALID:
		var line := "Turned %s: %s" % ["on" if on else "off", "applying..." if Mods.applying else "APPLY to load the change."]
		if e.runs_code() and not e.builtin and not e.trusted: line = ""
		if line != "":
			t = (t + "\n" if t != "" else "") + "[b]%s[/b]" % line
	return {"text": t.strip_edges(), "color": col}

## Where to play the modes a loaded mod adds (the lobby puts them on the Fight for Cash card).
static func play_hint(e: ModEntry) -> String:
	if not e.is_active(): return ""
	var names := []
	for id in GameModes.table:
		if str(id).begins_with(e.id + ":") and GameModes.available(str(GameModes.table[id].get("name", ""))):
			names.append(str(GameModes.table[id].name).to_upper())
	if names.is_empty(): return ""
	return "[b]Play it:[/b] MAP > START GAME, then the %s card." % " / ".join(PackedStringArray(names))

static func mod_name(e: ModEntry) -> String:
	var n := e.manifest.display_name() if e.manifest else ""
	return n if n != "" else e.id

## The selected mod's details as text (also used by tests): description, ids, versions,
## dependencies, conflicts, the no-sandbox warning, warnings.
static func detail_text(e: ModEntry) -> String:
	var m := e.manifest
	var t := ""
	if e.muted: t += "[color=#%s]Its hooks were switched off after %d errors (until the mods are applied again).[/color]\n" % [RED, e.runtime_errors]
	if m and m.description != "": t += m.description + "\n"
	t += "[color=#9fb7d0]"
	t += "Id: %s   Package: %s\n" % [e.id, e.package.kind_name() if e.package else "?"]
	if m:
		if m.license != "": t += "Licence: " + m.license + "\n"
		t += "Needs game %s, API %s\n" % [m.game_version, m.api_version]
		if not m.dependencies.is_empty(): t += "Requires: " + _pairs(m.dependencies) + "\n"
		if not m.optional_dependencies.is_empty(): t += "Works with: " + _pairs(m.optional_dependencies) + "\n"
		if not m.conflicts.is_empty(): t += "Conflicts with: " + _pairs(m.conflicts) + "\n"
		if m.network != "content": t += "LAN: " + {"client": "local only (others need not have it)", "mode": "needed only in rooms of its mode"}.get(m.network, m.network) + "\n"
	t += "[/color]"
	if m and m.runs_code(): t += "[color=#%s]Runs code. Code mods are not sandboxed: they can do anything the game can.[/color]\n" % AMBER
	if not e.state in [ModEntry.State.INVALID, ModEntry.State.BLOCKED, ModEntry.State.FAILED]:   # those are in the notice
		for err in e.errors: t += "[color=#%s]• %s[/color]\n" % [RED, err]
	for w in e.warnings: t += "[color=#%s]• %s[/color]\n" % [AMBER, w]
	return t.strip_edges()

static func _pairs(d: Dictionary) -> String:
	var out := []
	for k in d: out.append("%s %s" % [k, d[k]])
	return ", ".join(PackedStringArray(out))

static func log_text(e: ModEntry) -> String:
	if e.logger == null: return "(no log)"
	var lines := []
	for l in e.logger.recent(14): lines.append("%s %s" % [ModLogger.NAMES[l.level], l.msg])
	return "\n".join(PackedStringArray(lines)) if not lines.is_empty() else "(empty)"

func _pulse_restart(on: bool) -> void:
	if _restart_tw: _restart_tw.kill()
	_restart_tw = null
	_restart_btn.modulate = Color.WHITE
	for st in ["normal", "hover"]:   # waiting: the menus' gold button, glowing
		var sb := _restart_btn.get_theme_stylebox(st).duplicate() as StyleBoxTexture
		sb.texture = NGUIView.sprite_tex("CommonUI", "PUTONG-1" if on else "PUTONG")
		_restart_btn.add_theme_stylebox_override(st, sb)
	if not on: return
	_restart_tw = _restart_btn.create_tween().set_loops()
	_restart_tw.tween_property(_restart_btn, "modulate", Color(1.3, 1.3, 1.3), 0.55).set_trans(Tween.TRANS_SINE)
	_restart_tw.tween_property(_restart_btn, "modulate", Color.WHITE, 0.55).set_trans(Tween.TRANS_SINE)

# ---------------------------------------------------------------- settings
func _build_settings(e: ModEntry) -> void:
	if e.manifest == null or e.manifest.settings.is_empty(): return
	var head := _label("SETTINGS", 18, Vector2.ZERO, Vector2(200, 28))
	head.custom_minimum_size = head.size
	_settings.add_child(head)
	var values: Dictionary = Mods.manager.setting_values(e.id)
	for spec in e.manifest.settings:
		if not spec is Dictionary: continue
		var key := str(spec.get("key"))
		var row := _ltr(HBoxContainer.new()) as HBoxContainer
		var name := _label(str(spec.get("label", key)), 15, Vector2.ZERO, Vector2(200, 36))
		name.custom_minimum_size = name.size
		row.add_child(name)
		row.add_child(_ltr(_setting_control(e.id, key, spec, values.get(key))))
		_settings.add_child(row)

func _setting_control(id: String, key: String, spec: Dictionary, value: Variant) -> Control:
	var set_it := func(v): Mods.manager.set_setting(id, key, v)
	match str(spec.get("type")):
		"bool":
			var c := CheckButton.new()
			c.button_pressed = bool(value)
			c.toggled.connect(set_it)
			return c
		"int", "float":
			var s := SpinBox.new()
			s.step = 1.0 if spec.type == "int" else float(spec.get("step", 0.1))
			s.min_value = float(spec.get("min", -1e6)); s.max_value = float(spec.get("max", 1e6))
			s.value = float(value)
			s.custom_minimum_size = Vector2(160, 36)
			s.value_changed.connect(func(v): set_it.call(int(v) if spec.type == "int" else v))
			return s
		"enum":
			var o := OptionButton.new()
			var opts: Array = spec.get("options", [])
			for i in opts.size():
				o.add_item(str(opts[i]))
				if opts[i] == value: o.select(i)
			o.item_selected.connect(func(i): set_it.call(opts[i]))
			return o
		"color":
			var cp := ColorPickerButton.new()
			cp.color = Color(value) if value is String or value is Color else Color.WHITE
			cp.custom_minimum_size = Vector2(80, 36)
			cp.color_changed.connect(func(col): set_it.call(col.to_html()))
			return cp
	var le := LineEdit.new()
	le.text = str(value)
	le.custom_minimum_size = Vector2(200, 36)
	le.text_submitted.connect(set_it)
	le.focus_exited.connect(func(): set_it.call(le.text))
	return le

# ---------------------------------------------------------------- actions
## TRUST & ENABLE: the honest warning first; YES trusts this exact version and turns it on (the
## change applies at once, see Mods.auto_apply).
func _confirm_trust(e: ModEntry) -> void:
	confirm("TRUST THIS MOD?", "%s runs its own code. Mods are not sandboxed: trusted code can read and change your files and saves like the game can. Only trust mods from people you trust.\nTrust applies to this exact version; an update asks again." % mod_name(e),
		func():
			Mods.manager.set_trusted(e.id, true)
			if not Mods.manager.config.is_enabled(e.id, true): Mods.manager.set_enabled(e.id, true), "TRUST", "CANCEL")

func _confirm_delete(e: ModEntry) -> void:
	confirm("DELETE MOD?", "%s moves to the mods' .trash folder. Its saved data stays in mod_data, and items of it in your save are kept until it comes back." % mod_name(e),
		func():
			Mods.manager.uninstall(e.id)
			_selected = ""
			_refresh(), "DELETE", "KEEP")

func _on_safe_mode() -> void:
	if Mods.manager.safe_mode:
		confirm("LEAVE SAFE MODE", "Turn your mods back on now?", func(): Mods.apply_changes(false), "TURN ON", "LATER")
	else:
		confirm("SAFE MODE", "Turn all of your mods off now (built-in content stays). Use it if a mod stops the game from working; if it cannot start at all, it starts in safe mode by itself.",
			func(): Mods.apply_changes(true), "SAFE MODE", "CANCEL")

## A change was applied (or could not be): the list shows the new states; a mod that failed to
## load, or a reason the change waits, is said once.
func _on_applied(s: Dictionary) -> void:
	_refresh()
	if s.has("message"): msg("MODS", str(s.message))
	elif not (s.get("failed", []) as Array).is_empty():
		msg("MODS", "Could not load: %s. Select it to see why." % ", ".join(PackedStringArray(s.failed)))

## APPLY: applies pending changes now (they also apply by themselves); it reloads every mod.
func _on_restart() -> void:
	Mods.apply_changes()

## IMPORT: the system's file picker where there is one (Android: no root needed, the picked file is
## copied into the game's mods folder), else Godot's own file dialog.
func _on_import() -> void:
	var filters := PackedStringArray(["*.zip, *.pck ; Mods"])
	if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		DisplayServer.file_dialog_show("Import a mod", "", "", false, DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, filters,
			func(ok: bool, paths: PackedStringArray, _f: int): if ok and not paths.is_empty(): import_file(paths[0]))
		return
	if _picker == null:
		_picker = FileDialog.new()
		_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_picker.access = FileDialog.ACCESS_FILESYSTEM
		_picker.filters = filters
		_picker.size = Vector2i(900, 560)
		_picker.file_selected.connect(import_file)
		add_child(_picker)
	_picker.popup_centered()

## Copies the picked file in first (Android hands out content:// paths), then installs it and selects
## it: a data mod is on at once (the change applies by itself); a code mod asks for trust first.
func import_file(path: String) -> Dictionary:
	var incoming := Mods.manager.user_dir.path_join(".staging/incoming." + path.get_extension().to_lower())
	DirAccess.make_dir_recursive_absolute(incoming.get_base_dir())
	var src := FileAccess.open(path, FileAccess.READ)
	var res := {"ok": false, "message": "cannot read the file"}
	if src:
		var dst := FileAccess.open(incoming, FileAccess.WRITE)
		while dst and src.get_position() < src.get_length():
			dst.store_buffer(src.get_buffer(1048576))
		if dst: dst.close()
		res = Mods.manager.import_mod(incoming)
		DirAccess.remove_absolute(incoming)
	if res.get("ok", false):
		_selected = str(res.get("id", _selected))
		_icons.erase(_selected)
		var pkg := ModPackage.open(str(res.get("path", "")))
		var m := pkg.read_manifest() if pkg.error == "" else null
		pkg.close()
		if m and m.runs_code() and not Mods.manager.config.trust.has(m.id):
			msg("IMPORTED", str(res.get("message", "")) + "\nIt runs code: read it, then press TRUST & ENABLE to load it.")
	else:
		msg("IMPORT", str(res.get("message", "")))
	_refresh()
	return res

func _toggle_profiles() -> void:
	if _profile_box and is_instance_valid(_profile_box):
		_profile_box.queue_free()
		_profile_box = null
		return
	_profile_box = _ltr(PanelContainer.new())
	_profile_box.position = C + Vector2(-300, -170)
	_profile_box.custom_minimum_size = Vector2(600, 0)
	var sb := _box(Color(0.02, 0.05, 0.1, 0.96), Color(0.95, 0.65, 0.2, 0.9), 8, 3)
	sb.set_content_margin_all(16)
	_profile_box.add_theme_stylebox_override("panel", sb)
	var v := _ltr(VBoxContainer.new()) as VBoxContainer
	v.add_theme_constant_override("separation", 8)
	_profile_box.add_child(v)
	var cfg: ModConfig = Mods.manager.config
	var head := _label("PROFILES", 22, Vector2.ZERO, Vector2(560, 32))
	head.custom_minimum_size = head.size
	v.add_child(head)
	var sub := _label("A profile keeps which mods are on and their order.", 15, Vector2.ZERO, Vector2(560, 24))
	sub.custom_minimum_size = sub.size
	sub.modulate = Color(0.75, 0.85, 0.95)
	v.add_child(sub)
	for name in cfg.profiles.keys():
		var r := _ltr(HBoxContainer.new()) as HBoxContainer
		var l := _label(str(name), 18, Vector2.ZERO, Vector2(240, 44))
		l.custom_minimum_size = l.size
		r.add_child(l)
		r.add_child(_button("USE", 80, func():
			Mods.manager.apply_profile(name)
			_toggle_profiles()
			_refresh(), 44))
		r.add_child(_button("DELETE", 100, func():
			Mods.manager.delete_profile(name)
			_toggle_profiles(); _toggle_profiles(), 44))
		v.add_child(r)
	var nr := _ltr(HBoxContainer.new()) as HBoxContainer
	var edit := _ltr(LineEdit.new()) as LineEdit
	edit.placeholder_text = "new profile name"
	edit.custom_minimum_size = Vector2(240, 44)
	nr.add_child(edit)
	nr.add_child(_button("SAVE CURRENT", 180, func():
		if edit.text.strip_edges() != "":
			Mods.manager.save_profile(edit.text.strip_edges())
			_toggle_profiles(); _toggle_profiles(), 44))
	v.add_child(nr)
	v.add_child(_button("CLOSE", 120, _toggle_profiles, 44))
	_ui.add_child(_profile_box)

func _on_click(name: String, path: String) -> void:
	if name == "Button" and Screen.owner_name(path) == "Button_Top_Back": on_back()

func on_back() -> void:
	if _profile_box and is_instance_valid(_profile_box):
		_toggle_profiles()
		return
	Game.goto("lobby")
