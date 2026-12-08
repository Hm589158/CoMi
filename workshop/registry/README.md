# CoMI community mod registry

The list of community mods the game's **Workshop** shows. It is a plain Git repository: every mod is
one JSON file in `mods/`, every change is a pull request, CI checks it, a maintainer merges it, and the
game reads the result (`index.json`) straight from GitHub. There is no server and no database.

```
registry.json        this registry: name, repository, where the guide and the report form are
mods/<id>.json       one file per mod: what it is, and every published version (newest first)
blocklist.json       versions the game refuses to install and switches off at start
index.json           built from the three above by tools/registry.py (never edit it by hand)
schema/              JSON Schemas of every file (the reference for the format)
tools/registry.py    check, build, and package checks (CI and maintainers)
packages/            packages hosted in this repository (the demo mods; yours belong in your own releases)
```

## Publishing a mod

1. **Make and test the mod** with the CoMI Mod SDK (`sdk/` in [the game's repository](https://github.com/Hm589158/CoMi)).
2. **Export a package** and host it where it cannot change: a **GitHub release asset** of your own
   repository is the usual place (`https://github.com/<you>/<repo>/releases/download/v1.0.0/<id>-1.0.0.zip`).
   The template repository in [the game's repository](https://github.com/Hm589158/CoMi/tree/main/sdk/workshop_template) (`sdk/workshop_template/`) does this for you on every tag.
3. **Write the registry entry.** The SDK does it from the package (size, SHA-256, dependencies come
   from the file; nothing is typed by hand):
   ```
   godot --headless --path sdk --script tools/mod_cli.gd -- publish mods/<id> \
       --url=<the release asset link> --registry=<your fork of this repository> --changelog="What changed"
   ```
4. In your fork: `python3 tools/registry.py build`, commit `mods/<id>.json` and `index.json`, and
   **open a pull request**. CI downloads your package and checks it (below).
5. A maintainer reads the pull request and merges it. Players see the mod the next time they open
   the Workshop (or press REFRESH).

### Updating a mod

Publish a **new version number** the same way: `publish` adds it to the top of `versions` and keeps
the old ones, so players can roll back. A published version is never changed: a different file under
an old number is refused by the SDK and by CI (players' games check the SHA-256).

To pull a broken version, add `"withdrawn": "why"` to it (a pull request). The game stops offering it;
players who have it keep it. Changing a mod's `type` (for example from data to script) is a new mod id.

### Who may change an entry

The first pull request that adds `mods/<id>.json` makes its author the owner of that id. Maintainers
merge changes to an entry only from its owner (the GitHub account that opened the first pull request,
or one it names in `authors` and the pull request). Ids are first come, first served.

## What CI checks (and what it does not)

`.github/workflows/validate.yml`, on every pull request:

- every file against the schemas in `schema/` (`additionalProperties: false`: unknown keys fail);
- the rules: file name = id, no version listed twice, valid version ranges, no self-dependency,
  dependencies that exist in the registry, packages only from allowed hosts (GitHub's), HTTPS only,
  a reviewed script mod names its reviewer, `index.json` is up to date;
- for each **new or changed** version: downloads the package, checks its size and SHA-256 against the
  listing, and the archive: no absolute or `..` paths, no encryption, no ZIP bombs (expansion ratio and
  size limits), no native libraries, no scripts in data/content mods, and the `mod.json` inside has the
  listed id, version, type, dependencies and conflicts;
- then the game's own validator (CoMI Mod SDK, `mod_cli.gd validate`) on the same package.

**Passing CI does not mean a mod is safe.** It means the listing is well formed and matches its file.
A **script** (or overhaul / total conversion) mod runs GDScript with the game's own rights: it can read
and write the player's files, use the network, and do anything the game can. Nothing in CI or in the
game can prove such code harmless. That is why:

- the game shows every script mod with a warning and installs it only after the player agrees to
  trust it (and the trust is bound to that exact package);
- each version can carry a `review`: `{"status": "reviewed", "by": "<maintainer>", "date": ..., "notes": ...}`
  when a maintainer has read the code of **that version**, `"rejected"` when they found a problem.
  A review is a person's reading, not a guarantee. The game shows "not reviewed" for the rest;
- data and content mods (JSON, images, sounds, scenes without scripts) are checked so that they cannot
  carry code: the game refuses scripts in them, including scripts embedded in resources.

## Reports, withdrawals and the blocklist

Players report a mod from its Workshop page (REPORT): it opens this repository's issue form
(`.github/ISSUE_TEMPLATE/report-mod.yml`) filled in with the mod and version. Maintainers then:

- **withdraw** a version (`"withdrawn": "reason"` on the version): no longer offered; installed copies stay;
- **block** it (`blocklist.json`): `{"id": "...", "versions": "<range>", "sha256": ["..."] (optional),
  "reason": "...", "date": "YYYY-MM-DD"}`. A blocked mod is refused by the Workshop and **switched off at
  the next start** of every game that has read the list (the game keeps the last list it downloaded, so
  it works offline). Its files and saved data are not deleted; the player can remove it.

## Setting this registry up (maintainers)

This folder is the template of the registry; it lives in the game's repository (`workshop/registry/`)
so it is tested with the game. To run the public registry:

1. Create a **public** repository `Hm589158/CoMI-Mod-Registry` (the game's default source; see
   `WORKSHOP_SOURCES` in `game/modding/mods.gd`) and copy this folder's contents to its root.
2. Turn on issues (for reports) and branch protection on `main` (pull requests and the `validate` check).
3. The game reads `https://raw.githubusercontent.com/Hm589158/CoMI-Mod-Registry/main/index.json`.
   GitHub serves it to everyone for free, with caching (a merged change can take a few minutes to show).

Another community can run its own registry the same way; players add it in `user://workshop/sources.json`
(see the game's `docs/modding/WORKSHOP.md`).

## Limits of a Git registry

No accounts, ratings, comments or download counts: those need a server (the game shows none rather
than invented numbers). Publishing needs a GitHub account and a maintainer's merge. See the game's
`docs/modding/WORKSHOP.md` for what a future backend could add.
