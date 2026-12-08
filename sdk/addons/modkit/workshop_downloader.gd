class_name WorkshopDownloader
extends Node
## Workshop: downloads and installs packages, one at a time, in the order a plan gives
## (dependencies first). Each job:
##   1. downloads the package into <root>/downloads/<id>-<version>.part (progress, cancel, retry);
##   2. checks the file: its size and SHA-256 must be the index's, it must not be on the blocklist,
##      and the mod.json inside must be the listed id, version and type;
##   3. installs it with ModManager.import_mod, the same path as IMPORT (all of ModValidator's
##      package checks: paths, sizes, ZIP bombs, file kinds per mod type, scripts in resources);
##   4. code mods: trusts exactly this package when the player agreed to it before the download;
##   5. records it (WorkshopService.installed) and removes the download.
## A job that fails cancels the jobs after it that need it. Installs apply at the next start,
## as every other change to the player's mods.

signal job_changed(job: Job)
signal queue_finished

class Job:
	extends RefCounted
	var item: WorkshopItem
	var release: WorkshopItem.Release
	var trust := false         # the player accepted that this code mod runs its own code
	var state := "queued"      # queued, downloading, verifying, installing, done, failed, cancelled
	var received := 0
	var total := 0
	var error := ""
	var attempts := 0
	var message := ""          # the install's result
	var transfer: WorkshopNet.Transfer
	var needs: Array = []      # ids of earlier jobs this one depends on

	func fraction() -> float:
		return clampf(float(received) / float(total), 0.0, 1.0) if total > 0 else 0.0

	func finished() -> bool: return state in ["done", "failed", "cancelled"]

var service: WorkshopService
var jobs: Array[Job] = []
var _running: Job

## Queues the steps of a plan (WorkshopService.plan_install). `trust_code`: the player accepted the
## code warning for the code mods among them. Returns the new jobs.
func enqueue(plan: Dictionary, trust_code := false) -> Array[Job]:
	var made: Array[Job] = []
	var ids := []
	for step in plan.steps:
		var j := Job.new()
		j.item = step.item
		j.release = step.release
		j.trust = trust_code and j.item.runs_code()
		j.total = j.release.size
		j.needs = ids.duplicate()
		ids.append(j.item.id)
		for old in jobs.duplicate():   # a finished job of the same mod makes way
			if old.item.id == j.item.id and old.finished(): jobs.erase(old)
		jobs.append(j)
		made.append(j)
		job_changed.emit(j)
	_next.call_deferred()
	return made

func job_of(id: String) -> Job:
	for j in jobs:
		if j.item.id == id: return j
	return null

func busy() -> bool:
	return jobs.any(func(j: Job) -> bool: return not j.finished())

func cancel(j: Job) -> void:
	if j.finished(): return
	var t := j.transfer
	j.state = "cancelled"   # first: the transfer's finished signal resumes _run, which must see it
	if t: t.cancel()
	_finish(j, "cancelled", "cancelled")

## Starts a failed or cancelled job again (and the jobs that were waiting for it).
func retry(j: Job) -> void:
	if not j.state in ["failed", "cancelled"]: return
	j.state = "queued"
	j.error = ""
	j.received = 0
	job_changed.emit(j)
	for other in jobs:
		if j.item.id in other.needs and other.state == "cancelled":
			other.state = "queued"
			other.error = ""
			job_changed.emit(other)
	_next.call_deferred()

func clear_finished() -> void:
	jobs = jobs.filter(func(j: Job) -> bool: return not j.finished())

func _next() -> void:
	if _running != null: return
	var j: Job = null
	for c in jobs:
		if c.state == "queued":
			j = c
			break
	if j == null:
		queue_finished.emit()
		return
	_running = j
	await _run(j)
	_running = null
	_next()

func _run(j: Job) -> void:
	for dep in j.needs:
		var dj := job_of(dep)
		if dj and dj.state in ["failed", "cancelled"]:
			_finish(j, "cancelled", "needs %s, which was not installed" % dep)
			return
	j.attempts += 1
	var p := service.provider(j.item.provider_id)
	if p == null:
		_finish(j, "failed", "its source is gone")
		return
	var dir := service.root.path_join("downloads")
	DirAccess.make_dir_recursive_absolute(dir)
	var part := dir.path_join("%s-%s.part" % [j.item.id, j.release.version])
	DirAccess.remove_absolute(part)
	j.state = "downloading"
	job_changed.emit(j)
	j.transfer = service.net.download(j.release.url, part, j.release.size, p.download_hosts(service.index_of(j.item)), p.allow_local)
	j.transfer.progressed.connect(func(got: int, _total: int):
		j.received = got
		job_changed.emit(j))
	if j.transfer.state == "running" or j.transfer.state == "failed": await j.transfer.finished
	if j.state == "cancelled": return
	if j.transfer.state != "done":
		_finish(j, "failed", j.transfer.error)
		return
	j.state = "verifying"
	job_changed.emit(j)
	var pkg_path := dir.path_join("%s-%s.%s" % [j.item.id, j.release.version, j.release.format])
	DirAccess.remove_absolute(pkg_path)
	DirAccess.rename_absolute(part, pkg_path)   # the package reader goes by the extension
	var why := verify(pkg_path, j.item, j.release, service.blocklist())
	if why != "":
		DirAccess.remove_absolute(pkg_path)
		_finish(j, "failed", why)
		return
	j.state = "installing"
	job_changed.emit(j)
	var res: Dictionary = service.manager.import_mod(pkg_path)
	DirAccess.remove_absolute(pkg_path)
	if not res.get("ok", false):
		_finish(j, "failed", str(res.get("message", "the mod manager refused it")))
		return
	if j.trust: service.manager.trust_package(j.item.id, str(res.get("path", "")))
	service.record_install(j.item, j.release)
	j.message = str(res.get("message", ""))
	_finish(j, "done", "")

## Why a downloaded package must not be installed ("" when it may): size, SHA-256, blocklist, and
## the manifest inside against the listing (id, version, type).
static func verify(path: String, it: WorkshopItem, r: WorkshopItem.Release, block: Array) -> String:
	if not FileAccess.file_exists(path): return "the download is missing"
	var f := FileAccess.open(path, FileAccess.READ)
	var size := f.get_length() if f else -1
	f = null
	if size != r.size: return "the file has %d bytes; the Workshop lists %d" % [size, r.size]
	var sha := FileAccess.get_sha256(path)
	if sha != r.sha256: return "the file's SHA-256 does not match the Workshop's (damaged or changed on the server)"
	var why := WorkshopIndex.match_blocklist(block, it.id, r.version, sha)
	if why != "": return "blocked: " + why
	if path.get_extension().to_lower() != r.format: return "the package must be a .%s file" % r.format
	var pkg := ModPackage.open(path)
	var m := pkg.read_manifest() if pkg.error == "" else null
	pkg.close()
	if pkg.error != "": return pkg.error
	if m == null or not m.is_valid(): return "its mod.json is not valid"
	if m.id != it.id: return "the package is %s, not %s" % [m.id, it.id]
	if m.version != r.version: return "the package is version %s, not %s" % [m.version, r.version]
	if m.type != it.type: return "the package is a %s mod; the Workshop lists %s" % [m.type, it.type]
	return ""

func _finish(j: Job, state: String, error: String) -> void:
	j.state = state
	j.error = error
	j.transfer = null
	job_changed.emit(j)
	if state != "done":
		for other in jobs:
			if j.item.id in other.needs and not other.finished():
				other.state = "cancelled"
				other.error = "needs %s, which was not installed" % j.item.id
				job_changed.emit(other)
