// The Royal Throne's materials as procedural textures. Each function returns bake() output:
// {albedo, normal, orm, emissive?} JPEG buffers. All tile seamlessly unless noted.
import { bake, bakeRGBA } from './image.mjs';
import { fbm, Noise, rng, clamp, mix, smooth, mixc, hex } from './noise.mjs';
import { sdBox, sdCircle, sdPoly, shieldPoly, crown, cover } from './shapes.mjs';

const hash = (a, b, s = 0) => { const r = rng((a * 73856093) ^ (b * 19349663) ^ (s * 83492791)); r(); return r(); };
const pow = Math.pow;

// veins: thin lines following a warped field
function veinField(seed, period, dir = [3, 1.6]) {
  const warp = fbm(seed, period, 5), warp2 = fbm(seed + 9, period * 2, 4), fine = fbm(seed + 21, period * 4, 4);
  return (u, v) => {
    const w = warp(u, v), w2 = warp2(u, v);
    const s1 = Math.sin((u * dir[0] + v * dir[1] + w * 1.6 + w2 * 0.6) * Math.PI * 2);
    const s2 = Math.sin((u * dir[1] * 2 - v * dir[0] + w2 * 2.4 + fine(u, v) * 0.5) * Math.PI * 2);
    return { major: pow(1 - Math.abs(s1), 14) * clamp(0.6 + w * 2), minor: pow(1 - Math.abs(s2), 34) * 0.7, cloud: w2, grain: fine(u, v) };
  };
}

// ---------------------------------------------------------------- floor: white marble tiles,
// dark marble keystones at the corners, brass inlay strips. One texture = 4 m x 4 m (2 x 2 tiles).
export function floorMarble(size = 1024) {
  const white = veinField(11, 3), dark = veinField(37, 4, [2, 2.5]);
  return bake(size, size, (u, v) => {
    const tu = (u * 2) % 1, tv = (v * 2) % 1;              // within a 2 m tile
    const ex = Math.min(tu, 1 - tu), ey = Math.min(tv, 1 - tv);   // distance to the tile edge (tile units)
    const strip = 0.012;                                       // 2.4 cm brass strip
    const cx = tu < 0.5 ? tu : 1 - tu, cy = tv < 0.5 ? tv : 1 - tv;
    const diamond = cx + cy;                                   // distance from the corner (L1)
    if (Math.min(ex, ey) < strip) {
      const k = Math.min(ex, ey) / strip;
      const n = white(u, v).grain;
      return { c: mixc(hex(0xc9a24e), hex(0xf0d48a), 0.5 + n), h: 0.55 + 0.1 * Math.sin(k * Math.PI), r: 0.28 + n * 0.1, m: 1, ao: 0.9 };
    }
    if (diamond < 0.19) {
      const d = dark(u * 1.3, v * 1.3);
      const edge = 0.19 - diamond < 0.006 ? 1 : 0;
      if (edge) return { c: hex(0xd8b45c), h: 0.55, r: 0.3, m: 1, ao: 0.9 };
      const base = mixc(hex(0x0f1d18), hex(0x23392f), 0.5 + d.cloud);
      const c = mixc(mixc(base, hex(0xb59a5a), d.major * 0.8), hex(0xe0e0d0), d.minor * 0.5);
      return { c, h: 0.5, r: 0.12 + d.grain * 0.05, m: 0, ao: 1 };
    }
    const w = white(u, v);
    const base = mixc(hex(0xe9e4d8), hex(0xf6f3ec), 0.5 + w.cloud * 1.2);
    let c = mixc(base, hex(0x8d8a86), w.major * 0.75);
    c = mixc(c, hex(0xb0aaa0), w.minor * 0.6);
    const bevel = smooth(strip, strip + 0.006, Math.min(ex, ey));
    return { c, h: 0.45 + 0.05 * bevel, r: 0.1 + w.grain * 0.06 + (1 - bevel) * 0.1, m: 0, ao: 0.85 + 0.15 * bevel };
  }, { normalStrength: 1.5 });
}

// ---------------------------------------------------------------- dressed limestone ashlar,
// 1 m x 0.5 m blocks in running bond. One texture = 4 m x 4 m.
export function wallStone(size = 1024) {
  const grain = fbm(5, 8, 6), stain = fbm(6, 2, 4), pits = new Noise(7, 128);
  return bake(size, size, (u, v) => {
    const rows = 8, cols = 4;
    const row = Math.floor(v * rows), off = (row % 2) * 0.5;
    const bu = u * cols + off, col = Math.floor(bu);
    const fu = bu - col, fv = v * rows - row;
    const ex = Math.min(fu, 1 - fu) / cols * 4, ey = Math.min(fv, 1 - fv) / rows * 4;  // metres
    const e = Math.min(ex, ey * 1.0);
    const tint = hash(col % cols, row, 3);
    const g = grain(u, v), st = stain(u, v);
    const mortar = e < 0.005;
    const chamfer = smooth(0.005, 0.03, e);
    let c = mixc(hex(0xcabca3), hex(0xe6dcc8), tint * 0.6 + g * 0.6);
    c = mixc(c, hex(0xa8977c), clamp(st * 1.4 + 0.1) * 0.4);
    if (mortar) c = hex(0xb3a58e);
    const pit = pits.at(u, v) > 0.45 ? 0.6 : 1;
    return { c, h: mortar ? 0.0 : 0.25 + chamfer * 0.55 + g * 0.18, r: mortar ? 0.95 : 0.72 + g * 0.2, m: 0, ao: mortar ? 0.5 : 0.75 + chamfer * 0.25 * pit };
  }, { normalStrength: 3.0 });
}

// polished marble of one kind (dark green verde antico, or rose for the columns)
export function marble(kind = 'verde', size = 512) {
  const f = veinField(kind === 'verde' ? 71 : 83, 3, kind === 'verde' ? [2.2, 3] : [1, 4]);
  const pal = kind === 'verde'
    ? { a: hex(0x1d4535), b: hex(0x3b6e58), vein: hex(0xd5e6d0), vein2: hex(0x86a892) }
    : kind === 'rose'
      ? { a: hex(0xc9a99a), b: hex(0xe5d0c2), vein: hex(0x8c5a4c), vein2: hex(0xf3e7de) }
      : { a: hex(0xdcd6c9), b: hex(0xf4f1ea), vein: hex(0x7d7a75), vein2: hex(0xbdb7ae) };
  return bake(size, size, (u, v) => {
    const w = f(u, v);
    let c = mixc(pal.a, pal.b, clamp(0.5 + w.cloud * 1.4));
    c = mixc(c, pal.vein, w.major * 0.8);
    c = mixc(c, pal.vein2, w.minor * 0.6);
    return { c, h: 0.5, r: 0.09 + w.grain * 0.05, m: 0, ao: 1 };
  });
}

// ---------------------------------------------------------------- crimson velvet runner with gold
// borders (meander). u across the 4 m width (border on both sides), v along a 4 m length.
export function carpet(w = 512, h = 512) {
  const fib = new Noise(91, 256), fib2 = new Noise(92, 128), shade = fbm(93, 4, 4);
  return bake(w, h, (u, v) => {
    const x = Math.min(u, 1 - u);                 // 0 at either edge, 0.5 in the middle
    const f = fib.at(u, v) * 0.6 + fib2.at(u, v) * 0.4;
    const sh = shade(u, v);
    const velvet = (dark) => ({ c: mixc(dark ? hex(0x3d0508) : hex(0x6e0b12), hex(0x9a1620), clamp(0.45 + f * 0.6 + sh)), h: 0.5 + f * 0.25, r: 0.88 + f * 0.1, m: 0, ao: 0.95 });
    if (x < 0.018) return { c: mixc(hex(0x2a0306), hex(0x4a0a0c), 0.5 + f), h: 0.35 + f * 0.3, r: 0.95, m: 0, ao: 0.8 };
    if (x > 0.03 && x < 0.115) {
      // meander (greek key) in a band 0.085 wide: cells of the band's height
      const bw = 0.085, bx = (x - 0.03) / bw;           // 0..1 across the band
      const cellLen = bw * 4 / 4;                        // square cells (band is 0.34 m, v is 4 m)
      const by = ((v * 4) / (bw * 4)) % 1;               // 0..1 along a cell
      const g = 0.14;                                    // line width
      const inLine = (bx < g || bx > 1 - g) ? (bx < g) : false;
      const key = (() => {
        // a meander cell: a spiral of lines
        const X = bx, Y = by;
        if (X < g || X > 1 - g) return Y > (X < g ? 0 : 0.0);
        if (Y < g && X < 1 - g) return true;
        if (X > 0.72 - g / 2 && X < 0.72 + g / 2 && Y < 0.72) return true;
        if (Y > 0.72 - g / 2 && Y < 0.72 + g / 2 && X > 0.28 && X < 0.72) return true;
        if (X > 0.28 - g / 2 && X < 0.28 + g / 2 && Y > 0.42 && Y < 0.72) return true;
        if (Y > 0.42 - g / 2 && Y < 0.42 + g / 2 && X > 0.28 && X < 0.55) return true;
        return false;
      })();
      void inLine; void cellLen;
      if (key) return { c: mixc(hex(0xb58a32), hex(0xf1cf72), 0.5 + f), h: 0.75 + f * 0.1, r: 0.42 + f * 0.1, m: 0.75, ao: 1 };
      return velvet(true);
    }
    if ((x > 0.022 && x < 0.03) || (x > 0.115 && x < 0.125) || (x > 0.142 && x < 0.148))
      return { c: mixc(hex(0xb58a32), hex(0xe8c468), 0.5 + f), h: 0.72, r: 0.45, m: 0.75, ao: 1 };
    // field: faint damask lozenges
    const du = (u - 0.5) * 4, dv = v * 4;
    const lz = Math.abs(((du * 1.0 + dv) % 1 + 1) % 1 - 0.5) + Math.abs(((du * 1.0 - dv) % 1 + 1) % 1 - 0.5);
    const motif = smooth(0.08, 0.02, Math.abs(lz - 0.32));
    const vt = velvet(false);
    vt.c = mixc(vt.c, hex(0x51080c), motif * 0.55);
    vt.h += motif * 0.08;
    return vt;
  }, { normalStrength: 2.0 });
}

// ---------------------------------------------------------------- gold leaf / gilded metal
export function gold(size = 512) {
  const dents = fbm(41, 6, 4), fine = new Noise(42, 128);
  return bake(size, size, (u, v) => {
    const d = dents(u, v), f = fine.at(u, v);
    return { c: mixc(hex(0xd9a84a), hex(0xffe3a0), clamp(0.55 + d * 0.8)), h: 0.5 + d * 0.5 + f * 0.05, r: 0.2 + clamp(d + 0.3) * 0.18, m: 1, ao: 1 };
  }, { normalStrength: 1.2 });
}

// glittering gold mosaic (tesserae) for the apse half-dome
export function mosaic(size = 512) {
  const tiles = 32, cloud = fbm(51, 3, 4);
  return bake(size, size, (u, v) => {
    const tu = u * tiles, tv = v * tiles, iu = Math.floor(tu), iv = Math.floor(tv);
    const fu = tu - iu, fv = tv - iv, e = Math.min(fu, 1 - fu, fv, 1 - fv);
    const r = hash(iu, iv, 5), t = hash(iu, iv, 6);
    if (e < 0.07) return { c: hex(0x3b2a12), h: 0.0, r: 0.9, m: 0, ao: 0.6 };
    const tilt = (r - 0.5) * 0.8 * fu + (t - 0.5) * 0.8 * fv;
    return { c: mixc(hex(0xb98a2e), hex(0xffd97a), clamp(r * 0.7 + cloud(u, v) + 0.3)), h: 0.6 + tilt * 0.4, r: 0.15 + t * 0.25, m: 1, ao: 1 };
  }, { normalStrength: 2.5 });
}

// ---------------------------------------------------------------- dark oak planks (door leaf):
// u across the leaf (6 planks), v down its height. Not tiled.
export function oak(w = 512, h = 1024) {
  const grain = fbm(61, 4, 5), knots = new Noise(62, 6);
  return bake(w, h, (u, v) => {
    const planks = 6, pu = u * planks, pi = Math.floor(pu), fu = pu - pi;
    const seam = Math.min(fu, 1 - fu) < 0.025;
    const g = grain(fu * 0.2 + pi * 0.17, v * 0.15);
    const rings = Math.sin((fu * 3 + g * 18 + hash(pi, 0, 1) * 10) * Math.PI);
    let c = mixc(hex(0x2b1709), hex(0x5a3518), clamp(0.5 + rings * 0.25 + g * 0.8 + hash(pi, 1) * 0.2));
    if (seam) c = hex(0x120904);
    const k = knots.at(u, v);
    if (k > 0.5) c = mixc(c, hex(0x1d0e05), smooth(0.5, 0.6, k));
    return { c, h: seam ? 0 : 0.5 + rings * 0.06 + g * 0.2, r: 0.55 + g * 0.2, m: 0, ao: seam ? 0.5 : 1 };
  }, { normalStrength: 2.0, wrap: false });
}

// ---------------------------------------------------------------- heraldry
// The royal arms: a crown above a blue shield with a gold chevron and crossed swords, on velvet.
// `field`: the cloth colour; `rays`: a sunburst behind the arms (the throne tapestry).
export function heraldry(w, h, { field = 0x7a0d16, field2 = 0x4c060b, rays = false, border = true, cx = 0.5, cy = 0.44, scale = 1 } = {}) {
  const weave = new Noise(301, 256), shade = fbm(302, 3, 4);
  const aspect = h / w, CY = cy * aspect;                   // shapes in width units: X = u, Y = v * aspect
  const sw = 0.46 * scale, shh = 0.56 * scale, top = CY - shh * 0.42;
  const sh = shieldPoly(cx, top, sw, shh);
  const cr = crown(cx, top - 0.15 * scale, 0.5 * scale, 0.26 * scale);
  return bake(w, h, (u, v) => {
    const x = u, y = v * aspect, aa = 1.5 / w;
    const f = weave.at(u, v), s = shade(u, v);
    let c = mixc(hex(field2), hex(field), clamp(0.55 + s * 1.2 + f * 0.15));
    let hh = 0.5 + f * 0.15, r = 0.85, m = 0;
    const goldAt = (k) => { c = mixc(c, mixc(hex(0xb88a2c), hex(0xf6d47a), clamp(0.5 + s + f * 0.3)), k); hh = mix(hh, 0.75, k); r = mix(r, 0.38, k); m = mix(m, 0.8, k); };
    if (rays) {
      const dx = x - cx, dy = y - CY, a = Math.atan2(dy, dx), d = Math.hypot(dx, dy);
      const ray = Math.abs(((a / (Math.PI * 2)) * 36 + 100) % 1 - 0.5) * 2;
      goldAt(smooth(0.6, 0.4, ray) * smooth(0.62, 0.3, d) * smooth(0.18, 0.3, d) * 0.9);
      const ring = Math.abs(d - 0.66 * scale);
      if (ring < 0.006) goldAt(1);
    }
    if (border) {
      const ed = Math.min(x, 1 - x, y, aspect - y);
      if ((ed < 0.045 && ed > 0.014) || (ed > 0.054 && ed < 0.062)) goldAt(1);
    }
    const ds = sdPoly(x, y, sh);
    if (ds < aa) {
      const k = cover(ds, aa);
      const rimK = cover(-(ds + 0.016 * scale), aa);        // 1 on the gold rim
      let fc = mixc(hex(0x0c2a6a), hex(0x1f4fb0), clamp(0.5 + s * 1.5 + f * 0.2)), fh = 0.55, fr = 0.55, fm = 0;
      const chev = (y - (CY + 0.06 * scale)) - Math.abs(x - cx) * 0.9;
      if (chev > -0.03 * scale && chev < 0.03 * scale) { fc = mixc(hex(0xc1902e), hex(0xffde85), clamp(0.5 + s)); fh = 0.8; fr = 0.33; fm = 0.9; }
      for (const sgn of [-1, 1]) {
        const ang = sgn * 0.62, sx = cx, sy = CY - 0.04 * scale;
        const db = sdBox(x, y, sx, sy, 0.011 * scale, 0.17 * scale, ang);
        const gx = sx - Math.sin(ang) * 0.12 * scale, gy = sy + Math.cos(ang) * 0.12 * scale;   // guard toward the hilt end
        const dg = sdBox(x, y, gx, gy, 0.045 * scale, 0.009 * scale, ang);
        const dh = sdBox(x, y, sx - Math.sin(ang) * 0.155 * scale, sy + Math.cos(ang) * 0.155 * scale, 0.008 * scale, 0.03 * scale, ang);
        if (db < 0) { fc = mixc(hex(0x8d96a1), hex(0xf2f5f8), clamp(0.5 + (x - sx) * 12 * sgn)); fh = 0.85; fr = 0.22; fm = 1; }
        if (dg < 0 || dh < 0) { fc = hex(0xe8c46a); fh = 0.9; fr = 0.3; fm = 1; }
      }
      const gc = mixc(hex(0xb88a2c), hex(0xf6d47a), clamp(0.6 + s));
      c = mixc(c, mixc(fc, gc, rimK), k);
      hh = mix(hh, mix(fh, 0.85, rimK), k); r = mix(r, mix(fr, 0.33, rimK), k); m = mix(m, mix(fm, 0.9, rimK), k);
    }
    const dc = sdPoly(x, y, cr.poly);
    if (dc < aa) goldAt(cover(dc, aa));
    for (const [jx, jy, jr] of cr.jewels) { const d = sdCircle(x, y, jx, jy, jr); if (d < aa) { const k = cover(d, aa); c = mixc(c, mixc(hex(0x6a000c), hex(0xff3b4c), clamp(0.2 - d / jr)), k); r = mix(r, 0.08, k); m = mix(m, 0, k); hh = mix(hh, 0.95, k); } }
    for (const [px, py, pr] of cr.pearls) { const d = sdCircle(x, y, px, py, pr); if (d < aa) { const k = cover(d, aa); c = mixc(c, hex(0xf4efe6), k); r = mix(r, 0.2, k); m = mix(m, 0, k); hh = mix(hh, 0.95, k); } }
    return { c, h: hh, r, m, ao: 1 };
  }, { normalStrength: 1.6, wrap: false });
}

// ---------------------------------------------------------------- stained glass
// rose window: radial cells with lead lines. Albedo is dark; the colour is in the emission.
export function roseWindow(size = 1024) {
  const tint = fbm(401, 6, 4);
  const pal = [hex(0x1c48d8), hex(0xc0122a), hex(0xf2b21c), hex(0x1b8f4a), hex(0x6a2bc2), hex(0x2a8fe0)];
  return bake(size, size, (u, v) => {
    const x = u * 2 - 1, y = v * 2 - 1, d = Math.hypot(x, y), a = (Math.atan2(y, x) / (Math.PI * 2) + 1) % 1;
    if (d > 0.985) return { c: hex(0x202020), h: 0.2, r: 0.6, m: 0.5, e: [0, 0, 0] };
    const rings = [0, 0.16, 0.42, 0.7, 0.86, 0.985];
    let ring = 0; while (ring < rings.length - 2 && d > rings[ring + 1]) ring++;
    const segs = [1, 12, 12, 24, 48][ring];
    const sa = (a * segs + (ring === 2 ? 0.5 : 0)) % 1, si = Math.floor(a * segs + (ring === 2 ? 0.5 : 0));
    const dr = Math.min(d - rings[ring], rings[ring + 1] - d);
    const da = Math.min(sa, 1 - sa) * (Math.PI * 2 * d / segs);
    let lead = Math.min(dr, ring === 0 ? 1 : da);
    // petals inside ring 2: pointed arches
    let col;
    if (ring === 0) col = mixc(hex(0xffd04a), hex(0xfff0b0), smooth(0.16, 0.0, d));
    else if (ring === 1) col = pal[si % 2 === 0 ? 0 : 2];
    else if (ring === 2) col = pal[[1, 0, 4][si % 3]];
    else if (ring === 3) col = pal[[0, 3, 1, 2][si % 4]];
    else col = pal[[5, 2][si % 2]];
    const t = tint(u, v);
    col = mixc(col, [1, 1, 1], clamp(t * 0.6));
    const leadK = smooth(0.012, 0.004, lead);
    const e = mixc(col.map((q) => q * (0.85 + t * 0.6)), [0.02, 0.02, 0.02], leadK);
    return { c: mixc([0.08, 0.08, 0.09], [0.03, 0.03, 0.03], leadK), h: 0.5 + leadK * 0.4, r: 0.15 + leadK * 0.6, m: leadK * 0.4, e };
  }, { normalStrength: 1.0, wrap: false });
}

// tall lancet windows: diamond quarries of pale amber and blue glass with lead cames
export function quarryGlass(w = 256, h = 512) {
  const tint = fbm(411, 4, 4);
  return bake(w, h, (u, v) => {
    const a = u * 6 + v * 6, b = u * 6 - v * 6 + 100;
    const fa = a - Math.floor(a), fb = b - Math.floor(b);
    const lead = Math.min(fa, 1 - fa, fb, 1 - fb);
    const ia = Math.floor(a), ib = Math.floor(b);
    const blue = (ia + ib) % 7 === 0;
    let col = blue ? hex(0x5f8fd8) : mixc(hex(0xf7e2a8), hex(0xfff4d6), clamp(0.5 + tint(u, v) * 1.5));
    const frame = Math.min(u, 1 - u, v, 1 - v) < 0.03;
    const k = frame ? 1 : smooth(0.05, 0.02, lead);
    const e = mixc(col, [0.01, 0.01, 0.01], k);
    return { c: [0.05, 0.05, 0.05], h: 0.5 + k * 0.3, r: 0.2 + k * 0.5, m: k * 0.3, e };
  }, { wrap: false });
}

// coffered ceiling panel: lapis with a gold eight-point star rosette (u, v = one coffer)
export function coffer(size = 512) {
  const n = fbm(501, 4, 4);
  return bake(size, size, (u, v) => {
    const x = u - 0.5, y = v - 0.5, d = Math.hypot(x, y), a = Math.atan2(y, x);
    const star = d - (0.17 + 0.07 * Math.cos(a * 8));
    const s = n(u, v);
    let c = mixc(hex(0x0b1a45), hex(0x1a3274), clamp(0.5 + s * 1.4));
    let hh = 0.4, r = 0.8, m = 0;
    const starK = smooth(0.004, -0.004, star);
    if (starK > 0) { c = mixc(c, mixc(hex(0xb88a2c), hex(0xffdd85), clamp(0.6 - d * 2 + s)), starK); hh = mix(hh, 0.7 + (0.2 - d), starK); r = mix(r, 0.3, starK); m = mix(m, 1, starK); }
    if (false) { c = mixc(hex(0xb88a2c), hex(0xffdd85), clamp(0.6 - d * 2 + s)); hh = 0.7 + (0.2 - d); r = 0.3; m = 1; }
    const ring = Math.abs(d - 0.3);
    if (ring < 0.012) { c = hex(0xd9b25a); hh = 0.65; r = 0.35; m = 1; }
    // gilded stars scattered
    const e = Math.min(u, 1 - u, v, 1 - v);
    if (e < 0.03) { c = hex(0xc69a42); hh = 0.6; r = 0.35; m = 1; }
    return { c, h: hh, r, m, ao: smooth(0, 0.12, e) * 0.4 + 0.6 };
  }, { wrap: false });
}

// ---------------------------------------------------------------- small detail sets for the characters
export function brushedSteel(size = 256) {
  const lines = new Noise(601, 4), fine = new Noise(602, 64), dents = fbm(603, 4, 3);
  return bake(size, size, (u, v) => {
    const b = fine.at(u * 0.05, v) * 0.5 + lines.at(u * 0.2, v) * 0.5, d = dents(u, v);
    return { c: mixc([0.78, 0.79, 0.81], [0.93, 0.94, 0.95], clamp(0.5 + b + d)), h: 0.5 + b * 0.15 + d * 0.3, r: 0.24 + clamp(b + 0.3) * 0.14, m: 1, ao: 1 };
  }, { normalStrength: 1.0 });
}
export function wovenCloth(size = 256) {
  const n = new Noise(611, 32);
  return bake(size, size, (u, v) => {
    const k = 64, a = Math.sin(u * k * Math.PI * 2), b = Math.sin(v * k * Math.PI * 2);
    const over = ((Math.floor(u * k * 2) + Math.floor(v * k * 2)) % 2) ? a : b;
    const f = n.at(u, v);
    return { c: [0.9 + f * 0.1, 0.9 + f * 0.1, 0.9 + f * 0.1], h: 0.5 + over * 0.2, r: 0.85, m: 0, ao: 0.9 + over * 0.1 };
  }, { normalStrength: 1.2 });
}
export function leather(size = 256) {
  const g = fbm(621, 16, 4), c2 = new Noise(622, 64);
  return bake(size, size, (u, v) => {
    const a = g(u, v), b = c2.at(u, v);
    return { c: [0.85 + a * 0.2, 0.85 + a * 0.2, 0.85 + a * 0.2], h: 0.5 + a * 0.4 + (b > 0.4 ? -0.2 : 0), r: 0.55 + a * 0.2, m: 0, ao: 1 };
  }, { normalStrength: 2.0 });
}
// ermine: white fur with black tail tips (the king's mantle collar)
export function ermine(size = 256) {
  const fur = new Noise(631, 64), fur2 = new Noise(632, 128);
  return bake(size, size, (u, v) => {
    const f = fur.at(u * 0.5, v * 2) * 0.6 + fur2.at(u, v * 3) * 0.4;
    const gx = u * 4, gy = v * 4, row = Math.floor(gy), fx = gx + (row % 2) * 0.5 - Math.floor(gx + (row % 2) * 0.5) - 0.5, fy = gy - row - 0.5;
    const tail = Math.abs(fx) * 2.2 + Math.abs(fy) * 1.0 < 0.28 - Math.max(0, -fy) * 0.25;
    return tail ? { c: [0.04, 0.04, 0.045], h: 0.7 + f * 0.3, r: 0.75, m: 0 } : { c: mixc([0.86, 0.85, 0.82], [1, 1, 0.98], 0.5 + f), h: 0.5 + f * 0.5, r: 0.9, m: 0 };
  }, { normalStrength: 2.5 });
}

// ---------------------------------------------------------------- alpha images (PNG)
// a soft vertical light shaft: bright core, dusty streaks, fading at the far end (v = 1)
export function lightShaft(w = 128, h = 256) {
  const n = fbm(701, 4, 4);
  return bakeRGBA(w, h, (u, v) => {
    const across = Math.sin(u * Math.PI);
    const streak = 0.75 + n(u * 1.0, v * 0.1) * 0.8;
    const a = pow(across, 2.2) * streak * smooth(0, 0.08, v) * pow(1 - v, 1.4);
    return [1, 0.92, 0.78, a];
  });
}
// flame sprite sheet cell (single, animated by the shader/particles)
export function flame(w = 128, h = 256) {
  const n = fbm(711, 3, 4);
  return bakeRGBA(w, h, (u, v) => {
    const y = 1 - v;                                  // 0 at the base
    const x = (u - 0.5) * 2;
    const width = 0.55 * Math.sin(Math.min(1, y * 1.6) * Math.PI * 0.5) * (1 - y) + 0.04;
    const turb = n(u, v) * 0.4;
    const d = Math.abs(x + turb * y) / width;
    const core = clamp(1 - d) * smooth(1.0, 0.25, y);
    const hot = pow(core, 0.6);
    return [1, 0.55 + hot * 0.45, 0.15 + pow(core, 2) * 0.7, clamp(core * 1.6)];
  });
}
// gold fringe (banner hem): vertical threads, alpha cut-out
export function fringe(w = 256, h = 64) {
  const n = new Noise(721, 64);
  return bakeRGBA(w, h, (u, v) => {
    const t = Math.abs(((u * 64) % 1) - 0.5);
    const len = 0.75 + n.at(u, 0.5) * 0.4;
    const a = v < 0.18 ? 1 : (t < 0.32 && v < len ? 1 : 0);
    const shade = 0.75 + 0.25 * Math.cos(t * Math.PI * 2);
    return [0.95 * shade, 0.74 * shade, 0.32 * shade, a];
  });
}
// a soft round mote of dust (additive sprite)
export function dust(size = 32) {
  return bakeRGBA(size, size, (u, v) => {
    const d = Math.hypot(u - 0.5, v - 0.5) * 2;
    return [1, 0.95, 0.85, pow(clamp(1 - d), 2.2)];
  });
}
// a soft billow of smoke
export function smoke(size = 128) {
  const n = fbm(731, 4, 5);
  return bakeRGBA(size, size, (u, v) => {
    const d = Math.hypot(u - 0.5, v - 0.5) * 2;
    const a = clamp(1 - d) * clamp(0.55 + n(u, v) * 1.2);
    return [0.5, 0.47, 0.44, pow(a, 1.5) * 0.8];
  });
}
// riveted chain mail: rows of interlinked rings (alpha-less, dark gaps)
export function chainmail(size = 256) {
  const rows = 24, cols = 24;
  return bake(size, size, (u, v) => {
    const y = v * rows, row = Math.floor(y), x = u * cols + (row % 2) * 0.5;
    let best = 9, h = 0;
    for (const [dx, dy] of [[0, 0], [1, 0], [0, 1], [1, 1], [-1, 0], [0, -1]]) {
      const cx = Math.floor(x) + 0.5 + dx, cy = row + 0.5 + dy;
      const ox = (cy - 0.5) % 2 ? 0 : 0;
      const d = Math.abs(Math.hypot(x - cx - ox, (y - cy) * 1.25) - 0.42);
      if (d < best) { best = d; h = 1 - d / 0.14; }
    }
    const ring = best < 0.14;
    return ring ? { c: [0.62, 0.62, 0.64], h: 0.4 + clamp(h) * 0.6, r: 0.38, m: 1, ao: 0.7 + clamp(h) * 0.3 } : { c: [0.05, 0.05, 0.05], h: 0, r: 0.9, m: 0.5, ao: 0.3 };
  }, { normalStrength: 2.5 });
}
