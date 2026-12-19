// Texture images: a per-pixel material function -> albedo (sRGB), normal (OpenGL +Y, from the
// height field), ORM (occlusion, roughness, metalness as glTF wants: G = roughness, B = metal).
import jpeg from 'jpeg-js';
import { PNG } from 'pngjs';
import { clamp } from './noise.mjs';

// fn(u, v) -> {c: [r,g,b] 0..1 sRGB, h: 0..1 height, r: roughness, m: metalness, ao: 0..1, e: [r,g,b] emission (optional)}
export function bake(w, h, fn, { normalStrength = 2.0, wrap = true } = {}) {
  const n = w * h;
  const col = new Float32Array(n * 3), hgt = new Float32Array(n), rough = new Float32Array(n),
    metal = new Float32Array(n), ao = new Float32Array(n);
  let emis = null;
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const i = y * w + x;
    const s = fn((x + 0.5) / w, (y + 0.5) / h, x, y);
    col[i * 3] = s.c[0]; col[i * 3 + 1] = s.c[1]; col[i * 3 + 2] = s.c[2];
    hgt[i] = s.h ?? 0.5; rough[i] = s.r ?? 0.8; metal[i] = s.m ?? 0; ao[i] = s.ao ?? 1;
    if (s.e) { emis ??= new Float32Array(n * 3); emis[i * 3] = s.e[0]; emis[i * 3 + 1] = s.e[1]; emis[i * 3 + 2] = s.e[2]; }
  }
  const at = (x, y) => {
    if (wrap) { x = (x + w) % w; y = (y + h) % h; } else { x = clamp(x, 0, w - 1); y = clamp(y, 0, h - 1); }
    return hgt[y * w + x];
  };
  const alb = new Uint8Array(n * 4), nor = new Uint8Array(n * 4), orm = new Uint8Array(n * 4);
  const em = emis ? new Uint8Array(n * 4) : null;
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const i = y * w + x;
    const dx = (at(x + 1, y) - at(x - 1, y)) * normalStrength * w / 256;
    const dy = (at(x, y + 1) - at(x, y - 1)) * normalStrength * h / 256;
    // image y grows down, texture v grows down too (glTF): green = +v up in tangent space -> flip dy
    let nx = -dx, ny = dy, nz = 1;
    const l = Math.hypot(nx, ny, nz); nx /= l; ny /= l; nz /= l;
    alb[i * 4] = clamp(col[i * 3]) * 255; alb[i * 4 + 1] = clamp(col[i * 3 + 1]) * 255; alb[i * 4 + 2] = clamp(col[i * 3 + 2]) * 255; alb[i * 4 + 3] = 255;
    nor[i * 4] = (nx * 0.5 + 0.5) * 255; nor[i * 4 + 1] = (ny * 0.5 + 0.5) * 255; nor[i * 4 + 2] = (nz * 0.5 + 0.5) * 255; nor[i * 4 + 3] = 255;
    orm[i * 4] = clamp(ao[i]) * 255; orm[i * 4 + 1] = clamp(rough[i]) * 255; orm[i * 4 + 2] = clamp(metal[i]) * 255; orm[i * 4 + 3] = 255;
    if (em) { em[i * 4] = clamp(emis[i * 3]) * 255; em[i * 4 + 1] = clamp(emis[i * 3 + 1]) * 255; em[i * 4 + 2] = clamp(emis[i * 3 + 2]) * 255; em[i * 4 + 3] = 255; }
  }
  const enc = (data, q) => jpeg.encode({ data, width: w, height: h }, q).data;
  return {
    albedo: enc(alb, 90), normal: enc(nor, 92), orm: enc(orm, 90), emissive: em ? enc(em, 90) : null,
    raw: { alb, w, h },
  };
}

// Single image with alpha (PNG): for cut-out or blended textures (fringes, light shafts, flames).
export function bakeRGBA(w, h, fn) {
  const png = new PNG({ width: w, height: h });
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const s = fn((x + 0.5) / w, (y + 0.5) / h);
    const i = (y * w + x) * 4;
    png.data[i] = clamp(s[0]) * 255; png.data[i + 1] = clamp(s[1]) * 255; png.data[i + 2] = clamp(s[2]) * 255; png.data[i + 3] = clamp(s[3]) * 255;
  }
  return PNG.sync.write(png);
}

export function previewPNG(raw) {
  const png = new PNG({ width: raw.w, height: raw.h });
  png.data.set(raw.alb);
  return PNG.sync.write(png);
}
