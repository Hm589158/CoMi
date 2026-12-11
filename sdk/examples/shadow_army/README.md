# Shadow Army

The enemies you take down rise again as your shadows. Built with the platform only:

| What | How |
|---|---|
| Shadows on your side | `factions` entry `shadow_army:shadows` (patched to your team at match start) |
| They follow and guard you | brain `shadow_army:shadow` (`extends BotBrain`), `api.ai.follow` |
| Weaker, faster | status effect `shadow_army:shade` (stat modifiers) |
| They fade | component `shadow_tag.gd` (`ModComponent`) on each shadow, `api.entity.despawn` |
| COMMAND (key C / HUD button) | ability `shadow_army:command` |
| Legion achievement | counter `shadow_army:raised`, achievement `shadow_army:legion` |
| Other mods can use the army | service `shadow_army.legion` (`count`, `shadows`, `attack_all`, `raise`) |
