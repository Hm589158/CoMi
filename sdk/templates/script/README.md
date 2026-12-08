# {{name}} (script mod)

`main.gd` is the entry. What a script mod can use:

- `ctx.modify / before / replace / after(hook, func)`: take part in the game's operations (`docs/api/hooks.md`).
- `ctx.on(event, func)`: hear what happens (`docs/api/events.md`); `ctx.emit("{{id}}.something", {...})` for your own.
- `ctx.register / patch / override / remove(registry, ...)`: content (`docs/api/registries.md`).
- `ctx.api`: player, combat, entity, world, inventory, skills, stats, quest, ui, save, audio, input, content.
- `ctx.save.save_slot(dict, "name")` / `load_slot`: your own versioned save in `user://mod_data/{{id}}/`.
- `ctx.setting(key)`: the settings declared in mod.json, changed by the player in the Mod Manager.

The player must TRUST a script mod before it runs. GDScript has no sandbox: say plainly in your
description what the mod does.
