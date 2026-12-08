# CoMI mod template (for the Workshop)

A ready repository for one CoMI mod: copy this folder into a new GitHub repository of your own.

```
mod/                          the mod (mod.json, data, scripts, assets)
.github/workflows/release.yml on a tag v<version>: export with the CoMI Mod SDK, validate, attach the
                              package to the GitHub release
```

1. Rename the mod: `id`, `name`, `description`, `authors`, `license` in `mod/mod.json`. Make it with the
   SDK (`sdk/` in [the game's repository](https://github.com/Hm589158/CoMi): templates, docs, the Mod Creator panel), test it in the game.
2. Release: set `"version"` in `mod/mod.json`, commit, then `git tag v1.0.0 && git push --tags`.
   The workflow attaches `<id>-1.0.0.zip` to the release and prints its link.
3. Publish: follow `sdk/WORKSHOP_GUIDE.md` in [the game's repository](https://github.com/Hm589158/CoMi) (`mod_cli.gd -- publish` with that
   link, then a pull request to the community registry).
4. Update: raise the version, tag again, `publish` again.

Licences: the template itself is CC0. Choose your mod's licence (`license` in mod.json) and, if your
assets have another licence than your code, say so in the description and a LICENSE file.
