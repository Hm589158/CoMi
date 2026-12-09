class_name NGUIView
extends Control
## Rebuilds an original NGUI 3 hierarchy (exported by tools/ngui_export.py) as Godot Controls.
## Virtual space = NGUI pixels, origin at screen centre, y up, scaled uniformly (never stretched): the
## height is always 720 NGUI pixels (the scenes' manualHeight; it matches the shipped Android build's
## on-screen sizes). Extra width goes to NGUI anchors and, on front-end screens, to the frame strips
## (wide_frames).
## Draw order follows NGUI (panel depth, then widget depth); clicks come from BoxColliders.

signal clicked(node_name: String, path: String)
signal dragged(path: String, delta: Vector2)   # original UIRightMove / PlayerUIShow.RotatePlayer
signal relaid_out   # after every relayout (screen resize)

const VH := 720.0                # NGUI manualHeight (design height of the exported layouts)
const FONT_DEFAULT := "res://game/ui/fonts/BN Elements.ttf"
static var _atlases := {}
static var _tex_cache := {}
static var _fonts := {}

var canvas: Control              # centred, scaled container
var nodes := {}                  # path -> Control
var data := {}                   # path -> node json
var widgets := {}                # path -> visual Control (sprite/label/texture)
var _order := []                 # [panel order depth, depth, seq, item]
var _seq := 0
var _anchored := []              # paths with UIAnchor / UIStretch / widget anchors
var _fid_to_path := {}           # transform fileID -> path
var _wfid_to_path := {}          # widget component fileID -> path
var vw := 1280.0                 # virtual width (depends on aspect)
var vh := VH                     # virtual height (UIRoot.activeHeight)
## Front-end screens on wide phones: the 1136-wide frame keeps a uniform scale (sharp icons and
## text), only its horizontal strips widen to the screen and the top bar spreads to the edges.
var wide_frames := false
const FRAME_W := 1136.0          # width the front-end layouts were designed for
var scrolls := {}                # panel path -> {"content": Control, "clip": Control, "min": float}
var _scroll_motion := {}         # panel -> wheel target or decaying drag velocity
var _drag := {}                  # active scroll drag
var _suppress_click := false
var z_base := 0                  # popups / overlays render above the screen view
var handle_input := true
var cover_backgrounds := true    # scale full-screen BG art to cover wide phones (no black side bars)
const COVER_NAMES := ["BG", "Image_BG", "Texture - background"]         # HUD turns this off and hit-tests multi-touch itself
## The menus' backdrop: one 1136x768 picture cut into nine pieces (BG in the middle, BG-L/-R/-T/-B
## around it and four corners), laid out around the screen centre. It covers the screen as one
## picture; moving or widening its pieces one by one breaks the picture at the edges.
const BACKDROP := "Panel-FullScreenBg"
const BACKDROP_SIZE := Vector2(1136.0, 768.0)
var _buttons := []               # [{"btn": Button, "path": String, "depth": int, "seq": int}]
var _press_colors := {}          # preserve each button's tint/alpha across feedback
var _pressed := ""
var _clip_bindings: Array = []   # item + ancestor clip paths; all math stays in item-local space

func _init() -> void:
	# NGUI exports physical X coordinates, not a locale-mirrored layout. Set this
	# before attaching controls: RTL mirrors their offsets inside sized clip panels.
	layout_direction = Control.LAYOUT_DIRECTION_LTR

func load_json(json_path: String, root_name := "", skip := []) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas = Control.new()
	canvas.layout_direction = Control.LAYOUT_DIRECTION_LTR
	canvas.name = "NGUICanvas"
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(canvas)
	var roots: Array = JSON.parse_string(FileAccess.get_file_as_string(json_path))
	for r in roots:
		var start = r
		if root_name != "":
			start = _find(r, root_name)
			if start == null: continue
		_build(start, canvas, "", 0, skip)
		if root_name != "": break
	_apply_order()
	resized.connect(relayout)
	get_viewport().size_changed.connect(_on_viewport_resized)
	relayout.call_deferred()

## Android changes the window size after start (immersive mode / rotation): always cover the
## visible viewport, whatever the parent did.
func _on_viewport_resized() -> void:
	var vs := get_viewport().get_visible_rect().size
	if size != vs or global_position != Vector2.ZERO:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)   # re-apply; never set size on stretched anchors
		if size != vs:   # parent is not screen-sized (e.g. a 0x0 Control): fall back to explicit geometry
			set_anchors_preset(Control.PRESET_TOP_LEFT)
			global_position = Vector2.ZERO
			size = vs
	relayout()

var _last_vs := Vector2.ZERO
func _process(delta: float) -> void:
	var vs := get_viewport().get_visible_rect().size
	if vs != _last_vs:
		_last_vs = vs
		_on_viewport_resized()
	_step_scroll(delta)
	_update_clips()

func _find(n: Dictionary, name: String):
	if n.name == name: return n
	for c in n.get("children", []):
		var f = _find(c, name)
		if f != null: return f
	return null

# ------------------------------------------------------------------ build
const CLIP_SHADER := """shader_type canvas_item;
uniform vec2 clip_origin;
uniform vec2 clip_axis_x = vec2(1.0, 0.0);
uniform vec2 clip_axis_y = vec2(0.0, 1.0);
uniform vec2 clip_size = vec2(1e6, 1e6);
varying vec2 clip_position;
void vertex() {
	clip_position = clip_origin + clip_axis_x * VERTEX.x + clip_axis_y * VERTEX.y;
}
void fragment() {
	if (clip_position.x < 0.0 || clip_position.y < 0.0 || clip_position.x > clip_size.x || clip_position.y > clip_size.y) discard;
}"""
static var _clip_shader: Shader

func _build(n: Dictionary, parent: Control, ppath: String, panel_depth: int, skip: Array, clip_mat: Material = null) -> void:
	if n.name in skip: return
	var path: String = n.name if ppath == "" else ppath + "/" + n.name
	while nodes.has(path): path += "~"
	var c := Control.new()
	c.layout_direction = Control.LAYOUT_DIRECTION_LTR
	c.name = n.name.validate_node_name()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.position = Vector2(n.pos[0], -n.pos[1])
	c.scale = Vector2(n.scale[0], n.scale[1])
	if "UIRoot" in n.get("scripts", []) or "UICamera" in n.get("scripts", []):
		c.scale = Vector2.ONE; c.position = Vector2.ZERO   # NGUI root carries the world scale (2/720)
	if n.has("rot"): c.rotation = -deg_to_rad(n.rot)
	c.visible = n.active == 1
	parent.add_child(c)
	nodes[path] = c
	data[path] = n
	_fid_to_path[str(n.id)] = path
	var child_parent: Control = c
	if n.has("panel"):
		panel_depth = n.panel.depth
		if n.panel.alpha < 1.0: c.modulate.a = n.panel.alpha
		if int(n.panel.clipping) != 0:
			var cr: Array = n.panel.clip
			var off: Array = n.panel.clip_offset
			var clip := Control.new()
			clip.layout_direction = Control.LAYOUT_DIRECTION_LTR
			clip.name = "_clip"
			# clip_contents + absolute z_index is renderer/GPU dependent: clip in the shader instead
			if _clip_shader == null:
				_clip_shader = Shader.new(); _clip_shader.code = CLIP_SHADER
			clip_mat = ShaderMaterial.new()
			clip_mat.shader = _clip_shader
			clip_mat.set_meta("panel_path", path)
			clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			clip.position = Vector2(cr[0] + off[0] - cr[2] * 0.5, -(cr[1] + off[1]) - cr[3] * 0.5)
			clip.size = Vector2(cr[2], cr[3])
			c.add_child(clip)
			var content := Control.new()
			content.layout_direction = Control.LAYOUT_DIRECTION_LTR
			content.name = "_content"
			content.mouse_filter = Control.MOUSE_FILTER_IGNORE
			content.position = -clip.position
			clip.add_child(content)
			child_parent = content
			scrolls[path] = {"content": content, "clip": clip, "base": content.position.y, "extent": 0.0, "mat": clip_mat}
	if n.has("widget") and n.widget.enabled:
		_wfid_to_path[str(n.widget.get("fid", ""))] = path
		var w := _make_widget(n.widget)
		if w:
			if clip_mat:
				w.material = clip_mat.duplicate()
				_clip_bindings.append({"item": w, "panel": str(clip_mat.get_meta("panel_path"))})
			c.add_child(w)
			widgets[path] = w
			_seq += 1
			_order.append([_order_depth(panel_depth, path), int(n.widget.depth), _seq, w])
	if n.has("collider") and n.collider.enabled:
		_make_button(n, c, path, panel_depth)
	if n.has("ui_anchor") or n.has("stretch") or (n.has("widget") and n.widget.has("anchors")):
		_anchored.append(path)
	for ch in n.get("children", []):
		_build(ch, child_parent, path, panel_depth, skip, clip_mat)

func _pivot(p: int) -> Vector2:
	return Vector2([0.0, 0.5, 1.0][p % 3], [0.0, 0.5, 1.0][p / 3])

static func atlas(name: String) -> Dictionary:
	if not _atlases.has(name):
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://game/ui/atlas/%s.json" % name))
		if d == null: d = {"texture": "", "sprites": {}}
		d["tex"] = load(d.texture) if d.texture != "" else null
		_atlases[name] = d
	return _atlases[name]

static func sprite_tex(atlas_name, sprite: String) -> AtlasTexture:
	if atlas_name == null: return null
	var key := "%s/%s" % [atlas_name, sprite]
	if _tex_cache.has(key): return _tex_cache[key]
	var a := atlas(atlas_name)
	if not a.sprites.has(sprite) or a.tex == null: return null
	var s: Array = a.sprites[sprite]
	var at := AtlasTexture.new()
	at.atlas = a.tex
	at.region = Rect2(s[0], s[1], s[2], s[3])
	_tex_cache[key] = at
	return at

static func sprite_border(atlas_name, sprite: String) -> Array:
	var a := atlas(atlas_name)
	return a.sprites[sprite].slice(4, 8) if a.sprites.has(sprite) else [0, 0, 0, 0]

static func font(path) -> Font:
	var p: String = path if path != null else FONT_DEFAULT
	if not _fonts.has(p):
		var f = load(p)
		_fonts[p] = f if f else ThemeDB.fallback_font
	return _fonts[p]

func _make_widget(w: Dictionary) -> Control:
	var item: Control
	match w.type:
		"UISprite": item = _make_sprite(w)
		"UILabel": item = _make_label(w)
		"UITexture":
			if w.texture == null: return null
			var tr := TextureRect.new()
			var t: Texture2D = load(w.texture)
			var uv: Array = w.uv
			if t and (uv[0] != 0 or uv[1] != 0 or uv[2] != 1 or uv[3] != 1):
				var at := AtlasTexture.new(); at.atlas = t
				var sz := t.get_size()
				at.region = Rect2(uv[0] * sz.x, (1.0 - uv[1] - uv[3]) * sz.y, uv[2] * sz.x, uv[3] * sz.y)
				t = at
			tr.texture = t
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_SCALE
			item = tr
		_: return null
	if item == null: return null
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	item.self_modulate = Color(w.color[0], w.color[1], w.color[2], w.color[3])
	_size_widget(item, w, Vector2(w.w, w.h))
	if item is Label: _fit_label(item)
	return item

func _size_widget(item: Control, w: Dictionary, size: Vector2) -> void:
	# New orphan Controls resolve the OS locale before they inherit our parent.
	# Fix the direction BEFORE writing offsets, otherwise attaching them mirrors X.
	item.layout_direction = Control.LAYOUT_DIRECTION_LTR
	var pv := _pivot(w.pivot)
	item.set_meta("req_size", size)
	item.size = size
	var real := item.size        # a Label grows to its minimum (text) size: position by the real size
	item.position = -pv * real
	item.pivot_offset = pv * real

func _make_sprite(w: Dictionary) -> Control:
	# JSON parses numeric-looking atlas names (the revive digits) as numbers.
	if w.sprite is float or w.sprite is int:
		w = w.duplicate()
		w.sprite = str(int(w.sprite))
	var t := sprite_tex(w.atlas, w.sprite)
	if t == null: return null
	var b := sprite_border(w.atlas, w.sprite)
	var st: int = w.stype
	if st == 1 and (b[0] + b[1] + b[2] + b[3]) > 0:   # Sliced
		var np := NinePatchRect.new()
		np.texture = t
		np.patch_margin_left = b[0]; np.patch_margin_right = b[1]
		np.patch_margin_top = b[2]; np.patch_margin_bottom = b[3]
		np.draw_center = w.fill_center == 1
		return np
	if st == 3:   # Filled
		var pb := TextureProgressBar.new()
		pb.texture_progress = t
		pb.nine_patch_stretch = true
		pb.max_value = 1.0; pb.step = 0.001; pb.value = w.fill
		var modes := {0: TextureProgressBar.FILL_LEFT_TO_RIGHT, 1: TextureProgressBar.FILL_BOTTOM_TO_TOP,
			2: TextureProgressBar.FILL_CLOCKWISE, 3: TextureProgressBar.FILL_CLOCKWISE, 4: TextureProgressBar.FILL_CLOCKWISE}
		var m: int = modes.get(int(w.fill_dir), 0)
		if w.invert == 1:
			m = {0: TextureProgressBar.FILL_RIGHT_TO_LEFT, 1: TextureProgressBar.FILL_TOP_TO_BOTTOM}.get(int(w.fill_dir), TextureProgressBar.FILL_COUNTER_CLOCKWISE)
		pb.fill_mode = m
		return pb
	var tr := TextureRect.new()
	tr.texture = t
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_TILE if st == 2 else TextureRect.STRETCH_SCALE
	tr.flip_h = int(w.flip) in [1, 3]
	tr.flip_v = int(w.flip) in [2, 3]
	return tr

static func strip_codes(t: String) -> String:
	var re := RegEx.create_from_string("\\[(?:[0-9a-fA-F]{6}|-|b|/b|i|/i|u|/u|s|/s|sub|/sub|sup|/sup|c|/c|url=[^\\]]*|/url)\\]")
	return re.sub(t, "", true)

func _make_label(w: Dictionary) -> Control:
	var l := Label.new()
	l.layout_direction = Control.LAYOUT_DIRECTION_LTR
	l.text_direction = Control.TEXT_DIRECTION_LTR
	l.text = strip_codes(w.text).replace("\\n", "\n")
	var f := font(w.get("font"))
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", int(w.size))
	l.add_theme_color_override("font_color", Color.WHITE)
	if w.gradient == 1:
		var gt: Array = w.g_top; var gb: Array = w.g_bottom
		l.add_theme_color_override("font_color", Color((gt[0] + gb[0]) * 0.5, (gt[1] + gb[1]) * 0.5, (gt[2] + gb[2]) * 0.5))
	var ec := Color(w.effect_color[0], w.effect_color[1], w.effect_color[2], w.effect_color[3])
	match int(w.effect):
		1:
			l.add_theme_color_override("font_shadow_color", ec)
			l.add_theme_constant_override("shadow_offset_x", int(w.effect_dist[0]))
			l.add_theme_constant_override("shadow_offset_y", int(w.effect_dist[1]))
		2, 3:
			l.add_theme_color_override("font_outline_color", ec)
			l.add_theme_constant_override("outline_size", maxi(2, int(w.effect_dist[0]) * 3))
	var pv := _pivot(w.pivot)
	var al: int = w.align
	if al == 0: al = [1, 2, 3][int(pv.x * 2.0)]
	l.horizontal_alignment = [HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_CENTER, HORIZONTAL_ALIGNMENT_RIGHT, HORIZONTAL_ALIGNMENT_FILL][al]
	l.vertical_alignment = [VERTICAL_ALIGNMENT_TOP, VERTICAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_BOTTOM][int(pv.y * 2.0)]
	l.add_theme_constant_override("line_spacing", int(w.spacing[1]))
	if int(w.overflow) == 3 or int(w.max_lines) != 1:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.clip_text = false
	l.set_meta("ngui", w)
	return l

## Sets a label's text, applying NGUI ShrinkContent overflow (font shrinks to fit the widget).
func set_text(path: String, text: String) -> void:
	var l = widgets.get(path)
	if not (l is Label): l = _label_under(path)
	if l == null: return
	var plain := strip_codes(text) if text.contains("[") else text
	# HUD values are submitted every frame. Only remeasure changed text or geometry.
	if l.text == plain and l.get_meta("fitted_size", Vector2.ZERO) == l.get_meta("req_size", Vector2.ZERO): return
	l.text = plain
	_fit_label(l)

func _label_under(path: String) -> Label:
	for p in widgets:
		if p.begins_with(path + "/") and widgets[p] is Label: return widgets[p]
	return null

func _fit_label(l: Label) -> void:
	var w: Dictionary = l.get_meta("ngui", {})
	if w.is_empty(): return
	var base := int(w.size)
	var f := l.get_theme_font("font")
	var requested: Vector2 = l.get_meta("req_size", Vector2(w.w, w.h))
	if int(w.overflow) == 0:
		# NGUI ShrinkContent: largest size where every word fits the width and the wrapped text fits the height
		var words := l.text.replace("\n", " ").split(" ", false)
		var s := base
		while s > 8:
			var ok := true
			for wd in words:
				if f.get_string_size(wd, HORIZONTAL_ALIGNMENT_LEFT, -1, s).x > requested.x + 1: ok = false; break
			if ok:
				var wrap_w := requested.x if l.autowrap_mode != TextServer.AUTOWRAP_OFF else -1.0
				var ts := f.get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, wrap_w, s)
				if ts.y <= requested.y + s * 0.35 and (wrap_w > 0 or ts.x <= requested.x + 1): break
			s -= 1
		l.add_theme_font_size_override("font_size", s)
		l.size = Vector2.ZERO   # let it shrink back to the requested size after the font shrank
		_size_widget(l, w, l.get_meta("req_size", Vector2(w.w, w.h)))
	elif int(w.overflow) == 2:
		var sz := f.get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, base) + Vector2(4, 4)
		_size_widget(l, w, sz)
	elif int(w.overflow) == 3:   # NGUI ResizeHeight: fixed width, the height follows the wrapped text
		var h := f.get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, float(w.w), base).y + 4.0
		l.set_meta("req_size", Vector2(w.w, h))
		_size_widget(l, w, Vector2(w.w, h))
	l.set_meta("fitted_size", l.get_meta("req_size", Vector2(w.w, w.h)))

## Height of a label after set_text (NGUI units), e.g. to stack ResizeHeight labels like the original.
func label_height(path: String) -> float:
	var l = widgets.get(path)
	if not (l is Label): return 0.0
	var w: Dictionary = l.get_meta("ngui", {})
	return float(l.get_meta("req_size", Vector2(w.get("w", 0), w.get("h", 0))).y)

func _make_button(n: Dictionary, c: Control, path: String, panel_depth: int) -> void:
	var b := Button.new()
	b.layout_direction = Control.LAYOUT_DIRECTION_LTR
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.name = "_hit"
	var empty := StyleBoxEmpty.new()
	for s in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]: b.add_theme_stylebox_override(s, empty)
	var sz := Vector2(n.collider.size[0], n.collider.size[1])
	b.size = sz
	b.position = Vector2(n.collider.center[0], -n.collider.center[1]) - sz * 0.5
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE   # picked by NGUI depth in _pick(), not by tree order
	c.add_child(b)
	_seq += 1
	# drag-only colliders (UIDragScrollView without any click script) are scroll surfaces: never block buttons
	var sc: Array = n.get("scripts", [])
	var click_scripts := ["UIButton", "UIImageButton", "UIEventTrigger", "UIButtonMessage", "UIToggle", "UIButtonColor", "UIPlaySoundEx"]
	var drag_only: bool = "UIDragScrollView" in sc and not sc.any(func(x): return x in click_scripts) and not n.has("image_button")
	var depth := -1000000 if drag_only else panel_depth * 1000 + _raycast_depth(n)
	_buttons.append({"btn": b, "path": path, "depth": depth, "seq": _seq})
	_seq += 1
	_order.append([_order_depth(panel_depth, path), 1000, _seq, b])

func _image_button_target(path: String):
	var n: Dictionary = data[path]
	if not n.has("image_button"): return null
	var t: String = _fid_to_path.get(str(n.image_button.target), "")
	if t == "" or not widgets.has(t):
		t = _wfid_to_path.get(str(n.image_button.target), "")
	return t if t != "" and widgets.has(t) else null

func _swap_sprite(path: String, sprite: String) -> bool:
	var t = _image_button_target(path)
	if t == null or sprite == "": return false
	var w = widgets[t]
	var tex := sprite_tex(data[t].widget.atlas, sprite)
	if tex == null: return false
	if w is TextureRect or w is NinePatchRect:
		w.texture = tex
		return true
	return false

## UIImageButton.OnPress sprite swap, shared by menus and the multi-touch HUD.
## When no distinct pressed sprite exists, reuse the port's 75% brightness feedback.
func set_button_pressed(path: String, down: bool) -> void:
	if not nodes.has(path): return
	var n: Dictionary = data[path]
	var swapped := false
	if n.has("image_button"):
		swapped = _swap_sprite(path, n.image_button.pressed if down else n.image_button.normal)
		swapped = swapped and n.image_button.pressed != n.image_button.normal
	if down:
		if not _press_colors.has(path): _press_colors[path] = nodes[path].modulate
		if not swapped: nodes[path].modulate = _press_colors[path] * Color(0.75, 0.75, 0.75, 1.0)
	elif _press_colors.has(path):
		nodes[path].modulate = _press_colors[path]
		_press_colors.erase(path)

func _hover_fx(path: String, on: bool) -> void:
	var n: Dictionary = data[path]
	if n.has("image_button") and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_swap_sprite(path, n.image_button.hover if on else n.image_button.normal)

func _on_click(path: String) -> void:
	if _suppress_click:
		_suppress_click = false
		return
	Sfx.play2d(self, "UI_click", -6.0)
	clicked.emit(data[path].name, path)

func _apply_order() -> void:
	_order.sort_custom(func(a, b):
		if a[0] != b[0]: return a[0] < b[0]
		if a[1] != b[1]: return a[1] < b[1]
		return a[2] < b[2])
	var z := 1 + z_base
	for e in _order:
		var item: CanvasItem = e[3]
		item.z_as_relative = false
		item.z_index = mini(z, 4000)
		z += 1
	# buttons are picked in tree order: move higher-depth buttons later in their parent
	for e in _order:
		var item = e[3]
		if item is Button: item.get_parent().move_child(item, -1)

# ------------------------------------------------------------------ layout
## UIRoot.activeHeight: the design height on every screen (ConstrainedOnMobiles, fit height), so
## the layout never depends on the window's pixel size; only its aspect changes the virtual width.
static func active_height(_vp: Viewport) -> float:
	return VH

## This view's design height: front-end screens narrower than the 1136-wide design (4:3 tablets)
## fit the design width instead, so their frame and top bar are never squeezed. The match HUD
## keeps 720: its controls are anchored to the screen corners and fit any width.
func _view_height(s: Vector2) -> float:
	if not wide_frames or s.x <= 0.0 or s.y <= 0.0: return VH
	return maxf(VH, FRAME_W * s.y / s.x)

## Viewport units per NGUI pixel (for screens or overlays that draw in NGUI pixels themselves).
static func ui_scale(vp: Viewport) -> float:
	return vp.get_visible_rect().size.y / active_height(vp)

func screen_virtual() -> Vector2:
	var s := get_viewport().get_visible_rect().size if is_inside_tree() else size
	var h := _view_height(s) if is_inside_tree() else vh
	return Vector2(s.x / maxf(s.y, 1.0) * h, h)

func relayout() -> void:
	var s := get_viewport().get_visible_rect().size if is_inside_tree() else size
	if s.x <= 0 or s.y <= 0: return
	vh = _view_height(s)
	var k := s.y / vh   # uniform, like NGUI: never stretch the art horizontally
	canvas.position = s * 0.5
	canvas.scale = Vector2(k, k)
	vw = s.x / k
	for p in _anchored: _layout_node(p)
	if cover_backgrounds or wide_frames: _cover_backdrop()
	if cover_backgrounds: _cover_bgs()
	if wide_frames: _widen_frames()
	_update_clips()
	relaid_out.emit()

static func _in_backdrop(path: String) -> bool:
	return path.contains("/" + BACKDROP + "/")

func _cover_backdrop() -> void:
	# scaled whole, uniformly, to cover the screen (the extra height is cut at the top and bottom)
	for p in nodes:
		if (p as String).get_file() != BACKDROP: continue
		var k := maxf(1.0, maxf(vw / BACKDROP_SIZE.x, vh / BACKDROP_SIZE.y))
		var c: Control = nodes[p]
		var up: Vector2 = _global_scale(p) / c.scale   # what the parents already scale it by
		c.scale = Vector2(k / absf(up.x), k / absf(up.y))

func _cover_bgs() -> void:
	for p in widgets:
		if _in_backdrop(p): continue
		var n: Dictionary = data[p]
		if not (n.name in COVER_NAMES) or n.has("collider"): continue
		var w: Dictionary = n.widget
		if float(w.w) < 900.0 or float(w.h) < 500.0: continue
		var item: Control = widgets[p]
		var gs := _global_scale(p)
		var k := maxf(1.0, maxf(vw / (float(w.w) * absf(gs.x)), vh / (float(w.h) * absf(gs.y))))
		item.scale = Vector2(k, k)

func _widen_frames() -> void:
	# Like NGUI anchors on a wider screen: the frame grows by `extra`; pieces near its edges (top-bar
	# buttons, frame corners and side posts) move out with it at their own size, horizontal strips and
	# full-frame panels widen by the same amount, everything else (icons, text, cards) stays put.
	var extra := maxf(0.0, vw - FRAME_W)
	for p in nodes:
		if _in_backdrop(p): continue   # _cover_backdrop
		var n: Dictionary = data[p]
		var c: Control = nodes[p]
		var w: Dictionary = n.get("widget", {})
		var gs := _global_scale(p)
		var ew := float(w.get("w", 0.0)) * absf(gs.x)
		var eh := float(w.get("h", 0.0)) * absf(gs.y)
		var in_top: bool = (p as String).contains("/TopGeneral/")
		var side_post: bool = not w.is_empty() and ew <= 140.0 and eh >= 500.0
		if in_top or side_post:
			if not c.has_meta("design_x"): c.set_meta("design_x", c.position.x)
			var dx: float = c.get_meta("design_x")
			if in_top:
				# the top bar's art carries the experience slot and the bank plate: spread its pieces
				# proportionally and stretch only the bar art and the slider with it
				c.position.x = dx * vw / FRAME_W
				if widgets.has(p) and ((n.name as String).begins_with("BG") or n.name == "Image_Top_BG" or (p as String).contains("/Slider_Top_Exp/")):
					widgets[p].scale.x = vw / FRAME_W
				continue
			if absf(dx) >= 300.0: c.position.x = dx + signf(dx) * extra * 0.5
		if w.is_empty() or not widgets.has(p) or n.has("collider") or (n.name as String).contains("Block"): continue
		if n.name in COVER_NAMES and eh >= 500.0: continue   # full-screen art: _cover_bgs
		if ew < 880.0 or ew > 1200.0 or w.get("type", "") == "UILabel": continue   # text keeps its shape
		if eh >= 500.0:
			if n.has("stretch") and n.stretch.enabled: continue   # its own UIStretch sizes it
			# a framed panel narrower than the design (RoomUI's 960x554 "kuang") has no anchor in the
			# original: it keeps its size and shape, centred, with the seats inside it
			if ew < FRAME_W * 0.95: continue
			# full-screen artwork (the title picture): cover the screen uniformly; art taller than the
			# screen keeps its top edge (the logo) and loses the bottom instead of being cut at both ends
			var kc := maxf(1.0, maxf(vw / ew, vh / eh))
			var item: Control = widgets[p]
			if eh >= vh: item.pivot_offset = Vector2(item.size.x * 0.5, 0.0)
			item.scale = Vector2(kc, kc)
			continue
		var kx := (ew + extra) / ew
		if eh > 160.0 and eh * kx <= vh:
			continue   # a picture (the loading map): keep its own size and shape, like the original
		else:
			widgets[p].scale.x = kx   # a frame strip or abstract panel art: widen, keep its height

func _global_virtual(path: String) -> Vector2:
	# NGUI-space (y up) position of a node relative to the canvas centre, ignoring rotation
	var c: Control = nodes[path]
	var pos := Vector2.ZERO
	var node: Node = c
	var acc := Vector2.ONE
	var chain := []
	while node != canvas and node is Control:
		chain.push_front(node); node = node.get_parent()
	for ch in chain:
		pos += Vector2(ch.position.x, -ch.position.y) * acc
		acc *= ch.scale
	return pos

func _global_scale(path: String) -> Vector2:
	var node: Node = nodes[path]
	var acc := Vector2.ONE
	while node != canvas and node is Control:
		acc *= node.scale; node = node.get_parent()
	return acc

func _rect_of(path: String) -> Rect2:
	# returns NGUI-space rect (x=left, y=bottom, w, h)
	if path == "" or not widgets.has(path):
		var sv := Vector2(vw, vh)
		return Rect2(-sv * 0.5, sv)
	var w: Dictionary = data[path].widget
	var gs := _global_scale(path)
	var sz: Vector2 = widgets[path].size * gs
	var g := _global_virtual(path)
	var pv := _pivot(w.pivot)
	return Rect2(g.x - pv.x * sz.x, g.y - (1.0 - pv.y) * sz.y, sz.x, sz.y)

func _set_global_virtual(path: String, g: Vector2) -> void:
	var c: Control = nodes[path]
	var parent: Node = c.get_parent()
	var pg := Vector2.ZERO; var ps := Vector2.ONE
	if parent != canvas:
		var pp := _path_of(parent)
		pg = _global_virtual(pp); ps = _global_scale(pp)
	var local := (g - pg) / ps
	c.position = Vector2(local.x, -local.y)

func _path_of(n: Node) -> String:
	for p in nodes:
		if nodes[p] == n: return p
	return ""

func _layout_node(path: String) -> void:
	var n: Dictionary = data[path]
	var sv := Vector2(vw, vh)
	if n.has("stretch") and n.stretch.enabled:
		var st: Dictionary = n.stretch
		var rel := Vector2(st.rel[0], st.rel[1])
		var target := sv * rel + Vector2(st.pad[0], st.pad[1]) * 2.0
		var gs := _global_scale(path)
		if widgets.has(path):
			var w = widgets[path]
			var cur: Vector2 = w.size
			var ns := cur
			match int(st.style):
				1: ns.x = target.x / gs.x
				2: ns.y = target.y / gs.y
				3: ns = target / gs
				4: ns = Vector2(rel.x * vh, rel.y * vh) / gs
				5, 6:
					var r := maxf(target.x / cur.x, target.y / cur.y) if int(st.style) == 5 else minf(target.x / cur.x, target.y / cur.y)
					ns = cur * r
			_size_widget(w, n.widget, ns)
		else:
			var hit = nodes[path].get_node_or_null("_hit")
			if hit and int(st.style) == 3:
				hit.size = target / gs; hit.position = -hit.size * 0.5
	if n.has("ui_anchor") and n.ui_anchor.enabled:
		var a: Dictionary = n.ui_anchor
		var r := _rect_of(_fid_to_path.get(str(a.container), ""))
		var side: Vector2 = [Vector2(0, 0), Vector2(0, 0.5), Vector2(0, 1), Vector2(0.5, 1), Vector2(1, 1),
			Vector2(1, 0.5), Vector2(1, 0), Vector2(0.5, 0), Vector2(0.5, 0.5)][clampi(int(a.side), 0, 8)]
		var g: Vector2 = r.position + r.size * side + r.size * Vector2(a.rel[0], a.rel[1]) + Vector2(a.px[0], a.px[1])
		_set_global_virtual(path, g)
	if n.has("widget") and n.widget.has("anchors") and widgets.has(path):
		var an: Dictionary = n.widget.anchors
		var cur := _rect_of(path)
		var l := cur.position.x; var r2 := cur.end.x; var b := cur.position.y; var t := cur.end.y
		for side in an:
			var tgt: String = _fid_to_path.get(str(an[side][0]), "")
			var tr := _rect_of(tgt if widgets.has(tgt) else "")
			var rel: float = an[side][1]; var ab: float = an[side][2]
			match side:
				"left": l = tr.position.x + tr.size.x * rel + ab
				"right": r2 = tr.position.x + tr.size.x * rel + ab
				"bottom": b = tr.position.y + tr.size.y * rel + ab
				"top": t = tr.position.y + tr.size.y * rel + ab
		var gs2 := _global_scale(path)
		var ns2 := Vector2(r2 - l, t - b)
		_size_widget(widgets[path], n.widget, ns2 / gs2)
		var pv := _pivot(n.widget.pivot)
		_set_global_virtual(path, Vector2(l + pv.x * ns2.x, t - pv.y * ns2.y))
		var hit2 = nodes[path].get_node_or_null("_hit")
		if hit2 and an.size() >= 2:
			hit2.size = ns2 / gs2
			hit2.position = -pv * hit2.size + (Vector2(0.5, 0.5) - pv) * Vector2.ZERO

# ------------------------------------------------------------------ helpers for screen scripts
func node(path_or_name: String) -> Control:
	if nodes.has(path_or_name): return nodes[path_or_name]
	for p in nodes:
		if p.ends_with("/" + path_or_name) or p == path_or_name: return nodes[p]
	return null

func find_path(suffix: String) -> String:
	for p in nodes:
		if p.ends_with("/" + suffix) or p == suffix: return p
	return ""

func show_node(path_or_name: String, on: bool) -> void:
	var c := node(path_or_name)
	if c: c.visible = on

func set_sprite(path: String, atlas_name: String, sprite: String) -> void:
	var w = widgets.get(path)
	var t := sprite_tex(atlas_name, sprite)
	if w == null and t and data.has(path) and data[path].has("widget") and data[path].widget.type == "UISprite":
		w = _late_sprite(path, atlas_name, sprite)
	if w and t and (w is TextureRect or w is NinePatchRect): w.texture = t
	elif w and t and w is TextureProgressBar: w.texture_progress = t

## CommonModule_TUIMisc.SetImage: the sprite, then UISprite.MakePixelPerfect (its native atlas size).
func set_sprite_pixel_perfect(path: String, atlas_name: String, sprite: String) -> void:
	set_sprite(path, atlas_name, sprite)
	var w = widgets.get(path)
	var t := sprite_tex(atlas_name, sprite)
	if w and t: _size_widget(w, data[path].widget, t.get_size())

## A UISprite whose exported sprite is missing from its atlas (e.g. the HUD skill icons ship as
## "Disable", set from code in the original) has no widget yet: build it now with the real sprite.
func _late_sprite(path: String, atlas_name: String, sprite: String) -> Control:
	var wd: Dictionary = data[path].widget.duplicate()
	wd.atlas = atlas_name; wd.sprite = sprite
	var w := _make_widget(wd)
	if w == null: return null
	var cm: Material = _clip_mat_of(path)
	if cm:
		w.material = cm.duplicate()
		_clip_bindings.append({"item": w, "panel": str(cm.get_meta("panel_path"))})
	nodes[path].add_child(w)
	widgets[path] = w
	_seq += 1
	_order.append([_order_depth(_panel_depth_of(path), path), int(wd.depth), _seq, w])
	_apply_order()
	return w

# ------------------------------------------------------------------ templates & scrolling
## Instantiates another exported hierarchy (e.g. DataGroup_Weapon) under `parent_path`
## at NGUI-local `pos`. Returns the new root path.
func instantiate(json_path: String, parent_path: String, pos: Vector2, rename := "") -> String:
	var roots: Array = JSON.parse_string(FileAccess.get_file_as_string(json_path))
	var n: Dictionary = roots[0].duplicate(true)
	n.pos = [pos.x, pos.y]
	if rename != "": n.name = rename
	var parent: Control = nodes[parent_path]
	var into: Control = parent
	if scrolls.has(parent_path): into = scrolls[parent_path].content
	var pd := _panel_depth_of(parent_path)
	var cm: Material = scrolls[parent_path].mat if scrolls.has(parent_path) else _clip_mat_of(parent_path)
	_build(n, into, parent_path, pd, [], cm)
	_apply_order()
	return parent_path + "/" + n.name

## Copy of an already built node (Object.Instantiate of a template inside the same UI), e.g. the
## hero skill rows of LeftGeneralUI_Profession. Returns the new path.
func clone(src_path: String, parent_path: String, pos: Vector2, rename: String) -> String:
	var n: Dictionary = data[src_path].duplicate(true)
	n.pos = [pos.x, pos.y]
	n.name = rename
	n.active = 1
	var into: Control = scrolls[parent_path].content if scrolls.has(parent_path) else nodes[parent_path]
	var cm: Material = scrolls[parent_path].mat if scrolls.has(parent_path) else _clip_mat_of(parent_path)
	_build(n, into, parent_path, _panel_depth_of(parent_path), [], cm)
	_apply_order()
	return parent_path + "/" + rename

func remove_node(path: String) -> void:
	var c: Control = nodes.get(path)
	if c == null: return
	c.queue_free()
	for p in nodes.keys():
		if p == path or p.begins_with(path + "/"):
			nodes.erase(p); data.erase(p); widgets.erase(p); _anchored.erase(p)
			_scroll_motion.erase(p); scrolls.erase(p)
	_order = _order.filter(func(e): return is_instance_valid(e[3]) and e[3] != c and not c.is_ancestor_of(e[3]))
	_buttons = _buttons.filter(func(e): return is_instance_valid(e.btn) and not c.is_ancestor_of(e.btn))
	_clip_bindings = _clip_bindings.filter(func(e): return is_instance_valid(e.item) and not c.is_ancestor_of(e.item))

## Draw-order key of a panel. NGUI draws whole panels by depth and breaks a tie by instance ID,
## which the export does not keep; the screen backdrop (Panel-FullScreenBg) shares depth 1 with the
## content panels (RoomUI's Panel - Middle_Room) and must stay behind them.
func _order_depth(panel_depth: int, path: String) -> float:
	return panel_depth - (0.5 if path.contains("Panel-FullScreenBg") else 0.0)

func _panel_depth_of(path: String) -> int:
	var p := path
	while p != "":
		if data.has(p) and data[p].has("panel"): return int(data[p].panel.depth)
		p = p.get_base_dir() if "/" in p else ""
	return 0

func remove_children(parent_path: String) -> void:
	var into: Control = scrolls[parent_path].content if scrolls.has(parent_path) else nodes[parent_path]
	for ch in into.get_children():
		if ch.name.begins_with("_"): continue
		ch.queue_free()
	for p in nodes.keys():
		if p.begins_with(parent_path + "/"):
			nodes.erase(p); data.erase(p); widgets.erase(p); _anchored.erase(p)
			_scroll_motion.erase(p); scrolls.erase(p)
	_order = _order.filter(func(e): return is_instance_valid(e[3]) and not e[3].is_queued_for_deletion() and _alive_under(e[3], into))
	if scrolls.has(parent_path): reset_scroll(parent_path)
	_buttons = _buttons.filter(func(e): return is_instance_valid(e.btn) and not into.is_ancestor_of(e.btn))
	_clip_bindings = _clip_bindings.filter(func(e): return is_instance_valid(e.item) and not e.item.is_queued_for_deletion() and not into.is_ancestor_of(e.item))

func _alive_under(item: Node, into: Node) -> bool:
	return not into.is_ancestor_of(item)

func set_scroll_extent(panel_path: String, extent: float) -> void:
	if scrolls.has(panel_path):
		scrolls[panel_path].extent = extent
		_scroll_motion.erase(panel_path)
		_apply_scroll(panel_path, 0.0)

func _scroll_at(screen_pos: Vector2) -> String:
	for p in scrolls:
		var clip: Control = scrolls[p].clip
		if clip.is_visible_in_tree() and clip.get_global_rect().has_point(screen_pos): return p
	return ""

## Immediate scroll remains available for fixtures/programmatic positioning.
func _scroll_by(p: String, dy: float) -> void:
	_scroll_motion.erase(p)
	_apply_scroll(p, dy)

func _apply_scroll(p: String, dy: float) -> void:
	var s: Dictionary = scrolls[p]
	var extent := maxf(0.0, s.extent - s.clip.size.y)
	s.content.position.y = clampf(s.content.position.y + dy, s.base - extent, s.base)

func reset_scroll(p: String) -> void:
	_scroll_motion.erase(p)
	if scrolls.has(p): scrolls[p].content.position.y = scrolls[p].base

func _wheel_scroll(p: String, dy: float) -> void:
	var s: Dictionary = scrolls[p]
	var current: float = s.content.position.y
	var motion: Dictionary = _scroll_motion.get(p, {})
	var target: float = motion.get("target", current)
	_scroll_motion[p] = {"target": clampf(target + dy, s.base - maxf(0.0, s.extent - s.clip.size.y), s.base)}

func _step_scroll(delta: float) -> void:
	if _scroll_motion.is_empty(): return
	for p in _scroll_motion.keys():
		if not scrolls.has(p) or not scrolls[p].clip.is_visible_in_tree():
			_scroll_motion.erase(p); continue
		var motion: Dictionary = _scroll_motion[p]
		var content: Control = scrolls[p].content
		if motion.has("target"):
			content.position.y = lerpf(content.position.y, motion.target, 1.0 - exp(-18.0 * delta))
			if absf(content.position.y - motion.target) < 0.5:
				content.position.y = motion.target; _scroll_motion.erase(p)
		else:
			var old := content.position.y
			var decay := exp(-12.0 * delta)
			_apply_scroll(p, float(motion.velocity) * (1.0 - decay) / 12.0)
			motion.velocity *= decay
			if absf(motion.velocity) < 8.0 or is_equal_approx(old, content.position.y): _scroll_motion.erase(p)

func _input(e: InputEvent) -> void:
	if not is_visible_in_tree() or not handle_input: return
	if (e is InputEventScreenTouch or e is InputEventScreenDrag) and ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true):
		return   # touch arrives again as emulated mouse events; handle those
	if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var sp := _scroll_at(e.position)
		if sp != "":
			_wheel_scroll(sp, 60.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -60.0)
			get_viewport().set_input_as_handled()
		return
	var press: bool = (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch
	if press:
		if e.pressed:
			var sp2 := _scroll_at(e.position)
			_scroll_motion.erase(sp2)
			_drag = {"path": sp2, "start": e.position, "last": e.position, "moved": false, "velocity": 0.0, "time": Time.get_ticks_usec()} if sp2 != "" else {}
			_pressed = _pick(e.position)
			if _pressed != "":
				set_button_pressed(_pressed, true)
				get_viewport().set_input_as_handled()
		else:
			var moved: bool = not _drag.is_empty() and _drag.moved
			if moved and Time.get_ticks_usec() - int(_drag.time) < 150000:
				_scroll_motion[_drag.path] = {"velocity": _drag.velocity}
			_drag = {}
			if _pressed != "":
				var p := _pressed
				_pressed = ""
				if nodes.has(p): set_button_pressed(p, false)
				get_viewport().set_input_as_handled()
				if not moved and nodes.has(p) and _hit_rect(p).has_point(e.position): _on_click(p)
	elif (e is InputEventMouseMotion or e is InputEventScreenDrag) and _pressed != "" and "UIRightMove" in data[_pressed].get("scripts", []):
		if nodes[_pressed].is_visible_in_tree():
			dragged.emit(_pressed, e.relative / canvas.scale)
			get_viewport().set_input_as_handled()
	elif (e is InputEventMouseMotion or e is InputEventScreenDrag) and not _drag.is_empty():
		if e.position.distance_to(_drag.start) > 12.0 and not _drag.moved:
			_drag.moved = true
			if _pressed != "" and nodes.has(_pressed): set_button_pressed(_pressed, false)
		if _drag.moved:
			var k: float = canvas.scale.y
			var dy: float = (e.position.y - _drag.last.y) / k
			_scroll_by(_drag.path, dy)
			var now := Time.get_ticks_usec()
			var elapsed := clampf(float(now - int(_drag.time)) / 1000000.0, 1.0 / 120.0, 0.1)
			_drag.velocity = clampf(lerpf(_drag.velocity, dy / elapsed, 0.5), -2400.0, 2400.0)
			_drag.time = now
		_drag.last = e.position

## Discard a held pointer when its screen changes, without producing a click.
func cancel_input() -> void:
	if _pressed != "": set_button_pressed(_pressed, false)
	_pressed = ""
	_drag = {}

## Adds a click area (NGUI-local size, centred) to any node, e.g. images that had no collider.
func add_hit(path: String, size: Vector2) -> void:
	var c: Control = nodes[path]
	if c.get_node_or_null("_hit"): return
	data[path]["collider"] = {"center": [0, 0], "size": [size.x, size.y], "enabled": 1}
	_make_button(data[path], c, path, _panel_depth_of(path))
	_apply_order()

func set_bar(path: String, fraction: float, from_right := false) -> void:
	## UIProgressBar-style: scales the widget width from its exported size (left pivot assumed)
	var w = widgets.get(path)
	if w == null: return
	var base: Dictionary = data[path].widget
	if w is TextureProgressBar:
		w.value = fraction
	else:
		var wd: float = maxf(1.0, base.w * clampf(fraction, 0.0, 1.0))
		_size_widget(w, base, Vector2(wd, base.h))
		var left: float = -_pivot(base.pivot).x * base.w
		w.position.x = (left + base.w - wd) if from_right else left
		# a wide screen stretches the bar (scale) around the full bar's pivot, not the fill's: keep the
		# fill's left (or right) edge on the background's
		w.pivot_offset.x = -w.position.x

# ------------------------------------------------------------------ NGUI-style input picking
## NGUITools.CalculateRaycastDepth: the collider's own widget depth, else the lowest depth of its child widgets.
func _raycast_depth(n: Dictionary) -> int:
	if n.has("widget"): return int(n.widget.depth)
	var best := 1 << 20
	var stack: Array = n.get("children", []).duplicate()
	while not stack.is_empty():
		var ch: Dictionary = stack.pop_back()
		if ch.has("widget"): best = mini(best, int(ch.widget.depth))
		stack.append_array(ch.get("children", []))
	return 0 if best == 1 << 20 else best

func _pick(pos: Vector2) -> String:
	var best := ""
	var best_key := -1
	var best_seq := -1
	for e in _buttons:
		var b: Button = e.btn
		if not is_instance_valid(b) or not b.is_visible_in_tree(): continue
		var r := b.get_global_rect().abs()
		if not r.has_point(pos): continue
		if not _inside_clips(e.path, pos): continue
		if e.depth > best_key or (e.depth == best_key and e.seq > best_seq):
			best = e.path; best_key = e.depth; best_seq = e.seq
	return best

func _hit_rect(path: String) -> Rect2:
	var c: Control = nodes.get(path)
	var b = c.get_node_or_null("_hit") if c else null
	return b.get_global_rect().abs() if b else Rect2()

func _inside_clips(path: String, pos: Vector2) -> bool:
	var p := path
	while p != "":
		if scrolls.has(p) and not scrolls[p].clip.get_global_rect().abs().has_point(pos): return false
		p = p.get_base_dir() if "/" in p else ""
	return true

func _clip_mat_of(path: String) -> Material:
	var p := path
	while p != "":
		if scrolls.has(p): return scrolls[p].mat
		p = p.get_base_dir() if "/" in p else ""
	return null

func _update_clips() -> void:
	for binding in _clip_bindings:
		var item: Control = binding.item
		if not is_instance_valid(item) or item.is_queued_for_deletion() or not scrolls.has(binding.panel): continue
		var clip: Control = scrolls[binding.panel].clip
		if not item.is_inside_tree() or not clip.is_inside_tree(): continue
		# Both transforms share the same canvas; viewport scale, editor embedding,
		# window offsets and CanvasLayer transforms cancel in this relative transform.
		var local_to_clip := clip.get_global_transform().affine_inverse() * item.get_global_transform()
		var mat := item.material as ShaderMaterial
		mat.set_shader_parameter("clip_origin", local_to_clip.origin)
		mat.set_shader_parameter("clip_axis_x", local_to_clip.x)
		mat.set_shader_parameter("clip_axis_y", local_to_clip.y)
		mat.set_shader_parameter("clip_size", clip.size)
