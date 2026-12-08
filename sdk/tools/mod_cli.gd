extends SceneTree
## The SDK from the command line (run from the sdk/ folder, or pass --path sdk):
##   godot --headless --path sdk --script tools/mod_cli.gd -- info
##   godot --headless --path sdk --script tools/mod_cli.gd -- new <data|content|script|overhaul> <id> ["Name"]
##   godot --headless --path sdk --script tools/mod_cli.gd -- manifest <mod dir> key=value ...   (JSON values allowed)
##   godot --headless --path sdk --script tools/mod_cli.gd -- validate <mod dir | .zip | .pck>
##   godot --headless --path sdk --script tools/mod_cli.gd -- export <mod dir> [zip|pck] [out file]
##   godot --headless --path sdk --script tools/mod_cli.gd -- publish <mod dir> --url=<https link> [--registry=<dir>]
##         [--format=zip|pck] [--changelog=TEXT] [--released=YYYY-MM-DD] [--summary=TEXT] [--copy-to=<dir>]
##         exports the mod, and writes its Workshop registry entry (mods/<id>.json, the new version
##         added) into a checkout of the registry, or prints it. Then: upload the package to the
##         link, run the registry's `tools/registry.py build`, open a pull request (WORKSHOP_GUIDE.md).
##   godot --headless --path sdk --script tools/mod_cli.gd -- registry-check <registry dir>
##         reads the registry the way the game does (every entry, index.json)
##   godot --headless --path sdk --script tools/mod_cli.gd -- serve <registry dir> [port]
##         serves the registry on http://127.0.0.1:<port>/index.json (default 8765), links of packages
##         found in its packages/ folder or the SDK's build/ rewritten to this server, for
##         `godot --path <game> -- --workshop-source=http://127.0.0.1:8765/index.json`
## Mod dirs may be given as res://mods/<id>, mods/<id> or a bare id. Paths of registries and of
## --copy-to are file system paths (absolute, or relative to the current folder). Exit code 0 = success.
## Export of mods with imported assets (images, models, sounds in a pack) needs `godot --path sdk
## --import` (or opening the SDK in the editor) first.

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var ok := true
	match a[0] if a.size() > 0 else "":
		"info":
			var i := ModSDK.info()
			print("CoMI Mod SDK: game %s, API %s, loader %s" % [i.get("game_version"), i.get("api_version"), i.get("loader_version")])
			print("templates: " + ", ".join(ModSDK.templates()))
			print("registries: " + ", ".join(PackedStringArray(i.get("registries", []))))
			print("hook points: %d, events: %d (docs/api/)" % [i.get("hooks", []).size(), i.get("events", []).size()])
			print("mods here: " + ", ".join(ModSDK.mod_dirs()))
		"new":
			if a.size() < 3: ok = _usage()
			else:
				var r := ModSDK.new_mod(a[1], a[2], a[3] if a.size() > 3 else "")
				print(r.message)
				ok = r.ok
		"manifest":
			if a.size() < 2: ok = _usage()
			else:
				var fields := {}
				for kv in a.slice(2):
					var k := kv.get_slice("=", 0)
					var v := kv.substr(k.length() + 1)
					var parsed = JSON.parse_string(v)
					fields[k] = parsed if parsed != null else v
				var r := ModSDK.write_manifest(_dir(a[1]), fields)
				print(r.text if r.ok else ModSDK.report(r))
				ok = r.ok
		"validate":
			if a.size() < 2: ok = _usage()
			else:
				var r := ModSDK.validate(_dir(a[1]))
				r.message = ("%s: passes the game's checks" % r.id) if r.ok else ("%s: refused" % a[1])
				print(ModSDK.report(r))
				ok = r.ok
		"export":
			if a.size() < 2: ok = _usage()
			else:
				var r := ModSDK.export_mod(_dir(a[1]), a[2] if a.size() > 2 else "zip", a[3] if a.size() > 3 else "")
				print(ModSDK.report(r))
				if r.ok: print("-> " + ProjectSettings.globalize_path(r.path))
				ok = r.ok
		"publish":
			if a.size() < 2: ok = _usage()
			else: ok = _publish(_dir(a[1]), _opts(a.slice(2)))
		"registry-check":
			if a.size() < 2: ok = _usage()
			else: ok = _registry_check(_fs(a[1]))
		"serve":
			if a.size() < 2: ok = _usage()
			else:
				_serve(_fs(a[1]), int(a[2]) if a.size() > 2 else 8765)
				return
		_: ok = _usage()
	quit(0 if ok else 1)

func _opts(args: Array) -> Dictionary:
	var o := {}
	for x: String in args:
		if x.begins_with("--") and x.contains("="): o[x.substr(2).get_slice("=", 0)] = x.substr(x.find("=") + 1)
	return o

## A file system path: absolute, or relative to the folder the command was started in.
func _fs(p: String) -> String:
	if p.is_absolute_path() and not p.begins_with("res://"): return p
	var cwd := OS.get_environment("PWD") if OS.get_environment("PWD") != "" else ProjectSettings.globalize_path("res://")
	return cwd.path_join(p).simplify_path()

func _publish(dir: String, o: Dictionary) -> bool:
	if not o.has("url"):
		print("publish needs --url=<the https link players will download the package from>")
		return false
	var fmt := str(o.get("format", "zip"))
	var r := ModSDK.export_mod(dir, fmt)
	print(ModSDK.report(r))
	if not r.ok: return false
	var released := str(o.get("released", Time.get_date_string_from_system(true)))
	var rel := WorkshopPublisher.release_entry(r.path, str(o.url), released, str(o.get("changelog", "")))
	if not rel.ok:
		for e in rel.errors: print("error: " + e)
		return false
	var reg := _fs(str(o.registry)) if o.has("registry") else ""
	var entry_path := reg.path_join("mods").path_join((rel.manifest as ModManifest).id + ".json") if reg != "" else ""
	var existing: Dictionary = {}
	if entry_path != "" and FileAccess.file_exists(entry_path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(entry_path))
		if parsed is Dictionary: existing = parsed
	var extra := {}
	for k in ["summary", "icon", "source", "homepage"]:
		if o.has(k): extra[k] = o[k]
	if reg != "" and not extra.has("icon") and not existing.has("icon"):
		var icon := _publish_icon(r.path, rel.manifest, reg)
		if icon != "": extra.icon = icon
	var merged := WorkshopPublisher.merge_entry(existing, rel.manifest, rel.release, extra)
	if not merged.ok:
		for e in merged.errors: print("error: " + e)
		return false
	var text := WorkshopPublisher.entry_text(merged.entry)
	if o.has("copy-to"):
		var dest := _fs(str(o["copy-to"])).path_join(str(o.url).get_file().get_slice("?", 0))
		DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
		DirAccess.copy_absolute(ProjectSettings.globalize_path(r.path), dest)
		print("copied the package to " + dest)
	if entry_path == "":
		print(text)
	else:
		DirAccess.make_dir_recursive_absolute(entry_path.get_base_dir())
		var f := FileAccess.open(entry_path, FileAccess.WRITE)
		f.store_string(text)
		f.close()
		print("wrote " + entry_path)
	print("sha256 %s, %d bytes" % [rel.release.sha256, rel.release.size])
	print("next: upload %s to %s, run `python3 tools/registry.py build` in the registry, open a pull request" % [ProjectSettings.globalize_path(r.path), o.url])
	return true

## The mod's icon (mod.json "icon"), copied from the package into <registry>/icons/<id>.<ext> and
## linked from the registry's own repository ("" when there is none, or the registry has no
## repository in registry.json).
func _publish_icon(package: String, m: ModManifest, reg: String) -> String:
	if m.icon == "": return ""
	var ext := m.icon.get_extension().to_lower()
	if not ext in ["png", "jpg", "jpeg", "webp"]: return ""
	var info = JSON.parse_string(FileAccess.get_file_as_string(reg.path_join("registry.json")))
	if not info is Dictionary or str(info.get("repository", "")) == "": return ""
	var pkg := ModPackage.open(package)
	var inside := pkg.manifest_rel.get_base_dir().path_join(m.icon) if pkg.manifest_rel.contains("/") else m.icon   # a pack: mods/<id>/
	var bytes := pkg.read_bytes(inside, 2097152) if pkg.error == "" and pkg.has_file(inside) else PackedByteArray()
	pkg.close()
	if bytes.is_empty(): return ""
	var rel := "icons/%s.%s" % [m.id, ext]
	DirAccess.make_dir_recursive_absolute(reg.path_join("icons"))
	var f := FileAccess.open(reg.path_join(rel), FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	print("icon: " + rel)
	return "https://raw.githubusercontent.com/%s/%s/%s" % [info.repository, info.get("branch", "main"), rel]

func _registry_check(reg: String) -> bool:
	if not DirAccess.dir_exists_absolute(reg.path_join("mods")) or not FileAccess.file_exists(reg.path_join("registry.json")):
		print("error: %s is not a registry (no registry.json and mods/)" % reg)
		return false
	var ok := true
	var n := 0
	for f in DirAccess.get_files_at(reg.path_join("mods")):
		if not f.ends_with(".json"): continue
		var d = JSON.parse_string(FileAccess.get_file_as_string(reg.path_join("mods").path_join(f)))
		var res := WorkshopIndex.parse_mod(d)
		for w in res.warnings:
			print("error: mods/%s: %s" % [f, w])
			ok = false
		if res.item == null: ok = false
		elif f != (res.item as WorkshopItem).id + ".json":
			print("error: mods/%s must be named %s.json" % [f, (res.item as WorkshopItem).id])
			ok = false
		n += 1
	if FileAccess.file_exists(reg.path_join("index.json")):
		var ix := WorkshopIndex.parse(FileAccess.get_file_as_string(reg.path_join("index.json")))
		for e in ix.errors:
			print("error: index.json: " + e)
			ok = false
		for w in ix.warnings:
			print("error: index.json: " + w)
			ok = false
		if ix.is_valid() and ix.items.size() != n:
			print("error: index.json lists %d mods, mods/ has %d (run tools/registry.py build)" % [ix.items.size(), n])
			ok = false
	print("REGISTRY (game rules): %s (%d mods)" % ["PASS" if ok else "FAIL", n])
	return ok

func _serve(reg: String, port: int) -> void:
	var srv := WorkshopDevServer.new()
	srv.root = reg
	root.add_child(srv)
	if srv.start(port) == 0:
		print("cannot listen on 127.0.0.1:%d" % port)
		quit(1)
		return
	var ix = JSON.parse_string(FileAccess.get_file_as_string(reg.path_join("index.json")))
	if ix is Dictionary:
		var r: Dictionary = ix.get("registry", {})
		var own := "https://raw.githubusercontent.com/%s/%s/" % [r.get("repository", ""), r.get("branch", "main")]
		for m in ix.get("mods", []):
			for k in ["icon"]:
				if m.has(k) and str(m[k]).begins_with(own) and FileAccess.file_exists(reg.path_join(str(m[k]).substr(own.length()))):
					m[k] = srv.url(str(m[k]).substr(own.length()))
			if m.has("screenshots"):
				m.screenshots = m.screenshots.map(func(u): return srv.url(str(u).substr(own.length())) if str(u).begins_with(own) and FileAccess.file_exists(reg.path_join(str(u).substr(own.length()))) else u)
			for v in m.get("versions", []):
				var file := str(v.url).get_file().get_slice("?", 0)
				if FileAccess.file_exists(reg.path_join("packages/" + file)):
					v.url = srv.url("packages/" + file)
				elif FileAccess.file_exists(ProjectSettings.globalize_path("res://build/" + file)):   # exported here, not uploaded yet
					srv.override["sdk-build/" + file] = FileAccess.get_file_as_bytes("res://build/" + file)
					v.url = srv.url("sdk-build/" + file)
		srv.override["index.json"] = JSON.stringify(ix).to_utf8_buffer()
	print("serving %s on %s (Ctrl+C stops)" % [reg, srv.url("index.json")])
	print("start the game with: -- --workshop-source=%s" % srv.url("index.json"))

func _dir(p: String) -> String:
	if p.ends_with(".zip") or p.ends_with(".pck") or p.contains("://"): return p
	if p.contains("/"): return "res://" + p
	for root in ["res://mods/", "res://examples/"]:
		if DirAccess.dir_exists_absolute(root + p): return root + p
	return "res://mods/" + p

func _usage() -> bool:
	print("usage: info | new <template> <id> [name] | manifest <dir> key=value... | validate <dir|zip|pck> | export <dir> [zip|pck] [out]")
	print("       publish <dir> --url=<link> [--registry=<dir>] [--format=zip|pck] [--changelog=..] | registry-check <dir> | serve <dir> [port]")
	return false
