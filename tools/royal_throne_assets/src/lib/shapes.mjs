// 2D signed distance helpers for the heraldry (crest, crown, swords) drawn into textures.
export const len = (x, y) => Math.hypot(x, y);
export function sdBox(px, py, cx, cy, hx, hy, rot = 0) {
  let x = px - cx, y = py - cy;
  if (rot) { const c = Math.cos(rot), s = Math.sin(rot); [x, y] = [c * x + s * y, -s * x + c * y]; }
  const dx = Math.abs(x) - hx, dy = Math.abs(y) - hy;
  return len(Math.max(dx, 0), Math.max(dy, 0)) + Math.min(Math.max(dx, dy), 0);
}
export const sdCircle = (px, py, cx, cy, r) => len(px - cx, py - cy) - r;
// polygon: [[x,y]...] (closed); exact signed distance
export function sdPoly(px, py, pts) {
  let d = Infinity, s = 1;
  for (let i = 0, j = pts.length - 1; i < pts.length; j = i++) {
    const [ax, ay] = pts[j], [bx, by] = pts[i];
    const ex = bx - ax, ey = by - ay, wx = px - ax, wy = py - ay;
    const t = Math.max(0, Math.min(1, (wx * ex + wy * ey) / (ex * ex + ey * ey)));
    d = Math.min(d, len(wx - ex * t, wy - ey * t));
    const c1 = py >= ay, c2 = py < by, c3 = ex * wy > ey * wx;
    if ((c1 && c2 && c3) || (!c1 && !c2 && !c3)) s = -s;
  }
  return s * d;
}
// heater shield outline centred at (cx, top), width w, height h
export function shieldPoly(cx, top, w, h, n = 24) {
  const pts = [[cx - w / 2, top], [cx + w / 2, top]];
  const straight = top + h * 0.42;
  pts.push([cx + w / 2, straight]);
  for (let i = 1; i < n; i++) {
    const t = i / n, a = t * Math.PI / 2;
    pts.push([cx + (w / 2) * Math.cos(a) * (1 - t * 0.0), straight + (h - h * 0.42) * Math.sin(a)]);
  }
  pts.push([cx, top + h]);
  for (let i = n - 1; i >= 1; i--) {
    const t = i / n, a = t * Math.PI / 2;
    pts.push([cx - (w / 2) * Math.cos(a), straight + (h - h * 0.42) * Math.sin(a)]);
  }
  pts.push([cx - w / 2, straight]);
  return pts;
}
// royal crown outline: band + 5 points; returns {poly, jewels: [[x,y,r]], pearls: [[x,y,r]]}
export function crown(cx, cy, w, h) {
  const band = h * 0.32, base = cy + h / 2, bt = base - band, L = cx - w / 2, R = cx + w / 2;
  const tips = 5, tall = [0.62, 0.8, 1.0, 0.8, 0.62];
  const xs = [...Array(tips)].map((_, i) => L + w * 0.03 + (w * 0.94 * i) / (tips - 1));
  const pts = [[L, base], [R, base], [R, bt]];
  for (let i = tips - 1; i >= 0; i--) {
    pts.push([xs[i] + w * 0.035, bt - h * 0.05]);
    pts.push([xs[i], base - h * tall[i]]);
    pts.push([xs[i] - w * 0.035, bt - h * 0.05]);
    if (i > 0) pts.push([(xs[i] + xs[i - 1]) / 2, bt - h * 0.12]);
  }
  pts.push([L, bt]);
  const jewels = [0, 1, 2].map((i) => [cx - w * 0.28 + i * w * 0.28, base - band / 2, band * 0.3]);
  const pearls = xs.map((x, i) => [x, base - h * tall[i] - w * 0.03, w * 0.04]);
  return { poly: pts, jewels, pearls };
}
// soft coverage from a signed distance (aa = half a pixel in the same units)
export const cover = (d, aa) => Math.min(1, Math.max(0, 0.5 - d / aa));
