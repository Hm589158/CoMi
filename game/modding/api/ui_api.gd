class_name UIAPI
extends RefCounted
## api.ui: messages, overlays and mod screens. Overlays are Controls on a CanvasLayer above the game,
## owned by the mod (freed with it). A mod's own screen is a scene opened with api.game.goto(path).

var _layer: CanvasLayer

## A short message: the match's banner during a match, a toast elsewhere.
func notify(text: String, seconds := 2.5) -> void:
	var m := Mods.api.world.current_match()
	if m and m.hud and m.hud.has_method("show_notice"):
		m.hud.show_notice(text)
		return
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 28)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 8)
	l.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	l.position.y += 60
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer().add_child(l)
	Mods.get_tree().create_timer(seconds).timeout.connect(l.queue_free)

## Adds a Control over every screen for `ctx`'s mod (removed when the mod shuts down).
func add_overlay(ctx: ModContext, control: Control) -> Control:
	return ctx.add_node(control, layer()) as Control

## The CanvasLayer for mod overlays (layer 90: above menus and the HUD).
func layer() -> CanvasLayer:
	if not is_instance_valid(_layer):
		_layer = CanvasLayer.new()
		_layer.name = "ModOverlays"
		_layer.layer = 90
		Mods.add_child(_layer)
	return _layer

## The HUD of the current match, or null.
func hud() -> Node:
	var m := Mods.api.world.current_match()
	return m.hud if m else null
