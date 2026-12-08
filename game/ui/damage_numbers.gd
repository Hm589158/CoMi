extends Control
## Screen-space numbers projected from an impact position, readable at any distance.
## Their world positions are captured on a confirmed damage event, so death/respawn
## cannot pull old numbers to the actor's new spawn or leave dangling actor references.
const NUMBER := preload("res://game/ui/damage_number.tscn")
const LIFE := 0.85
const MAX_NUMBERS := 32
var entries: Array[Dictionary] = []
var _sequence := 0

func spawn(amount: float, world_position: Vector3, headshot: bool) -> void:
	if amount <= 0.0: return
	var camera := get_viewport().get_camera_3d()
	if camera == null or camera.is_position_behind(world_position): return
	if entries.size() >= MAX_NUMBERS:
		entries.pop_front().label.queue_free()
	var label := NUMBER.instantiate() as Label
	var k := NGUIView.ui_scale(get_viewport())   # one NGUI pixel (UIRoot PixelPerfect)
	label.text = str(maxi(1, roundi(amount))) + ("!" if headshot else "")
	label.add_theme_font_size_override("font_size", roundi((32.0 if headshot else 27.0) * k))
	label.add_theme_constant_override("outline_size", maxi(3, roundi(5.0 * k)))
	if headshot: label.add_theme_color_override("font_color", Color(1.0, 0.68, 0.16))
	add_child(label)
	var lane := (_sequence % 3) - 1
	_sequence += 1
	var entry := {"label": label, "world": world_position, "age": 0.0, "lane": lane}
	entries.append(entry)
	_place(entry, camera)

func _place(entry: Dictionary, camera: Camera3D) -> void:
	var label: Label = entry.label
	label.visible = not camera.is_position_behind(entry.world)
	if not label.visible: return
	var k := NGUIView.ui_scale(get_viewport())   # one NGUI pixel (UIRoot PixelPerfect)
	var age: float = entry.age
	var pop := 1.0 + 0.35 * (1.0 - clampf(age / 0.12, 0.0, 1.0))
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2.ONE * pop
	# Camera projection is viewport-local. Remove this layer's canvas transform,
	# rather than assuming window pixels (important with stretch and embedded views).
	var origin := get_global_transform_with_canvas().affine_inverse() * camera.unproject_position(entry.world)
	label.position = origin + Vector2(float(entry.lane) * 42.0, -18.0 - age * 66.0) * k - label.size * 0.5
	label.modulate.a = clampf((LIFE - age) / 0.25, 0.0, 1.0)

func clear() -> void:
	for entry in entries: entry.label.queue_free()
	entries.clear()

func _process(delta: float) -> void:
	if get_tree().paused: return
	var camera := get_viewport().get_camera_3d()
	for i in range(entries.size() - 1, -1, -1):
		var entry: Dictionary = entries[i]
		entry.age += delta
		if entry.age >= LIFE:
			entry.label.queue_free()
			entries.remove_at(i)
		elif camera != null:
			_place(entry, camera)
		else:
			entry.label.visible = false

