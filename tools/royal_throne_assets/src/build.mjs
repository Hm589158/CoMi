// Builds every asset of the Royal Throne mod:
//   models/palace.glb   the hall, its static decoration and the prototypes Godot instances
//   models/king.glb, models/soldier.glb   rigged characters with their animation clips
//   data/layout.json    where every repeated prop stands, the ceremony's marks
//   audio/*.ogg         synthesised music, ambience and foley (see audio.mjs)
// Usage: node src/build.mjs [out_dir] [--only palace|chars|audio] [--q 0.5]
import fs from 'node:fs';
import path from 'node:path';
import * as G from './lib/geo.mjs';
import { makeMaterials, exportGLB } from './lib/export.mjs';
import { palaceSpecs } from './materials.mjs';
import * as Hall from './hall.mjs';
import * as Props from './props.mjs';
import * as T from './lib/textures.mjs';

const args = process.argv.slice(2);
const out = path.resolve(args.find((a) => !a.startsWith('--')) ?? '../../sdk/examples/royal_throne');
const only = args.includes('--only') ? args[args.indexOf('--only') + 1] : null;
const q = args.includes('--q') ? Number(args[args.indexOf('--q') + 1]) : 1;
fs.mkdirSync(path.join(out, 'models'), { recursive: true });
fs.mkdirSync(path.join(out, 'data'), { recursive: true });
const { THREE } = G;
const H = Hall.H;
const t0 = Date.now();
const log = (...a) => console.log(`[${((Date.now() - t0) / 1000).toFixed(1)}s]`, ...a);

const round = (v) => Math.round(v * 1000) / 1000;
const xf = (p, ry = 0, s = 1) => ({ p: p.map(round), ry: round(ry), s });

function layout() {
  const L = { version: 1, hall: { ...H } };
  L.columns = []; L.pilasters = []; L.torches = []; L.banners = [];
  for (const sx of [1, -1]) for (const z of H.COLS) {
    L.columns.push(xf([sx * H.COL_X, 0, z]));
    L.pilasters.push(xf([sx * H.NAVE, H.ENT[1], z], -sx * Math.PI / 2));
    L.banners.push(xf([sx * (H.COL_X - 0.62), 10.9, z], -sx * Math.PI / 2));
    L.torches.push(xf([sx * (H.COL_X - 0.55), 3.9, z], -sx * Math.PI / 2));
  }
  L.chandeliers = [-14, -2, 10, 22].map((z) => xf([0, H.CEIL - 0.6, z]));
  L.braziers = [1, -1].map((sx) => xf([sx * (H.DAIS_W + (H.STEP_N - 1) * 0.125 + 0.35), 1.36, H.DAIS_Z + 0.75]));
  L.windows = H.WIN_Z.map((z) => ({ z, y: [14.6, 18.8], aisle: [3, 10.2] }));
  L.throne = { seat: [0, H.DAIS_Y, H.THRONE_Z], facing: 0 };
  L.doors = { left: [-H.DOOR_W / 2, 0, H.DOOR_Z + 0.35], right: [H.DOOR_W / 2, 0, H.DOOR_Z + 0.35], vestibule: [0, 0, H.DOOR_Z + 6] };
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
  const h = Hall.hall(mats);
  const d = Hall.dais(mats);
  for (const kit of [h.floor, h.walls, h.deco, d.dais, d.carpet]) root.add(kit.build(mats));
  const protos = new THREE.Group(); protos.name = 'Protos'; root.add(protos);
  const add = (m, name) => { m.name = name; protos.add(m); };
  add(Hall.column(mats), 'Column');
  add(Hall.pilaster(mats, 5.5), 'Pilaster');
  add(Hall.pilaster(mats, 9.9), 'PilasterApse');
  for (const [name, fn] of Object.entries(Props.PROTOS)) add(fn(mats), name);
  for (const [name, fn] of Object.entries(Props.UNIQUE)) { const m = fn(mats); m.name = name; root.add(m); }
  let tris = 0; root.traverse((o) => { if (o.isMesh) tris += o.geometry.attributes.position.count / 3; });
  const bytes = await exportGLB(root, path.join(out, 'models/palace.glb'), { specs });
  log(`palace.glb ${(bytes / 1048576).toFixed(2)} MB, ${Math.round(tris / 1000)}k triangles`);
  const L = layout();
  L.apse_pilasters = h.apsePilasters.map((a) => xf(a.p, a.ry));
  L.flames = { chandelier: Props.CHANDELIER_FLAMES.map((p) => p.map(round)), torch: Props.TORCH_FLAME, brazier: Props.BRAZIER_FLAME };
  L.seat = round(H.DAIS_Y + Props.THRONE_SEAT);
  fs.writeFileSync(path.join(out, 'data/layout.json'), JSON.stringify(L, null, 1));
}

function fx() {
  fs.mkdirSync(path.join(out, 'textures'), { recursive: true });
  fs.writeFileSync(path.join(out, 'textures/light_shaft.png'), T.lightShaft(128, 256));
  fs.writeFileSync(path.join(out, 'textures/flame.png'), T.flame(128, 256));
  fs.writeFileSync(path.join(out, 'textures/dust.png'), T.dust(32));
  fs.writeFileSync(path.join(out, 'textures/smoke.png'), T.smoke(128));
}

const warn = console.warn; console.warn = (...a) => { if (!String(a[0]).includes('already non-indexed') && !String(a[0]).includes('normalized normal')) warn(...a); };
if (!only || only === 'palace') { await palace(); fx(); }
if (!only || only === 'chars') { const C = await import('./chars.mjs'); await C.buildAll(out, log, q); }
if (!only || only === 'audio') { const A = await import('./audio.mjs'); await A.buildAudio(out, log); }
log('done');
