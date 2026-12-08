extends Screen
## G23 lucky wheel screen (port addition; the rules are in Profile.wheel_*). Opened from the lobby's
## EVENT card. The lobby's own MapUI background and top bar, retitled; the wheel on the left, today's
## odds and the SPIN button in the port's panel style on the right; the prize in a pop-up modelled
## on the original DailyAwardPopPanel (DIKUIANG frame, FAGUANG glow, the MapUI OK button).
## Sounds are the original lottery's: UI_bonus_spin_lp at each divider, UI_bonus_get when it lands.

const PANEL_BG := Color(0.015, 0.085, 0.12, 0.96)
const TITLE := Color(0.95, 0.85, 0.4)
const TEXT := Color(0.55, 0.8, 0.88)
const FONT := "res://game/ui/fonts/BN Elements.ttf"
const LAND_PAUSE := 0.75     # the winning slot flashes before the prize shows
## The light art (NQ, FAGUANG, GUANGZHU) is cyan; recoloured by brightness so each rarity glows in
## its own colour (a plain modulate turns cyan x gold into green).
const TINT_SHADER := """shader_type canvas_item;
uniform vec4 tint : source_color = vec4(1.0);
void fragment() {
	vec4 t = texture(TEXTURE, UV);
	float l = max(t.r, max(t.g, t.b));
	COLOR = vec4(tint.rgb * l * 1.35, t.a * tint.a);
}"""
static var _tint_shader: Shader

var wheel: LuckyWheel
var ui: Control
var panel: PanelContainer
var spin_button: Button
var timer_label: Label
var note_label: Label
var odds_box: VBoxContainer
var prize_popup: Control
var spin_time := LuckyWheel.SPIN_TIME   # tests shorten it
var busy := false            # a spin is turning or its prize is showing
var _held_top := []          # balances shown while the prize is hidden: [obsidian, gold, crystal]
var _pending: Dictionary = {}
var _clock := 0.0

func _ready() -> void:
	open_view("res://game/ui/ngui/MapUI_NGUI.json", "UI Root", ["Panels", "PopPanelForUser", "DailyAwardPopPanel",
		"NameChangePopPanel", "WeaponUpdatePopPanel", "PromotionPopPanel", "NewVersionPopPanel", "MapPopPanel",
		"SubMap", "MainMap"])
	_t("BackGround/Panel/MapLable", "LUCKY WHEEL")
	var lab := view.find_path("BackGround/Panel/MapLable")
	if lab != "": (view.widgets[lab] as Label).autowrap_mode = TextServer.AUTOWRAP_OFF
	ui = Control.new()
	ui.name = "WheelUI"
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.z_as_relative = false
	ui.z_index = 2000
	add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wheel = LuckyWheel.new()
	wheel.name = "Wheel"
	ui.add_child(wheel)
	wheel.tick.connect(func(): Sfx.play2d(self, "UI_bonus_spin_lp", -6.0))
	wheel.stopped.connect(_on_stopped)
	wheel.hub_pressed.connect(_spin)
	_build_panel()
	ui.resized.connect(_layout)
	wheel.set_slots(Profile.wheel_today())
	_refresh()
	_layout.call_deferred()

func _label(text: String, size_px: int, color: Color, outline := 0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", NGUIView.font(FONT))
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	if outline > 0:
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("outline_size", outline)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _tex_box(sprite: String, margin: int) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = NGUIView.sprite_tex("CommonUI", sprite)
	sb.texture_margin_left = margin; sb.texture_margin_right = margin
	sb.texture_margin_top = 14; sb.texture_margin_bottom = 14
	sb.content_margin_left = 18; sb.content_margin_right = 18
	return sb

func _build_panel() -> void:
	panel = PanelContainer.new()
	panel.name = "Info"
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL_BG
	sb.set_border_width_all(2)
	sb.border_color = LuckyWheel.CYAN
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 18; sb.content_margin_right = 18
	sb.content_margin_top = 12; sb.content_margin_bottom = 14
	sb.shadow_color = Color(0, 0, 0, 0.45); sb.shadow_size = 8
	panel.add_theme_stylebox_override("panel", sb)
	ui.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(v)
	var title := _label("TODAY'S PRIZES", 24, TITLE, 4)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	timer_label = _label("", 15, TEXT)
	timer_label.name = "Timer"
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(timer_label)
	v.add_child(_rule())
	odds_box = VBoxContainer.new()
	odds_box.name = "Odds"
	odds_box.add_theme_constant_override("separation", 4)
	odds_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(odds_box)
	v.add_child(_rule())
	spin_button = Button.new()
	spin_button.name = "Spin"
	spin_button.custom_minimum_size = Vector2(0, 62)
	spin_button.add_theme_font_override("font", NGUIView.font(FONT))
	spin_button.add_theme_font_size_override("font_size", 26)
	for st in ["normal", "hover", "focus"]: spin_button.add_theme_stylebox_override(st, _tex_box("PUTONG", 22))
	spin_button.add_theme_stylebox_override("pressed", _tex_box("PUTONG-1", 22))
	spin_button.add_theme_stylebox_override("hover_pressed", _tex_box("PUTONG-1", 22))
	spin_button.add_theme_stylebox_override("disabled", _tex_box("HUIKUANG", 22))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		spin_button.add_theme_color_override(c, Color.WHITE)
	spin_button.add_theme_color_override("font_disabled_color", Color(0.75, 0.75, 0.75))
	spin_button.add_theme_color_override("font_outline_color", Color(0.02, 0.15, 0.25))
	spin_button.add_theme_constant_override("outline_size", 6)
	spin_button.add_theme_constant_override("icon_max_width", 30)
	spin_button.add_theme_constant_override("h_separation", 10)
	spin_button.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	spin_button.focus_mode = Control.FOCUS_NONE
	spin_button.pressed.connect(_spin)
	v.add_child(spin_button)
	note_label = _label("", 13, TEXT)
	note_label.name = "Note"
	note_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note_label)

func _rule() -> Control:
	var r := ColorRect.new()
	r.color = Color(LuckyWheel.CYAN, 0.45)
	r.custom_minimum_size = Vector2(0, 2)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

func _layout() -> void:
	var s := ui.size
	if s.x <= 0.0 or s.y <= 0.0: return
	var top := s.y * 0.26     # below the title strip, room for the pointer
	var bottom := s.y * 0.03
	var d := minf(s.y - top - bottom, s.x * 0.5)
	var pw := clampf(s.x * 0.3, 300.0, 430.0)
	var gap := maxf(40.0, (s.x - d - pw) * 0.18)
	var x0 := (s.x - d - pw - gap) * 0.5
	wheel.size = Vector2(d, d)
	wheel.position = Vector2(x0, top + (s.y - top - bottom - d) * 0.5)
	panel.size = Vector2(pw, 0)
	panel.reset_size()
	panel.position = Vector2(x0 + d + gap, top + (s.y - top - bottom - panel.size.y) * 0.5)
	if prize_popup: _layout_prize()

func _refresh() -> void:
	var free := Profile.wheel_free()
	for c in odds_box.get_children():
		odds_box.remove_child(c)
		c.queue_free()
	var slots: Array = wheel.slots
	for tier in Profile.WHEEL_TIERS:
		var chance := 0.0
		var names := []
		for i in slots.size():
			if slots[i].get("tier", "") == tier:
				chance += Profile.wheel_chance(i)
				var nm := LuckyWheel.prize_name(slots[i])
				if not nm in names: names.append(nm)
		if chance <= 0.0: continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var gem := ColorRect.new()
		gem.color = LuckyWheel.RARITY_COLOR[tier]
		gem.custom_minimum_size = Vector2(10, 10)
		gem.rotation = PI * 0.25
		gem.pivot_offset = Vector2(5, 5)
		gem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		gem.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(gem)
		var name_l := _label(tier.to_upper(), 16, LuckyWheel.RARITY_COLOR[tier], 3)
		name_l.custom_minimum_size.x = 112
		row.add_child(name_l)
		var what := _label(names[0] + ((" +%d" % (names.size() - 1)) if names.size() > 1 else ""), 13, TEXT)
		what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		what.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		what.clip_text = true
		row.add_child(what)
		var pct := _label("%.1f%%" % (chance * 100.0), 16, Color.WHITE, 3)
		pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pct.custom_minimum_size.x = 64
		row.add_child(pct)
		odds_box.add_child(row)
	if free:
		spin_button.text = "FREE SPIN"
		spin_button.icon = null
	else:
		spin_button.text = "SPIN   %d" % Profile.WHEEL_SPIN_CRYSTAL
		spin_button.icon = NGUIView.sprite_tex("CommonUI", "SJ")
	spin_button.disabled = busy
	wheel.set_hub_text("FREE" if free else "SPIN")
	note_label.text = "1 free spin a day, then %d crystals a spin.\nItems you own leave the wheel." % Profile.WHEEL_SPIN_CRYSTAL
	_update_timer()
	if is_inside_tree(): _layout.call_deferred()

func _update_timer() -> void:
	var t := Time.get_time_dict_from_system()
	var left := 86400 - (int(t.hour) * 3600 + int(t.minute) * 60 + int(t.second))
	var hms := "%02d:%02d:%02d" % [left / 3600, (left / 60) % 60, left % 60]
	timer_label.text = ("Free spin ready - new prizes in " if Profile.wheel_free() else "Next free spin and new prizes in ") + hms

func _process(delta: float) -> void:
	if prize_popup: _process_prize(delta)
	_clock += delta
	if _clock >= 0.5:
		_clock = 0.0
		_update_timer()
		# midnight while the screen is open: the new day's wheel
		if not busy and Profile.wheel_day != Profile.wheel_date():
			wheel.set_slots(Profile.wheel_today())
			_refresh()

## The top bar shows the balances without the prize until it is revealed.
func refresh_top() -> void:
	if not _held_top.is_empty() and currency_strip:
		currency_strip.set_amounts(_held_top[0], _held_top[1], _held_top[2])
		return
	super.refresh_top()

func _spin() -> void:
	if busy: return
	if not Profile.wheel_can_spin():
		msg("NOT ENOUGH CRYSTALS", "A spin costs %d crystals. Win matches and level up to earn more." % Profile.WHEEL_SPIN_CRYSTAL)
		return
	var free := Profile.wheel_free()
	_held_top = [Profile.obsidian, Profile.gold, Profile.crystal - (0 if free else Profile.WHEEL_SPIN_CRYSTAL)]
	var res := Profile.wheel_spin()
	if res.has("error"):
		_held_top = []
		msg("LUCKY WHEEL", res.error)
		return
	busy = true
	_pending = res
	if res.slots != wheel.slots: wheel.set_slots(res.slots)
	Sfx.play2d(self, "UI_click", -4.0)
	_refresh()
	wheel.spin_to(int(res.index), spin_time)

func _on_stopped() -> void:
	Sfx.play2d(self, "UI_bonus_get", -2.0)
	# a tween of this screen, so leaving during the pause drops it with the screen
	create_tween().tween_callback(func(): _show_prize(_pending.prize)).set_delay(LAND_PAUSE)

# ------------------------------------------------------------------ prize pop-up
var _p_frame: TextureRect
var _p_burst: TextureRect
var _p_glow: TextureRect
var _p_pillar: TextureRect
var _p_icon: TextureRect
var _p_labels: VBoxContainer
var _p_ok: TextureButton
var _p_sparks: CPUParticles2D

func _show_prize(prize: Dictionary) -> void:
	var tier: String = prize.get("tier", "common")
	var rc: Color = LuckyWheel.RARITY_COLOR[tier]
	var big := tier in ["epic", "legendary"]
	prize_popup = Control.new()
	prize_popup.name = "Prize"
	prize_popup.mouse_filter = Control.MOUSE_FILTER_STOP
	prize_popup.z_as_relative = false
	prize_popup.z_index = 2600
	add_child(prize_popup)
	prize_popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.78)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prize_popup.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_p_frame = _sprite("CommonUI", "DIKUIANG")
	prize_popup.add_child(_p_frame)
	_p_burst = _sprite("MapUI", "NQ")
	_tint(_p_burst, Color(rc, 0.95))
	prize_popup.add_child(_p_burst)
	_p_pillar = _sprite("CommonUI", "GUANGZHU")
	_tint(_p_pillar, Color(rc, 0.9))
	_p_pillar.visible = big
	prize_popup.add_child(_p_pillar)
	_p_glow = _sprite("MapUI", "FAGUANG")
	_tint(_p_glow, Color(rc.lightened(0.15), 0.9))
	prize_popup.add_child(_p_glow)
	_p_icon = _sprite("", "")
	_p_icon.name = "Icon"
	_p_icon.texture = LuckyWheel.prize_icon(prize)
	prize_popup.add_child(_p_icon)
	_p_sparks = CPUParticles2D.new()
	_p_sparks.texture = NGUIView.sprite_tex("MapUI", "icon_xing")
	_p_sparks.amount = 40 if big else 18
	_p_sparks.one_shot = true
	_p_sparks.explosiveness = 0.9
	_p_sparks.lifetime = 1.3
	_p_sparks.direction = Vector2(0, -1)
	_p_sparks.spread = 180.0
	_p_sparks.gravity = Vector2(0, 260)
	_p_sparks.initial_velocity_min = 180.0
	_p_sparks.initial_velocity_max = 420.0
	_p_sparks.scale_amount_min = 0.35
	_p_sparks.scale_amount_max = 0.8
	_p_sparks.angular_velocity_min = -360.0
	_p_sparks.angular_velocity_max = 360.0
	_p_sparks.color = rc.lightened(0.35)
	var fade := Gradient.new()
	fade.set_color(0, Color.WHITE); fade.set_color(1, Color(1, 1, 1, 0))
	_p_sparks.color_ramp = fade
	prize_popup.add_child(_p_sparks)
	_p_labels = VBoxContainer.new()
	_p_labels.add_theme_constant_override("separation", 2)
	_p_labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prize_popup.add_child(_p_labels)
	var rar := _label(tier.to_upper(), 20, rc, 4)
	rar.name = "Rarity"
	var nm := _label(LuckyWheel.prize_name(prize), 30, TITLE, 5)
	nm.name = "Name"
	var kind := LuckyWheel.prize_kind(prize)
	var sub := _label(("Added to your balance" if kind == "CURRENCY" else "New %s, yours in the shop" % kind.to_lower()), 15, TEXT, 3)
	sub.name = "Desc"
	for l in [rar, nm, sub]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.clip_text = true
		_p_labels.add_child(l)
	_p_ok = TextureButton.new()
	_p_ok.name = "OK"
	_p_ok.texture_normal = NGUIView.sprite_tex("MapUI", "OK")
	_p_ok.texture_pressed = NGUIView.sprite_tex("MapUI", "OK-1")
	_p_ok.ignore_texture_size = true
	_p_ok.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	_p_ok.pressed.connect(_close_prize)
	prize_popup.add_child(_p_ok)
	_layout_prize()
	# entrance: dim and frame fade in, the icon pops, sparks burst
	prize_popup.modulate.a = 0.0
	_p_icon.scale = Vector2(0.2, 0.2)
	var tw := prize_popup.create_tween()
	tw.tween_property(prize_popup, "modulate:a", 1.0, 0.18)
	tw.tween_property(_p_icon, "scale", Vector2(1.15, 1.15), 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_p_icon, "scale", Vector2.ONE, 0.12)
	tw.parallel().tween_callback(func(): _p_sparks.emitting = true)
	_held_top = []
	super.refresh_top()
	Sfx.play2d(self, "UI_daily_get" if kind == "CURRENCY" else "UI_unlock", -2.0)

## Size of an NGUI pixel against the 1280 x 720 design of the port's own overlays (1 on phones and
## 16:9; tablets, which fit the 1136 design width, stay in step with the game's art).
func _k() -> float:
	return view.canvas.scale.x * NGUIView.VH / 720.0 if view and view.canvas else 1.0

func _tint(n: CanvasItem, c: Color) -> void:
	if _tint_shader == null:
		_tint_shader = Shader.new()
		_tint_shader.code = TINT_SHADER
	var m := ShaderMaterial.new()
	m.shader = _tint_shader
	m.set_shader_parameter("tint", c)
	n.material = m

func _sprite(atlas_name: String, sprite: String) -> TextureRect:
	var t := TextureRect.new()
	if atlas_name != "": t.texture = NGUIView.sprite_tex(atlas_name, sprite)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t

func _place(n: Control, center: Vector2, sz: Vector2) -> void:
	n.size = sz
	n.pivot_offset = sz * 0.5
	n.position = center - sz * 0.5

func _layout_prize() -> void:
	var s := prize_popup.size if prize_popup.size.x > 0 else ui.size
	var k := _k()
	var c := s * 0.5
	_place(_p_frame, c, Vector2(471, 412) * 1.22 * k)
	var ic := c + Vector2(0, -78) * k
	_place(_p_burst, ic, Vector2(420, 420) * k)
	_place(_p_pillar, ic + Vector2(0, -40) * k, Vector2(254, 186) * 1.3 * k)
	_place(_p_glow, ic, Vector2(230, 230) * k)
	_place(_p_icon, ic, Vector2(170, 170) * k)
	_p_sparks.position = ic
	_p_labels.custom_minimum_size = Vector2(500 * k, 0)
	_p_labels.reset_size()
	_p_labels.position = Vector2(c.x - 250 * k, c.y + 40 * k)
	_place(_p_ok, c + Vector2(0, 182) * k, Vector2(172, 54) * 1.15 * k)

func _process_prize(delta: float) -> void:
	if _p_burst: _p_burst.rotation += delta * 0.6
	if _p_glow: _p_glow.modulate.a = 0.7 + 0.25 * sin(Time.get_ticks_msec() * 0.006)

func _close_prize() -> void:
	if prize_popup == null: return
	Sfx.play2d(self, "UI_click", -6.0)
	prize_popup.queue_free()
	prize_popup = null
	_p_burst = null; _p_glow = null
	busy = false
	wheel.set_slots(Profile.wheel_today())   # an item just won leaves the wheel
	_refresh()

func _on_click(name: String, path: String) -> void:
	if name != "Button": return
	match Screen.owner_name(path):
		"Button_Top_Back":
			if prize_popup: _close_prize()
			else: Game.goto("lobby")
		"Button_Top_Option": Game.goto("options")
		"Button_Top_Bank": msg("BANK", "Earn gold and crystals by winning offline matches.")
