// Props of the throne hall. PROTOS are instanced by Godot from layout.json (MultiMesh);
// UNIQUE are placed directly in the palace scene.
import * as G from './lib/geo.mjs';
import { H } from './hall.mjs';
const { THREE } = G;
const V3 = THREE.Vector3;

const circ = (r, n = 8) => [...Array(n)].map((_, i) => { const a = (i / n) * Math.PI * 2; return [Math.cos(a) * r, Math.sin(a) * r]; });
const tube = (pts, r, n = 8, opts = {}) => G.sweep(circ(r, n), pts, { closed: true, uScale: 0.2, vScale: 0.5, ...opts });
// a smooth curve through control points (Catmull-Rom) as a point list
const curve = (ctrl, n = 16) => new THREE.CatmullRomCurve3(ctrl.map((p) => new V3(...p))).getPoints(n).map((p) => [p.x, p.y, p.z]);
// a grid surface: f(u, v) -> [x, y, z]
function surface(f, nu, nv, { uvScale = [1, 1] } = {}) {
  const pos = [], uv = [], idx = [];
  for (let j = 0; j <= nv; j++) for (let i = 0; i <= nu; i++) {
    const u = i / nu, v = j / nv;
    pos.push(...f(u, v)); uv.push(u * uvScale[0], v * uvScale[1]);
  }
  for (let j = 0; j < nv; j++) for (let i = 0; i < nu; i++) {
    const a = j * (nu + 1) + i, b = a + 1, c = a + nu + 1, d = c + 1;
    idx.push(a, c, b, b, c, d);
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
  g.setIndex(idx); g.computeVertexNormals();
  return g;
}
const finial = (s = 1) => G.lathe([[0.001, 0], [0.06, 0], [0.07, 0.02], [0.04, 0.05], [0.05, 0.09], [0.09, 0.14], [0.1, 0.2], [0.07, 0.26], [0.03, 0.3], [0.035, 0.33], [0.001, 0.42]].map(([r, y]) => [r * s, y * s]), 16);
const baluster = (h, r) => G.lathe([[r * 1.2, 0], [r * 1.25, 0.04 * h], [r * 0.8, 0.1 * h], [r * 0.7, 0.18 * h], [r * 1.1, 0.35 * h], [r * 1.15, 0.45 * h], [r * 0.7, 0.62 * h], [r * 0.55, 0.78 * h], [r * 0.9, 0.86 * h], [r * 1.0, 0.92 * h], [r * 1.2, 0.96 * h], [r * 1.2, h]], 16);

// ---------------------------------------------------------------- a royal crown (gold, jewels)
export function crown(k, s = 1, p = [0, 0, 0], capMat = 'MarbleWhite') {
  const at = (x, y, z) => [p[0] + x * s, p[1] + y * s, p[2] + z * s];
  k.add('Gold', G.lathe([[0.2, 0], [0.21, 0.01], [0.21, 0.1], [0.2, 0.11], [0.19, 0.11], [0.19, 0], [0.2, 0]].map(([r, y]) => [r * s, y * s]), 32), { p: at(0, 0, 0) });
  k.add(capMat, G.lathe([[0.001, 0.1], [0.17, 0.1], [0.18, 0.18], [0.12, 0.27], [0.001, 0.3]].map(([r, y]) => [r * s, y * s]), 24), { p: at(0, 0, 0) });
  for (let i = 0; i < 8; i++) {
    const a = (i / 8) * Math.PI * 2, tall = i % 2 === 0;
    const h = tall ? 0.2 : 0.12;
    k.add('Gold', G.cyl(0.0, 0.045 * s, h * s, 4), { p: at(Math.sin(a) * 0.2, 0.11 + h / 2, Math.cos(a) * 0.2), r: [0, a, 0] });
    k.add('Crystal', G.sphere(0.022 * s, 8, 6), { p: at(Math.sin(a) * 0.2, 0.12 + h, Math.cos(a) * 0.2) });
    k.add(i % 4 === 0 ? 'Sapphire' : 'Ruby', G.sphere(0.028 * s, 10, 8), { p: at(Math.sin(a + Math.PI / 8) * 0.212, 0.055, Math.cos(a + Math.PI / 8) * 0.212) });
  }
  // arches meeting over the cap, the orb and cross on top
  for (let i = 0; i < 4; i++) {
    const a = (i / 4) * Math.PI;
    const pts = curve([[-0.2, 0.18, 0], [-0.14, 0.33, 0], [0, 0.38, 0], [0.14, 0.33, 0], [0.2, 0.18, 0]], 14)
      .map(([x, y]) => at(Math.cos(a) * x, y, Math.sin(a) * x));
    k.add('Gold', tube(pts, 0.014 * s, 6));
  }
  k.add('Gold', G.sphere(0.045 * s, 12, 8), { p: at(0, 0.42, 0) });
  k.add('Gold', G.box(0.018 * s, 0.11 * s, 0.018 * s), { p: at(0, 0.5, 0) });
  k.add('Gold', G.box(0.07 * s, 0.018 * s, 0.018 * s), { p: at(0, 0.51, 0) });
}

// ---------------------------------------------------------------- the throne (faces +Z)
export const THRONE_SEAT = 0.24 + 0.75 + 0.07;   // plinth + seat frame + cushion: where the king sits
export const FOOTSTOOL_Y = 0.24 + 0.29;          // top of the footstool
export const THRONE_DEPTH = 0.72;                // depth squeeze of the seat
export function throne(mats) {
  const k = new G.Kit('Throne');
  // two-tier plinth with gilt beads
  k.add('MarbleWhite', G.boxUV(G.box(2.4, 0.12, 2.1, 0.02), 1.5), { p: [0, 0.06, 0] });
  k.add('MarbleVerde', G.boxUV(G.box(2.05, 0.12, 1.8, 0.02), 1.5), { p: [0, 0.18, -0.05] });
  k.add('Gold', G.sweep(G.PROFILES.bead(0.02, 6), [[1.2, 0.12, 1.05], [-1.2, 0.12, 1.05], [-1.2, 0.12, -1.05], [1.2, 0.12, -1.05]], { loop: true }));
  const S = 0.24;   // plinth top
  // legs with lion paws
  for (const [x, z] of [[-0.52, 0.38], [0.52, 0.38], [-0.52, -0.38], [0.52, -0.38]]) {
    k.add('Gold', baluster(0.4, 0.06), { p: [x, S + 0.06, z] });
    k.add('Gold', G.sphere(0.085, 14, 10, 0, Math.PI * 2, 0, Math.PI / 2), { p: [x, S, z], s: [1, 0.8, 1.15] });
    for (const dx of [-0.045, 0, 0.045]) k.add('Gold', G.sphere(0.03, 8, 6), { p: [x + dx, S + 0.02, z + 0.085] });
  }
  // seat apron with a carved shell, cushion
  k.add('Gold', G.boxUV(G.box(1.2, 0.18, 0.98, 0.03), 0.6), { p: [0, S + 0.55, 0] });
  const shell = new G.Kit('s');
  for (let i = 0; i < 9; i++) {
    const a = -Math.PI / 2 + (i / 8) * Math.PI;
    shell.add('Gold', G.cyl(0.012, 0.03, 0.18, 6), { p: [Math.sin(a) * 0.09, Math.cos(a) * 0.09 - 0.05, 0], r: [0, 0, -a] });
  }
  for (const g of shell.parts.get('Gold')) k.add('Gold', g, { p: [0, S + 0.55, 0.5] });
  k.add('Ruby', G.sphere(0.04, 12, 8), { p: [0, S + 0.52, 0.51] });
  k.add('Velvet', G.boxUV(G.box(1.08, 0.14, 0.9, 0.06, 3), 0.5), { p: [0, S + 0.68, 0.02] });
  for (const x of [-0.3, 0, 0.3]) k.add('Gold', G.sphere(0.035, 8, 6), { p: [x, S + 0.62, 0.48] });
  const SEAT = S + 0.75;
  // armrests: posts, rails ending in scrolls, velvet pads
  for (const sx of [-1, 1]) {
    k.add('Gold', baluster(0.46, 0.05), { p: [sx * 0.55, S + 0.64, 0.38] });
    const rail = curve([[sx * 0.56, SEAT + 0.38, -0.42], [sx * 0.57, SEAT + 0.42, 0.0], [sx * 0.58, SEAT + 0.4, 0.4], [sx * 0.6, SEAT + 0.3, 0.5]], 18);
    k.add('Gold', tube(rail, 0.055, 10));
    k.add('Gold', G.torus(0.07, 0.035, 8, 16, Math.PI * 1.7), { p: [sx * 0.6, SEAT + 0.24, 0.48], r: [0, Math.PI / 2, 0] });
    k.add('Velvet', G.boxUV(G.box(0.14, 0.06, 0.62, 0.025), 0.4), { p: [sx * 0.565, SEAT + 0.47, -0.05] });
    k.add('Sapphire', G.sphere(0.035, 10, 8), { p: [sx * 0.665, SEAT + 0.24, 0.48] });
    // side panel under the rail
    const side = new THREE.Shape(); side.moveTo(-0.4, 0); side.lineTo(0.38, 0); side.quadraticCurveTo(0.2, 0.15, 0.3, 0.34); side.lineTo(-0.4, 0.34); side.lineTo(-0.4, 0);
    const sg = new THREE.ExtrudeGeometry(side, { depth: 0.04, bevelEnabled: false, curveSegments: 8 }).toNonIndexed();
    k.add('Velvet', G.boxUV(sg, 0.4), { p: [sx * 0.55 - 0.02, SEAT + 0.02, 0], r: [0, -Math.PI / 2, 0] });
  }
  // the back: a tall gilt frame with an ogee crest, tufted velvet panel, posts and finials
  const BW = 0.62, BT = SEAT + 1.55, BC = SEAT + 2.05, BZ = -0.42;
  const outline = [];
  outline.push([BW, SEAT]); outline.push([BW, BT]);
  for (const [x, y] of curve([[BW, BT], [BW * 0.6, BT + 0.08], [BW * 0.25, BT + 0.25], [0.05, BC - 0.05], [0, BC]], 12).map(([x, y]) => [x, y]).slice(1)) outline.push([x, y]);
  const right = outline.slice(); const left = right.slice(0, -1).reverse().map(([x, y]) => [-x, y]);
  const full = right.concat(left);
  k.add('Gold', G.sweep([[0, -0.07], [0.06, -0.07], [0.09, -0.04], [0.1, 0], [0.09, 0.04], [0.06, 0.07], [0, 0.07]].map(([a, b]) => [b, a]), full.map(([x, y]) => [x, y, BZ]), { sides: full.map(() => [0, 0, 1]), ups: full.map((_, i) => { const a = full[Math.max(0, i - 1)], b = full[Math.min(full.length - 1, i + 1)]; const tx = b[0] - a[0], ty = b[1] - a[1], l = Math.hypot(tx, ty) || 1; return [ty / l, -tx / l, 0]; }) }));
  const panel = new THREE.Shape(full.map(([x, y]) => new THREE.Vector2(x * 0.92, SEAT + (y - SEAT) * 0.985)));
  const pg = new THREE.ExtrudeGeometry(panel, { depth: 0.12, bevelEnabled: true, bevelThickness: 0.03, bevelSize: 0.03, bevelSegments: 2, curveSegments: 6 }).toNonIndexed();
  k.add('Velvet', G.boxUV(pg, 0.5), { p: [0, 0, BZ - 0.08] });
  for (let r = 0; r < 5; r++) for (let c = 0; c < 4; c++) {
    const x = (c - 1.5) * 0.26 + (r % 2 ? 0.13 : 0), y = SEAT + 0.4 + r * 0.26;
    if (Math.abs(x) < 0.5) k.add('Gold', G.sphere(0.022, 8, 6), { p: [x, y, BZ + 0.08] });
  }
  k.add('Gold', G.boxUV(G.box(1.3, 1.9, 0.08, 0.02), 0.6), { p: [0, SEAT + 0.9, BZ - 0.16] });
  for (const sx of [-1, 1]) {
    k.add('Gold', baluster(BT - SEAT + 0.1, 0.07), { p: [sx * 0.66, SEAT - 0.1, BZ] });
    k.add('Gold', finial(1.0), { p: [sx * 0.66, BT, BZ] });
    k.add('Ruby', G.sphere(0.05, 12, 8), { p: [sx * 0.66, BT - 0.45, BZ + 0.08] });
  }
  // sunburst and the crown over the crest
  for (let i = 0; i < 17; i++) {
    const a = -Math.PI * 0.5 + (i / 16) * Math.PI;
    const L = i % 2 ? 0.42 : 0.6;
    k.add('Gold', G.cyl(0.004, 0.035, L, 4), { p: [Math.sin(a) * (0.2 + L / 2), BC + 0.18 + Math.cos(a) * (0.2 + L / 2), BZ - 0.04], r: [0, 0, -a] });
  }
  crown(k, 1.25, [0, BC + 0.05, BZ]);
  k.add('Ruby', G.sphere(0.07, 14, 10), { p: [0, BT - 0.08, BZ + 0.1] });
  // a shallower seat than it was modelled (the king's back reaches the backrest): squeeze depth
  for (const list of k.parts.values()) for (const g of list) { const p = g.attributes.position; for (let i = 0; i < p.count; i++) p.setZ(i, p.getZ(i) * THRONE_DEPTH); g.computeVertexNormals(); }
  // footstool (the king's feet rest on it: top at FOOTSTOOL_Y)
  k.add('Gold', G.boxUV(G.box(0.78, 0.1, 0.42, 0.02), 0.5), { p: [0, S + 0.15, 0.45] });
  k.add('Velvet', G.boxUV(G.box(0.72, 0.1, 0.38, 0.035, 3), 0.4), { p: [0, S + 0.24, 0.45] });
  for (const x of [-0.34, 0.34]) for (const z of [0.29, 0.61]) k.add('Gold', G.sphere(0.05, 8, 6), { p: [x, S + 0.06, z], s: [1, 1.4, 1] });
  return k.build(mats);
}

// ---------------------------------------------------------------- the canopy of estate over the throne
export function canopy(mats) {
  const k = new G.Kit('Canopy');
  const W = 3.6, D = 2.6, Y = 5.9, Z = 0.1;           // relative to the throne origin
  k.add('Velvet', G.boxUV(G.box(W, 0.55, D, 0.02), 1), { p: [0, Y + 0.27, Z] });
  const loop = [[W / 2, Y + 0.55, Z + D / 2], [-W / 2, Y + 0.55, Z + D / 2], [-W / 2, Y + 0.55, Z - D / 2], [W / 2, Y + 0.55, Z - D / 2]];
  k.add('Gold', G.sweep(G.PROFILES.cornice(0.7).map(([x, y]) => [x, y]), loop, { loop: true }));
  k.add('Gold', G.sweep(G.PROFILES.bead(0.04, 6), loop.map(([x, , z]) => [x, Y, z]), { loop: true }));
  // scalloped valance with gold fringe on three sides
  const path = [[W / 2 + 0.02, Z - D / 2], [W / 2 + 0.02, Z + D / 2 + 0.02], [-W / 2 - 0.02, Z + D / 2 + 0.02], [-W / 2 - 0.02, Z - D / 2]];
  const seg = [], tot = [0];
  for (let i = 0; i < path.length - 1; i++) {
    const [a, b] = [path[i], path[i + 1]], L = Math.hypot(b[0] - a[0], b[1] - a[1]), n = Math.ceil(L / 0.06);
    for (let j = 0; j < n; j++) seg.push([a[0] + (b[0] - a[0]) * j / n, a[1] + (b[1] - a[1]) * j / n]);
  }
  seg.push(path[path.length - 1]);
  for (let i = 1; i < seg.length; i++) tot.push(tot[i - 1] + Math.hypot(seg[i][0] - seg[i - 1][0], seg[i][1] - seg[i - 1][1]));
  const len = (s) => 0.42 + 0.16 * Math.abs(Math.sin(Math.PI * s / 0.6));
  const outward = (i) => { const a = seg[Math.max(0, i - 1)], b = seg[Math.min(seg.length - 1, i + 1)]; const tx = b[0] - a[0], tz = b[1] - a[1], l = Math.hypot(tx, tz); return [tz / l, -tx / l]; };
  const val = surface((u, v) => {
    const i = Math.round(u * (seg.length - 1)), [x, z] = seg[i], [ox, oz] = outward(i), s = tot[i];
    const y = Y + 0.05 - v * len(s), bul = Math.sin(v * Math.PI) * 0.025 + Math.sin(Math.PI * s / 0.3) * 0.012;
    return [x + ox * bul, y, z + oz * bul];
  }, seg.length - 1, 4, { uvScale: [tot[tot.length - 1] / 0.5, 1] });
  k.add('Velvet', val);
  const fr = surface((u, v) => {
    const i = Math.round(u * (seg.length - 1)), [x, z] = seg[i], s = tot[i];
    return [x, Y + 0.05 - len(s) - v * 0.14 + 0.01, z];
  }, seg.length - 1, 1, { uvScale: [tot[tot.length - 1] / 1.0, 1] });
  k.add('Fringe', fr);
  // tassels at the scallop points
  for (let s = 0.3; s < tot[tot.length - 1]; s += 0.6) {
    const i = tot.findIndex((t) => t >= s); const [x, z] = seg[i];
    k.add('Gold', G.lathe([[0.001, 0], [0.04, 0.02], [0.035, 0.08], [0.015, 0.1], [0.02, 0.14], [0.001, 0.15]], 8), { p: [x, Y - len(s) - 0.3, z] });
  }
  // curtains drawn back to gold tiebacks at the rear corners
  for (const sx of [-1, 1]) {
    const x0 = sx * (W / 2 - 0.1), z0 = Z - D / 2 + 0.15, top = Y, bot = 0.02, tie = 2.2;
    const cur = surface((u, v) => {
      const y = top - v * (top - bot);
      const t = y > tie ? (top - y) / (top - tie) : 1 - (tie - y) / (tie - bot) * 0.35;
      const width = y > tie ? 1.1 - t * 0.82 : 0.28 + (tie - y) / (tie - bot) * 0.55;
      const w = (u - 0.5) * width;
      const fold = Math.sin(u * Math.PI * 7) * 0.05 * (0.5 + 0.5 * width);
      const cx = x0 - sx * (y > tie ? 0.55 * (1 - t) : 0.0);
      return [cx + w * -sx, y, z0 + fold + (y < tie ? (tie - y) * 0.05 : 0)];
    }, 28, 26, { uvScale: [3, 6] });
    k.add('Velvet', cur);
    k.add('Gold', G.torus(0.2, 0.035, 6, 16), { p: [x0, tie, z0 + 0.02], r: [Math.PI / 2, 0, 0], s: [1, 1, 0.5] });
    k.add('Gold', G.lathe([[0.001, 0], [0.05, 0.03], [0.045, 0.12], [0.02, 0.15], [0.025, 0.24], [0.001, 0.25]], 10), { p: [x0, tie - 0.5, z0 + 0.1] });
  }
  // crown and corner finials on the tester, plumes
  crown(k, 2.2, [0, Y + 0.95, Z]);
  for (const [x, z] of [[W / 2, Z + D / 2], [-W / 2, Z + D / 2], [W / 2, Z - D / 2], [-W / 2, Z - D / 2]]) {
    k.add('Gold', finial(1.4), { p: [x, Y + 0.95, z] });
    k.add('Velvet', G.lathe([[0.001, 0], [0.09, 0.1], [0.1, 0.3], [0.06, 0.5], [0.001, 0.62]], 10), { p: [x, Y + 1.5, z] });
  }
  // chains holding the front corners to the ceiling
  for (const x of [-W / 2 + 0.1, W / 2 - 0.1]) k.add('Gold', G.cyl(0.02, 0.02, H.CEIL - 0.6 - H.DAIS_Y - Y - 0.95, 6), { p: [x, (H.CEIL - 0.6 - H.DAIS_Y + Y + 0.95) / 2, Z + D / 2 - 0.1] });
  return k.build(mats);
}

// ---------------------------------------------------------------- the tapestry of the royal arms in the apse
export function tapestry(mats) {
  const k = new G.Kit('Tapestry');
  const R = H.APSE_R - 0.3, half = 2.8 / R, y0 = H.DAIS_Y + 1.7, y1 = y0 + 8.4;
  const at = (phi, y, d = 0) => [Math.sin(phi) * (R - d), y, -Math.cos(phi) * (R - d)];
  k.add('Tapestry', surface((u, v) => {
    const phi = -half + u * 2 * half, y = y1 - v * (y1 - y0);
    const fold = Math.sin(u * Math.PI * 9) * 0.04 * (0.4 + v * 0.6);
    return at(phi, y, fold);
  }, 48, 12, { uvScale: [1, 1] }));
  const flip = (g) => { const uv = g.attributes.uv; for (let i = 0; i < uv.count; i++) uv.setXY(i, uv.getX(i), uv.getY(i)); return g; };
  void flip;
  const rod = curve([...Array(9)].map((_, i) => at(-half - 0.05 + (i / 8) * (2 * half + 0.1), y1 + 0.1, 0.12)), 24);
  k.add('Gold', tube(rod, 0.05, 10));
  for (const s of [-1, 1]) {
    k.add('Gold', G.sphere(0.11, 12, 8), { p: at(s * (half + 0.06), y1 + 0.1, 0.12) });
    k.add('Gold', G.lathe([[0.001, 0], [0.06, 0.04], [0.05, 0.22], [0.025, 0.28], [0.03, 0.45], [0.001, 0.46]], 10), { p: at(s * (half - 0.01), y0 - 0.55, 0.05) });
  }
  k.add('Fringe', surface((u, v) => { const phi = -half + u * 2 * half; return at(phi, y0 - v * 0.22 + 0.01, 0.02 + Math.sin(u * Math.PI * 9) * 0.04); }, 48, 1, { uvScale: [2 * half * R / 0.8, 1] }));
  const m = k.build(mats);
  m.position.set(0, 0, H.Z0);
  return m;
}

// ---------------------------------------------------------------- door leaves (pivot at the hinge)
function doorLeaf(mats, side) {
  const k = new G.Kit(side < 0 ? 'DoorL' : 'DoorR');
  const W = H.DOOR_W / 2, Hs = H.DOOR_H - W, T = 0.24;
  const sh = new THREE.Shape();
  sh.moveTo(-0.1, 0); sh.lineTo(W, 0); sh.lineTo(W, H.DOOR_H); sh.absarc(W, Hs, W + 0.1, Math.PI / 2, Math.PI, false); sh.lineTo(-0.1, 0);
  const g = new THREE.ExtrudeGeometry(sh, { depth: T, bevelEnabled: false, curveSegments: 24 }).toNonIndexed();
  const p = g.attributes.position, uv = g.attributes.uv;
  for (let i = 0; i < p.count; i++) uv.setXY(i, p.getX(i) / W, 1 - p.getY(i) / H.DOOR_H);
  k.add('Oak', g, { p: [0, 0, -T / 2] });
  for (const fz of [-1, 1]) {
    const zf = fz * (T / 2);
    // gilt raised panels (front face) and iron hinge straps with studs (both faces)
    if (fz < 0) {
      for (const [y0, y1] of [[0.5, 2.7], [3.1, 5.5]]) {
        const c = [[0.35, y0], [W - 0.3, y0], [W - 0.3, y1], [0.35, y1]];
        for (let e = 0; e < 4; e++) {
          const [a, b] = [c[e], c[(e + 1) % 4]];
          k.add('Gold', tube([[a[0], a[1], zf - 0.01], [b[0], b[1], zf - 0.01]], 0.035, 8, { caps: true }));
          k.add('Gold', G.sphere(0.05, 8, 6), { p: [a[0], a[1], zf - 0.01] });
        }
        k.add('Oak', G.box(W - 0.85, y1 - y0 - 0.2, 0.05, 0.02), { p: [(W + 0.05) / 2, (y0 + y1) / 2, zf - 0.02] });
      }
      // sunburst in the arched top
      for (let i = 0; i < 9; i++) {
        const a = Math.PI / 2 + (i / 8) * (Math.PI / 2);
        k.add('Gold', G.cyl(0.006, 0.04, 1.6, 4), { p: [W + Math.cos(a) * 1.15, Hs + 0.1 + Math.sin(a) * 1.15, zf - 0.03], r: [0, 0, a - Math.PI / 2] });
      }
      k.add('Gold', G.sphere(0.28, 16, 10, 0, Math.PI * 2, 0, Math.PI / 2), { p: [W, Hs + 0.1, zf], r: [-Math.PI / 2, 0, 0] });
      // the ring handle on a lion-mask boss
      k.add('Gold', G.sphere(0.16, 14, 10, 0, Math.PI * 2, 0, Math.PI / 2), { p: [W - 0.45, 3.2, zf], r: [-Math.PI / 2, 0, 0] });
      k.add('Gold', G.torus(0.22, 0.03, 8, 24), { p: [W - 0.45, 2.98, zf - 0.08] });
    }
    for (const y of [1.0, 4.2, 6.8]) {
      const L = y > 6 ? W - 0.6 : W - 0.25;
      k.add('Iron', G.box(L, 0.16, 0.03, 0.01), { p: [L / 2, y, zf + fz * 0.015] });
      k.add('Iron', G.cyl(0.0, 0.13, 0.25, 3), { p: [L + 0.1, y, zf + fz * 0.015], r: [0, 0, -Math.PI / 2], s: [1, 1, 0.2] });
      for (let x = 0.12; x < L; x += 0.22) k.add('Gold', G.sphere(0.028, 8, 5, 0, Math.PI * 2, 0, Math.PI / 2), { p: [x, y, zf + fz * 0.03], r: [fz * Math.PI / 2, 0, 0] });
    }
    for (const y of [1.0, 4.2, 6.8]) k.add('Iron', G.cyl(0.07, 0.07, 0.5, 10), { p: [0.02, y, 0] });
  }
  k.add('Gold', G.box(0.06, H.DOOR_H - 0.02, T + 0.04), { p: [W - 0.03, (H.DOOR_H - 0.02) / 2, 0] });
  let geoMesh = k.build(mats);
  if (side > 0) {
    const g2 = geoMesh.geometry;
    g2.applyMatrix4(new THREE.Matrix4().makeScale(-1, 1, 1));
    G.flipFaces(g2);
    // flipFaces negated the normals: put them back (the mirror already flipped x)
    const n = g2.attributes.normal; for (let i = 0; i < n.count; i++) n.setXYZ(i, -n.getX(i), -n.getY(i), -n.getZ(i));
    geoMesh.name = 'DoorR';
  }
  return geoMesh;
}

// ---------------------------------------------------------------- chandelier (origin at the ceiling)
export const CHANDELIER_FLAMES = [];
export function chandelier(mats) {
  const k = new G.Kit('Chandelier');
  const Y = -7.6;
  k.add('Gold', G.lathe([[0.45, 0], [0.42, -0.06], [0.25, -0.14], [0.1, -0.2], [0.06, -0.3], [0.001, -0.32]], 24));
  for (let i = 0, y = -0.32; y > Y + 1.3; i++, y -= 0.15) k.add('Gold', G.torus(0.06, 0.014, 4, 8), { p: [0, y - 0.075, 0], r: [0, i % 2 ? Math.PI / 2 : 0, 0], s: [1, 1.5, 1] });
  // stem: stacked bulbs and a cup
  k.add('Gold', G.lathe([[0.001, 0], [0.12, 0.05], [0.2, 0.2], [0.16, 0.38], [0.07, 0.48], [0.09, 0.6], [0.24, 0.78], [0.26, 0.9], [0.14, 1.0], [0.06, 1.1], [0.08, 1.3], [0.05, 1.45], [0.001, 1.5]], 24), { p: [0, Y - 0.45, 0] });
  const ring = (R, y) => k.add('Gold', G.torus(R, 0.035, 8, 48), { p: [0, y, 0], r: [Math.PI / 2, 0, 0] });
  ring(1.35, Y - 0.05); ring(0.8, Y + 0.6); ring(0.45, Y - 0.32);
  const tier = (n, R, y, rise, off = 0) => {
    for (let i = 0; i < n; i++) {
      const a = (i / n) * Math.PI * 2 + off, c = Math.cos(a), s = Math.sin(a);
      const pts = curve([[0.15 * c, y - 0.25, 0.15 * s], [R * 0.45 * c, y - 0.42, R * 0.45 * s], [R * 0.9 * c, y - 0.2, R * 0.9 * s], [R * c, y + rise, R * s]], 14);
      k.add('Gold', tube(pts, 0.028, 6));
      k.add('Gold', G.lathe([[0.001, 0], [0.09, 0.01], [0.1, 0.03], [0.04, 0.05], [0.05, 0.1], [0.06, 0.12], [0.001, 0.12]], 10), { p: [R * c, y + rise, R * s] });
      k.add('Candle', G.cyl(0.026, 0.028, 0.24, 8), { p: [R * c, y + rise + 0.24, R * s] });
      CHANDELIER_FLAMES.push([R * c, y + rise + 0.42, R * s]);
      // crystal drop below the cup
      k.add('Crystal', G.sphere(0.04, 4, 2), { p: [R * c, y + rise - 0.12, R * s], s: [0.7, 2.0, 0.7] });
    }
  };
  tier(12, 1.35, Y, 0.1);
  tier(6, 0.8, Y + 0.65, 0.05, Math.PI / 6);
  // crystal swags between the lower candles
  for (let i = 0; i < 12; i++) {
    const a0 = (i / 12) * Math.PI * 2, a1 = ((i + 1) / 12) * Math.PI * 2;
    for (let j = 1; j < 8; j++) {
      const t = j / 8, a = a0 + (a1 - a0) * t, sag = Math.sin(t * Math.PI) * 0.28;
      k.add('Crystal', G.sphere(0.026, 6, 4), { p: [Math.cos(a) * 1.33, Y - 0.02 - sag, Math.sin(a) * 1.33] });
    }
  }
  k.add('Gold', G.lathe([[0.001, 0], [0.1, 0.06], [0.11, 0.16], [0.06, 0.3], [0.001, 0.36]], 12), { p: [0, Y - 0.85, 0], r: [Math.PI, 0, 0] });
  k.add('Crystal', G.sphere(0.07, 6, 3), { p: [0, Y - 1.3, 0], s: [1, 2.2, 1] });
  return k.build(mats);
}

// ---------------------------------------------------------------- wall torch (bracket on a column face, facing +Z)
export const TORCH_FLAME = [0, 0.66, 0.5];
export function torch(mats) {
  const k = new G.Kit('Torch');
  const plate = new THREE.Shape(); const pts = [[0, 0.42], [0.16, 0.3], [0.17, -0.1], [0, -0.3], [-0.17, -0.1], [-0.16, 0.3]];
  plate.moveTo(...pts[0]); for (const p of pts.slice(1)) plate.lineTo(...p); plate.lineTo(...pts[0]);
  const pg = new THREE.ExtrudeGeometry(plate, { depth: 0.04, bevelEnabled: true, bevelThickness: 0.015, bevelSize: 0.015, bevelSegments: 2 }).toNonIndexed();
  k.add('Gold', G.boxUV(pg, 0.3));
  k.add('Ruby', G.sphere(0.04, 10, 8), { p: [0, 0.1, 0.06] });
  k.add('Iron', tube(curve([[0, -0.15, 0.04], [0, -0.1, 0.25], [0, 0.15, 0.45], [0, 0.35, 0.5]], 16), 0.025, 6));
  k.add('Iron', tube(curve([[0, 0.25, 0.04], [0, 0.22, 0.25], [0, 0.3, 0.42]], 10), 0.018, 6));
  // the cresset: a gilt cup with an iron cage and pitch-soaked wood (ember)
  k.add('Gold', G.lathe([[0.02, 0], [0.06, 0.02], [0.08, 0.06], [0.12, 0.14], [0.16, 0.24], [0.155, 0.26], [0.11, 0.2], [0.001, 0.12]], 16), { p: [0, 0.34, 0.5] });
  for (let i = 0; i < 8; i++) {
    const a = (i / 8) * Math.PI * 2;
    k.add('Iron', G.cyl(0.008, 0.008, 0.2, 4), { p: [Math.cos(a) * 0.17, 0.66, 0.5 + Math.sin(a) * 0.17], r: [Math.sin(a) * 0.25, 0, -Math.cos(a) * 0.25] });
  }
  k.add('Iron', G.torus(0.19, 0.012, 4, 20), { p: [0, 0.76, 0.5], r: [Math.PI / 2, 0, 0] });
  k.add('Ember', G.sphere(0.13, 10, 6, 0, Math.PI * 2, 0, Math.PI / 2), { p: [0, 0.56, 0.5], s: [1, 0.6, 1] });
  return k.build(mats);
}

// ---------------------------------------------------------------- banner (hangs from its rod, facing +Z)
export function banner(mats) {
  const k = new G.Kit('Banner');
  const W = 1.4, L = 3.0, P = 0.7;
  const cloth = surface((u, v) => {
    const x = (u - 0.5) * W;
    const tip = v > L / (L + P) ? 1 - (v - L / (L + P)) / (P / (L + P)) : 1;
    const edge = Math.abs(u - 0.5) * 2;
    const yy = -v * (L + P) + (tip < 1 ? (1 - tip) * 0 : 0);
    const y = v > L / (L + P) ? -L - (P * (1 - edge)) * ((v - L / (L + P)) / (P / (L + P))) - 0 : yy;
    const fold = Math.sin(u * Math.PI * 3 + 0.4) * 0.06 * Math.min(1, v * 3) + Math.sin(u * Math.PI) * 0.03;
    return [x, Math.max(y, -L - P * (1 - edge)), 0.06 + fold];
  }, 12, 24, { uvScale: [1, 1] });
  k.add('Banner', cloth);
  // fringe along the pointed hem
  k.add('Fringe', surface((u, v) => {
    const x = (u - 0.5) * W, edge = Math.abs(u - 0.5) * 2;
    return [x, -L - P * (1 - edge) + 0.02 - v * 0.16, 0.06 + Math.sin(u * Math.PI * 3 + 0.4) * 0.06 + Math.sin(u * Math.PI) * 0.03];
  }, 12, 1, { uvScale: [W / 0.6, 1] }));
  k.add('Gold', G.lathe([[0.001, 0], [0.06, 0.03], [0.07, 0.12], [0.04, 0.2], [0.001, 0.32]], 10), { p: [0, -L - P - 0.32, 0.06] });
  k.add('Gold', G.cyl(0.035, 0.035, W + 0.3, 10), { p: [0, 0.02, 0.06], r: [0, 0, Math.PI / 2] });
  for (const s of [-1, 1]) {
    k.add('Gold', G.sphere(0.06, 10, 8), { p: [s * (W / 2 + 0.18), 0.02, 0.06] });
    k.add('Gold', G.cyl(0.0, 0.05, 0.16, 6), { p: [s * (W / 2 + 0.3), 0.02, 0.06], r: [0, 0, -s * Math.PI / 2] });
    k.add('Gold', tube(curve([[s * (W / 2 + 0.05), 0.02, 0.06], [s * 0.3, 0.3, 0.04], [0, 0.45, 0.0]], 10), 0.012, 5));
  }
  k.add('Gold', G.sphere(0.07, 10, 8), { p: [0, 0.45, 0.0] });
  return k.build(mats);
}

// ---------------------------------------------------------------- brazier on a tripod (origin on its pedestal)
export const BRAZIER_FLAME = [0, 1.32, 0];
export function brazier(mats) {
  const k = new G.Kit('Brazier');
  for (let i = 0; i < 3; i++) {
    const a = (i / 3) * Math.PI * 2, c = Math.cos(a), s = Math.sin(a);
    k.add('Gold', tube(curve([[0.42 * c, 0.06, 0.42 * s], [0.36 * c, 0.4, 0.36 * s], [0.18 * c, 0.75, 0.18 * s], [0.3 * c, 1.0, 0.3 * s], [0.42 * c, 1.12, 0.42 * s]], 20), 0.035, 8));
    k.add('Gold', G.sphere(0.07, 10, 8, 0, Math.PI * 2, 0, Math.PI / 2), { p: [0.44 * c, 0, 0.44 * s], s: [1, 0.8, 1.2] });
    k.add('Gold', G.torus(0.06, 0.02, 6, 14, Math.PI * 1.6), { p: [0.17 * c, 0.75, 0.17 * s], r: [0, -a, 0] });
  }
  k.add('Gold', G.torus(0.2, 0.025, 6, 24), { p: [0, 0.75, 0], r: [Math.PI / 2, 0, 0] });
  k.add('Gold', G.lathe([[0.001, 0.9], [0.18, 0.92], [0.36, 0.98], [0.5, 1.08], [0.58, 1.18], [0.6, 1.24], [0.56, 1.25], [0.5, 1.2], [0.001, 1.14]], 32));
  k.add('Gold', G.torus(0.59, 0.03, 6, 40), { p: [0, 1.245, 0], r: [Math.PI / 2, 0, 0] });
  for (let i = 0; i < 24; i++) {
    const a = (i / 24) * Math.PI * 2;
    k.add('Gold', G.sphere(0.04, 6, 4), { p: [Math.cos(a) * 0.5, 1.05, Math.sin(a) * 0.5], s: [1, 1.8, 1] });
  }
  const coals = G.sphere(0.5, 20, 6, 0, Math.PI * 2, 0, Math.PI / 2);
  const p = coals.attributes.position;
  for (let i = 0; i < p.count; i++) { const x = p.getX(i), z = p.getZ(i); p.setY(i, p.getY(i) * 0.25 + Math.sin(x * 17) * Math.cos(z * 19) * 0.03); }
  coals.computeVertexNormals();
  k.add('Ember', coals, { p: [0, 1.14, 0] });
  return k.build(mats);
}

export const PROTOS = { Chandelier: chandelier, Torch: torch, Banner: banner, Brazier: brazier };
export const UNIQUE = {
  Throne: (m) => { const t = throne(m); t.position.set(0, H.DAIS_Y, H.THRONE_Z); return t; },
  Canopy: (m) => { const t = canopy(m); t.position.set(0, H.DAIS_Y, H.THRONE_Z); return t; },
  Tapestry: tapestry,
  DoorL: (m) => { const d = doorLeaf(m, -1); d.position.set(-H.DOOR_W / 2, 0, H.DOOR_Z + 0.35); return d; },
  DoorR: (m) => { const d = doorLeaf(m, 1); d.position.set(H.DOOR_W / 2, 0, H.DOOR_Z + 0.35); return d; },
};
