class_name ModServiceRegistry
extends RefCounted
## Services: named objects (APIs) that the host and mods offer to everyone else, and the switches
## of the host's own systems.
##
## - **provide**: a mod (or the host) offers a service under a name ("waves", "comi.factions").
##   Consumers ask for it by name and an optional version range: `services.get_impl("waves", "^1")`.
##   A name has one provider; a second mod offering it is refused (the resolver already blocks two
##   mods that declare the same name in mod.json "provides").
## - **replace**: a mod puts its own implementation over an existing service (the host's or another
##   mod's) without touching the provider. Replacements stack; the top one answers. When the mod
##   shuts down its layer is removed and the one below answers again.
## - **systems**: a host system is a service the host checks before running it
##   (`services.enabled("comi.tasks")`). Any mod may switch a system off (`set_enabled(owner, name,
##   false)`); it stays off while at least one mod keeps it off, and comes back when they shut down.
## - **waiters**: `when_available(owner, name, cb)` calls `cb(impl)` as soon as the service exists
##   (at once if it already does): optional integrations between mods without load-order rules.
##
## Everything a mod did is undone by `revert_owner(mod_id)` (the end of its lifecycle). The host's
## fast path is one dictionary lookup: `enabled(name)` and `get_impl(name)`.

signal changed(name: String)

var _services := {}   # name -> {"layers": [{owner, impl, version, doc, kind}], "base": 0}
var _disabled := {}   # name -> {owner: reason}
var _waiters: Array = []   # {owner, name, range, cb}
var conflicts: Array = []  # {service, provider, refused}
var last_error := ""

static func valid_name(n: String) -> bool:
	return RegEx.create_from_string("^[a-z][a-z0-9_]*(\\.[a-z0-9_]+)*$").search(n) != null and n.length() <= 96

## Offers a service. `kind`: "service" (an API object) or "system" (a host system that can be
## switched off or replaced). False when the name is taken or invalid (see `last_error`).
func provide(owner: String, name: String, impl: Variant, version := "1.0.0", doc := "", kind := "service") -> bool:
	last_error = ""
	if not valid_name(name):
		last_error = "\"%s\" is not a service name (lower case words joined by dots)" % name
		return false
	if not ModSemVer.is_valid(version):
		last_error = "service %s: %s is not a semantic version" % [name, version]
		return false
	if _services.has(name):
		var cur: String = provider(name)
		last_error = "service %s is already provided by %s (use replace to put another implementation over it)" % [name, cur]
		conflicts.append({"service": name, "provider": cur, "refused": owner})
		return false
	_services[name] = {"layers": [{"owner": owner, "impl": impl, "version": version, "doc": doc, "kind": kind}]}
	changed.emit(name)
	_wake(name)
	return true

## Puts `impl` over an existing service (or system). The provider's version stays the service's
## version: a replacement promises the same contract.
func replace(owner: String, name: String, impl: Variant) -> bool:
	last_error = ""
	if not _services.has(name):
		last_error = "cannot replace service %s: nobody provides it" % name
		return false
	var s: Dictionary = _services[name]
	(s.layers as Array).append({"owner": owner, "impl": impl, "version": s.layers[0].version, "doc": s.layers[0].doc, "kind": s.layers[0].kind})
	changed.emit(name)
	return true

## Removes `owner`'s own service `name`, or its replacement layers of it.
func withdraw(owner: String, name: String) -> void:
	if not _services.has(name): return
	var layers: Array = _services[name].layers
	if layers[0].owner == owner:
		_services.erase(name)
	else:
		_services[name].layers = layers.filter(func(l): return l.owner != owner or l == layers[0])
	changed.emit(name)

func has(name: String) -> bool: return _services.has(name)

## The answering implementation (top replacement, else the provider's), or null when the service
## does not exist, is switched off, or its version is outside `range`.
func get_impl(name: String, range := "") -> Variant:
	var s = _services.get(name)
	if s == null or _disabled.has(name): return null
	if range != "" and not ModSemVer.satisfies(str(s.layers[0].version), range): return null
	return s.layers[-1].impl

func version(name: String) -> String:
	return str(_services[name].layers[0].version) if _services.has(name) else ""

## Who provides the service ("" when nobody does).
func provider(name: String) -> String:
	return str(_services[name].layers[0].owner) if _services.has(name) else ""

## Who answers now (the provider or the top replacement).
func answering(name: String) -> String:
	return str(_services[name].layers[-1].owner) if _services.has(name) else ""

## Whether a system (or service) is on: true unless a mod switched it off. Unknown names are on.
func enabled(name: String) -> bool:
	return not _disabled.has(name)

## Switches a system off (or back on) for `owner`. It is off while any owner keeps it off.
func set_enabled(owner: String, name: String, on: bool, reason := "") -> void:
	var was := enabled(name)
	if on:
		if _disabled.has(name):
			(_disabled[name] as Dictionary).erase(owner)
			if (_disabled[name] as Dictionary).is_empty(): _disabled.erase(name)
	else:
		_disabled.get_or_add(name, {})[owner] = reason
	if was != enabled(name): changed.emit(name)

## Who keeps a system off: {owner: reason}.
func disabled_by(name: String) -> Dictionary:
	return (_disabled.get(name, {}) as Dictionary).duplicate()

## Calls `cb(impl)` when the service is available (now if it already is). Undone with the owner.
func when_available(owner: String, name: String, cb: Callable, range := "") -> void:
	var impl = get_impl(name, range)
	if impl != null or (has(name) and enabled(name) and (range == "" or ModSemVer.satisfies(version(name), range))):
		cb.call(impl)
		return
	_waiters.append({"owner": owner, "name": name, "range": range, "cb": cb})

func _wake(name: String) -> void:
	var still: Array = []
	var ready: Array = []
	for w in _waiters:
		if w.name == name and (w.range == "" or ModSemVer.satisfies(version(name), w.range)): ready.append(w)
		else: still.append(w)
	_waiters = still
	for w in ready:
		if (w.cb as Callable).is_valid(): w.cb.call(get_impl(name))

## Undoes everything `owner` did: its services, its replacement layers, its switches, its waiters.
func revert_owner(owner: String) -> int:
	var n := 0
	for name in _services.keys():
		var layers: Array = _services[name].layers
		if layers[0].owner == owner:
			_services.erase(name)
			n += layers.size()
			changed.emit(name)
			continue
		var keep := layers.filter(func(l): return l.owner != owner)
		if keep.size() != layers.size():
			n += layers.size() - keep.size()
			_services[name].layers = keep
			changed.emit(name)
	for name in _disabled.keys():
		if (_disabled[name] as Dictionary).has(owner):
			set_enabled(owner, name, true)
			n += 1
	_waiters = _waiters.filter(func(w): return w.owner != owner)
	conflicts = conflicts.filter(func(c): return c.provider != owner and c.refused != owner)
	return n

## Versions of the services an owner provides now: {name: version} (the resolver uses the host's).
func versions_of(owner: String) -> Dictionary:
	var out := {}
	for name in _services:
		if _services[name].layers[0].owner == owner: out[name] = str(_services[name].layers[0].version)
	return out

## [{name, kind, version, provider, answering, enabled, off_by, doc}] for diagnostics and the docs.
func list() -> Array:
	var out := []
	var names := _services.keys()
	names.sort()
	for name in names:
		var l: Array = _services[name].layers
		out.append({"name": name, "kind": l[0].kind, "version": l[0].version, "provider": l[0].owner,
			"answering": l[-1].owner, "enabled": enabled(name), "off_by": disabled_by(name).keys(), "doc": l[0].doc})
	return out
