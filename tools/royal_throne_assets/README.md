# Royal Throne assets

Builds the assets of the Royal Throne mod (`sdk/examples/royal_throne`) in code: no hand-made or
downloaded models, textures or sounds. The hall is shaped like the game's maps and wears the game's
own map textures (bound by the mod at run time); the characters are the game's own suits.

```
npm ci
node src/build.mjs ../../sdk/examples/royal_throne                # everything
node src/build.mjs ../../sdk/examples/royal_throne --only palace  # or audio
```

`--q` scales the royal textures (they are already small). Needs Node 22 and, for the sounds,
`ffmpeg` with libvorbis.

| File | What |
|---|---|
| `src/scifi.mjs` | the hall in the game's style (side walls with the painted band and chamfered windows, clerestory, lamp ceilings, the door wall with the royal emblem, the faceted apse, the vestibule), the dais and carpet, the throne, the sliding door leaves, the apse banner, the prototypes (column, wall rib, halo lamp, light bar, banner, energy pylon) and the regalia (crown, sceptre). Materials named `Game_<texture>` carry no image: the mod binds them to `res://Assets/Texture2D/<texture>.png` |
| `src/royal_tex.mjs`, `src/materials.mjs` | the royal layer's textures (carpet, banner, emblem, gold), painted flat like the game's art, and every material of the hall |
| `src/lib/noise.mjs`, `image.mjs`, `shapes.mjs`, `fxtex.mjs` | noise, texture baking (albedo, normal, roughness/metal/AO, emission), 2D shapes for the heraldry, the atmosphere's sprites (light shaft, energy flame, dust) |
| `src/lib/geo.mjs` | geometry helpers (lathes, sweeps, boxes, UV projection) and `Kit`: one multi-material mesh per part |
| `src/lib/export.mjs` | `GLTFExporter` to GLB, then glTF-Transform puts the baked textures on the materials |
| `src/audio.mjs` | synthesised sound: the anthem (strings, horns, trombones, timpani, field drum, reverb), fanfare, the sliding blast doors, steps, armour, salute, kneeling, ambience; encoded to Ogg Vorbis |
| `src/build.mjs` | writes `models/palace.glb`, `models/regalia.glb`, `data/layout.json` (where the instanced props and the ceremony's marks are), `textures/*.png`, `audio/*.ogg` |
| `src/preview_textures.mjs` | writes the royal textures as images to look at them |

The folder holds a `.gdignore`: the game project does not import it.
