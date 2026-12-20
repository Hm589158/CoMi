// Writes a contact sheet of the royal textures' albedo to the folder given (for review).
import fs from 'node:fs';
import * as R from './royal_tex.mjs';
import { previewPNG } from './lib/image.mjs';
const out = process.argv[2];
fs.mkdirSync(out, { recursive: true });
const list = { carpet: () => R.carpet(256, 512), banner: () => R.banner(256, 640), emblem: () => R.emblem(512), gold: () => R.gold(256) };
for (const [k, f] of Object.entries(list)) {
  const r = f();
  fs.writeFileSync(`${out}/${k}.png`, previewPNG(r.raw));
  if (r.emissive) fs.writeFileSync(`${out}/${k}_emis.jpg`, r.emissive);
  console.log(k, r.albedo.length, 'bytes');
}
