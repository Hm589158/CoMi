class_name ModSDK
extends RefCounted
## The SDK's operations, shared by the Mod Creator dock (addons/comi_mod_creator) and the command
## line (tools/mod_cli.gd): new mods from templates, mod.json, checks and export.
##
## Mods are made in res://mods/<id>/ (the examples sit in res://examples/<id>/). Checks and export
## use the game's own mod runtime (addons/modkit, copied from the game by tools/gen_mod_sdk.gd), so
## what passes here passes in the game of the version in sdk_info.json.

const TEMPLATES_DIR := "res://templates"
const TEXT_EXT := ["json", "gd", "md", "txt", "tscn", "tres", "cfg"]

static var _info := {}
## More folders whose sub-folders are mods (the tests add a temporary one).
static var extra_roots: Array = []

## Game and API versions, hook/event/registry names (sdk_info.json).
static func info() -> Dictionary:
	if _info.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://sdk_info.json"))
		_info = d if d is Dictionary else {}
	return _info

static func game_version() -> String: return str(info().get("game_version", "0.0.0"))
static func api_version() -> String: return str(info().get("api_version", "1.0.0"))

static func templates() -> PackedStringArray:
	var out := DirAccess.get_directories_at(TEMPLATES_DIR)
	out.sort()
	return out

## Mod folders of the SDK project: res://mods/* and res://examples/*.
static func mod_dirs() -> PackedStringArray:
	var out: PackedStringArray = []
	for root in ["res://mods", "res://examples"] + extra_roots:
		for d in DirAccess.get_directories_at(root):
			if FileAccess.file_exists(root.path_join(d).path_join("mod.json")): out.append(root.path_join(d))
	return out

## A new mod from a template. {ok, path, message}
static func new_mod(template: String, id: String, display_name := "", dest_root := "res://mods") -> Dictionary:
	if not ModManifest.is_valid_id(id):
		return {"ok": false, "message": "the id must be 2-64 characters: lowercase letters, digits and _, starting with a letter"}
	if not template in templates(): return {"ok": false, "message": "no template %s (%s)" % [template, ", ".join(templates())]}
	var dest := dest_root.path_join(id)
	if DirAccess.dir_exists_absolute(dest): return {"ok": false, "message": "%s already exists" % dest}
	var subst := {"{{id}}": id, "{{name}}": display_name if display_name != "" else id.capitalize(),
		"{{game_version}}": game_version(), "{{game_min}}": ">=" + game_version(), "{{api}}": "^" + api_version().get_slice(".", 0)}
	var src := TEMPLATES_DIR.path_join(template)
	for rel in ModExporter.list_files(src):
		var to := dest.path_join(rel)
		DirAccess.make_dir_recursive_absolute(to.get_base_dir())
		if rel.get_extension() in TEXT_EXT:
			var text := FileAccess.get_file_as_string(src.path_join(rel))
			for k in subst: text = text.replace(k, subst[k])
			var f := FileAccess.open(to, FileAccess.WRITE)
			f.store_string(text)
			f.close()
		elif rel.get_extension() != "import":
			DirAccess.copy_absolute(src.path_join(rel), to)
	return {"ok": true, "path": dest, "message": "made %s from the %s template" % [dest, template]}

## Fills mod.json from fields (the rest kept, defaults for what is missing), checks it, writes it.
## {ok, text, errors, warnings}
static func write_manifest(dir: String, fields: Dictionary) -> Dictionary:
	var p := dir.path_join("mod.json")
	var d := {}
	if FileAccess.file_exists(p):
		var cur = JSON.parse_string(FileAccess.get_file_as_string(p))
		if cur is Dictionary: d = cur
	var defaults := {"manifest_version": 1, "version": "1.0.0", "type": "data", "game_version": ">=" + game_version(),
		"api_version": "^" + api_version().get_slice(".", 0), "authors": [], "license": "", "description": ""}
	for k in defaults: if not d.has(k): d[k] = defaults[k]
	d.merge(fields, true)
	if not d.has("id"): d["id"] = dir.get_file()
	if not d.has("name"): d["name"] = str(d.id).capitalize()
	var m := ModManifest.from_dict(d)
	var rep := ModValidator.check_manifest(m, game_version(), api_version())
	var text := JSON.stringify(d, "  ", false) + "\n"
	if rep.errors.is_empty():
		var f := FileAccess.open(p, FileAccess.WRITE)
		f.store_string(text)
		f.close()
	return {"ok": rep.errors.is_empty(), "text": text, "errors": rep.errors, "warnings": rep.warnings}

## The game's checks plus the SDK's: hook, event and registry names the game does not have.
## {ok, id, errors, warnings}
static func validate(path: String) -> Dictionary:
	var r := ModExporter.validate(path, game_version(), api_version())
	if not r.ok or not DirAccess.dir_exists_absolute(path): return r
	var m: ModManifest = r.manifest
	var hooks: Array = info().get("hooks", [])
	var events: Array = info().get("events", [])
	var regs: Array = info().get("registries", [])
	var hook_re := RegEx.create_from_string("\\.(before|modify|after|replace)\\(\\s*\"([\\w.]+)\"")
	var event_re := RegEx.create_from_string("\\.on\\(\\s*\"([\\w.]+)\"")
	var reg_re := RegEx.create_from_string("\\.(register|override|patch|remove)\\(\\s*\"([\\w.]+)\"")
	# names of other mods' hook points, events and registries ("<mod>.<name>"): the mods this one
	# depends on, the providers of the services it uses (unknown here), and its own
	var other_mods := [m.id]
	other_mods.append_array(m.dependencies.keys())
	other_mods.append_array(m.optional_dependencies.keys())
	for sv in m.services.keys() + m.optional_services.keys(): other_mods.append(str(sv).get_slice(".", 0))
	var theirs := func(n: String) -> bool: return n.contains(".") and n.get_slice(".", 0) in other_mods
	_check_services(m, r)
	for rel in ModExporter.list_files(path):
		var text := FileAccess.get_file_as_string(path.path_join(rel)) if rel.get_extension() in ["gd", "json"] else ""
		if rel.ends_with(".gd"):
			for mm in hook_re.search_all(text):
				if not mm.get_string(2) in hooks and not theirs.call(mm.get_string(2)): r.warnings.append("%s: the game has no hook point \"%s\"" % [rel, mm.get_string(2)])
			for mm in event_re.search_all(text):
				var ev := mm.get_string(1)
				if not ev in events and not theirs.call(ev) and not ev.begins_with("mods."):
					r.warnings.append("%s: the game sends no event \"%s\" (a mod's own events start with \"%s.\")" % [rel, ev, m.id])
			for mm in reg_re.search_all(text):
				if not mm.get_string(2) in regs and not theirs.call(mm.get_string(2)): r.warnings.append("%s: no registry \"%s\" (%s)" % [rel, mm.get_string(2), ", ".join(PackedStringArray(regs))])
		elif rel in m.data:
			var doc = JSON.parse_string(text)
			for part in (doc if doc is Array else [doc]):
				if part is Dictionary and part.has("registry") and not str(part.registry) in regs and not theirs.call(str(part.registry)):
					r.errors.append("%s: no registry \"%s\" (%s)" % [rel, part.registry, ", ".join(PackedStringArray(regs))])
				if part is Dictionary: _check_paths(part, path, rel, m, r)
	r.ok = r.errors.is_empty()
	return r

## Services and systems in mod.json: the game's must exist in this game version, in range; a mod
## may not offer a name of the game ("comi.").
static func _check_services(m: ModManifest, r: Dictionary) -> void:
	var game_sv: Dictionary = info().get("services", {})
	var systems: Array = info().get("systems", [])
	var game_id := str(info().get("game_id", "comi"))
	for n in m.provides:
		if str(n).begins_with(game_id + "."): r.errors.append("mod.json provides %s: names starting with \"%s.\" are the game's" % [n, game_id])
	for n in m.services:
		if not str(n).begins_with(game_id + "."): continue
		if str(n) in systems: r.warnings.append("mod.json services: %s is a system (switch it with ctx.disable), not a service" % n)
		elif not game_sv.has(n): r.errors.append("mod.json services: the game has no service %s (%s)" % [n, ", ".join(PackedStringArray(game_sv.keys()))])
		elif not ModSemVer.satisfies(str(game_sv[n]), str(m.services[n])): r.errors.append("mod.json services: %s is %s here, outside %s" % [n, game_sv[n], m.services[n]])

## Paths in a data file: "./" files must exist; scripts only from the game or, for a mod that runs
## code, its own folder (the game refuses the rest).
static func _check_paths(v: Variant, dir: String, rel: String, m: ModManifest, r: Dictionary, depth := 0) -> void:
	if depth > 24: return
	if v is Dictionary:
		for k in v: _check_paths(v[k], dir, rel, m, r, depth + 1)
	elif v is Array:
		for x in v: _check_paths(x, dir, rel, m, r, depth + 1)
	elif v is String:
		var s := v as String
		var ext := s.get_extension().to_lower()
		if s.begins_with("./"):
			if not FileAccess.file_exists(dir.path_join(s.substr(2))): r.errors.append("%s: %s is not in the mod" % [rel, s])
			elif ext in ModContext.CODE_EXT and not m.runs_code(): r.errors.append("%s: %s is a script: a mod naming its own scripts must run code (type script, overhaul or total_conversion)" % [rel, s])
		elif ext in ModContext.CODE_EXT and (s.begins_with("user://") or s.begins_with("res://mods/")):
			r.errors.append("%s: %s belongs to another mod: entries may name only the game's scripts and the mod's own" % [rel, s])

## Packs the mod into build/<id>-<version>.<ext> (or `out`). See ModExporter.
static func export_mod(dir: String, ext := "zip", out := "") -> Dictionary:
	var m := ModManifest.from_json_text(FileAccess.get_file_as_string(dir.path_join("mod.json")), dir)
	if out == "": out = "res://build/%s-%s.%s" % [m.id if m.id != "" else dir.get_file(), m.version, ext]
	var pre := validate(dir)
	if not pre.ok: return {"ok": false, "path": out, "message": "fix these first: " + "; ".join(pre.errors), "errors": pre.errors, "warnings": pre.warnings}
	var r := ModExporter.export_mod(dir, out, game_version(), api_version())
	r.warnings.append_array(pre.warnings)
	return r

## A report as text (dock and command line).
static func report(r: Dictionary) -> String:
	var lines := [str(r.get("message", "OK" if r.get("ok", false) else "FAILED"))]
	for e in r.get("errors", []): lines.append("error: " + e)
	for w in r.get("warnings", []): lines.append("warning: " + w)
	return "\n".join(PackedStringArray(lines))
