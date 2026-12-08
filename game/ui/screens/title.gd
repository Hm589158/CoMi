extends Screen
## Original StartUI: background art + "tap to start".

var _blink := 0.0
var _label := ""

func _ready() -> void:
	music_family = KEEP_MUSIC   # Halo_StartUI never changes it: the intro music plays on into the title
	open_view("res://game/ui/ngui/StartUI.json", "StartUI Main", ["Panels", "Panel - MacOSLoading", "FadeEx"])
	# Title artwork has no frame strips: avoid applying the generic cover transform too.
	view.wide_frames = false
	view.cover_backgrounds = false
	view.relayout()
	_label = view.find_path("Label_Start_Click")
	view.set_text(_label, "TAP TO START")
	view.show_node(view.find_path("Label_Login_Process"), false)
	view.resized.connect(_cover_bg)
	_cover_bg.call_deferred()

## Fit the complete original artwork; wide screens keep side margins instead of cropping it.
func _cover_bg() -> void:
	var p := view.find_path("Texture - BG")
	if p == "": return
	var sv := view.screen_virtual()
	var k := minf(sv.x / 1136.0, sv.y / 768.0)
	view.nodes[p].scale = Vector2(k, k)
	view.nodes[p].position = Vector2.ZERO
	view.widgets[p].scale = Vector2.ONE
	view.widgets[p].pivot_offset = Vector2.ZERO

func _process(delta: float) -> void:
	_blink += delta
	if _label != "": view.nodes[_label].modulate.a = 0.55 + 0.45 * sin(_blink * 4.0)

func on_back() -> void:
	confirm("EXIT", "Do you want to quit the game?", func(): get_tree().quit(), "YES", "NO")

func _on_click(name: String, path: String) -> void:
	Game.goto("lobby")
