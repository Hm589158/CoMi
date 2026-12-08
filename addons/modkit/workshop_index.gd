class_name WorkshopIndex
extends RefCounted
## Workshop: a registry's index.json, read and checked. The rules are those of the registry's JSON
## Schema (workshop/registry/schema/*.schema.json, the reference; the registry's CI validates every
## file against it). The game checks again here because the index comes from the network: a top-level
## problem refuses the whole index (the last good copy stays in use), a bad mod entry is left out with
## a warning, and a bad version entry is left out of its mod.
##
## Format (index.json, format 1):
##   {"format": 1, "registry": {...registry.json...}, "mods": [<mod entry>...], "blocklist": [<entry>...]}

const FORMAT := 1
const MAX_BYTES := 8388608        # 8 MB of JSON
const MAX_MODS := 5000
const MAX_VERSIONS := 200
const MAX_PACKAGE := 536870912    # ModValidator.max_package_bytes
const ID_RE := "^[a-z][a-z0-9_]{1,63}$"
const TAG_RE := "^[a-z0-9][a-z0-9-]{0,23}$"
const SHA_RE := "^[0-9a-f]{64}$"
const SEMVER_RE := "^(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?(\\+[0-9A-Za-z.-]+)?$"
const DATE_RE := "^[0-9]{4}-[0-9]{2}-[0-9]{2}$"
const URL_RE := "^https://[A-Za-z0-9.-]+(:[0-9]+)?/[^\\s]*$"
const REPO_RE := "^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"
const MOD_KEYS := ["$schema", "id", "name", "summary", "description", "authors", "license", "type", "tags", "homepage",
	"source", "icon", "screenshots", "versions"]
const VERSION_KEYS := ["version", "released", "game_version", "api_version", "url", "sha256", "size", "format",
	"dependencies", "optional_dependencies", "conflicts", "changelog", "review", "withdrawn"]
const BLOCK_KEYS := ["id", "versions", "sha256", "reason", "date"]

var registry := {}                    # registry.json: name, repository, branch, guide, report_template, download_hosts
var items: Array[WorkshopItem] = []
var blocklist: Array[Dictionary] = [] # {id, versions (range), sha256 (Array), reason, date}
var errors: PackedStringArray = []    # the index is refused
var warnings: PackedStringArray = []  # entries left out

static var _re := {}

func is_valid() -> bool: return errors.is_empty()

func item(id: String) -> WorkshopItem:
	for it in items:
		if it.id == id: return it
	return null

## Whether a package is on the blocklist: by id and version range, or by the exact file's sha256.
## Returns the reason ("" when it is not blocked).
func blocked_reason(id: String, version: String, sha256 := "") -> String:
	return WorkshopIndex.match_blocklist(blocklist, id, version, sha256)

static func match_blocklist(list: Array, id: String, version: String, sha256 := "") -> String:
	for b in list:
		if b.id != id: continue
		if sha256 != "" and sha256 in b.get("sha256", []): return str(b.reason)
		if ModSemVer.satisfies(version, str(b.versions)): return str(b.reason)
	return ""

## `allow_local`: a development source (WorkshopProvider.allow_local), whose links may be
## http://127.0.0.1, http://localhost or file:// (never accepted from a real source).
static func parse(text: String, provider_id := "", allow_local := false) -> WorkshopIndex:
	var ix := WorkshopIndex.new()
	if text.length() > MAX_BYTES:
		ix.errors.append("index larger than %d MB" % (MAX_BYTES / 1048576))
		return ix
	var j := JSON.new()
	if j.parse(text) != OK:
		ix.errors.append("index is not valid JSON (line %d: %s)" % [j.get_error_line(), j.get_error_message()])
		return ix
	return from_dict(j.data, provider_id, allow_local)

static func from_dict(d: Variant, provider_id := "", allow_local := false) -> WorkshopIndex:
	var ix := WorkshopIndex.new()
	if not d is Dictionary:
		ix.errors.append("index must be an object")
		return ix
	for k in d:
		if not k in ["format", "registry", "mods", "blocklist"]: ix.errors.append("index: unknown key %s" % k)
	if not (d.get("format") is float or d.get("format") is int) or int(d.get("format")) != FORMAT:
		ix.errors.append("index format %s (this game reads format %d)" % [str(d.get("format")), FORMAT])
	var reg = d.get("registry")
	var rerr := check_registry(reg)
	if rerr != "": ix.errors.append("registry: " + rerr)
	if not d.get("mods") is Array: ix.errors.append("index: mods must be a list")
	elif (d.mods as Array).size() > MAX_MODS: ix.errors.append("index: more than %d mods" % MAX_MODS)
	if not d.get("blocklist") is Array: ix.errors.append("index: blocklist must be a list")
	if not ix.errors.is_empty(): return ix
	ix.registry = reg
	for b in d.blocklist:
		var why := check_block(b)
		if why != "": ix.warnings.append("blocklist entry left out: " + why)
		else: ix.blocklist.append(b)
	var seen := {}
	for m in d.mods:
		var res := parse_mod(m, allow_local)
		for w in res.warnings: ix.warnings.append(w)
		var it: WorkshopItem = res.item
		if it == null: continue
		if seen.has(it.id):
			ix.warnings.append("%s is listed twice; the first entry is kept" % it.id)
			continue
		seen[it.id] = true
		it.provider_id = provider_id
		ix.items.append(it)
	return ix

static func check_registry(reg: Variant) -> String:
	if not reg is Dictionary: return "must be an object"
	for k in reg:
		if not k in ["$schema", "name", "description", "repository", "branch", "guide", "report_template", "download_hosts"]: return "unknown key %s" % k
	if not _str_ok(reg.get("name"), 1, 64): return "name: 1-64 characters"
	if not _match(REPO_RE, reg.get("repository")): return "repository: owner/name"
	if reg.has("description") and not _str_ok(reg.description, 0, 512): return "description: at most 512 characters"
	if reg.has("branch") and not _match("^[A-Za-z0-9_./-]{1,64}$", reg.branch): return "branch: bad name"
	if reg.has("guide") and not _match("^https://[^\\s]+$", reg.guide): return "guide: an https link"
	if reg.has("report_template") and not _match("^[A-Za-z0-9_.-]+\\.ya?ml$", reg.report_template): return "report_template: a .yml file name"
	if reg.has("download_hosts"):
		if not reg.download_hosts is Array or (reg.download_hosts as Array).size() > 16: return "download_hosts: a list of up to 16 hosts"
		for h in reg.download_hosts:
			if not _match("^[a-z0-9.-]+$", h): return "download_hosts: bad host %s" % str(h)
	return ""

static func check_block(b: Variant) -> String:
	if not b is Dictionary: return "not an object"
	for k in b:
		if not k in BLOCK_KEYS: return "unknown key %s" % k
	if not _match(ID_RE, b.get("id")): return "bad id %s" % str(b.get("id"))
	if not b.get("versions") is String or not ModSemVer.is_valid_range(b.versions): return "%s: bad version range" % b.id
	if not _str_ok(b.get("reason"), 1, 256): return "%s: a reason is required" % b.id
	if not _match(DATE_RE, b.get("date")): return "%s: date YYYY-MM-DD" % b.id
	if b.has("sha256"):
		if not b.sha256 is Array or (b.sha256 as Array).size() > 64: return "%s: sha256 must be a list" % b.id
		for s in b.sha256:
			if not _match(SHA_RE, s): return "%s: bad sha256" % b.id
	return ""

## One mod entry: {item: WorkshopItem or null, warnings}.
static func parse_mod(m: Variant, allow_local := false) -> Dictionary:
	var w: PackedStringArray = []
	if not m is Dictionary: return {"item": null, "warnings": ["a mod entry is not an object"]}
	var id = m.get("id")
	var label := str(id) if id is String else "?"
	var why := _mod_problem(m, allow_local)
	if why != "": return {"item": null, "warnings": ["%s left out: %s" % [label, why]]}
	var it := WorkshopItem.new()
	it.id = m.id
	it.name = m.name
	it.summary = m.summary
	it.description = m.get("description", "")
	it.authors = PackedStringArray(m.authors)
	it.license = m.get("license", "")
	it.type = m.type
	it.tags = PackedStringArray(m.get("tags", []))
	it.homepage = m.get("homepage", "")
	it.source = m.get("source", "")
	it.icon_url = m.get("icon", "")
	it.screenshots = PackedStringArray(m.get("screenshots", []))
	var seen := {}
	for v in m.versions:
		var vwhy := _version_problem(v, allow_local)
		if vwhy == "" and seen.has(v.version): vwhy = "listed twice"
		if vwhy != "":
			w.append("%s %s left out: %s" % [label, str(v.get("version", "?")) if v is Dictionary else "?", vwhy])
			continue
		seen[v.version] = true
		it.releases.append(_release(v))
	if it.releases.is_empty(): return {"item": null, "warnings": w + PackedStringArray(["%s left out: no usable version" % label])}
	it.releases.sort_custom(func(a: WorkshopItem.Release, b: WorkshopItem.Release) -> bool: return ModSemVer.compare_text(a.version, b.version) > 0)
	return {"item": it, "warnings": w}

static func _mod_problem(m: Dictionary, local := false) -> String:
	for k in m:
		if not k in MOD_KEYS: return "unknown key %s" % k
	if not _match(ID_RE, m.get("id")): return "id: lowercase letters, digits and _ (2-64, starting with a letter)"
	if not _str_ok(m.get("name"), 1, 64): return "name: 1-64 characters"
	if not _str_ok(m.get("summary"), 1, 160): return "summary: 1-160 characters"
	if m.has("description") and not _str_ok(m.description, 0, 4096): return "description: at most 4096 characters"
	if m.has("license") and not _str_ok(m.license, 0, 64): return "license: at most 64 characters"
	if not m.get("type") in WorkshopItem.TYPES: return "type: one of " + ", ".join(WorkshopItem.TYPES)
	if not m.get("authors") is Array or (m.authors as Array).is_empty() or (m.authors as Array).size() > 16: return "authors: 1-16 names"
	for a in m.authors:
		if not _str_ok(a, 1, 64): return "authors: names of 1-64 characters"
	if m.has("tags"):
		if not m.tags is Array or (m.tags as Array).size() > 12: return "tags: up to 12"
		var seen := {}
		for t in m.tags:
			if not _match(TAG_RE, t) or seen.has(t): return "tags: lowercase words with - (no repeats)"
			seen[t] = true
	for k in ["homepage", "source", "icon"]:
		if m.has(k) and not _url_ok(m[k], local): return "%s: an https link" % k
	if m.has("screenshots"):
		if not m.screenshots is Array or (m.screenshots as Array).size() > 8: return "screenshots: up to 8 links"
		for s in m.screenshots:
			if not _url_ok(s, local): return "screenshots: https links"
	if not m.get("versions") is Array or (m.versions as Array).is_empty() or (m.versions as Array).size() > MAX_VERSIONS: return "versions: 1-%d entries" % MAX_VERSIONS
	return ""

static func _version_problem(v: Variant, local := false) -> String:
	if not v is Dictionary: return "not an object"
	for k in v:
		if not k in VERSION_KEYS: return "unknown key %s" % k
	if not _match(SEMVER_RE, v.get("version")) or (v.version as String).length() > 64: return "version: MAJOR.MINOR.PATCH (a semantic version)"
	if not _match(DATE_RE, v.get("released")): return "released: YYYY-MM-DD"
	for k in ["game_version", "api_version"]:
		if not v.get(k) is String or not _str_ok(v[k], 1, 64) or not ModSemVer.is_valid_range(v[k]): return "%s: a version range" % k
	if not _url_ok(v.get("url"), local): return "url: an https link"
	if not _match(SHA_RE, v.get("sha256")): return "sha256: 64 lowercase hex digits"
	var size = v.get("size")
	if not (size is float or size is int) or float(size) != floorf(float(size)) or int(size) < 1 or int(size) > MAX_PACKAGE: return "size: bytes, 1 to %d" % MAX_PACKAGE
	if not v.get("format") in ["zip", "pck"]: return "format: zip or pck"
	for k in ["dependencies", "optional_dependencies", "conflicts"]:
		if not v.has(k): continue
		if not v[k] is Dictionary or (v[k] as Dictionary).size() > 32: return "%s: an object of up to 32 ids" % k
		for dep in v[k]:
			if not _match(ID_RE, dep): return "%s: bad id %s" % [k, dep]
			if not v[k][dep] is String or not _str_ok(v[k][dep], 1, 64) or not ModSemVer.is_valid_range(v[k][dep]): return "%s: bad range for %s" % [k, dep]
	if v.has("changelog") and not _str_ok(v.changelog, 0, 4096): return "changelog: at most 4096 characters"
	if v.has("withdrawn") and not _str_ok(v.withdrawn, 1, 256): return "withdrawn: a reason of 1-256 characters"
	if v.has("review"):
		var r = v.review
		if not r is Dictionary: return "review: an object"
		for k in r:
			if not k in ["status", "by", "date", "notes"]: return "review: unknown key %s" % k
		if not r.get("status") in ["unreviewed", "reviewed", "rejected"]: return "review.status: unreviewed, reviewed or rejected"
		if r.has("by") and not _str_ok(r.by, 0, 64): return "review.by: at most 64 characters"
		if r.has("date") and not _match(DATE_RE, r.date): return "review.date: YYYY-MM-DD"
		if r.has("notes") and not _str_ok(r.notes, 0, 1024): return "review.notes: at most 1024 characters"
	return ""

static func _release(v: Dictionary) -> WorkshopItem.Release:
	var r := WorkshopItem.Release.new()
	r.version = v.version
	r.released = v.released
	r.game_version = v.game_version
	r.api_version = v.api_version
	r.url = v.url
	r.sha256 = v.sha256
	r.size = int(v.size)
	r.format = v.format
	r.dependencies = v.get("dependencies", {}).duplicate()
	r.optional_dependencies = v.get("optional_dependencies", {}).duplicate()
	r.conflicts = v.get("conflicts", {}).duplicate()
	r.changelog = v.get("changelog", "")
	r.withdrawn = v.get("withdrawn", "")
	var rev: Dictionary = v.get("review", {})
	r.review_status = rev.get("status", "unreviewed")
	r.review_by = rev.get("by", "")
	r.review_date = rev.get("date", "")
	r.review_notes = rev.get("notes", "")
	return r

static func _str_ok(s: Variant, lo: int, hi: int) -> bool:
	return s is String and (s as String).length() >= lo and (s as String).length() <= hi

static func _url_ok(s: Variant, local := false) -> bool:
	if not s is String or (s as String).length() > 512: return false
	if local and _match("^(http://(127\\.0\\.0\\.1|localhost)(:[0-9]+)?/|file://)[^\\s]*$", s): return true
	return _match(URL_RE, s)

static func _match(pattern: String, s: Variant) -> bool:
	if not s is String: return false
	if not _re.has(pattern): _re[pattern] = RegEx.create_from_string(pattern)
	return (_re[pattern] as RegEx).search(s) != null
