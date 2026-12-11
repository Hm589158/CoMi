# Tower Defense

A play mode built with the platform only. Pick **Tower Defense** on the lobby's mode card.

| What | How |
|---|---|
| No deathmatch bots, no clock | mode entry `"bots": false, "time_limit": 0, "kill_limit": 0` |
| Waves of creeps | the **Wave Kit** service (`"services": {"wave_kit.waves": "^1"}`), unit types added to its registry `wave_kit.unit_types` |
| Creeps fight everyone | faction `tower_defense:creeps` with `"team": -1` |
| Creeps walk to the core | brain `tower_defense:creep` (`roam_goal`) |
| Core and towers | entities (`api.world.spawn_entity`), `api.world.line_of_sight`, `api.combat.damage` |
| Gold and BUILD (key B) | currency `tower_defense:gold`, ability `tower_defense:build` |
| Win / lose | `wave_kit.all_cleared` event, `api.world.end_match` |
