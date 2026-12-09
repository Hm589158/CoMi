class_name ModValidator
extends RefCounted
## Checks a mod before anything of it is mounted or run: the manifest against the host, and the
## package's files (paths, sizes, kinds of files allowed for the mod's type, scripts hidden in
## resources). Returns errors (the mod is refused) and warnings (shown, the mod still loads).

## Limits (the host can change them before validating).
static var max_package_bytes := 536870912      # 512 MB
static var max_file_bytes := 134217728         # 128 MB
static var max_files := 20000
static var max_path_length := 240
static var max_data_file_bytes := 16777216     # 16 MB JSON

## Native code is never loaded from mods; scripts only from code mods.
const NATIVE_EXT := ["gdextension", "so", "dll", "dylib", "wasm", "jar", "aar", "apk", "exe", "framework", "a", "lib"]
const SCRIPT_EXT := ["gd", "gdc", "gde", "cs"]
const BINARY_RES_EXT := ["scn", "res"]   # cannot be scanned for embedded scripts
const TEXT_RES_EXT := ["tscn", "tres"]
## Paths a pack may never contain (they would change how the game itself starts or resolves).
const FORBIDDEN := ["project.godot", "project.binary", "override.cfg", "export_presets.cfg", ".godot/uid_cache.bin",
	".godot/global_script_class_cache.cfg", ".godot/extension_list.cfg"]

class Report:
	extends RefCounted
	var errors: PackedStringArray = []
	var warnings: PackedStringArray = []
	func ok() -> bool: return errors.is_empty()
	func merge(m: ModManifest) -> void:
		errors.append_array(m.errors)
		warnings.append_array(m.warnings)

## Manifest vs the host: game and API version, required fields (ModManifest checks its own shape).
static func check_manifest(m: ModManifest, game_version: String, api_version: String) -> Report:
	var r := Report.new()
	r.merge(m)
	if not m.is_valid(): return r
	if not ModSemVer.satisfies(game_version, m.game_version):
		r.errors.append("made for game version %s; this is %s" % [m.game_version, game_version])
	if not ModSemVer.satisfies(api_version, m.api_version):
		r.errors.append("made for modding API %s; this game has API %s" % [m.api_version, api_version])
	return r

## The package's files. `m` must be valid. Folder mods are checked the same way as archives.
static func check_package(pkg: ModPackage, m: ModManifest) -> Report:
	var r := Report.new()
	if pkg.error != "":
		r.errors.append(pkg.error)
		return r
	if pkg.files.size() > max_files: r.errors.append("%d files (at most %d)" % [pkg.files.size(), max_files])
	var total := 0
	var root := pkg.mod_root_rel
	if pkg.needs_mount() and root != "mods/%s/" % m.id:
		r.errors.append("the pack's files must sit under mods/%s/ (found %s)" % [m.id, root])
	var imported_refs := {}
	for e in pkg.files:
		var p: String = e.path
		total += int(e.size)
		var why := path_problem(p)
		if why != "":
			r.errors.append("%s: %s" % [p, why])
			continue
		if int(e.size) > max_file_bytes: r.errors.append("%s is larger than %d MB" % [p, max_file_bytes / 1048576])
		if int(e.csize) > 0 and int(e.size) > int(e.csize) * 200 and int(e.size) > 1048576:
			r.errors.append("%s expands %dx when unpacked (a ZIP bomb?)" % [p, int(e.size) / maxi(1, int(e.csize))])
		if p in FORBIDDEN or p.get_file() in ["project.godot", "override.cfg"]:
			r.errors.append("%s would change the game itself" % p)
			continue
		if pkg.needs_mount():
			if p.begins_with(".godot/imported/"):
				continue   # checked below against the mod's .import files
			if p.begins_with(".godot/"):
				r.errors.append("%s: only imported assets may come from .godot/" % p)
				continue
			if not p.begins_with(root):
				r.errors.append("%s is outside the mod's folder mods/%s/" % [p, m.id])
				continue
		var ext := p.get_extension().to_lower()
		if ext == "remap" or ext == "import":
			ext = p.get_basename().get_extension().to_lower()
		if ext in NATIVE_EXT:
			r.errors.append("%s: native libraries are never loaded from mods" % p)
		elif ext in SCRIPT_EXT and not m.runs_code():
			r.errors.append("%s: a %s mod cannot contain scripts (make it a script mod)" % [p, m.type])
		elif ext in BINARY_RES_EXT and not m.runs_code():
			r.errors.append("%s: save scenes and resources as text (.tscn / .tres) in a %s mod" % [p, m.type])
		elif ext in TEXT_RES_EXT and not m.runs_code() and int(e.size) <= max_data_file_bytes:
			if text_resource_has_script(pkg.read_text(p)): r.errors.append("%s carries a script; a %s mod cannot run code" % [p, m.type])
		if p.ends_with(".import"):
			# Godot names an import "<file>-<md5 of the path it was imported at>.<ext>" (a pack exported
			# from the SDK keeps its SDK path's hash): an .import may only point at imports of its own
			# file. ModLoader also refuses an update that would replace an import the mod did not have.
			var own := "res://.godot/imported/%s-" % p.trim_suffix(".import").get_file()
			for dest in _import_dests(pkg.read_text(p, 65536)):
				if pkg.needs_mount() and not String(dest).begins_with(own):
					r.errors.append("%s points at %s, which is not an import of %s" % [p, dest, p.trim_suffix(".import").get_file()])
				else: imported_refs[dest] = true
		elif ext == "gd" and pkg.kind != ModPackage.Kind.BUILTIN and int(e.size) < 1048576:
			if pkg.read_text(p).find("\nclass_name ") >= 0 or pkg.read_text(p).begins_with("class_name "):
				r.warnings.append("%s declares class_name: packs cannot add global classes; load it with preload()" % p)
	if total > max_package_bytes: r.errors.append("unpacked size %d MB (at most %d MB)" % [total / 1048576, max_package_bytes / 1048576])
	if pkg.needs_mount():
		for e in pkg.files:
			var p: String = e.path
			if p.begins_with(".godot/imported/") and not imported_refs.has("res://" + p):
				r.errors.append("%s is not an import of one of the mod's own files" % p)
	for dp in m.data:
		if not pkg.has_file(pkg.mod_root_rel + String(dp)): r.errors.append("data file %s is missing" % dp)
	if m.entry != "" and not pkg.has_file(pkg.mod_root_rel + m.entry) and not pkg.has_file(pkg.mod_root_rel + m.entry + ".remap"):
		r.errors.append("entry script %s is missing" % m.entry)
	return r

## Why a relative path inside a package is unsafe ("" when it is fine).
static func path_problem(p: String) -> String:
	if p == "": return "empty path"
	if p.length() > max_path_length: return "path longer than %d characters" % max_path_length
	if p.begins_with("/") or p.begins_with("\\"): return "absolute path"
	if p.contains("\\"): return "backslash in path"
	if p.contains("\uFFFD"): return "NUL in path"   # a NUL in a name decodes to U+FFFD (a String holds no NUL)
	if p.length() > 1 and p[1] == ":": return "drive letter in path"
	if p.contains("://"): return "URL in path"
	for seg in p.split("/"):
		if seg == "..": return "\"..\" climbs out of the mod"
		if seg == "" : return "empty path segment"
		if seg == ".": return "\".\" path segment"
	return ""

## A text scene/resource that loads or embeds a script.
static func text_resource_has_script(text: String) -> bool:
	for needle in ["type=\"Script\"", "type=\"GDScript\"", "type=\"CSharpScript\"", "script/source", "type=\"GDExtension\""]:
		if text.contains(needle): return true
	return false

## The `.godot/imported/...` files an .import remap points at.
static func _import_dests(text: String) -> Array:
	var out := []
	for line in text.split("\n"):
		var l := line.strip_edges()
		if l.begins_with("path") and l.contains("res://.godot/imported/"):
			var q := l.find("\"")
			if q >= 0: out.append(l.substr(q + 1, l.rfind("\"") - q - 1))
		elif l.begins_with("dest_files="):
			for part in l.split("\""):
				if part.begins_with("res://.godot/imported/"): out.append(part)
	return out

## JSON data file sanity (the registries check the entries themselves).
static func check_json(text: String, name: String) -> PackedStringArray:
	var out: PackedStringArray = []
	if text.length() > max_data_file_bytes:
		out.append("%s is larger than %d MB" % [name, max_data_file_bytes / 1048576])
		return out
	var j := JSON.new()
	if j.parse(text) != OK:
		out.append("%s: invalid JSON at line %d (%s)" % [name, j.get_error_line(), j.get_error_message()])
	return out
