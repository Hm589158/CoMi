extends RefCounted
## The hall's sound: the royal anthem, the room and its torches, the doors and their fanfare,
## the company's steps, armour, salutes and genuflections. Every effect plays through the
## "RoyalHall" bus (a large-hall reverb sending to the game's SFX bus), which this screen adds and
## removes again on its way out; the music plays on the game's Music bus. All the sound files are
## the mod's own (audio/*.ogg, synthesised by the asset tool).

const HALL_BUS := "RoyalHall"

var load_res: Callable
var music_volume := 0.8
var root: Node3D
var music: AudioStreamPlayer
var ambience: AudioStreamPlayer
var _streams := {}
var _pool: Array[AudioStreamPlayer3D] = []
var _next := 0
var _bus_added := false
var rng := RandomNumberGenerator.new()

func build(parent: Node3D) -> void:
	root = Node3D.new()
	root.name = "Sound"
	parent.add_child(root)
	_add_bus()
	for n in ["anthem", "fanfare", "ambience", "salute", "kneel", "rise", "door_open", "door_close",
			"step_1", "step_2", "step_3", "step_4", "clink_1", "clink_2", "clink_3", "clink_4"]:
		var st := load_res.call("audio/%s.ogg" % n) as AudioStream
		if st == null:
			push_warning("royal_throne: audio/%s.ogg is missing" % n)
			continue
		if st is AudioStreamOggVorbis and n in ["anthem", "ambience"]:
			(st as AudioStreamOggVorbis).loop = true
		_streams[n] = st
	music = AudioStreamPlayer.new()
	music.name = "Anthem"
	music.bus = _bus("Music")
	music.stream = _streams.get("anthem")
	music.volume_db = linear_to_db(maxf(0.001, music_volume)) - 3.0
	root.add_child(music)
	ambience = AudioStreamPlayer.new()
	ambience.name = "Ambience"
	ambience.bus = HALL_BUS
	ambience.stream = _streams.get("ambience")
	ambience.volume_db = -4.0
	root.add_child(ambience)
	for i in 14:
		var p := AudioStreamPlayer3D.new()
		p.name = "Voice%d" % i
		p.bus = HALL_BUS
		p.unit_size = 9.0
		p.max_distance = 90.0
		p.attenuation_filter_cutoff_hz = 9000.0
		p.attenuation_filter_db = -12.0
		root.add_child(p)
		_pool.append(p)

func start() -> void:
	if music.stream and music_volume > 0.0: music.play()
	if ambience.stream: ambience.play()

## A name of the game's buses, or Master when the game has no such bus (the SDK project).
static func _bus(name: String) -> String:
	return name if AudioServer.get_bus_index(name) >= 0 else "Master"

func _add_bus() -> void:
	if AudioServer.get_bus_index(HALL_BUS) >= 0: return
	AudioServer.add_bus()
	var i := AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, HALL_BUS)
	AudioServer.set_bus_send(i, _bus("SFX"))
	var rv := AudioEffectReverb.new()
	rv.room_size = 0.86
	rv.damping = 0.45
	rv.spread = 0.8
	rv.predelay_msec = 70.0
	rv.predelay_feedback = 0.3
	rv.hipass = 0.12
	rv.dry = 0.85
	rv.wet = 0.32
	AudioServer.add_bus_effect(i, rv)
	_bus_added = true

## Removes the hall's bus (the screen is leaving).
func shutdown() -> void:
	if music: music.stop()
	if ambience: ambience.stop()
	for p in _pool: p.stop()
	if _bus_added:
		var i := AudioServer.get_bus_index(HALL_BUS)
		if i >= 0: AudioServer.remove_bus(i)
		_bus_added = false

## Plays sound `name` at `at` (3D, in the hall's reverb).
func play(name: String, at: Vector3, volume_db := 0.0, pitch := 1.0) -> void:
	var st: AudioStream = _streams.get(name)
	if st == null or _pool.is_empty(): return
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = st
	p.global_position = at
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()

## A 2D sound (the fanfare plays for the whole hall).
func play_2d(name: String, volume_db := 0.0) -> void:
	var st: AudioStream = _streams.get(name)
	if st == null: return
	var p := AudioStreamPlayer.new()
	p.stream = st
	p.bus = _bus("Music")
	p.volume_db = volume_db + linear_to_db(maxf(0.001, music_volume))
	root.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	# the anthem steps aside for the trumpets
	if music.playing:
		var tw := root.create_tween()
		tw.tween_property(music, "volume_db", music.volume_db - 9.0, 0.6)
		tw.tween_interval(5.5)
		tw.tween_property(music, "volume_db", music.volume_db, 2.5)

## The ceremony's cues.
func on_cue(name: String, d: Dictionary, doors_at: Vector3) -> void:
	match name:
		"doors_open":
			play("door_open", doors_at, 2.0)
			if music_volume > 0.0: play_2d("fanfare", -2.0)
		"doors_close":
			play("door_close", doors_at, 2.0)
		"step":
			var n := int(d.get("count", 8))
			play("step_%d" % (1 + rng.randi() % 4), d.at + Vector3(0, 0.3, 0), -4.0 + 6.0 * clampf(n / 24.0, 0.0, 1.0), rng.randf_range(0.94, 1.05))
		"clink":
			play("clink_%d" % (1 + rng.randi() % 4), d.at, -8.0, rng.randf_range(0.9, 1.15))
		"halt":
			play("step_%d" % (1 + rng.randi() % 4), d.at + Vector3(0, 0.3, 0), 2.0, 0.92)
		"salute":
			play("salute", d.at + Vector3(0, 1.3, 0), 1.0)
		"kneel":
			play("kneel", d.at + Vector3(0, 0.5, 0), 2.0)
		"rise":
			play("rise", d.at + Vector3(0, 0.8, 0), 1.0)
