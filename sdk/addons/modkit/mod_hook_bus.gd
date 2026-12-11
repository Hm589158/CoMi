class_name ModHookBus
extends RefCounted
## Hooks: mods take part in the host's operations and change their outcome.
##
## A hook point (declared by the host, e.g. "combat.damage_taken") runs, in this order:
##   1. BEFORE handlers  `func(args: Dictionary) -> void`: may change args; may cancel the
##      operation (args.cancel = true) when the hook point is cancellable.
##   2. REPLACE handler  `func(args) -> Variant`: at most one runs (the best-ranked); it computes
##      the value instead of the host's code. Other replacers are reported as conflicts.
##   3. MODIFY handlers  `func(value, args) -> Variant`: a chain, each gets the previous value.
##   4. AFTER handlers   `func(value, args) -> void`: observe the final value.
## Every handler can have a condition: a Callable(args) -> bool, or a Dictionary of args values.
## Order inside a phase: higher priority first, then the owner's load order, then registration
## order. Removing an owner removes all of its handlers (end of the mod's lifecycle).
##
## Cost when no mod uses a hook point: `active(name)` is one dictionary lookup, and host code
## builds the args only when it returns true.

enum Phase { BEFORE, REPLACE, MODIFY, AFTER }
const PHASE_NAMES := ["before", "replace", "modify", "after"]

var _points := {}          # name -> {cancellable, doc, args, value}
var _handlers := {}        # name -> [ [before...], [replace...], [modify...], [after...] ]
var _by_handle := {}       # handle -> name
var _seq := 0
var owner_rank := {}       # owner -> load index
var conflicts: Array = []  # {hook, winner, loser}
var strict := false        # refuse handlers on undeclared hook points
var profiling := false
var stats := {}            # name -> [calls, usec]
## Called as on_fault.call(owner, text) when a handler hands back a value of the wrong kind (the
## value is then kept as it was): the manager charges it to the mod.
var on_fault: Callable

## The host declares its hook points (name, whether BEFORE may cancel, docs of args and value).
## `owner`: "" for the host; a mod that declares hook points of its own (other mods take part in
## its operations the same way) owns them, and they go away with it (`undeclare_owner`).
func declare(name: String, cancellable: bool, doc: String, args := {}, value_doc := "", owner := "") -> void:
	_points[name] = {"cancellable": cancellable, "doc": doc, "args": args, "value": value_doc, "owner": owner}

## Removes the hook points `owner` declared (its handlers by other mods stay until they shut down,
## and simply never run again).
func undeclare_owner(owner: String) -> int:
	var n := 0
	for name in _points.keys():
		if str(_points[name].get("owner", "")) == owner and owner != "":
			_points.erase(name)
			n += 1
	return n

func is_declared(name: String) -> bool: return _points.has(name)
func points() -> Dictionary: return _points

func add(name: String, phase: int, cb: Callable, priority := 0, owner := "", condition: Variant = null) -> int:
	if strict and not _points.has(name):
		push_warning("ModHookBus: %s is not a hook point" % name)
		return -1
	_seq += 1
	var h := {"cb": cb, "prio": priority, "owner": owner, "seq": _seq, "cond": condition, "handle": _seq}
	var lists: Array = _handlers.get(name, [[], [], [], []]).duplicate()
	var list: Array = (lists[phase] as Array).duplicate()
	list.append(h)
	list.sort_custom(_before)
	lists[phase] = list
	_handlers[name] = lists
	_by_handle[_seq] = name
	if phase == Phase.REPLACE and list.size() > 1:
		conflicts = conflicts.filter(func(c): return c.hook != name)
		for i in range(1, list.size()):
			conflicts.append({"hook": name, "winner": list[0].owner, "loser": list[i].owner})
	return _seq

func remove(handle: int) -> void:
	if not _by_handle.has(handle): return
	var name: String = _by_handle[handle]
	_by_handle.erase(handle)
	var lists: Array = (_handlers[name] as Array).duplicate()
	for p in 4: lists[p] = (lists[p] as Array).filter(func(h): return h.handle != handle)
	_store(name, lists)

func remove_owner(owner: String) -> int:
	var n := 0
	for name in _handlers.keys():
		var lists: Array = (_handlers[name] as Array).duplicate()
		for p in 4:
			var keep := (lists[p] as Array).filter(func(h): return h.owner != owner)
			n += lists[p].size() - keep.size()
			for h in lists[p]:
				if h.owner == owner: _by_handle.erase(h.handle)
			lists[p] = keep
		_store(name, lists)
	conflicts = conflicts.filter(func(c): return c.winner != owner and c.loser != owner)
	return n

func _store(name: String, lists: Array) -> void:
	for p in 4:
		if not (lists[p] as Array).is_empty():
			_handlers[name] = lists
			return
	_handlers.erase(name)

## Whether any mod handles `name` (host fast path).
func active(name: String) -> bool:
	return _handlers.has(name)

## Runs the whole hook: BEFORE (cancel), REPLACE or `default_impl.call(args)`, MODIFY, AFTER.
## Returns the final value, or `cancelled_value` when a BEFORE handler cancelled.
func run(name: String, args: Dictionary, default_impl: Callable, cancelled_value: Variant = null) -> Variant:
	var lists = _handlers.get(name)
	if lists == null: return default_impl.call(args)
	var t0 := Time.get_ticks_usec() if profiling else 0
	if not run_before(name, args):
		return cancelled_value
	var value: Variant
	var rep: Array = lists[Phase.REPLACE]
	var replaced := false
	for h in rep:
		if _ok(h, args):
			value = h.cb.call(args)
			replaced = true
			break
	if not replaced: value = default_impl.call(args)
	value = _modify(lists[Phase.MODIFY], value, args)
	for h in lists[Phase.AFTER]:
		if _ok(h, args): h.cb.call(value, args)
	if profiling: _stat(name, t0)
	return value

## Only the BEFORE phase: false if cancelled (and the point allows it).
func run_before(name: String, args: Dictionary) -> bool:
	var lists = _handlers.get(name)
	if lists == null: return true
	var can_cancel: bool = _points.get(name, {}).get("cancellable", false)
	for h in lists[Phase.BEFORE]:
		if not _ok(h, args): continue
		h.cb.call(args)
		if args.get("cancel", false):
			if can_cancel: return false
			args.erase("cancel")
	return true

## Only the MODIFY chain (value modifiers): the common case for numbers.
func modify(name: String, value: Variant, args := {}) -> Variant:
	var lists = _handlers.get(name)
	if lists == null: return value
	var t0 := Time.get_ticks_usec() if profiling else 0
	value = _modify(lists[Phase.MODIFY], value, args)
	for h in lists[Phase.AFTER]:
		if _ok(h, args): h.cb.call(value, args)
	if profiling: _stat(name, t0)
	return value

## Only the AFTER phase (notify that the operation happened, with its result).
func run_after(name: String, value: Variant, args := {}) -> void:
	var lists = _handlers.get(name)
	if lists == null: return
	for h in lists[Phase.AFTER]:
		if _ok(h, args): h.cb.call(value, args)

func _modify(list: Array, value: Variant, args: Dictionary) -> Variant:
	for h in list:
		if _ok(h, args):
			var out = h.cb.call(value, args)
			if out == null: continue   # a handler that forgot to return (or failed) keeps the value
			if value != null and not same_kind(out, value):
				if on_fault.is_valid(): on_fault.call(h.owner, "a modifier returned %s where %s was expected; ignored" % [type_string(typeof(out)), type_string(typeof(value))])
				continue
			value = out
	return value

## Whether a modifier's result can stand for the value (same type; int and float mix).
static func same_kind(a: Variant, b: Variant) -> bool:
	var ta := typeof(a)
	var tb := typeof(b)
	if ta == tb: return true
	return ta in [TYPE_INT, TYPE_FLOAT] and tb in [TYPE_INT, TYPE_FLOAT]

static func _ok(h: Dictionary, args: Dictionary) -> bool:
	if not h.cb.is_valid(): return false
	var c = h.cond
	if c == null: return true
	if c is Callable: return c.call(args)
	if c is Dictionary:
		for k in c:
			if not args.has(k) or args[k] != c[k]: return false
	return true

func _before(a: Dictionary, b: Dictionary) -> bool:
	if a.prio != b.prio: return a.prio > b.prio
	var ra: int = owner_rank.get(a.owner, -1)
	var rb: int = owner_rank.get(b.owner, -1)
	if ra != rb: return ra < rb
	return a.seq < b.seq

func _stat(name: String, t0: int) -> void:
	var st: Array = stats.get(name, [0, 0])
	st[0] += 1
	st[1] += Time.get_ticks_usec() - t0
	stats[name] = st

## [{hook, phase, owner, priority}] for diagnostics.
func dump() -> Array:
	var out := []
	for name in _handlers:
		for p in 4:
			for h in _handlers[name][p]: out.append({"hook": name, "phase": PHASE_NAMES[p], "owner": h.owner, "priority": h.prio})
	return out
