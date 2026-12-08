extends SceneTree
## Workshop (addons/modkit/workshop_*.gd) end to end, with no internet: a registry served by
## WorkshopDevServer on 127.0.0.1, a ModManager on a temporary mods folder, and the WorkshopService.
## Covers: the index (parse, refusals, local links only from development sources), refresh with
## ETag / 304, the offline cache, a refused new index, search / filters / sort, statuses, install
## plans (dependencies, conflicts, blocklist, compatibility, missing), downloads (progress, cancel,
## retry, failure cancels dependents), integrity (size, SHA-256, manifest against the listing, path
## traversal and ZIP bombs refused by the install), code-mod trust, update / backups / rollback,
## uninstall, the blocklist at boot, favourites, images, links (report / publish), the publisher,
## and URL rules.
##   godot --headless --path . --script tools/workshop_test.gd

const TMP := "user://workshop_test"
const REG := TMP + "/reg"
const MODS := TMP + "/mods"
const WS := TMP + "/ws"

var failures := 0
var srv: WorkshopDevServer
var mgr: ModManager
var ws: WorkshopService
var weapons := {"weapon_001": {"Name": "Pistol", "Damage": "10"}}

func check(ok: bool, what: String) -> void:
	if ok: print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)

func _init() -> void:
	await process_frame
	_rm(TMP)
	DirAccess.make_dir_recursive_absolute(REG + "/packages")
	srv = WorkshopDevServer.new()
	srv.root = REG
	root.add_child(srv)
	check(srv.start() > 0, "dev server listens on 127.0.0.1")
	_build_registry()
	url_rules()
	index_rules()
	await _boot()
	await listing()
	plans()
	await installs()
	await integrity()
	await trust()
	await retry_and_cancel()
	await rollback()
	await offline_and_refused()
	await blocklist_at_boot()
	await extras()
	publisher()
	if ws: ws.queue_free()
	if mgr: mgr.queue_free()
	srv.stop()
	await process_frame
	_rm(TMP)
	print("WORKSHOP TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

# ---------------------------------------------------------------- the registry
var entries := []

func _manifest(id: String, version: String, type := "data", extra := {}) -> String:
	var d := {"manifest_version": 1, "id": id, "name": id.capitalize(), "version": version, "type": type,
		"game_version": ">=0.19", "api_version": "^1"}
	d.merge(extra, true)
	return JSON.stringify(d)

## A package in the registry's packages/ and its listed version.
func _pkg(id: String, version: String, files: Dictionary, extra := {}) -> Dictionary:
	var name := "%s-%s.zip" % [id, version]
	var path := REG + "/packages/" + name
	var z := ZIPPacker.new()
	z.open(path)
	for f in files:
		z.start_file(f)
		z.write_file(files[f].to_utf8_buffer() if files[f] is String else files[f])
		z.close_file()
	z.close()
	var v := {"version": version, "released": "2026-12-0%d" % (1 + entries.size() % 8), "game_version": ">=0.19", "api_version": "^1",
		"url": srv.url("packages/" + name), "sha256": FileAccess.get_sha256(path), "size": FileAccess.get_file_as_bytes(path).size(), "format": "zip"}
	v.merge(extra, true)
	return v

func _data(id: String, version: String, rifle_dmg: String, mextra := {}, vextra := {}) -> Dictionary:
	var files := {"mod.json": _manifest(id, version, "data", mextra.merged({"data": ["w.json"]})),
		"w.json": JSON.stringify({"registry": "weapons", "entries": {"rifle": {"Name": "Rifle " + version, "Damage": rifle_dmg}}})}
	return _pkg(id, version, files, vextra)

func _entry(id: String, type: String, versions: Array, extra := {}) -> void:
	var e := {"id": id, "name": id.capitalize(), "summary": "Test mod %s." % id, "authors": ["tester"], "type": type, "versions": versions}
	e.merge(extra, true)
	entries.append(e)

func _build_registry() -> void:
	_entry("alpha", "data", [_data("alpha", "1.1.0", "30", {}, {"changelog": "More damage."}), _data("alpha", "1.0.0", "20")], {"tags": ["weapons"]})
	_entry("beta", "data", [_data("beta", "1.0.0", "5", {"dependencies": {"alpha": "^1"}}, {"dependencies": {"alpha": "^1"}})], {"tags": ["weapons", "addon"]})
	_entry("coder", "script", [_pkg("coder", "1.0.0", {"mod.json": _manifest("coder", "1.0.0", "script", {"entry": "main.gd"}),
		"main.gd": "extends RefCounted\nfunc _mod_init(c):\n\tpass\n"})], {"tags": ["ui"]})
	var bad := _data("badsha", "1.0.0", "1")
	bad.sha256 = "0".repeat(64)
	_entry("badsha", "data", [bad])
	var liar := _pkg("liar", "1.0.0", {"mod.json": _manifest("liar", "2.0.0")})
	_entry("liar", "data", [liar])
	_entry("sneaky", "data", [_pkg("sneaky", "1.0.0", {"mod.json": _manifest("sneaky", "1.0.0"), "../escape.txt": "out"})])
	_entry("bomb", "data", [_pkg("bomb", "1.0.0", {"mod.json": _manifest("bomb", "1.0.0"), "zeros.txt": "0".repeat(3 * 1048576)})])
	_entry("smuggler", "data", [_pkg("smuggler", "1.0.0", {"mod.json": _manifest("smuggler", "1.0.0"), "evil.gd": "extends Node"})])
	_entry("banned", "data", [_data("banned", "1.0.0", "99")])
	_entry("clash", "data", [_data("clash", "1.0.0", "1", {"conflicts": {"alpha": "*"}}, {"conflicts": {"alpha": "*"}})])
	_entry("future", "data", [_data("future", "1.0.0", "1", {"game_version": ">=9"}, {"game_version": ">=9"})])
	_entry("lonely", "data", [_data("lonely", "1.0.0", "1", {"dependencies": {"ghost": "^1"}}, {"dependencies": {"ghost": "^1"}})])
	_entry("gone", "data", [_data("gone", "1.0.0", "1", {}, {"withdrawn": "broke saves"})])
	_entry("epsilon", "data", [_data("epsilon", "1.0.0", "2")])
	_entry("delta", "data", [_data("delta", "1.0.0", "3", {"dependencies": {"epsilon": "^1"}}, {"dependencies": {"epsilon": "^1"}})])
	var noise := PackedByteArray()
	for i in 300000: noise.append(randi() % 256)
	_entry("heavy", "content", [_pkg("heavy", "1.0.0", {"mod.json": _manifest("heavy", "1.0.0", "content"), "noise.bin": noise})])
	# an icon
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	img.fill(Color.ORANGE)
	img.save_png(REG + "/icon.png")
	(entries[0] as Dictionary).icon = srv.url("icon.png")
	_write_index([{"id": "banned", "versions": "*", "reason": "steals saves", "date": "2026-12-01"}])

func _write_index(block: Array) -> void:
	var ix := {"format": 1, "registry": {"name": "Test registry", "repository": "someone/test-registry", "branch": "main",
		"report_template": "report-mod.yml"}, "mods": entries, "blocklist": block}
	var f := FileAccess.open(REG + "/index.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(ix))
	f.close()

# ---------------------------------------------------------------- rules without a network
func url_rules() -> void:
	var U := WorkshopNet
	check(U.url_problem("https://raw.githubusercontent.com/a/b/main/x.zip", PackedStringArray()) == "", "url: a GitHub https link is allowed")
	check(U.url_problem("http://raw.githubusercontent.com/x", PackedStringArray()) != "", "url: plain http refused")
	check(U.url_problem("https://evil.example/x.zip", PackedStringArray()) != "", "url: a host outside the allowlist refused")
	check(U.url_problem("https://user@raw.githubusercontent.com/x", PackedStringArray()) != "", "url: links with a user name refused")
	check(U.url_problem("file:///etc/passwd", PackedStringArray()) != "", "url: file:// refused from a real source")
	check(U.url_problem("http://127.0.0.1:9/x", PackedStringArray()) != "" and U.url_problem("http://127.0.0.1:9/x", PackedStringArray(), true) == "", "url: 127.0.0.1 only for development sources")
	check(U.url_problem("ftp://raw.githubusercontent.com/x", PackedStringArray()) != "", "url: other schemes refused")

func index_rules() -> void:
	var text := FileAccess.get_file_as_string(REG + "/index.json")
	var real := WorkshopIndex.parse(text, "x")
	check(real.is_valid() and real.items.is_empty() and not real.warnings.is_empty(), "index: a real source drops versions with local links (%d warnings)" % real.warnings.size())
	var dev := WorkshopIndex.parse(text, "x", true)
	check(dev.is_valid() and dev.items.size() == entries.size(), "index: a development source reads them (%d mods)" % dev.items.size())
	check(not WorkshopIndex.parse("{oops").is_valid() and not WorkshopIndex.parse("[]").is_valid(), "index: not JSON / not an object refused")
	check(not WorkshopIndex.parse(JSON.stringify({"format": 2, "registry": {}, "mods": [], "blocklist": []})).is_valid(), "index: another format refused")
	var odd := WorkshopIndex.from_dict({"format": 1, "registry": {"name": "r", "repository": "a/b"}, "blocklist": [],
		"mods": [{"id": "x1", "name": "X", "summary": "s", "authors": ["a"], "type": "data", "downloads": 9000, "versions": []},
			{"id": "Bad Id", "name": "X", "summary": "s", "authors": ["a"], "type": "data", "versions": []}]})
	check(odd.is_valid() and odd.items.is_empty() and odd.warnings.size() == 2, "index: a bad mod entry is left out, the rest kept (unknown keys such as invented download counts refused)")
	var it: WorkshopItem = dev.item("alpha")
	check(it.releases[0].version == "1.1.0" and it.latest_compatible("0.19.0", "1.0.0").version == "1.1.0" and it.best_in_range("<1.1", "0.19.0", "1.0.0").version == "1.0.0", "index: versions newest first, best in a range")

# ---------------------------------------------------------------- service
func _boot(block := []) -> void:
	if ws:
		ws.queue_free()
		ws = null
	if mgr:
		mgr.queue_free()
		await process_frame
	mgr = ModManager.new()
	mgr.setup({"game_id": "comi", "game_version": "0.19.0", "api_version": "1.0.0", "builtin_dir": TMP + "/none", "user_dir": MODS, "data_dir": TMP + "/mdata"})
	mgr.use_sentinel = false
	mgr.blocklist = block
	mgr.add_registry(ModContentRegistry.new("weapons", weapons, "comi"))
	root.add_child(mgr)
	mgr.boot(PackedStringArray())
	ws = _service()
	await process_frame

func _service() -> WorkshopService:
	var s := WorkshopService.new()
	s.setup(mgr, [{"kind": "url", "url": srv.url("index.json"), "id": "dev", "title": "Dev", "local": true}], WS)
	root.add_child(s)
	return s

func listing() -> void:
	check(ws.items().is_empty() and ws.status_line().contains("not reached yet"), "service: nothing listed before the first refresh, and it says so (%s)" % ws.status_line())
	await ws.refresh()
	check(ws.items().size() == entries.size() and ws.status_line().contains("%d mods" % entries.size()) and not ws.meta.dev.offline, "service: refresh lists every mod (%s)" % ws.status_line())
	srv.requests.clear()
	await ws.refresh()
	check("GET /index.json 304" in srv.requests, "service: a second refresh asks with the ETag and gets 304 (%s)" % str(srv.requests))
	check(ws.items().size() == entries.size(), "service: 304 keeps the list")
	var q := WorkshopQuery.new()
	q.text = "test mod alpha"
	check(_ids(ws.query(q)) == ["alpha"], "query: words match name / summary (%s)" % str(_ids(ws.query(q))))
	q = WorkshopQuery.new()
	q.tag = "addon"
	check(_ids(ws.query(q)) == ["beta"], "query: by tag")
	q = WorkshopQuery.new()
	q.type = "code"
	check(_ids(ws.query(q)) == ["coder"], "query: mods that run code")
	q = WorkshopQuery.new()
	q.compatible_only = true
	check(not "future" in _ids(ws.query(q)) and "alpha" in _ids(ws.query(q)), "query: compatible only hides a mod for another game version")
	q = WorkshopQuery.new()
	q.sort = "name"
	var names := ws.query(q).map(func(it: WorkshopItem) -> String: return it.name)
	var sorted := names.duplicate()
	sorted.sort()
	check(names == sorted, "query: sort by name")
	q.sort = "size"
	var sizes := ws.query(q).map(func(it: WorkshopItem) -> int: return it.latest().size if it.latest() else 0)
	check(sizes[0] <= sizes[sizes.size() - 1], "query: sort by size, smallest download first")
	check("weapons" in WorkshopQuery.all_tags(ws.items()), "query: the tags of the list")
	check(ws.status(ws.item("alpha")) == "not_installed" and ws.status(ws.item("future")) == "incompatible" and ws.status(ws.item("banned")) == "blocked" and ws.status(ws.item("gone")) == "withdrawn",
		"status: not installed / incompatible / blocked / withdrawn (%s %s %s %s)" % [ws.status(ws.item("alpha")), ws.status(ws.item("future")), ws.status(ws.item("banned")), ws.status(ws.item("gone"))])

func _ids(list: Array) -> Array:
	return list.map(func(it: WorkshopItem) -> String: return it.id)

func plans() -> void:
	var p := ws.plan_install("beta")
	check(p.ok and _steps(p) == ["alpha 1.1.0", "beta 1.0.0"], "plan: dependencies first, newest that fits (%s)" % str(_steps(p)))
	check(p.bytes > 0 and p.code.is_empty(), "plan: size and no code")
	check(ws.plan_install("coder").code == ["coder"], "plan: names the mods that run code")
	_problem(ws.plan_install("banned"), "blocked", "plan: a blocked mod is refused")
	_problem(ws.plan_install("future"), "no version", "plan: no compatible version")
	_problem(ws.plan_install("future", "1.0.0"), "needs game", "plan: an explicit incompatible version says why")
	_problem(ws.plan_install("lonely"), "not in the Workshop", "plan: a missing dependency")
	_problem(ws.plan_install("gone", "1.0.0"), "withdrawn", "plan: a withdrawn version")
	_problem(ws.plan_install("nothing"), "not in the Workshop list", "plan: an unknown id")
	_problem(ws.plan_install("alpha", "9.9.9"), "not listed", "plan: an unknown version")

func _steps(p: Dictionary) -> Array:
	return p.steps.map(func(s: Dictionary) -> String: return "%s %s" % [(s.item as WorkshopItem).id, (s.release as WorkshopItem.Release).version])

func _problem(p: Dictionary, frag: String, what: String) -> void:
	check(not p.ok and "\n".join(p.problems).contains(frag), "%s (%s)" % [what, "; ".join(p.problems)])

func _run(plan: Dictionary, trust_code := false) -> Array:
	var jobs := ws.downloader.enqueue(plan, trust_code)
	var frames := 0
	while ws.downloader.busy() and frames < 1200:
		await process_frame
		frames += 1
	return jobs

func installs() -> void:
	var progress := []
	var on_job := func(j: WorkshopDownloader.Job): progress.append("%s:%s:%d" % [j.item.id, j.state, j.received])
	ws.downloader.job_changed.connect(on_job)
	var jobs := await _run(ws.plan_install("alpha", "1.0.0"))
	ws.downloader.job_changed.disconnect(on_job)
	var j: WorkshopDownloader.Job = jobs[0]
	check(j.state == "done", "install: alpha 1.0.0 done (%s %s)" % [j.state, j.error])
	check(progress.any(func(s: String) -> bool: return s.contains(":downloading:")) and progress.any(func(s: String) -> bool: return s.contains(":verifying:")) and progress.any(func(s: String) -> bool: return s.contains(":installing:")),
		"install: the job reports downloading, verifying, installing")
	check(DirAccess.dir_exists_absolute(MODS + "/alpha") and mgr.config.is_enabled("alpha", false) and mgr.restart_required, "install: through the mod manager (folder, on, restart asked)")
	check(DirAccess.get_files_at(WS + "/downloads").is_empty(), "install: the download is removed")
	check(str(ws.installed.alpha.sha256) == ws.item("alpha").release("1.0.0").sha256 and FileAccess.file_exists(WS + "/installed.json"), "install: recorded with its SHA-256")
	check(ws.status(ws.item("alpha")) == "update" and ws.updates() == ["alpha"], "status: 1.1.0 is an update (%s)" % ws.status(ws.item("alpha")))
	check(ws.installed_ids() == ["alpha"], "status: installed list")
	var p := ws.plan_install("beta")
	check(_steps(p) == ["beta 1.0.0"], "plan: an installed dependency that fits is not fetched again (%s)" % str(_steps(p)))
	_problem(ws.plan_install("clash"), "conflicts", "plan: conflicts with an installed mod")
	jobs = await _run(p)
	check((jobs[0] as WorkshopDownloader.Job).state == "done" and DirAccess.dir_exists_absolute(MODS + "/beta"), "install: beta with its dependency in place")

func integrity() -> void:
	var cases := {"badsha": "SHA-256", "liar": "version 2.0.0", "sneaky": "", "bomb": "", "smuggler": ""}
	for id in cases:
		var jobs := await _run(ws.plan_install(id))
		var j: WorkshopDownloader.Job = jobs[0]
		var frag: String = cases[id]
		check(j.state == "failed" and (frag == "" or j.error.contains(frag)) and not DirAccess.dir_exists_absolute(MODS + "/" + id) and not FileAccess.file_exists(MODS + "/%s.zip" % id),
			"integrity: %s refused, nothing installed (%s)" % [id, j.error.replace("\n", " ")])
	check(DirAccess.get_files_at(WS + "/downloads").is_empty(), "integrity: refused downloads are removed")
	check(not FileAccess.file_exists(TMP + "/escape.txt") and not FileAccess.file_exists(MODS + "/escape.txt"), "integrity: nothing written outside the mods folder")
	var it := ws.item("alpha")
	check(WorkshopDownloader.verify(REG + "/packages/alpha-1.0.0.zip", it, it.release("1.1.0"), []) != "", "verify: a package is checked against its own listing")
	check(WorkshopDownloader.verify(REG + "/packages/banned-1.0.0.zip", ws.item("banned"), ws.item("banned").releases[0], ws.blocklist()).contains("blocked"), "verify: the blocklist is checked again on the file")

func trust() -> void:
	var jobs := await _run(ws.plan_install("coder"), false)
	check((jobs[0] as WorkshopDownloader.Job).state == "done" and not mgr.config.trust.has("coder"), "trust: a code mod installed without agreement is not trusted")
	jobs = await _run(ws.plan_install("coder"), true)
	var pkg := ModPackage.open(MODS + "/coder")
	check((jobs[0] as WorkshopDownloader.Job).state == "done" and str(mgr.config.trust.get("coder", "")) == pkg.content_hash(), "trust: after the warning, exactly this package is trusted")
	pkg.close()
	jobs = await _run(ws.plan_install("alpha"), true)
	check(not mgr.config.trust.has("alpha"), "trust: data mods are never marked trusted")

func retry_and_cancel() -> void:
	srv.fail_next["packages/epsilon-1.0.0.zip"] = 1
	var jobs := await _run(ws.plan_install("delta"))
	var e: WorkshopDownloader.Job = jobs[0]
	var d: WorkshopDownloader.Job = jobs[1]
	check(e.state == "failed" and e.error.contains("503") and d.state == "cancelled" and d.error.contains("epsilon"), "download: a failure cancels what needs it (%s / %s)" % [e.error, d.error])
	ws.downloader.retry(e)
	var frames := 0
	while ws.downloader.busy() and frames < 1200:
		await process_frame
		frames += 1
	check(e.state == "done" and d.state == "done" and e.attempts == 2, "download: RETRY installs it and the mod waiting for it (%s %s)" % [e.state, d.state])
	srv.throttle = 2048
	jobs = ws.downloader.enqueue(ws.plan_install("heavy"))
	var h: WorkshopDownloader.Job = jobs[0]
	frames = 0
	while h.received < 20000 and frames < 2000:
		await process_frame
		frames += 1
	var mid := h.fraction()
	check(h.state == "downloading" and mid > 0.0 and mid < 1.0, "download: progress while it runs (%.2f)" % mid)
	ws.downloader.cancel(h)
	await process_frame
	check(h.state == "cancelled" and not FileAccess.file_exists(WS + "/downloads/heavy-1.0.0.part") and not FileAccess.file_exists(MODS + "/heavy.zip") and not DirAccess.dir_exists_absolute(MODS + "/heavy"), "download: CANCEL stops it and removes the partial file")
	srv.throttle = 0
	ws.downloader.retry(h)
	frames = 0
	while ws.downloader.busy() and frames < 1200:
		await process_frame
		frames += 1
	check(h.state == "done", "download: a cancelled download can be started again (%s %s)" % [h.state, h.error])

func rollback() -> void:
	# alpha is at 1.1.0 (trust() updated it); 1.0.0 was kept
	var b := ws.backups("alpha")
	check(not b.is_empty() and b[0].version == "1.0.0", "update: the earlier version is kept (%s)" % str(b.map(func(x): return x.version)))
	var res := ws.restore_backup("alpha", b[0].path)
	check(res.ok and ws.have_version("alpha") == "1.0.0" and ws.status(ws.item("alpha")) == "update", "rollback: the kept 1.0.0 is back, 1.1.0 offered again (%s)" % str(res.get("message", "")))
	check(ws.backups("alpha").any(func(x): return x.version == "1.1.0"), "rollback: 1.1.0 kept in its turn")
	var jobs := await _run(ws.plan_install("alpha", "1.0.0"))
	check((jobs[0] as WorkshopDownloader.Job).state == "done", "rollback: an older listed version can be installed from the Workshop too")
	check(ws.uninstall("beta") and ws.status(ws.item("beta")) == "not_installed" and not ws.installed.has("beta"), "uninstall: removed (applies at the next start)")
	check(DirAccess.get_directories_at(MODS + "/.trash").size() + DirAccess.get_files_at(MODS + "/.trash").size() > 0, "uninstall: to the mod manager's trash, not deleted")
	# the next start sees what was installed
	await _boot()
	await ws.refresh()
	check(mgr.registry.get_entry("alpha") != null and mgr.registry.get_entry("alpha").version() == "1.0.0" and mgr.registry.get_entry("beta") == null, "restart: the mod manager finds the installed versions")
	check(weapons.has("alpha:rifle") and weapons["alpha:rifle"].Damage == "20", "restart: the Workshop mod's data is in the game")

func offline_and_refused() -> void:
	var before := ws.items().size()
	srv.override["index.json"] = "{\"format\": 1, \"mods\": 3}".to_utf8_buffer()
	await ws.refresh()
	check(ws.items().size() == before and ws.status_line().contains("refused"), "refresh: a bad new index is refused, the last good one kept (%s)" % ws.status_line())
	srv.override.erase("index.json")
	srv.stop()
	ws.net.timeout = 3.0
	var s2 := _service()
	check(s2.items().size() == before and s2.status_line().contains("offline copy"), "offline: the cached list is there at start (%s)" % s2.status_line())
	s2.net.timeout = 3.0
	await s2.refresh()
	check(s2.items().size() == before and s2.meta.dev.error != "", "offline: a failed refresh keeps the list and says why (%s)" % s2.meta.dev.error)
	s2.queue_free()
	srv.start(srv.port)

func blocklist_at_boot() -> void:
	# a mod the player installed by hand, later blocked by the moderators
	_write(MODS + "/banned/mod.json", _manifest("banned", "1.0.0"))
	var bl := WorkshopService.blocklist_for_boot(WS)
	check(bl.any(func(b): return b.id == "banned"), "blocklist: read from the cached index for the next start")
	await _boot(bl)
	var e := mgr.registry.get_entry("banned")
	check(e != null and e.state == ModEntry.State.INVALID and "\n".join(e.errors).contains("steals saves"), "blocklist: a blocked mod is switched off at start, with the reason")
	check(DirAccess.dir_exists_absolute(MODS + "/banned"), "blocklist: its files are not deleted")
	DirAccess.remove_absolute(MODS + "/banned/mod.json")
	DirAccess.remove_absolute(MODS + "/banned")

func extras() -> void:
	await ws.refresh()
	ws.set_favorite("coder", true)
	var s2 := _service()
	check(s2.is_favorite("coder") and not s2.is_favorite("alpha"), "favourites: kept on disk")
	s2.queue_free()
	var it := ws.item("alpha")
	var tex := await ws.image(it.icon_url, it)
	check(tex != null and tex.get_width() == 8, "images: an icon is downloaded and cached")
	check(FileAccess.file_exists(WS + "/cache/img/" + it.icon_url.sha256_text().substr(0, 32) + ".png"), "images: kept in the cache")
	check(await ws.image(srv.url("index.json"), it) == null, "images: only image files")
	var gh := WorkshopProvider.from_config({"kind": "github", "repository": "owner/registry", "branch": "main"})
	var ix := ws.index_of(it)
	var rep := gh.report_url(ix, it, "1.0.0", "Crashes or breaks the game")
	check(rep.begins_with("https://github.com/someone/test-registry/issues/new?template=report-mod.yml") and rep.contains("mod-id=alpha") and rep.contains("mod-version=1.0.0"), "links: REPORT opens the registry's issue form, filled in")
	check(gh.publish_url(null) == "https://github.com/owner/registry#publishing-a-mod" and (gh as WorkshopRegistryProvider).index_url == "https://raw.githubusercontent.com/owner/registry/main/index.json", "links: the GitHub source's index and guide")
	check(WorkshopProvider.from_config({"kind": "github", "repository": "../x"}) == null and WorkshopProvider.from_config({"kind": "url", "url": "http://example.com/i.json"}) == null and WorkshopProvider.from_config({"kind": "magic"}) == null, "sources: bad source configs refused")

func publisher() -> void:
	var r := WorkshopPublisher.release_entry(REG + "/packages/alpha-1.1.0.zip", "https://github.com/me/alpha/releases/download/v1.1.0/alpha-1.1.0.zip", "2026-12-08", "notes")
	check(r.ok and r.release.sha256 == FileAccess.get_sha256(REG + "/packages/alpha-1.1.0.zip") and r.release.version == "1.1.0", "publisher: the release comes from the package (%s)" % "; ".join(r.errors))
	var m: ModManifest = r.manifest
	var first := WorkshopPublisher.merge_entry({}, m, r.release, {"summary": "Alpha."})
	check(first.ok and first.entry.versions.size() == 1, "publisher: a first entry")
	var again := WorkshopPublisher.merge_entry(first.entry, m, r.release)
	check(not again.ok and "\n".join(again.errors).contains("already published"), "publisher: a version is never published twice")
	var other: Dictionary = r.release.duplicate()
	other.sha256 = "1".repeat(64)
	check(not WorkshopPublisher.merge_entry(first.entry, m, other).ok, "publisher: a different file under the same version refused")
	var typed: Dictionary = first.entry.duplicate(true)
	typed.type = "script"
	check(not WorkshopPublisher.merge_entry(typed, m, r.release).ok, "publisher: a type change is a new mod")
	check(not WorkshopPublisher.release_entry(REG + "/packages/alpha-1.1.0.zip", "http://x.com/a.zip", "2026-12-08").ok, "publisher: the link must be https and end in the package's format")
	var older := WorkshopPublisher.release_entry(REG + "/packages/alpha-1.0.0.zip", "https://github.com/me/alpha/releases/download/v1.0.0/alpha-1.0.0.zip", "2026-12-01")
	var both := WorkshopPublisher.merge_entry(first.entry, older.manifest, older.release)
	check(both.ok and both.entry.versions[0].version == "1.1.0" and both.entry.versions[1].version == "1.0.0", "publisher: versions kept newest first")
	check(WorkshopIndex.parse_mod(JSON.parse_string(WorkshopPublisher.entry_text(both.entry))).item != null, "publisher: the written entry reads back")

# ---------------------------------------------------------------- files
func _write(p: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _rm(p: String) -> void:
	var d := DirAccess.open(p)
	if d == null: return
	d.include_hidden = true
	for f in d.get_files(): d.remove(f)
	for s in d.get_directories(): _rm(p.path_join(s))
	DirAccess.remove_absolute(p)
