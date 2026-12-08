class_name ModExporter
extends RefCounted
## Packs a mod folder of the project it runs in (res://...) into a file players import:
##   .zip, no imported assets   a flat zip (mod.json at its root); the game extracts it and reads
##                              raw images/sounds/glTF with ctx.load_resource
##   .zip with imported assets  a pack zip: mods/<id>/... plus the .godot/imported/ files its
##                              .import files point at; the game mounts it at res://mods/<id>/
##   .pck                       the same pack as a Godot resource pack
## The result is checked with ModValidator before it is reported as made (a bad package is
## deleted). Imported files exist only after the project was opened in the editor (or --import).

const SKIP_DIRS := [".godot", ".git", "build", ".trash", ".staging"]

## {ok, path, kind, files, message, errors, warnings}
static func export_mod(src_dir: String, out_path: String, game_version := "*", api_version := "*") -> Dictionary:
	var res := {"ok": false, "path": out_path, "kind": "", "files": 0, "message": "", "errors": PackedStringArray(), "warnings": PackedStringArray()}
	src_dir = src_dir.trim_suffix("/")
	var m := ModManifest.from_json_text(FileAccess.get_file_as_string(src_dir.path_join("mod.json")), src_dir)
	if not m.is_valid():
		res.errors = m.errors
		res.message = "mod.json: " + "; ".join(m.errors)
		return res
	var files := list_files(src_dir)
	var imported := {}   # res://.godot/imported/x -> true
	for rel in files:
		if rel.ends_with(".import"):
			for dest in ModValidator._import_dests(FileAccess.get_file_as_string(src_dir.path_join(rel))):
				if FileAccess.file_exists(dest): imported[dest] = true
				else: res.errors.append("%s points at %s, which is not imported yet: open the project in Godot once (or run godot --import)" % [rel, dest])
	if not res.errors.is_empty():
		res.message = res.errors[0]
		return res
	var ext := out_path.get_extension().to_lower()
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var err := OK
	if ext == "pck":
		res.kind = "pck"
		var pk := PCKPacker.new()
		err = pk.pck_start(out_path)
		if err == OK:
			for rel in files: pk.add_file("res://mods/%s/%s" % [m.id, rel], ProjectSettings.globalize_path(src_dir.path_join(rel)))
			for dest in imported: pk.add_file(dest, ProjectSettings.globalize_path(dest))
			err = pk.flush()
	elif ext == "zip":
		var pack := not imported.is_empty()
		res.kind = "zip (pack)" if pack else "zip (flat)"
		var zp := ZIPPacker.new()
		err = zp.open(out_path)
		if err == OK:
			for rel in files:
				if not pack and rel.ends_with(".import"): continue   # a flat zip is read raw
				_zip_add(zp, ("mods/%s/%s" % [m.id, rel]) if pack else rel, src_dir.path_join(rel))
			for dest in imported: _zip_add(zp, dest.trim_prefix("res://"), dest)
			zp.close()
	else:
		res.message = "export to .zip or .pck (not .%s)" % ext
		return res
	if err != OK:
		res.message = "could not write %s (%s)" % [out_path, error_string(err)]
		return res
	res.files = files.size() + imported.size()
	var check := validate(out_path, game_version, api_version)
	res.errors = check.errors
	res.warnings = check.warnings
	res.ok = check.ok
	res.message = ("%s %s exported: %s, %d files" % [m.id, m.version, res.kind, res.files]) if res.ok else ("the exported package does not pass the checks: " + "; ".join(check.errors))
	if not res.ok: DirAccess.remove_absolute(out_path)
	return res

## The checks the game runs on discovery and import: {ok, id, errors, warnings, manifest}.
static func validate(path: String, game_version := "*", api_version := "*") -> Dictionary:
	var pkg := ModPackage.open(path)
	var out := {"ok": false, "id": "", "errors": PackedStringArray(), "warnings": PackedStringArray(), "manifest": null}
	if pkg.error != "":
		out.errors.append(pkg.error)
		return out
	var m := pkg.read_manifest()
	out.manifest = m
	out.id = m.id
	var rep := ModValidator.check_manifest(m, game_version, api_version)
	if m.is_valid():
		var pr := ModValidator.check_package(pkg, m)
		rep.errors.append_array(pr.errors)
		rep.warnings.append_array(pr.warnings)
		for dp in m.data:
			var text := pkg.read_text(pkg.mod_root_rel + String(dp))
			if text != "": rep.errors.append_array(ModValidator.check_json(text, String(dp)))
	pkg.close()
	out.errors = rep.errors
	out.warnings = rep.warnings
	out.ok = rep.errors.is_empty()
	return out

## Files of a mod folder, relative, sorted (hidden files and build folders left out).
static func list_files(dir: String, rel := "") -> Array:
	var out := []
	var d := DirAccess.open(dir.path_join(rel))
	if d == null: return out
	for f in d.get_files():
		if not f.begins_with("."): out.append(rel.path_join(f) if rel != "" else f)
	for s in d.get_directories():
		if s.begins_with(".") or s in SKIP_DIRS: continue
		out.append_array(list_files(dir, rel.path_join(s) if rel != "" else s))
	out.sort()
	return out

static func _zip_add(zp: ZIPPacker, inside: String, src: String) -> void:
	zp.start_file(inside)
	zp.write_file(FileAccess.get_file_as_bytes(src))
	zp.close_file()
