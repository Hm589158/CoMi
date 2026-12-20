// The throne hall in the game's own style: CoMI's maps are hand-painted sci-fi interiors (blue-grey
// metal panels, cyan light strips, chamfered frames, hexagonal ceiling lights, sliding doors).
// The hall wears the game's own textures (materials named Game_<texture>, which the mod's
// palace.gd binds at run time to res://Assets/Texture2D/<texture>.png), and adds a royal layer in
// the same flat, painted manner: gold trims, a crimson carpet, navy banners, a golden throne.
// Godot coordinates: +Y up, the doors at +Z, the throne at -Z.
import * as G from './lib/geo.mjs';
const { THREE } = G;
const V3 = THREE.Vector3;

export const H = {
  W: 12, NAVE: 7.6, Z0: -30, Z1: 30,
  COLS: [-24, -18, -12, -6, 0, 6, 12, 18, 24], COL_X: 8, COL_H: 12,
  ENT: [12, 13.9], CLERE: 20, CEIL: 20.6, AISLE: 13.4,
  WIN_Z: [-27, -21, -15, -9, -3, 3, 9, 15, 21, 27],
  APSE_R: 7, DOOR_W: 6, DOOR_H: 9, DOOR_Z: 30, WALL_T: 1.2,
  STEP_N: 8, RISE: 0.2, TREAD: 0.45, DAIS_Z: -19.5, DAIS_W: 6.5,
  THRONE_Z: -26.4, CARPET_W: 4,
};
H.DAIS_Y = H.STEP_N * H.RISE;
H.DAIS_TOP_Z = H.DAIS_Z - (H.STEP_N - 1) * H.TREAD;
H.BAND = 4.5;                 // the painted wall band (level_02_a01_03) from the floor
H.LOW_WIN = [5.4, 10.4];      // side-wall windows
H.HIGH_WIN = [14.6, 17.8];    // clerestory windows
H.DOOR_SLIDE = 3.05;          // how far each door leaf slides into the wall

// the game's textures this hall wears
export const GAME = {
  floor: 'Game_CoM_Halo_level_02_a01_01',
  band: 'Game_CoM_Halo_level_02_a01_03',
  metal: 'Game_CoM_Halo_level_04_06',
  pillar: 'Game_CoM_Halo_level_04_08',
  door: 'Game_CoM_Halo_level_04_03',
  lamp: 'Game_CoM_Halo_level_04_04',
  panel: 'Game_CoM_Halo_level_04_02',
  sky: 'Game_CoM_Halo_morning_sky01',
};

// ---------------------------------------------------------------- helpers
// an extruded 2D shape placed with a basis: e1 = shape x, e2 = shape y, e3 = extrusion direction
function place(shape, depth, origin, e1, e2, e3, seg = 8) {
  const g = new THREE.ExtrudeGeometry(shape, { depth, bevelEnabled: false, curveSegments: seg }).toNonIndexed();
  const m = new THREE.Matrix4().makeBasis(new V3(...e1), new V3(...e2), new V3(...e3)).setPosition(new V3(...origin));
  g.applyMatrix4(m);
  if (m.determinant() < 0) G.flipFaces(g);
  g.computeVertexNormals();
  return g;
}
// a chamfered rectangle (corner cut c) as a point list, counter-clockwise
const chamfer = (cx, y0, w, y1, c, cb = 0) => [
  [cx - w / 2 + cb, y0], [cx + w / 2 - cb, y0], [cx + w / 2, y0 + cb], [cx + w / 2, y1 - c], [cx + w / 2 - c, y1],
  [cx - w / 2 + c, y1], [cx - w / 2, y1 - c], [cx - w / 2, y0 + cb],
].filter((p, i, a) => i === 0 || Math.hypot(p[0] - a[i - 1][0], p[1] - a[i - 1][1]) > 1e-6);
const toPath = (pts, path = new THREE.Path()) => { path.moveTo(...pts[0]); for (const p of pts.slice(1)) path.lineTo(...p); path.lineTo(...pts[0]); return path; };
const toShape = (pts) => toPath(pts, new THREE.Shape());
// a bar (box) from a to b, w wide across, d deep along n (out of the surface it lies on)
function bar(a, b, w, d, n, inset = 0) {
  const A = new V3(...a), B = new V3(...b), t = B.clone().sub(A), L = t.length(); t.normalize();
  const N = new V3(...n).normalize(), u = N.clone().cross(t);
  const g = G.box(L + inset, w, d);
  const m = new THREE.Matrix4().makeBasis(t, u, N).setPosition(A.clone().add(B).multiplyScalar(0.5).add(N.clone().multiplyScalar(d / 2)));
  g.applyMatrix4(m);
  return g;
}
// bars along a closed 2D outline lying on a wall: o + e1*x + e2*y, n = out of the wall
function frame(k, mat, pts, o, e1, e2, n, w, d, off = 0) {
  const P = ([x, y]) => [o[0] + e1[0] * x + e2[0] * y + n[0] * off, o[1] + e1[1] * x + e2[1] * y + n[1] * off, o[2] + e1[2] * x + e2[2] * y + n[2] * off];
  for (let i = 0; i < pts.length; i++) k.add(mat, G.boxUV(bar(P(pts[i]), P(pts[(i + 1) % pts.length]), w, d, n, w * 0.4), 1));
}
// a flat quad with explicit UVs: corners c00 (u0,v0 at bottom-left) ...; pts in 3D
function quad(p0, p1, p2, p3, [u0, v0, u1, v1] = [0, 1, 1, 0]) {
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute([...p0, ...p1, ...p2, ...p0, ...p2, ...p3], 3));
  g.setAttribute('uv', new THREE.Float32BufferAttribute([u0, v0, u1, v0, u1, v1, u0, v0, u1, v1, u0, v1], 2));
  g.computeVertexNormals();
  return g;
}
// a quad under a ceiling at height y (faces down): x0 < x1, z0 < z1
const ceilQuad = (x0, x1, z0, z1, y, uv) => quad([x0, y, z0], [x1, y, z0], [x1, y, z1], [x0, y, z1], uv);
// a quad on a wall: centre c, half sizes, e1/e2 axes (the face looks along e1 x e2)
const wallQuad = (c, e1, e2, hw, hh, uv) => {
  const at = (x, y) => [c[0] + e1[0] * x + e2[0] * y, c[1] + e1[1] * x + e2[1] * y, c[2] + e1[2] * x + e2[2] * y];
  return quad(at(-hw, -hh), at(hw, -hh), at(hw, hh), at(-hw, hh), uv);
};
// vertical faces: u along the wall every `su` metres, v down from y = top over `sv` metres
function wallUV(g, axis, su, sv, top, u0 = 0) {
  g = g.index ? g.toNonIndexed() : g;
  const p = g.attributes.position, uv = new Float32Array(p.count * 2);
  for (let i = 0; i < p.count; i++) {
    uv[i * 2] = ((axis === 'z' ? p.getZ(i) : p.getX(i)) - u0) / su;
    uv[i * 2 + 1] = (top - p.getY(i)) / sv;
  }
  g.setAttribute('uv', new THREE.BufferAttribute(uv, 2));
  return g;
}
const octo = (r) => [...Array(8)].map((_, i) => { const a = (i + 0.5) * Math.PI / 4; return [Math.cos(a) * r, Math.sin(a) * r]; });
// an octagonal prism along Y with u around each face mapped to [u0, u1], v down every sv metres
function prism(r, y0, y1, [u0, u1] = [0, 1], sv = 4, n = 8) {
  const pos = [], uv = [];
  const pts = [...Array(n)].map((_, i) => { const a = (i + 0.5) * Math.PI * 2 / n; return [Math.cos(a) * r, Math.sin(a) * r]; });
  for (let i = 0; i < n; i++) {
    const [ax, az] = pts[i], [bx, bz] = pts[(i + 1) % n];
    const q = [[bx, y0, bz], [ax, y0, az], [ax, y1, az], [bx, y1, bz]];
    const vt = (y1 - y0) / sv;
    pos.push(...q[0], ...q[1], ...q[2], ...q[0], ...q[2], ...q[3]);
    uv.push(u0, vt, u1, vt, u1, 0, u0, vt, u1, 0, u0, 0);
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
  g.computeVertexNormals();
  return g;
}
// a flat octagonal slab (cap) at height y, thickness t
const slab = (r, y, t, n = 8) => {
  const s = toShape([...Array(n)].map((_, i) => { const a = (i + 0.5) * Math.PI * 2 / n; return [Math.cos(a) * r, Math.sin(a) * r]; }));
  return G.boxUV(place(s, t, [0, y, 0], [1, 0, 0], [0, 0, -1], [0, 1, 0]), 1);
};
const ring = (r, y, t, w, n = 8) => {
  const s = toShape(octo(r + w)); s.holes.push(toPath(octo(r)));
  return place(s, t, [0, y, 0], [1, 0, 0], [0, 0, -1], [0, 1, 0]);
};

// ---------------------------------------------------------------- the hall shell
export function hall() {
  const { W, Z0, Z1, AISLE, CEIL, BAND } = H;
  const floor = new G.Kit('Hall_Floor');
  const walls = new G.Kit('Hall_Walls');
  const deco = new G.Kit('Hall_Deco');
  const glow = new G.Kit('Hall_Glow');

  // floor: the game's grey tiles every 4 m, a dark metal border along the walls, gold and cyan
  // inlay lines down the nave beside the carpet
  floor.add(GAME.floor, G.boxUV(G.box(2 * W + 2, 0.3, Z1 - Z0 + 1), 4), { p: [0, -0.15, (Z0 + Z1) / 2 + 0.5] });
  floor.add(GAME.floor, G.boxUV(G.box(8.6, 0.3, 26), 4), { p: [0, -0.15, Z1 + 13.5] });
  for (const sx of [1, -1]) {
    deco.add('Gold', G.box(0.08, 0.012, Z1 - H.DAIS_Z), { p: [sx * (H.CARPET_W / 2 + 0.55), 0.006, (Z1 + H.DAIS_Z) / 2] });
    glow.add('Glow', G.box(0.05, 0.012, Z1 - H.DAIS_Z), { p: [sx * (H.CARPET_W / 2 + 0.75), 0.006, (Z1 + H.DAIS_Z) / 2] });
    floor.add(GAME.metal, G.boxUV(G.box(1.2, 0.04, Z1 - Z0), 4), { p: [sx * (W - 0.6), 0.02, 0] });
    // octagonal floor medallions under the nave lamps
    for (const z of H.COLS) deco.add('Gold', ring(0.5, 0.0, 0.012, 0.08), { p: [sx * H.COL_X, 0, z] });
  }

  // side walls (x = +-W): the painted band, metal above it with chamfered windows, glow strips
  for (const sx of [1, -1]) {
    const o = [sx * W, 0, 0], e1 = [0, 0, 1], e2 = [0, 1, 0], n = [-sx, 0, 0];
    walls.add(GAME.band, wallUV(G.box(0.5, BAND, Z1 - Z0 + 1), 'z', 6, BAND, BAND), { p: [sx * (W + 0.25), BAND / 2, (Z0 + Z1) / 2] });
    const s = toShape([[Z0 - 1, BAND], [Z1 + 1.2, BAND], [Z1 + 1.2, AISLE + 0.4], [Z0 - 1, AISLE + 0.4]]);
    for (const z of H.WIN_Z) s.holes.push(toPath(chamfer(z, H.LOW_WIN[0], 2.6, H.LOW_WIN[1], 0.6, 0.3)));
    walls.add(GAME.metal, G.boxUV(place(s, 1, [sx * (W + 1), 0, 0], e1, e2, [-sx, 0, 0]), 4));
    // trims: a gold rail and a cyan strip on top of the band, a skirting, a glow line under the aisle ceiling
    const run = (y, h, d, mat, kit) => kit.add(mat, G.box(d, h, Z1 - Z0), { p: [sx * (W - d / 2), y, 0] });
    run(BAND + 0.04, 0.1, 0.1, 'Gold', deco);
    run(BAND - 0.12, 0.06, 0.04, 'Glow', glow);
    run(0.1, 0.2, 0.08, 'Dark', deco);
    run(AISLE - 0.5, 0.08, 0.05, 'Glow', glow);
    for (const z of H.WIN_Z) {
      const pts = chamfer(z, H.LOW_WIN[0], 2.6, H.LOW_WIN[1], 0.6, 0.3);
      frame(deco, 'Gold', pts, o, e1, e2, n, 0.16, 0.12);
      frame(deco, 'Dark', chamfer(z, H.LOW_WIN[0] - 0.22, 3.04, H.LOW_WIN[1] + 0.22, 0.75, 0.45), o, e1, e2, n, 0.28, 0.06);
      // the sky beyond (unshaded in Godot) and a mullion
      walls.add(GAME.sky, wallQuad([sx * (W + 0.8), (H.LOW_WIN[0] + H.LOW_WIN[1]) / 2, z], [0, 0, sx], [0, 1, 0], 1.4, 2.6, [0.25, 0.85, 0.55, 0.2]));
      deco.add('Dark', G.box(0.12, H.LOW_WIN[1] - H.LOW_WIN[0], 0.1), { p: [sx * (W + 0.55), (H.LOW_WIN[0] + H.LOW_WIN[1]) / 2, z] });
      glow.add('Glow', G.box(0.06, 0.06, 1.2), { p: [sx * (W - 0.05), H.LOW_WIN[0] - 0.4, z] });
    }
    // under each window: a game wall console (the vestibule panel art) in a gold frame
    for (const z of H.WIN_Z) {
      walls.add(GAME.panel, wallQuad([sx * (W - 0.03), 2.0, z], [0, 0, sx], [0, 1, 0], 0.9, 1.6, [0.02, 0.98, 0.3, 0.02]));
      frame(deco, 'Gold', chamfer(0, -1.6, 1.8, 1.6, 0.25), [sx * W, 2.0, z], [0, 0, sx], [0, 1, 0], n, 0.08, 0.06);
    }
  }

  // aisle ceilings with hexagonal lamps (the game's light panel), the beams over the columns
  for (const sx of [1, -1]) {
    walls.add(GAME.metal, G.boxUV(G.box(W - 8.4, 0.2, Z1 - Z0), 4), { p: [sx * (8.4 + (W - 8.4) / 2), AISLE + 0.1, 0] });
    for (const z of H.WIN_Z) walls.add(GAME.lamp, ceilQuad(Math.min(sx * 9.2, sx * 11.2), Math.max(sx * 9.2, sx * 11.2), z - 1.2, z + 1.2, AISLE - 0.02, [0.15, 0.98, 0.85, 0.3]));
    for (const z of H.COLS) walls.add('Dark', G.boxUV(G.box(W - 8.4, 0.5, 0.5), 1), { p: [sx * (8.4 + (W - 8.4) / 2), AISLE - 0.25, z] });
    // the gallery beam on the columns
    const X = sx * H.COL_X;
    walls.add(GAME.metal, G.boxUV(G.box(1.7, H.ENT[1] - H.ENT[0], Z1 - Z0), 3, [0, -H.ENT[1], 0]), { p: [X, (H.ENT[0] + H.ENT[1]) / 2, 0] });
    for (const side of [1, -1]) {
      deco.add('Gold', G.box(0.06, 0.12, Z1 - Z0), { p: [X + side * 0.87, H.ENT[0] + 0.06, 0] });
      deco.add('Gold', G.box(0.06, 0.12, Z1 - Z0), { p: [X + side * 0.87, H.ENT[1] - 0.06, 0] });
      glow.add('Glow', G.box(0.04, 0.07, Z1 - Z0), { p: [X + side * 0.87, H.ENT[0] + 0.7, 0] });
    }
    deco.add('Dark', G.box(1.4, 0.05, Z1 - Z0), { p: [X, H.ENT[0] - 0.025, 0] });
  }

  // clerestory walls (x = +-8.4 .. 7.6) with chamfered windows
  for (const sx of [1, -1]) {
    const s = toShape([[Z0 - 1, H.ENT[1]], [Z1 + 1.2, H.ENT[1]], [Z1 + 1.2, CEIL + 0.4], [Z0 - 1, CEIL + 0.4]]);
    for (const z of H.WIN_Z) s.holes.push(toPath(chamfer(z, H.HIGH_WIN[0], 3, H.HIGH_WIN[1], 0.7, 0.35)));
    walls.add(GAME.metal, G.boxUV(place(s, 0.8, [sx * 8.4, 0, 0], [0, 0, 1], [0, 1, 0], [-sx, 0, 0]), 4));
    const o = [sx * H.NAVE, 0, 0], e1 = [0, 0, 1], e2 = [0, 1, 0], n = [-sx, 0, 0];
    for (const z of H.WIN_Z) {
      frame(deco, 'Gold', chamfer(z, H.HIGH_WIN[0], 3, H.HIGH_WIN[1], 0.7, 0.35), o, e1, e2, n, 0.16, 0.12);
      walls.add(GAME.sky, wallQuad([sx * 8.3, (H.HIGH_WIN[0] + H.HIGH_WIN[1]) / 2, z], [0, 0, sx], [0, 1, 0], 1.6, 1.8, [0.3, 0.55, 0.62, 0.05]));
    }
    deco.add('Gold', G.box(0.1, 0.12, Z1 - Z0), { p: [sx * (H.NAVE - 0.05), CEIL - 0.9, 0] });
    glow.add('Glow', G.box(0.05, 0.06, Z1 - Z0), { p: [sx * (H.NAVE - 0.03), CEIL - 1.1, 0] });
    deco.add('Dark', G.box(0.4, 0.5, Z1 - Z0), { p: [sx * (H.NAVE - 0.2), CEIL - 0.25, 0] });
  }

  // nave ceiling: metal, a beam over every column pair, a hexagonal lamp in every bay
  walls.add(GAME.metal, G.boxUV(G.box(2 * H.NAVE, 0.2, Z1 - Z0 + 0.2), 4), { p: [0, CEIL + 0.1, 0] });
  for (const z of H.COLS.concat([-30 + 0.3, 30 - 0.3])) {
    walls.add('Dark', G.boxUV(G.box(2 * H.NAVE, 0.7, 0.6), 1), { p: [0, CEIL - 0.35, z] });
    deco.add('Gold', G.box(2 * H.NAVE, 0.06, 0.64), { p: [0, CEIL - 0.7, z] });
  }
  for (const x of [-4.2, 4.2]) walls.add('Dark', G.boxUV(G.box(0.5, 0.5, Z1 - Z0), 1), { p: [x, CEIL - 0.25, 0] });
  for (const z of H.WIN_Z) {
    walls.add(GAME.lamp, ceilQuad(-2.2, 2.2, z - 1.9, z + 1.9, CEIL - 0.05, [0.1, 0.98, 0.9, 0.28]));
    frame(deco, 'Gold', chamfer(0, -1.95, 4.5, 1.95, 0.5), [0, CEIL - 0.06, z], [1, 0, 0], [0, 0, -1], [0, -1, 0], 0.1, 0.06);
  }

  // the door wall (+Z): a rectangular doorway with a heavy frame, the royal emblem above it
  {
    const s = toShape([[-W - 1, 0], [W + 1, 0], [W + 1, AISLE + 0.4], [8.4, AISLE + 0.4], [8.4, CEIL + 0.4], [-8.4, CEIL + 0.4], [-8.4, AISLE + 0.4], [-W - 1, AISLE + 0.4]].reverse());
    s.holes.push(toPath([[-H.DOOR_W / 2, 0], [-H.DOOR_W / 2, H.DOOR_H], [H.DOOR_W / 2, H.DOOR_H], [H.DOOR_W / 2, 0]]));
    walls.add(GAME.metal, G.boxUV(place(s, H.WALL_T, [0, 0, Z1 + H.WALL_T], [1, 0, 0], [0, 1, 0], [0, 0, -1]), 4));
    for (const sx of [1, -1]) walls.add(GAME.band, wallUV(G.box(W - H.DOOR_W / 2 - 1.4, BAND, 0.3), 'x', 6, BAND, BAND), { p: [sx * (H.DOOR_W / 2 + 1.4 + (W - H.DOOR_W / 2 - 1.4) / 2), BAND / 2, Z1 - 0.15] });
    // the door frame: dark metal jambs and lintel, gold edges, cyan lights, an amber warning bar
    const o = [0, 0, Z1], e1 = [-1, 0, 0], e2 = [0, 1, 0], n = [0, 0, -1];
    for (const sx of [1, -1]) {
      walls.add(GAME.pillar, wallUV(G.box(1.4, H.DOOR_H + 1.2, 0.5), 'x', 1.4 * 2, 4, H.DOOR_H + 1.2, sx * (H.DOOR_W / 2) - 0.7), { p: [sx * (H.DOOR_W / 2 + 0.7), (H.DOOR_H + 1.2) / 2, Z1 - 0.25] });
      glow.add('Glow', G.box(0.06, H.DOOR_H - 0.6, 0.04), { p: [sx * (H.DOOR_W / 2 + 0.25), H.DOOR_H / 2, Z1 - 0.51] });
      deco.add('Gold', G.box(0.1, H.DOOR_H + 1.2, 0.1), { p: [sx * (H.DOOR_W / 2 + 1.42), (H.DOOR_H + 1.2) / 2, Z1 - 0.48] });
    }
    walls.add('Dark', G.boxUV(G.box(H.DOOR_W + 2.8, 1.2, 0.55), 1), { p: [0, H.DOOR_H + 0.6, Z1 - 0.27] });
    deco.add('Gold', G.box(H.DOOR_W + 2.9, 0.12, 0.62), { p: [0, H.DOOR_H + 1.2, Z1 - 0.3] });
    deco.add('Gold', G.box(H.DOOR_W + 2.9, 0.08, 0.6), { p: [0, H.DOOR_H, Z1 - 0.3] });
    glow.add('Amber', G.box(H.DOOR_W - 1, 0.1, 0.04), { p: [0, H.DOOR_H + 0.6, Z1 - 0.56] });
    // the emblem above the doors in a gold chamfered frame
    deco.add('Emblem', wallQuad([0, 15.4, Z1 - 0.04], e1, e2, 2.6, 2.6, [0, 1, 1, 0]));
    frame(deco, 'Gold', octo(2.9).map(([x, y]) => [x, y + 15.4]), o, e1, e2, n, 0.22, 0.16);
    frame(glow, 'Glow', octo(3.15).map(([x, y]) => [x, y + 15.4]), o, e1, e2, n, 0.05, 0.08);
  }

  // the apse (-Z): a faceted half-octagon behind a chamfered opening, its own lamp ceiling
  const apseRibs = [];
  {
    const R = H.APSE_R, Y1 = 12.6, N = 6;
    const s = toShape([[-W - 1, 0], [W + 1, 0], [W + 1, AISLE + 0.4], [8.4, AISLE + 0.4], [8.4, CEIL + 0.4], [-8.4, CEIL + 0.4], [-8.4, AISLE + 0.4], [-W - 1, AISLE + 0.4]]);
    s.holes.push(toPath(chamfer(0, 0, 2 * R, Y1, 2.2).reverse()));
    walls.add(GAME.metal, G.boxUV(place(s, 1, [0, 0, Z0 - 1], [1, 0, 0], [0, 1, 0], [0, 0, 1]), 4));
    for (const sx of [1, -1]) walls.add(GAME.band, wallUV(G.box(W - R - 0.6, BAND, 0.3), 'x', 6, BAND, BAND), { p: [sx * (R + 0.6 + (W - R - 0.6) / 2), BAND / 2, Z0 + 0.15] });
    frame(deco, 'Gold', chamfer(0, H.DAIS_Y, 2 * R + 0.2, Y1 + 0.1, 2.25), [0, 0, Z0], [1, 0, 0], [0, 1, 0], [0, 0, 1], 0.3, 0.2);
    frame(glow, 'Glow', chamfer(0, H.DAIS_Y, 2 * R + 0.75, Y1 + 0.38, 2.4), [0, 0, Z0], [1, 0, 0], [0, 1, 0], [0, 0, 1], 0.06, 0.1);
    const P = [...Array(N + 1)].map((_, i) => { const a = Math.PI * i / N; return [Math.cos(a) * R, Z0 - Math.sin(a) * R]; });
    for (let i = 0; i < N; i++) {
      const [ax, az] = P[i], [bx, bz] = P[i + 1];
      const L = Math.hypot(bx - ax, bz - az), cx = (ax + bx) / 2, cz = (az + bz) / 2, ry = Math.atan2(-(bz - az), bx - ax);
      // the facet: the painted band at the platform, metal above; the inner face looks at the room
      const f = G.box(L + 0.05, Y1 - H.DAIS_Y - BAND, 0.4);
      walls.add(GAME.metal, G.boxUV(f, 4), { p: [cx, H.DAIS_Y + BAND + (Y1 - H.DAIS_Y - BAND) / 2, cz], r: [0, ry, 0] });
      const b = G.box(L + 0.05, BAND, 0.4);
      walls.add(GAME.band, scaleBand(b, L + 0.05), { p: [cx, H.DAIS_Y + BAND / 2, cz], r: [0, ry, 0] });
      deco.add('Gold', G.box(L + 0.05, 0.1, 0.5), { p: [cx, H.DAIS_Y + BAND + 0.05, cz], r: [0, ry, 0] });
      glow.add('Glow', G.box(L, 0.06, 0.46), { p: [cx, H.DAIS_Y + BAND - 0.15, cz], r: [0, ry, 0] });
      if (i > 0) apseRibs.push({ p: [ax * 0.97, H.DAIS_Y, Z0 - (Z0 - az) * 0.97], ry: Math.atan2(-ax, Z0 - az) });
    }
    // the ceiling of the apse: a half octagon slab with a lamp
    const half = toShape([[R + 0.4, 0], ...[...Array(N + 1)].map((_, i) => { const a = Math.PI * i / N; return [Math.cos(a) * (R + 0.4), Math.sin(a) * (R + 0.4)]; }), [-R - 0.4, 0]]);
    walls.add(GAME.metal, G.boxUV(place(half, 0.3, [0, Y1, Z0], [1, 0, 0], [0, 0, -1], [0, 1, 0]), 4));
    walls.add(GAME.lamp, ceilQuad(-2, 2, Z0 - 4.5, Z0 - 1.2, Y1 - 0.02, [0.1, 0.28, 0.9, 0.98]));
  }

  // the vestibule behind the doors: a bright gallery in the game's white panels
  {
    const VZ = Z1 + H.WALL_T, L = 24;
    for (const sx of [1, -1]) {
      walls.add(GAME.panel, wallUV(G.box(0.6, 9, L), 'z', 6, 9, 9, VZ), { p: [sx * 4.3, 4.5, VZ + L / 2] });
      glow.add('Glow', G.box(0.05, 0.08, L), { p: [sx * 3.98, 6.2, VZ + L / 2] });
    }
    walls.add(GAME.metal, G.boxUV(G.box(9.2, 0.6, L), 4), { p: [0, 9.3, VZ + L / 2] });
    for (let z = VZ + 3; z < VZ + L; z += 6) walls.add(GAME.lamp, ceilQuad(-1.6, 1.6, z - 1.6, z + 1.6, 8.98, [0.1, 0.98, 0.9, 0.28]));
    walls.add('Daylight', G.box(8, 9, 0.2), { p: [0, 4.5, VZ + L] });
  }
  return { floor, walls, deco, glow, apseRibs };
}
// the painted band on a facet box: u across the facet, v down the band
function scaleBand(g, L) {
  g = g.index ? g.toNonIndexed() : g;
  const p = g.attributes.position, uv = new Float32Array(p.count * 2);
  for (let i = 0; i < p.count; i++) { uv[i * 2] = (p.getX(i) + L / 2) / 6; uv[i * 2 + 1] = (H.BAND / 2 - p.getY(i)) / H.BAND; }
  g.setAttribute('uv', new THREE.BufferAttribute(uv, 2));
  return g;
}

// ---------------------------------------------------------------- the dais, its steps and the carpet
export function dais() {
  const k = new G.Kit('Hall_Dais');
  const glow = new G.Kit('Hall_DaisGlow');
  const { STEP_N, RISE, TREAD, DAIS_Z, DAIS_W, Z0, CARPET_W } = H;
  for (let i = 0; i < STEP_N; i++) {
    const zf = DAIS_Z - i * TREAD, top = RISE * (i + 1), zb = Z0;
    const w = 2 * DAIS_W + (STEP_N - 1 - i) * 0.25;
    k.add(GAME.floor, G.boxUV(G.box(w, RISE, zf - zb), 4), { p: [0, top - RISE / 2, (zf + zb) / 2] });
    k.add('Dark', G.box(w + 0.01, RISE - 0.04, 0.02), { p: [0, top - RISE / 2, zf + 0.002] });
    glow.add('Glow', G.box(w + 0.012, 0.03, 0.03), { p: [0, top - 0.03, zf - 0.005] });
    k.add('Gold', G.box(w + 0.014, 0.02, 0.035), { p: [0, top - 0.005, zf - 0.006] });
  }
  // stepped cheek blocks of dark pillar metal flanking the stairs, gold caps, glow lines
  for (const sx of [1, -1]) {
    const x = sx * (DAIS_W + (STEP_N - 1) * 0.125 + 0.35);
    for (let i = 0; i < STEP_N; i++) {
      const zf = DAIS_Z - i * TREAD + 0.2, top = RISE * (i + 1) + 0.35;
      k.add(GAME.pillar, wallUV(G.box(0.7, top, TREAD), 'z', 2.4, 4, top), { p: [x, top / 2, zf - TREAD / 2] });
      k.add('Gold', G.box(0.74, 0.05, TREAD + 0.01), { p: [x, top + 0.025, zf - TREAD / 2] });
    }
    glow.add('Glow', G.box(0.04, 0.05, STEP_N * TREAD), { p: [x - sx * 0.37, 0.2, DAIS_Z + 0.2 - STEP_N * TREAD / 2] });
    // pedestals at the foot of the stairs (the energy pylons stand on them)
    k.add(GAME.pillar, wallUV(G.box(1.1, 1.2, 1.1), 'z', 2.2, 4, 1.2), { p: [x, 0.6, DAIS_Z + 0.75] });
    k.add('Gold', G.box(1.2, 0.08, 1.2), { p: [x, 1.24, DAIS_Z + 0.75] });
    k.add('Dark', G.box(1.25, 0.16, 1.25), { p: [x, 0.08, DAIS_Z + 0.75] });
    glow.add('Glow', G.box(1.12, 0.05, 1.12), { p: [x, 0.95, DAIS_Z + 0.75] });
  }
  // the apse platform: a half octagon at dais height, dark edge with a glow line
  const R = H.APSE_R, N = 6;
  const half = toShape([[R, 0], ...[...Array(N + 1)].map((_, i) => { const a = Math.PI * i / N; return [Math.cos(a) * R, Math.sin(a) * R]; }), [-R, 0]]);
  k.add(GAME.floor, G.boxUV(place(half, H.DAIS_Y, [0, 0, Z0], [1, 0, 0], [0, 0, -1], [0, 1, 0]), 4));

  // carpet: one sweep from the vestibule, across the hall, up every step to the throne
  const carpet = new G.Kit('Hall_Carpet');
  const P = [], S = [], U = [];
  const add = (y, z, up) => { P.push([0, y + 0.002, z]); S.push([-1, 0, 0]); U.push(up); };
  add(0, H.Z1 + 8, [0, 1, 0]);
  add(0, DAIS_Z + 0.04, [0, 1, 0]);
  for (let i = 0; i < STEP_N; i++) {
    const zf = DAIS_Z - i * TREAD + 0.04, top = RISE * (i + 1);
    add(RISE * i, zf, [0, 0, 1]); add(top, zf, [0, 0, 1]);
    const zn = i < STEP_N - 1 ? DAIS_Z - (i + 1) * TREAD + 0.04 : H.THRONE_Z + 1.6;
    add(top, zf, [0, 1, 0]); add(top, zn, [0, 1, 0]);
  }
  const hw = CARPET_W / 2;
  carpet.add('Carpet', G.sweep([[hw, 0.016], [-hw, 0.016], [-hw, 0], [hw, 0]], P, { closed: true, sides: S, ups: U, uScale: CARPET_W, vScale: 4 }));
  for (let i = 0; i < STEP_N; i++) {
    const zf = DAIS_Z - i * TREAD, top = RISE * (i + 1);
    carpet.add('Gold', G.box(CARPET_W + 0.3, 0.03, 0.05), { p: [0, top + 0.02, zf - 0.0] });
  }
  return { dais: k, glow, carpet };
}

// ---------------------------------------------------------------- prototypes (instanced by layout)
// Column: an octagonal pillar in the game's dark pillar metal, gold collars, cyan light rings
export function column() {
  const k = new G.Kit('Column');
  const top = H.ENT[0];
  k.add('Dark', slab(0.95, 0, 0.35));
  k.add('Gold', ring(0.86, 0.35, 0.08, 0.1));
  k.add(GAME.pillar, slab(0.82, 0.35, 0.5));
  k.add(GAME.pillar, prism(0.62, 0.85, top - 1.0, [0.02, 0.24], 4));
  k.add('Glow', ring(0.62, 1.25, 0.06, 0.04));
  k.add('Gold', ring(0.62, 1.05, 0.1, 0.06));
  k.add('Gold', ring(0.62, top - 2.6, 0.12, 0.06));
  k.add('Glow', ring(0.62, top - 2.35, 0.06, 0.04));
  // capital: stepped dark blocks with a gold band
  k.add('Dark', slab(0.72, top - 1.0, 0.4));
  k.add('Gold', ring(0.72, top - 0.6, 0.12, 0.06));
  k.add('Dark', slab(0.86, top - 0.48, 0.48));
  return k;
}
// Pilaster: a wall rib from the floor to the aisle ceiling (faces +Z at the origin)
export function pilaster(h = H.AISLE) {
  const k = new G.Kit('Pilaster');
  k.add(GAME.pillar, wallUV(G.box(0.9, h, 0.3), 'x', 1.8, 4, h, -0.45), { p: [0, h / 2, 0.15] });
  k.add('Gold', G.box(0.08, h, 0.08), { p: [-0.45, h / 2, 0.3] });
  k.add('Gold', G.box(0.08, h, 0.08), { p: [0.45, h / 2, 0.3] });
  k.add('Glow', G.box(0.06, h - 6, 0.04), { p: [0, h / 2 + 1.5, 0.31] });
  k.add('Dark', G.box(1.1, 0.5, 0.42), { p: [0, 0.25, 0.21] });
  return k;
}
// Chandelier (layout.chandeliers hang them from the ceiling): a halo of gold and light
export const CHANDELIER_FLAMES = [];
export function chandelier() {
  const k = new G.Kit('Chandelier');
  const Y = -5.2;
  k.add('Dark', G.cyl(0.06, 0.06, -Y - 0.2, 6), { p: [0, Y / 2, 0] });
  k.add('Gold', slab(0.3, -0.25, 0.2));
  for (const [r, y, w] of [[2.0, Y, 0.16], [1.4, Y + 0.35, 0.12]]) {
    k.add('Gold', ring(r, y, 0.14, w, 16));
    k.add('Glow', ring(r + w * 0.25, y - 0.03, 0.03, w * 0.5, 16));
  }
  for (let i = 0; i < 4; i++) {
    const a = i * Math.PI / 2 + Math.PI / 4;
    k.add('Dark', bar([0, Y + 1.6, 0], [Math.cos(a) * 2.05, Y + 0.12, Math.sin(a) * 2.05], 0.06, 0.06, [-Math.sin(a), 0, Math.cos(a)]));
  }
  k.add('Gold', G.cyl(0.0, 0.25, 0.5, 8), { p: [0, Y - 0.1, 0], r: [Math.PI, 0, 0] });
  k.add('Glow', G.sphere(0.12, 8, 6), { p: [0, Y - 0.42, 0] });
  return k;
}
// Torch (layout.torches on the column faces): a wall light bar with a gold bracket, facing +Z
export const TORCH_FLAME = [0, 0.6, 0.18];
export function torch() {
  const k = new G.Kit('Torch');
  k.add('Gold', G.boxUV(place(toShape(chamfer(0, -0.5, 0.36, 1.4, 0.12, 0.12)), 0.06, [0, 0, 0], [1, 0, 0], [0, 1, 0], [0, 0, 1]), 0.5));
  k.add('Dark', G.box(0.2, 1.6, 0.1), { p: [0, 0.45, 0.1] });
  k.add('Glow', G.box(0.08, 1.3, 0.04), { p: [0, 0.45, 0.16] });
  k.add('Gold', G.box(0.26, 0.06, 0.14), { p: [0, -0.35, 0.1] });
  k.add('Gold', G.box(0.26, 0.06, 0.14), { p: [0, 1.25, 0.1] });
  return k;
}
// Banner (layout.banners on the beams): the royal navy pennant, facing +Z
export function banner() {
  const k = new G.Kit('Banner');
  const W = 1.5, L = 3.4, P = 0.7;
  const pts = [[-W / 2, 0], [W / 2, 0], [W / 2, -L], [0, -L - P], [-W / 2, -L]];
  const g = new THREE.ShapeGeometry(toShape(pts));
  const p = g.attributes.position, uv = g.attributes.uv;
  for (let i = 0; i < p.count; i++) uv.setXY(i, (p.getX(i) + W / 2) / W, -p.getY(i) / (L + P));
  k.add('Banner', g, { p: [0, 0, 0.08] });
  k.add('Gold', G.box(W + 0.3, 0.1, 0.1), { p: [0, 0.05, 0.08] });
  for (const s of [-1, 1]) k.add('Gold', G.cyl(0.0, 0.06, 0.18, 4), { p: [s * (W / 2 + 0.24), 0.05, 0.08], r: [0, 0, -s * Math.PI / 2] });
  k.add('Gold', G.cyl(0.0, 0.08, 0.3, 4), { p: [0, -L - P - 0.12, 0.08], r: [Math.PI, 0, 0] });
  return k;
}
// Brazier (layout.braziers on the pedestals): an energy pylon, a cyan core between gold blades
export const BRAZIER_FLAME = [0, 1.45, 0];
export function brazier() {
  const k = new G.Kit('Brazier');
  k.add('Dark', slab(0.45, 0, 0.18));
  k.add('Gold', ring(0.4, 0.18, 0.06, 0.06));
  for (let i = 0; i < 4; i++) {
    const a = i * Math.PI / 2 + Math.PI / 4, c = Math.cos(a), s = Math.sin(a);
    const blade = toShape([[0, 0], [0.12, 0], [0.22, 1.2], [0.1, 1.9], [0.04, 1.3]]);
    const bg = place(blade, 0.05, [0, 0.18, 0], [c, 0, s], [0, 1, 0], [-s, 0, c]);
    k.add('Gold', G.boxUV(bg, 0.5), { p: [c * 0.18 + s * 0.025, 0, s * 0.18 - c * 0.025] });
  }
  k.add('Dark', G.cyl(0.08, 0.14, 0.9, 8), { p: [0, 0.6, 0] });
  k.add('Glow', G.cyl(0.0, 0.16, 0.28, 8), { p: [0, 1.15, 0], r: [Math.PI, 0, 0] });
  k.add('Glow', G.sphere(0.13, 10, 8), { p: [0, 1.45, 0], s: [1, 1.5, 1] });
  k.add('Gold', ring(0.22, 1.05, 0.05, 0.04));
  k.add('Gold', ring(0.26, 1.8, 0.04, 0.03));
  return k;
}

// ---------------------------------------------------------------- the throne (faces +Z)
// The king sits with his root on the footstool: layout.throne.seat = throne origin + FOOTSTOOL.
export const PLINTH = 0.3;
export const FOOTSTOOL = PLINTH + 0.18;
export function throne() {
  const k = new G.Kit('Throne');
  const F = FOOTSTOOL, SEAT = F + 0.27, ARM = F + 0.5, BZ = -0.5;
  // the plinth: dark metal steps edged in gold and light
  k.add('Dark', G.boxUV(place(toShape(chamfer(0, -1.2, 2.8, 1.3, 0.5, 0.5)), 0.16, [0, 0, 0], [1, 0, 0], [0, 0, -1], [0, 1, 0]), 1));
  k.add('Dark', G.boxUV(place(toShape(chamfer(0, -1.05, 2.4, 1.15, 0.4, 0.4)), PLINTH - 0.16, [0, 0.16, 0], [1, 0, 0], [0, 0, -1], [0, 1, 0]), 1));
  frame(k, 'Gold', chamfer(0, -1.05, 2.4, 1.15, 0.4, 0.4), [0, PLINTH, 0], [1, 0, 0], [0, 0, -1], [0, 1, 0], 0.06, 0.012, -0.006);
  frame(k, 'Glow', chamfer(0, -1.2, 2.8, 1.3, 0.5, 0.5), [0, 0.16, 0], [1, 0, 0], [0, 0, -1], [0, 1, 0], 0.04, 0.02, -0.01);
  // footstool
  k.add('Gold', G.boxUV(G.box(0.9, F - PLINTH - 0.05, 0.5), 0.5), { p: [0, PLINTH + (F - PLINTH - 0.05) / 2, 0.32] });
  k.add('Velvet', G.boxUV(G.box(0.84, 0.05, 0.44), 0.5), { p: [0, F - 0.025, 0.32] });
  // the seat block and cushion
  k.add('Gold', G.boxUV(G.box(1.04, SEAT - 0.06 - PLINTH, 0.68), 0.5), { p: [0, PLINTH + (SEAT - 0.06 - PLINTH) / 2, -0.19] });
  k.add('Velvet', G.boxUV(G.box(1.0, 0.08, 0.64), 0.5), { p: [0, SEAT - 0.04, -0.19] });
  k.add('Glow', G.box(0.9, 0.03, 0.02), { p: [0, PLINTH + 0.18, 0.155] });
  k.add('Ruby', G.sphere(0.05, 10, 8), { p: [0, SEAT - 0.2, 0.16], s: [1, 1, 0.6] });
  // the arms: angular gold blocks with a velvet pad and a cyan line, a jewel at the front
  for (const sx of [-1, 1]) {
    const side = toShape([[0.2, 0], [-0.62, 0], [-0.62, ARM - PLINTH], [0.12, ARM - PLINTH], [0.26, ARM - PLINTH - 0.12], [0.26, 0.2]]);
    k.add('Gold', G.boxUV(place(side, 0.16, [sx * 0.6 - 0.08, PLINTH, 0], [0, 0, 1], [0, 1, 0], [1, 0, 0]), 0.5));
    k.add('Velvet', G.boxUV(G.box(0.12, 0.04, 0.6), 0.5), { p: [sx * 0.6, ARM + 0.02, -0.2] });
    k.add('Glow', G.box(0.02, 0.03, 0.6), { p: [sx * 0.69, ARM - 0.14, -0.22] });
    k.add('Sapphire', G.sphere(0.045, 10, 8), { p: [sx * 0.6, ARM - 0.1, 0.27] });
  }
  // the back: a tall layered blade of gold with a pointed crest, a crimson inner panel with the
  // emblem, side wings, a halo ring
  const BT = SEAT + 2.0, BC = SEAT + 2.65;
  const back = [[-0.62, SEAT - 0.2], [0.62, SEAT - 0.2], [0.7, BT - 0.4], [0.5, BT], [0.22, BT + 0.25], [0, BC], [-0.22, BT + 0.25], [-0.5, BT], [-0.7, BT - 0.4]];
  k.add('Gold', G.boxUV(place(toShape(back), 0.16, [0, 0, BZ - 0.16], [1, 0, 0], [0, 1, 0], [0, 0, 1]), 0.5));
  const inner = back.map(([x, y]) => [x * 0.78, SEAT + (y - SEAT) * 0.86 + 0.05]);
  const ig = G.boxUV(place(toShape(inner), 0.04, [0, 0, BZ], [1, 0, 0], [0, 1, 0], [0, 0, 1]), 0.5);
  k.add('Velvet', ig);
  frame(k, 'Glow', inner, [0, 0, BZ + 0.04], [1, 0, 0], [0, 1, 0], [0, 0, 1], 0.025, 0.02);
  k.add('Emblem', wallQuad([0, SEAT + 1.25, BZ + 0.05], [1, 0, 0], [0, 1, 0], 0.42, 0.42, [0, 1, 1, 0]));
  for (const sx of [-1, 1]) {
    const wing = toShape([[0, 0], [0.3, 0.2], [0.55, 1.1], [0.5, 2.0], [0.32, 1.5], [0.12, 1.2], [0, 1.4]].map(([x, y]) => [sx * x, y]));
    const wg = place(wing, 0.1, [sx * 0.68, SEAT - 0.1, BZ - 0.12], [1, 0, 0], [0, 1, 0], [0, 0, 1]);
    k.add('Gold', G.boxUV(wg, 0.5));
    k.add('Glow', G.box(0.03, 1.2, 0.02), { p: [sx * 1.05, SEAT + 0.75, BZ - 0.01], r: [0, 0, sx * -0.35] });
  }
  // the halo behind the crest
  const hy = BT - 0.25;
  const halo = toShape(octo(1.05).map(([x, y]) => [x, y])); halo.holes.push(toPath(octo(0.92)));
  k.add('Gold', place(halo, 0.05, [0, hy, BZ - 0.24], [1, 0, 0], [0, 1, 0], [0, 0, 1]));
  const halo2 = toShape(octo(0.89)); halo2.holes.push(toPath(octo(0.85)));
  k.add('Glow', place(halo2, 0.03, [0, hy, BZ - 0.22], [1, 0, 0], [0, 1, 0], [0, 0, 1]));
  k.add('Ruby', G.sphere(0.07, 12, 8), { p: [0, BT + 0.15, BZ + 0.02], s: [1, 1.3, 0.6] });
  return k;
}

// the royal banner hanging in the apse behind the throne, and two flanking standards
export function apseBanner() {
  const k = new G.Kit('ApseBanner');
  const W = 3.2, L = 7.4, P = 1.2, Y = 11.4, Z = H.Z0 - H.APSE_R + 0.45;
  const pts = [[-W / 2, 0], [W / 2, 0], [W / 2, -L], [0, -L - P], [-W / 2, -L]];
  const g = new THREE.ShapeGeometry(toShape(pts));
  const p = g.attributes.position, uv = g.attributes.uv;
  for (let i = 0; i < p.count; i++) uv.setXY(i, (p.getX(i) + W / 2) / W, -p.getY(i) / (L + P));
  k.add('Banner', g, { p: [0, Y, Z] });
  k.add('Gold', G.box(W + 0.6, 0.16, 0.16), { p: [0, Y + 0.08, Z] });
  for (const s of [-1, 1]) k.add('Gold', G.cyl(0.0, 0.1, 0.3, 4), { p: [s * (W / 2 + 0.45), Y + 0.08, Z], r: [0, 0, -s * Math.PI / 2] });
  return k;
}

// sliding door leaves (origin at the leaf's centre on the floor); the game's sliding-door art
export function doorLeaf(side) {
  const k = new G.Kit(side < 0 ? 'DoorL' : 'DoorR');
  const W = H.DOOR_W / 2 + 0.05, T = 0.3, HH = H.DOOR_H / 2;
  // two stacked panels of the game's double-door art on both faces (u: this leaf's half)
  const [ua, ub] = side < 0 ? [0.01, 0.5] : [0.5, 0.99];
  for (const fz of [1, -1]) for (const y0 of [0, HH]) {
    const c = [0, y0 + HH / 2, fz * T / 2];
    const e1 = fz > 0 ? [1, 0, 0] : [-1, 0, 0];
    const uv = fz > 0 ? [ua, 0.475, ub, 0.01] : [ub, 0.475, ua, 0.01];
    k.add(GAME.door, wallQuad(c, e1, [0, 1, 0], W / 2, HH / 2, uv));
  }
  k.add('Dark', G.box(W, H.DOOR_H, T - 0.02), { p: [0, HH, 0] });
  // gold edges, a glowing seam on the meeting edge, a gold crown plate at the middle
  for (const fz of [1, -1]) {
    k.add('Gold', G.box(W, 0.1, 0.06), { p: [0, HH, fz * (T / 2 + 0.02)] });
    k.add('Gold', G.box(W, 0.12, 0.06), { p: [0, H.DOOR_H - 0.06, fz * (T / 2 + 0.02)] });
    k.add('Glow', G.box(0.05, H.DOOR_H - 0.4, 0.04), { p: [-side * (W / 2 - 0.05), HH, fz * (T / 2 + 0.02)] });
  }
  return k;
}

// ---------------------------------------------------------------- the regalia (fighter space)
// Crown: origin at the top of the king's helmet (HeadNub), +Y up, +Z ahead.
// Sceptre: origin in the king's right hand, the staff along +Y.
export function regalia() {
  const crown = new G.Kit('Crown');
  const R = 0.3, Hb = 0.12;
  crown.add('Gold', ring(R, -0.16, Hb, 0.035, 8));
  for (let i = 0; i < 8; i++) {
    const a = (i + 0.5) * Math.PI / 4, c = Math.cos(a), s = Math.sin(a);
    const tall = i % 2 === 0 ? 0.2 : 0.13;
    const spike = toShape([[-0.07, 0], [0.07, 0], [0.0, tall]]);
    const g = place(spike, 0.03, [c * (R + 0.01), -0.16 + Hb - 0.01, s * (R + 0.01)], [-s, 0, c], [0, 1, 0], [c, 0, s]);
    crown.add('Gold', g);
    crown.add(i % 4 === 0 ? 'Sapphire' : 'Ruby', G.sphere(0.03, 8, 6), { p: [c * (R + 0.045), -0.1, s * (R + 0.045)] });
    crown.add('Glow', G.sphere(0.018, 6, 4), { p: [c * (R + 0.02), -0.16 + Hb + tall - 0.02, s * (R + 0.02)] });
  }
  const sceptre = new G.Kit('Sceptre');
  sceptre.add('Gold', G.cyl(0.022, 0.026, 1.0, 8), { p: [0, 0.2, 0] });
  sceptre.add('Dark', G.cyl(0.03, 0.03, 0.18, 8), { p: [0, 0.0, 0] });
  sceptre.add('Gold', ring(0.03, -0.32, 0.05, 0.02, 8));
  sceptre.add('Gold', G.cyl(0.07, 0.025, 0.12, 8), { p: [0, 0.76, 0] });
  for (let i = 0; i < 4; i++) {
    const a = i * Math.PI / 2;
    const blade = toShape([[0, 0], [0.05, 0.05], [0.09, 0.22], [0.0, 0.3]]);
    sceptre.add('Gold', place(blade, 0.02, [0, 0.8, 0], [Math.cos(a), 0, Math.sin(a)], [0, 1, 0], [-Math.sin(a), 0, Math.cos(a)]));
  }
  sceptre.add('Glow', G.sphere(0.07, 12, 8), { p: [0, 0.92, 0] });
  return { crown, sceptre };
}
