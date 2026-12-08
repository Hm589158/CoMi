class_name LuckyWheel
extends Control
## G23: the lucky wheel itself (port addition, see Profile.wheel_*). The game's own art and palette:
## a dark teal disc with cyan dividers, a rarity band per slot, the item icons from the Equipments
## atlas (currencies from CommonUI), a metal rim with chasing gold bulbs, the MapUI NQ light burst
## behind it, the ShopUI skill ring as the hub and a gold pointer at the top.
## spin_to() turns it to a slot: a short wind-back, then about six turns easing out over 5 s; the
## pointer flicks and `tick` fires at every divider, `stopped` when it rests.

signal tick
signal stopped
signal hub_pressed

const RARITY_COLOR := {
	"common": Color(0.55, 0.8, 0.88), "uncommon": Color(0.35, 0.9, 0.45), "rare": Color(0.25, 0.6, 1.0),
	"epic": Color(0.78, 0.42, 1.0), "legendary": Color(1.0, 0.76, 0.2)}
const FILL_A := Color(0.016, 0.105, 0.15)
const FILL_B := Color(0.03, 0.15, 0.21)
const CYAN := Color(0.18, 0.68, 0.82)
const GOLD := Color(0.95, 0.85, 0.4)
const RIM := Color(0.02, 0.06, 0.09)
const BULBS := 24
const SPIN_TIME := 5.0
const SPIN_TURNS := 6
const FONT := "res://game/ui/fonts/BN Elements.ttf"

var slots: Array = []
var angle := 0.0                 # disc rotation in radians
var spinning := false
var hub_text := "SPIN"
var _disc: Control
var _burst: TextureRect
var _pointer: Control
var _hub: TextureButton
var _hub_label: Label
var _holders: Array[Control] = []
var _icons: Array[TextureRect] = []
var _amounts: Array[Label] = []
var _last_seg := -1
var _flick := 0.0                # pointer flick, decays
var _win := -1                   # slot flashing after a spin
var _win_t := 0.0
var _time := 0.0
var _tween: Tween

static func prize_icon(s: Dictionary) -> Texture2D:
	match str(s.get("kind", "")):
		"weapon", "avatar": return NGUIView.sprite_tex("Equipments", str(Profile.item_data(s.id).get("IconName", s.id)))
		"prop": return NGUIView.sprite_tex("Equipments", str(Profile.prop_data(s.id).get("IconName", "")))
		"hero": return NGUIView.sprite_tex("Equipments", str(Profile.prof_data(s.id).get("IconName", "")))
		"gold": return NGUIView.sprite_tex("CommonUI", "JB")
		"crystal": return NGUIView.sprite_tex("CommonUI", "SJ")
		"obsidian": return NGUIView.sprite_tex("CommonUI", "HYS")
	return null

static func prize_name(s: Dictionary) -> String:
	match str(s.get("kind", "")):
		"weapon", "avatar": return str(Profile.item_data(s.id).get("TextName", s.id))
		"prop": return str(Profile.prop_data(s.id).get("Name", s.id))
		"hero": return str(DB.AVATARS.get(Profile.prof_data(s.id).get("avatar", ""), {}).get("TextName", "HERO"))
		"gold": return "%d GOLD" % int(s.amount)
		"crystal": return "%d CRYSTALS" % int(s.amount)
		"obsidian": return "%d OBSIDIAN" % int(s.amount)
	return ""

static func prize_kind(s: Dictionary) -> String:
	return {"weapon": "WEAPON", "avatar": "ARMOR", "prop": "ACCESSORY", "hero": "HERO"}.get(str(s.get("kind", "")), "CURRENCY")

static func is_currency(s: Dictionary) -> bool:
	return str(s.get("kind", "")) in ["gold", "crystal", "obsidian"]

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_burst = TextureRect.new()
	_burst.texture = NGUIView.sprite_tex("MapUI", "NQ")
	_burst.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_burst.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_burst.modulate = Color(0.6, 0.95, 1.0, 0.75)
	_burst.show_behind_parent = true
	add_child(_burst)
	_disc = Control.new()
	_disc.name = "Disc"
	_disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_disc.draw.connect(_draw_disc)
	add_child(_disc)
	_pointer = Control.new()
	_pointer.name = "Pointer"
	_pointer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pointer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pointer.draw.connect(_draw_pointer)
	add_child(_pointer)
	_hub = TextureButton.new()
	_hub.name = "Hub"
	_hub.texture_normal = NGUIView.sprite_tex("ShopUI", "BG-jinengquan")
	_hub.ignore_texture_size = true
	_hub.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	_hub.pressed.connect(func(): hub_pressed.emit())
	add_child(_hub)
	_hub_label = _label(22, GOLD)
	_hub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hub_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hub.add_child(_hub_label)
	resized.connect(_layout)
	_layout()

func _label(size_px: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", NGUIView.font(FONT))
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 5)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func radius() -> float:
	return minf(size.x, size.y) * 0.5 - 4.0

func set_slots(s: Array) -> void:
	slots = s.duplicate(true)
	_win = -1
	for n in _holders: n.queue_free()
	_holders.clear(); _icons.clear(); _amounts.clear()
	for i in slots.size():
		# a holder at the slot's centre keeps its icon and amount upright while the disc turns
		var h := Control.new()
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_disc.add_child(h)
		_holders.append(h)
		var ic := TextureRect.new()
		ic.texture = prize_icon(slots[i])
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(ic)
		_icons.append(ic)
		var am := _label(15, GOLD)
		am.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		am.text = ("x%d" % int(slots[i].amount)) if is_currency(slots[i]) else ""
		h.add_child(am)
		_amounts.append(am)
	_layout()

func set_hub_text(t: String) -> void:
	hub_text = t
	if _hub_label: _hub_label.text = t

func _layout() -> void:
	if _disc == null: return
	var r := radius()
	var c := size * 0.5
	_disc.size = Vector2(r, r) * 2.0
	_disc.position = c - Vector2(r, r)
	_disc.pivot_offset = Vector2(r, r)
	_disc.rotation = angle
	_burst.size = Vector2(r, r) * 2.9
	_burst.pivot_offset = _burst.size * 0.5
	_burst.position = c - _burst.size * 0.5
	var hr := r * 0.27
	_hub.size = Vector2(hr, hr) * 2.0
	_hub.position = c - Vector2(hr, hr)
	_hub_label.size = _hub.size
	_hub_label.add_theme_font_size_override("font_size", int(clampf(r * 0.085, 14, 30)))
	_hub_label.text = hub_text
	var n := maxi(1, slots.size())
	var step := TAU / n
	for i in _holders.size():
		var a := -PI * 0.5 + i * step
		var h := _holders[i]
		h.position = Vector2(r, r) + Vector2(cos(a), sin(a)) * r * 0.6
		h.rotation = -angle
		var cur := is_currency(slots[i])
		var box := r * (0.27 if cur else 0.38)
		var ic := _icons[i]
		ic.size = Vector2(box, box)
		ic.position = Vector2(-box * 0.5, -box * (0.62 if cur else 0.5))
		var am := _amounts[i]
		am.add_theme_font_size_override("font_size", int(clampf(r * 0.07, 12, 26)))
		am.size = Vector2(r * 0.4, r * 0.1)
		am.position = Vector2(-r * 0.2, box * 0.36)
	_disc.queue_redraw()
	queue_redraw()

## Segment under the pointer for a disc rotation.
func segment_at(rot: float) -> int:
	var n := maxi(1, slots.size())
	var step := TAU / n
	return posmod(int(floor(fposmod(-rot + step * 0.5, TAU) / step)), n)

## Turns to slot `i`: returns the tween so callers (tests) can wait on it; `stopped` fires at the end.
func spin_to(i: int, duration := SPIN_TIME) -> Tween:
	var n := maxi(1, slots.size())
	var step := TAU / n
	var jitter := randf_range(-0.32, 0.32) * step
	var rest := fposmod(-i * step + jitter, TAU)
	var target := angle - fposmod(angle, TAU) + TAU * SPIN_TURNS + rest
	if target - angle < TAU * (SPIN_TURNS - 0.5): target += TAU
	spinning = true
	_win = -1
	_last_seg = segment_at(angle)
	if _tween: _tween.kill()
	_tween = create_tween()
	var back := minf(0.08 * duration, 0.35)
	_tween.tween_method(_set_angle, angle, angle - step * 0.18, back).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_method(_set_angle, angle - step * 0.18, target, duration - back).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	_tween.tween_callback(_on_stop.bind(i))
	return _tween

func _on_stop(i: int) -> void:
	spinning = false
	_win = i
	_win_t = 0.0
	stopped.emit()

func _set_angle(a: float) -> void:
	angle = a
	if _disc: _disc.rotation = a
	for n in _holders: n.rotation = -a    # icons and amounts stay upright as the disc turns
	var seg := segment_at(a)
	if spinning and seg != _last_seg:
		_last_seg = seg
		_flick = 1.0
		tick.emit()

func _process(delta: float) -> void:
	_time += delta
	_flick = maxf(0.0, _flick - delta * 7.0)
	if _burst: _burst.rotation += delta * (1.6 if spinning else 0.25)
	if _win >= 0: _win_t += delta
	_disc.queue_redraw()
	_pointer.queue_redraw()
	queue_redraw()

# ------------------------------------------------------------------ drawing
func _draw_disc() -> void:
	var r := radius()
	if r < 8.0: return
	var c := Vector2(r, r)
	var n := maxi(1, slots.size())
	var step := TAU / n
	var inner := r * 0.87
	for i in n:
		var a0 := -PI * 0.5 + (i - 0.5) * step
		var a1 := a0 + step
		var tier: String = slots[i].get("tier", "common") if i < slots.size() else "common"
		var rc: Color = RARITY_COLOR[tier]
		_draw_sector(c, 0.0, inner, a0, a1, FILL_A if i % 2 == 0 else FILL_B, FILL_A if i % 2 == 0 else FILL_B)
		# rarity glow rising to the rim, and a solid band at it
		_draw_sector(c, inner * 0.55, inner * 0.93, a0, a1, Color(rc, 0.0), Color(rc, 0.42 if tier in ["epic", "legendary"] else 0.28))
		_draw_sector(c, inner * 0.93, inner, a0, a1, Color(rc, 0.95), Color(rc, 0.95))
		if i == _win:
			var pulse := 0.5 + 0.5 * sin(_win_t * 14.0)
			_draw_sector(c, 0.0, inner, a0, a1, Color(1, 1, 1, 0.05 + 0.2 * pulse), Color(rc, 0.15 + 0.35 * pulse))
	for i in n:
		var a := -PI * 0.5 + (i - 0.5) * step
		var d := Vector2(cos(a), sin(a))
		_disc.draw_line(c + d * r * 0.27, c + d * inner, Color(0, 0, 0, 0.55), 5.0, true)
		_disc.draw_line(c + d * r * 0.27, c + d * inner, Color(CYAN, 0.85), 2.0, true)
		_disc.draw_circle(c + d * inner * 0.965, r * 0.018, Color(0.75, 0.92, 1.0), true, -1.0, true)

func _draw_sector(c: Vector2, r0: float, r1: float, a0: float, a1: float, col0: Color, col1: Color) -> void:
	if r1 - r0 < 1.0: return
	var seg := 18
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	for k in seg + 1:
		var a := lerpf(a0, a1, float(k) / seg)
		pts.append(c + Vector2(cos(a), sin(a)) * r1); cols.append(col1)
	if r0 < 1.0:
		pts.append(c); cols.append(col0)   # a pie slice
	else:
		for k in range(seg, -1, -1):
			var a := lerpf(a0, a1, float(k) / seg)
			pts.append(c + Vector2(cos(a), sin(a)) * r0); cols.append(col0)
	_disc.draw_polygon(pts, cols)

func _draw() -> void:
	var r := radius()
	if r < 8.0: return
	var c := size * 0.5
	# glow, rim and its edges
	draw_circle(c, r * 1.03, Color(CYAN, 0.10), true, -1.0, true)
	draw_arc(c, r * 0.935, 0, TAU, 96, RIM, r * 0.13, true)
	draw_arc(c, r, 0, TAU, 96, CYAN, 2.5, true)
	draw_arc(c, r * 0.87, 0, TAU, 96, CYAN, 2.0, true)
	draw_arc(c, r * 0.985, 0, TAU, 96, Color(CYAN, 0.35), 1.0, true)
	# chasing bulbs: slow while idle, racing while spinning, all flashing on a win
	var phase := int(_time * (14.0 if spinning else 2.5))
	for k in BULBS:
		var a := -PI * 0.5 + k * TAU / BULBS
		var p := c + Vector2(cos(a), sin(a)) * r * 0.935
		var on := (k + phase) % 3 == 0
		if _win >= 0: on = int(_win_t * 8.0) % 2 == 0
		var br := r * 0.026
		if on:
			draw_circle(p, br * 2.4, Color(GOLD, 0.22), true, -1.0, true)
			draw_circle(p, br, Color(1.0, 0.92, 0.6), true, -1.0, true)
		else:
			draw_circle(p, br, Color(0.22, 0.3, 0.32), true, -1.0, true)

## The pointer: a gold blade over the rim, hinged above it, flicking back at each divider.
func _draw_pointer() -> void:
	var r := radius()
	if r < 8.0: return
	var c := size * 0.5
	var pivot := c + Vector2(0, -r * 1.04)
	var w := r * 0.1
	var h := r * 0.27
	var xf := Transform2D(-_flick * 0.38, pivot)
	var blade := PackedVector2Array()
	var shadow := PackedVector2Array()
	for p in [Vector2(-w, 0), Vector2(w, 0), Vector2(0, h)]:
		var q: Vector2 = xf * p
		blade.append(q)
		shadow.append(q + Vector2(2, 3))
	_pointer.draw_colored_polygon(shadow, Color(0, 0, 0, 0.55))
	_pointer.draw_colored_polygon(blade, Color(1.0, 0.72, 0.18))
	_pointer.draw_colored_polygon(PackedVector2Array([blade[0], xf * Vector2(0, 0), blade[2]]), Color(1.0, 0.86, 0.45))
	_pointer.draw_polyline(PackedVector2Array([blade[0], blade[1], blade[2], blade[0]]), Color(1.0, 0.95, 0.7), 2.0, true)
	_pointer.draw_circle(pivot, w * 0.62, Color(0.45, 0.3, 0.05), true, -1.0, true)
	_pointer.draw_circle(pivot, w * 0.45, Color(1.0, 0.85, 0.4), true, -1.0, true)
