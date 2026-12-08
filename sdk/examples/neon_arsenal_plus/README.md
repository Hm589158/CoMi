# Neon Arsenal Plus (example: dependency)

`"dependencies": {"neon_arsenal": "^1.0"}`: the game loads Neon Arsenal first and blocks this mod
(with the reason) when Neon Arsenal is missing, turned off, outside 1.x or blocked itself.
`"optional_dependencies": {"hardcore": "^1"}` only orders the load: after Hardcore Rules if present.

`plasma_carbine_mk2` names `neon_arsenal:plasma_carbine` as its `base`, and the patch changes a
field of the other mod's entry: both are undone with this mod.
