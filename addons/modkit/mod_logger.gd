class_name ModLogger
extends RefCounted
## One mod's log: a ring buffer the Mod Manager shows, mirrored to `<logs_dir>/<id>.log`.
## Every line is also printed with the mod's id, so the engine log tells mods apart.

enum Level { DEBUG, INFO, WARN, ERROR }
const NAMES := ["DEBUG", "INFO", "WARN", "ERROR"]
const KEEP := 200
const FILE_CAP := 262144   # 256 KB per mod and run

var mod_id := ""
var entries: Array = []    # {t: msec, level: Level, msg: String}
var error_count := 0
var warning_count := 0
var min_level := Level.INFO
var echo := true           # print to the engine log
var _file_path := ""
var _written := 0
var _mutex := Mutex.new()

func _init(id: String, logs_dir := "") -> void:
	mod_id = id
	if logs_dir != "":
		DirAccess.make_dir_recursive_absolute(logs_dir)
		_file_path = logs_dir.path_join(id + ".log")
		var f := FileAccess.open(_file_path, FileAccess.WRITE)   # a fresh file each run
		if f: f.close()

func debug(msg: String) -> void: log_line(Level.DEBUG, msg)
func info(msg: String) -> void: log_line(Level.INFO, msg)
func warn(msg: String) -> void: log_line(Level.WARN, msg)
func error(msg: String) -> void: log_line(Level.ERROR, msg)

func log_line(level: int, msg: String) -> void:
	if level < min_level: return
	_mutex.lock()
	entries.append({"t": Time.get_ticks_msec(), "level": level, "msg": msg})
	if entries.size() > KEEP: entries.pop_front()
	if level == Level.ERROR: error_count += 1
	elif level == Level.WARN: warning_count += 1
	_mutex.unlock()
	var line := "[mod:%s] %s %s" % [mod_id, NAMES[level], msg]
	if echo: print(line)
	if _file_path != "" and _written < FILE_CAP:
		var f := FileAccess.open(_file_path, FileAccess.READ_WRITE)
		if f:
			f.seek_end()
			f.store_line(line)
			_written += line.length() + 1
			f.close()

## The last `n` lines at `min` level or above, oldest first.
func recent(n := 50, min := Level.DEBUG) -> Array:
	_mutex.lock()
	var out := entries.filter(func(e): return e.level >= min)
	_mutex.unlock()
	return out.slice(maxi(0, out.size() - n))

func clear() -> void:
	_mutex.lock()
	entries.clear(); error_count = 0; warning_count = 0
	_mutex.unlock()
