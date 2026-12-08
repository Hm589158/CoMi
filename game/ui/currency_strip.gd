extends HBoxContainer
## Native containers keep each currency icon and value in one reserved cell.
const CELLS := {"Obsidian": ["HYS", 72.0], "Gold": ["JB", 95.0], "Crystal": ["SJ", 67.0]}

func _ready() -> void:
	for kind in CELLS:
		get_node(kind + "/Icon").texture = NGUIView.sprite_tex("CommonUI", CELLS[kind][0])

func set_amounts(obsidian: int, gold: int, crystal: int) -> void:
	var amounts := {"Obsidian": obsidian, "Gold": gold, "Crystal": crystal}
	for kind in CELLS:
		var label: Label = get_node(kind + "/Value")
		label.text = str(amounts[kind])
		var font := label.get_theme_font("font")
		var font_size := 22
		while font_size > 8 and font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > float(CELLS[kind][1]):
			font_size -= 1
		label.add_theme_font_size_override("font_size", font_size)
