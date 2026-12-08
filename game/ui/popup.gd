class_name NPopup
extends NGUIView
## Original CommonPopPanel (CommonUI atlas) as a modal message / confirm box.

var _yes: Callable
var _no: Callable

static func open(host: Node, title: String, desc: String, yes: Callable = Callable(), no: Callable = Callable(),
		yes_text := "OK", no_text := "") -> NPopup:
	var p := NPopup.new()
	p.z_base = 3000
	host.add_child(p)
	p.load_json("res://game/ui/ngui/CommonPopPanel.json")
	p._yes = yes; p._no = no
	p.set_text("CommonPopPanel/Label_Title", title)
	p.set_text("CommonPopPanel/Label_Desc", desc)
	var two := no_text != ""
	p.show_node("CommonPopPanel/Button_OK", not two)
	p.show_node("CommonPopPanel/Button_Yes", two)
	p.show_node("CommonPopPanel/Button_No", two)
	p.set_text("CommonPopPanel/Button_OK/Label", yes_text)
	p.set_text("CommonPopPanel/Button_Yes/Label", yes_text)
	p.set_text("CommonPopPanel/Button_No/Label", no_text)
	p.clicked.connect(p._on_btn)
	return p

func _on_btn(name: String, path: String) -> void:
	if name == "Image_Block": return
	var cb := _yes if name in ["Button_OK", "Button_Yes"] else _no
	queue_free()
	if cb.is_valid(): cb.call()
