class_name GameMods
extends RefCounted
## The Mods autoload for game classes that tools and tests also load (a script run with --script
## is compiled before the autoloads exist, so these classes cannot name `Mods`). Same node.

static var _m: Node

static func m() -> Node:
	if not is_instance_valid(_m):
		var tree := Engine.get_main_loop() as SceneTree
		_m = tree.root.get_node_or_null("Mods") if tree else null
	return _m
