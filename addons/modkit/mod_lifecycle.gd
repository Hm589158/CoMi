class_name ModLifecycle
extends RefCounted
## The states a mod goes through and the calls its entry script receives.
##
##   DISCOVERED -> (INVALID | DISABLED | UNTRUSTED | BLOCKED | RESOLVED)
##   RESOLVED -> MOUNTED (packs) -> LOADED (data applied, entry `_mod_init(ctx)`) -> READY (`_mod_ready()`)
##   any active state -> SHUTDOWN (`_mod_shutdown()`, ctx.cleanup())   | FAILED (errors at load)
##
## Entry script (script / overhaul / total_conversion mods), all methods optional:
##   func _mod_init(ctx: ModContext) -> void        register content, hooks, listeners
##   func _mod_ready() -> void                      every autoload and mod is up; the first scene runs
##   func _mod_shutdown() -> void                   the mod is being turned off (or the game quits)
##   func _mod_setting_changed(key: String, value) -> void
## It may extend RefCounted (a plain object) or Node (it is then added to the tree under the
## manager, and gets _process / _input like any node).

const S := ModEntry.State

## Instantiates the entry script and calls `_mod_init(ctx)`. False when the mod cannot run.
static func load_entry(e: ModEntry, ctx: ModContext, parent: Node, reloaded := false) -> bool:
	if e.manifest.entry == "": return true
	var p := e.root_path.path_join(e.manifest.entry)
	# A player mod's files (user://) are read again from disk: the code that runs must be the code
	# the player trusted (its hash), not a copy cached from an earlier version in this run. After a
	# reload (ModManager.reload) every mod's code is read again the same way, packs too: an updated
	# pack mounted over the old one must not run the old scripts. CACHE_MODE_IGNORE also compiles
	# the mod's own preloaded scripts again, while the game's scripts it preloads stay the same
	# objects (checked by tools/mod_hot_apply_test.gd; REPLACE_DEEP keeps the old code).
	var script = load(p) if p.begins_with("res://") and not reloaded else ResourceLoader.load(p, "", ResourceLoader.CACHE_MODE_IGNORE)
	if script == null or not script is Script:
		e.fail("cannot load the entry script %s" % e.manifest.entry)
		return false
	if not (script as Script).can_instantiate():
		e.fail("the entry script %s does not compile" % e.manifest.entry)
		return false
	var obj: Object = (script as Script).new()
	e.instance = obj
	if obj is Node:
		(obj as Node).name = "Mod_" + e.id
		parent.add_child(obj)
	if obj.has_method("_mod_init"): obj.call("_mod_init", ctx)
	return true

static func ready(e: ModEntry) -> void:
	if e.instance and is_instance_valid(e.instance) and e.instance.has_method("_mod_ready"):
		e.instance.call("_mod_ready")
	if e.state == S.LOADED: e.state = S.READY

static func shutdown(e: ModEntry) -> void:
	if not e.is_active(): return
	if e.instance and is_instance_valid(e.instance) and e.instance.has_method("_mod_shutdown"):
		e.instance.call("_mod_shutdown")
	if e.context: (e.context as ModContext).cleanup()
	if e.instance is Node and is_instance_valid(e.instance): (e.instance as Node).queue_free()
	e.instance = null
	e.state = S.SHUTDOWN
	if e.logger: e.logger.info("shut down")
