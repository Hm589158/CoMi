# Community Mod Workshop

A Steam-Workshop-like way to find, install, update and roll back community mods from inside the
game, built on free GitHub infrastructure: no server of ours, no database, no keys in the game.
It sits on top of the existing mod manager (`addons/modkit`): the Workshop downloads and checks a
package, then hands it to `ModManager.import_mod`, the same path as IMPORT. Nothing about loading,
trust, safe mode, saves or restarts changed (since then: changes apply in the session, below).

```
 mod author                       community registry (public Git repo)            player's game
 ----------                       ------------------------------------            -------------
 SDK: export + `publish`   --PR-->  mods/<id>.json, blocklist.json        <--HTTPS--  WorkshopService
 release asset on GitHub            CI: schema, rules, package checks,                 (index, cache, search,
 (the package)                          game validator                                  plans, downloads)
                                    index.json (built, merged by a maintainer)        -> ModManager.import_mod
```

## Parts

| Where | What |
| --- | --- |
| `workshop/registry/` | Template of the registry repository: `schema/` (JSON Schemas: mod, registry, blocklist, index), `tools/registry.py` (check, build, package checks), `tests/`, the `validate` workflow, the report issue form, the demo entries and packages. Copied to the public repository `Hm589158/CoMI-Mod-Registry`. |
| `addons/modkit/workshop_index.gd` | Reads an index: every field checked as the schemas say; a bad mod or version is left out with a warning, a bad index is refused whole. |
| `workshop_item.gd` | A listed mod and its releases (newest first), compatibility, best version in a range. |
| `workshop_provider.gd` | The source interface: `fetch_index`, `parse_index`, `download_hosts`, `publish_url`, `report_url`, `page_url`. |
| `workshop_registry_provider.gd` | The built-in source: a Git registry (`kind: github` = raw.githubusercontent.com, or `kind: url`). |
| `workshop_net.gd` | HTTPRequest wrapper: URL rules, size limits, ETag, downloads with progress / cancel / stall timeout. |
| `workshop_query.gd` | Search, type / tag / compatible filters, sorting. |
| `workshop_service.gd` | The Workshop: sources, offline cache, statuses, install plans, favourites, records, images, the boot blocklist. `Mods.workshop`. |
| `workshop_downloader.gd` | The download queue: download, verify, `import_mod`, trust, record. |
| `workshop_publisher.gd` | Builds a registry entry from a package (SDK `publish`). |
| `workshop_dev_server.gd` | A 127.0.0.1 HTTP server for authors (`mod_cli.gd -- serve`) and tests. |
| `game/ui/screens/workshop.gd` | The screen (WORKSHOP button in the Mod Manager). |
| `sdk/tools/mod_cli.gd` | `publish`, `registry-check`, `serve` (plus the existing `validate`, `export`). |
| `sdk/WORKSHOP_GUIDE.md`, `sdk/workshop_template/` | The authors' guide and a ready repository with a release workflow. |

## The index format

`index.json` = `{"format": 1, "registry": {...}, "mods": [...], "blocklist": [...]}`, built by
`tools/registry.py build` from `registry.json`, `mods/*.json` and `blocklist.json`. A mod entry:
id, name, summary, authors, type, optional description / licence / tags / homepage / source / icon /
screenshots, and `versions` (newest first), each with version, released, game_version, api_version,
url, sha256, size, format, optional dependencies / optional_dependencies / conflicts, changelog,
review `{status: unreviewed | reviewed | rejected, by, date, notes}`, withdrawn (reason). Unknown keys
are refused (so no invented fields such as download counts can slip in). The schemas in
`workshop/registry/schema/` are the reference; `WorkshopIndex` applies the same rules (the tests
check both against the same cases).

## Player flow

1. MAP > MODS > **WORKSHOP**. Opening it is the only time the game reads the network for the list
   (REFRESH reads again). The list is kept in `user://workshop/cache/` and shown offline, with its age.
2. BROWSE / INSTALLED / UPDATES / FAVORITES; search; TYPE (incl. "runs code"), TAG, SORT; COMPATIBLE ONLY.
3. A mod's page: icon, authors, type, state, review, description, screenshots, details, dependencies
   (and whether the player has them), conflicts, every version with its changelog.
4. **INSTALL / UPDATE**: `plan_install` resolves dependencies (newest compatible version in range,
   already-installed ones kept), refuses blocked, withdrawn, incompatible, built-in, missing,
   cyclic and conflicting (both ways, and with mods installed earlier in the same session). Several
   packages are confirmed together. A mod that runs code shows the warning (below) and installs only
   on TRUST & INSTALL.
5. The queue downloads (progress, CANCEL, RETRY; a failure cancels the jobs that need it), verifies,
   installs, and the change applies in the same session (`Mods.apply_changes`: every mod is reloaded;
   it waits during a match or in a LAN room). APPLY does it at once.
6. ENABLE / DISABLE, UNINSTALL (to `.trash`, data kept), older versions from the list, or **RESTORE** a
   copy the mod manager kept at the update (no network).
7. **REPORT** opens the registry's issue form, filled in (mod, version, reason): the player sends it
   with a GitHub account; the game sends nothing. **PUBLISH A MOD** opens the authors' guide.

## Security model

- **No secrets in the game.** It reads public files over HTTPS only. Reports and publishing happen in
  the browser with the player's own GitHub account.
- **URLs**: https only, only to the source's hosts (GitHub's by default; a registry may add hosts), no
  credentials in links. `http://127.0.0.1` and `file://` only for a development source given with
  `--workshop-source` (and an index from a real source that contains them is refused).
- **Index**: size limit (8 MB), strict validation, last good copy kept when a new one is refused.
- **Package integrity**: size and SHA-256 must equal the index's; the `mod.json` inside must be the
  listed id, version and type; then everything `ModValidator` checks on IMPORT: no absolute, `..`,
  drive-letter, backslash or URL paths, size and file-count limits, ZIP-bomb ratio, no encrypted or
  ZIP64 entries, no native libraries, no scripts in data / content mods (also not hidden in
  resources). Packages are written only to `<workshop>/downloads/` and then copied by the mod manager
  into the mods folder; nothing is written outside them.
- **Data vs code**: data and content mods cannot carry code. Script, overhaul and total-conversion
  mods run GDScript with the game's rights. **There is no sandbox, and no automated check can prove
  code safe**: the screen says so before the install; trust is bound to that exact package (an update
  asks again); review status is shown per version and described as a person's reading, not a
  guarantee.
- **Moderation**: review per version, `withdrawn`, and `blocklist.json` (id + version range, or exact
  SHA-256). The blocklist from the last read list is applied at every start (`blocklist_for_boot`):
  a blocked mod is switched off with the reason, its files and data are not deleted.
- **Safe Mode** is unchanged: it starts without any player mod, Workshop ones included.
- Requests are not threaded: a threaded HTTPRequest reads in blocking mode and cancelling it waits for
  its thread, which would freeze the game on a stalled connection (found by the tests).

## Adding another source

Subclass `WorkshopProvider` (for example a mod.io provider, or another community's server):
implement `fetch_index` (return the text, or build a `WorkshopIndex` and override `parse_index`),
`download_hosts`, and the links. Register its `kind` in `WorkshopProvider.from_config`. Players can
list extra sources in `user://workshop/sources.json`:

```json
[{"kind": "github", "repository": "someone/their-registry", "branch": "main", "id": "theirs", "title": "Their mods"}]
```

The first source listing an id wins. A provider must never ship a token: an API that needs one needs
a server of its own in between.

## Limits, and what needs a backend later

- **No ratings, reviews by players, comments, download counts or "popular" sort.** They need a server
  that stores them and resists abuse. Nothing is shown in their place (no made-up numbers).
- **No accounts in the game.** Reporting and publishing need a GitHub account, in the browser.
- **Publishing needs a maintainer's merge** of a pull request; review of code mods is volunteer work.
- **Freshness**: raw.githubusercontent.com caches for a few minutes; the list is read when the
  Workshop is opened, and the blocklist applies from the start after the list that carries it.
- **GitHub's limits**: raw files are rate-limited per IP; very large registries would want GitHub
  Pages or a CDN (`kind: url`). Release assets have their own size limits.
- **No restart**: installs apply in the session. Godot cannot unmount a pack: an updated pack is
  mounted over the old one, and a removed one stays mounted but unused until the game closes.
- **Not tested here**: the real HTTPS path to GitHub (the public registry repository does not exist
  yet; tests use a local server, in the editor and in the exported build), and a real Android device
  (the Android build uses the same code and `user://`).
- A future backend could add: ratings and comments, download counts, accounts and author
  verification, signed indexes (a key held by the registry, the public key in the game), automatic
  malware scanning as one more signal, and push notifications of updates.

## Setting up the public registry (once)

1. Create the public repository `Hm589158/CoMI-Mod-Registry` and copy `workshop/registry/` to its root.
2. Turn on issues, protect `main` (pull requests + the `validate` check).
3. Done: the game's default source (`WORKSHOP_SOURCES` in `game/modding/mods.gd`) reads its
   `index.json`. Until then the Workshop says the list could not be reached.

## Tests

- `python3 workshop/registry/tools/registry.py check` and `python3 -m unittest discover -s tests`
  (in `workshop/registry/`): schemas, rules, package checks (traversal, absolute paths, ZIP bomb,
  scripts in data, native libraries, manifest against listing, SHA-256, size), semver parity.
- `tools/workshop_test.gd`: index rules, URL rules, refresh / ETag / 304 / offline / refused index,
  search, statuses, plans, downloads (progress, cancel, retry, dependent cancel), integrity (SHA-256,
  manifest, traversal, ZIP bomb, script in data), trust, update / backups / rollback, uninstall,
  the blocklist at boot, favourites, images, links, the publisher.
- `tools/workshop_ui_test.gd` (`-- ar` for Arabic; `--shots=` under xvfb): the screen on the demo registry.
- `tools/exported_build_test.sh`: the same flow inside the exported Classic build.
