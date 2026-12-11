extends Node
## Autoload "Game": offline settings, local profile, scene switching.

const PROFILE_PATH := "user://profile.cfg"

## The maps of each mode kind, [{id, name}]: built from the "maps" registry (GameRegistries), so the
## original maps come first and mods can add theirs (G-modding M3).
var MAPS: Array = GameRegistries.map_list("tdm")
var KOH_MAPS: Array = GameRegistries.map_list("koh")
var BOMB_MAPS: Array = GameRegistries.map_list("bomb")
const DIFFICULTY := ["Easy", "Normal", "Hard"]

var settings := {
	"map": "Map010_Net",
	"weapon": "weapon_001",
	"secondary": "weapon_002",
	"avatar": "epuip_002",
	"bots_per_team": 4,
	"difficulty": 1,
	"kill_limit": 30,
	"time_limit": 300,
	"player_name": "Player",
	"sensitivity": 1.0,
	"mode": "Team Deathmatch",
	"sound": true,
	"music": true,
	"loadout": [],
	"graphics": "auto",   # Perf: auto / low / medium / high (G16)
	"fps": 60,            # Perf: 30 / 60 / 0 = the display's refresh rate (G21)
	"show_fps": false,    # Perf: frame-rate readout (G21)
	"zombie_squad": 1,    # G25 Zombies (Z4): fighters in the squad, the player included (1..4)
}
var stats := {"matches": 0, "wins": 0, "kills": 0, "deaths": 0}
var _scene_index := {}

func _ready() -> void:
	refresh_maps()
	_register_inputs()
	load_profile()
	for b in ["Music", "SFX"]:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus(); AudioServer.set_bus_name(AudioServer.bus_count - 1, b)
	apply_audio()
	_debug_autoshot()

## Debug builds only: `-- --autoshot=/path.png [--autoshot-delay=3] [--autoshot-goto=shop]`
## saves a screenshot and quits (used to verify exported builds).
## Android back button / app lifecycle (quit_on_go_back is disabled in project settings).
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			var sc := get_tree().current_scene
			if sc and sc.has_method("on_back"): sc.on_back()
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			Profile.save_data()
			save_profile()
			var sc2 := get_tree().current_scene
			if sc2 and sc2.has_method("on_app_paused"): sc2.on_app_paused()
		NOTIFICATION_WM_CLOSE_REQUEST:
			Profile.save_data()
			save_profile()

## The engine is shutting down: free the effect templates kept for the whole run (out of the tree).
func _exit_tree() -> void:
	UnityFX.release_all()

func _debug_autoshot() -> void:
	if not OS.is_debug_build(): return
	var path := ""; var delay := 3.0; var goto_screen := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autoshot="): path = a.get_slice("=", 1)
		elif a.begins_with("--autoshot-delay="): delay = float(a.get_slice("=", 1))
		elif a.begins_with("--autoshot-goto="): goto_screen = a.get_slice("=", 1)
	if path == "": return
	if goto_screen != "": goto.call_deferred(goto_screen)
	await get_tree().create_timer(delay).timeout
	get_viewport().get_texture().get_image().save_png(path)
	print("AUTOSHOT ", path)
	get_tree().quit()

func apply_audio() -> void:
	AudioServer.set_bus_mute(AudioServer.get_bus_index("SFX"), not settings.get("sound", true))
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Music"), not settings.get("music", true))
	save_profile()

func _register_inputs() -> void:
	var keys := {"move_forward": [KEY_W, KEY_UP], "move_back": [KEY_S, KEY_DOWN], "move_left": [KEY_A, KEY_LEFT],
		"move_right": [KEY_D, KEY_RIGHT], "jump": [KEY_SPACE], "reload": [KEY_R], "pause": [KEY_ESCAPE, KEY_P],
		"scoreboard": [KEY_TAB], "switch_weapon": [KEY_Q, KEY_1], "skill_1": [KEY_E], "skill_2": [KEY_F], "skill_3": [KEY_G]}
	for act in keys:
		if not InputMap.has_action(act): InputMap.add_action(act)
		for k in keys[act]:
			var ev := InputEventKey.new(); ev.physical_keycode = k
			InputMap.action_add_event(act, ev)
	for pair in [["fire", MOUSE_BUTTON_LEFT]]:
		if not InputMap.has_action(pair[0]): InputMap.add_action(pair[0])
		var mb := InputEventMouseButton.new(); mb.button_index = pair[1]
		InputMap.action_add_event(pair[0], mb)
	for wb in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var w := InputEventMouseButton.new(); w.button_index = wb
		InputMap.action_add_event("switch_weapon", w)
	var jb := {"jump": JOY_BUTTON_A, "reload": JOY_BUTTON_X, "pause": JOY_BUTTON_START, "switch_weapon": JOY_BUTTON_Y,
		"skill_1": JOY_BUTTON_LEFT_SHOULDER, "skill_2": JOY_BUTTON_RIGHT_SHOULDER, "skill_3": JOY_BUTTON_B}
	for act in jb:
		var e := InputEventJoypadButton.new(); e.button_index = jb[act]
		InputMap.action_add_event(act, e)

func load_profile() -> void:
	var cf := ConfigFile.new()
	if cf.load(PROFILE_PATH) != OK: return
	for k in settings: settings[k] = cf.get_value("settings", k, settings[k])
	for k in stats: stats[k] = cf.get_value("stats", k, stats[k])
	if not DB.WEAPONS.has(settings.weapon): settings.weapon = "weapon_001"
	if not DB.WEAPONS.has(settings.secondary): settings.secondary = "weapon_002"
	if not DB.AVATARS.has(settings.avatar): settings.avatar = "epuip_002"

func save_profile() -> void:
	if Engine.has_meta("no_save"): return   # a second test process (tools/net_peer.gd) never writes the profile
	var cf := ConfigFile.new()
	for k in settings: cf.set_value("settings", k, settings[k])
	for k in stats: cf.set_value("stats", k, stats[k])
	cf.save(PROFILE_PATH)

var _music: AudioStreamPlayer
var _music_family := ""

func play_music(family: String) -> void:
	if family == _music_family and _music and _music.playing: return
	_music_family = family
	if _music == null:
		_music = AudioStreamPlayer.new(); _music.volume_db = -10.0; _music.bus = "Music"; add_child(_music)
	var s := Sfx.stream(family)
	if s is AudioStreamWAV: s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_music.stream = s
	if s: _music.play()

func stop_music() -> void:
	_music_family = ""
	if _music: _music.stop()

## Rebuilds the map lists from the "maps" registry (after mods changed it).
func refresh_maps() -> void:
	MAPS = GameRegistries.map_list("tdm")
	KOH_MAPS = GameRegistries.map_list("koh")
	BOMB_MAPS = GameRegistries.map_list("bomb")

## Opens a menu screen by name through the "screens" registry (Screens): the game's own, a mod's
## ("<mod>:<id>"), or a mod's replacement of a game screen. Hook ui.screen may send it elsewhere.
func goto(screen: String) -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	if Mods.hooks.active("ui.screen"):
		var to = Mods.hooks.modify("ui.screen", screen, {"from": Mods.api.game.current_screen() if Mods.api else ""})
		if to is String and to != "": screen = to
	if not Screens.open(get_tree(), screen) and screen != "lobby": Screens.open(get_tree(), "lobby")

var last_result := {}

func start_match() -> void:
	save_profile()
	goto("loading")   # original Loading_NGUI, loads the map on a background thread

func goto_menu() -> void:
	goto("lobby")

## Resolves a Unidot-converted prefab scene path case-insensitively, e.g. ("weapons", "weapon_060").
func prefab_path(folder: String, model: String) -> String:
	if model.begins_with("res://"):   # modding: a mod's own model scene
		return model if ResourceLoader.exists(model) else ""
	if not _scene_index.has(folder):
		var idx := {}
		var dir := "res://Assets/Resources/%s/" % folder
		for f in ResourceLoader.list_directory(dir):
			if f.ends_with(".prefab.scn"):
				idx[f.trim_suffix(".prefab.scn").to_lower()] = dir + f
		_scene_index[folder] = idx
	return _scene_index[folder].get(model.to_lower(), "")

func is_touch() -> bool:
	return DisplayServer.is_touchscreen_available() or OS.has_feature("mobile") or "--touch" in OS.get_cmdline_user_args()
