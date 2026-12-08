class_name WorkshopPublisher
extends RefCounted
## Workshop, for authors: turns an exported package into its registry entry (mods/<id>.json in the
## registry), the file a pull request adds or updates. Used by the SDK (`mod_cli.gd -- publish`).
## Everything in the entry comes from the package (mod.json, size, SHA-256) and from what the author
## says (where the file is hosted, the changelog); nothing is invented. A published version is
## never changed: a different file under an existing version number is refused.

## The release for a package: {ok, release: Dictionary, manifest: ModManifest, errors}.
static func release_entry(package_path: String, url: String, released: String, changelog := "") -> Dictionary:
	var out := {"ok": false, "release": {}, "manifest": null, "errors": PackedStringArray()}
	var fmt := package_path.get_extension().to_lower()
	if not fmt in ["zip", "pck"]:
		out.errors.append("publish a .zip or .pck package")
		return out
	var pkg := ModPackage.open(package_path)
	if pkg.error != "":
		out.errors.append(pkg.error)
		return out
	var m := pkg.read_manifest()
	pkg.close()
	if m == null or not m.is_valid():
		out.errors.append("the package's mod.json is not valid" + (": " + "; ".join(m.errors) if m else ""))
		return out
	if not RegEx.create_from_string(WorkshopIndex.URL_RE).search(url): out.errors.append("url: an https link to where the package is hosted (a GitHub release asset)")
	if not url.to_lower().get_slice("?", 0).ends_with("." + fmt): out.errors.append("url: the link must end in .%s (the file players download)" % fmt)
	var f := FileAccess.open(package_path, FileAccess.READ)
	var r := {"version": m.version, "released": released, "game_version": m.game_version, "api_version": m.api_version,
		"url": url, "sha256": FileAccess.get_sha256(package_path), "size": f.get_length() if f else 0, "format": fmt}
	if not m.dependencies.is_empty(): r.dependencies = m.dependencies.duplicate()
	if not m.optional_dependencies.is_empty(): r.optional_dependencies = m.optional_dependencies.duplicate()
	if not m.conflicts.is_empty(): r.conflicts = m.conflicts.duplicate()
	if changelog != "": r.changelog = changelog
	out.release = r
	out.manifest = m
	out.ok = out.errors.is_empty()
	return out

## The mod's registry entry with `release` added: `existing` is the current mods/<id>.json ({} for a
## first publish). `extra` may set summary, tags, icon, screenshots, homepage, source.
## {ok, entry: Dictionary, errors}
static func merge_entry(existing: Dictionary, m: ModManifest, release: Dictionary, extra := {}) -> Dictionary:
	var out := {"ok": false, "entry": {}, "errors": PackedStringArray()}
	var e := existing.duplicate(true)
	if not e.is_empty() and e.get("id") != m.id:
		out.errors.append("the registry entry is %s, the package is %s" % [e.get("id"), m.id])
		return out
	if not e.is_empty() and e.get("type") != m.type:
		out.errors.append("the registry lists %s as a %s mod; this package is %s (a new type is a new mod id)" % [m.id, e.get("type"), m.type])
		return out
	var d := {"id": m.id, "name": m.name if m.name != "" else m.id,
		"summary": str(extra.get("summary", e.get("summary", m.description.get_slice(".", 0).substr(0, 159) if m.description != "" else m.id))),
		"authors": e.get("authors", m.authors if not m.authors.is_empty() else ["unknown"]), "type": m.type}
	if m.description != "": d.description = m.description.substr(0, 4096)
	if m.license != "": d.license = m.license
	var tags = extra.get("tags", e.get("tags", m.tags))
	if not (tags as Array).is_empty(): d.tags = tags
	for k in ["homepage", "source", "icon", "screenshots"]:
		var v = extra.get(k, e.get(k, m.homepage if k == "homepage" and m.homepage.begins_with("https://") else null))
		if v != null and v != "" and not (v is Array and (v as Array).is_empty()): d[k] = v
	var versions: Array = e.get("versions", []).duplicate(true)
	for v in versions:
		if v is Dictionary and v.get("size") is float: v.size = int(v.size)   # JSON reads numbers as floats
		if v.get("version") == release.version:
			if v.get("sha256") == release.sha256 and v.get("url") == release.url:
				out.errors.append("%s %s is already published" % [m.id, release.version])
			else:
				out.errors.append("%s %s is already published with another file: give the new package a new version number" % [m.id, release.version])
			return out
	versions.append(release)
	versions.sort_custom(func(a, b): return ModSemVer.compare_text(a.version, b.version) > 0)
	d.versions = versions
	var check := WorkshopIndex.parse_mod(d)
	if check.item == null or not (check.warnings as Array).is_empty():
		for w in check.warnings: out.errors.append(w)
		if (out.errors as PackedStringArray).is_empty(): out.errors.append("the entry does not pass the registry's rules")
		return out
	out.entry = d
	out.ok = true
	return out

## mods/<id>.json as the registry keeps it (two-space JSON, keys in a fixed order).
static func entry_text(entry: Dictionary) -> String:
	return JSON.stringify(entry, "  ", false) + "\n"
