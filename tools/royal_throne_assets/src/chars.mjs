// The king and his royal guard: rigged, skinned meshes (LOD0 + LOD1) with their animation clips.
// Characters face +Z, stand on y = 0, 1.85 m tall. Armour plates are skinned rigidly to their bone
// (articulated like real plate armour); cloth (tabard, mail skirt, capes, robe) blends between bones.
import fs from 'node:fs';
import path from 'node:path';
import * as THREE from 'three';
import * as G from './lib/geo.mjs';
import { makeSkeleton, SkinKit, sstep, blendY, resetPose, applyPose, ik, orient, worldPos, sampleClip, mixPose, easeIO, ease } from './lib/rig.mjs';
import { makeMaterials, exportGLB } from './lib/export.mjs';
import { charSpecs } from './materials.mjs';
import { crown as crownParts, THRONE_SEAT, FOOTSTOOL_Y } from './props.mjs';

const V3 = THREE.Vector3;

// ---------------------------------------------------------------- skeleton
const SIDES = [[1, 'L'], [-1, 'R']];
export function joints() {
  const j = [
    ['Root', null, [0, 0, 0]],
    ['Hips', 'Root', [0, 0.97, 0]],
    ['Spine', 'Hips', [0, 1.08, -0.005]],
    ['Chest', 'Spine', [0, 1.27, -0.01]],
    ['Neck', 'Chest', [0, 1.52, -0.01]],
    ['Head', 'Neck', [0, 1.6, 0.0]],
  ];
  for (const [s, S] of SIDES) {
    j.push([`Shoulder_${S}`, 'Chest', [s * 0.06, 1.46, -0.02]]);
    j.push([`UpperArm_${S}`, `Shoulder_${S}`, [s * 0.2, 1.45, -0.02]]);
    j.push([`ForeArm_${S}`, `UpperArm_${S}`, [s * 0.228, 1.17, -0.03]]);
    j.push([`Hand_${S}`, `ForeArm_${S}`, [s * 0.25, 0.92, -0.01]]);
    j.push([`Thigh_${S}`, 'Hips', [s * 0.1, 0.93, 0]]);
    j.push([`Shin_${S}`, `Thigh_${S}`, [s * 0.108, 0.51, 0.005]]);
    j.push([`Foot_${S}`, `Shin_${S}`, [s * 0.112, 0.09, -0.02]]);
    j.push([`Toe_${S}`, `Foot_${S}`, [s * 0.112, 0.025, 0.11]]);
  }
  j.push(['Cape1', 'Chest', [0, 1.46, -0.16]], ['Cape2', 'Cape1', [0, 1.02, -0.21]], ['Cape3', 'Cape2', [0, 0.58, -0.25]]);
  return j;
}

// ---------------------------------------------------------------- geometry helpers
// lathe around a vertical axis through (cx, cz), elliptical (sx, sz), optional phi range
function lat(profile, seg, { sx = 1, sz = 1, cx = 0, cz = 0, phi0 = 0, phiLen = Math.PI * 2 } = {}) {
  const g = G.lathe(profile, seg, phi0, phiLen);
  const p = g.attributes.position;
  for (let i = 0; i < p.count; i++) p.setXYZ(i, p.getX(i) * sx + cx, p.getY(i), p.getZ(i) * sz + cz);
  g.computeVertexNormals();
  return g;
}
function ell(c, r, ws = 16, hs = 12, extra = {}) {
  const g = G.sphere(1, ws, hs, extra.phi0 ?? 0, extra.phiLen ?? Math.PI * 2, extra.th0 ?? 0, extra.thLen ?? Math.PI);
  const p = g.attributes.position;
  for (let i = 0; i < p.count; i++) p.setXYZ(i, p.getX(i) * r[0] + c[0], p.getY(i) * r[1] + c[1], p.getZ(i) * r[2] + c[2]);
  g.computeVertexNormals();
  return g;
}
// a tapered tube from a to b (radius r0 at a, r1 at b)
function limb(a, b, r0, r1, seg = 12, { open = false, sx = 1, sz = 1 } = {}) {
  const A = new V3(...a), B = new V3(...b), d = B.clone().sub(A), L = d.length();
  const g = new THREE.CylinderGeometry(r1, r0, L, seg, 2, open);
  const p = g.attributes.position;
  for (let i = 0; i < p.count; i++) p.setXYZ(i, p.getX(i) * sx, p.getY(i), p.getZ(i) * sz);
  g.computeVertexNormals();
  g.applyQuaternion(new THREE.Quaternion().setFromUnitVectors(new V3(0, 1, 0), d.normalize()));
  g.translate((A.x + B.x) / 2, (A.y + B.y) / 2, (A.z + B.z) / 2);
  return g;
}
function deform(g, fn) {
  const p = g.attributes.position, v = new V3();
  for (let i = 0; i < p.count; i++) { v.fromBufferAttribute(p, i); fn(v); p.setXYZ(i, v.x, v.y, v.z); }
  g.computeVertexNormals();
  return g;
}
function grid(f, nu, nv, uv = [1, 1]) {
  const pos = [], uvs = [], idx = [];
  for (let j = 0; j <= nv; j++) for (let i = 0; i <= nu; i++) { const u = i / nu, v = j / nv; pos.push(...f(u, v)); uvs.push(u * uv[0], v * uv[1]); }
  for (let j = 0; j < nv; j++) for (let i = 0; i < nu; i++) { const a = j * (nu + 1) + i, b = a + 1, c = a + nu + 1, d = c + 1; idx.push(a, c, b, b, c, d); }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.setAttribute('uv', new THREE.Float32BufferAttribute(uvs, 2));
  g.setIndex(idx); g.computeVertexNormals();
  return g;
}
const curvePts = (ctrl, n) => new THREE.CatmullRomCurve3(ctrl.map((p) => new V3(...p))).getPoints(n).map((p) => p.toArray());
const ribbon = (pts, w, twist = 0) => G.sweep([[-w, 0], [w, 0]], pts, { uScale: 2 * w, vScale: 0.3 });
const circ = (r, n = 8) => [...Array(n)].map((_, i) => { const a = (i / n) * Math.PI * 2; return [Math.cos(a) * r, Math.sin(a) * r]; });
const tube = (pts, r, n = 8) => G.sweep(circ(r, n), pts, { closed: true, uScale: 0.1, vScale: 0.2 });
const side = (x) => (x >= 0 ? 'L' : 'R');

// weight functions
const capeW = (p) => {
  if (p.y > 1.46) return [['Chest', 1]];
  if (p.y > 1.02) { const t = (1.46 - p.y) / 0.44; return [['Chest', 1 - Math.min(1, t * 2.2)], ['Cape1', Math.min(1, t * 2.2)]].map(([b, w], i) => [b, i ? w * (1 - t * 0.5) : w]).concat([['Cape2', t * 0.5]]); }
  if (p.y > 0.58) { const t = (1.02 - p.y) / 0.44; return [['Cape1', 1 - t], ['Cape2', 1 - Math.abs(t - 0.5)], ['Cape3', t]]; }
  return [['Cape3', 1]];
};
const skirtW = (lo = 0.72, hi = 0.93, k = 0.65) => (p) => {
  const t = sstep(hi, lo, p.y) * k, s = sstep(-0.05, 0.05, p.x);
  return [['Hips', 1 - t], ['Thigh_L', t * s], ['Thigh_R', t * (1 - s)]];
};

// ---------------------------------------------------------------- shared armour pieces
function breastplate(k, mat, trim, seg, { emblem = true } = {}) {
  const g = lat([[0.152, 1.05], [0.163, 1.1], [0.176, 1.2], [0.186, 1.3], [0.182, 1.39], [0.165, 1.46], [0.13, 1.505], [0.09, 1.525]], seg, { sz: 0.74, cz: -0.01 });
  deform(g, (v) => { if (v.z > 0) { const ridge = Math.max(0, 1 - Math.abs(v.x) / 0.09); v.z += 0.016 * ridge * sstep(1.06, 1.3, v.y) * (1 - sstep(1.38, 1.5, v.y)) + 0.012 * sstep(1.1, 1.32, v.y); } });
  k.add(mat, g, blendY('Spine', 'Chest', 1.14, 1.28));
  k.add(trim, lat([[0.15, 1.045], [0.156, 1.06], [0.15, 1.075]], seg, { sz: 0.75, cz: -0.01 }), 'Spine');
  k.add(trim, lat([[0.094, 1.515], [0.1, 1.528], [0.088, 1.54]], seg, { sz: 0.78, cz: -0.01 }), 'Chest');
  if (emblem) {
    const e = new G.Kit('e');
    crownParts({ add: (m, gg, o) => e.add('Gold', gg, o) }, 0.32, [0, 1.3, 0.11], 'Gold');
    for (const gg of e.parts.get('Gold')) k.add(trim, deform(gg, (v) => { v.z = 0.135 + (v.z - 0.11) * 0.25 + (v.y - 1.3) * 0.08; }), 'Chest');
  }
}
function faulds(k, mat, seg) {
  for (let i = 0; i < 3; i++) {
    const y = 1.08 - i * 0.045, r = 0.168 + i * 0.008;
    k.add(mat, lat([[r - 0.006, y], [r, y - 0.012], [r + 0.004, y - 0.05], [r - 0.002, y - 0.056]], seg, { sz: 0.76, cz: -0.01 }), i === 0 ? blendY('Hips', 'Spine', 1.04, 1.08) : 'Hips');
  }
}
function pauldrons(k, mat, trim, seg, big = 1) {
  for (const [s, S] of SIDES) {
    const c = [s * 0.205, 1.43, -0.02];
    for (let i = 0; i < 3; i++) {
      const r = (0.105 + i * 0.008) * big, th0 = i === 0 ? 0 : 0.35 + i * 0.32, thL = i === 0 ? 0.75 : 0.42;
      const g = G.sphere(r, seg, 6, s > 0 ? Math.PI / 2 : -Math.PI / 2, i === 0 ? Math.PI * 2 : Math.PI, th0, thL);
      deform(g, (v) => { v.x = v.x * 1.05 + c[0]; v.y = v.y * 0.9 + c[1] - i * 0.012; v.z = v.z * 1.12 + c[2]; });
      k.add(mat, g, i === 0 ? [[`Shoulder_${S}`, 0.35], [`UpperArm_${S}`, 0.65]] : `UpperArm_${S}`);
    }
    const rim = G.sphere(0.122 * big, seg, 2, s > 0 ? Math.PI / 2 : -Math.PI / 2, Math.PI, 0.35 + 2 * 0.32 + 0.4, 0.06);
    k.add(trim, deform(rim, (v) => { v.x = v.x * 1.05 + c[0]; v.y = v.y * 0.9 + c[1] - 0.024; v.z = v.z * 1.12 + c[2]; }), `UpperArm_${S}`);
  }
}
function armsArmour(k, mat, trim, ring, { gauntlets = true } = {}) {
  for (const [s, S] of SIDES) {
    k.add(mat, limb([s * 0.21, 1.37, -0.022], [s * 0.226, 1.2, -0.028], 0.053, 0.048, ring), `UpperArm_${S}`);
    k.add(mat, ell([s * 0.229, 1.17, -0.04], [0.05, 0.05, 0.05], ring, 6, { th0: 0, thLen: Math.PI, phi0: 0, phiLen: Math.PI }), `ForeArm_${S}`);
    k.add(mat, deform(G.cyl(0.045, 0.045, 0.008, ring), (v) => { const y = v.y; v.y = v.x + 1.17; v.x = s * (0.272 + y); v.z = v.z - 0.04; }), `ForeArm_${S}`);
    k.add(mat, limb([s * 0.232, 1.145, -0.03], [s * 0.249, 0.955, -0.012], 0.047, 0.039, ring), `ForeArm_${S}`);
    k.add(trim, limb([s * 0.248, 0.97, -0.013], [s * 0.249, 0.955, -0.012], 0.042, 0.042, ring), `ForeArm_${S}`);
    if (gauntlets) {
      k.add(mat, limb([s * 0.25, 0.955, -0.01], [s * 0.253, 0.9, -0.004], 0.043, 0.05, ring, { open: true }), `Hand_${S}`);
      k.add(mat, G.box(0.055, 0.085, 0.088, 0.022, 2), `Hand_${S}`, { p: [s * 0.258, 0.85, 0.006] });
      k.add(trim, G.box(0.06, 0.016, 0.092, 0.006), `Hand_${S}`, { p: [s * 0.258, 0.875, 0.006] });
      k.add(mat, G.box(0.03, 0.05, 0.03, 0.01), `Hand_${S}`, { p: [s * 0.238, 0.86, 0.045], r: [0.3, 0, 0] });
    }
  }
}
function legArmour(k, mat, trim, ring, { boots = false } = {}) {
  for (const [s, S] of SIDES) {
    if (!boots) {
      k.add(mat, limb([s * 0.1, 0.9, 0.012], [s * 0.106, 0.58, 0.02], 0.088, 0.068, ring), `Thigh_${S}`);
      k.add(mat, ell([s * 0.108, 0.51, 0.045], [0.06, 0.065, 0.05], ring, 8, { phi0: 0, phiLen: Math.PI, th0: 0, thLen: Math.PI }), `Shin_${S}`);
      k.add(trim, ell([s * 0.165, 0.51, 0.03], [0.012, 0.05, 0.04], 8, 6), `Shin_${S}`);
      k.add(mat, lat([[0.062, 0.47], [0.066, 0.4], [0.06, 0.3], [0.05, 0.19], [0.047, 0.13], [0.052, 0.1]], ring, { cx: s * 0.11, cz: 0.0, sz: 1.08 }), `Shin_${S}`);
      k.add(trim, lat([[0.063, 0.47], [0.066, 0.455], [0.063, 0.44]], ring, { cx: s * 0.11, sz: 1.08 }), `Shin_${S}`);
    }
    // foot: sabaton lames or a boot, with a sole
    const foot = deform(G.box(0.095, 0.075, 0.25, 0.025, 2), (v) => { const t = sstep(0.0, 0.12, v.z); v.x *= 1 - t * 0.45; v.y = v.y * (1 - t * 0.35) - t * 0.012; });
    k.add(boots ? 'Leather' : mat, foot, (p) => [[`Toe_${S}`, sstep(0.07, 0.12, p.z)], [`Foot_${S}`, 1 - sstep(0.07, 0.12, p.z)]], { p: [s * 0.112, 0.052, 0.04] });
    k.add('Leather', G.box(0.1, 0.018, 0.26, 0.006), (p) => [[`Toe_${S}`, sstep(0.07, 0.12, p.z)], [`Foot_${S}`, 1 - sstep(0.07, 0.12, p.z)]], { p: [s * 0.112, 0.009, 0.04] });
    if (!boots) for (let i = 0; i < 3; i++) k.add(trim, G.box(0.098, 0.006, 0.012), `Foot_${S}`, { p: [s * 0.112, 0.09 - i * 0.006, 0.0 + i * 0.03], r: [0.5, 0, 0] });
  }
}
function cape(k, mat, trim, top, bot, a0, a1, nu, nv, { y0 = 1.49, y1 = 0.3 } = {}) {
  const f = (u, v) => {
    const a = (a0 + (a1 - a0) * v) * (u * 2 - 1);
    const rx = top[0] + (bot[0] - top[0]) * v, rz = top[1] + (bot[1] - top[1]) * v, cz = top[2] + (bot[2] - top[2]) * v;
    const fold = 1 + 0.06 * Math.sin(a * 7) * v;
    return [Math.sin(a) * rx * fold, y0 + (y1 - y0) * v, cz - Math.cos(a) * rz * fold];
  };
  k.add(mat, grid(f, nu, nv, [2, 3]), capeW);
  const hem = [...Array(nu + 1)].map((_, i) => { const p = f(i / nu, 1); return [p[0], p[1] + 0.008, p[2]]; });
  k.add(trim, tube(hem, 0.009, 5), 'Cape3');
  return f;
}

// ---------------------------------------------------------------- the royal guard
export function soldier(skel, lod) {
  const L0 = lod === 0, seg = L0 ? 22 : 10, ring = L0 ? 12 : 7;
  const k = new SkinKit(skel);
  for (const [s, S] of SIDES) {
    k.add('Mail', limb([s * 0.2, 1.44, -0.02], [s * 0.228, 1.17, -0.03], 0.058, 0.05, ring), `UpperArm_${S}`);
    k.add('Mail', limb([s * 0.1, 0.95, 0], [s * 0.108, 0.55, 0.005], 0.08, 0.062, ring), `Thigh_${S}`);
  }
  breastplate(k, 'Steel', 'Gold', seg, { emblem: L0 });
  faulds(k, 'Steel', seg);
  k.add('Leather', lat([[0.186, 0.955], [0.19, 0.975], [0.186, 0.995]], seg, { sz: 0.78, cz: -0.01 }), 'Hips');
  k.add('Gold', G.box(0.05, 0.04, 0.016, 0.006), 'Hips', { p: [0, 0.975, 0.142] });
  k.add('Mail', lat([[0.182, 0.975], [0.196, 0.86], [0.222, 0.7]], seg, { sz: 0.82, cz: -0.01 }), skirtW());
  // tabard: the royal arms in front, plain behind
  const tab = (front) => grid((u, v) => { const x = (u - 0.5) * 0.34; return [x, 0.99 - v * 0.47, (front ? 1 : -1) * (0.165 + v * 0.045 - x * x * 1.1)]; }, L0 ? 8 : 4, L0 ? 8 : 4);
  const tabW = (p) => { const t = sstep(0.9, 0.55, p.y) * 0.55, s = sstep(-0.06, 0.06, p.x); return [['Hips', 1 - t], ['Thigh_L', t * s], ['Thigh_R', t * (1 - s)]]; };
  k.add('Tabard', tab(true), tabW);
  k.add('CapeRed', tab(false), tabW);
  if (L0) for (const fz of [1, -1]) k.add('Gold', tube([...Array(9)].map((_, i) => { const x = (i / 8 - 0.5) * 0.34; return [x, 0.52, fz * (0.21 - x * x * 1.1)]; }), 0.006, 4), tabW);
  pauldrons(k, 'Steel', 'Gold', seg);
  armsArmour(k, 'Steel', 'Gold', ring);
  // gorget
  k.add('Steel', lat([[0.112, 1.455], [0.104, 1.5], [0.088, 1.54], [0.08, 1.575]], seg, { sz: 0.92, cz: -0.005 }), blendY('Chest', 'Neck', 1.53, 1.56));
  k.add('Gold', lat([[0.11, 1.452], [0.116, 1.462], [0.11, 1.472]], seg, { sz: 0.92, cz: -0.005 }), 'Chest');
  // close helm: skull, visor with eye slits, gilded circlet with fleurons, comb and plume
  const helm = lat([[0.092, 1.565], [0.112, 1.6], [0.124, 1.66], [0.124, 1.72], [0.114, 1.78], [0.09, 1.823], [0.05, 1.845], [0.001, 1.852]], seg, { sz: 1.1, cz: 0.005 });
  k.add('Steel', helm, 'Head');
  const visor = lat([[0.118, 1.6], [0.13, 1.64], [0.132, 1.7], [0.128, 1.745]], seg, { sz: 1.1, cz: 0.008, phi0: -Math.PI * 0.42, phiLen: Math.PI * 0.84 });
  deform(visor, (v) => { if (v.z > 0) v.z += 0.028 * Math.max(0, 1 - Math.abs(v.x) / 0.07) * (1 - Math.abs(v.y - 1.66) / 0.1); });
  // the lathe's phi range is around +Z when phi0 is centred on PI/2 in three's convention: rotate it to face front
  k.add('Steel', visor, 'Head', { r: [0, 0, 0] });
  for (const sx of [1, -1]) k.add('SteelDark', G.box(0.062, 0.009, 0.03), 'Head', { p: [sx * 0.042, 1.706, 0.142], r: [0, sx * -0.35, 0] });
  if (L0) for (let i = 0; i < 6; i++) k.add('SteelDark', G.cyl(0.004, 0.004, 0.02, 5), 'Head', { p: [-0.06 - (i % 2) * 0.014, 1.655 + Math.floor(i / 2) * 0.016, 0.125], r: [Math.PI / 2, 0, 0] });
  k.add('Gold', lat([[0.127, 1.755], [0.131, 1.765], [0.13, 1.785], [0.126, 1.79]], seg, { sz: 1.1, cz: 0.005 }), 'Head');
  if (L0) for (let i = 0; i < 8; i++) { const a = (i / 8) * Math.PI * 2; k.add('Gold', G.cyl(0.0, 0.014, 0.04, 4), 'Head', { p: [Math.sin(a) * 0.131, 1.805, Math.cos(a) * 0.144 + 0.005] }); }
  k.add('Gold', tube(curvePts([[0, 1.83, 0.1], [0, 1.858, 0.0], [0, 1.84, -0.1], [0, 1.79, -0.135]], 10), 0.009, 5), 'Head');
  const plumes = L0 ? 9 : 3;
  for (let i = 0; i < plumes; i++) {
    const t = plumes === 1 ? 0 : i / (plumes - 1) - 0.5, x = t * 0.07;
    k.add('Plume', ribbon(curvePts([[x * 0.3, 1.86, 0.02], [x, 1.96, -0.05 + Math.abs(t) * 0.02], [x * 1.6, 1.95, -0.2], [x * 2.2, 1.82, -0.3], [x * 2.6, 1.66, -0.32]], L0 ? 14 : 6), 0.022 - Math.abs(t) * 0.01), 'Head');
  }
  legArmour(k, 'Steel', 'Gold', ring);
  cape(k, 'CapeRed', 'Gold', [0.2, 0.14, -0.03], [0.38, 0.24, -0.12], 1.65, 1.5, L0 ? 14 : 7, L0 ? 10 : 5);
  if (L0) k.add('Gold', tube(curvePts([[-0.15, 1.47, 0.06], [0, 1.43, 0.15], [0.15, 1.47, 0.06]], 10), 0.006, 4), 'Chest');
  // sword on the left hip
  k.add('Leather', limb([0.215, 0.9, 0.07], [0.285, 0.3, -0.24], 0.024, 0.018, 6, { sx: 0.5 }), 'Hips');
  k.add('Gold', limb([0.28, 0.35, -0.22], [0.285, 0.3, -0.24], 0.021, 0.01, 6), 'Hips');
  k.add('Gold', G.box(0.16, 0.016, 0.022, 0.005), 'Hips', { p: [0.212, 0.925, 0.085], r: [0.45, 0, 0.12] });
  k.add('Leather', limb([0.21, 0.93, 0.085], [0.2, 1.03, 0.13], 0.013, 0.013, 6), 'Hips');
  k.add('Gold', G.sphere(0.022, 8, 6), 'Hips', { p: [0.198, 1.045, 0.138] });
  // halberd in the right hand: oak shaft, steel head with axe blade, spike and fluke, gold and a tassel
  const hx = -0.258, hz = 0.006;
  k.add('Wood', G.cyl(0.016, 0.017, 2.24, L0 ? 8 : 5), 'Hand_R', { p: [hx, 1.14, hz] });
  k.add('Steel', G.cyl(0.018, 0.012, 0.06, 6), 'Hand_R', { p: [hx, 0.03, hz] });
  k.add('Steel', G.cyl(0.022, 0.022, 0.12, 8), 'Hand_R', { p: [hx, 2.3, hz] });
  k.add('Gold', G.torus(0.022, 0.006, 4, 10), 'Hand_R', { p: [hx, 2.24, hz], r: [Math.PI / 2, 0, 0] });
  k.add('Steel', G.cyl(0.0, 0.02, 0.3, 4), 'Hand_R', { p: [hx, 2.51, hz] });
  const blade = new THREE.Shape();
  blade.moveTo(0.02, 2.26); blade.lineTo(0.06, 2.26); blade.quadraticCurveTo(0.12, 2.22, 0.2, 2.16);
  blade.quadraticCurveTo(0.17, 2.3, 0.2, 2.45); blade.quadraticCurveTo(0.12, 2.39, 0.06, 2.36); blade.lineTo(0.02, 2.36); blade.lineTo(0.02, 2.26);
  const fluke = new THREE.Shape();
  fluke.moveTo(-0.02, 2.29); fluke.lineTo(-0.02, 2.34); fluke.quadraticCurveTo(-0.08, 2.33, -0.14, 2.38); fluke.quadraticCurveTo(-0.09, 2.31, -0.02, 2.29);
  for (const sh of [blade, fluke]) {
    const g = new THREE.ExtrudeGeometry(sh, { depth: 0.008, bevelEnabled: true, bevelThickness: 0.002, bevelSize: 0.003, bevelSegments: 1, curveSegments: L0 ? 8 : 4 }).toNonIndexed();
    g.applyMatrix4(new THREE.Matrix4().makeBasis(new V3(0, 0, 1), new V3(0, 1, 0), new V3(-1, 0, 0)).setPosition(new V3(hx + 0.004, 0, hz)));
    k.add('Steel', g, 'Hand_R');
  }
  for (const sx of [1, -1]) k.add('Steel', G.box(0.004, 0.22, 0.012), 'Hand_R', { p: [hx + sx * 0.018, 2.14, hz] });
  k.add('Plume', G.lathe([[0.001, 0], [0.03, 0.02], [0.045, 0.1], [0.05, 0.16], [0.02, 0.18], [0.001, 0.18]], 8), 'Hand_R', { p: [hx, 2.04, hz] });
  return k;
}

// ---------------------------------------------------------------- the king
export function king(skel, lod) {
  const L0 = lod === 0, seg = L0 ? 24 : 10, ring = L0 ? 12 : 7;
  const k = new SkinKit(skel);
  // face and head
  const hc = [0, 1.69, 0.012];
  const face = ell(hc, [0.093, 0.118, 0.103], L0 ? 32 : 14, L0 ? 24 : 10);
  deform(face, (v) => {
    const dy = v.y - hc[1], dz = v.z - hc[2];
    if (dy < -0.02) { const t = (-0.02 - dy) / 0.1; v.x *= 1 - t * 0.38; if (dz > 0) v.z += t * 0.012; }
    if (dz > 0.05 && Math.abs(dy - 0.01) < 0.03) v.x *= 1.03;
    for (const sx of [1, -1]) {
      const d = Math.hypot(v.x - sx * 0.034, v.y - 1.703, v.z - (hc[2] + 0.088));
      if (d < 0.032 && dz > 0) v.z -= 0.017 * (1 - (d / 0.032) ** 2);
    }
  });
  k.add('Skin', face, 'Head');
  k.add('Skin', ell([0, 1.69, 0.1], [0.013, 0.032, 0.02], 10, 8), 'Head', { r: [0, 0, 0] });
  k.add('Skin', ell([0, 1.668, 0.112], [0.014, 0.012, 0.013], 10, 8), 'Head');
  k.add('Skin', ell([0, 1.722, 0.088], [0.072, 0.012, 0.022], 16, 8), 'Head');
  for (const sx of [1, -1]) {
    k.add('EyeWhite', G.sphere(0.0135, 12, 8), 'Head', { p: [sx * 0.034, 1.703, 0.088] });
    k.add('Iris', G.sphere(0.0072, 8, 6), 'Head', { p: [sx * 0.034, 1.7035, 0.0985] });
    k.add('Skin', G.sphere(0.0148, 12, 6, 0, Math.PI * 2, 0, Math.PI * 0.3), 'Head', { p: [sx * 0.034, 1.703, 0.088], r: [0.12, 0, 0] });
    k.add('Hair', ell([sx * 0.036, 1.723, 0.1], [0.022, 0.005, 0.008], 8, 4), 'Head', { r: [0, 0, 0] });
    k.add('Skin', ell([sx * 0.092, 1.69, 0.0], [0.012, 0.03, 0.02], 8, 6), 'Head');
  }
  k.add('Iris', G.box(0.032, 0.004, 0.006, 0.0015), 'Head', { p: [0, 1.647, 0.106] });
  // hair, beard, moustache
  const hair = ell([0, 1.695, 0.0], [0.103, 0.124, 0.112], L0 ? 24 : 12, L0 ? 16 : 8, { th0: 0, thLen: Math.PI * 0.62 });
  deform(hair, (v) => { if (v.z > 0.04 && v.y < 1.79) v.z -= (v.z - 0.04) * 0.8; });
  k.add('Hair', hair, 'Head');
  k.add('Hair', lat([[0.1, 1.72], [0.112, 1.64], [0.118, 1.56], [0.12, 1.5]], seg, { sz: 1.0, cz: -0.02, phi0: Math.PI * 0.62, phiLen: Math.PI * 0.76 }), blendY('Neck', 'Head', 1.58, 1.66));
  const beard = ell([0, 1.668, 0.02], [0.094, 0.112, 0.098], L0 ? 28 : 12, L0 ? 18 : 8, { th0: Math.PI * 0.6, thLen: Math.PI * 0.4 });
  deform(beard, (v) => {
    if (v.z < -0.02) v.z = -0.02 + (v.z + 0.02) * 0.3;
    if (v.y < 1.6) { const t = (1.6 - v.y) / 0.05; v.y -= t * 0.035; v.x *= 1 - t * 0.4; v.z += t * 0.015; }
    const j = Math.sin(v.x * 140) * Math.sin(v.y * 120) * 0.004; v.z += j;
  });
  k.add('Hair', beard, 'Head');
  for (const sx of [1, -1]) k.add('Hair', tube(curvePts([[0, 1.662, 0.112], [sx * 0.03, 1.656, 0.108], [sx * 0.05, 1.64, 0.096], [sx * 0.056, 1.618, 0.088]], 8), 0.0075, 6), 'Head');
  k.add('Skin', limb([0, 1.5, -0.01], [0, 1.62, 0.0], 0.055, 0.052, ring), blendY('Chest', 'Neck', 1.52, 1.56));
  // the crown on a velvet cap
  crownParts({ add: (m, g, o) => k.add(m === 'MarbleWhite' ? 'Robe' : m, g, 'Head', o) }, 0.62, [0, 1.77, 0.0], 'Robe');
  // gilded armour under an ermine capelet and a purple mantle
  breastplate(k, 'KingArmor', 'Gold', seg, { emblem: L0 });
  faulds(k, 'KingArmor', seg);
  pauldrons(k, 'KingArmor', 'Gold', seg, 1.14);
  for (const [s, S] of SIDES) {
    k.add('Robe', limb([s * 0.2, 1.42, -0.02], [s * 0.228, 1.17, -0.03], 0.062, 0.058, ring), `UpperArm_${S}`);
    k.add('Robe', limb([s * 0.229, 1.17, -0.03], [s * 0.245, 1.02, -0.016], 0.058, 0.06, ring, { open: true }), `ForeArm_${S}`);
  }
  armsArmour(k, 'KingArmor', 'Gold', ring, { gauntlets: false });
  for (const [s, S] of SIDES) {
    // bare hands with gold rings: palm, four fingers, thumb
    k.add('Skin', G.box(0.026, 0.08, 0.075, 0.012, 2), `Hand_${S}`, { p: [s * 0.256, 0.875, 0.004] });
    for (let f = 0; f < 4; f++) k.add('Skin', limb([s * 0.258, 0.84, -0.026 + f * 0.019], [s * 0.262, 0.785, -0.024 + f * 0.018], 0.0085, 0.0075, 6), `Hand_${S}`);
    k.add('Skin', limb([s * 0.248, 0.88, 0.035], [s * 0.244, 0.835, 0.06], 0.01, 0.009, 6), `Hand_${S}`);
    k.add('Gold', G.torus(0.0095, 0.0025, 4, 10), `Hand_${S}`, { p: [s * 0.259, 0.83, -0.007], r: [Math.PI / 2, 0, 0] });
    k.add(s > 0 ? 'Ruby' : 'Sapphire', G.sphere(0.005, 6, 4), `Hand_${S}`, { p: [s * 0.268, 0.83, -0.007] });
  }
  const capelet = lat([[0.095, 1.56], [0.16, 1.515], [0.26, 1.44], [0.31, 1.36], [0.325, 1.27], [0.322, 1.24]], seg, { sz: 0.8, cz: -0.015 });
  deform(capelet, (v) => { const a = Math.atan2(v.x, v.z); v.y += 0.012 * Math.sin(a * 9) * sstep(1.45, 1.3, v.y); });
  k.add('Ermine', G.scaleUV(capelet, 5, 1.2), blendY('Chest', 'Neck', 1.53, 1.56));
  k.add('Gold', tube(curvePts([[-0.1, 1.5, 0.09], [0, 1.47, 0.12], [0.1, 1.5, 0.09]], 8), 0.007, 5), 'Chest');
  k.add('Gold', G.sphere(0.02, 10, 8), 'Chest', { p: [0, 1.465, 0.125] });
  k.add('Ruby', G.sphere(0.012, 8, 6), 'Chest', { p: [0, 1.465, 0.142] });
  const mf = cape(k, 'Robe', 'Gold', [0.27, 0.2, -0.02], [0.52, 0.34, -0.14], 1.85, 1.75, L0 ? 16 : 8, L0 ? 12 : 6, { y0: 1.42, y1: 0.04 });
  for (const u of [0, 1]) {
    const pts = [...Array(9)].map((_, j) => mf(u, j / 8));
    k.add('Ermine', G.sweep([[-0.045, 0.004], [0.045, 0.004]], pts, { uScale: 0.09, vScale: 0.3 }), capeW);
  }
  // long robe: the front follows the legs, the back hangs from the hips (so it drapes when seated)
  const robe = lat([[0.2, 1.06], [0.215, 0.95], [0.255, 0.7], [0.3, 0.4], [0.33, 0.1], [0.332, 0.06]], seg, { sz: 0.86, cz: -0.01 });
  const robeW = (p) => {
    const front = sstep(-0.06, 0.04, p.z), s = sstep(-0.07, 0.07, p.x);
    const tThigh = sstep(0.95, 0.62, p.y) * front, tShin = sstep(0.5, 0.42, p.y) * front;
    const leg = (b) => [[`${b}_L`, s], [`${b}_R`, 1 - s]];
    const w = [['Hips', 1 - tThigh]];
    for (const [b, x] of leg('Thigh')) w.push([b, x * tThigh * (1 - tShin)]);
    for (const [b, x] of leg('Shin')) w.push([b, x * tShin]);
    return w;
  };
  k.add('Robe', robe, robeW);
  k.add('Gold', lat([[0.33, 0.055], [0.336, 0.075], [0.329, 0.095]], seg, { sz: 0.86, cz: -0.01 }), robeW);
  k.add('Gold', grid((u, v) => { const y = 1.0 - v * 0.94, r = 0.205 + (0.332 - 0.205) * sstep(1.06, 0.06, y) * 1.0; return [(u - 0.5) * 0.07, y, r * 0.86 - 0.004 + 0.012]; }, 2, L0 ? 10 : 5), robeW);
  k.add('Gold', lat([[0.193, 1.0], [0.197, 1.02], [0.193, 1.04]], seg, { sz: 0.8, cz: -0.01 }), 'Hips');
  for (let i = 0; i < 5; i++) k.add(i % 2 ? 'Sapphire' : 'Ruby', G.sphere(0.01, 8, 6), 'Hips', { p: [(i - 2) * 0.05, 1.02, 0.16 - Math.abs(i - 2) * 0.012] });
  // boots
  for (const [s, S] of SIDES) k.add('Leather', limb([s * 0.11, 0.38, 0], [s * 0.112, 0.08, -0.01], 0.058, 0.052, ring), `Shin_${S}`);
  legArmour(k, 'KingArmor', 'Gold', ring, { boots: true });
  // sceptre in the right hand
  const sx = -0.258, sz = 0.006;
  k.add('Gold', G.cyl(0.012, 0.012, 0.74, 8), 'Hand_R', { p: [sx, 1.03, sz] });
  k.add('Gold', G.lathe([[0.001, 0], [0.02, 0.01], [0.016, 0.04], [0.026, 0.07], [0.012, 0.09]], 10), 'Hand_R', { p: [sx, 1.38, sz] });
  k.add('Gold', G.sphere(0.04, 14, 10), 'Hand_R', { p: [sx, 1.5, sz] });
  k.add('Gold', G.torus(0.04, 0.005, 4, 16), 'Hand_R', { p: [sx, 1.5, sz], r: [Math.PI / 2, 0, 0] });
  k.add('Gold', G.box(0.012, 0.09, 0.012), 'Hand_R', { p: [sx, 1.58, sz] });
  k.add('Gold', G.box(0.06, 0.012, 0.012), 'Hand_R', { p: [sx, 1.59, sz] });
  k.add('Ruby', G.sphere(0.012, 8, 6), 'Hand_R', { p: [sx, 1.5, sz + 0.04] });
  k.add('Crystal', G.sphere(0.01, 6, 4), 'Hand_R', { p: [sx, 1.63, sz] });
  k.add('Gold', G.sphere(0.02, 8, 6), 'Hand_R', { p: [sx, 0.65, sz] });
  return k;
}

// ---------------------------------------------------------------- animation
const ATT = {       // attention: the standing guard
  UpperArm_L: [0, 0, 2], ForeArm_L: [-8, 0, 0], Hand_L: [0, 0, 0],
  Thigh_L: [0, 0, 0], Thigh_R: [0, 0, 0],
};
// the right hand keeps the halberd upright at a point relative to the hips
function holdSpear(sk, at, tilt = [0, 0, 0]) {
  ik(sk, 'UpperArm_R', 'ForeArm_R', 'Hand_R', at, [-0.6, 0.2, -1]);
  orient(sk, 'Hand_R', tilt);
}
const hipsAt = (sk, off) => worldPos(sk.bones.Hips).add(new V3(...off)).toArray();
const breathe = (t, T = 4) => Math.sin((t / T) * Math.PI * 2);

function standPose(sk, t, { look = 0, spearUp = 0.88 } = {}) {
  const b = breathe(t);
  applyPose(sk, { ...ATT, Spine: [b * 0.5, 0, 0], Chest: [b * 0.9, 0, 0], Neck: [-1 - b * 0.4, look * 0.4, 0], Head: [-2, look * 0.6, 0] }, { Hips: [0, 0.004 * b, 0] });
  holdSpear(sk, [-0.285, spearUp + 0.004 * b, 0.09]);
}
function march(sk, t, T = 1.2, amp = 1) {
  const p = (t / T) * Math.PI * 2, s = Math.sin(p), c = Math.cos(p);
  const swingL = Math.max(0, c), swingR = Math.max(0, -c);
  const pose = {
    Thigh_L: [-27 * s * amp, 0, 0], Thigh_R: [27 * s * amp, 0, 0],
    Shin_L: [6 + 52 * swingL * swingL * amp + 6 * Math.max(0, -s), 0, 0], Shin_R: [6 + 52 * swingR * swingR * amp + 6 * Math.max(0, s), 0, 0],
    Foot_L: [-10 * Math.max(0, s) * amp + 14 * Math.max(0, -s) * swingR * amp, 0, 0], Foot_R: [-10 * Math.max(0, -s) * amp + 14 * Math.max(0, s) * swingL * amp, 0, 0],
    Hips: [2, 5 * s * amp, 0], Spine: [1, -3 * s * amp, 0], Chest: [1, -3 * s * amp, 0], Neck: [-2, 1.5 * s, 0], Head: [-1, 1.5 * s, 0],
    UpperArm_L: [22 * s * amp, 0, 3], ForeArm_L: [-12 - 14 * Math.max(0, -s) * amp, 0, 0],
    Cape1: [4 + 3 * Math.abs(c), 0, -2 * s], Cape2: [3 + 4 * Math.abs(s), 0, -3 * s], Cape3: [2 + 5 * Math.abs(c), 0, -4 * s],
  };
  applyPose(sk, pose, { Hips: [0.02 * s * amp, -0.012 - 0.03 * s * s * amp, 0] });
  holdSpear(sk, hipsAt(sk, [-0.29, -0.06, 0.1]));
}
// kneeling: right knee down, left foot planted, head bowed, spear planted, left hand on the knee
const KNEEL_OFF = [0, -0.45, -0.4];
function kneelPose(sk, t, k, { breath = 0 } = {}) {
  // k: 0 standing .. 1 kneeling and bowed
  const step = easeIO(Math.min(1, k / 0.3)), down = easeIO(Math.min(1, Math.max(0, (k - 0.2) / 0.6))), bow = easeIO(Math.max(0, (k - 0.7) / 0.3));
  const b = breathe(t) * breath;
  const upper = { Hips: [6 * down, 0, 0], Spine: [8 * down + b * 0.5, 0, 0], Chest: [6 * down + b * 0.8, 0, 0], Neck: [-1 + 25 * bow, 0, 0], Head: [-2 + 12 * bow, 0, 0], Cape1: [6 * down, 0, 0], Cape2: [14 * down, 0, 0], Cape3: [22 * down, 0, 0], UpperArm_L: [0, 0, 2], ForeArm_L: [-8, 0, 0] };
  applyPose(sk, upper, { Hips: [0, KNEEL_OFF[1] * down + 0.003 * b, KNEEL_OFF[2] * (0.35 * step + 0.65 * down)] });
  // left foot stays planted; the right foot steps back then the knee comes down
  ik(sk, 'Thigh_L', 'Shin_L', 'Foot_L', [0.112, 0.09, -0.02], [0.3, 0, 1]);
  orient(sk, 'Foot_L', [0, 0, 0]);
  const lift = Math.sin(Math.min(1, k / 0.45) * Math.PI) * 0.12;
  const back = [-0.112, 0.09 + lift + 0.12 * down, -0.02 - 0.82 * easeIO(Math.min(1, k / 0.5))];
  ik(sk, 'Thigh_R', 'Shin_R', 'Foot_R', back, [0, -0.6 * down, 1]);
  orient(sk, 'Foot_R', [98 * down, 0, 0]);
  applyPose(sk, { Toe_R: [-62 * down, 0, 0] });
  // spear planted, left hand onto the left knee
  const spear = [-0.3, 0.88 - 0.02 * down, 0.09 - 0.32 * down];
  holdSpear(sk, spear);
  const knee = worldPos(sk.bones.Shin_L);
  const rest = hipsAt(sk, [0.27, -0.1, 0.05]);
  const onKnee = [knee.x + 0.03, knee.y + 0.07, knee.z - 0.03];
  const m = easeIO(Math.min(1, Math.max(0, (k - 0.3) / 0.5)));
  ik(sk, 'UpperArm_L', 'ForeArm_L', 'Hand_L', rest.map((r, i) => r + (onKnee[i] - r) * m), [1, 0.3, -1]);
  orient(sk, 'Hand_L', [-80 * m, 0, 10 * m]);
}
function salutePose(sk, t, T) {
  const up = easeIO(Math.min(1, t / 0.55)), down = easeIO(Math.min(1, Math.max(0, (t - (T - 0.7)) / 0.7)));
  const m = up * (1 - down), b = breathe(t) * 0.5;
  applyPose(sk, { ...ATT, Spine: [b * 0.4, 0, 0], Chest: [-2 * m + b * 0.8, 0, 0], Neck: [-1 - 8 * m, 0, 0], Head: [-2 - 6 * m, 0, 0] });
  const from = [-0.285, 0.88, 0.09], to = [-0.19, 1.0, 0.27];
  holdSpear(sk, from.map((f, i) => f + (to[i] - f) * m));
  const restL = [0.27, 0.9, 0.04], heart = [0.06, 1.3, 0.2];
  ik(sk, 'UpperArm_L', 'ForeArm_L', 'Hand_L', restL.map((f, i) => f + (heart[i] - f) * m), [1, -0.5, -0.5]);
  orient(sk, 'Hand_L', [-90 * m, 0, -80 * m]);
}

export function soldierClips(sk) {
  return [
    sampleClip(sk, 'march', 1.2, (t) => march(sk, t), { loop: true }),
    sampleClip(sk, 'mark_time', 1.2, (t) => march(sk, t, 1.2, 0.45), { loop: true }),
    sampleClip(sk, 'stand', 4, (t) => standPose(sk, t), { loop: true }),
    sampleClip(sk, 'guard_idle', 8, (t) => standPose(sk, t * 0.5, { look: 14 * Math.sin((t / 8) * Math.PI * 2) * Math.abs(Math.sin((t / 8) * Math.PI * 2)) }), { loop: true }),
    sampleClip(sk, 'salute', 3.2, (t) => salutePose(sk, t, 3.2)),
    sampleClip(sk, 'kneel', 2.2, (t) => kneelPose(sk, t, t / 2.2, { breath: 0 })),
    sampleClip(sk, 'kneel_idle', 4, (t) => kneelPose(sk, t, 1, { breath: 1 }), { loop: true }),
    sampleClip(sk, 'rise', 1.8, (t) => kneelPose(sk, t, 1 - easeIO(t / 1.8) , { breath: 0 })),
  ];
}

// ---------------------------------------------------------------- the seated king
// Root stands on the footstool (throne local y = FOOTSTOOL_Y, z = 0): hips on the cushion.
export const KING_ROOT = [0, FOOTSTOOL_Y, 0];
const SIT_OFF = [0, THRONE_SEAT + 0.07 - FOOTSTOOL_Y - 0.97, -0.08];
function sitPose(sk, t, { look = 0, nod = 0, raise = 0, greet = 0 } = {}) {
  const b = breathe(t, 5);
  applyPose(sk, {
    Hips: [-3, 0, 0], Spine: [-2 + b * 0.6, 0, 0], Chest: [-2 + b * 1.0, 0, 0],
    Neck: [-3 + nod * 14, look * 0.45, 0], Head: [-4 + nod * 8 - raise * 4, look * 0.55, 0],
    Thigh_L: [-75, 0, -6], Thigh_R: [-75, 0, 6], Shin_L: [76, 0, 0], Shin_R: [76, 0, 0],
    Cape1: [12, 0, 0], Cape2: [55, 0, 0], Cape3: [30, 0, 0],
  }, { Hips: [SIT_OFF[0], SIT_OFF[1] + 0.002 * b, SIT_OFF[2]] });
  for (const [s, S] of SIDES) orient(sk, `Foot_${S}`, [0, 0, 0]);
  // hands on the armrest scrolls (throne local -> king local: minus KING_ROOT)
  const arm = (s) => [s * (s > 0 ? 0.56 : 0.47), THRONE_SEAT - 0.07 + 0.47 + 0.035 - FOOTSTOOL_Y + 0.04, 0.1];
  const L = arm(1), R = arm(-1);
  const up = [-0.36, 1.25, 0.32], hi = [0.3, 1.05, 0.38];
  ik(sk, 'UpperArm_R', 'ForeArm_R', 'Hand_R', R.map((r, i) => r + (up[i] - r) * raise), [-1, -0.2, -0.6]);
  orient(sk, 'Hand_R', [-10 * raise, 0, 14 - 10 * raise]);
  ik(sk, 'UpperArm_L', 'ForeArm_L', 'Hand_L', L.map((r, i) => r + (hi[i] - r) * greet), [1, -0.2, -0.6]);
  orient(sk, 'Hand_L', [-78 + 168 * greet, 0, -60 * greet]);
}
export function kingClips(sk) {
  const wave = (t, T, a = 0.6, b = 0.6) => easeIO(Math.min(1, t / a)) * (1 - easeIO(Math.min(1, Math.max(0, (t - (T - b)) / b))));
  return [
    sampleClip(sk, 'sit_idle', 10, (t) => sitPose(sk, t, { look: 9 * Math.sin((t / 10) * Math.PI * 2) }), { loop: true }),
    sampleClip(sk, 'sit_nod', 2.6, (t) => sitPose(sk, t, { nod: Math.sin(Math.min(1, t / 2.6) * Math.PI) })),
    sampleClip(sk, 'sit_raise', 3.4, (t) => sitPose(sk, t, { raise: wave(t, 3.4, 0.8, 0.9), nod: -0.3 * wave(t, 3.4, 0.8, 0.9) })),
    sampleClip(sk, 'sit_greet', 3.0, (t) => sitPose(sk, t, { greet: wave(t, 3.0, 0.7, 0.8), nod: 0.4 * wave(t, 3.0, 1.0, 0.8) })),
  ];
}

// ---------------------------------------------------------------- export
async function exportChar(out, name, build, clips, log, q) {
  const specs = charSpecs(q);
  const mats = makeMaterials(specs);
  const sk = makeSkeleton(joints());
  const root = new THREE.Group(); root.name = name;
  const arm = new THREE.Group(); arm.name = 'Armature';
  root.add(arm); arm.add(sk.root);
  resetPose(sk);
  root.updateMatrixWorld(true);
  const skeleton = new THREE.Skeleton(sk.list);
  let tris = [];
  for (const lod of [0, 1]) {
    const kit = build(sk, lod);
    const mesh = kit.build(mats, `Body_LOD${lod}`);
    arm.add(mesh);
    mesh.bind(skeleton, new THREE.Matrix4());
    tris.push(Math.round(mesh.geometry.index.count / 3));
  }
  const anims = clips(sk);
  const bytes = await exportGLB(root, path.join(out, `models/${name}.glb`), { specs, animations: anims });
  log(`${name}.glb ${(bytes / 1048576).toFixed(2)} MB, LOD0 ${tris[0]} / LOD1 ${tris[1]} triangles, clips: ${anims.map((a) => a.name).join(' ')}`);
}

export async function buildAll(out, log, q = 1) {
  await exportChar(out, 'soldier', soldier, soldierClips, log, q);
  await exportChar(out, 'king', king, kingClips, log, q);
}
