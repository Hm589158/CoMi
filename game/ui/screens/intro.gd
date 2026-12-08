extends Control
## Original PreStartUI (Halo_PreStartUI.cs), the first scene: the intro movie Halo-01.mp4 plays full
## screen on black, fitted to the screen, with its own soundtrack, and any touch or key cancels it
## (FullScreenMovieControlMode.CancelOnInput). Then StartUI (title).
## The scene also asks for the intro music (BMType_Cartoon = "Mus_intro"), but PlayFullScreenMovie
## pauses Unity, its audio included, until the movie is over: the music is heard from the end of the
## movie on, and the title keeps it until the lobby switches to the menu music.
##
## The movie shipped in the game's OBB; tools/import_intro.sh converts it to Theora (VIDEO). Without
## the file the music starts and the game goes straight to the title.

const VIDEO := "res://game/intro/Halo-01.ogv"
const NEXT := "title"

var video := VIDEO   # tests point it elsewhere before the screen enters the tree
var player: VideoStreamPlayer
var _done := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Game.stop_music()
	if not ResourceLoader.exists(video):
		_finish.call_deferred()
		return
	var fit := AspectRatioContainer.new()   # aspect fit, black bars, like Handheld.PlayFullScreenMovie
	fit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fit)
	fit.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	player = VideoStreamPlayer.new()
	player.name = "Movie"
	player.expand = true
	player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	player.bus = "Music" if AudioServer.get_bus_index("Music") != -1 else "Master"
	player.stream = load(video)
	fit.add_child(player)
	player.finished.connect(_finish)
	player.play()
	var size := player.get_video_texture().get_size() if player.get_video_texture() else Vector2.ZERO
	fit.ratio = size.x / size.y if size.y > 0.0 else 16.0 / 9.0

func _input(e: InputEvent) -> void:
	if _done: return
	var cancel: bool = (e is InputEventScreenTouch and e.pressed) or (e is InputEventMouseButton and e.pressed) \
		or (e is InputEventKey and e.pressed and not e.echo)
	if cancel:
		get_viewport().set_input_as_handled()
		_finish()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and not _done: _finish()

func _finish() -> void:
	if _done: return
	_done = true
	if player: player.stop()
	Game.play_music("Mus_intro")
	Game.goto(NEXT)
