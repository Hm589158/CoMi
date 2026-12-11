# Iron Frontier (total conversion)

Its own game on CoMI's engine, built with the platform only:

| Part | How |
|---|---|
| Main menu | `screens` override of `lobby` (`screens/menu.gd`): the end screen and every back button lead here |
| Armory | its own screen `iron_frontier:armory`; upgrades in `api.save.profile_data`; the mod's own service `iron_frontier.armory` |
| Siege mode | `modes` entry with `time_limit` 180, `kill_limit` 0; `mode.gd` (`on_died`, `result`) |
| Factions | wardens / raiders (`factions`, `api.factions.set_faction`) |
| Every bot a raider | brain `iron_frontier:raider` through `ctx.replace_service("comi.bot_brain", ...)` |
| Waves | Wave Kit when installed (`optional_services`, `ctx.when_service`), else its own |
| Meta game | currency `scrap`, track `rank`, achievements; hooks `actor.max_hp`, stat modifier `speed` |
| Game systems off | `comi.daily_missions`, `comi.tasks`, `comi.killstreak_voice`, `comi.bot_form` |

`"replaces": ["lobby"]` keeps a second total conversion from loading with it. Turn it off in the
Mod Manager (MODS on its menu) for the original game.
