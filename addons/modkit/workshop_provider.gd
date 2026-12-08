class_name WorkshopProvider
extends RefCounted
## Workshop: where mods are listed. The service asks each provider for its index and downloads
## packages from the hosts the provider allows; providers never get or keep credentials.
##
## A new source (mod.io, another community's server) is a new subclass: override fetch_index() to
## read it and build a WorkshopIndex (WorkshopIndex.from_dict with the same entry format, or items
## made in code), and the links (publish, report, page). Everything else (cache, search, downloads,
## installs, the blocklist) works unchanged.
##
## The built-in kind is WorkshopRegistryProvider: a registry kept in a Git repository (GitHub), read
## from its generated index.json.

var id := ""              # stable: names the cache file and the installed records ([a-z0-9_-])
var title := ""           # shown to the player
var allow_local := false  # development source: http://127.0.0.1 and file:// links are allowed

## The source's index. A coroutine: {ok, not_modified, text, etag, error}. `etag` is the value the
## last good answer carried ("" for none); a source that supports it answers not_modified.
func fetch_index(_net: WorkshopNet, _etag: String) -> Dictionary:
	return {"ok": false, "not_modified": false, "text": "", "etag": "", "error": "not implemented"}

## Reads what fetch_index returned.
func parse_index(text: String) -> WorkshopIndex:
	return WorkshopIndex.parse(text, id, allow_local)

## Hosts packages, icons and screenshots may come from (empty: WorkshopNet.DEFAULT_HOSTS).
func download_hosts(_index: WorkshopIndex) -> PackedStringArray:
	return PackedStringArray()

## Where a mod author learns to publish here ("" when this source takes no submissions).
func publish_url(_index: WorkshopIndex) -> String:
	return ""

## A pre-filled report of a mod for the source's moderators ("" when it has no reports).
func report_url(_index: WorkshopIndex, _item: WorkshopItem, _version: String, _reason: String) -> String:
	return ""

## The mod's page in the source ("" when it has none).
func page_url(_index: WorkshopIndex, _item: WorkshopItem) -> String:
	return ""

## Builds a provider from its description, as kept in the sources list:
##   {"kind": "github", "repository": "owner/name", "branch": "main", "path": "index.json"}
##   {"kind": "url", "url": "https://example.org/registry/index.json", "id": "example"}
## A source given on the command line or added by the player for development may set "local": true.
static func from_config(c: Dictionary) -> WorkshopProvider:
	match str(c.get("kind", "")):
		"github", "url":
			var p := WorkshopRegistryProvider.new()
			return p if p.configure(c) else null
	return null
