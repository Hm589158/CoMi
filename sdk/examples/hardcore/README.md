# Hardcore Rules (example: system mod)

Three hook points change rules every mode uses: `combat.damage_taken` (x1.5 by default),
`actor.max_shield` (0 with "No shields") and `match.rewards` (+50% gold for a win). The settings are
read on every call, so a change in the Mod Manager applies at once.

- `"network": "content"`: LAN rooms check that everyone runs the same version.
- `"replaces": ["damage_rules"]`: another mod replacing `damage_rules` conflicts with this one; the
  one later in the player's order is blocked.
