class_name ModEventBus
extends RefCounted
## Named events with a payload Dictionary. Listeners run in a fixed order: higher priority first,
## then the owner's load order, then subscription order, so every run (and every LAN machine)
## sees the same sequence.
##
## - Conditional subscriptions: `filter` ({"team": 1}) must match the payload's values, or a
##   Callable(payload) -> bool.
## - A listener may set payload["stop"] = true to keep later listeners from seeing the event.
## - Removing listeners while an event runs is safe (lists are copied on write).
## - `emit` costs one dictionary lookup when nobody listens; `has_listeners` lets callers skip
##   building the payload at all.

var _subs := {}            # event -> Array of subscription dicts (sorted)
var _by_handle := {}       # handle -> event
var _seq := 0
var owner_rank := {}       # owner id -> load index (set by the manager)
var stats := {}            # event -> [count, usec] while profiling
var profiling := false
var declared := {}         # event -> {doc, payload: {field: doc}} (the host's catalogue)

## Declares an event the host emits (documentation and checks; listening to undeclared events is
## allowed: mods may define their own, by convention "<mod_id>.<name>").
func declare(event: String, doc: String, payload := {}, owner := "") -> void:
	declared[event] = {"doc": doc, "payload": payload, "owner": owner}

## Removes the events `owner` (a mod) declared.
func undeclare_owner(owner: String) -> int:
	var n := 0
	for event in declared.keys():
		if owner != "" and str(declared[event].get("owner", "")) == owner:
			declared.erase(event)
			n += 1
	return n

func subscribe(event: String, cb: Callable, priority := 0, owner := "", filter: Variant = null) -> int:
	_seq += 1
	var sub := {"cb": cb, "prio": priority, "owner": owner, "seq": _seq, "filter": filter, "handle": _seq}
	var list: Array = (_subs.get(event, []) as Array).duplicate()
	list.append(sub)
	list.sort_custom(_before)
	_subs[event] = list
	_by_handle[_seq] = event
	return _seq

func unsubscribe(handle: int) -> void:
	if not _by_handle.has(handle): return
	var event: String = _by_handle[handle]
	_by_handle.erase(handle)
	var list: Array = (_subs.get(event, []) as Array).filter(func(s): return s.handle != handle)
	if list.is_empty(): _subs.erase(event)
	else: _subs[event] = list

## Removes every subscription of `owner` (a mod being shut down).
func unsubscribe_owner(owner: String) -> int:
	var n := 0
	for event in _subs.keys():
		var list: Array = _subs[event]
		var keep := list.filter(func(s): return s.owner != owner)
		n += list.size() - keep.size()
		for s in list:
			if s.owner == owner: _by_handle.erase(s.handle)
		if keep.is_empty(): _subs.erase(event)
		else: _subs[event] = keep
	return n

func has_listeners(event: String) -> bool:
	return _subs.has(event)

func listener_count(event: String) -> int:
	return (_subs.get(event, []) as Array).size()

func emit(event: String, payload := {}) -> void:
	var list = _subs.get(event)
	if list == null: return
	var t0 := Time.get_ticks_usec() if profiling else 0
	for s in list:
		var f = s.filter
		if f != null:
			if f is Callable:
				if not f.call(payload): continue
			elif f is Dictionary and not _match(f, payload): continue
		if not s.cb.is_valid(): continue
		s.cb.call(payload)
		if payload.get("stop", false): break
	if profiling:
		var st: Array = stats.get(event, [0, 0])
		st[0] += 1
		st[1] += Time.get_ticks_usec() - t0
		stats[event] = st

static func _match(filter: Dictionary, payload: Dictionary) -> bool:
	for k in filter:
		if not payload.has(k) or payload[k] != filter[k]: return false
	return true

func _before(a: Dictionary, b: Dictionary) -> bool:
	if a.prio != b.prio: return a.prio > b.prio
	var ra: int = owner_rank.get(a.owner, -1)
	var rb: int = owner_rank.get(b.owner, -1)
	if ra != rb: return ra < rb
	return a.seq < b.seq

## [{event, owner, priority}] for diagnostics.
func dump() -> Array:
	var out := []
	for event in _subs:
		for s in _subs[event]: out.append({"event": event, "owner": s.owner, "priority": s.prio})
	return out
