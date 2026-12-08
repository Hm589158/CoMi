class_name WorkshopQuery
extends RefCounted
## Workshop: search, filters and order over the listed mods. Only facts the registry holds are
## used (names, tags, types, versions, dates): there are no download counts or ratings to sort by
## (the registry has no backend that could count them honestly).

const SORTS := ["name", "updated", "newest", "size"]

var text := ""                  # matched in the name, id, summary, authors and tags (all words)
var type := ""                  # one of WorkshopItem.TYPES, "" = any; "code" = any type that runs code
var tag := ""
var compatible_only := false
var ids := {}                   # when not empty: only these ids (installed, favourites, updates)
var sort := "updated"           # name | updated (newest release date) | newest (first release date) | size

## The matching items, sorted. `game_version` / `api_version`: this game's, for compatible_only.
func run(items: Array[WorkshopItem], game_version: String, api_version: String) -> Array[WorkshopItem]:
	var words := text.to_lower().split(" ", false)
	var out: Array[WorkshopItem] = []
	for it in items:
		if not ids.is_empty() and not ids.has(it.id): continue
		if type == "code" and not it.runs_code(): continue
		if type != "" and type != "code" and it.type != type: continue
		if tag != "" and not tag in it.tags: continue
		if compatible_only and it.latest_compatible(game_version, api_version) == null: continue
		if not words.is_empty():
			var hay := " ".join(PackedStringArray([it.name, it.id, it.summary, it.display_authors(), " ".join(it.tags)])).to_lower()
			var all := true
			for w in words:
				if not hay.contains(w):
					all = false
					break
			if not all: continue
		out.append(it)
	match sort:
		"name": out.sort_custom(func(a: WorkshopItem, b: WorkshopItem) -> bool: return a.name.naturalnocasecmp_to(b.name) < 0)
		"newest": out.sort_custom(func(a: WorkshopItem, b: WorkshopItem) -> bool: return _first(a) > _first(b) or (_first(a) == _first(b) and a.id < b.id))
		"size": out.sort_custom(func(a: WorkshopItem, b: WorkshopItem) -> bool: return _size(a) < _size(b))
		_: out.sort_custom(func(a: WorkshopItem, b: WorkshopItem) -> bool: return a.updated() > b.updated() or (a.updated() == b.updated() and a.id < b.id))
	return out

## Every tag used by the items, sorted (the tag filter's choices).
static func all_tags(items: Array[WorkshopItem]) -> PackedStringArray:
	var seen := {}
	for it in items:
		for t in it.tags: seen[t] = true
	var out := PackedStringArray(seen.keys())
	out.sort()
	return out

static func _first(it: WorkshopItem) -> String:
	var first := "9999-99-99"
	for r in it.releases:
		if r.released < first: first = r.released
	return first

static func _size(it: WorkshopItem) -> int:
	var r := it.latest()
	return r.size if r else 0
