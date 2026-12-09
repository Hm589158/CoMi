extends SceneTree
## G22: the original PreStartUI intro (Halo_PreStartUI.cs).
##  - the game starts on it and plays the original movie with its own sound;
##  - a touch skips it (CancelOnInput) to the title; the lobby is silent (no menu music);
##  - the lobby's rank badge follows the player level (one BP badge every two levels);
##  - the movie playing to its end also leads to the title;
##  - without the movie file the game goes straight to the title.
## The intro music (Mus_intro, after the movie and on the title) was removed from this public
## repository at the owner's request: the intro still asks for it, finds nothing and stays silent.
## The menu music (Mus_menu, with the unused Mus_shop and Mus_living) was removed the same way: the
## menus stop whatever plays (the end screen's win or lose music) and play nothing.
##   godot --headless --path . --script tools/intro_test.gd
const PROBE := "res://tools/fixtures/intro_probe.ogv"   # a 1.2 s stand-in clip
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func intro(video: String) -> Node:
	var s = load("res://game/ui/screens/intro.tscn").instantiate()
	s.video = video
	root.add_child(s)
	current_scene = s
	return s

func _init() -> void:
	await process_frame
	var state = load("res://tools/test_state.gd").new(self)
	state.reset_fixture()
	var game = root.get_node("Game")
	check(ProjectSettings.get_setting("application/run/main_scene") == "res://game/ui/screens/intro.tscn", "the game starts on the intro")
	check(Sfx.stream("Mus_intro") == null, "the intro music is not in this repository (removed)")
	var movie = load("res://game/intro/Halo-01.ogv") if ResourceLoader.exists("res://game/intro/Halo-01.ogv") else null
	check(movie is VideoStreamTheora, "the original intro movie is there (Theora)")

	# a touch skips the movie
	var s := intro(PROBE)
	await process_frame
	check(s.player != null and s.player.is_playing(), "the movie plays")
	check(not (game._music and game._music.playing), "no music over the movie's own sound")
	var t := InputEventScreenTouch.new()
	t.pressed = true; t.position = Vector2(300, 200)
	root.push_input(t)
	await scene_changed
	check(current_scene.scene_file_path == "res://game/ui/screens/title.tscn", "a touch skips it to the title")
	for i in 3: await process_frame
	check(not (game._music and game._music.playing), "the title is silent (no intro music)")
	var up := InputEventScreenTouch.new(); up.position = t.position
	root.push_input(up)   # the skipping finger lifts on the title: no TAP TO START
	for i in 3: await process_frame
	check(current_scene.scene_file_path == "res://game/ui/screens/title.tscn", "lifting that finger does not start the game")
	check(Sfx.stream("Mus_menu") == null and Sfx.stream("Mus_shop") == null and Sfx.stream("Mus_living") == null, "the menu music is not in this repository (removed)")
	game.play_music("Mus_win")   # the end screen's music, as before going back to the menus
	check(game._music and game._music.playing, "the end screen's music plays")
	game.goto("lobby")
	await scene_changed
	for i in 3: await process_frame
	check(game._music_family == "" and not game._music.playing, "the lobby stops it and plays no music")
	# the rank badge follows the level (the layout's fixed icon13_3 is replaced)
	var prof = root.get_node("Profile")
	var bp: String = current_scene.view.find_path("Image_Top_BP")
	var badge_of := func(lv: int) -> bool:
		prof.level = lv
		prof.changed.emit()
		var w = current_scene.view.widgets.get(bp)
		return w != null and w.texture == NGUIView.sprite_tex("BP", prof.rank_icon(lv))
	check(prof.rank_icon(1) == "icon1_1" and prof.rank_icon(2) == "icon1_1" and prof.rank_icon(3) == "icon2_1"
		and prof.rank_icon(20) == "icon10_2" and prof.rank_icon(29) == "icon15_3" and prof.rank_icon(31) == "icon15_3",
		"one rank badge every two levels, 1-2 -> icon1_1 ... 29-31 -> icon15_3")
	check(bp != "" and badge_of.call(1) and badge_of.call(3) and badge_of.call(31), "the lobby badge changes when the level changes")
	# the lucky wheel is gone: no FREE badge, and the EVENT card says it needs the online server
	var lobby = current_scene
	check(lobby.find_child("WheelFree", true, false) == null and not ResourceLoader.exists("res://game/ui/screens/wheel.tscn"), "no lucky wheel (screen or FREE badge)")
	lobby._on_click("Button_Event", lobby.view.find_path("Button_Event"))
	var pop: NPopup = null
	for c in lobby.get_children():
		if c is NPopup: pop = c
	var desc = pop.widgets.get(pop.find_path("CommonPopPanel/Label_Desc")) if pop else null
	check(desc != null and "online server" in str(desc.text) and lobby == current_scene, "EVENT says it needs the online server, and stays on the map")
	if pop: pop.free()

	# the movie ends by itself
	game.stop_music()
	current_scene.queue_free()
	s = intro(PROBE)
	var t0 := Time.get_ticks_msec()
	await scene_changed
	var ms := Time.get_ticks_msec() - t0
	check(current_scene.scene_file_path == "res://game/ui/screens/title.tscn" and ms > 800,
		"when the movie ends the title follows (%d ms)" % ms)

	# no movie file
	game.stop_music()
	current_scene.queue_free()
	s = intro("res://game/intro/missing.ogv")
	await scene_changed
	check(current_scene.scene_file_path == "res://game/ui/screens/title.tscn", "without the movie: straight to the title")

	state.restore()
	await process_frame
	print("INTRO TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
