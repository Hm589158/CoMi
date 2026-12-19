// Writes a contact sheet of every texture's albedo to the folder given (for review).
import fs from 'node:fs';
import * as T from './lib/textures.mjs';
import { previewPNG } from './lib/image.mjs';
const out = process.argv[2];
fs.mkdirSync(out, { recursive: true });
const list = { floor: () => T.floorMarble(512), wall: () => T.wallStone(512), verde: () => T.marble('verde', 256), rose: () => T.marble('rose', 256),
  carpet: () => T.carpet(256, 256), gold: () => T.gold(256), mosaic: () => T.mosaic(256), oak: () => T.oak(256, 512),
  banner: () => T.heraldry(256, 512), tapestry: () => T.heraldry(512, 768, { field: 0x3a0f5c, field2: 0x1f0633, rays: true, cy: 0.5, scale: 0.9 }),
  rose_window: () => T.roseWindow(512), quarry: () => T.quarryGlass(128, 256), coffer: () => T.coffer(256), ermine: () => T.ermine(256) };
for (const [k, f] of Object.entries(list)) {
  const t0 = Date.now(); const r = f();
  fs.writeFileSync(`${out}/${k}.png`, previewPNG(r.raw));
  if (r.emissive) fs.writeFileSync(`${out}/${k}_emis.jpg`, r.emissive);
  console.log(k, Date.now() - t0, 'ms', r.albedo.length, 'bytes');
}
