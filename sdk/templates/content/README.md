# {{name}} (content mod)

Data (`content.json`) plus your own assets. Two ways to ship them:

- **.zip (flat)**: raw files (png/jpg/webp/svg, ogg/wav/mp3, glb/gltf) next to mod.json. The game
  reads them as they are (`ctx.load_resource` in a script mod, or paths in your data).
- **.pck / .zip (pack)**: after the SDK imported your assets (open the project in the editor, or
  `godot --path . --import`), `export {{id}} pck` packs them with their imported versions; the
  game mounts the pack at `res://mods/{{id}}/`. Use this for scenes (.tscn), materials (.tres)
  and models with materials. Scenes and resources must not carry scripts in a content mod.

Never put assets extracted from the original game in a mod you share: refer to the game's own files
by their `res://` path instead (see LICENSING.md).
