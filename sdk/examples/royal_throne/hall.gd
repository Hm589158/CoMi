extends Node3D
## Royal Throne: the throne hall screen (the "royal_throne:hall" screen of the screens registry,
## opened from its button on the main menu). The player is the king on his throne; the companies of
## his guard come to pay homage (ceremony.gd), filmed by a director (cinema.gd). The king and his
## men are the game's own fighters in dress liveries (troops.gd, drill.gd); the hall is built in
## the game's style from the mod's models and the game's own map textures (palace.gd, fx.gd), with
## the mod's sounds (sound.gd).
##
## Settings (mod.json): company size, graphics quality, music volume, camera mode, letterbox.
## Everything this screen changes outside itself (the 3D viewport's anti-aliasing and resolution
## scale, an audio bus) is put back when it closes.

const ID := "royal_throne"
const GOLD := Color(0.93, 0.78, 0.42)

var ctx                         # ModContext, or null when run outside the game (SDK tests)
var api
var base_dir := ""
var quality := 2
var palace: RefCounted
var ceremony: RefCounted
var cinema: RefCounted
var sound: RefCounted
var troops: RefCounted           # the game's fighters in their liveries (troops.gd)
var cam: Camera3D
var layout: Dictionary
var ready_to_run := false
var _saved_view := {}
var _ui: CanvasLayer
var _bars: Array[ColorRect] = []
var _caption: Label
var _cam_button: Button
var _cover: ColorRect
var _settings := {}

func _ready() -> void:
	name = "RoyalThrone"
	_resolve_mod()
	quality = _quality()
	_build_ui()
	# a title card while the hall is built (the models are read on the first frames)
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree(): return      # left before it was built
	_build_world()
	ready_to_run = true
	var tw := create_tween()
	tw.tween_interval(0.6)
	tw.tween_property(_cover, "color:a", 0.0, 2.2).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(_cover.get_child(0), "modulate:a", 0.0, 1.4)
	tw.tween_callback(func() -> void: _cover.visible = false)

func _resolve_mod() -> void:
	var mods := get_tree().root.get_node_or_null("Mods")
	if mods and mods.get("manager"):
		ctx = mods.manager.context_of(ID)
		api = mods.get("api")
	if ctx:
		base_dir = ctx.path("")
		_settings = ctx.settings()
	else:
		base_dir = (get_script() as Script).resource_path.get_base_dir()
		var m = JSON.parse_string(FileAccess.get_file_as_string(base_dir.path_join("mod.json")))
		if m is Dictionary:
			for s: Dictionary in m.get("settings", []): _settings[s.key] = s.get("default")

func setting(key: String, default: Variant) -> Variant:
	return _settings.get(key, default)

func _quality() -> int:
	var q := str(setting("quality", "auto"))
	match q:
		"low": return 0
		"medium": return 1
		"high": return 2
	return 1 if OS.has_feature("mobile") or OS.has_feature("web") else 2

## A file of the mod: imported (in a pack) through load(), otherwise read from the raw file.
func res(rel: String) -> Resource:
	var p := base_dir.path_join(rel)
	var r: Resource = load(p) if ResourceLoader.exists(p) else null
	return r if r else raw(p)

static func raw(p: String) -> Resource:
	if not FileAccess.file_exists(p): return null
	match p.get_extension().to_lower():
		"png", "jpg", "jpeg", "webp":
			var img := Image.load_from_file(p)
			return ImageTexture.create_from_image(img) if img else null
		"ogg": return AudioStreamOggVorbis.load_from_file(p)
		"wav": return AudioStreamWAV.load_from_file(p)
		"gd":
			var s := GDScript.new()
			s.source_code = FileAccess.get_file_as_string(p)
			return s if s.reload() == OK else null
		"glb", "gltf":
			var doc := GLTFDocument.new()
			var st := GLTFState.new()
			if doc.append_from_file(p, st) != OK: return null
			var scene := PackedScene.new()
			var root := doc.generate_scene(st)
			for c in root.find_children("*", "", true, false): c.owner = root
			scene.pack(root)
			root.free()
			return scene
	return null

# ---------------------------------------------------------------- the world
func _build_world() -> void:
	_viewport_quality()
	if api and api.get("audio"): api.audio.stop_music()
	layout = JSON.parse_string(FileAccess.get_file_as_string(base_dir.path_join("data/layout.json")))
	cam = Camera3D.new()
	cam.name = "Camera"
	cam.near = 0.05
	cam.far = 160.0
	add_child(cam)
	cam.make_current()
	var loader := Callable(self, "res")
	palace = (res("palace.gd") as GDScript).new()
	palace.set("load_res", loader)
	palace.set("quality", quality)
	palace.call("build", self, layout)
	sound = (res("sound.gd") as GDScript).new()
	sound.set("load_res", loader)
	sound.set("music_volume", clampf(float(setting("music", 80)) / 100.0, 0.0, 1.0))
	sound.call("build", self)
	ceremony = (res("ceremony.gd") as GDScript).new()
	ceremony.set("quality", quality)
	ceremony.set("company_size", clampi(int(setting("soldiers", 12)), 4, 24))
	ceremony.connect("cue", _on_cue)
	troops = (res("troops.gd") as GDScript).new(res("drill.gd"))
	ceremony.call("setup", self, layout, troops, res("models/regalia.glb"))
	cinema = (res("cinema.gd") as GDScript).new()
	cinema.call("setup", cam, ceremony, str(setting("camera", "cinematic")))
	_update_ui()
	sound.call("start")

func _viewport_quality() -> void:
	var vp := get_viewport()
	_saved_view = {"msaa": vp.msaa_3d, "aa": vp.screen_space_aa, "scale": vp.scaling_3d_scale}
	var mobile := OS.has_feature("mobile")
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_2X if mobile else Viewport.MSAA_4X][quality]
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if quality == 0 else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.scaling_3d_scale = 0.8 if quality == 0 else 1.0

func _exit_tree() -> void:
	if sound: sound.call("shutdown")
	if ceremony: ceremony.call("shutdown")
	if not _saved_view.is_empty():
		var vp := get_viewport()
		if vp:
			vp.msaa_3d = _saved_view.msaa
			vp.screen_space_aa = _saved_view.aa
			vp.scaling_3d_scale = _saved_view.scale

func _process(delta: float) -> void:
	if not ready_to_run: return
	ceremony.call("process", delta)
	palace.call("set_doors", float(ceremony.get("doors")))
	palace.call("process", delta)
	cinema.call("process", delta)

func _unhandled_input(e: InputEvent) -> void:
	if not ready_to_run: return
	if e.is_action_pressed("ui_cancel"):
		_back()
		return
	cinema.call("input", e)

func _on_cue(n: String, d: Dictionary) -> void:
	var doors: Array = layout.doors.vestibule
	sound.call("on_cue", n, d, Vector3(0, 3.0, float(doors[2]) - 6.0))
	if n == "company": _show_caption(str(d.name), _formation_title(str(d.formation)))

static func _formation_title(f: String) -> String:
	return {"column": "in column of twos", "column4": "in column of fours", "deploy": "deploying into line",
		"wedge": "in wedge formation", "honour": "as a guard of honour"}.get(f, "")

# ---------------------------------------------------------------- the interface
func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.name = "UI"
	_ui.layer = 10
	add_child(_ui)
	for top in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.anchor_right = 1.0
		if top:
			bar.anchor_bottom = 0.085
		else:
			bar.anchor_top = 0.915
			bar.anchor_bottom = 1.0
		_ui.add_child(bar)
		_bars.append(bar)
	_caption = Label.new()
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.anchor_left = 0.0
	_caption.anchor_right = 1.0
	_caption.anchor_top = 0.76
	_caption.anchor_bottom = 0.9
	_caption.add_theme_font_size_override("font_size", 34)
	_caption.add_theme_color_override("font_color", GOLD)
	_caption.add_theme_color_override("font_outline_color", Color(0.08, 0.04, 0.01, 0.9))
	_caption.add_theme_constant_override("outline_size", 8)
	_caption.add_theme_constant_override("line_spacing", -4)
	_caption.modulate.a = 0.0
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_caption)
	var back := _button("Back", "‹  BACK")
	back.anchor_left = 0.0
	back.offset_left = 22
	back.offset_top = 18
	back.pressed.connect(_back)
	_cam_button = _button("CameraMode", "CAMERA")
	_cam_button.anchor_left = 1.0
	_cam_button.anchor_right = 1.0
	_cam_button.offset_left = -312
	_cam_button.offset_right = -22
	_cam_button.offset_top = 18
	_cam_button.pressed.connect(func() -> void:
		if cinema:
			cinema.call("next_mode")
			_update_ui())
	# the title card
	_cover = ColorRect.new()
	_cover.name = "TitleCard"
	_cover.color = Color(0.0, 0.0, 0.0, 1.0)
	_cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_cover)
	var title := Label.new()
	title.text = "ROYAL THRONE\nthe king's hall"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.set_anchors_preset(Control.PRESET_FULL_RECT)
	title.add_theme_font_size_override("font_size", 52)
	title.add_theme_color_override("font_color", GOLD)
	_cover.add_child(title)
	_font(_caption)
	_font(title)

func _button(n: String, text: String) -> Button:
	var b := Button.new()
	b.name = n
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(200, 58)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.03, 0.02, 0.55)
	sb.border_color = Color(GOLD, 0.85)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	b.add_theme_stylebox_override("normal", sb)
	var hv := sb.duplicate() as StyleBoxFlat
	hv.bg_color = Color(0.2, 0.12, 0.04, 0.75)
	b.add_theme_stylebox_override("hover", hv)
	b.add_theme_stylebox_override("pressed", hv)
	b.add_theme_color_override("font_color", GOLD)
	b.add_theme_color_override("font_hover_color", Color(1, 0.92, 0.7))
	b.add_theme_font_size_override("font_size", 24)
	_font(b)
	_ui.add_child(b)
	return b

## The game's display font when there is one.
func _font(c: Control) -> void:
	var f := "res://game/ui/fonts/BN Elements.ttf"
	if ResourceLoader.exists(f): c.add_theme_font_override("font", load(f))

func _update_ui() -> void:
	var mode := str(cinema.get("mode")) if cinema else "cinematic"
	_cam_button.text = "CAMERA: " + {"cinematic": "CINEMA", "king": "THE KING", "free": "FREE"}.get(mode, mode.to_upper())
	var show_bars := mode == "cinematic" and str(setting("letterbox", true)) in ["true", "1", "True"]
	for b in _bars: b.visible = show_bars

func _show_caption(line: String, sub: String) -> void:
	_caption.text = line + ("\n" + sub if sub != "" else "")
	var tw := create_tween()
	tw.tween_interval(1.2)
	tw.tween_property(_caption, "modulate:a", 1.0, 1.2)
	tw.tween_interval(3.5)
	tw.tween_property(_caption, "modulate:a", 0.0, 1.5)

func _back() -> void:
	if api and api.get("game"):
		api.game.goto("lobby")
	else:
		get_tree().quit()
