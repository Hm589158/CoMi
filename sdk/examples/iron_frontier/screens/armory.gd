extends Control
## The armory: upgrades bought with scrap, kept in the player's profile (the mod's service
## iron_frontier.armory does the buying).

const ID := "iron_frontier"
var api: ModAPI
var armory
var _rows := {}
var _scrap: Label

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var mods := get_tree().root.get_node("Mods")
	api = mods.api
	armory = mods.services.get_impl(ID + ".armory")
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.06, 0.05)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	box.position = Vector2(80, 60)
	add_child(box)
	_scrap = Label.new()
	_scrap.add_theme_font_size_override("font_size", 32)
	box.add_child(_scrap)
	for up in armory.upgrades():
		var b := Button.new()
		b.name = "Buy_" + up
		b.custom_minimum_size = Vector2(520, 64)
		b.pressed.connect(func(): if armory.buy(up): _refresh())
		box.add_child(b)
		_rows[up] = b
	var back := Button.new()
	back.name = "Back"
	back.text = "BACK"
	back.custom_minimum_size = Vector2(200, 60)
	back.pressed.connect(func(): api.game.goto("lobby"))
	box.add_child(back)
	_refresh()

func _refresh() -> void:
	_scrap.text = "SCRAP %d" % api.economy.balance(ID + ":scrap")
	for up in _rows:
		var cost: int = armory.next_cost(up)
		_rows[up].text = "%s  lv %d  —  %s" % [armory.upgrades()[up].name, armory.level(up), ("%d scrap" % cost) if cost > 0 else "MAX"]
		_rows[up].disabled = cost <= 0 or api.economy.balance(ID + ":scrap") < cost
