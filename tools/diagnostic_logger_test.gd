extends SceneTree
## A diagnostic callback must release its mutex, including below the 40-line cap.
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func unlocked(logger) -> bool:
	# Godot Mutex is recursive: checking on the callback's thread cannot detect
	# a retained lock. Use a different thread and its nonblocking boolean try_lock.
	var reader := Thread.new()
	reader.start(func() -> bool:
		var acquired: bool = logger.mutex.try_lock()
		if acquired: logger.mutex.unlock()
		return acquired)
	var acquired: bool = reader.wait_to_finish()
	if not acquired: logger.mutex.unlock()   # release the buggy callback's lock before reporting
	return acquired

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var script = load(args[0] if not args.is_empty() else "res://game/core/diag.gd")
	var logger = script.ErrLogger.new()
	var backtraces: Array[ScriptBacktrace] = []
	logger._log_message("controlled error", true)
	check(unlocked(logger), "message callback unlocks after the first error")
	logger._log_error("qa", "fixture.gd", 1, "ERR_QA", "controlled warning", false, 1, backtraces)
	check(unlocked(logger), "engine error callback unlocks below the history cap")
	check(logger.lines.size() == 2 and logger.lines[0].begins_with("E ") and logger.lines[1].begins_with("W "), "callbacks retain severity and history")
	logger._log_message("ordinary output", false)
	check(logger.lines.size() == 2, "ordinary output does not pollute the error history")
	if failures > 0:
		print("DIAGNOSTIC LOGGER: FAIL (%d failures)" % failures)
		quit(1)
		return
	# Both callback variants share the same mutex and bounded buffer.
	var worker := Thread.new()
	worker.start(func():
		for i in 200: logger._log_message("worker %d" % i, true))
	for i in 200:
		logger._log_error("qa", "fixture.gd", i, "ERR_QA", "", false, 0, backtraces)
	worker.wait_to_finish()
	check(unlocked(logger), "concurrent callbacks complete without leaving a lock held")
	check(logger.lines.size() == 40, "diagnostic history remains bounded at 40 lines")
	print("DIAGNOSTIC LOGGER: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
