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

## Adds a Control to the HUD of the current match (under the pause menu, above the world); freed
## with the match, or with `ctx`'s mod. Null outside a match.
func add_hud(ctx: ModContext, control: Control) -> Control:
	var h := hud()
	if h == null: return null
	return ctx.add_node(control, h) as Control

## A HUD button (touch and mouse) in a match, at `pos` (viewport pixels; anchored bottom-right when
## `pos` is negative, as an offset from that corner). Null outside a match.
func add_hud_button(ctx: ModContext, text: String, on_press: Callable, pos := Vector2(-160, -420), size := Vector2(130, 64)) -> Button:
	var h := hud()
	if h == null: return null
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.size = size
	b.custom_minimum_size = size
	var vp := h.get_viewport().get_visible_rect().size
	b.position = Vector2(vp.x + pos.x if pos.x < 0 else pos.x, vp.y + pos.y if pos.y < 0 else pos.y)
	b.pressed.connect(on_press)
	ctx.add_node(b, h)
	return b

## Opens a screen of the "screens" registry (or a scene path).
func open_screen(screen_id: String) -> void: Mods.api.game.goto(screen_id)

## The main menu buttons mods added: [{id, label, screen, color, order}].
func menu_entries() -> Array: return Screens.entries()
