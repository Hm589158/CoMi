// Character rig: a skeleton built from bind-pose joint positions, a kit that skins parts to bones
// (rigid or blended weights), pose helpers (Euler offsets, two-bone IK, orientation locks) and
// clip sampling (a pose function of time -> glTF animation tracks).
import * as THREE from 'three';
import { mergeGeometries, mergeVertices } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import { normalize as baseNormalize, xf } from './geo.mjs';

const V3 = THREE.Vector3, Q = THREE.Quaternion, D2R = Math.PI / 180;

// joints: [name, parent|null, [x, y, z] world bind position]
export function makeSkeleton(joints) {
  const bones = {}, list = [];
  for (const [name, parent, p] of joints) {
    const b = new THREE.Bone(); b.name = name;
    b.userData.world = new V3(...p);
    if (parent) {
      const pb = bones[parent];
      b.position.copy(b.userData.world).sub(pb.userData.world);
      pb.add(b);
    } else b.position.copy(b.userData.world);
    bones[name] = b; list.push(b);
  }
  for (const b of list) b.userData.bind = b.position.clone();
  return { bones, list, root: list[0], index: Object.fromEntries(list.map((b, i) => [b.name, i])) };
}

// weights: a bone name, or (pos: Vector3) -> [[bone, w], ...]
export class SkinKit {
  constructor(skel) { this.skel = skel; this.parts = new Map(); }
  add(mat, geo, weights, opts) {
    if (opts) xf(geo, opts);
    geo = baseNormalize(geo);
    const n = geo.attributes.position.count, si = new Uint16Array(n * 4), sw = new Float32Array(n * 4);
    const p = new V3(), pos = geo.attributes.position;
    for (let i = 0; i < n; i++) {
      p.fromBufferAttribute(pos, i);
      let ws = typeof weights === 'string' ? [[weights, 1]] : Array.isArray(weights) ? weights.map((w) => [...w]) : weights(p);
      ws = ws.filter((w) => w[1] > 1e-4).sort((a, b) => b[1] - a[1]).slice(0, 4);
      const tot = ws.reduce((s, w) => s + w[1], 0) || 1;
      ws.forEach(([b, w], k) => {
        const idx = this.skel.index[b];
        if (idx === undefined) throw new Error(`no bone ${b}`);
        si[i * 4 + k] = idx; sw[i * 4 + k] = w / tot;
      });
    }
    geo.setAttribute('skinIndex', new THREE.Uint16BufferAttribute(si, 4));
    geo.setAttribute('skinWeight', new THREE.Float32BufferAttribute(sw, 4));
    if (!this.parts.has(mat)) this.parts.set(mat, []);
    this.parts.get(mat).push(geo);
    return this;
  }
  build(materials, name) {
    const keys = [...this.parts.keys()];
    let geo = mergeGeometries(keys.map((k) => mergeGeometries(this.parts.get(k), false)), true);
    const c = geo.attributes.color.array;
    let white = true; for (let i = 0; i < c.length; i++) if (c[i] < 0.999) { white = false; break; }
    if (white) geo.deleteAttribute('color');
    const groups = geo.groups.slice();
    geo = mergeVertices(geo, 1e-5);
    if (!geo.groups.length) for (const g of groups) geo.addGroup(g.start, g.count, g.materialIndex);
    geo.computeBoundingBox(); geo.computeBoundingSphere();
    const mesh = new THREE.SkinnedMesh(geo, keys.map((k) => { if (!materials[k]) throw new Error(`no material ${k}`); return materials[k]; }));
    mesh.name = name;
    return mesh;
  }
  tris() { let n = 0; for (const l of this.parts.values()) for (const g of l) n += g.attributes.position.count / 3; return n; }
}

// blend helpers for weight functions
export const sstep = (a, b, x) => { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); };
export const blendY = (lo, hi, y0, y1) => (p) => { const t = sstep(y0, y1, p.y); return [[hi, t], [lo, 1 - t]]; };

// ---------------------------------------------------------------- posing
export function resetPose(skel) {
  for (const b of skel.list) { b.quaternion.identity(); b.position.copy(b.userData.bind); }
  skel.root.updateMatrixWorld(true);
}
const eu = new THREE.Euler();
// pose: {bone: [x, y, z] degrees (local, XYZ order)}, offsets: {bone: [dx, dy, dz]} position
export function applyPose(skel, pose, offsets = {}) {
  for (const [name, r] of Object.entries(pose)) {
    const b = skel.bones[name]; if (!b) continue;
    b.quaternion.setFromEuler(eu.set(r[0] * D2R, r[1] * D2R, r[2] * D2R, 'XYZ'));
  }
  for (const [name, o] of Object.entries(offsets)) skel.bones[name].position.copy(skel.bones[name].userData.bind).add(new V3(...o));
  skel.root.updateMatrixWorld(true);
}
export const worldPos = (b) => new V3().setFromMatrixPosition(b.matrixWorld);
const worldQuat = (b) => b.getWorldQuaternion(new Q());
// rotates bone so that its child joint moves from `from` direction to `to` (world vectors)
function rotateWorld(b, from, to) {
  const q = new Q().setFromUnitVectors(from.clone().normalize(), to.clone().normalize());
  const wq = worldQuat(b);
  const pq = b.parent ? worldQuat(b.parent) : new Q();
  b.quaternion.copy(pq.invert().multiply(q.multiply(wq)));
  b.updateMatrixWorld(true);
}
// two-bone IK: upper -> lower -> end reaches `target`, bending toward `pole` (world)
export function ik(skel, upper, lower, end, target, pole) {
  const A = skel.bones[upper], B = skel.bones[lower], C = skel.bones[end];
  const a = worldPos(A), b = worldPos(B), c = worldPos(C);
  const l1 = a.distanceTo(b), l2 = b.distanceTo(c);
  const t = new V3(...target), toT = t.clone().sub(a);
  const d = Math.min(Math.max(toT.length(), Math.abs(l1 - l2) + 1e-3), l1 + l2 - 1e-3);
  const dir = toT.clone().normalize();
  const pd = new V3(...pole).sub(a); pd.sub(dir.clone().multiplyScalar(pd.dot(dir))).normalize();
  const ang = Math.acos(Math.min(1, Math.max(-1, (l1 * l1 + d * d - l2 * l2) / (2 * l1 * d))));
  const bWant = a.clone().add(dir.clone().multiplyScalar(Math.cos(ang) * l1)).add(pd.multiplyScalar(Math.sin(ang) * l1));
  rotateWorld(A, b.clone().sub(a), bWant.clone().sub(a));
  const b2 = worldPos(B), c2 = worldPos(C);
  const tWant = a.clone().add(dir.multiplyScalar(d));
  rotateWorld(B, c2.clone().sub(b2), tWant.sub(b2));
}
// sets a bone's world orientation (Euler degrees, world XYZ)
export function orient(skel, name, deg) {
  const b = skel.bones[name];
  const want = new Q().setFromEuler(eu.set(deg[0] * D2R, deg[1] * D2R, deg[2] * D2R, 'XYZ'));
  const pq = b.parent ? worldQuat(b.parent) : new Q();
  b.quaternion.copy(pq.invert().multiply(want));
  b.updateMatrixWorld(true);
}
// in the frame of a bone (for targets that ride on the body): local offset -> world
export const onBone = (skel, name, off) => worldPos(skel.bones[name]).add(new V3(...off).applyQuaternion(worldQuat(skel.bones[name]))).toArray();

// pose interpolation (per bone Euler lerp; fine for the moderate angles of these clips)
export function mixPose(a, b, t) {
  const out = {};
  for (const k of new Set([...Object.keys(a), ...Object.keys(b)])) {
    const x = a[k] ?? [0, 0, 0], y = b[k] ?? [0, 0, 0];
    out[k] = [0, 1, 2].map((i) => x[i] + (y[i] - x[i]) * t);
  }
  return out;
}
export const ease = (t) => t * t * (3 - 2 * t);
export const easeIO = (t) => (t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2);

// ---------------------------------------------------------------- clips
// fn(t, skel) poses the skeleton (after a reset); sampled at fps -> AnimationClip
export function sampleClip(skel, name, duration, fn, { fps = 30, loop = false, posBones = ['Hips'] } = {}) {
  const n = Math.max(2, Math.round(duration * fps) + 1);
  const times = [], quats = Object.fromEntries(skel.list.map((b) => [b.name, []])), poss = Object.fromEntries(posBones.map((b) => [b, []]));
  const prev = {};
  for (let i = 0; i < n; i++) {
    let t = (i / (n - 1)) * duration;
    if (loop && i === n - 1) t = 0;          // close the loop exactly
    resetPose(skel);
    fn(t, skel);
    skel.root.updateMatrixWorld(true);
    times.push((i / (n - 1)) * duration);
    for (const b of skel.list) {
      const q = b.quaternion.clone();
      if (prev[b.name] && prev[b.name].dot(q) < 0) q.set(-q.x, -q.y, -q.z, -q.w);
      prev[b.name] = q;
      quats[b.name].push(q.x, q.y, q.z, q.w);
    }
    for (const b of posBones) poss[b].push(...skel.bones[b].position.toArray());
  }
  const tracks = [];
  for (const b of skel.list) {
    const arr = quats[b.name];
    tracks.push(new THREE.QuaternionKeyframeTrack(`${b.name}.quaternion`, times, arr));
  }
  for (const b of posBones) tracks.push(new THREE.VectorKeyframeTrack(`${b}.position`, times, poss[b]));
  resetPose(skel);
  return new THREE.AnimationClip(name, duration, tracks);
}
