class_name ModRegistry
extends RefCounted
## The mods the manager knows about (installed or built in), by id, whatever their state.
## Two packages with the same id: a built-in one wins; otherwise the higher version (the other is
## kept, marked as a duplicate, so the player sees why it is ignored).

var _by_id := {}          # id -> ModEntry
var duplicates: Array = []  # ModEntry that lost to another with the same id

func add(e: ModEntry) -> ModEntry:
	if not _by_id.has(e.id):
		_by_id[e.id] = e
		return e
	var old: ModEntry = _by_id[e.id]
	var keep_new := false
	if old.builtin != e.builtin: keep_new = e.builtin
	elif old.manifest and e.manifest: keep_new = ModSemVer.compare_text(e.manifest.version, old.manifest.version) > 0
	var loser := old if keep_new else e
	var winner := e if keep_new else old
	loser.state = ModEntry.State.INVALID
	loser.replaced_by = winner.package.path if winner.package else winner.id
	loser.errors.append("another copy of %s is used instead (%s %s)" % [e.id, "built in" if winner.builtin else "version", winner.version()])
	duplicates.append(loser)
	_by_id[e.id] = winner
	return winner

func has(id: String) -> bool: return _by_id.has(id)
func get_entry(id: String) -> ModEntry: return _by_id.get(id)
func ids() -> Array: return _by_id.keys()
func size() -> int: return _by_id.size()

## Every entry, sorted by load order (loaded first) then by id.
func all() -> Array:
	var out := _by_id.values()
	out.sort_custom(func(a: ModEntry, b: ModEntry) -> bool:
		if a.load_index != b.load_index:
			if a.load_index < 0: return false
			if b.load_index < 0: return true
			return a.load_index < b.load_index
		return a.id < b.id)
	return out

## The loaded mods in load order.
func active() -> Array:
	return all().filter(func(e: ModEntry) -> bool: return e.is_active())

func clear() -> void:
	_by_id.clear()
	duplicates.clear()
