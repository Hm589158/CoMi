extends SceneTree
## Default-player diagnostics stay hidden; --diag explicitly enables the developer UI.
var failures := 0
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1
func _init() -> void:
	await process_frame
	var diag = root.get_node("Diag")
	var enabled := "--diag" in OS.get_cmdline_user_args()
	check(diag.panel.visible == enabled, "overlay visibility requires explicit --diag")
	for i in 3:
		var e := InputEventScreenTouch.new()
		e.index = 0; e.position = Vector2(20, 20); e.pressed = true
		diag._input(e)
		e.pressed = false; diag._input(e)
	check(not diag.panel.visible, "player taps cannot open diagnostics; opted-in taps can hide it")
	diag.logger._log_message("QA controlled diagnostic error", true)
	diag._process(0.6)
	check(not diag.panel.visible, "errors never force the overlay onto the player")
	check(FileAccess.get_file_as_string("user://diag.txt").contains("QA controlled diagnostic error"), "errors still reach the diagnostic file")
	if enabled:
		for i in 3:
			var e := InputEventScreenTouch.new()
			e.index = 0; e.position = Vector2(20, 20); e.pressed = true
			diag._input(e)
		check(diag.panel.visible, "opted-in developer can reopen diagnostics")
	print("PLAYER UI VISIBILITY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
