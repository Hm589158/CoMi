extends Screen
## Original OptionUI: sound / music toggles, change name, credits, keyboard help.

var _name_edit: LineEdit
var _developer_option: Control
var _developer_toggle: CheckButton
var _graphics_option: Control
const GRAPHICS_DESC := {"auto": "Sharpness adapts to hold %d FPS", "low": "Fastest: 540p 3D, no AA, fewer effects",
	"medium": "Balanced: 720p 3D, 2x AA", "high": "Sharpest: 1080p 3D, 4x AA, every effect"}

func _ready() -> void:
	open_view("res://game/ui/ngui/OptionUI_NGUI.json", "UI Root", ["CommonPopPanel"])
	view.show_node(view.find_path("Panel - Buttons"), true)   # activated by OptionUI.cs in the original
	for p in ["Panel - SetNameAndCountry", "Panel - Win81Help", "Panel - Credit"]:
		view.show_node(view.find_path(p), false)
	view.show_node(view.find_path("Button_Win_Help"), false)   # OptionUI.Start: Win81HelpButton.SetActive(false)
	for p in ["Button_Country", "Image_Country", "SelectStage1", "SelectStage2"]:
		view.show_node(view.find_path("Panel - SetNameAndCountry/" + p), false)
	_refresh_toggles()
	_developer_option = preload("res://game/ui/developer_option.tscn").instantiate()
	view.node(view.find_path("Panel - Buttons")).add_child(_developer_option)
	_developer_toggle = _developer_option.get_node("Content/Toggle")
	_developer_toggle.toggled.connect(Profile.set_developer_mode)
	Profile.changed.connect(_refresh_developer_mode)
	_refresh_developer_mode()
	# G16/G21: graphics quality, frame rate and the FPS readout (Perf autoload), a port addition on
	# the free right side of the screen
	_graphics_option = preload("res://game/ui/graphics_option.tscn").instantiate()
	add_child(_graphics_option)
	for b in _graphics_option.get_node("Content/Quality/Buttons").get_children():
		b.pressed.connect(func(): Perf.set_mode(String(b.name)); _refresh_graphics())
	for b in _graphics_option.get_node("Content/FrameRate/Buttons").get_children():
		b.pressed.connect(func(): Perf.set_fps(int(String(b.name))); _refresh_graphics())
	(_graphics_option.get_node("Content/ShowFps") as CheckButton).toggled.connect(func(on: bool): Perf.set_show_fps(on); _refresh_graphics())
	_refresh_graphics()

func _refresh_graphics() -> void:
	for b in _graphics_option.get_node("Content/Quality/Buttons").get_children():
		b.set_pressed_no_signal(String(b.name) == Perf.mode)
	var hz := Perf.refresh_rate()
	for b in _graphics_option.get_node("Content/FrameRate/Buttons").get_children():
		var choice := int(String(b.name))
		b.set_pressed_no_signal(choice == Perf.fps_choice)
		if choice == 0: b.text = "MAX %d" % hz
		else: b.disabled = choice > hz
	(_graphics_option.get_node("Content/ShowFps") as CheckButton).set_pressed_no_signal(Perf.show_fps)
	var fps := hz if Perf.fps_choice == 0 else mini(Perf.fps_choice, hz)
	var desc: String = GRAPHICS_DESC.get(Perf.mode, "")
	if Perf.mode == "auto": desc = desc % fps
	_graphics_option.get_node("Content/Description").text = desc

func _refresh_developer_mode() -> void:
	_developer_toggle.set_pressed_no_signal(Profile.developer_mode)

func _refresh_toggles() -> void:
	view.set_sprite(view.find_path("Button_Sound/SoundStatus"), "OptionUI", "O" if Game.settings.get("sound", true) else "X")
	view.set_sprite(view.find_path("Button_Music/MusicStatus"), "OptionUI", "O" if Game.settings.get("music", true) else "X")

func _panel(name: String, on: bool) -> void:
	view.show_node(view.find_path(name), on)
	view.show_node(view.find_path("Panel - Buttons"), not on)

func _on_click(name: String, path: String) -> void:
	match name:
		"Button_Sound":
			Game.settings.sound = not Game.settings.get("sound", true)
			Game.apply_audio(); _refresh_toggles()
		"Button_Music":
			Game.settings.music = not Game.settings.get("music", true)
			Game.apply_audio(); _refresh_toggles()
		"Button_Credit": _panel("Panel - Credit", true)
		"Button_Win_Help": _panel("Panel - Win81Help", true)
		"Button_OK": if path.contains("Win81Help"): _panel("Panel - Win81Help", false)
		"Button_ChangeName": _open_name()
		"Name_Input": if _name_edit: _name_edit.grab_focus()
		"Button_Name_OK": _save_name()
		"Button_Review", "Button_Support", "Button_Forums": offline_only(name.trim_prefix("Button_"))
		"Button":
			if Screen.owner_name(path) == "Button_Top_Back":
				if view.node(view.find_path("Panel - Credit")).visible: _panel("Panel - Credit", false)
				elif view.node(view.find_path("Panel - SetNameAndCountry")).visible: _close_name()
				elif view.node(view.find_path("Panel - Win81Help")).visible: _panel("Panel - Win81Help", false)
				else:
					Game.save_profile()
					Game.goto("lobby")

func _open_name() -> void:
	_panel("Panel - SetNameAndCountry", true)
	view.set_text(view.find_path("Label_Name_Intro"), "We just support 14 characters (letters and numbers).")
	var holder: Control = view.node(view.find_path("Name_Input"))
	_name_edit = LineEdit.new()
	_name_edit.layout_direction = Control.LAYOUT_DIRECTION_LTR
	_name_edit.text = Profile.player_name
	_name_edit.max_length = 14
	_name_edit.size = Vector2(300, 44)
	_name_edit.position = Vector2(-150, -22)
	_name_edit.add_theme_font_override("font", NGUIView.font(null))
	_name_edit.add_theme_font_size_override("font_size", 24)
	_name_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_edit.z_as_relative = false
	_name_edit.z_index = 3500
	_name_edit.text_submitted.connect(func(_t): _save_name())
	holder.add_child(_name_edit)
	view.show_node(view.find_path("Name_Input/Label"), false)

func _save_name() -> void:
	if _name_edit == null: return
	var t := _name_edit.text.strip_edges()
	if t == "": return
	Profile.player_name = t.substr(0, 14)
	Profile.save_data()
	_close_name()

func _close_name() -> void:
	if _name_edit: _name_edit.queue_free(); _name_edit = null
	_panel("Panel - SetNameAndCountry", false)
