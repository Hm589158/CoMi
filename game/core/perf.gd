extends Node
## Autoload "Perf" (G16, reworked in G21): graphics quality, frame rate and frame pacing for phones.
## The original Unity game had a fixed quality per device class; all of this is a port addition.
##
## Game.settings.graphics: "auto" (default), "low", "medium" or "high".
##  - 3D render height: the 3D scene renders at a fixed number of lines (540 / 720 / 1080) whatever
##    the phone's panel, upscaled to the screen bilinearly (FSR 1 is Forward+ only; the game runs the
##    Mobile renderer). The HUD stays at native resolution. A 2576x1189 phone on medium renders 3D at
##    1560x720: 37 % of the pixels of native.
##  - MSAA: none on low, 2x on medium/auto (a tile GPU resolves 2x on chip), 4x on high.
##  - Effect particle density (UnityFX.density): 0.5 / 0.75 / 1.
## Game.settings.fps: 30, 60 (default) or 0 = as fast as the display refreshes (90 / 120 Hz panels).
## Game.settings.show_fps: a small readout of the frame rate, frame time, GPU time and 3D lines.
##
## Frame pacing (G21). Godot's max_fps limiter sleeps on its own clock, not the display's. Capped at
## exactly the panel's rate it slips a refresh every few seconds (a visible hitch), and on Android the
## Swappy frame pacer takes its swap interval from the same max_fps. So the cap is the target plus
## CAP_MARGIN: Swappy rounds it up to a whole number of refreshes (60 FPS = every refresh of a 60 Hz
## panel, every second one of a 120 Hz panel) and the sleep limiter, slightly faster, never decides
## when a frame starts. "Max" is not capped at all; V-Sync holds it to the panel.
## Menus run at the target up to 60 (G21: the 30 FPS menus made scrolling and the previews judder).
##
## Auto starts at medium and adapts once a second:
##  - too slow (under AUTO_SLOW of the target two seconds running): if the GPU is the bottleneck (its
##    time is over AUTO_GPU_BOUND of the frame budget, or there is no GPU timer) the render height
##    drops a step; otherwise the CPU is, and a blurrier picture would not help, so the effect
##    particles thin out a step instead;
##  - five seconds with the GPU under AUTO_HEADROOM of the budget: the particles come back first, then
##    the height rises a step;
##  - after any change it waits AUTO_SETTLE seconds before judging again, and a level that turned
##    out too slow is not tried again in this match, so the picture does not pump up and down.

const MODES := ["auto", "low", "medium", "high"]
const PRESETS := {
	"low": {"height": 540, "msaa": Viewport.MSAA_DISABLED, "fx": 0.5},
	"medium": {"height": 720, "msaa": Viewport.MSAA_2X, "fx": 0.75},
	"high": {"height": 1080, "msaa": Viewport.MSAA_4X, "fx": 1.0},
}
const FPS_CHOICES := [30, 60, 0]   # 0: the display's refresh rate
const MATCH_FPS := 60              # the default target
const MENU_MAX_FPS := 60
const CAP_MARGIN := 2
const AUTO_MIN_H := 432
const AUTO_MAX_H := 900
const AUTO_STEP := 72
const AUTO_SLOW := 0.9
const AUTO_GPU_BOUND := 0.8
const AUTO_HEADROOM := 0.6
const AUTO_SETTLE := 3
const FX_MIN := 0.35
const FX_STEP := 0.15
const READOUT_MATCH_Y := 80.0    # under the round timer
const READOUT_MENU_RIGHT := 82.0 # left of the build version label

var mode := "auto"
var fps_choice := MATCH_FPS
var show_fps := false
var height := 720              # current 3D render height (lines)
var fx := 0.75                 # current effect particle density
var in_match := false
var live_3d := false           # a menu shows an animated 3D preview (set_live_3d)
## The last measured second (the readout and tests).
var stats := {"fps": 0.0, "frame_ms": 0.0, "gpu_ms": 0.0}
var _win_t := 0.0
var _win_frames := 0
var _win_gpu := 0.0
var _slow := 0
var _fast := 0
var _settle := 0
var _h_ceiling := 1 << 20      # the lowest height that proved too slow this match
var _fx_ceiling := 1.0         # the lowest particle density that proved too slow this match
var _measuring := false
var _overlay: CanvasLayer
var _readout: Label

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().scene_changed.connect(_on_scene_changed)
	get_viewport().size_changed.connect(_apply_scale)
	fps_choice = int(Game.settings.get("fps", MATCH_FPS))
	if not fps_choice in FPS_CHOICES: fps_choice = MATCH_FPS
	show_fps = bool(Game.settings.get("show_fps", false))
	set_mode(String(Game.settings.get("graphics", "auto")), false)
	_on_scene_changed()
	_update_overlay()

func preset() -> Dictionary:
	return PRESETS["medium" if mode == "auto" else mode]

func set_mode(m: String, save := true) -> void:
	mode = m if m in MODES else "auto"
	Game.settings["graphics"] = mode
	height = preset().height
	fx = preset().fx
	_reset_auto()
	apply()
	if save: Game.save_profile()

## 30, 60 or 0 (= the display's refresh rate).
func set_fps(choice: int, save := true) -> void:
	fps_choice = choice if choice in FPS_CHOICES else MATCH_FPS
	Game.settings["fps"] = fps_choice
	_reset_auto()
	_apply_fps()
	if save: Game.save_profile()

func set_show_fps(on: bool, save := true) -> void:
	show_fps = on
	Game.settings["show_fps"] = on
	_update_overlay()
	if save: Game.save_profile()

func apply() -> void:
	var vp := get_viewport()
	vp.msaa_3d = preset().msaa
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	UnityFX.density = fx
	_apply_scale()
	_apply_fps()

## The panel's refresh rate (60 when the platform cannot tell).
func refresh_rate() -> int:
	var hz := DisplayServer.screen_get_refresh_rate()
	return roundi(hz) if hz >= 20.0 else 60

## The frame rate the game aims for now: the choice in a match or a live 3D preview, at most 60 in
## the other menus, never above the panel.
func target_fps() -> int:
	var hz := refresh_rate()
	var t := hz if fps_choice == 0 else mini(fps_choice, hz)
	return t if in_match or live_3d else mini(t, MENU_MAX_FPS)

## Engine.max_fps for a target on a panel (see the frame pacing notes above).
static func cap_for(target: int, hz: int) -> int:
	return 0 if target >= hz else target + CAP_MARGIN

## Render scale for the current height on this screen (never above native).
func render_scale() -> float:
	return clampf(float(height) / maxf(1.0, float(get_window().size.y)), 0.35, 1.0)

func _apply_scale() -> void:
	get_viewport().scaling_3d_scale = render_scale()

func _apply_fps() -> void:
	if DisplayServer.get_name() == "headless": return
	Engine.max_fps = cap_for(target_fps(), refresh_rate())

func set_live_3d(on: bool) -> void:
	live_3d = on
	_apply_fps()

func _reset_auto() -> void:
	_win_t = 0.0; _win_frames = 0; _win_gpu = 0.0
	_slow = 0; _fast = 0; _settle = 0
	_h_ceiling = 1 << 20; _fx_ceiling = 1.0

func _on_scene_changed() -> void:
	var s := get_tree().current_scene
	var was := in_match
	in_match = s != null and s.scene_file_path == "res://game/match.tscn"
	if in_match and not was and mode == "auto":   # each match starts from medium again
		height = preset().height
		fx = preset().fx
		UnityFX.density = fx
		_apply_scale()
	_reset_auto()
	_measure(true)
	_apply_fps()
	_place_readout()

## The GPU timer (auto and the readout need it; it costs two timestamp queries a frame).
func _measure(on: bool) -> void:
	on = on and (mode == "auto" or show_fps) and DisplayServer.get_name() != "headless"
	if on == _measuring: return
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), on)
	_measuring = on

func _process(delta: float) -> void:
	_win_t += delta
	_win_frames += 1
	if _measuring:
		_win_gpu += RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
	if _win_t < 1.0: return
	stats = {"fps": _win_frames / _win_t, "frame_ms": 1000.0 * _win_t / _win_frames,
		"gpu_ms": _win_gpu / _win_frames}
	_win_t = 0.0; _win_frames = 0; _win_gpu = 0.0
	if show_fps: _update_readout()
	if mode == "auto" and in_match and not get_tree().paused:
		auto_step(stats.fps, stats.gpu_ms)

## One second of measurements -> maybe a step down or up (public for tests).
func auto_step(fps: float, gpu_ms: float) -> void:
	if _settle > 0:
		_settle -= 1
		return
	var target := float(target_fps())
	var budget := 1000.0 / target
	if fps < target * AUTO_SLOW:
		_fast = 0
		_slow += 1
		if _slow < 2: return
		_slow = 0
		var gpu_bound := gpu_ms <= 0.0 or gpu_ms > budget * AUTO_GPU_BOUND
		if gpu_bound and height > AUTO_MIN_H:
			_h_ceiling = mini(_h_ceiling, height)
			_set_height(height - AUTO_STEP)
		elif fx > FX_MIN:
			_fx_ceiling = minf(_fx_ceiling, fx)
			_set_fx(fx - FX_STEP)
		return
	_slow = 0
	# a capped frame rate hides the spare time, so headroom needs the GPU timer
	var room := gpu_ms > 0.0 and gpu_ms < budget * AUTO_HEADROOM
	_fast = _fast + 1 if room else 0
	if _fast < 5: return
	_fast = 0
	var fx_up := minf(preset().fx, fx + FX_STEP)
	if fx < preset().fx and fx_up < _fx_ceiling - 0.01:
		_set_fx(fx_up)
	elif height < AUTO_MAX_H and mini(height + AUTO_STEP, AUTO_MAX_H) < _h_ceiling:
		_set_height(height + AUTO_STEP)

func _set_height(h: int) -> void:
	height = clampi(h, AUTO_MIN_H, AUTO_MAX_H)
	_settle = AUTO_SETTLE
	_apply_scale()

func _set_fx(d: float) -> void:
	fx = clampf(snappedf(d, 0.05), FX_MIN, 1.0)
	UnityFX.density = fx
	_settle = AUTO_SETTLE

# ---------------------------------------------------------------- FPS readout
func _update_overlay() -> void:
	_measure(true)
	if show_fps and _overlay == null:
		_overlay = CanvasLayer.new()
		_overlay.layer = 120
		add_child(_overlay)
		_readout = Label.new()
		_readout.name = "FpsReadout"
		_readout.layout_direction = Control.LAYOUT_DIRECTION_LTR
		_readout.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_readout.add_theme_font_size_override("font_size", 14)
		_readout.add_theme_color_override("font_color", Color(0.75, 1.0, 0.75))
		_readout.add_theme_color_override("font_outline_color", Color.BLACK)
		_readout.add_theme_constant_override("outline_size", 4)
		_overlay.add_child(_readout)
		_readout.text = "-- FPS"
	if _overlay:
		_overlay.visible = show_fps
		_place_readout()

## G22: in a match under the round timer (top centre: no button, joystick or thumb there); in the
## menus bottom right, beside the build version (the corners hold back buttons and the top bar).
func _place_readout() -> void:
	if _readout == null: return
	if in_match:
		_readout.anchor_left = 0.5; _readout.anchor_right = 0.5
		_readout.anchor_top = 0.0; _readout.anchor_bottom = 0.0
		_readout.offset_left = -200.0; _readout.offset_right = 200.0
		_readout.offset_top = READOUT_MATCH_Y; _readout.offset_bottom = READOUT_MATCH_Y + 20.0
		_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		_readout.anchor_left = 1.0; _readout.anchor_right = 1.0
		_readout.anchor_top = 1.0; _readout.anchor_bottom = 1.0
		_readout.offset_left = -READOUT_MENU_RIGHT - 300.0; _readout.offset_right = -READOUT_MENU_RIGHT
		_readout.offset_top = -37.0; _readout.offset_bottom = -17.0
		_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

func _update_readout() -> void:
	var t := "%d FPS  %.1f ms" % [roundi(stats.fps), stats.frame_ms]
	if stats.gpu_ms > 0.0: t += "  GPU %.1f" % stats.gpu_ms
	t += "  %dp" % roundi(render_scale() * get_window().size.y)
	_readout.text = t
	var ok: bool = stats.fps >= target_fps() * AUTO_SLOW
	_readout.add_theme_color_override("font_color", Color(0.75, 1.0, 0.75) if ok else Color(1.0, 0.7, 0.35))

## The readout's text now (tests).
func readout() -> String:
	return _readout.text if _readout else ""
