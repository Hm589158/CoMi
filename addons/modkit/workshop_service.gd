class_name WorkshopService
extends Node
## Workshop: the community mods the game can browse and install, on top of the mod manager.
##
## It reads each source's index (WorkshopProvider), keeps the last good copy on disk so the Workshop
## works offline, answers searches (WorkshopQuery), tells installed / update / incompatible /
## blocked apart by asking the ModManager, plans installs with their dependencies and conflicts, and
## installs through WorkshopDownloader, which hands packages to ModManager.import_mod: there is one
## install path for the Workshop and for IMPORT, with the same checks.
##
## Files (all under `root`, user://workshop by default):
##   cache/<source>.json        the last good index of each source, with its ETag and time
##   cache/img/<hash>.<ext>     icons and screenshots
##   downloads/                 packages while they download (removed after the install)
##   installed.json             mods installed from the Workshop: source, version, sha256, time
##   favorites.json             the player's favourites
##   sources.json               extra sources the player added (a JSON list of source configs)
##
## Network use: only when the player opens the Workshop (refresh) or installs. The blocklist the
## last refresh brought is applied at the next start (blocklist_for_boot).

signal index_changed
signal status_changed(text: String)

const STATUS_TEXT := {"not_installed": "", "installed": "INSTALLED", "update": "UPDATE", "newer": "NEWER INSTALLED",
	"incompatible": "INCOMPATIBLE", "blocked": "BLOCKED", "builtin": "BUILT-IN", "withdrawn": "WITHDRAWN"}
const IMAGE_MAX := 2097152

var root := "user://workshop"
var manager: ModManager
var net: WorkshopNet
var downloader: WorkshopDownloader
var providers: Array[WorkshopProvider] = []
var indexes := {}             # provider id -> WorkshopIndex (the one in use)
var meta := {}                # provider id -> {time (unix), etag, error, offline: bool}
var favorites := {}           # mod id -> true
var installed := {}           # mod id -> {source, version, sha256, url, time}
var pending := {}             # mod id -> version installed or removed ("" = removed) and not loaded yet; cleared by a reload
var refreshing := false
var _images := {}             # url -> Texture2D (null while loading or failed)

func setup(mgr: ModManager, sources: Array, root_dir := "user://workshop") -> void:
	manager = mgr
	root = root_dir
	net = WorkshopNet.new()
	net.name = "Net"
	net.user_agent = "CoMI-Workshop/%s" % mgr.game_version
	add_child(net)
	downloader = WorkshopDownloader.new()
	downloader.name = "Downloader"
	downloader.service = self
	add_child(downloader)
	providers.clear()
	for c in sources + _read_json(root.path_join("sources.json"), []):
		if not c is Dictionary: continue
		var p := WorkshopProvider.from_config(c)
		if p and not providers.any(func(x: WorkshopProvider) -> bool: return x.id == p.id): providers.append(p)
	# a reload loads what was installed or removed: the registry is the truth again
	if not mgr.mods_reloaded.is_connected(_on_reloaded): mgr.mods_reloaded.connect(_on_reloaded)
	favorites = _read_json(root.path_join("favorites.json"), {})
	installed = _read_json(root.path_join("installed.json"), {})
	load_cache()

func provider(id: String) -> WorkshopProvider:
	for p in providers:
		if p.id == id: return p
	return null

# ---------------------------------------------------------------- the index
## The cached indexes, as the last refresh left them (works offline).
func load_cache() -> void:
	for p in providers:
		var c: Dictionary = _read_json(_cache_file(p), {})
		if c.is_empty(): continue
		var ix := p.parse_index(str(c.get("text", "")))
		if ix.is_valid():
			indexes[p.id] = ix
			meta[p.id] = {"time": int(c.get("time", 0)), "etag": str(c.get("etag", "")), "error": "", "offline": true}
	index_changed.emit()

## Fetches every source again (a coroutine). A source that cannot be reached, or whose new index
## does not pass the checks, keeps its last good copy and says why.
func refresh() -> void:
	if refreshing: return
	refreshing = true
	status_changed.emit("Updating the mod list...")
	for p in providers:
		var m: Dictionary = meta.get(p.id, {"time": 0, "etag": "", "error": "", "offline": true})
		var r: Dictionary = await p.fetch_index(net, str(m.etag) if indexes.has(p.id) else "")
		if not r.ok:
			m.error = r.error
			m.offline = true
		elif r.not_modified:
			m.error = ""
			m.offline = false
			m.time = int(Time.get_unix_time_from_system())
			_write_cache(p, str(_read_json(_cache_file(p), {}).get("text", "")), m)
		else:
			var ix := p.parse_index(r.text)
			if ix.is_valid():
				indexes[p.id] = ix
				m.etag = r.etag
				m.error = ""
				m.offline = false
				m.time = int(Time.get_unix_time_from_system())
				_write_cache(p, r.text, m)
			else:
				m.error = "the new list was refused: " + "; ".join(ix.errors)
				m.offline = true
		meta[p.id] = m
	refreshing = false
	status_changed.emit(status_line())
	index_changed.emit()

## "12 mods, updated 5 min ago", or why the list is old / missing.
func status_line() -> String:
	if providers.is_empty(): return "No Workshop source is set."
	var bits := []
	for p in providers:
		var m: Dictionary = meta.get(p.id, {})
		var ix: WorkshopIndex = indexes.get(p.id)
		if ix == null:
			bits.append("%s: not reached yet%s" % [p.title, (" (" + str(m.error) + ")") if str(m.get("error", "")) != "" else ""])
			continue
		var age := _age(int(m.get("time", 0)))
		var t := "%s: %d mods, %s" % [p.title, ix.items.size(), age]
		if m.get("offline", false): t += " (offline copy%s)" % ((": " + str(m.error)) if str(m.get("error", "")) != "" else "")
		bits.append(t)
	return "   ".join(PackedStringArray(bits))

## Every listed mod; when two sources list the same id, the first source wins.
func items() -> Array[WorkshopItem]:
	var out: Array[WorkshopItem] = []
	var seen := {}
	for p in providers:
		var ix: WorkshopIndex = indexes.get(p.id)
		if ix == null: continue
		for it in ix.items:
			if seen.has(it.id): continue
			seen[it.id] = true
			out.append(it)
	return out

func item(id: String) -> WorkshopItem:
	for it in items():
		if it.id == id: return it
	return null

func index_of(it: WorkshopItem) -> WorkshopIndex:
	return indexes.get(it.provider_id)

func query(q: WorkshopQuery) -> Array[WorkshopItem]:
	return q.run(items(), manager.game_version, manager.api_version)

## Every source's blocklist entries together.
func blocklist() -> Array:
	var out := []
	for id in indexes: out.append_array((indexes[id] as WorkshopIndex).blocklist)
	return out

# ---------------------------------------------------------------- the player's mods and the list
func _on_reloaded(_summary: Dictionary) -> void:
	pending.clear()
	index_changed.emit()

func installed_entry(id: String) -> ModEntry:
	return manager.registry.get_entry(id) if manager else null

## The version of `id` the player has, counting installs and removals of this run ("" = none).
func have_version(id: String) -> String:
	if pending.has(id): return str(pending[id])
	var e := installed_entry(id)
	return e.version() if e and e.manifest and e.manifest.is_valid() else ""

## installed / update / newer / incompatible / blocked / builtin / withdrawn / not_installed.
func status(it: WorkshopItem) -> String:
	var e := installed_entry(it.id)
	if e and e.builtin: return "builtin"
	var have := have_version(it.id)
	if have != "":
		var sha := str(installed.get(it.id, {}).get("sha256", ""))
		if WorkshopIndex.match_blocklist(blocklist(), it.id, have, sha) != "": return "blocked"
		var best := it.latest_compatible(manager.game_version, manager.api_version)
		if best and ModSemVer.compare_text(best.version, have) > 0: return "update"
		if best and ModSemVer.compare_text(best.version, have) < 0: return "newer"
		return "installed"
	var latest := it.latest()
	if latest == null or latest.is_withdrawn(): return "withdrawn"
	if blocked_reason(it, latest) != "": return "blocked"
	if it.latest_compatible(manager.game_version, manager.api_version) == null: return "incompatible"
	return "not_installed"

func blocked_reason(it: WorkshopItem, r: WorkshopItem.Release) -> String:
	return WorkshopIndex.match_blocklist(blocklist(), it.id, r.version, r.sha256)

## Ids of installed mods the Workshop has a newer compatible version of.
func updates() -> Array:
	return items().filter(func(it: WorkshopItem) -> bool: return status(it) == "update").map(func(it: WorkshopItem) -> String: return it.id)

## Ids of the player's installed mods the Workshop lists.
func installed_ids() -> Array:
	return items().filter(func(it: WorkshopItem) -> bool: return have_version(it.id) != "" and not (installed_entry(it.id) and installed_entry(it.id).builtin)).map(func(it: WorkshopItem) -> String: return it.id)

func is_favorite(id: String) -> bool: return favorites.has(id)

func set_favorite(id: String, on: bool) -> void:
	if on: favorites[id] = true
	else: favorites.erase(id)
	_write_json(root.path_join("favorites.json"), favorites)

func record_install(it: WorkshopItem, r: WorkshopItem.Release) -> void:
	installed[it.id] = {"source": it.provider_id, "version": r.version, "sha256": r.sha256, "url": r.url, "time": int(Time.get_unix_time_from_system())}
	pending[it.id] = r.version
	_write_json(root.path_join("installed.json"), installed)

## Removes a player's mod (ModManager.uninstall: to the trash, its saved data kept). Applies at the
## next start.
func uninstall(id: String) -> bool:
	if not manager.uninstall(id): return false
	forget_install(id)
	pending[id] = ""
	return true

## Earlier versions of `id` the mod manager kept when it was updated: [{path, version, time}].
func backups(id: String) -> Array:
	return manager.backups(id)

## Puts a kept earlier version back (rollback without the network). {ok, message, version}
func restore_backup(id: String, path: String) -> Dictionary:
	var res := manager.restore_backup(path)
	if not res.get("ok", false): return res
	pending[id] = str(res.get("version", ""))
	var it := item(id)
	var r := it.release(pending[id]) if it else null
	installed[id] = {"source": it.provider_id if it else "", "version": pending[id], "sha256": r.sha256 if r else "",
		"url": r.url if r else "", "time": int(Time.get_unix_time_from_system()), "restored": true}
	_write_json(root.path_join("installed.json"), installed)
	return res

func forget_install(id: String) -> void:
	installed.erase(id)
	_write_json(root.path_join("installed.json"), installed)

## The blocklist for the mod manager at the next start: id + version range entries, and the exact
## packages (sha256) the Workshop installed turned into their id and version.
static func blocklist_for_boot(root_dir := "user://workshop") -> Array:
	var out := []
	var inst: Dictionary = _read_json(root_dir.path_join("installed.json"), {})
	var d := DirAccess.open(root_dir.path_join("cache"))
	if d == null: return out
	for f in d.get_files():
		if not f.ends_with(".json"): continue
		var c: Dictionary = _read_json(root_dir.path_join("cache").path_join(f), {})
		var ix := WorkshopIndex.parse(str(c.get("text", "")))
		if not ix.is_valid(): continue
		for b in ix.blocklist:
			out.append({"id": b.id, "versions": b.versions, "reason": b.reason})
			var rec: Dictionary = inst.get(b.id, {})
			if not rec.is_empty() and str(rec.get("sha256", "")) in b.get("sha256", []):
				out.append({"id": b.id, "versions": "=" + str(rec.version), "reason": b.reason})
	return out

# ---------------------------------------------------------------- planning an install
## What installing `id` (at `version`, or its newest compatible one) takes: the packages to fetch in
## order (dependencies first), and what stops it.
## {ok, steps: [{item, release}], problems: PackedStringArray, code: [ids that run code], bytes}
func plan_install(id: String, version := "") -> Dictionary:
	var plan := {"ok": false, "steps": [], "problems": PackedStringArray(), "code": [], "bytes": 0}
	var it := item(id)
	if it == null:
		plan.problems.append("%s is not in the Workshop list" % id)
		return plan
	var r := it.release(version) if version != "" else it.latest_compatible(manager.game_version, manager.api_version)
	if r == null:
		plan.problems.append(("%s %s is not listed" % [id, version]) if version != "" else ("no version of %s works with this game (%s, API %s)" % [it.name, manager.game_version, manager.api_version]))
		return plan
	var chosen := {}   # id -> Release
	_plan_one(it, r, plan, chosen, [])
	# conflicts: with what is installed and on, and within the plan
	for step in plan.steps:
		var sit: WorkshopItem = step.item
		var sr: WorkshopItem.Release = step.release
		for have_id in _installed_on():
			if have_id == sit.id: continue
			var hv := have_version(have_id)
			if sr.conflicts.has(have_id) and ModSemVer.satisfies(hv, sr.conflicts[have_id]):
				plan.problems.append("%s conflicts with %s %s, which is installed and on (turn it off first)" % [sit.name, have_id, hv])
			var their: Dictionary = _conflicts_of(have_id)
			if their.has(sit.id) and ModSemVer.satisfies(sr.version, their[sit.id]):
				plan.problems.append("%s %s (installed) conflicts with %s" % [have_id, hv, sit.name])
		for other in plan.steps:
			if other == step: continue
			var oid: String = (other.item as WorkshopItem).id
			if sr.conflicts.has(oid) and ModSemVer.satisfies((other.release as WorkshopItem.Release).version, sr.conflicts[oid]):
				plan.problems.append("%s conflicts with %s" % [sit.name, oid])
		if sit.runs_code(): plan.code.append(sit.id)
		plan.bytes += sr.size
	plan.ok = plan.problems.is_empty()
	return plan

## Ids of the player's mods that are installed (counting this run's installs and removals) and on.
func _installed_on() -> Array:
	var out := []
	for e: ModEntry in manager.registry.all():
		if e.state != ModEntry.State.INVALID and not pending.has(e.id) and manager.config.is_enabled(e.id, true): out.append(e.id)
	for id in pending:
		if str(pending[id]) != "" and manager.config.is_enabled(id, true): out.append(id)
	return out

## What an installed mod declares it conflicts with: from its manifest, or for one installed in
## this run (not read by the mod manager yet), from its Workshop listing.
func _conflicts_of(id: String) -> Dictionary:
	if pending.has(id):
		var it := item(id)
		var r := it.release(str(pending[id])) if it else null
		return r.conflicts if r else {}
	var e := installed_entry(id)
	return e.manifest.conflicts if e and e.manifest else {}

func _plan_one(it: WorkshopItem, r: WorkshopItem.Release, plan: Dictionary, chosen: Dictionary, path: Array) -> void:
	if it.id in path:
		plan.problems.append("dependency cycle: " + " -> ".join(PackedStringArray(path + [it.id])))
		return
	if chosen.has(it.id): return
	if r.is_withdrawn(): plan.problems.append("%s %s was withdrawn: %s" % [it.name, r.version, r.withdrawn])
	var why := blocked_reason(it, r)
	if why != "": plan.problems.append("%s %s is blocked: %s" % [it.name, r.version, why])
	if not r.compatible(manager.game_version, manager.api_version):
		plan.problems.append("%s %s needs game %s and API %s (this is %s, API %s)" % [it.name, r.version, r.game_version, r.api_version, manager.game_version, manager.api_version])
	var e := installed_entry(it.id)
	if e and e.builtin: plan.problems.append("%s is built into the game" % it.name)
	chosen[it.id] = r
	for dep in r.dependencies:
		var rng: String = r.dependencies[dep]
		var have := installed_entry(dep)
		var have_v := have_version(dep)
		if have_v != "" and ModSemVer.satisfies(have_v, rng):
			if not manager.config.is_enabled(dep, true): plan.problems.append("%s needs %s, which is installed but off (turn it on)" % [it.name, dep])
			continue
		if chosen.has(dep):
			if not ModSemVer.satisfies((chosen[dep] as WorkshopItem.Release).version, rng):
				plan.problems.append("%s needs %s %s, but %s is chosen" % [it.name, dep, rng, (chosen[dep] as WorkshopItem.Release).version])
			continue
		var dit := item(dep)
		var dr := dit.best_in_range(rng, manager.game_version, manager.api_version) if dit else null
		if dr == null:
			plan.problems.append("%s needs %s %s, which %s" % [it.name, dep, rng, "has no version that fits" if dit else "is not in the Workshop"])
			continue
		if have and have.builtin:
			plan.problems.append("%s needs %s %s; the game's built-in %s is %s" % [it.name, dep, rng, dep, have_v])
			continue
		_plan_one(dit, dr, plan, chosen, path + [it.id])
	plan.steps.append({"item": it, "release": r})

# ---------------------------------------------------------------- images
## An icon or screenshot (a coroutine): from the cache, else downloaded (png / jpg / webp, at most
## 2 MB, from the source's hosts). null when it cannot be had.
func image(url: String, it: WorkshopItem) -> Texture2D:
	if url == "": return null
	if _images.has(url) and _images[url] != null: return _images[url]
	var ext := url.get_file().get_extension().to_lower().get_slice("?", 0)
	if not ext in ["png", "jpg", "jpeg", "webp"]: return null
	var file := root.path_join("cache/img").path_join(url.sha256_text().substr(0, 32) + "." + ext)
	var bytes := FileAccess.get_file_as_bytes(file) if FileAccess.file_exists(file) else PackedByteArray()
	if bytes.is_empty():
		var p := provider(it.provider_id)
		if p == null: return null
		var r: Dictionary = await net.fetch(url, IMAGE_MAX, p.download_hosts(index_of(it)), p.allow_local)
		if not r.ok: return null
		bytes = r.body
		DirAccess.make_dir_recursive_absolute(file.get_base_dir())
		var f := FileAccess.open(file, FileAccess.WRITE)
		if f:
			f.store_buffer(bytes)
			f.close()
	var img := Image.new()
	var err: Error = ERR_FILE_UNRECOGNIZED
	match ext:
		"png": err = img.load_png_from_buffer(bytes)
		"jpg", "jpeg": err = img.load_jpg_from_buffer(bytes)
		"webp": err = img.load_webp_from_buffer(bytes)
	if err != OK or img.is_empty() or img.get_width() > 4096 or img.get_height() > 4096: return null
	var tex := ImageTexture.create_from_image(img)
	_images[url] = tex
	return tex

# ---------------------------------------------------------------- files
func _cache_file(p: WorkshopProvider) -> String:
	return root.path_join("cache").path_join(p.id + ".json")

func _write_cache(p: WorkshopProvider, text: String, m: Dictionary) -> void:
	_write_json(_cache_file(p), {"text": text, "etag": m.get("etag", ""), "time": m.get("time", 0)})

static func _age(t: int) -> String:
	if t <= 0: return "never updated"
	var s := int(Time.get_unix_time_from_system()) - t
	if s < 90: return "updated just now"
	if s < 5400: return "updated %d min ago" % (s / 60)
	if s < 129600: return "updated %d h ago" % (s / 3600)
	return "updated %d days ago" % (s / 86400)

static func _read_json(p: String, def: Variant) -> Variant:
	if not FileAccess.file_exists(p): return def
	var v = JSON.parse_string(FileAccess.get_file_as_string(p))
	return v if typeof(v) == typeof(def) else def

static func _write_json(p: String, v: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var tmp := p + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null: return
	f.store_string(JSON.stringify(v, "\t"))
	f.close()
	DirAccess.rename_absolute(tmp, p)
