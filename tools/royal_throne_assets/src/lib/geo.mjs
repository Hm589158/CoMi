// Geometry helpers: profiles swept along lines and arcs, lathes, bevelled boxes, UV projection,
// vertex colours, and a Kit that merges parts into one mesh per material (few draw calls).
import * as THREE from 'three';
import { mergeGeometries, mergeVertices } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import { RoundedBoxGeometry } from 'three/examples/jsm/geometries/RoundedBoxGeometry.js';

export { THREE };
const V3 = THREE.Vector3;

// ---------------------------------------------------------------- transforms
export function xf(geo, { p = [0, 0, 0], r = [0, 0, 0], s = [1, 1, 1], order = 'XYZ' } = {}) {
  const m = new THREE.Matrix4().compose(new V3(...p), new THREE.Quaternion().setFromEuler(new THREE.Euler(...r, order)), new V3(...(Array.isArray(s) ? s : [s, s, s])));
  geo.applyMatrix4(m);
  return geo;
}
export const clone = (g) => g.clone();

// ---------------------------------------------------------------- primitives
export function box(w, h, d, r = 0, seg = 2) {
  if (r <= 0) return new THREE.BoxGeometry(w, h, d);
  return new RoundedBoxGeometry(w, h, d, seg, Math.min(r, w / 2 - 1e-4, h / 2 - 1e-4, d / 2 - 1e-4));
}
export const cyl = (rt, rb, h, seg = 24, open = false) => new THREE.CylinderGeometry(rt, rb, h, seg, 1, open);
export const sphere = (r, ws = 24, hs = 16, ps = 0, pl = Math.PI * 2, ts = 0, tl = Math.PI) => new THREE.SphereGeometry(r, ws, hs, ps, pl, ts, tl);
export const torus = (R, r, rs = 12, ts = 32, arc = Math.PI * 2) => new THREE.TorusGeometry(R, r, rs, ts, arc);
// profile [[radius, y], ...] bottom to top
// Profiles may be listed in either direction: faces are made to point outward (a profile that
// mostly runs downward on its outer side is reversed).
export function lathe(profile, seg = 32, phiStart = 0, phiLength = Math.PI * 2) {
  let sum = 0;
  for (let i = 0; i < profile.length - 1; i++) sum += (profile[i][0] + profile[i + 1][0]) * (profile[i + 1][1] - profile[i][1]);
  if (sum < 0) profile = profile.slice().reverse();
  return new THREE.LatheGeometry(profile.map(([x, y]) => new THREE.Vector2(Math.max(1e-4, x), y)), seg, phiStart, phiLength);
}

// a closed or open 2D profile [[x, y]...] swept along a path of points.
// Frames: profile x goes along `side`, y along `up`. By default up = world Y and side = up x t;
// pass `ups` (and optionally `sides`) per point for arcs and other non-horizontal paths.
// uv: u = distance along the profile / uScale, v = distance along the path / vScale.
// Winding is chosen per quad so faces always point along the profile's outward normal
// (profiles are listed counter-clockwise: out along +x, up, back).
export function sweep(profile, path, { closed = false, ups = null, sides = null, uScale = 1, vScale = 1, smooth = true, caps = false, loop = false } = {}) {
  const P = profile.length;
  const pts = path.map((p) => new V3(...p));
  if (loop) pts.push(pts[0].clone());
  const N = pts.length;
  const frames = [];
  for (let i = 0; i < N; i++) {
    let a = pts[Math.max(0, i - 1)], b = pts[Math.min(N - 1, i + 1)];
    if (loop && (i === 0 || i === N - 1)) { a = pts[N - 2]; b = pts[1]; }
    const t = new V3().subVectors(b, a).normalize();
    if (sides && ups) { frames.push({ side: new V3(...sides[i]).normalize(), up: new V3(...ups[i]).normalize() }); continue; }
    let up = ups ? new V3(...ups[i]) : new V3(0, 1, 0);
    if (!ups && Math.abs(up.dot(t)) > 0.98) up = new V3(0, 0, 1);
    const side = new V3().crossVectors(up, t).normalize();
    const u2 = new V3().crossVectors(t, side).normalize();
    frames.push({ side, up: u2 });
  }
  const pn = profile.map((_, j) => {
    let a = profile[Math.max(0, j - 1)], b = profile[Math.min(P - 1, j + 1)];
    if (closed) { a = profile[(j - 1 + P) % P]; b = profile[(j + 1) % P]; }
    const nx = (b[1] - a[1]), ny = -(b[0] - a[0]);
    const l = Math.hypot(nx, ny) || 1; return [nx / l, ny / l];
  });
  const pu = [0]; for (let j = 1; j <= P; j++) { const q = profile[j % P], r = profile[j - 1]; pu.push(pu[j - 1] + Math.hypot(q[0] - r[0], q[1] - r[1])); }
  const pv = [0]; for (let i = 1; i < N; i++) pv.push(pv[i - 1] + pts[i].distanceTo(pts[i - 1]));
  const pos = [], nor = [], uv = [];
  const vert = (i, j, jj) => {
    const f = frames[i], [x, y] = profile[j], [nx, ny] = pn[j];
    const p = pts[i].clone().addScaledVector(f.side, x).addScaledVector(f.up, y);
    const n = f.side.clone().multiplyScalar(nx).addScaledVector(f.up, ny).normalize();
    return { p, n, uv: [pu[jj] / uScale, pv[i] / vScale] };
  };
  const J = closed ? P : P - 1;
  const e1 = new V3(), e2 = new V3(), fn = new V3();
  for (let i = 0; i < N - 1; i++) for (let j = 0; j < J; j++) {
    const j2 = (j + 1) % P;
    const a = vert(i, j, j), b = vert(i, j2, j + 1), c = vert(i + 1, j2, j + 1), d = vert(i + 1, j, j);
    fn.crossVectors(e1.subVectors(b.p, a.p), e2.subVectors(c.p, a.p));
    if (fn.lengthSq() < 1e-14) fn.crossVectors(e1.subVectors(c.p, a.p), e2.subVectors(d.p, a.p));
    fn.normalize();
    const avg = a.n.clone().add(b.n).add(c.n).add(d.n);
    const flip = fn.dot(avg) < 0;
    if (!smooth) { const f2 = flip ? fn.clone().negate() : fn.clone(); a.n = b.n = c.n = d.n = f2; }
    const order = flip ? [a, c, b, a, d, c] : [a, b, c, a, c, d];
    for (const v of order) { pos.push(v.p.x, v.p.y, v.p.z); nor.push(v.n.x, v.n.y, v.n.z); uv.push(...v.uv); }
  }
  let g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.setAttribute('normal', new THREE.Float32BufferAttribute(nor, 3));
  g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
  if (caps && !loop) {
    const shape = new THREE.Shape(profile.map(([x, y]) => new THREE.Vector2(x, y)));
    const parts = [g];
    for (const [i, flip] of [[0, true], [N - 1, false]]) {
      const cg = new THREE.ShapeGeometry(shape).toNonIndexed();
      const f = frames[i], t = new V3().crossVectors(f.side, f.up);
      const m = new THREE.Matrix4().makeBasis(f.side, f.up, t).setPosition(pts[i]);
      cg.applyMatrix4(m);
      if (flip) flipFaces(cg);
      parts.push(cg);
    }
    g = merge(parts);
  }
  return g;
}
export function flipFaces(g) {
  const p = g.attributes.position.array, n = g.attributes.normal?.array, u = g.attributes.uv?.array;
  for (let i = 0; i < p.length; i += 9) for (let k = 0; k < 3; k++) { const t = p[i + 3 + k]; p[i + 3 + k] = p[i + 6 + k]; p[i + 6 + k] = t; }
  if (n) { for (let i = 0; i < n.length; i++) n[i] = -n[i]; for (let i = 0; i < n.length; i += 9) for (let k = 0; k < 3; k++) { const t = n[i + 3 + k]; n[i + 3 + k] = n[i + 6 + k]; n[i + 6 + k] = t; } }
  if (u) for (let i = 0; i < u.length; i += 6) for (let k = 0; k < 2; k++) { const t = u[i + 2 + k]; u[i + 2 + k] = u[i + 4 + k]; u[i + 4 + k] = t; }
  return g;
}

// straight path from a to b in `n` steps
export const line = (a, b, n = 1) => [...Array(n + 1)].map((_, i) => [a[0] + (b[0] - a[0]) * i / n, a[1] + (b[1] - a[1]) * i / n, a[2] + (b[2] - a[2]) * i / n]);
// arc in a vertical plane: centre c, radius r, angles a0..a1 (0 = +side), plane along axis 'x' or 'z'
export function arcPath(c, r, a0, a1, n, plane = 'z') {
  return [...Array(n + 1)].map((_, i) => {
    const a = a0 + (a1 - a0) * i / n;
    return plane === 'z' ? [c[0], c[1] + Math.sin(a) * r, c[2] + Math.cos(a) * r] : [c[0] + Math.cos(a) * r, c[1] + Math.sin(a) * r, c[2]];
  });
}

// mouldings (profiles in metres; x = outward, y = up)
export const PROFILES = {
  ogee: (s = 1) => [[0, 0], [0.04, 0], [0.05, 0.02], [0.08, 0.05], [0.1, 0.09], [0.1, 0.12], [0.14, 0.13], [0.15, 0.15], [0, 0.15]].map(([x, y]) => [x * s, y * s]),
  bead: (r = 0.03, n = 8) => [...Array(n + 1)].map((_, i) => { const a = -Math.PI / 2 + Math.PI * i / n; return [Math.cos(a) * r, Math.sin(a) * r + r]; }),
  cornice: (s = 1) => [[0, 0], [0.05, 0], [0.05, 0.06], [0.09, 0.08], [0.12, 0.14], [0.16, 0.2], [0.24, 0.24], [0.3, 0.26], [0.3, 0.36], [0.36, 0.38], [0.36, 0.44], [0, 0.44]].map(([x, y]) => [x * s, y * s]),
};

// ---------------------------------------------------------------- UVs and colours
// world-space box projection: each triangle takes the two axes across its normal (scale: metres per UV unit)
export function boxUV(g, scale = 1, offset = [0, 0, 0]) {
  g = g.index ? g.toNonIndexed() : g;
  const p = g.attributes.position, uv = new Float32Array(p.count * 2);
  const a = new V3(), b = new V3(), c = new V3(), n = new V3();
  for (let i = 0; i < p.count; i += 3) {
    a.fromBufferAttribute(p, i); b.fromBufferAttribute(p, i + 1); c.fromBufferAttribute(p, i + 2);
    n.subVectors(b, a).cross(new V3().subVectors(c, a));
    const ax = Math.abs(n.x), ay = Math.abs(n.y), az = Math.abs(n.z);
    for (let k = 0; k < 3; k++) {
      const v = [a, b, c][k];
      let u, w;
      if (ay >= ax && ay >= az) { u = v.x + offset[0]; w = v.z + offset[2]; }
      else if (ax >= az) { u = v.z + offset[2]; w = -(v.y + offset[1]); }
      else { u = v.x + offset[0]; w = -(v.y + offset[1]); }
      uv[(i + k) * 2] = u / scale; uv[(i + k) * 2 + 1] = w / scale;
    }
  }
  g.setAttribute('uv', new THREE.BufferAttribute(uv, 2));
  return g;
}
export function scaleUV(g, su, sv = su, ou = 0, ov = 0) {
  const uv = g.attributes.uv; if (!uv) return g;
  for (let i = 0; i < uv.count; i++) uv.setXY(i, uv.getX(i) * su + ou, uv.getY(i) * sv + ov);
  return g;
}
export function color(g, c) {
  const n = g.attributes.position.count, a = new Float32Array(n * 3);
  for (let i = 0; i < n; i++) { a[i * 3] = c[0]; a[i * 3 + 1] = c[1]; a[i * 3 + 2] = c[2]; }
  g.setAttribute('color', new THREE.BufferAttribute(a, 3));
  return g;
}
// darken vertices by height (cheap baked occlusion near floors and in crevices)
export function aoByHeight(g, y0, y1, k = 0.5) {
  const p = g.attributes.position, c = g.attributes.color;
  for (let i = 0; i < p.count; i++) {
    const t = Math.min(1, Math.max(0, (p.getY(i) - y0) / (y1 - y0)));
    const f = 1 - k * (1 - t);
    c.setXYZ(i, c.getX(i) * f, c.getY(i) * f, c.getZ(i) * f);
  }
  return g;
}

// sRGB hex -> linear [r,g,b] (vertex colours are linear in glTF)
export function lin(h) {
  const f = (x) => { x /= 255; return x <= 0.04045 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4); };
  return [f((h >> 16) & 255), f((h >> 8) & 255), f(h & 255)];
}

// ---------------------------------------------------------------- merge
const ATTRS = ['position', 'normal', 'uv', 'color'];
export function normalize(g) {
  g = g.index ? g.toNonIndexed() : g;
  for (const k of Object.keys(g.attributes)) if (!ATTRS.includes(k)) g.deleteAttribute(k);
  if (!g.attributes.normal) g.computeVertexNormals();
  if (!g.attributes.uv) g.setAttribute('uv', new THREE.BufferAttribute(new Float32Array(g.attributes.position.count * 2), 2));
  if (!g.attributes.color) color(g, [1, 1, 1]);
  g.morphAttributes = {};
  return g;
}
export function merge(list) {
  const gs = list.map(normalize);
  return mergeGeometries(gs, false);
}

// Collects parts per material and builds one mesh per material.
export class Kit {
  constructor(name) { this.name = name; this.parts = new Map(); }
  add(mat, geo, opts) {
    if (opts) xf(geo, opts);
    if (!this.parts.has(mat)) this.parts.set(mat, []);
    this.parts.get(mat).push(normalize(geo));
    return this;
  }
  // materials: {name: THREE.Material}. One mesh, one surface per material (a single
  // multi-surface mesh is what Godot's MultiMesh and LOD generation want).
  build(materials, { name = this.name } = {}) {
    const keys = [...this.parts.keys()];
    const geos = keys.map((k) => mergeGeometries(this.parts.get(k), false));
    let geo = mergeGeometries(geos, true);
    const c = geo.attributes.color.array;
    let white = true; for (let i = 0; i < c.length; i++) if (c[i] < 0.999) { white = false; break; }
    if (white) geo.deleteAttribute('color');
    const groups = geo.groups.slice();
    geo = mergeVertices(geo, 1e-4);
    if (!geo.groups.length) for (const g of groups) geo.addGroup(g.start, g.count, g.materialIndex);
    geo.computeBoundingBox(); geo.computeBoundingSphere();
    const m = new THREE.Mesh(geo, keys.map((k) => { if (!materials[k]) throw new Error(`no material ${k}`); return materials[k]; }));
    m.name = name;
    return m;
  }
  tris() { let n = 0; for (const l of this.parts.values()) for (const g of l) n += g.attributes.position.count / 3; return n; }
}
