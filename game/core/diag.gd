extends CanvasLayer
## Autoload "Diag": on-device diagnostics overlay (explicit --diag opt-in).
## Shows renderer / GPU / screen / scene / FPS and every engine error captured through a Logger,
## so a phone screenshot is enough to diagnose problems like a black screen.
## With --diag, triple-tap the top-left corner to toggle. Errors always save to user://diag.txt.

const VERSION := "0.13.0"

class ErrLogger extends Logger:
	var mutex := Mutex.new()
	var lines: Array[String] = []
	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _en: bool, error_type: int, _bt: Array[ScriptBacktrace]) -> void:
		var t := "%s%s (%s:%d)" % [code, (" | " + rationale) if rationale != "" else "", file.get_file(), line]
		mutex.lock()
		lines.append(("W " if error_type == 1 else "E ") + t)
		if lines.size() > 40: lines.pop_front()
		mutex.unlock()
	func _log_message(message: String, error: bool) -> void:
		if error:
			mutex.lock()
			lines.append("E " + message.strip_edges())
			if lines.size() > 40: lines.pop_front()
			mutex.unlock()

var logger := ErrLogger.new()
var panel: PanelContainer
var label: Label
var canary: ColorRect
var _enabled := false
var _shown := false
var _acc := 0.0
var _taps: Array[float] = []
var _saved := 0

func _ready() -> void:
	OS.add_logger(logger)
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	panel = PanelContainer.new()
	panel.layout_direction = Control.LAYOUT_DIRECTION_LTR
	var sb := StyleBoxFlat.new(); sb.bg_color = Color(0, 0, 0, 0.72); sb.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sb)
	panel.position = Vector2(8, 8)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	var h := HBoxContainer.new(); panel.add_child(h)
	canary = ColorRect.new(); canary.custom_minimum_size = Vector2(18, 18); canary.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(canary)
	label = Label.new()
	label.layout_direction = Control.LAYOUT_DIRECTION_LTR
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color(0.85, 1, 0.85))
	label.custom_minimum_size = Vector2(620, 0)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.add_child(label)
	_enabled = "--diag" in OS.get_cmdline_user_args()
	_shown = _enabled
	panel.visible = _shown

func _input(e: InputEvent) -> void:
	if not _enabled: return
	var pos := Vector2(-1, -1)
	if e is InputEventScreenTouch and e.pressed: pos = e.position
	elif e is InputEventMouseButton and e.device != InputEvent.DEVICE_ID_EMULATION and e.pressed and e.button_index == MOUSE_BUTTON_LEFT: pos = e.position
	if pos.x < 0 or pos.x > 120 or pos.y > 120: return
	var now := Time.get_ticks_msec() / 1000.0
	_taps.append(now)
	_taps = _taps.filter(func(t): return now - t < 0.9)
	if _taps.size() >= 3:
		_taps.clear(); _shown = not _shown; panel.visible = _shown

func _process(delta: float) -> void:
	canary.color = Color(0.2, 1, 0.3) if int(Time.get_ticks_msec() / 500) % 2 == 0 else Color(1, 0.3, 0.2)
	_acc += delta
	if _acc < 0.5: return
	_acc = 0.0
	logger.mutex.lock(); var errs := logger.lines.duplicate(); logger.mutex.unlock()
	if errs.size() > _saved: _save(errs)
	if not _shown: return
	var sc := get_tree().current_scene
	var vis := 0
	if sc: vis = _count_visible(sc)
	var t := "CoMI %s | %s | %s %s\n" % [VERSION, OS.get_name(), RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_current_rendering_method()]
	t += "GPU: %s / %s | API %s\n" % [RenderingServer.get_video_adapter_vendor(), RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version()]
	t += "Screen %s  scale %.2f | scene: %s | visible items: %d | FPS %d\n" % [get_window().size, get_window().content_scale_factor, sc.name if sc else "none", vis, Engine.get_frames_per_second()]
	t += "Errors: %d (triple-tap top-left to hide)\n" % errs.size()
	for i in range(maxi(0, errs.size() - 8), errs.size()): t += "• " + str(errs[i]).substr(0, 160) + "\n"
	label.text = t

func _count_visible(n: Node) -> int:
	var c := 0
	if n is CanvasItem and n.is_visible_in_tree(): c += 1
	for ch in n.get_children(): c += _count_visible(ch)
	return c

func _save(errs: Array) -> void:
	_saved = errs.size()
	var f := FileAccess.open("user://diag.txt", FileAccess.WRITE)
	if f:
		f.store_string("CoMI %s %s %s %s\n" % [VERSION, OS.get_name(), RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_method()])
		for e in errs: f.store_line(str(e))
