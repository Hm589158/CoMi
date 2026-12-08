extends SceneTree
## Packs a mod of the game's project (res://mods/<id>) into a .pck or .zip players import, with the
## imported assets it uses, and checks the result like the game does (ModExporter).
##   godot --headless --path . --script tools/export_mod.gd -- comi_zombies build/comi_zombies.pck
## CI packs the built-in Zombies this way for Classic players (release asset).

func _init() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	if a.size() < 2:
		print("usage: -- <mod id> <out .pck|.zip>")
		quit(1)
		return
	var mods = root.get_node("Mods")
	var out := a[1] if a[1].contains("://") or a[1].begins_with("/") else ProjectSettings.globalize_path("res://").path_join(a[1])
	var r := ModExporter.export_mod("res://mods/" + a[0], out, mods.game_version(), mods.API_VERSION)
	print(r.message)
	for e in r.errors: print("error: " + e)
	for w in r.warnings: print("warning: " + w)
	quit(0 if r.ok else 1)
