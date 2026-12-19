// Seeded random numbers and 2D gradient noise (tileable) for the procedural textures.
export function rng(seed = 1) {
  let a = seed >>> 0;
  return () => {
    a |= 0; a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// Tileable gradient noise on a period x period lattice.
export class Noise {
  constructor(seed = 1, period = 8) {
    const r = rng(seed);
    this.p = period;
    this.g = new Float32Array(period * period * 2);
    for (let i = 0; i < period * period; i++) {
      const a = r() * Math.PI * 2;
      this.g[i * 2] = Math.cos(a); this.g[i * 2 + 1] = Math.sin(a);
    }
  }
  _grad(ix, iy, x, y) {
    const p = this.p;
    const i = (((ix % p) + p) % p) + (((iy % p) + p) % p) * p;
    return this.g[i * 2] * x + this.g[i * 2 + 1] * y;
  }
  // u, v in [0,1): one period; returns about -0.7..0.7
  at(u, v) {
    const x = u * this.p, y = v * this.p;
    const x0 = Math.floor(x), y0 = Math.floor(y);
    const fx = x - x0, fy = y - y0;
    const sx = fx * fx * fx * (fx * (fx * 6 - 15) + 10), sy = fy * fy * fy * (fy * (fy * 6 - 15) + 10);
    const a = this._grad(x0, y0, fx, fy), b = this._grad(x0 + 1, y0, fx - 1, fy);
    const c = this._grad(x0, y0 + 1, fx, fy - 1), d = this._grad(x0 + 1, y0 + 1, fx - 1, fy - 1);
    return (a + (b - a) * sx) + ((c + (d - c) * sx) - (a + (b - a) * sx)) * sy;
  }
}

// Fractal noise: octaves of tileable noise (each octave doubles the lattice).
export function fbm(seed, basePeriod, octaves = 5) {
  const layers = [];
  for (let o = 0; o < octaves; o++) layers.push(new Noise(seed * 31 + o * 7, basePeriod << o));
  return (u, v) => {
    let s = 0, amp = 0.5, norm = 0;
    for (const n of layers) { s += n.at(u, v) * amp; norm += amp; amp *= 0.5; }
    return s / norm;  // about -0.6..0.6
  };
}

export const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x));
export const mix = (a, b, t) => a + (b - a) * t;
export const smooth = (a, b, x) => { const t = clamp((x - a) / (b - a)); return t * t * (3 - 2 * t); };
export const mixc = (c1, c2, t) => [mix(c1[0], c2[0], t), mix(c1[1], c2[1], t), mix(c1[2], c2[2], t)];
export const hex = (h) => [((h >> 16) & 255) / 255, ((h >> 8) & 255) / 255, (h & 255) / 255];
