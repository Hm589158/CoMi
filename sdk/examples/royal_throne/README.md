# Royal Throne

A cinematic royal experience: you are the king, on his throne in a great marble hall. The doors
open, a company of your guard marches in step up the red carpet, halts before you, salutes, kneels
and bows; you raise your sceptre and bid them rise; they face about and march out, the doors close
and the next company forms up, in another formation, at another pace. No combat, no goals.

Open it from the **ROYAL THRONE** button on the main menu (`menu_entries`), which opens the
screen `royal_throne:hall` (`screens`, `hall.gd`). **BACK** (or Esc) returns to the main menu.

## What is in it

| Part | File | How |
|---|---|---|
| The hall | `models/palace.glb`, `palace.gd` | nave of fluted verde-marble columns with gilt capitals, coffered ceiling, clerestory and stained glass, rose window, apse with a mosaic half-dome and a tapestry, dais of eight steps, throne under a canopy, great oak doors; columns, pilasters, banners, torches, chandeliers and braziers are prototypes instanced with `MultiMesh` from `data/layout.json` |
| Light | `palace.gd`, `fx.gd` | warm sun through the windows (shadows), chandeliers, braziers and torches that flicker, a spot on the throne, daylight through the doors when they open; light shafts, dust in the air, flames, sparks and smoke; ACES, glow, fog, a reflection probe on high |
| The guard | `models/soldier.glb` | rigged plate armour, close helm with plume and circlet, tabard with the royal arms, cape, sword and halberd; clips `march`, `mark_time`, `stand`, `guard_idle`, `salute`, `kneel`, `kneel_idle`, `rise`; two LODs |
| The king | `models/king.glb` | crown, gilded armour, ermine capelet, purple mantle, sceptre, seated; clips `sit_idle`, `sit_nod`, `sit_raise`, `sit_greet`; two LODs |
| The ceremony | `ceremony.gd` | five formations (column of twos, column of fours, deploying into line, wedge, guard of honour), 4 to 24 men; one clip for the whole company so every step, salute and genuflection is in unison; each man's path brings him onto his mark at the same moment |
| The camera | `cinema.gd` | cinematic (a director cutting between composed shots), the king's eyes, free orbit |
| Sound | `audio/*.ogg`, `sound.gd` | royal anthem (strings, horns, trombones, timpani, field drum), fanfare, doors, steps, armour, salute, kneeling, torches; a large-hall reverb bus added while the screen is open |

## Settings

| Key | Default | |
|---|---|---|
| `soldiers` | 12 | men per company (4..24) |
| `quality` | auto | low / medium / high (auto: medium on phones, high elsewhere): lights, shadows, particles, MSAA, resolution scale, LOD distance |
| `music` | 80 | music volume |
| `camera` | cinematic | cinematic / king / free (the CAMERA button cycles them) |
| `letterbox` | true | cinema bars in the cinematic camera |

## Mobile

Repeated props are `MultiMesh` instances sharing one material set; characters switch to a light body
past a distance that depends on the quality; low quality turns off the sun's shadows and the torch
lights, uses FXAA and 80 % resolution; the soldiers are made once and reused for every company.
Everything the screen changes (viewport anti-aliasing and scale, the audio bus) is put back when it
closes.

## Assets

Every model, texture, animation and sound is made in code by `tools/royal_throne_assets` (Node,
Three.js, GLTFExporter; see its README); nothing is hand-made or downloaded. `models/` holds a
`.gdignore`: the models are read at runtime from the glTF files (`GLTFDocument`), in a folder, a zip
or a pack alike.

Tested by `tools/royal_throne_test.gd` (in the game repo).
