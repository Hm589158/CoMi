// The throne hall architecture. Godot coordinates: +Y up, the doors at +Z, the throne at -Z.
// Static, unique parts are merged into a few big meshes (Hall_*). Repeated parts (columns,
// windows) are separate prototype meshes placed by layout.json with MultiMesh in Godot.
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

// ---------------------------------------------------------------- 2D outlines
function archHole(path, cx, y0, w, ys, seg = 20) {
  const r = w / 2;
  path.moveTo(cx - r, y0); path.lineTo(cx + r, y0); path.lineTo(cx + r, ys);
  path.absarc(cx, ys, r, 0, Math.PI, false);
  path.lineTo(cx - r, y0);
  return path;
}
// an extruded 2D shape placed with a basis: e1 = shape x, e2 = shape y, e3 = extrusion direction
function place(shape, depth, origin, e1, e2, e3, seg = 20) {
  const g = new THREE.ExtrudeGeometry(shape, { depth, bevelEnabled: false, curveSegments: seg }).toNonIndexed();
  const m = new THREE.Matrix4().makeBasis(new V3(...e1), new V3(...e2), new V3(...e3)).setPosition(new V3(...origin));
  g.applyMatrix4(m);
  if (m.determinant() < 0) G.flipFaces(g);
  g.computeVertexNormals();
  return g;
}
// a moulding around an arched opening on a wall: o = wall origin, e1/e2 = wall axes, n = into the room
function archMoulding(profile, o, e1, e2, n, cx, y0, w, ys, off = 0, seg = 24) {
  const r = w / 2 + off;
  const P = [], S = [], U = [];
  const at = (u, v, ru, rv) => {
    P.push([o[0] + e1[0] * u + e2[0] * v, o[1] + e1[1] * u + e2[1] * v, o[2] + e1[2] * u + e2[2] * v]);
    S.push(n); U.push([e1[0] * ru + e2[0] * rv, e1[1] * ru + e2[1] * rv, e1[2] * ru + e2[2] * rv]);
  };
  at(cx - r, y0, -1, 0);
  for (let i = 0; i <= seg; i++) { const a = Math.PI - Math.PI * i / seg; at(cx + Math.cos(a) * r, ys + Math.sin(a) * r, Math.cos(a), Math.sin(a)); }
  at(cx + r, y0, 1, 0);
  return G.sweep(profile, P, { sides: S, ups: U, uScale: 0.5, vScale: 1 });
}
// profile for architraves: x = projection out of the wall, y = across (away from the opening)
const ARCHITRAVE = [[0, 0], [0.06, 0], [0.08, 0.03], [0.08, 0.1], [0.12, 0.13], [0.12, 0.22], [0.16, 0.26], [0.16, 0.36], [0.06, 0.42], [0, 0.42]];
const BEAD = (r = 0.04) => G.PROFILES.bead(r, 6).map(([x, y]) => [x, y - r]);

// ---------------------------------------------------------------- column (prototype at the origin)
function flutedShaft(r0, r1, y0, y1, flutes = 16, per = 4, rings = 6, depth = 0.035) {
  const cols = flutes * per, pos = [], uv = [], idx = [];
  for (let k = 0; k <= rings; k++) {
    const t = k / rings, y = y0 + (y1 - y0) * t;
    const R = r0 + (r1 - r0) * Math.pow(t, 1.4) - 0.015 * Math.sin(t * Math.PI);   // entasis
    for (let j = 0; j <= cols; j++) {
      const a = (j / cols) * Math.PI * 2, p = (j % per) / per;
      const groove = Math.sin(Math.PI * Math.min(1, p / 0.8)) * (p < 0.8 ? 1 : 0);
      const r = R - depth * groove;
      pos.push(Math.cos(a) * r, y, Math.sin(a) * r);
      uv.push((j / cols) * Math.PI * 2 * R / 1.5, y / 1.5);
    }
  }
  for (let k = 0; k < rings; k++) for (let j = 0; j < cols; j++) {
    const a = k * (cols + 1) + j, b = a + 1, c = a + cols + 1, d = c + 1;
    idx.push(a, c, b, b, c, d);
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
  g.setIndex(idx); g.computeVertexNormals();
  return g;
}
// acanthus leaf: a ribbed strip that curls outward at the top
function leaf(w, h, curl, segU = 4, segV = 6) {
  const pos = [], idx = [], uv = [];
  for (let k = 0; k <= segV; k++) {
    const t = k / segV, y = h * t - curl * 0.35 * Math.pow(t, 3);
    const out = curl * Math.pow(t, 2.2);
    const wt = w * (0.55 + 0.45 * Math.sin(Math.PI * Math.min(1, t * 1.15))) * (1 - 0.6 * Math.pow(t, 4));
    for (let j = 0; j <= segU; j++) {
      const s = j / segU - 0.5;
      const rib = -Math.abs(s) * 0.05 + 0.025;
      pos.push(s * wt, y, out + rib + Math.abs(s) * Math.abs(s) * 0.08 * t);
      uv.push(j / segU, t);
    }
  }
  for (let k = 0; k < segV; k++) for (let j = 0; j < segU; j++) {
    const a = k * (segU + 1) + j, b = a + 1, c = a + segU + 1, d = c + 1;
    idx.push(a, b, c, b, d, c);
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
  g.setIndex(idx); g.computeVertexNormals();
  return g;
}
export function column(mats) {
  const k = new G.Kit('Column');
  // plinth and attic base
  k.add('MarbleWhite', G.boxUV(G.box(1.5, 0.5, 1.5, 0.02), 1.5), { p: [0, 0.25, 0] });
  k.add('MarbleWhite', G.lathe([[0.74, 0.5], [0.74, 0.58], [0.7, 0.62], [0.72, 0.66], [0.72, 0.7], [0.66, 0.72], [0.62, 0.74], [0.6, 0.8], [0.62, 0.84], [0.64, 0.86], [0.64, 0.9], [0.58, 0.92], [0.56, 0.94]], 40));
  k.add('Gold', G.torus(0.565, 0.025, 6, 40), { p: [0, 0.95, 0], r: [Math.PI / 2, 0, 0] });
  k.add('MarbleVerde', flutedShaft(0.55, 0.47, 0.95, 10.35));
  k.add('Gold', G.torus(0.48, 0.03, 6, 40), { p: [0, 10.38, 0], r: [Math.PI / 2, 0, 0] });
  // capital: gilded bell with two rows of acanthus leaves and corner volutes, marble abacus
  k.add('Gold', G.lathe([[0.47, 10.4], [0.48, 10.6], [0.5, 10.9], [0.55, 11.2], [0.62, 11.45], [0.66, 11.55], [0.6, 11.58]], 32));
  for (let i = 0; i < 8; i++) {
    const a = (i / 8) * Math.PI * 2;
    k.add('Gold', leaf(0.36, 0.55, 0.16), { p: [Math.sin(a) * 0.46, 10.42, Math.cos(a) * 0.46], r: [0, a, 0] });
    const b = a + Math.PI / 8;
    k.add('Gold', leaf(0.32, 0.62, 0.2), { p: [Math.sin(b) * 0.5, 10.7, Math.cos(b) * 0.5], r: [0, b, 0] });
  }
  for (let i = 0; i < 4; i++) {
    const a = Math.PI / 4 + (i / 4) * Math.PI * 2;
    k.add('Gold', G.torus(0.11, 0.035, 6, 14, Math.PI * 1.6), { p: [Math.sin(a) * 0.66, 11.42, Math.cos(a) * 0.66], r: [0, a + Math.PI / 2, 0] });
  }
  k.add('MarbleWhite', G.boxUV(G.box(1.5, 0.42, 1.5, 0.03), 1.5), { p: [0, 11.79, 0] });
  k.add('Gold', G.boxUV(G.box(1.42, 0.06, 1.42), 1), { p: [0, 11.6, 0] });
  return k.build(mats);
}

// a pilaster for the clerestory wall (face at z = 0, standing on y = 0)
export function pilaster(mats, h) {
  const k = new G.Kit('Pilaster');
  k.add('MarbleWhite', G.boxUV(G.box(0.9, 0.35, 0.22, 0.02), 1), { p: [0, 0.175, 0.11] });
  k.add('MarbleRose', G.boxUV(G.box(0.72, h - 0.85, 0.14), 1.5), { p: [0, 0.35 + (h - 0.85) / 2, 0.07] });
  k.add('Gold', G.boxUV(G.box(0.86, 0.5, 0.2, 0.02), 1), { p: [0, h - 0.25, 0.1] });
  for (const x of [-0.3, 0, 0.3]) k.add('Gold', G.sphere(0.07, 10, 6), { p: [x, h - 0.3, 0.2] });
  return k.build(mats);
}

// ---------------------------------------------------------------- the hall shell
export function hall(mats) {
  const parts = {};
  const { W, Z0, Z1, AISLE, CEIL } = H;

  // --- floor (nave + aisles), apse floor, vestibule floor
  const floor = new G.Kit('Hall_Floor');
  floor.add('Floor', G.boxUV(G.box(2 * W + 2, 0.3, Z1 - Z0 + 1), 4, [0, 0, 0]), { p: [0, -0.15, (Z0 + Z1) / 2 + 0.5] });
  floor.add('Floor', G.boxUV(G.box(8, 0.3, 26), 4, [0, 0, 0]), { p: [0, -0.15, Z1 + 13.5] });
  parts.floor = floor;

  // --- walls
  const walls = new G.Kit('Hall_Walls');
  const deco = new G.Kit('Hall_Deco');
  // outer side walls with lancet windows (x = +-12 inner face)
  for (const sx of [1, -1]) {
    const shape = new THREE.Shape();
    shape.moveTo(Z0 - 1, 0); shape.lineTo(Z1 + 1.2, 0); shape.lineTo(Z1 + 1.2, AISLE + 0.4); shape.lineTo(Z0 - 1, AISLE + 0.4); shape.lineTo(Z0 - 1, 0);
    for (const z of H.WIN_Z) shape.holes.push(archHole(new THREE.Path(), z, 3, 2.6, 8.9));
    walls.add('Stone', G.boxUV(place(shape, 1, [sx * (W + 1), 0, 0], [0, 0, 1], [0, 1, 0], [-sx, 0, 0]), 6.4));
    // rose marble dado with a gold-capped rail, skirting
    const zz = (a, b) => sx > 0 ? G.line([sx * W, 0, a], [sx * W, 0, b]) : G.line([sx * W, 0, b], [sx * W, 0, a]);
    deco.add('MarbleRose', G.sweep([[0, 0], [0.06, 0], [0.06, 1.3], [0, 1.3]], zz(Z1, Z0), { uScale: 1.5, vScale: 1.5 }));
    deco.add('Gold', G.sweep([[0, 0], [0.1, 0], [0.12, 0.03], [0.1, 0.07], [0.06, 0.09], [0, 0.09]], zz(Z1, Z0).map(([x, y, z]) => [x, 1.3, z]), { uScale: 0.3, vScale: 1 }));
    deco.add('MarbleWhite', G.sweep([[0, 0], [0.1, 0], [0.1, 0.18], [0.07, 0.22], [0, 0.24]], zz(Z1, Z0), { uScale: 1, vScale: 1 }));
    // the cornice where the wall meets the aisle ceiling
    deco.add('MarbleWhite', G.sweep(G.PROFILES.cornice(1).map(([x, y]) => [x, y - 0.44]), zz(Z1, Z0).map(([x, y, z]) => [x, AISLE, z]), { uScale: 1, vScale: 1 }));
    // window frames, glass, sills
    for (const z of H.WIN_Z) {
      const o = [sx * W, 0, 0], e1 = [0, 0, 1], e2 = [0, 1, 0], n = [-sx, 0, 0];
      deco.add('MarbleWhite', archMoulding(ARCHITRAVE, o, e1, e2, n, z, 3, 2.6, 8.9, 0));
      deco.add('MarbleWhite', G.boxUV(G.box(0.4, 0.14, 3.4), 1), { p: [sx * (W - 0.12), 2.95, z] });
      const glass = new THREE.Shape(); archHole(glass, z, 3, 2.6, 8.9);
      walls.add('Glass', place(glass, 0.02, [sx * (W + 0.55), 0, 0], [0, 0, 1], [0, 1, 0], [-sx, 0, 0]));
      // mullion and a transom of tracery
      deco.add('MarbleWhite', G.boxUV(G.box(0.12, 5.9, 0.12), 1), { p: [sx * (W + 0.5), 5.95, z] });
      deco.add('MarbleWhite', G.boxUV(G.box(0.12, 0.12, 2.6), 1), { p: [sx * (W + 0.5), 7.2, z] });
      deco.add('MarbleWhite', G.torus(0.45, 0.05, 6, 24), { p: [sx * (W + 0.5), 9.3, z], r: [0, Math.PI / 2, 0] });
    }
  }
  // end walls: the door wall (+Z) with the doorway and the rose window, the apse wall (-Z)
  const endShape = (holes) => {
    const s = new THREE.Shape();
    s.moveTo(-W - 1, 0); s.lineTo(W + 1, 0); s.lineTo(W + 1, AISLE + 0.4); s.lineTo(8.4, AISLE + 0.4); s.lineTo(8.4, CEIL + 0.4);
    s.lineTo(-8.4, CEIL + 0.4); s.lineTo(-8.4, AISLE + 0.4); s.lineTo(-W - 1, AISLE + 0.4); s.lineTo(-W - 1, 0);
    holes(s); return s;
  };
  const DW = H.DOOR_W, DS = H.DOOR_H - DW / 2;
  walls.add('Stone', G.boxUV(place(endShape((s) => {
    s.holes.push(archHole(new THREE.Path(), 0, 0, DW, DS));
    const c = new THREE.Path(); c.absarc(0, 15.2, 3.0, 0, Math.PI * 2, true); s.holes.push(c);
  }), H.WALL_T, [0, 0, Z1 + H.WALL_T], [-1, 0, 0], [0, 1, 0], [0, 0, -1], 40), 4));
  walls.add('Stone', G.boxUV(place(endShape((s) => {
    s.holes.push(archHole(new THREE.Path(), 0, 0, 2 * H.APSE_R, 12, 40));
  }), 1, [0, 0, Z0 - 1], [1, 0, 0], [0, 1, 0], [0, 0, 1], 48), 4));
  // doorway: a deep architrave, a keystone, a pediment cornice
  {
    const o = [0, 0, Z1], e1 = [-1, 0, 0], e2 = [0, 1, 0], n = [0, 0, -1];
    deco.add('MarbleWhite', archMoulding(ARCHITRAVE.map(([x, y]) => [x * 1.6, y * 1.6]), o, e1, e2, n, 0, 0, DW, DS, 0, 32));
    deco.add('Gold', archMoulding(BEAD(0.05), o, e1, e2, n, 0, 0, DW, DS, 0.74, 32));
    deco.add('MarbleWhite', G.boxUV(G.box(1.1, 1.5, 0.5, 0.03), 1), { p: [0, H.DOOR_H + 0.55, Z1 - 0.2] });
    deco.add('Gold', G.boxUV(G.box(0.7, 0.9, 0.08, 0.02), 1), { p: [0, H.DOOR_H + 0.6, Z1 - 0.47] });
    deco.add('MarbleWhite', G.sweep(G.PROFILES.cornice(1.2), G.line([5.2, 10.6, Z1], [-5.2, 10.6, Z1]), { caps: true }));
    // reveal of the doorway (the jambs inside the wall thickness) in marble
    const reveal = new THREE.Shape(); archHole(reveal, 0, 0, DW + 0.02, DS);
    const inner = new THREE.Path(); archHole(inner, 0, 0, DW - 0.3, DS); reveal.holes.push(inner);
    deco.add('MarbleWhite', G.boxUV(place(reveal, 0.25, [0, 0, Z1 + H.WALL_T - 0.05], [-1, 0, 0], [0, 1, 0], [0, 0, -1], 32), 1));
    // rose window: gilt ring frame, glass
    deco.add('Gold', G.torus(3.05, 0.16, 8, 64), { p: [0, 15.2, Z1 - 0.02] });
    deco.add('MarbleWhite', G.torus(3.35, 0.12, 8, 64), { p: [0, 15.2, Z1 - 0.02] });
    const rose = new THREE.Shape(); rose.absarc(0, 0, 3.02, 0, Math.PI * 2, false);
    const rg = new THREE.ShapeGeometry(rose, 48);
    const uvs = rg.attributes.uv; for (let i = 0; i < uvs.count; i++) uvs.setXY(i, (uvs.getX(i) / 6.04 + 0.5), 1 - (uvs.getY(i) / 6.04 + 0.5));
    walls.add('Rose', rg, { p: [0, 15.2, Z1 + 0.6], r: [0, Math.PI, 0] });
  }
  // apse: half-cylinder wall, half-dome of gold mosaic with gilt ribs
  {
    const R = H.APSE_R, a0 = Math.PI, segs = 40;
    const wall = G.lathe([[R + 0.6, 0], [R, 0], [R, 12]], segs, Math.PI / 2, Math.PI);   // inner face of a half drum
    walls.add('MarbleRose', G.boxUV(G.flipFaces(G.normalize(wall)), 2), { p: [0, 0, Z0] });
    const dome = G.sphere(R, 48, 16, 0, Math.PI, 0, Math.PI / 2);
    const dg = G.flipFaces(G.normalize(dome));
    const nrm = dg.attributes.normal; for (let i = 0; i < nrm.count; i++) nrm.setXYZ(i, -nrm.getX(i), -nrm.getY(i), -nrm.getZ(i));
    G.scaleUV(dg, 8, 4);
    walls.add('Mosaic', dg, { p: [0, 12, Z0], r: [0, Math.PI / 2, 0] });
    // ribs and the springing cornice
    for (let i = 1; i < 6; i++) {
      const phi = Math.PI * i / 6, P = [], S = [], U = [];
      for (let k = 0; k <= 16; k++) {
        const th = (Math.PI / 2) * k / 16;
        const dir = [Math.cos(phi) * Math.cos(th), Math.sin(th), -Math.sin(phi) * Math.cos(th)];
        P.push([dir[0] * (R - 0.02), 12 + dir[1] * (R - 0.02), Z0 + dir[2] * (R - 0.02)]);
        U.push([-dir[0], -dir[1], -dir[2]]);
        S.push([Math.sin(phi), 0, Math.cos(phi)]);
      }
      deco.add('Gold', G.sweep([[0.12, 0], [0.12, 0.05], [0.06, 0.12], [-0.06, 0.12], [-0.12, 0.05], [-0.12, 0]], P, { sides: S, ups: U, uScale: 0.3 }));
    }
    const ring = [], ringS = [], ringU = [];
    for (let k = 0; k <= segs; k++) {
      const phi = Math.PI * k / segs;
      ring.push([Math.cos(phi) * R, 12, Z0 - Math.sin(phi) * R]);
      ringU.push([0, 1, 0]); ringS.push([-Math.cos(phi), 0, Math.sin(phi)]);
    }
    deco.add('MarbleWhite', G.sweep(G.PROFILES.cornice(0.9).map(([x, y]) => [x, y - 0.4]), ring, { sides: ringS, ups: ringU }));
    deco.add('Gold', G.sweep(BEAD(0.05), ring.map(([x, y, z]) => [x * 0.985, 11.5, (z - Z0) * 0.985 + Z0]), { sides: ringS, ups: ringU }));
    // the archivolt of the apse opening
    deco.add('MarbleWhite', archMoulding(ARCHITRAVE.map(([x, y]) => [x * 1.8, y * 1.8]), [0, 0, Z0], [1, 0, 0], [0, 1, 0], [0, 0, 1], 0, H.DAIS_Y, 2 * R, 12, 0, 48));
    deco.add('Gold', archMoulding(BEAD(0.06), [0, 0, Z0], [1, 0, 0], [0, 1, 0], [0, 0, 1], 0, H.DAIS_Y, 2 * R, 12, 0.8, 48));
    // pilasters of the apse wall
    const R2 = R - 0.02;
    for (let i = 1; i < 6; i++) {
      const phi = Math.PI * i / 6;
      parts.apsePilasters ??= [];
      parts.apsePilasters.push({ p: [Math.cos(phi) * R2, H.DAIS_Y, Z0 - Math.sin(phi) * R2], ry: Math.atan2(-Math.cos(phi), Math.sin(phi)) });
    }
  }
  // the entablature over the columns, the clerestory walls with windows, pilasters
  for (const sx of [1, -1]) {
    const X = sx * H.COL_X;
    const ent = new THREE.Shape();
    ent.moveTo(-0.8, H.ENT[0]); ent.lineTo(0.8, H.ENT[0]); ent.lineTo(0.8, H.ENT[1]); ent.lineTo(-0.8, H.ENT[1]); ent.lineTo(-0.8, H.ENT[0]);
    walls.add('MarbleWhite', G.boxUV(place(ent, Z1 - Z0, [X, 0, Z0], [1, 0, 0], [0, 1, 0], [0, 0, 1]), 2));
    for (const side of [1, -1]) {
      const xf = X + side * 0.8;
      const run = side * sx > 0 ? [Z0, Z1] : [Z1, Z0];
      const dirSign = side > 0 ? 1 : -1;
      const path = (y) => (dirSign > 0 ? G.line([xf, y, Z1], [xf, y, Z0]) : G.line([xf, y, Z0], [xf, y, Z1]));
      void run;
      deco.add('MarbleWhite', G.sweep(G.PROFILES.cornice(1).map(([x, y]) => [x, y - 0.44]), path(H.ENT[1])));
      deco.add('Gold', G.sweep([[0, 0], [0.04, 0], [0.04, 0.3], [0, 0.3]], path(12.95)));
      deco.add('Gold', G.sweep(BEAD(0.035), path(12.62)));
      deco.add('Gold', G.sweep(BEAD(0.03), path(12.05)));
    }
    const cl = new THREE.Shape();
    cl.moveTo(Z0 - 1, H.ENT[1]); cl.lineTo(Z1 + 1.2, H.ENT[1]); cl.lineTo(Z1 + 1.2, CEIL + 0.4); cl.lineTo(Z0 - 1, CEIL + 0.4); cl.lineTo(Z0 - 1, H.ENT[1]);
    for (const z of H.WIN_Z) cl.holes.push(archHole(new THREE.Path(), z, 14.6, 3, 17.3));
    walls.add('Stone', G.boxUV(place(cl, 0.8, [sx * 8.4, 0, 0], [0, 0, 1], [0, 1, 0], [-sx, 0, 0]), 6.4));
    for (const z of H.WIN_Z) {
      deco.add('MarbleWhite', archMoulding(ARCHITRAVE, [sx * H.NAVE, 0, 0], [0, 0, 1], [0, 1, 0], [-sx, 0, 0], z, 14.6, 3, 17.3, 0));
      const glass = new THREE.Shape(); archHole(glass, z, 14.6, 3, 17.3);
      walls.add('Glass', place(glass, 0.02, [sx * 8.1, 0, 0], [0, 0, 1], [0, 1, 0], [-sx, 0, 0]));
    }
    const top = sx > 0 ? G.line([sx * H.NAVE, 0, Z1], [sx * H.NAVE, 0, Z0]) : G.line([sx * H.NAVE, 0, Z0], [sx * H.NAVE, 0, Z1]);
    deco.add('MarbleWhite', G.sweep(G.PROFILES.cornice(1.1).map(([x, y]) => [x, y - 0.48]), top.map(([x, , z]) => [x, CEIL - 0.6, z])));
    deco.add('Gold', G.sweep(BEAD(0.04), top.map(([x, , z]) => [x, CEIL - 1.15, z])));
  }
  // aisle ceilings (coffers 2 m) and the coffered nave ceiling (4 m cells on a beam grid)
  {
    for (const sx of [1, -1]) {
      const g = G.boxUV(G.box(W - 8.8, 0.2, Z1 - Z0), 2, [0, 0, 0]);
      walls.add('Coffer', g, { p: [sx * (8.8 + (W - 8.8) / 2), AISLE + 0.1, 0] });
    }
    walls.add('Coffer', G.boxUV(G.box(2 * H.NAVE, 0.2, Z1 - Z0 + 0.2), 4, [H.NAVE + 0.4, 0, 30]), { p: [0, CEIL + 0.1, 0] });
    for (let z = Z0; z <= Z1; z += 4) {
      walls.add('MarbleWhite', G.boxUV(G.box(2 * H.NAVE, 0.6, 0.5), 1), { p: [0, CEIL - 0.3, z] });
      for (const s of [-1, 1]) walls.add('Gold', G.box(2 * H.NAVE, 0.05, 0.05), { p: [0, CEIL - 0.6, z + s * 0.25] });
    }
    for (const x of [-4, 0, 4]) {
      walls.add('MarbleWhite', G.boxUV(G.box(0.5, 0.6, Z1 - Z0), 1), { p: [x, CEIL - 0.3, 0] });
      for (const s of [-1, 1]) walls.add('Gold', G.box(0.05, 0.05, Z1 - Z0), { p: [x + s * 0.25, CEIL - 0.6, 0] });
    }
    for (let z = Z0 + 4; z < Z1; z += 4) for (const x of [-4, 0, 4]) walls.add('Gold', G.sphere(0.18, 12, 8), { p: [x, CEIL - 0.65, z] });
  }
  // vestibule behind the doors: a long, bright, warm daylit gallery where the next company forms up
  {
    const VZ = Z1 + H.WALL_T;
    walls.add('Stone', G.boxUV(G.box(0.6, 11, 24), 6.4), { p: [-4.3, 5.5, VZ + 12] });
    walls.add('Stone', G.boxUV(G.box(0.6, 11, 24), 6.4), { p: [4.3, 5.5, VZ + 12] });
    walls.add('Stone', G.boxUV(G.box(9.2, 0.6, 24), 6.4), { p: [0, 11.3, VZ + 12] });
    walls.add('Daylight', G.box(8, 11, 0.2), { p: [0, 5.5, VZ + 24] });
  }
  return { walls, deco, floor: parts.floor, apsePilasters: parts.apsePilasters };
}

// ---------------------------------------------------------------- the dais, its steps and the carpet
export function dais() {
  const k = new G.Kit('Hall_Dais');
  const { STEP_N, RISE, TREAD, DAIS_Z, DAIS_W, Z0, CARPET_W } = H;
  for (let i = 0; i < STEP_N; i++) {
    const zf = DAIS_Z - i * TREAD, top = RISE * (i + 1), zb = Z0;
    const w = 2 * DAIS_W + (STEP_N - 1 - i) * 0.25;
    k.add('MarbleWhite', G.boxUV(G.box(w, RISE, zf - zb, 0.012), 1.5), { p: [0, top - RISE / 2, (zf + zb) / 2] });
    k.add('Gold', G.box(w + 0.01, 0.025, 0.03), { p: [0, top - 0.012, zf - 0.004] });
  }
  // cheek walls of verde marble flanking the stairs, stepped, with gilt caps
  for (const sx of [1, -1]) {
    for (let i = 0; i < STEP_N; i++) {
      const zf = DAIS_Z - i * TREAD + 0.2, top = RISE * (i + 1) + 0.35;
      const x = sx * (DAIS_W + (STEP_N - 1) * 0.125 + 0.35);
      k.add('MarbleVerde', G.boxUV(G.box(0.7, top, TREAD), 1.5), { p: [x, top / 2, zf - TREAD / 2] });
      k.add('Gold', G.box(0.74, 0.04, TREAD + 0.01), { p: [x, top + 0.02, zf - TREAD / 2] });
    }
    // pedestals at the foot of the stairs (statue/brazier bases)
    const px = sx * (DAIS_W + (STEP_N - 1) * 0.125 + 0.35);
    k.add('MarbleVerde', G.boxUV(G.box(1.1, 1.2, 1.1, 0.02), 1.5), { p: [px, 0.6, DAIS_Z + 0.75] });
    k.add('MarbleWhite', G.boxUV(G.box(1.25, 0.16, 1.25, 0.02), 1.5), { p: [px, 1.28, DAIS_Z + 0.75] });
    k.add('MarbleWhite', G.boxUV(G.box(1.25, 0.16, 1.25, 0.02), 1.5), { p: [px, 0.08, DAIS_Z + 0.75] });
  }
  // apse platform: a half disc at dais height
  const R = H.APSE_R;
  k.add('MarbleWhite', G.boxUV(G.normalize(G.lathe([[0.01, 0], [R, 0], [R, H.DAIS_Y]], 40, Math.PI / 2, Math.PI)), 1.5), { p: [0, 0, Z0] });
  k.add('MarbleWhite', G.boxUV(G.normalize(new THREE.CircleGeometry(R, 40, Math.PI, Math.PI)), 1.5), { p: [0, H.DAIS_Y, Z0], r: [-Math.PI / 2, 0, 0] });

  // carpet: one sweep from the vestibule, across the hall, up every step to the throne
  const carpet = new G.Kit('Hall_Carpet');
  const P = [], S = [], U = [];
  const add = (y, z, up) => { P.push([0, y + 0.002, z]); S.push([-1, 0, 0]); U.push(up); };
  add(0, H.Z1 + 8, [0, 1, 0]);
  add(0, DAIS_Z + 0.015, [0, 1, 0]);
  for (let i = 0; i < STEP_N; i++) {
    const zf = DAIS_Z - i * TREAD + 0.015, top = RISE * (i + 1);
    add(RISE * i, zf, [0, 0, 1]); add(top, zf, [0, 0, 1]);
    const zn = i < STEP_N - 1 ? DAIS_Z - (i + 1) * TREAD + 0.015 : H.THRONE_Z + 1.2;
    add(top, zf, [0, 1, 0]); add(top, zn, [0, 1, 0]);
  }
  const hw = CARPET_W / 2;
  carpet.add('Carpet', G.sweep([[hw, 0.016], [-hw, 0.016], [-hw, 0], [hw, 0]], P, { closed: true, sides: S, ups: U, uScale: CARPET_W, vScale: 4 }));
  // gilt stair rods
  for (let i = 0; i < STEP_N; i++) {
    const zf = DAIS_Z - i * TREAD, top = RISE * (i + 1);
    carpet.add('Gold', G.cyl(0.014, 0.014, CARPET_W + 0.3, 8), { p: [0, top + 0.016, zf - 0.03], r: [0, 0, Math.PI / 2] });
    for (const s of [-1, 1]) carpet.add('Gold', G.sphere(0.03, 8, 6), { p: [s * (hw + 0.17), top + 0.016, zf - 0.03] });
  }
  return { dais: k, carpet };
}
