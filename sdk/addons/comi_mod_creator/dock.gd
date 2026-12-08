@tool
extends VBoxContainer
## The Mod Creator dock: NEW (template, id, name), then for the selected mod: the main mod.json
## fields, CHECK (the game's checks plus unknown hook/event/registry names), EXPORT .zip / .pck,
## and the reference docs. Built in code so it also runs outside the editor (tests).

var rescan := Callable()      # set by the plugin: rescan the FileSystem dock
var open_file := Callable()   # set by the plugin: open a file in the editor
var dest_root := "res://mods" # where NEW makes mods

var template: OptionButton
var new_id: LineEdit
var new_name: LineEdit
var mods: OptionButton
var fields := {}              # mod.json key -> LineEdit / OptionButton
var output: RichTextLabel
var _dirs: PackedStringArray = []

const EDIT := ["name", "version", "description", "authors", "license", "game_version", "api_version"]

func _init() -> void:
	custom_minimum_size = Vector2(260, 0)
	add_theme_constant_override("separation", 6)
	var info := ModSDK.info()
	_head("CoMI Mod SDK · game %s · API %s" % [info.get("game_version", "?"), info.get("api_version", "?")])
	_head("NEW MOD")
	template = OptionButton.new()
	for t in ModSDK.templates(): template.add_item(t)
	add_child(template)
	new_id = _edit("id (my_mod)")
	new_name = _edit("name shown to players")
	_btn("Create", create)
	add_child(HSeparator.new())
	_head("MOD")
	mods = OptionButton.new()
	mods.item_selected.connect(func(_i): load_fields())
	add_child(mods)
	for k in EDIT:
		var row := HBoxContainer.new()
		var l := Label.new()
		l.text = k
		l.custom_minimum_size = Vector2(96, 0)
		row.add_child(l)
		var e := LineEdit.new()
		e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(e)
		fields[k] = e
		add_child(row)
	var tr := HBoxContainer.new()
	var tl := Label.new()
	tl.text = "type"
	tl.custom_minimum_size = Vector2(96, 0)
	tr.add_child(tl)
	var to := OptionButton.new()
	for t in ModManifest.TYPES: to.add_item(t)
	tr.add_child(to)
	fields["type"] = to
	add_child(tr)
	var b1 := HBoxContainer.new()
	add_child(b1)
	_btn("Save mod.json", save_fields, b1)
	_btn("Check", check, b1)
	var b2 := HBoxContainer.new()
	add_child(b2)
	_btn("Export .zip", func(): export("zip"), b2)
	_btn("Export .pck", func(): export("pck"), b2)
	_btn("API reference", func(): _open("res://docs/api/api.md"))
	output = RichTextLabel.new()
	output.bbcode_enabled = true
	output.fit_content = true
	output.selection_enabled = true
	output.custom_minimum_size = Vector2(240, 160)
	add_child(output)
	refresh()

func _head(t: String) -> void:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 13)
	add_child(l)

func _edit(hint: String) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = hint
	add_child(e)
	return e

func _btn(t: String, cb: Callable, parent: Node = self) -> Button:
	var b := Button.new()
	b.text = t
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

## The mods of the project (res://mods, res://examples).
func refresh(select := "") -> void:
	_dirs = ModSDK.mod_dirs()
	mods.clear()
	for d in _dirs: mods.add_item(d.trim_prefix("res://"))
	var i := _dirs.find(select)
	if i >= 0: mods.select(i)
	load_fields()

func selected() -> String:
	return _dirs[mods.selected] if mods.selected >= 0 and mods.selected < _dirs.size() else ""

func load_fields() -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string(selected().path_join("mod.json"))) if selected() != "" else null
	if not d is Dictionary: d = {}
	for k in EDIT:
		var v = d.get(k, "")
		(fields[k] as LineEdit).text = ", ".join(PackedStringArray(v)) if v is Array else str(v)
	(fields.type as OptionButton).select(maxi(0, ModManifest.TYPES.find(str(d.get("type", "data")))))

func create() -> Dictionary:
	var r := ModSDK.new_mod(template.get_item_text(template.selected), new_id.text.strip_edges(), new_name.text.strip_edges(), dest_root)
	_say(r)
	if r.ok:
		if rescan.is_valid(): rescan.call()
		refresh(r.path)
		if open_file.is_valid(): open_file.call(r.path.path_join("mod.json"))
	return r

func save_fields() -> Dictionary:
	var f := {}
	for k in EDIT:
		var t := (fields[k] as LineEdit).text.strip_edges()
		f[k] = Array(t.split(",", false)).map(func(x): return x.strip_edges()) if k == "authors" else t
	f["type"] = ModManifest.TYPES[(fields.type as OptionButton).selected]
	var r := ModSDK.write_manifest(selected(), f)
	r.message = "mod.json saved" if r.ok else "mod.json not saved"
	_say(r)
	return r

func check() -> Dictionary:
	var r := ModSDK.validate(selected())
	r.message = ("%s passes the game's checks" % r.id) if r.ok else "refused by the game's checks"
	_say(r)
	return r

func export(ext: String) -> Dictionary:
	var r := ModSDK.export_mod(selected(), ext)
	if r.ok: r.message += "\n-> " + ProjectSettings.globalize_path(r.path)
	_say(r)
	if r.ok and rescan.is_valid(): rescan.call()
	return r

func _open(p: String) -> void:
	if open_file.is_valid(): open_file.call(p)
	else: OS.shell_open(ProjectSettings.globalize_path(p))

func _say(r: Dictionary) -> void:
	var t := "[b]%s[/b]\n" % str(r.get("message", ""))
	for e in r.get("errors", []): t += "[color=#ff6a5a]• %s[/color]\n" % e
	for w in r.get("warnings", []): t += "[color=#ffcc66]• %s[/color]\n" % w
	output.text = t
