# Publishing on the CoMI Workshop

The Workshop in the game lists the mods of the **community registry**, a public GitHub repository
([`Hm589158/CoMI-Mod-Registry`](https://github.com/Hm589158/CoMI-Mod-Registry), made from
`workshop/registry/` in [the game's repository](https://github.com/Hm589158/CoMi)). Publishing is
a pull request to it; there is no account to make and nothing to pay. This guide takes a mod from this
SDK to players' games.

## 0. Before you publish

- The mod passes `validate` and works in the game (put it in the game's `user://mods` and play).
- `mod.json` has a real `version` (`1.0.0`), `name`, `description`, `authors`, `license`, `tags`, and
  honest `game_version` / `api_version` ranges (`">=0.19"`, `"^1"`).
- Licences: say the licence of your code and of your assets (they may differ, e.g. code MIT, art
  CC-BY-4.0). Only publish assets you may share.
- A **script** mod (or overhaul / total conversion) runs code on players' machines. Players see a
  warning and must agree before it is installed; say in the description what your code does.

## 1. Host the package

Each version is one file that never changes once published. The usual place is a **GitHub release**
of your mod's own repository. The template repository `sdk/workshop_template/` does it for you: push a
tag `v1.0.0`, and its workflow exports the mod with this SDK and attaches `<id>-1.0.0.zip` to the
release. The link players download is then

```
https://github.com/<you>/<repo>/releases/download/v1.0.0/<id>-1.0.0.zip
```

Allowed hosts are GitHub's (github.com and its download hosts, raw.githubusercontent.com). A registry may
add others in its `registry.json` (`download_hosts`).

## 2. Write the registry entry

Fork the registry, clone your fork, then:

```
godot --headless --path sdk --script tools/mod_cli.gd -- publish mods/<id> \
    --url=https://github.com/<you>/<repo>/releases/download/v1.0.0/<id>-1.0.0.zip \
    --registry=../CoMI-Mod-Registry --changelog="First release."
```

`publish` exports the package (the same file as `export`), reads its `mod.json`, measures its size and
SHA-256, and writes `mods/<id>.json` in the registry with the new version on top. Upload **exactly**
the file it names (`sdk/build/<id>-<version>.zip`) to the link: players' games refuse any file whose
SHA-256 differs from the entry. Options: `--format=pck`, `--released=YYYY-MM-DD`,
`--summary=...` (the one line on the Workshop card, 160 characters), `--icon=<https link>`,
`--source=<link to your code>`, `--homepage=...`.

Then, in the registry:

```
python3 tools/registry.py build     # index.json
python3 tools/registry.py check     # the same checks as CI
godot --headless --path <game>/sdk --script tools/mod_cli.gd -- registry-check .   # the game's reading
```

Commit `mods/<id>.json` and `index.json`, push, open a pull request. CI downloads your package and
checks it (see the registry's README). A maintainer merges it; the game shows it the next time players
open the Workshop.

## 3. Update

Raise the version in `mod.json`, tag and release again, run `publish` with the new link. The new
version goes on top; old ones stay, so players can go back to them (each mod's page in the game has
VERSIONS). Never re-use a version number: `publish` and CI refuse it.

Withdraw a broken version with `"withdrawn": "why"` on it (a pull request): it is no longer offered,
players who have it keep it. Add a fixed version instead.

## 4. Try it all locally first

The SDK can serve a registry folder to the game, as GitHub would:

```
godot --headless --path sdk --script tools/mod_cli.gd -- serve ../CoMI-Mod-Registry 8765
godot --path <game> -- --workshop-source=http://127.0.0.1:8765/index.json
```

Packages found in the registry's `packages/` folder or in `sdk/build/` are served from your machine, so
you can install, update and roll back before anything is uploaded. Local links (`http://127.0.0.1`,
`file://`) are accepted only from a source given with `--workshop-source`; a real registry's index
that contains them is refused by the game.

## What players see, and what they don't

- The card and page show your name, summary, description, tags, licence, type, icon and screenshots,
  every version with its date and changelog, dependencies and conflicts, and the **review** state
  (script mods: "not reviewed" until a maintainer has read that version's code).
- There are **no ratings, comments or download counts**: the registry has no server to keep them.
  Nothing is shown rather than made-up numbers.
- Players can REPORT a mod: it opens the registry's issue form, filled in with your mod and version.

## Demo

`examples/workshop_hello` (data) was published this way in versions 1.0.0 and 1.1.0, with
`neon_arsenal`, `neon_arsenal_plus` (which depends on it) and `streak_hud` (a script mod, unreviewed):
see `workshop/registry/mods/` and `packages/` in the game's repository.
