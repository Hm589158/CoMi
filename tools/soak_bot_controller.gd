extends "res://game/core/bot_controller.gd"
## QA substitutes AI for the local player; Match._place still calls its controller hook.
func on_respawn() -> void:
	pass
