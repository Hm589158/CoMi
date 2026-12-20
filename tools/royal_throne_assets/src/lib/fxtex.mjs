// The atmosphere's sprites (PNG with alpha): light shafts, energy flames, dust motes.
import { bakeRGBA } from './image.mjs';
import { fbm, clamp, smooth } from './noise.mjs';
const pow = Math.pow;

// a soft vertical light shaft: bright core, dusty streaks, fading at the far end (v = 1)
export function lightShaft(w = 128, h = 256) {
  const n = fbm(701, 4, 4);
  return bakeRGBA(w, h, (u, v) => {
    const across = Math.sin(u * Math.PI);
    const streak = 0.75 + n(u * 1.0, v * 0.1) * 0.8;
    const a = pow(across, 2.2) * streak * smooth(0, 0.08, v) * pow(1 - v, 1.4);
    return [1, 0.97, 0.92, a];
  });
}
// an energy flame (white hot core, grey edges: the shader tints it); base at v = 1
export function flame(w = 128, h = 256) {
  const n = fbm(711, 3, 4);
  return bakeRGBA(w, h, (u, v) => {
    const y = 1 - v, x = (u - 0.5) * 2;
    const width = 0.5 * Math.sin(Math.min(1, y * 1.6) * Math.PI * 0.5) * (1 - y) + 0.04;
    const turb = n(u, v) * 0.35;
    const d = Math.abs(x + turb * y) / width;
    const core = clamp(1 - d) * smooth(1.0, 0.25, y);
    const hot = pow(core, 0.7);
    return [0.55 + hot * 0.45, 0.55 + hot * 0.45, 0.55 + hot * 0.45, clamp(core * 1.6)];
  });
}
// a soft round mote of dust (additive sprite)
export function dust(size = 32) {
  return bakeRGBA(size, size, (u, v) => {
    const d = Math.hypot(u - 0.5, v - 0.5) * 2;
    return [1, 1, 1, pow(clamp(1 - d), 2.2)];
  });
}
