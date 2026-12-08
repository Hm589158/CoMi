class_name WorkshopRegistryProvider
extends WorkshopProvider
## Workshop source: a community registry kept in a Git repository (workshop/registry/ in the game's
## repository is its template). Authors publish and update mods with pull requests to it; its CI
## checks every entry and package; it builds index.json, which this provider reads over HTTPS:
##   github:  https://raw.githubusercontent.com/<owner>/<repo>/<branch>/<path>
##   url:     any https link to an index.json (a mirror, GitHub Pages), or a local one for development
## Reports open a pre-filled issue form in the registry's repository (the player needs a GitHub
## account; the game sends nothing itself). Publishing opens the registry's guide.

var index_url := ""
var repository := ""      # owner/name on GitHub ("" when unknown: no publish / report links)
var branch := "main"

func configure(c: Dictionary) -> bool:
	allow_local = bool(c.get("local", false))
	if str(c.get("kind")) == "github":
		repository = str(c.get("repository", ""))
		branch = str(c.get("branch", "main"))
		if not RegEx.create_from_string(WorkshopIndex.REPO_RE).search(repository) or branch.contains(".."): return false
		if repository.get_slice("/", 0) in [".", ".."] or repository.get_slice("/", 1) in [".", ".."]: return false
		index_url = "https://raw.githubusercontent.com/%s/%s/%s" % [repository, branch, str(c.get("path", "index.json")).trim_prefix("/")]
	else:
		index_url = str(c.get("url", ""))
		if WorkshopNet.url_problem(index_url, PackedStringArray([index_url.get_slice("://", 1).get_slice("/", 0).get_slice(":", 0)]), allow_local) != "": return false
	id = str(c.get("id", repository.to_lower().replace("/", "-") if repository != "" else index_url.md5_text().substr(0, 12)))
	id = id.to_lower().replace(".", "-")
	if not RegEx.create_from_string("^[a-z0-9_-]{1,64}$").search(id): return false
	title = str(c.get("title", repository if repository != "" else index_url.get_slice("://", 1).get_slice("/", 0)))
	return true

func fetch_index(net: WorkshopNet, etag: String) -> Dictionary:
	var hosts := PackedStringArray([index_url.get_slice("://", 1).get_slice("/", 0).get_slice(":", 0)])
	var headers := PackedStringArray(["If-None-Match: " + etag]) if etag != "" else PackedStringArray()
	var r: Dictionary = await net.fetch(index_url, WorkshopIndex.MAX_BYTES, hosts, allow_local, headers)
	if not r.ok: return {"ok": false, "not_modified": false, "text": "", "etag": "", "error": r.error}
	if r.code == 304: return {"ok": true, "not_modified": true, "text": "", "etag": etag, "error": ""}
	return {"ok": true, "not_modified": false, "text": (r.body as PackedByteArray).get_string_from_utf8(),
		"etag": str((r.headers as Dictionary).get("etag", "")), "error": ""}

func download_hosts(index: WorkshopIndex) -> PackedStringArray:
	var hosts := PackedStringArray(WorkshopNet.DEFAULT_HOSTS)
	if index:
		for h in index.registry.get("download_hosts", []):
			if not h in hosts: hosts.append(h)
	return hosts

func _repo(index: WorkshopIndex) -> String:
	if index and index.registry.get("repository", "") != "": return str(index.registry.repository)
	return repository

func publish_url(index: WorkshopIndex) -> String:
	if index and str(index.registry.get("guide", "")) != "": return str(index.registry.guide)
	var repo := _repo(index)
	return "https://github.com/%s#publishing-a-mod" % repo if repo != "" else ""

func report_url(index: WorkshopIndex, item: WorkshopItem, version: String, reason: String) -> String:
	var repo := _repo(index)
	if repo == "": return ""
	var tpl := str(index.registry.get("report_template", "report-mod.yml")) if index else "report-mod.yml"
	return "https://github.com/%s/issues/new?template=%s&title=%s&mod-id=%s&mod-version=%s&reason=%s" % [repo, tpl,
		("Report: %s %s" % [item.id, version]).uri_encode(), item.id.uri_encode(), version.uri_encode(), reason.uri_encode()]

func page_url(index: WorkshopIndex, item: WorkshopItem) -> String:
	var repo := _repo(index)
	var b := str(index.registry.get("branch", branch)) if index else branch
	return "https://github.com/%s/blob/%s/mods/%s.json" % [repo, b, item.id] if repo != "" else ""
