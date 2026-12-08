class_name WorkshopItem
extends RefCounted
## Workshop: one mod as a registry lists it (mods/<id>.json, schema/mod.schema.json), with every
## published release. Built by WorkshopIndex from checked JSON; nothing here comes from the mod's own
## package (that is checked again by ModValidator when it is installed).

const TYPES := ["data", "content", "script", "overhaul", "total_conversion"]
const CODE_TYPES := ["script", "overhaul", "total_conversion"]

## One published version of the mod: where its package is and what it needs.
class Release:
	extends RefCounted
	var version := ""
	var released := ""          # YYYY-MM-DD, as the author published it
	var game_version := "*"     # range of game versions
	var api_version := "*"      # range of modding API versions
	var url := ""               # the package (https)
	var sha256 := ""            # of the package file, lowercase hex
	var size := 0               # bytes of the package file
	var format := "zip"         # zip | pck
	var dependencies := {}      # id -> range
	var optional_dependencies := {}
	var conflicts := {}
	var changelog := ""
	var review_status := "unreviewed"   # unreviewed | reviewed | rejected
	var review_by := ""
	var review_date := ""
	var review_notes := ""
	var withdrawn := ""         # the author's reason when a version was taken back ("" = available)

	func is_withdrawn() -> bool: return withdrawn != ""

	## Works with this game: its game and API version ranges allow them.
	func compatible(game_version_now: String, api_version_now: String) -> bool:
		return ModSemVer.satisfies(game_version_now, game_version) and ModSemVer.satisfies(api_version_now, api_version)

	func to_dict() -> Dictionary:
		var d := {"version": version, "released": released, "game_version": game_version, "api_version": api_version,
			"url": url, "sha256": sha256, "size": size, "format": format}
		if not dependencies.is_empty(): d.dependencies = dependencies
		if not optional_dependencies.is_empty(): d.optional_dependencies = optional_dependencies
		if not conflicts.is_empty(): d.conflicts = conflicts
		if changelog != "": d.changelog = changelog
		if review_status != "unreviewed" or review_by != "":
			var r := {"status": review_status}
			if review_by != "": r.by = review_by
			if review_date != "": r.date = review_date
			if review_notes != "": r.notes = review_notes
			d.review = r
		if withdrawn != "": d.withdrawn = withdrawn
		return d

var id := ""
var name := ""
var summary := ""
var description := ""
var authors: PackedStringArray = []
var license := ""
var type := "data"
var tags: PackedStringArray = []
var homepage := ""
var source := ""            # the mod's source code (repository)
var icon_url := ""
var screenshots: PackedStringArray = []
var releases: Array[Release] = []   # newest first (sorted by version)
var provider_id := ""       # the WorkshopProvider it came from

func runs_code() -> bool: return type in CODE_TYPES

func display_authors() -> String: return ", ".join(authors)

## The release with this exact version (null when the registry does not list it).
func release(version: String) -> Release:
	for r in releases:
		if r.version == version: return r
	return null

## The newest release that is not withdrawn and works with this game (null: none does).
func latest_compatible(game_version_now: String, api_version_now: String) -> Release:
	for r in releases:
		if not r.is_withdrawn() and r.compatible(game_version_now, api_version_now): return r
	return null

## The newest release at all (for the list, even when it does not fit this game).
func latest() -> Release:
	for r in releases:
		if not r.is_withdrawn(): return r
	return releases[0] if not releases.is_empty() else null

## The newest non-withdrawn compatible release inside a version range (dependency resolution).
func best_in_range(range_text: String, game_version_now: String, api_version_now: String) -> Release:
	for r in releases:
		if not r.is_withdrawn() and r.compatible(game_version_now, api_version_now) and ModSemVer.satisfies(r.version, range_text): return r
	return null

## The date of its newest release (sorting by "recently updated").
func updated() -> String:
	var best := ""
	for r in releases:
		if r.released > best: best = r.released
	return best

func to_dict() -> Dictionary:
	var d := {"id": id, "name": name, "summary": summary, "authors": Array(authors), "type": type,
		"versions": releases.map(func(r: Release) -> Dictionary: return r.to_dict())}
	if description != "": d.description = description
	if license != "": d.license = license
	if not tags.is_empty(): d.tags = Array(tags)
	if homepage != "": d.homepage = homepage
	if source != "": d.source = source
	if icon_url != "": d.icon = icon_url
	if not screenshots.is_empty(): d.screenshots = Array(screenshots)
	return d
