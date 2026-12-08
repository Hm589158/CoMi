# Streak HUD (example: UI mod)

- One overlay added with `api.ui.add_overlay(ctx, panel)`: it sits on the mods' layer above the
  game and is freed when the mod is turned off. Shown from `match.started` to `match.ended`.
- Settings: position (`enum`: under the timer, or a top corner below the HUD), text colour (`color`), best streak on/off (`bool`); a change applies
  at once (`_mod_setting_changed`).
- The best streak is saved in the mod's own store (`ctx.save`, slot `best`).
- `"network": "client"`: only this player's screen changes, LAN rooms are not split.
