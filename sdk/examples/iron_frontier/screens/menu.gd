extends Control
## Iron Frontier's main menu: it stands in for the game's "lobby", so the end screen and every back
## button lead here. MODS opens the game's Mod Manager (a mod cannot replace it).

const ID := "iron_frontier"

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var api: ModAPI = get_tree().root.get_node("Mods").api
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.08)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var box := VBoxContainer.new()
	box.name = "Menu"
	box.add_theme_constant_override("separation", 16)
	add_child(box)
	var title := Label.new()
	title.name = "Title"
	title.text = "IRON FRONTIER"
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", Color(0.17, 0.78, 0.88))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var info := Label.new()
	info.name = "Info"
	info.text = "SCRAP %d   ·   RANK %d" % [api.economy.balance(ID + ":scrap"), api.progression.level(ID + ":rank")]
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(info)
	_button(box, "Siege", "SIEGE", func(): api.world.start_match("Iron Frontier Siege", "Map010_Net", {"bots_per_team": 3}))
	_button(box, "Armory", "ARMORY", func(): api.game.goto(ID + ":armory"))
	_button(box, "Options", "OPTIONS", func(): api.game.goto("options"))
	_button(box, "Mods", "MODS", func(): api.game.goto("mods"))
	box.reset_size()
	box.position = (get_viewport_rect().size - box.size) * 0.5

func _button(box: Control, node_name: String, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.name = node_name
	b.text = text
	b.custom_minimum_size = Vector2(340, 70)
	b.add_theme_font_size_override("font_size", 28)
	b.pressed.connect(cb)
	box.add_child(b)
