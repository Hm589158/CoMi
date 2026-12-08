@tool
extends EditorPlugin
## The Mod Creator dock (right side of the editor). All the work is done by ModSDK
## (res://tools/mod_sdk.gd), the same code as the command line.

var dock: Control

func _enter_tree() -> void:
	dock = preload("res://addons/comi_mod_creator/dock.gd").new()
	dock.name = "Mod Creator"
	dock.rescan = func(): EditorInterface.get_resource_filesystem().scan()
	dock.open_file = func(p: String):
		if p.ends_with(".gd"): EditorInterface.edit_script(load(p))
		else: EditorInterface.select_file(p)
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, dock)

func _exit_tree() -> void:
	if dock:
		remove_control_from_docks(dock)
		dock.queue_free()
		dock = null
