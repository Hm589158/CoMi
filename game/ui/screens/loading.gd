extends Screen
## Original Loading_NGUI: per-map artwork (LoadingUI.ChooseMap) + a random TipsConfig tip,
## while the match scene and map are loaded on a background thread.

const MAP_ART := {"Map010_Net": "loading_a", "Map011_Net": "loading_c", "Map012_Net": "loading_b",
	"Map013_Net": "loading_e", "Map014_Net": "loading_f", "Map018_Net": "loading_h_960",
	"Map_Train": "loading_d", "Map_Learn": "loading_d",
	"Map010_Net_ModeKOH": "loading_a", "Map011_Net_ModeKOH": "loading_c", "Map013_Net_ModeKOH": "loading_e",
	# LoadingUI: the three _ModeBOMB scenes share loading_g
	"Map015_Net_ModeBOMB": "loading_g", "Map016_Net_ModeBOMB": "loading_g", "Map017_Net_ModeBOMB": "loading_g"}
const ONLINE_ONLY_WORDS := ["event", "daily", "glory", "ranking", "guild", "online", "turret", "server"]
const MIN_TIME := 0.6          # let the artwork render before the blocking load
const HOLD_MIN := 1.5          # LoadingUI.m_GCWaitTime: the art shows at least this long
const FADE_OUT := 0.6

signal world_shown

var _elapsed := 0.0
var _done := false
var _fade: ColorRect

func _ready() -> void:
	music_family = ""
	open_view("res://game/ui/ngui/Loading_NGUI.json", "UI Root", ["Fade"])
	var bg := view.find_path("Sprite - BG")
	if bg != "": view.widgets[bg].self_modulate = Color.BLACK
	var map: String = Game.settings.map
	var art: String = GameRegistries.map_art(map)
	if art == "": art = MAP_ART.get(map, ["loading_a", "loading_b", "loading_c", "loading_e", "loading_f"].pick_random())
	if art.begins_with("res://"):   # a mod map's own picture
		var tex := load(art) as Texture2D
		var w = view.widgets.get(view.find_path("Sprite - Map"))
		if tex and w is TextureRect: (w as TextureRect).texture = tex
	else:
		view.set_sprite(view.find_path("Sprite - Map"), "LoadingUI", art)
	view.set_text(view.find_path("Label - LoadingTip"), _tip())
	Game.stop_music()
	_fade = ColorRect.new()
	_fade.layout_direction = Control.LAYOUT_DIRECTION_LTR
	_fade.color = Color(0, 0, 0, 1)
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.z_as_relative = false; _fade.z_index = 4000
	add_child(_fade)
	create_tween().tween_property(_fade, "color:a", 0.0, 0.35)

func _tip() -> String:
	var ok := DB.LOADING_TIPS.filter(func(t: String):
		for w in ONLINE_ONLY_WORDS:
			if t.to_lower().contains(w): return false
		return true)
	return ok.pick_random() if not ok.is_empty() else ""

func _process(delta: float) -> void:
	_elapsed += delta
	if _done or _elapsed < MIN_TIME: return
	_done = true
	await get_tree().process_frame
	if Net.role != Net.OFF and not Net.in_match:   # N6: a LAN match that ended before it was built (a player
		Game.goto("lan")                           # coming back to it): his room, never an offline match
		return
	# synchronous load: the art stays on screen while the map loads (background-thread loading
	# stalled on some Android GPUs/drivers and froze on this screen)
	var scene: PackedScene = load("res://game/match.tscn")
	var map_res = load(GameRegistries.map_scene(Game.settings.map))
	Game.set_meta("preloaded_map", map_res)
	# G15: build the match *under* this screen, disabled, and warm it up (GameLoad +
	# GameResourcePreloading); only a finished world is shown, never the grey clear colour or pop-in
	var m: Node = scene.instantiate()
	m.process_mode = Node.PROCESS_MODE_DISABLED
	get_tree().root.add_child(m)
	if m.hud: m.hud.visible = false
	if not m.over: await m.warm_up()
	if m.get("net_match"):   # N1: every LAN player starts together, when all have loaded
		await Net.sync_start(m)
		if not Net.in_match:   # the room closed meanwhile
			m.queue_free()
			Game.goto("lan")
			return
	while _elapsed < HOLD_MIN: await get_tree().process_frame   # LoadingUI.m_GCWaitTime
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.3)
	await tw.finished
	view.visible = false
	background.visible = false
	get_tree().current_scene = m
	m.process_mode = Node.PROCESS_MODE_INHERIT
	if m.has_method("start_music"): m.start_music()   # no battle music over the loading art
	world_shown.emit()
	var tw2 := create_tween()                       # UIFadeEx: black -> the ready world
	tw2.tween_property(_fade, "color:a", 0.0, FADE_OUT)
	await tw2.finished
	if is_instance_valid(m) and m.hud: m.hud.visible = true   # the HUD layer would sit above the fade
	queue_free()

func on_back() -> void:
	pass   # cannot cancel while loading (original behaviour)
