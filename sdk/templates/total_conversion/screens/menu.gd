extends Control
## The conversion's main menu (it replaces the game's "lobby" screen). Built in code, so it works
## from a mod folder or zip without an imported scene. Keep a way to the Mod Manager.

const MOD_ID := "{{id}}"

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var api: ModAPI = get_tree().root.get_node("Mods").api
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.07, 0.1)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.add_theme_constant_override("separation", 18)
	add_child(box)
	var title := Label.new()
	title.name = "Title"
	title.text = "{{name}}"
	title.add_theme_font_size_override("font_size", 56)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var scrap := Label.new()
	scrap.text = "SCRAP: %d" % api.economy.balance(MOD_ID + ":scrap")
	scrap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(scrap)
	_button(box, "Play", "PLAY SIEGE", func(): api.world.start_match("{{name}} Siege", "Map010_Net", {"bots_per_team": 3}))
	_button(box, "Shop", "ARMORY", func(): api.game.goto("shop"))
	_button(box, "Mods", "MODS", func(): api.game.goto("mods"))
	box.position -= box.get_combined_minimum_size() * 0.5

func _button(box: Control, node_name: String, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.name = node_name
	b.text = text
	b.custom_minimum_size = Vector2(320, 72)
	b.add_theme_font_size_override("font_size", 28)
	b.pressed.connect(cb)
	box.add_child(b)
