# Nemesis

The bot that kills you becomes your named Nemesis: it remembers, grows a new trait each time it wins,
and comes back in later matches until you take it down.

| What | How |
|---|---|
| Remembered between matches | `api.save.profile_data(ctx)` (inside the player's profile) |
| Traits other mods can add | its own registry `nemesis.traits` (`ctx.register("nemesis.traits", ...)`) |
| Change how it rises | its own hook point `nemesis.promote` |
| Last Stand trait | hook `actor.death` (BEFORE: keeps it alive once) |
| Stat traits | `api.stats.add_modifier` |
| Burning Rounds | `actor.damaged` + `api.status.apply(target, "burn")` |
| It returns | `api.entity.spawn_bot`, `api.ai.attack` |
| Reward | currency `nemesis:trophies`, achievement `nemesis:slayer` |
| With Shadow Army | optional service `shadow_army.legion`: your shadows go for it |
