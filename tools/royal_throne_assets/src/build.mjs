// Builds every asset of the Royal Throne mod:
//   models/palace.glb   the hall, its static decoration and the prototypes Godot instances
//   models/regalia.glb  the king's crown and sceptre
//   data/layout.json    where every repeated prop stands, the ceremony's marks
//   textures/*.png      the atmosphere's sprites (light shafts, energy flames, dust)
//   audio/*.ogg         synthesised music, ambience and foley (see audio.mjs)
// The characters are the game's own suits and weapons, dressed by the mod at run time.
// Usage: node src/build.mjs [out_dir] [--only palace|audio] [--q 0.5]
import fs from 'node:fs';
import path from 'node:path';
import * as G from './lib/geo.mjs';
import { makeMaterials, exportGLB } from './lib/export.mjs';
import { palaceSpecs } from './materials.mjs';
import * as S from './scifi.mjs';
import * as T from './lib/fxtex.mjs';

const args = process.argv.slice(2);
const here = path.dirname(new URL(import.meta.url).pathname);
const out = path.resolve(args.find((a) => !a.startsWith('--') && !/^[\d.]+$/.test(a) && a !== 'palace' && a !== 'audio') ?? path.join(here, '../../../sdk/examples/royal_throne'));
const only = args.includes('--only') ? args[args.indexOf('--only') + 1] : null;
const q = args.includes('--q') ? Number(args[args.indexOf('--q') + 1]) : 1;
fs.mkdirSync(path.join(out, 'models'), { recursive: true });
fs.mkdirSync(path.join(out, 'data'), { recursive: true });
const { THREE } = G;
const H = S.H;
const t0 = Date.now();
const log = (...a) => console.log(`[${((Date.now() - t0) / 1000).toFixed(1)}s]`, ...a);

const round = (v) => Math.round(v * 1000) / 1000;
const xf = (p, ry = 0, s = 1) => ({ p: p.map(round), ry: round(ry), s });

function layout(apseRibs) {
  const L = { version: 2, hall: { ...H } };
  L.columns = []; L.pilasters = []; L.torches = []; L.banners = [];
  for (const sx of [1, -1]) {
    for (const z of H.COLS) {
      L.columns.push(xf([sx * H.COL_X, 0, z]));
      L.pilasters.push(xf([sx * H.W, 0, z], -sx * Math.PI / 2));
      L.torches.push(xf([sx * (H.COL_X - 0.58), 3.2, z], -sx * Math.PI / 2));
    }
    for (const z of H.WIN_Z) if (z > H.Z0 + 4) L.banners.push(xf([sx * (H.COL_X - 0.9), H.ENT[0] - 0.05, z], -sx * Math.PI / 2));
  }
  L.apse_pilasters = apseRibs.map((a) => xf(a.p, a.ry));
  L.chandeliers = [-14, -2, 10, 22].map((z) => xf([0, H.CEIL - 0.6, z]));
  L.braziers = [1, -1].map((sx) => xf([sx * (H.DAIS_W + (H.STEP_N - 1) * 0.125 + 0.35), 1.28, H.DAIS_Z + 0.75]));
  L.windows = H.WIN_Z.map((z) => ({ z, y: H.HIGH_WIN, aisle: H.LOW_WIN }));
  // the king's root stands on the footstool; his hips drop sit_drop onto the cushion
  L.throne = { seat: [0, round(H.DAIS_Y + S.FOOTSTOOL), H.THRONE_Z], facing: 0, sit_drop: 0.2 };
  L.doors = { left: [-H.DOOR_W / 4, 0, H.DOOR_Z + 0.6], right: [H.DOOR_W / 4, 0, H.DOOR_Z + 0.6], slide: H.DOOR_SLIDE, vestibule: [0, 0, H.DOOR_Z + 6] };
  L.flames = { chandelier: S.CHANDELIER_FLAMES, torch: S.TORCH_FLAME, brazier: S.BRAZIER_FLAME, tint: [0.35, 0.9, 1.0] };
  // the companies form up in the vestibule (enter_z .. vestibule_end), march in and halt with their
  // front rank on halt_z; the guards of the throne stand beside it and at the foot of the stairs
  L.ceremony = {
    halt_z: H.DAIS_Z + 4.2, enter_z: H.DOOR_Z + 3, vestibule_end: H.DOOR_Z + H.WALL_T + 23.5, door_w: H.DOOR_W, spacing: 1.5,
    guards: [[-2.8, H.DAIS_Y, H.THRONE_Z + 1.2], [2.8, H.DAIS_Y, H.THRONE_Z + 1.2], [-5.3, 0, H.DAIS_Z + 1.2], [5.3, 0, H.DAIS_Z + 1.2]],
  };
  return L;
}

async function palace() {
  const specs = palaceSpecs(q);
  log('textures baked');
  const mats = makeMaterials(specs);
  const root = new THREE.Group(); root.name = 'Palace';
  const h = S.hall();
  const d = S.dais();
  for (const kit of [h.floor, h.walls, h.deco, h.glow, d.dais, d.glow, d.carpet, S.apseBanner()]) root.add(kit.build(mats));
  const protos = new THREE.Group(); protos.name = 'Protos'; root.add(protos);
  const add = (kit, name) => { const m = kit.build(mats); m.name = name; protos.add(m); };
  add(S.column(), 'Column');
  add(S.pilaster(H.AISLE), 'Pilaster');
  add(S.pilaster(12.6 - H.DAIS_Y), 'PilasterApse');
  add(S.chandelier(), 'Chandelier');
  add(S.torch(), 'Torch');
  add(S.banner(), 'Banner');
  add(S.brazier(), 'Brazier');
  const throne = S.throne().build(mats); throne.name = 'Throne'; throne.position.set(0, H.DAIS_Y, H.THRONE_Z); root.add(throne);
  for (const side of [-1, 1]) {
    const leaf = S.doorLeaf(side).build(mats); leaf.name = side < 0 ? 'DoorL' : 'DoorR';
    leaf.position.set(side * H.DOOR_W / 4, 0, H.DOOR_Z + 0.6); root.add(leaf);
  }
  let tris = 0; root.traverse((o) => { if (o.isMesh) tris += o.geometry.attributes.position.count / 3; });
  const bytes = await exportGLB(root, path.join(out, 'models/palace.glb'), { specs });
  log(`palace.glb ${(bytes / 1048576).toFixed(2)} MB, ${Math.round(tris / 1000)}k triangles`);
  fs.writeFileSync(path.join(out, 'data/layout.json'), JSON.stringify(layout(h.apseRibs), null, 1));

  const reg = new THREE.Group(); reg.name = 'Regalia';
  const { crown, sceptre } = S.regalia();
  const c = crown.build(mats); c.name = 'Crown'; reg.add(c);
  const sp = sceptre.build(mats); sp.name = 'Sceptre'; reg.add(sp);
  const rb = await exportGLB(reg, path.join(out, 'models/regalia.glb'), { specs });
  log(`regalia.glb ${(rb / 1024).toFixed(0)} KB`);
}

function fx() {
  fs.mkdirSync(path.join(out, 'textures'), { recursive: true });
  fs.writeFileSync(path.join(out, 'textures/light_shaft.png'), T.lightShaft(128, 256));
  fs.writeFileSync(path.join(out, 'textures/flame.png'), T.flame(128, 256));
  fs.writeFileSync(path.join(out, 'textures/dust.png'), T.dust(32));
}

const warn = console.warn; console.warn = (...a) => { if (!String(a[0]).includes('already non-indexed') && !String(a[0]).includes('normalized normal')) warn(...a); };
if (!only || only === 'palace') { await palace(); fx(); }
if (!only || only === 'audio') { const A = await import('./audio.mjs'); await A.buildAudio(out, log); }
log('done');
