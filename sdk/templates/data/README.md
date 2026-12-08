# {{name}} (data mod)

`content.json` lists changes per registry (see `docs/api/registries.md`):

- `entries`: new entries in this mod's namespace (`{{id}}:rifle`). Weapons and avatars start from an
  original row named by `base` (default `weapon_001` / `epuip_002`) and change only the fields given.
- `patches`: change some fields of an existing entry (deep merge).
- `overrides`: replace an entry entirely. `removes`: hide entries.

Everything is undone when the mod is turned off. Check and pack it:

    godot --headless --path . --script tools/mod_cli.gd -- validate {{id}}
    godot --headless --path . --script tools/mod_cli.gd -- export {{id}} zip
