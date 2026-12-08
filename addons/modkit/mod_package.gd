class_name ModPackage
extends RefCounted
## A mod on disk, read WITHOUT mounting or running it: a folder, a .zip or a .pck.
##
## Layouts:
##  - folder:     <dir>/mod.json + files (data mods, script mods in development).
##  - pack:       a .zip or .pck whose files sit under `mods/<id>/` (+ the `.godot/imported/` files
##                of its imported assets). Mounted at res:// so the mod lives at res://mods/<id>/.
##  - flat zip:   a .zip with mod.json at its root: extracted into user://mods/<id>/ on import.
##  - builtin:    res://mods/<id>/ shipped with the game.
##
## The listing comes from the archives' own directories (ZIP central directory, PCK directory):
## sizes are known before anything is extracted or mounted.

enum Kind { FOLDER, ZIP_PACK, ZIP_FLAT, PCK, BUILTIN }
const KIND_NAMES := ["folder", "zip", "zip (flat)", "pck", "built-in"]

var path := ""             # the folder or archive
var kind := Kind.FOLDER
var files: Array = []      # {path: String (relative to the archive root / folder), size: int, csize: int}
var manifest_rel := ""     # where mod.json sits inside
var mod_root_rel := ""     # "" for folder/flat zip, "mods/<id>/" for packs
var error := ""
var _pck_entries := {}     # rel path -> {offset, size, flags}
var _pck_base := 0
var _zip: ZIPReader

func kind_name() -> String: return KIND_NAMES[kind]
func is_archive() -> bool: return kind in [Kind.ZIP_PACK, Kind.ZIP_FLAT, Kind.PCK]
func needs_mount() -> bool: return kind in [Kind.ZIP_PACK, Kind.PCK]

## Opens `p` (a folder, .zip or .pck). Check `error` afterwards.
static func open(p: String, builtin := false) -> ModPackage:
	var pkg := ModPackage.new()
	pkg.path = p
	var ext := p.get_extension().to_lower()
	if DirAccess.dir_exists_absolute(p):
		pkg.kind = Kind.BUILTIN if builtin else Kind.FOLDER
		pkg._list_folder(p, "")
		pkg.manifest_rel = "mod.json" if pkg.has_file("mod.json") else ""
	elif ext == "zip":
		pkg._read_zip()
	elif ext == "pck":
		pkg.kind = Kind.PCK
		pkg._read_pck()
	else:
		pkg.error = "not a mod folder, .zip or .pck"
	if pkg.error == "" and pkg.manifest_rel == "": pkg.error = "no mod.json found"
	return pkg

func close() -> void:
	if _zip: _zip.close()
	_zip = null

func has_file(rel: String) -> bool:
	for f in files:
		if f.path == rel: return true
	return false

func total_size() -> int:
	var t := 0
	for f in files: t += int(f.size)
	return t

## Bytes of a file inside the package (relative to its root); empty on failure.
func read_bytes(rel: String, max_size := 67108864) -> PackedByteArray:
	match kind:
		Kind.FOLDER, Kind.BUILTIN:
			var fp := path.path_join(rel)
			if not FileAccess.file_exists(fp): return PackedByteArray()
			var f := FileAccess.open(fp, FileAccess.READ)
			if f == null or f.get_length() > max_size: return PackedByteArray()
			return f.get_buffer(f.get_length())
		Kind.ZIP_PACK, Kind.ZIP_FLAT:
			for e in files:
				if e.path == rel and int(e.size) > max_size: return PackedByteArray()
			if _zip == null:
				_zip = ZIPReader.new()
				if _zip.open(path) != OK: return PackedByteArray()
			return _zip.read_file(rel) if _zip.file_exists(rel) else PackedByteArray()
		Kind.PCK:
			if not _pck_entries.has(rel): return PackedByteArray()
			var e: Dictionary = _pck_entries[rel]
			if int(e.flags) & 1 or int(e.size) > max_size: return PackedByteArray()   # encrypted
			var f := FileAccess.open(path, FileAccess.READ)
			if f == null: return PackedByteArray()
			f.seek(_pck_base + int(e.offset))
			return f.get_buffer(int(e.size))
	return PackedByteArray()

func read_text(rel: String, max_size := 16777216) -> String:
	return read_bytes(rel, max_size).get_string_from_utf8()

func read_manifest() -> ModManifest:
	if manifest_rel == "": return null
	var text := read_text(manifest_rel, 65537)
	if text == "":
		var m := ModManifest.new()
		m.errors.append("mod.json is empty or unreadable")
		return m
	return ModManifest.from_json_text(text, path.get_file())

## SHA-256 of the archive, or of a folder's sorted (path, content) list: what trust is tied to.
func content_hash() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	if is_archive():
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null: return ""
		while f.get_position() < f.get_length():
			ctx.update(f.get_buffer(mini(1048576, f.get_length() - f.get_position())))
	else:
		var names := files.map(func(e): return e.path)
		names.sort()
		for n in names:
			ctx.update(String(n).to_utf8_buffer())
			ctx.update(read_bytes(n))
	return ctx.finish().hex_encode()

# ---------------------------------------------------------------- folders
func _list_folder(base: String, rel: String) -> void:
	var d := DirAccess.open(base.path_join(rel))
	if d == null:
		error = "cannot open folder"
		return
	d.include_hidden = false
	for f in d.get_files():
		var fr := rel.path_join(f) if rel != "" else f
		# exported builds list remapped / imported names; the loader sees the original ones
		if f.ends_with(".remap"): fr = fr.trim_suffix(".remap")
		var fa := FileAccess.open(base.path_join(fr), FileAccess.READ)
		files.append({"path": fr, "size": fa.get_length() if fa else 0, "csize": 0})
		if files.size() > 100000:
			error = "too many files"
			return
	for sub in d.get_directories():
		_list_folder(base, rel.path_join(sub) if rel != "" else sub)

# ---------------------------------------------------------------- zip
## Central directory of a ZIP (names and sizes, before any extraction). No ZIP64, no encryption.
func _read_zip() -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		error = "cannot open the archive"
		return
	var n := f.get_length()
	if n < 22:
		error = "not a ZIP archive"
		return
	var tail := mini(n, 65557)
	f.seek(n - tail)
	var buf := f.get_buffer(tail)
	var eocd := -1
	for i in range(buf.size() - 22, -1, -1):
		if buf[i] == 0x50 and buf[i + 1] == 0x4b and buf[i + 2] == 0x05 and buf[i + 3] == 0x06:
			eocd = i
			break
	if eocd < 0:
		error = "not a ZIP archive (no end of central directory)"
		return
	var count := buf.decode_u16(eocd + 10)
	var cd_size := buf.decode_u32(eocd + 12)
	var cd_off := buf.decode_u32(eocd + 16)
	if count == 0xFFFF or cd_off == 0xFFFFFFFF:
		error = "ZIP64 archives are not supported"
		return
	if cd_off + cd_size > n:
		error = "the ZIP directory is damaged"
		return
	f.seek(cd_off)
	var cd := f.get_buffer(cd_size)
	var p := 0
	for i in count:
		if p + 46 > cd.size() or cd.decode_u32(p) != 0x02014b50:
			error = "the ZIP directory is damaged"
			return
		var flags := cd.decode_u16(p + 8)
		var method := cd.decode_u16(p + 10)
		var csize := cd.decode_u32(p + 20)
		var usize := cd.decode_u32(p + 24)
		var nlen := cd.decode_u16(p + 28)
		var xlen := cd.decode_u16(p + 30)
		var clen := cd.decode_u16(p + 32)
		var nm := cd.slice(p + 46, p + 46 + nlen).get_string_from_utf8()
		p += 46 + nlen + xlen + clen
		if flags & 1:
			error = "encrypted ZIP entries are not supported"
			return
		if not method in [0, 8]:
			error = "ZIP entry %s uses an unsupported compression method" % nm
			return
		if nm.ends_with("/"): continue
		files.append({"path": nm, "size": usize, "csize": csize})
	if files.is_empty():
		error = "the ZIP archive is empty"
		return
	# layout: mod.json at the root (flat) or under mods/<id>/ (pack)
	if has_file("mod.json"):
		kind = Kind.ZIP_FLAT
		manifest_rel = "mod.json"
		return
	kind = Kind.ZIP_PACK
	_find_pack_manifest()

# ---------------------------------------------------------------- pck
## Godot PCK directory (formats 2-4: Godot 4.0 to 4.7). Encrypted directories are refused.
func _read_pck() -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		error = "cannot open the pack"
		return
	if f.get_length() < 104 or f.get_32() != 0x43504447:   # "GDPC"
		error = "not a Godot PCK file"
		return
	var fmt := f.get_32()
	f.get_32(); f.get_32(); f.get_32()   # engine major / minor / patch
	if fmt < 2 or fmt > 4:
		error = "PCK format %d is not supported" % fmt
		return
	var flags := f.get_32()
	if flags & 1:
		error = "encrypted PCK files are not supported"
		return
	var file_base := f.get_64()
	var rel_base := (flags & 2) != 0
	if fmt >= 3:
		var dir_off := f.get_64()
		f.seek(dir_off)
	else:
		for i in 16: f.get_32()   # reserved
	_pck_base = int(file_base)
	if not rel_base and fmt < 3: _pck_base = 0
	var count := f.get_32()
	if count > 200000:
		error = "the PCK directory is damaged"
		return
	for i in count:
		var plen := f.get_32()
		if plen == 0 or plen > 4096:
			error = "the PCK directory is damaged"
			return
		var nm := f.get_buffer(plen).get_string_from_utf8()
		var off := f.get_64()
		var size := f.get_64()
		f.get_buffer(16)   # md5
		var fflags := f.get_32()
		if nm.begins_with("res://"): nm = nm.substr(6)
		if fflags & 2: continue   # a removal entry (patch packs)
		_pck_entries[nm] = {"offset": off, "size": size, "flags": fflags}
		files.append({"path": nm, "size": size, "csize": size})
	if not rel_base and fmt < 3: _pck_base = 0
	_find_pack_manifest()

func _find_pack_manifest() -> void:
	for e in files:
		var parts: PackedStringArray = String(e.path).split("/")
		if parts.size() == 3 and parts[0] == "mods" and parts[2] == "mod.json":
			if manifest_rel != "":
				error = "the pack holds more than one mod"
				return
			manifest_rel = e.path
			mod_root_rel = "mods/%s/" % parts[1]
