# Royal Throne assets

Builds every asset of the Royal Throne mod (`sdk/examples/royal_throne`) in code: no hand-made or
downloaded models, textures or sounds.

```
npm ci
node src/build.mjs ../../sdk/examples/royal_throne --q 0.5        # everything
node src/build.mjs ../../sdk/examples/royal_throne --only palace  # or chars, audio
```

`--q` scales the texture sizes (0.5 is what the mod ships: phones). Needs Node 22 and, for the sounds,
`ffmpeg` with libvorbis.

| File | What |
|---|---|
| `src/lib/noise.mjs`, `image.mjs`, `textures.mjs` | procedural PBR textures (albedo, normal, roughness/metal/AO, emission): marble, stone, carpet, gold, mosaic, oak, heraldry, rose window, glass, coffers, brushed steel, mail, cloth, leather, ermine, flames, light shafts, dust, smoke |
| `src/lib/geo.mjs`, `shapes.mjs` | geometry helpers (lathes, sweeps along paths with mouldings, rounded boxes, UV projection) and `Kit`: one multi-material mesh per part |
| `src/hall.mjs`, `props.mjs` | the hall, the dais and carpet, the throne, the canopy, the tapestry, the doors; columns, pilasters, chandeliers, torches, banners and braziers as prototypes |
| `src/lib/rig.mjs`, `chars.mjs` | skeleton, skinning (`SkinKit`), two-bone IK and clip sampling; the guard and the king with two LODs and their clips (march, salute, kneel, rise, seated idle and gestures...) |
| `src/lib/export.mjs` | `GLTFExporter` to GLB, then glTF-Transform puts the baked textures on the materials |
| `src/audio.mjs` | synthesised sound: the anthem (strings, horns, trombones, timpani, field drum, reverb), fanfare, doors, steps, armour, salute, kneeling, ambience; encoded to Ogg Vorbis |
| `src/build.mjs` | writes `models/*.glb`, `data/layout.json` (where the instanced props and the ceremony's marks are), `textures/*.png`, `audio/*.ogg` |
| `src/preview_textures.mjs` | writes the textures as images to look at them |

The folder holds a `.gdignore`: the game project does not import it.
