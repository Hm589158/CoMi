extends RefCounted
## Streak HUD: a UI mod. One overlay (api.ui.add_overlay: a Control on the mods' CanvasLayer,
## freed with the mod) shown during matches. "network": "client": it changes nothing for other
## players, so it never splits LAN rooms. The best streak is kept in the mod's own save.

var ctx: ModContext
var api: ModAPI
var panel: PanelContainer
var label: Label
var streak := 0
var best := 0

func _mod_init(c: ModContext) -> void:
	ctx = c
	api = c.api
	best = int(c.save.load_slot("best", {}).get("streak", 0))
	panel = PanelContainer.new()
	panel.name = "StreakHud"
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.55)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", sb)
	label = Label.new()
	label.add_theme_font_size_override("font_size", 30)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	panel.add_child(label)
	panel.visible = false
	api.ui.add_overlay(c, panel)
	_place()
	c.on("match.started", func(_p):
		streak = 0
		_refresh()
		panel.visible = true)
	c.on("match.ended", func(_p):
		panel.visible = false
		_save())
	c.on("screen.opened", func(p): if p.screen != "match": panel.visible = false)
	c.on("actor.died", _on_died)

func _on_died(p: Dictionary) -> void:
	var me = api.player.actor()
	if me == null: return
	if p.actor == me:
		streak = 0
	elif p.killer == me:
		streak += 1
		if streak > best:
			best = streak
		if streak in [3, 5, 10]: api.ui.notify("%d IN A ROW" % streak)
	_refresh()

func _refresh() -> void:
	label.text = "STREAK %d" % streak + ("   BEST %d" % best if bool(ctx.setting("show_best")) else "")
	label.add_theme_color_override("font_color", Color.from_string(str(ctx.setting("color")), Color.WHITE))

## Under the match timer (default), or in a top corner below the HUD's own panels.
func _place() -> void:
	var corner := str(ctx.setting("corner"))
	var preset: int = {"top_left": Control.PRESET_TOP_LEFT,
		"top_right": Control.PRESET_TOP_RIGHT}.get(corner, Control.PRESET_CENTER_TOP)
	panel.set_anchors_preset(preset)
	panel.grow_horizontal = {"top_left": Control.GROW_DIRECTION_END, "top_right": Control.GROW_DIRECTION_BEGIN}.get(corner, Control.GROW_DIRECTION_BOTH)
	var x: float = {"top_left": 24.0, "top_right": -24.0}.get(corner, 0.0)
	var y := 88.0 if corner == "top_center" else 330.0 if corner == "top_right" else 150.0
	panel.offset_left = x
	panel.offset_right = x
	panel.offset_top = y
	panel.offset_bottom = y
	_refresh()

func _mod_setting_changed(_key: String, _value: Variant) -> void:
	_place()

func _save() -> void:
	ctx.save.save_slot({"streak": best}, "best")

func _mod_shutdown() -> void:
	_save()
