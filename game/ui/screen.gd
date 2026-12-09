class_name Screen
extends Control
## Base for front-end screens rebuilt from the original NGUI scenes.

var background: ColorRect
var view: NGUIView
var music_family := ""   # "": the menus play no music; KEEP_MUSIC: leave whatever is playing
const KEEP_MUSIC := "keep"
var currency_strip: HBoxContainer

func _init() -> void:
	# Native overlays and imported art share the original left-to-right frame.
	layout_direction = Control.LAYOUT_DIRECTION_LTR

func open_view(json: String, root: String, skip := []) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background = ColorRect.new()
	var bg := background
	bg.layout_direction = Control.LAYOUT_DIRECTION_LTR
	bg.color = Color.BLACK; bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	view = NGUIView.new()
	add_child(view)
	view.wide_frames = true
	view.load_json(json, root, skip)
	_layout_currencies()
	view.clicked.connect(_on_click)
	for p in view.nodes:
		var nm: String = view.data[p].name
		if nm == "Circle" or nm == "Image_Top_Fade" or nm.begins_with("Image_Shop_Notice") or nm == "Notice": view.nodes[p].visible = false
	if music_family == "": Game.stop_music()
	elif music_family != KEEP_MUSIC: Game.play_music(music_family)
	if Profile.changed.is_connected(refresh_top) == false: Profile.changed.connect(refresh_top)
	refresh_top()
	var version := Label.new()
	version.layout_direction = Control.LAYOUT_DIRECTION_LTR
	version.name = "BuildVersion"
	version.text = "G25" + (" EXTENDED" if Edition.extended() else "")
	version.add_theme_font_size_override("font_size", 12)
	version.add_theme_color_override("font_color", Color(0.4, 0.75, 0.9, 0.8))
	version.mouse_filter = Control.MOUSE_FILTER_IGNORE
	version.z_as_relative = false
	version.z_index = 2500
	add_child(version)
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	version.position -= Vector2(42, 18)

func _layout_currencies() -> void:
	var top := view.node("TopGeneral")
	if top == null: return
	for kind in ["Gold", "Crystal", "Obsidian"]:
		view.show_node(view.find_path("Label_Top_" + kind), false)
		view.show_node(view.find_path("Image_Top_" + kind), false)
	currency_strip = preload("res://game/ui/currency_strip.tscn").instantiate()
	top.add_child(currency_strip)
	_fit_top()
	view.relaid_out.connect(_fit_top)   # the bar pieces spread with the screen width

func _fit_top() -> void:
	# The balances replace the original labels, which NGUIView spreads with the bar on wide
	# screens: spread their cells by the same factor, icons and text at their own size.
	if currency_strip:
		var f := maxf(1.0, view.vw / NGUIView.FRAME_W)
		currency_strip.offset_left = -94.0 * f
		currency_strip.offset_right = 284.0 * f
		for cell in currency_strip.get_children():
			if not cell.has_meta("base_w"): cell.set_meta("base_w", cell.custom_minimum_size.x)
			cell.custom_minimum_size.x = float(cell.get_meta("base_w")) * f
	_fit_level()

func _fit_level() -> void:
	# The exported level box overlaps the XP strip. Reserve the actual gap between
	# the rank badge and strip, rather than right-aligning text onto the fill.
	var top := view.node("TopGeneral")
	var level_path := view.find_path("Label_Top_Level")
	var level: Label = view.widgets.get(level_path)
	var badge: Control = view.widgets.get(view.find_path("Image_Top_BP"))
	var xp: Control = view.widgets.get(view.find_path("Slider_Top_Exp/Image_Top_BloodBG"))
	if top == null or level == null or badge == null or xp == null: return
	var inv := top.get_global_transform().affine_inverse()
	var left := (inv * badge.get_global_rect().end).x + 4.0
	var right := (inv * xp.get_global_rect().position).x - 4.0
	var width := maxf(8.0, right - left)
	view.nodes[level_path].position.x = (left + right) * 0.5
	level.set_meta("req_size", Vector2(width, 22))
	level.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	level.text_direction = Control.TEXT_DIRECTION_LTR
	level.add_theme_color_override("font_shadow_color", Color.BLACK)
	level.add_theme_constant_override("shadow_offset_y", 1)
	_t("Label_Top_Level", "Lv %d" % Profile.level)

func refresh_top() -> void:
	if view == null: return
	if currency_strip: currency_strip.set_amounts(Profile.obsidian, Profile.gold, Profile.crystal)
	_t("Label_Top_Level", "Lv %d" % Profile.level)
	var badge := view.find_path("Image_Top_BP")   # the layout ships one fixed badge (icon13_3)
	if badge != "": view.set_sprite(badge, "BP", Profile.rank_icon(Profile.level))
	var bar := view.find_path("Slider_Top_Exp/Image_Top_Blood")
	if bar != "": view.set_bar(bar, Profile.exp_fraction())

func _t(suffix: String, text: String) -> void:
	var p := view.find_path(suffix)
	if p != "": view.set_text(p, text)

func msg(title: String, desc: String) -> void:
	NPopup.open(self, title, desc)

func confirm(title: String, desc: String, yes: Callable, yes_text := "YES", no_text := "LATER") -> void:
	NPopup.open(self, title, desc, yes, Callable(), yes_text, no_text)

func offline_only(feature: String) -> void:
	msg(feature.to_upper(), "This feature needs the online server and is not available in the offline edition.")

func _on_click(_name: String, _path: String) -> void:
	pass

## Android back button: behave like the original top-left Back button
func on_back() -> void:
	var p := view.find_path("Button_Top_Back/Button")
	if p != "": _on_click("Button", p)

## parent name of a clicked "…/X/Button" path
static func owner_name(path: String) -> String:
	var parts := path.split("/")
	return parts[parts.size() - 2] if parts.size() > 1 else path
