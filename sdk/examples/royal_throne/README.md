# Royal Throne

A cinematic royal experience in the game's own style: you are the king, in gold armour, crowned and
holding a sceptre, on a golden throne at the end of a great hall. The blast doors slide open, a
company of your guard marches in step up the red carpet, halts before you, salutes, kneels and
bows; you raise your sceptre and bid them rise; they face about and march out, the doors close and
the next company forms up, in another livery, another formation, at another pace. No combat, no
goals.

Open it from the **ROYAL THRONE** button on the main menu (`menu_entries`), which opens the
screen `royal_throne:hall` (`screens`, `hall.gd`). **BACK** (or Esc) returns to the main menu.

## What is in it

| Part | File | How |
|---|---|---|
| The hall | `models/palace.glb`, `palace.gd` | built in the shapes of the game's maps (chamfered windows and frames, octagonal pillars, hexagonal ceiling lamps, sliding doors, cyan light strips) and dressed in the game's own map textures: materials named `Game_<texture>` are bound at run time to `res://Assets/Texture2D/<texture>.png`. A royal layer in the same flat, painted manner: gold trims, a crimson carpet, navy banners with the crown, the royal emblem over the doors, a golden throne with a halo. Columns, wall ribs, banners, light bars, halo lamps and energy pylons are prototypes instanced with `MultiMesh` from `data/layout.json` |
| Light | `palace.gd`, `fx.gd` | bright and clean like the game's levels: sun through the windows (shadows), cool lamps, cyan light bars and pylons, a gold spot on the throne, daylight through the doors when they open; light shafts, dust in the air, energy flames and sparks; ACES, glow, a little haze, a reflection probe on high |
| The guard | `troops.gd`, `drill.gd` | the game's own suits and rifles on the game's biped, dyed in dress liveries by a lit shader (deep colour, armour, gold trim, glowing visor): ivory, crimson, royal blue, emerald, imperial purple, silver; the guards of the throne in obsidian. The game has no march, salute or genuflection: `drill.gd` builds them (`march`, `mark_time`, `stand`, `guard_idle`, `salute`, `kneel`, `kneel_idle`, `rise`) from the game's rifle-at-rest stance with joint turns and two-bone IK |
| The king | `troops.gd`, `drill.gd`, `models/regalia.glb` | a game suit in the sovereign livery (gold armour, crimson, warm gold visor), seated (`sit_idle`, `sit_nod`, `sit_raise`, `sit_greet`), the crown on his helmet and the sceptre in his hand |
| The ceremony | `ceremony.gd` | five formations (column of twos, column of fours, deploying into line, wedge, guard of honour), 4 to 24 men; one clip for the whole company so every step, salute and genuflection is in unison; each man's path brings him onto his mark at the same moment |
| The camera | `cinema.gd` | cinematic (a director cutting between composed shots), the king's eyes, free orbit |
| Sound | `audio/*.ogg`, `sound.gd` | royal anthem (strings, horns, trombones, timpani, field drum), fanfare, the sliding blast doors, steps, armour, salute, kneeling; a large-hall reverb bus added while the screen is open |

## Settings

| Key | Default | |
|---|---|---|
| `soldiers` | 12 | men per company (4..24) |
| `quality` | auto | low / medium / high (auto: medium on phones, high elsewhere): lights, shadows, particles, MSAA, resolution scale, weapon draw distance |
| `music` | 80 | music volume |
| `camera` | cinematic | cinematic / king / free (the CAMERA button cycles them) |
| `letterbox` | true | cinema bars in the cinematic camera |

## Mobile

The hall is about 11 000 triangles; repeated props are `MultiMesh` instances sharing one material
set, and the big textures are the game's own. A new company is dressed a few men a frame; low
quality turns off the shadows and the column lights, uses FXAA and 80 % resolution. Everything the
screen changes (viewport anti-aliasing and scale, the audio bus) is put back when it closes.

## Assets

The hall, the regalia, the royal textures and every sound are made in code by
`tools/royal_throne_assets` (Node, Three.js, GLTFExporter; see its README); the characters, weapons
and map textures are the game's. `models/` holds a `.gdignore`: the models are read at runtime from
the glTF files (`GLTFDocument`), in a folder, a zip or a pack alike.

Tested by `tools/royal_throne_test.gd` (in the game repo).
