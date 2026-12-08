extends SceneTree
## G19: smooth motion and the owner's screenshots.
##  - physics interpolation is on: a running fighter is drawn between its last two ticks, and a
##    respawn is a cut (no frame that slides the body across the map);
##  - RoomUI: the 960x554 "kuang" frame keeps its size and draws above the full-screen backdrop and
##    under the seats; the bots take the seats in arrival order (never seat 4 before seat 1);
##  - the shop's 3D preview renders at the pixels it covers on screen.
var failures := 0

class TestWorld extends Node3D:
	var kill_y := -100.0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	var state = load("res://tools/test_state.gd").new(self)
	state.reset_fixture()
	check(ProjectSettings.get_setting("physics/common/physics_interpolation") == true and physics_interpolation,
		"physics interpolation is on")
	check(is_zero_approx(float(ProjectSettings.get_setting("physics/common/physics_jitter_fix"))),
		"no jitter fix on top of interpolation (it would bend the tick clock)")
	await _fighter()
	await _room()
	await _shop()
	state.restore()
	await process_frame
	print("SMOOTH G19: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

func _fighter() -> void:
	var world := TestWorld.new()
	root.add_child(world)
	var floor := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new(); box.size = Vector3(400, 1, 400)
	shape.shape = box
	floor.add_child(shape)
	floor.position = Vector3(0, -0.5, 0)
	world.add_child(floor)
	var a = load("res://game/core/actor.gd").new()
	world.add_child(a)
	a.setup(1, "Runner", "epuip_002", "weapon_001", world)
	a.spawn_at(Transform3D(Basis(), Vector3.ZERO))
	check(a.is_physics_interpolated(), "a fighter is physics-interpolated")
	for i in 30:
		a.move_input = Vector3(0, 0, -1)
		await physics_frame
	var on_step := 0
	var inside := 0
	var frames := 0
	for i in 40:
		a.move_input = Vector3(0, 0, -1)
		await process_frame
		var drawn: float = a.get_global_transform_interpolated().origin.z
		var latest: float = a.global_position.z
		frames += 1
		# running toward -z: drawn on the last tick's step, never ahead of the latest tick
		if drawn >= latest - 0.001 and drawn <= latest + 0.5: on_step += 1
		if drawn > latest + 0.002: inside += 1   # strictly between two ticks
	check(on_step == frames, "a running fighter is drawn on its last tick's step (%d/%d frames)" % [on_step, frames])
	check(inside > 0, "frames between two ticks draw it between them (%d/%d frames)" % [inside, frames])
	a.move_input = Vector3.ZERO
	await physics_frame
	a.spawn_at(Transform3D(Basis(), Vector3(80, 0, 80)))
	await process_frame
	var d: Vector3 = a.get_global_transform_interpolated().origin
	check(d.distance_to(Vector3(80, 0.1, 80)) < 0.6, "a respawn is a cut: the next frame draws it at the spawn (%s)" % d)
	world.queue_free()
	await process_frame

func _room() -> void:
	root.size = Vector2i(2576, 1189)
	var room_script = load("res://game/ui/screens/room.gd")
	var saved: float = room_script.seconds
	room_script.seconds = 4.5   # the bots join over 0.3..1.5 s
	var room = room_script.new()
	root.add_child(room)
	await process_frame
	var v = room.view
	var frame_path: String = v.find_path("Panel - Middle_Room/Sprite - bg")
	var frame: Control = v.widgets[frame_path]
	check(frame.scale == Vector2.ONE, "the room frame keeps its size on a wide phone (scale %s)" % frame.scale)
	var backdrop: Control = v.widgets[v.find_path("Panel-FullScreenBg/BG")]
	var seat: Control = v.widgets[v.find_path("Blue Team/Item 1/RoomDataItem/BgStatus")]
	check(backdrop.z_index < frame.z_index and frame.z_index < seat.z_index,
		"the frame draws over the backdrop and under the seats (z %d < %d < %d)" % [backdrop.z_index, frame.z_index, seat.z_index])
	var title: Control = v.widgets[v.find_path("Label - PlayModeName")]
	var r := Rect2(frame.get_global_transform_with_canvas() * Vector2.ZERO, frame.get_global_transform_with_canvas().basis_xform(frame.size))
	var t := Rect2(title.get_global_transform_with_canvas() * Vector2.ZERO, title.get_global_transform_with_canvas().basis_xform(title.size))
	check(r.encloses(t), "the mode title sits on the frame's tab")
	var in_order := true
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2000:
		await process_frame
		for team in [0, 1]:
			var row: Array = room._seats.filter(func(s): return s.team == team and not s.entry.is_empty())
			var gap := false
			for s in row:
				if not s.joined: gap = true
				elif gap: in_order = false
	check(in_order, "the seats fill left to right as the bots arrive")
	check(room.joined_count() == room._seats.filter(func(s): return not s.entry.is_empty()).size(), "every bot has joined before the countdown ends")
	room.set_process(false)
	room.queue_free()
	room_script.seconds = saved
	await process_frame

func _shop() -> void:
	var shop = load("res://game/ui/screens/shop.gd").new()
	root.add_child(shop)
	shop._show("menu")
	for i in 3: await process_frame
	var xf: Transform2D = root.get_final_transform() * shop._preview_tr.get_global_transform_with_canvas()
	var on_screen: float = absf(xf.get_scale().y) * shop.PREVIEW_SIZE
	check(absf(shop._preview_vp.size.y - on_screen) <= 1.0,
		"the preview renders at its on-screen size (%d px for %.1f)" % [shop._preview_vp.size.y, on_screen])
	shop.queue_free()
	await process_frame
