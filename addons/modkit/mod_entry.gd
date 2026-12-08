class_name ModEntry
extends RefCounted
## One known mod: its manifest, package, state and everything the manager learned about it.

enum State { DISCOVERED, INVALID, DISABLED, BLOCKED, UNTRUSTED, RESOLVED, MOUNTED, LOADED, READY, FAILED, SHUTDOWN }
const STATE_NAMES := ["discovered", "invalid", "disabled", "blocked", "needs trust", "resolved", "mounted", "loaded", "ready", "failed", "shut down"]

var id := ""
var manifest: ModManifest
var package: ModPackage
var builtin := false
var state := State.DISCOVERED
var enabled := false
var trusted := false
var content_hash := ""
var load_index := -1          # position in the load order (-1: not loaded)
var errors: PackedStringArray = []
var warnings: PackedStringArray = []
var logger: ModLogger
var context                   # ModContext once loaded
var instance: Object          # the entry script's object (script mods)
var root_path := ""           # where its files are reached: res://mods/<id>/ or user://mods/<id>/
var replaced_by := ""         # an id's duplicate that lost (two packages with the same id)
var runtime_errors := 0        # errors charged to the mod since it loaded (ModErrorTrap, hook faults)
var muted := false             # its hooks and listeners were switched off for too many errors

func state_name() -> String: return STATE_NAMES[state]
func version() -> String: return manifest.version if manifest else "?"
func is_active() -> bool: return state in [State.LOADED, State.READY]
func runs_code() -> bool: return manifest != null and manifest.runs_code()

func fail(msg: String) -> void:
	errors.append(msg)
	if logger: logger.error(msg)

## A short summary for logs and the Mod Manager.
func describe() -> Dictionary:
	return {"id": id, "name": manifest.display_name() if manifest else id, "version": version(),
		"type": manifest.type if manifest else "?", "state": state_name(), "enabled": enabled,
		"builtin": builtin, "trusted": trusted, "errors": Array(errors), "warnings": Array(warnings),
		"source": package.kind_name() if package else "?", "path": package.path if package else "",
		"load_index": load_index}
