class_name InputAPI
extends RefCounted
## api.input: input actions owned by a mod. Actions are named "<mod_id>.<name>" so mods never clash
## with the game's actions or each other's, and are removed when the mod shuts down.

## Adds an action with keys / buttons (InputEvent list). Returns its full name.
func add_action(ctx: ModContext, action: String, events: Array) -> String:
	var full := "%s.%s" % [ctx.id, action]
	if not InputMap.has_action(full): InputMap.add_action(full)
	for ev in events:
		if ev is InputEvent: InputMap.action_add_event(full, ev)
	ctx.on_cleanup(func(): if InputMap.has_action(full): InputMap.erase_action(full))
	return full

## A keyboard key as an InputEvent (for add_action), e.g. key(KEY_G).
func key(keycode: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = keycode
	return e

func pressed(action: String) -> bool: return InputMap.has_action(action) and Input.is_action_pressed(action)
func just_pressed(action: String) -> bool: return InputMap.has_action(action) and Input.is_action_just_pressed(action)
func touch() -> bool: return Game.is_touch()
