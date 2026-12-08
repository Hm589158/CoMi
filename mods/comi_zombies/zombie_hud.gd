extends Control
## G25 Zombies HUD, over the original match HUD (whose team score panel it replaces): the round
## number in red, the zombies left, the player's points with "+10" pop-ups, the round banners and
## the buy prompt (the interact key, or the BUY button on touch screens), the perks owned (under
## the health bar), the running power-ups (bottom centre, with their seconds) and a white flash for
## the Nuke. Sizes follow the HUD's NGUI scale (720 design pixels high).
## Z3: the boss's name and health bar under the zombie count while it is on the map.
## Z3e: red markers on the round's last few zombies once they have been around a while.

const FONT := "res://game/ui/fonts/BN Elements.ttf"
const RED := Color(0.86, 0.08, 0.05)
const GOLD := Color(1.0, 0.86, 0.38)
const ST := preload("res://mods/comi_zombies/zombie_stations.gd")
const PU := preload("res://mods/comi_zombies/zombie_powerups.gd")
const KINDS := preload("res://mods/comi_zombies/zombie_kinds.gd")
const PERK_ICON := 46.0

var zm                         # ZombieMode
var hud                        # the match HUD (hud.gd)
var _round: Label
var _round_cap: Label
var _left: Label
var _points: Label
var _points_bg: Panel
var _banner: Label
var _banner_sub: Label
var _prompt: Label
var buy_btn: Button
var _banner_t := 0.0
var _hold_t := 0.0               # Z9: THE OVERLORD's fall stays on the banner this long...
var _held: Array = []            # ...and the round's end waits for it
var _poor_t := 0.0
var _shown_points := -1
var _pops: Array = []
var _perk_row: HBoxContainer
var _pu_row: HBoxContainer
var _pu_items := {}            # kind -> {box, label}
var _flash: ColorRect
var _flash_t := 0.0
var _flash_len := 1.0
var _boss_name: Label
var _boss_bg: Panel
var _boss_fill: ColorRect
var _boss_lag: ColorRect       # the health just lost, catching up
var _boss_shown := 1.0
var _marks: Control            # Z3e: red markers on the round's last few zombies
var _mark_t := 0.0
# Z4: the squad
const SQ := preload("res://mods/comi_zombies/zombie_squad.gd")
const MATE := Color(0.45, 0.75, 1.0)
const HELP := Color(0.45, 1.0, 0.55)
var _team: Array = []          # [{a, name: Label, pts: Label, bg: ColorRect, bar: ColorRect}] the bots
var _down_tint: ColorRect      # the player is down: the screen goes red
var _down_title: Label
var _down_sub: Label
var _rev_cap: Label            # a revive under way (the player's, or of the player)
var _rev_bg: Panel
var _rev_fill: ColorRect
var _toast: Label
var _toast_t := 0.0

func _ready() -> void:
	layout_direction = Control.LAYOUT_DIRECTION_LTR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 1990
	_round_cap = _label(22, RED.lightened(0.15))
	_round_cap.text = "ROUND"
	_round = _label(78, RED)
	_left = _label(18, Color(0.85, 0.85, 0.85))
	_points_bg = Panel.new()
	_points_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pb := StyleBoxFlat.new()
	pb.bg_color = Color(0.06, 0.02, 0.01, 0.62)
	pb.border_color = Color(GOLD, 0.8)
	pb.border_width_left = 4
	pb.set_corner_radius_all(6)
	_points_bg.add_theme_stylebox_override("panel", pb)
	add_child(_points_bg)
	_points = _label(34, GOLD)
	_points.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_banner = _label(58, RED)
	_banner_sub = _label(22, Color(1, 0.93, 0.8))
	_prompt = _label(26, Color.WHITE)
	_prompt.autowrap_mode = TextServer.AUTOWRAP_OFF
	buy_btn = Button.new()
	buy_btn.text = "BUY"
	buy_btn.focus_mode = Control.FOCUS_NONE
	buy_btn.add_theme_font_override("font", NGUIView.font(FONT))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.55, 0.06, 0.03, 0.85)
	sb.border_color = Color(1.0, 0.75, 0.3)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(60)
	for st in ["normal", "hover", "pressed", "focus"]: buy_btn.add_theme_stylebox_override(st, sb)
	buy_btn.add_theme_color_override("font_color", GOLD)
	buy_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE   # touched through the HUD's multi-touch roles
	buy_btn.visible = false
	add_child(buy_btn)
	_perk_row = HBoxContainer.new()
	_perk_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_perk_row)
	_pu_row = HBoxContainer.new()
	_pu_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pu_row.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(_pu_row)
	_boss_name = _label(22, Color(0.9, 0.6, 1.0))
	_boss_name.text = KINDS.BOSS_NAME
	_boss_bg = Panel.new()
	_boss_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bb := StyleBoxFlat.new()
	bb.bg_color = Color(0.05, 0.0, 0.03, 0.75)
	bb.border_color = Color(0.75, 0.35, 0.95, 0.9)
	bb.set_border_width_all(2)
	bb.set_corner_radius_all(4)
	_boss_bg.add_theme_stylebox_override("panel", bb)
	add_child(_boss_bg)
	_boss_lag = ColorRect.new()
	_boss_lag.color = Color(1.0, 0.85, 0.5, 0.85)
	_boss_lag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_bg.add_child(_boss_lag)
	_boss_fill = ColorRect.new()
	_boss_fill.color = Color(0.72, 0.1, 0.32)
	_boss_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_bg.add_child(_boss_fill)
	for c in [_boss_name, _boss_bg]: c.visible = false
	_marks = Control.new()
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_marks.draw.connect(_draw_marks)
	add_child(_marks)
	_build_squad()
	_flash = ColorRect.new()
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_flash)
	for l in [_banner, _banner_sub]: l.modulate.a = 0.0
	zm.points_changed.connect(_on_points)
	zm.round_started.connect(_on_round_started)
	zm.round_ended.connect(_on_round_ended)
	zm.perks_changed.connect(_on_perks)
	zm.powerup_taken.connect(func(_k, title): _show_banner(title, "", 2.2))
	zm.weapon_bought.connect(_on_weapon)
	zm.announce.connect(_on_announce)
	get_viewport().size_changed.connect(_layout)
	_layout()
	_on_points(zm.points, 0)
	# Z9: an OVERLORD slayer got every perk while the run was set up (before this HUD listened)
	if zm.stations and not zm.stations.perks.is_empty(): _on_perks(zm.stations.perks, false)
	_show_banner("SURVIVE", "ZOMBIES INCOMING", 2.6)

func _label(size: int, col: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", NGUIView.font(FONT))
	l.set_meta("size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.0, 0.0))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l

func _k() -> float:
	return NGUIView.ui_scale(get_viewport())

func _layout() -> void:
	var k := _k()
	var s := get_viewport().get_visible_rect().size
	for l in [_round_cap, _round, _left, _points, _banner, _banner_sub, _prompt, _boss_name] + _squad_labels():
		l.add_theme_font_size_override("font_size", maxi(1, roundi(float(l.get_meta("size")) * k)))
		l.add_theme_constant_override("outline_size", maxi(1, roundi(float(l.get_meta("size")) * 0.22 * k)))
	# top centre, where the team score panel was: ROUND / number / zombies left
	var w := 260.0 * k
	# below the match clock (Top/Label_Hud_Timer ends ~74 design px down)
	_place(_round_cap, Vector2(s.x * 0.5 - w * 0.5, 80.0 * k), Vector2(w, 26.0 * k))
	_place(_round, Vector2(s.x * 0.5 - w * 0.5, 100.0 * k), Vector2(w, 80.0 * k))
	_place(_left, Vector2(s.x * 0.5 - w * 0.5, 176.0 * k), Vector2(w, 22.0 * k))
	# the boss bar under the zombie count
	var bw := 440.0 * k
	_place(_boss_name, Vector2(s.x * 0.5 - bw * 0.5, 202.0 * k), Vector2(bw, 24.0 * k))
	_place(_boss_bg, Vector2(s.x * 0.5 - bw * 0.5, 228.0 * k), Vector2(bw, 16.0 * k))
	# the points: top left, under the original health / shield panel (~120 design px high)
	_place(_points_bg, Vector2(24.0 * k, 124.0 * k), Vector2(190.0 * k, 46.0 * k))
	_place(_points, Vector2(38.0 * k, 127.0 * k), Vector2(170.0 * k, 40.0 * k))
	_place(_banner, Vector2(0, 250.0 * k), Vector2(s.x, 70.0 * k))
	_place(_banner_sub, Vector2(0, 318.0 * k), Vector2(s.x, 30.0 * k))
	_place(_prompt, Vector2(0, s.y * 0.70), Vector2(s.x, 36.0 * k))
	var b := 118.0 * k
	buy_btn.add_theme_font_size_override("font_size", roundi(30.0 * k))
	_place(buy_btn, Vector2(s.x - b - 300.0 * k, s.y * 0.5 - b * 0.5), Vector2(b, b))
	# the perks under the points
	_perk_row.position = Vector2(24.0 * k, 180.0 * k)
	_perk_row.add_theme_constant_override("separation", roundi(8.0 * k))
	for c in _perk_row.get_children(): c.custom_minimum_size = Vector2(PERK_ICON, PERK_ICON) * k
	_pu_row.position = Vector2(0, s.y * 0.77)
	_pu_row.size = Vector2(s.x, 70.0 * k)
	_pu_row.add_theme_constant_override("separation", roundi(26.0 * k))
	_layout_squad(k, s)

func _place(c: Control, pos: Vector2, size: Vector2) -> void:
	c.position = pos
	c.size = size

func _process(delta: float) -> void:
	if zm == null: return
	_round.text = str(zm.round_no) if zm.round_no > 0 else ""
	_round_cap.visible = zm.round_no > 0
	_left.text = "ZOMBIES  %d" % zm.remaining() if zm.active() else ""
	_banner_t -= delta
	_hold_t -= delta
	if _hold_t <= 0.0 and not _held.is_empty():
		_show_banner(_held[0], _held[1], _held[2])
		_held = []
	var a := clampf(_banner_t / 0.6, 0.0, 1.0)
	_banner.modulate.a = a; _banner_sub.modulate.a = a
	_poor_t -= delta
	var p: Dictionary = zm.prompt
	var touch: bool = Game.is_touch()
	if p.is_empty() or zm.m.over:
		_prompt.text = ""
		buy_btn.visible = false
	else:
		var key := "" if touch else "[C]  "
		_prompt.text = "%s%s  -  %d" % [key, p.text, int(p.cost)] if int(p.cost) > 0 else key + p.text
		var poor: bool = not p.ok
		_prompt.add_theme_color_override("font_color", Color(1, 0.35, 0.3) if poor or _poor_t > 0.0 else Color.WHITE)
		buy_btn.visible = touch
		buy_btn.modulate = Color(1, 1, 1, 0.5) if poor else Color.WHITE
	_update_powerups()
	_update_boss(delta)
	_update_squad(delta)
	_mark_t += delta
	_marks.queue_redraw()
	if _flash_t > 0.0:
		_flash_t -= delta
		_flash.color.a = clampf(_flash_t / _flash_len, 0.0, 1.0) * 0.85
	for pop in _pops:
		pop.t += delta
		var l: Label = pop.label
		l.position = pop.from + Vector2(pop.dx, -40.0 * _k() * pop.t)
		l.modulate.a = clampf(1.6 - pop.t * 1.6, 0.0, 1.0)
	for pop in _pops.filter(func(q): return q.t > 1.0): pop.label.queue_free()
	_pops = _pops.filter(func(q): return q.t <= 1.0)

func _update_boss(delta: float) -> void:
	var b = zm.boss()
	var on: bool = b != null and not zm.m.over
	_boss_name.visible = on
	_boss_bg.visible = on
	if not on:
		_boss_shown = 1.0
		return
	var f: float = clampf(b.hp / maxf(1.0, b.max_hp), 0.0, 1.0)
	_boss_shown = maxf(f, move_toward(_boss_shown, f, delta * 0.35))
	var big: bool = b.kind == "overlord"   # Z9: its name, its phase, a fiery bar
	var title: String = "%s  -  PHASE %d" % [KINDS.OVERLORD_NAME, b.phase] if big else KINDS.BOSS_NAME
	if _boss_name.text != title:
		_boss_name.text = title
		_boss_name.add_theme_color_override("font_color", Color(1.0, 0.45, 0.2) if big else Color(0.9, 0.6, 1.0))
		_boss_fill.color = Color(0.85, 0.12, 0.05) if big else Color(0.72, 0.1, 0.32)
	var k := _k()
	var inner := _boss_bg.size - Vector2(4, 4) * k
	_boss_fill.position = Vector2(2, 2) * k
	_boss_fill.size = Vector2(inner.x * f, inner.y)
	_boss_lag.position = _boss_fill.position
	_boss_lag.size = Vector2(inner.x * _boss_shown, inner.y)

## The round's last few (ZombieMode.marked): a red chevron over each one on screen, an arrow at the
## screen edge towards each one off screen or behind the camera. They pulse.
func _draw_marks() -> void:
	if zm.m.over: return
	_draw_downed()
	var list: Array = zm.marked()
	var bx = zm.box
	var box_on: bool = bx != null and bx.mark_t > 0.0 and bx._box.visible
	if list.is_empty() and not box_on: return
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var k := _k()
	var pulse := 0.75 + 0.25 * sin(_mark_t * 6.0)
	var col := Color(RED.r, RED.g + 0.1, RED.b, 0.9 * pulse)
	var line := Color(0.08, 0.0, 0.0, 0.8 * pulse)
	for z in list:
		_mark(cam, z.global_position + Vector3.UP * (2.1 * z.size), col, line, 17.0 * k)
	# Z7: where the Mystery Box landed, in its own cyan, for a while after it moves
	if box_on:
		var fade := clampf(bx.mark_t / 2.0, 0.0, 1.0)
		_mark(cam, bx.pos() + Vector3.UP * 1.9, Color(0.35, 0.9, 1.0, 0.95 * pulse * fade), Color(0.0, 0.05, 0.1, 0.8 * pulse * fade), 19.0 * k)

## A marker over `head`: a triangle above it on screen, or an arrow on the screen's edge pointing
## the way to it.
func _mark(cam: Camera3D, head: Vector3, col: Color, line: Color, r: float) -> void:
	var k := _k()
	var s := _marks.size
	var c := s * 0.5
	var pulse := 0.75 + 0.25 * sin(_mark_t * 6.0)
	if true:
		var behind := cam.is_position_behind(head)
		var sp := cam.unproject_position(head)
		var inset := 46.0 * k
		var on := not behind and sp.x > inset and sp.x < s.x - inset and sp.y > inset and sp.y < s.y - inset
		if on:
			var tip := sp + Vector2(0, -6.0 * k * pulse)
			var pts := PackedVector2Array([tip + Vector2(-r, -r * 1.2), tip + Vector2(r, -r * 1.2), tip])
			_marks.draw_colored_polygon(pts, col)
			_marks.draw_polyline(pts + PackedVector2Array([pts[0]]), line, maxf(1.0, 2.0 * k))
			return
		# off screen: an arrow on the edge, pointing at it
		var d := sp - c
		if behind: d = -d
		if d.length() < 1.0: d = Vector2(0, 1)
		d = d.normalized()
		var half := c - Vector2(inset, inset)
		var t := minf(half.x / maxf(0.001, absf(d.x)), half.y / maxf(0.001, absf(d.y)))
		var at := c + d * t
		var side := Vector2(-d.y, d.x)
		var pts2 := PackedVector2Array([at + d * r * 1.4, at - d * r * 0.6 + side * r, at - d * r * 0.6 - side * r])
		_marks.draw_colored_polygon(pts2, col)
		_marks.draw_polyline(pts2 + PackedVector2Array([pts2[0]]), line, maxf(1.0, 2.0 * k))

func _on_points(total: int, delta: int) -> void:
	_points.text = str(total)
	if delta == 0: return
	if _pops.size() > 8:
		_pops[0].label.queue_free(); _pops.pop_front()
	var l := _label(22 if absi(delta) < 100 else 26, GOLD if delta > 0 else Color(1, 0.4, 0.3))
	l.add_theme_font_size_override("font_size", maxi(1, roundi(float(l.get_meta("size")) * _k())))
	l.add_theme_constant_override("outline_size", maxi(1, roundi(5.0 * _k())))
	l.text = ("+%d" % delta) if delta > 0 else str(delta)
	l.size = Vector2(120, 30) * _k()
	var from := _points_bg.position + Vector2(_points_bg.size.x + 6.0 * _k(), 6.0 * _k())
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_pops.append({"label": l, "t": 0.0, "from": from, "dx": randf_range(0.0, 30.0) * _k()})

func _on_round_started(r: int) -> void:
	var sub := "THE DEAD ARE RISING" if r == 1 else ("THE %s IS COMING" % KINDS.BOSS_NAME if KINDS.is_boss_round(r) else "")
	if r == KINDS.OVERLORD_ROUND and not zm.overlord_slain: sub = "%s IS COMING" % KINDS.OVERLORD_NAME
	_show_banner("ROUND %d" % r, sub, 2.4)

func _on_round_ended(r: int) -> void:
	if _hold_t > 0.0: _held = ["ROUND %d" % r, "SURVIVED", 2.2]
	else: _show_banner("ROUND %d" % r, "SURVIVED", 2.2)

func _on_announce(t: String, sub: String) -> void:
	if t.begins_with(KINDS.OVERLORD_NAME + " IS SLAIN"):
		_show_banner(t, sub, 3.6)
		_hold_t = 3.2
		return
	_show_banner(t, sub, 2.6)

func _show_banner(title: String, sub: String, t: float) -> void:
	_banner.text = title
	_banner_sub.text = sub
	_banner_sub.self_modulate = Color.WHITE
	_banner_t = t

func _on_perks(perks: Array, banner := true) -> void:
	for c in _perk_row.get_children(): c.queue_free()
	var k := _k()
	for id in perks:
		var p: Dictionary = ST.PERKS[id]
		var panel := Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = p.color.darkened(0.25)
		sb.border_color = p.glow
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(8)
		panel.add_theme_stylebox_override("panel", sb)
		panel.custom_minimum_size = Vector2(PERK_ICON, PERK_ICON) * k
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var tr := TextureRect.new()
		tr.texture = NGUIView.sprite_tex("Equipments", p.icon)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tr.offset_left = 4; tr.offset_top = 4; tr.offset_right = -4; tr.offset_bottom = -4
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(tr)
		_perk_row.add_child(panel)
	if banner and not perks.is_empty():
		var last: Dictionary = ST.PERKS[perks.back()]
		_show_banner(last.name, last.desc, 2.2)

func _on_weapon(id: String, upgraded: bool) -> void:
	var ars = load("res://mods/comi_zombies/zombie_arsenal.gd")
	var nm: String = ars.name_of(id)
	var w = ars.owned(zm.player, id) if upgraded else null
	var lv: int = ars.pap_level(w) if w else 0
	if upgraded and lv >= 3:   # Z8: Ascended, and what it gives
		var g: Dictionary = ars.gift(w)
		_show_banner(nm + "  ASCENDED", (g.name + "  ·  " + g.desc) if not g.is_empty() else "", 3.4)
		_banner_sub.self_modulate = Color(1.0, 0.8, 0.3)
		return
	if upgraded: _show_banner(nm, "UPGRADED  II" if lv >= 2 else "UPGRADED", 2.4 if lv >= 2 else 2.2)
	else: _show_banner(nm, "", 1.6)
	if lv >= 2: _banner_sub.self_modulate = Color(1.0, 0.3, 0.25)   # Z5: the crimson tier

func _update_powerups() -> void:
	var pu = zm.powerups
	if pu == null: return
	var k := _k()
	for kind in ["double", "insta"]:
		var left: float = pu.timers.get(kind, 0.0)
		if left > 0.0 and not _pu_items.has(kind):
			var box := VBoxContainer.new()
			box.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.alignment = BoxContainer.ALIGNMENT_CENTER
			var ic: Control
			if PU.KINDS[kind].icon != "":
				var tr := TextureRect.new()
				tr.texture = NGUIView.sprite_tex("Equipments", PU.KINDS[kind].icon)
				tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				ic = tr
			else:
				var x2 := _label(34, GOLD)
				x2.text = "x2"
				x2.add_theme_font_size_override("font_size", roundi(34.0 * k))
				x2.add_theme_constant_override("outline_size", maxi(1, roundi(6.0 * k)))
				ic = x2
			ic.custom_minimum_size = Vector2(52, 52) * k
			ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			if ic.get_parent(): ic.get_parent().remove_child(ic)
			box.add_child(ic)
			var l := _label(20, Color(0.55, 1.0, 0.55))
			remove_child(l)
			l.add_theme_font_size_override("font_size", roundi(20.0 * k))
			l.add_theme_constant_override("outline_size", maxi(1, roundi(4.0 * k)))
			box.add_child(l)
			_pu_row.add_child(box)
			_pu_items[kind] = {"box": box, "label": l}
		if _pu_items.has(kind):
			var it: Dictionary = _pu_items[kind]
			if left <= 0.0:
				it.box.queue_free()
				_pu_items.erase(kind)
			else:
				it.label.text = str(ceili(left))
				it.box.modulate.a = 1.0 if left > 5.0 or fmod(left, 0.5) > 0.2 else 0.3

func flash(col: Color, t: float) -> void:
	_flash.color = Color(col.r, col.g, col.b, 0.85)
	_flash_t = t
	_flash_len = t

func flash_poor() -> void:
	_poor_t = 0.6

func show_game_over(res: Dictionary) -> void:
	_show_banner("GAME OVER", "YOU SURVIVED %d ROUND%s" % [res.survived, "" if res.survived == 1 else "S"], 99.0)
	_prompt.text = ""
	buy_btn.visible = false

# ---------------------------------------------------------------- squad (Z4)
func _squad_on() -> bool:
	return zm.squad != null and zm.squad.size() > 1

func _build_squad() -> void:
	_toast = _label(24, Color(1, 0.93, 0.8))
	_toast.modulate.a = 0.0
	if not _squad_on(): return
	zm.squad.note.connect(_on_note)
	for a in zm.squad.mates():   # the bots and (N2) the other LAN players
		var bg := ColorRect.new()
		bg.color = Color(0, 0, 0, 0.55)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg)
		var bar := ColorRect.new()
		bar.color = MATE
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_child(bar)
		var n := _label(20, MATE)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		n.text = a.display_name.to_upper()
		var pts := _label(20, GOLD)
		pts.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_team.append({"a": a, "name": n, "pts": pts, "bg": bg, "bar": bar})
	_down_tint = ColorRect.new()
	_down_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_down_tint.color = Color(0.45, 0.0, 0.0, 0.0)
	_down_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_down_tint)
	move_child(_down_tint, 0)
	_down_title = _label(54, RED)
	_down_sub = _label(24, Color(1, 0.93, 0.8))
	_rev_cap = _label(22, HELP)
	_rev_bg = Panel.new()
	_rev_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rb := StyleBoxFlat.new()
	rb.bg_color = Color(0, 0.05, 0.0, 0.7)
	rb.border_color = Color(HELP, 0.9)
	rb.set_border_width_all(2)
	rb.set_corner_radius_all(4)
	_rev_bg.add_theme_stylebox_override("panel", rb)
	add_child(_rev_bg)
	_rev_fill = ColorRect.new()
	_rev_fill.color = HELP
	_rev_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rev_bg.add_child(_rev_fill)
	for c in [_down_title, _down_sub, _rev_cap, _rev_bg]: c.visible = false

func _squad_labels() -> Array:
	var out: Array = [_toast]
	for r in _team: out += [r.name, r.pts]
	if _down_title: out += [_down_title, _down_sub, _rev_cap]
	return out

func _layout_squad(k: float, s: Vector2) -> void:
	_place(_toast, Vector2(0, 352.0 * k), Vector2(s.x, 30.0 * k))
	if not _squad_on(): return
	# the bots under the perks: name, points, a health bar
	var y := 236.0 * k
	for r in _team:
		_place(r.name, Vector2(28.0 * k, y), Vector2(120.0 * k, 24.0 * k))
		_place(r.pts, Vector2(110.0 * k, y), Vector2(104.0 * k, 24.0 * k))
		_place(r.bg, Vector2(28.0 * k, y + 25.0 * k), Vector2(186.0 * k, 6.0 * k))
		y += 40.0 * k
	_place(_down_title, Vector2(0, s.y * 0.30), Vector2(s.x, 64.0 * k))
	_place(_down_sub, Vector2(0, s.y * 0.30 + 62.0 * k), Vector2(s.x, 30.0 * k))
	var bw := 360.0 * k
	_place(_rev_cap, Vector2(s.x * 0.5 - bw * 0.5, s.y * 0.60), Vector2(bw, 26.0 * k))
	_place(_rev_bg, Vector2(s.x * 0.5 - bw * 0.5, s.y * 0.60 + 28.0 * k), Vector2(bw, 14.0 * k))

func _on_note(text: String) -> void:
	_toast.text = text
	_toast_t = 2.4

func _update_squad(delta: float) -> void:
	_toast_t -= delta
	_toast.modulate.a = clampf(_toast_t / 0.5, 0.0, 1.0)
	if not _squad_on(): return
	var sq = zm.squad
	var over: bool = zm.m.over
	for r in _team:
		var a = r.a
		var st: Dictionary = sq.info[a]
		var bar: ColorRect = r.bar
		var w: float = r.bg.size.x
		if st.out:
			r.name.add_theme_color_override("font_color", Color(0.55, 0.55, 0.55))
			r.pts.text = "OUT"
			bar.size = Vector2(0, r.bg.size.y)
		elif st.down:
			var blink := 0.6 + 0.4 * sin(_mark_t * 8.0)
			r.name.add_theme_color_override("font_color", Color(1, 0.3, 0.25, blink))
			r.pts.text = "DOWN %d" % ceili(st.bleed)
			bar.color = HELP
			bar.size = Vector2(w * clampf(st.revive / SQ.REVIVE_TIME, 0.0, 1.0), r.bg.size.y)
		else:
			r.name.add_theme_color_override("font_color", MATE)
			r.pts.text = str(int(st.points))
			var f: float = clampf(a.hp / maxf(1.0, a.max_hp), 0.0, 1.0)
			bar.color = MATE if f > 0.35 else Color(1, 0.4, 0.3)
			bar.size = Vector2(w * f, r.bg.size.y)
	# the player down / out
	var me: Dictionary = sq.info[zm.player]
	var down: bool = (me.down or me.out) and not over
	_down_tint.color.a = move_toward(_down_tint.color.a, 0.32 if down else 0.0, delta * 1.5)
	_down_title.visible = down
	_down_sub.visible = down
	if me.down:
		_down_title.text = "YOU ARE DOWN"
		var by = me.by
		_down_sub.text = ("%s IS REVIVING YOU" % by.display_name.to_upper()) if by != null \
			else "BLEEDING OUT  %d   -   YOUR SQUAD IS COMING" % ceili(me.bleed)
	elif me.out:
		_down_title.text = "BLED OUT"
		_down_sub.text = "YOU ARE BACK NEXT ROUND IF YOUR SQUAD HOLDS ON"
	# a revive bar: someone reviving the player, or the player reviving someone
	var rev = null
	var cap := ""
	if me.down and me.by != null:
		rev = me
		cap = "REVIVING..."
	else:
		for a in sq.downed():
			if sq.info[a].by == zm.player:
				rev = sq.info[a]
				cap = "REVIVING " + a.display_name.to_upper()
	var on: bool = rev != null and not over
	_rev_cap.visible = on
	_rev_bg.visible = on
	if on:
		_rev_cap.text = cap
		var k := _k()
		var inner := _rev_bg.size - Vector2(4, 4) * k
		_rev_fill.position = Vector2(2, 2) * k
		_rev_fill.size = Vector2(inner.x * clampf(rev.revive / SQ.REVIVE_TIME, 0.0, 1.0), inner.y)

## A green cross over each downed teammate (an arrow on the screen edge when he is out of view), with
## the distance and the bleed-out time.
func _draw_downed() -> void:
	if not _squad_on(): return
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var k := _k()
	var s := _marks.size
	var c := s * 0.5
	var pulse := 0.75 + 0.25 * sin(_mark_t * 5.0)
	var col := Color(HELP, 0.95 * pulse)
	var line := Color(0.0, 0.08, 0.0, 0.85)
	var font := NGUIView.font(FONT)
	var fs := maxi(8, roundi(18.0 * k))
	var arm := 7.0 * k
	var r := 18.0 * k
	for a in zm.squad.downed():
		if a == zm.player: continue
		var at3: Vector3 = a.global_position + Vector3.UP * 0.9
		var behind := cam.is_position_behind(at3)
		var sp := cam.unproject_position(at3)
		var inset := 52.0 * k
		var on := not behind and sp.x > inset and sp.x < s.x - inset and sp.y > inset and sp.y < s.y - inset
		var at := sp
		if not on:
			var d := sp - c
			if behind: d = -d
			if d.length() < 1.0: d = Vector2(0, 1)
			d = d.normalized()
			var half := c - Vector2(inset, inset)
			at = c + d * minf(half.x / maxf(0.001, absf(d.x)), half.y / maxf(0.001, absf(d.y)))
		# the cross on a dark disc
		_marks.draw_circle(at, r, Color(0, 0, 0, 0.55))
		_marks.draw_arc(at, r, 0, TAU, 24, col, maxf(1.0, 2.5 * k))
		_marks.draw_rect(Rect2(at - Vector2(arm * 0.4, arm * 1.4), Vector2(arm * 0.8, arm * 2.8)), col)
		_marks.draw_rect(Rect2(at - Vector2(arm * 1.4, arm * 0.4), Vector2(arm * 2.8, arm * 0.8)), col)
		var dist: float = zm.player.global_position.distance_to(a.global_position)
		var txt := "%s  %dm  %ds" % [a.display_name.to_upper(), roundi(dist), ceili(zm.squad.info[a].bleed)]
		var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var tp := at + Vector2(-tw * 0.5, r + fs * 1.1)
		tp.x = clampf(tp.x, 6.0 * k, s.x - tw - 6.0 * k)   # the edge arrows' captions stay on screen
		_marks.draw_string_outline(font, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, maxi(1, roundi(4.0 * k)), line)
		_marks.draw_string(font, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
