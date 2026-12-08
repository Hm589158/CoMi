# Veteran Ranks (example: progression mod)

- Counts the player's kills over all matches (`actor.died`); ranks RECRUIT, SOLDIER (25), VETERAN
  (100), ELITE (300), LEGEND (1000). A new rank pays crystals once (`api.player.add_crystal`) and
  sends the mod's own event `veteran_ranks.rank_up`.
- `progression.exp_gain`: +5% experience per rank (setting).
- Its save is versioned: `"save_version": 2` in mod.json and `ctx.save.add_migration(1, ...)` turn
  the 1.0 data (`{"kills"}`) into the 1.1 shape. Updating the mod over 1.0 keeps the player's kills.
