# Neon Arsenal (example: content mod)

- `content.json`: two weapons (`neon_arsenal:plasma_carbine` from the MARAUDER row,
  `neon_arsenal:arc_pistol` from the pistol row), a suit (`neon_arsenal:neon_suit`) and a patch of
  one field of an original weapon. Everything is undone when the mod is turned off.
- `icon.png`: drawn for this example (CC0). Exported as `.pck` (or a pack `.zip`) it ships with its
  imported version; as a flat `.zip` the game reads the raw PNG.

The items are saved by id in the player's profile. Turn the mod off and the game parks them; turn it
on again and they come back. `neon_arsenal_plus` builds on this mod.
