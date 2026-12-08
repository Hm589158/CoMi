extends SceneTree
func _init():
	var a = OS.get_cmdline_user_args()
	var an: Animation = load(a[0])
	print("len=", an.length, " loop=", an.loop_mode, " tracks=", an.get_track_count())
	for i in min(an.get_track_count(), int(a[1]) if a.size() > 1 else 12):
		print("  ", an.track_get_type(i), " ", an.track_get_path(i), " keys=", an.track_get_key_count(i))
	quit()
