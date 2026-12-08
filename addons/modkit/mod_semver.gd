class_name ModSemVer
extends RefCounted
## Semantic versions (https://semver.org) and version ranges, as used in mod manifests.
##
## Versions: `MAJOR.MINOR.PATCH[-prerelease][+build]` (a missing MINOR or PATCH reads as 0).
## Ranges (npm-like): `*` or empty (any), `1.2.3` (exactly), `=1.2.3`, `>1.2`, `>=1.2.0`,
## `<2`, `<=1.4`, `^1.2.3` (same major; for 0.x the same minor), `~1.2.3` (same minor),
## `1.x` / `1.2.x` / `1.2` (wildcards), `1.0.0 - 1.4.0` (inclusive span), space = AND,
## `||` = OR. Example: `>=1.2 <2 || ^3.1`.

var major := 0
var minor := 0
var patch := 0
var prerelease := ""   # "alpha.1"; empty for a release
var build := ""

static func parse(text: String) -> ModSemVer:
	var s := text.strip_edges()
	if s.begins_with("v"): s = s.substr(1)
	if s == "": return null
	var v := ModSemVer.new()
	var plus := s.find("+")
	if plus >= 0:
		v.build = s.substr(plus + 1)
		s = s.substr(0, plus)
	var dash := s.find("-")
	if dash >= 0:
		v.prerelease = s.substr(dash + 1)
		s = s.substr(0, dash)
		if v.prerelease == "": return null
	var parts := s.split(".")
	if parts.size() < 1 or parts.size() > 3: return null
	var nums: Array[int] = [0, 0, 0]
	for i in parts.size():
		if not parts[i].is_valid_int() or int(parts[i]) < 0: return null
		nums[i] = int(parts[i])
	v.major = nums[0]; v.minor = nums[1]; v.patch = nums[2]
	return v

static func is_valid(text: String) -> bool:
	return parse(text) != null

## -1, 0 or 1 (build metadata is ignored, a prerelease sorts before its release).
static func compare(a: ModSemVer, b: ModSemVer) -> int:
	for pair in [[a.major, b.major], [a.minor, b.minor], [a.patch, b.patch]]:
		if pair[0] != pair[1]: return -1 if pair[0] < pair[1] else 1
	if a.prerelease == b.prerelease: return 0
	if a.prerelease == "": return 1
	if b.prerelease == "": return -1
	var pa := a.prerelease.split(".")
	var pb := b.prerelease.split(".")
	for i in mini(pa.size(), pb.size()):
		if pa[i] == pb[i]: continue
		var na := pa[i].is_valid_int()
		var nb := pb[i].is_valid_int()
		if na and nb: return -1 if int(pa[i]) < int(pb[i]) else 1
		if na != nb: return -1 if na else 1
		return -1 if pa[i] < pb[i] else 1
	return signi(pa.size() - pb.size())

static func compare_text(a: String, b: String) -> int:
	var va := parse(a)
	var vb := parse(b)
	if va == null or vb == null: return 0 if a == b else (-1 if a < b else 1)
	return compare(va, vb)

func _to_string() -> String:
	var s := "%d.%d.%d" % [major, minor, patch]
	if prerelease != "": s += "-" + prerelease
	if build != "": s += "+" + build
	return s

# ---------------------------------------------------------------- ranges
## Whether `version` falls in `range_text`. An invalid version or range never matches.
static func satisfies(version: String, range_text: String) -> bool:
	var v := parse(version)
	if v == null: return false
	var sets := _parse_range(range_text)
	if sets.is_empty(): return false
	for comparators in sets:
		var ok := true
		for c in comparators:
			if not _test(v, c):
				ok = false
				break
		if ok: return true
	return false

static func is_valid_range(range_text: String) -> bool:
	return not _parse_range(range_text).is_empty()

## [[{op, ver}, ...], ...]: OR of ANDs; empty when the text is not a range.
static func _parse_range(range_text: String) -> Array:
	var out := []
	for part in range_text.split("||"):
		var p := part.strip_edges()
		if p == "" or p == "*" or p == "x" or p == "X":
			out.append([])
			continue
		var hy := p.find(" - ")
		if hy >= 0:
			var lo := _wild_low(p.substr(0, hy).strip_edges())
			var hi := p.substr(hy + 3).strip_edges()
			if lo == null or parse(hi.replace("x", "0").replace("*", "0")) == null: return []
			var hic := _wild_span(hi)
			if hic.is_empty(): return []
			var upper: Dictionary = hic[hic.size() - 1] if hic.size() > 1 else {"op": "<=", "ver": hic[0].ver}
			out.append([{"op": ">=", "ver": lo}, upper])
			continue
		var comps := []
		for tok in p.split(" ", false):
			var c := _parse_comparator(tok)
			if c.is_empty(): return []
			comps.append_array(c)
		out.append(comps)
	return out

static func _parse_comparator(tok: String) -> Array:
	var op := ""
	for o in [">=", "<=", ">", "<", "=", "^", "~"]:
		if tok.begins_with(o):
			op = o
			tok = tok.substr(o.length())
			break
	if tok == "" : return []
	var wild := tok.find("x") >= 0 or tok.find("X") >= 0 or tok.find("*") >= 0 or tok.split(".").size() < 3
	if op == "^" or op == "~":
		var base := parse(tok.replace("x", "0").replace("X", "0").replace("*", "0"))
		if base == null: return []
		var hi := ModSemVer.new()
		var given := tok.split(".").size()
		if op == "^":
			if base.major > 0 or given == 1: hi.major = base.major + 1
			elif base.minor > 0 or given == 2: hi.minor = base.minor + 1
			else: hi.patch = base.patch + 1
		else:
			if given == 1: hi.major = base.major + 1
			else:
				hi.major = base.major
				hi.minor = base.minor + 1
		return [{"op": ">=", "ver": base}, {"op": "<", "ver": hi}]
	if wild and (op == "" or op == "="):
		return _wild_span(tok)
	var v := parse(tok.replace("x", "0").replace("X", "0").replace("*", "0"))
	if v == null: return []
	return [{"op": op if op != "" else "=", "ver": v}]

## `1.x` -> [>=1.0.0, <2.0.0]; `1.2` -> [>=1.2.0, <1.3.0]; `1.2.3` -> [=1.2.3].
static func _wild_span(tok: String) -> Array:
	var parts := tok.split(".")
	var nums: Array[int] = []
	for p in parts:
		if p == "x" or p == "X" or p == "*": break
		if not p.is_valid_int(): return []
		nums.append(int(p))
	if nums.is_empty(): return [{"op": ">=", "ver": parse("0.0.0")}]
	if nums.size() >= 3: return [{"op": "=", "ver": parse("%d.%d.%d" % [nums[0], nums[1], nums[2]])}]
	var lo := parse(".".join(PackedStringArray(nums.map(func(n): return str(n)))))
	var hi := ModSemVer.new()
	if nums.size() == 1: hi.major = nums[0] + 1
	else:
		hi.major = nums[0]
		hi.minor = nums[1] + 1
	return [{"op": ">=", "ver": lo}, {"op": "<", "ver": hi}]

static func _wild_low(tok: String) -> ModSemVer:
	return parse(tok.replace("x", "0").replace("X", "0").replace("*", "0"))

static func _test(v: ModSemVer, c: Dictionary) -> bool:
	var r := compare(v, c.ver)
	match String(c.op):
		"=": return r == 0
		">": return r > 0
		">=": return r >= 0
		"<": return r < 0
		"<=": return r <= 0
	return false
