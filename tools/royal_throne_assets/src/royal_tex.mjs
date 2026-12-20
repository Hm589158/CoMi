// The few textures of the hall that the game does not have, painted in its manner: flat colour
// fields, a soft painted shading, crisp gold edges and cyan light lines (the game's maps are
// hand-painted sci-fi panels: blue-grey metal, cyan light strips, orange and gold accents).
import { bake } from './lib/image.mjs';
import { fbm, clamp, mix, smooth, mixc, hex } from './lib/noise.mjs';
import { sdBox, sdCircle, sdPoly, crown, cover } from './lib/shapes.mjs';

const GOLD = [hex(0xb07a1e), hex(0xffd36b)];
const CYAN = hex(0x46e6ff);

// The royal carpet: crimson, a gold band and a thin cyan line along each edge. One texture is the
// carpet's width (u) by 4 m (v).
export function carpet(w = 256, h = 512) {
  const paint = fbm(71, 3, 4);
  return bake(w, h, (u, v) => {
    const s = paint(u, v);
    let c = mixc(hex(0x5c0710), hex(0x9c1222), clamp(0.55 + s * 1.4));
    let r = 0.85, m = 0, hh = 0.5;
    const e = Math.min(u, 1 - u);
    if (e > 0.035 && e < 0.085) { c = mixc(GOLD[0], GOLD[1], clamp(0.5 + s * 2)); r = 0.35; m = 0.85; hh = 0.65; }
    if (e > 0.105 && e < 0.115) { c = CYAN; r = 0.3; }
    // a gold chevron every metre down the middle
    const yy = (v * 4) % 1, dx = Math.abs(u - 0.5);
    const ch = Math.abs(yy - 0.5 - dx * 0.9);
    if (dx < 0.22 && ch < 0.02) { c = mixc(GOLD[0], GOLD[1], 0.6); r = 0.35; m = 0.8; hh = 0.6; }
    return { c, r, m, h: hh };
  }, { normalStrength: 1.0 });
}

// A royal banner (the hanging cloth, u across, v down): deep navy, a gold crown over a cyan ring,
// gold and cyan borders. `field` changes the cloth's colour.
export function banner(w = 256, h = 640, { field = 0x14214f, field2 = 0x0a1030 } = {}) {
  const paint = fbm(91, 3, 4), aspect = h / w;
  const cr = crown(0.5, 0.62, 0.52, 0.3);
  return bake(w, h, (u, v) => {
    const x = u, y = v * aspect, aa = 1.5 / w, s = paint(u, v);
    let c = mixc(hex(field2), hex(field), clamp(0.6 + s * 1.3 - v * 0.25));
    let r = 0.8, m = 0, hh = 0.5;
    const gold = (k) => { c = mixc(c, mixc(GOLD[0], GOLD[1], clamp(0.5 + s * 2)), k); r = mix(r, 0.32, k); m = mix(m, 0.85, k); hh = mix(hh, 0.7, k); };
    const cyan = (k) => { c = mixc(c, CYAN, k); r = mix(r, 0.3, k); };
    const ed = Math.min(x, 1 - x, y);
    if (ed > 0.04 && ed < 0.09) gold(1);
    if (ed > 0.11 && ed < 0.125) cyan(1);
    // the ring and the crown
    const ring = Math.abs(sdCircle(x, y, 0.5, 0.74, 0.3));
    if (ring < 0.03) gold(cover(ring - 0.022, aa));
    if (ring < 0.008) cyan(1);
    const dc = sdPoly(x, y, cr.poly);
    if (dc < aa) gold(cover(dc, aa));
    for (const [jx, jy, jr] of cr.jewels) { const d = sdCircle(x, y, jx, jy, jr); if (d < aa) cyan(cover(d, aa)); }
    // a chevron of gold under the arms, and the hem's point
    const chev = Math.abs((y - 1.32) - Math.abs(x - 0.5) * 0.7);
    if (chev < 0.025 && Math.abs(x - 0.5) < 0.36) gold(1);
    const b = sdBox(x, y, 0.5, 1.6, 0.06, 0.06, Math.PI / 4);
    if (b < aa) cyan(cover(b, aa));
    return { c, r, m, h: hh };
  }, { normalStrength: 0.8, wrap: false });
}

// The emblem over the doors and behind the throne: a round shield of navy glass, the gold crown,
// rings of gold and cyan light (lit from inside: emissive).
export function emblem(size = 512) {
  const paint = fbm(55, 2, 4);
  const cr = crown(0.5, 0.5, 0.5, 0.3);
  return bake(size, size, (u, v) => {
    const s = paint(u, v), aa = 1.5 / size;
    const d = Math.hypot(u - 0.5, v - 0.5);
    let c = mixc(hex(0x081236), hex(0x1d3b8a), clamp(0.8 - d * 1.6 + s));
    let e = mixc([0, 0, 0], [0.05, 0.12, 0.3], clamp(1 - d * 2));
    let r = 0.25, m = 0, hh = 0.5;
    const gold = (k) => { c = mixc(c, mixc(GOLD[0], GOLD[1], clamp(0.5 + s * 2)), k); e = mixc(e, [0.35, 0.22, 0.04], k); r = mix(r, 0.3, k); m = mix(m, 0.9, k); hh = mix(hh, 0.75, k); };
    const cyan = (k) => { c = mixc(c, CYAN, k); e = mixc(e, [0.2, 0.75, 0.95], k); };
    for (const [R, wd, kind] of [[0.47, 0.03, 'g'], [0.43, 0.006, 'c'], [0.36, 0.012, 'g'], [0.33, 0.004, 'c']]) {
      const dd = Math.abs(d - R) - wd;
      if (dd < aa) (kind === 'g' ? gold : cyan)(cover(dd, aa));
    }
    // twelve rays between the rings
    const a = Math.atan2(v - 0.5, u - 0.5), ray = Math.abs(((a / (Math.PI * 2)) * 12 + 100) % 1 - 0.5);
    if (d > 0.37 && d < 0.42 && ray < 0.08) gold(1);
    const dc = sdPoly(u, v, cr.poly);
    if (dc < aa) gold(cover(dc, aa));
    for (const [jx, jy, jr] of cr.jewels) { const dj = sdCircle(u, v, jx, jy, jr); if (dj < aa) cyan(cover(dj, aa)); }
    for (const [px, py, pr] of cr.pearls) { const dp = sdCircle(u, v, px, py, pr); if (dp < aa) cyan(cover(dp, aa)); }
    if (d > 0.5) { c = [0, 0, 0]; e = [0, 0, 0]; }
    return { c, r, m, h: hh, e };
  }, { normalStrength: 1.0, wrap: false });
}

// Polished gold with a faint painted streak (the throne, trims, the regalia).
export function gold(size = 256) {
  const paint = fbm(13, 2, 4), streak = fbm(14, 8, 3);
  return bake(size, size, (u, v) => {
    const s = paint(u, v), t = streak(u * 0.2, v);
    return { c: mixc(hex(0xc8891f), hex(0xffd774), clamp(0.55 + s * 1.5 + t * 0.4)), r: clamp(0.22 + t * 0.2, 0.12, 0.4), m: 1, h: 0.5 + t * 0.2 };
  }, { normalStrength: 0.6 });
}
