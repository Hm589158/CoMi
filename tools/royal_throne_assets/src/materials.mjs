// The materials of the hall. Game_<texture> materials carry no image: the mod's palace.gd binds
// them at run time to the game's own res://Assets/Texture2D/<texture>.png, so the hall wears the
// game's art. The rest are the royal layer, painted in the same flat manner (royal_tex.mjs).
// A material spec: see lib/export.mjs (color/rough/metal factors multiply the textures).
import * as R from './royal_tex.mjs';
import { GAME } from './scifi.mjs';

let cache = null;
export function palaceSpecs(q = 1) {
  if (cache) return cache;
  const s = (n) => Math.max(64, Math.round(n * q));
  cache = {
    Gold: { tex: R.gold(s(256)), rough: 1, metal: 1 },
    Carpet: { tex: R.carpet(s(256), s(512)), rough: 1, metal: 1 },
    Banner: { tex: R.banner(s(256), s(640)), rough: 1, metal: 1, doubleSided: true },
    Emblem: { tex: R.emblem(s(512)), rough: 1, metal: 1 },
    Velvet: { color: 0x8c1020, rough: 0.8, metal: 0 },
    Dark: { color: 0x232b3c, rough: 0.45, metal: 0.6 },
    Glow: { color: 0x000000, emissive: 0x46e6ff, rough: 1, metal: 0 },
    Amber: { color: 0x000000, emissive: 0xff8a1e, rough: 1, metal: 0 },
    Daylight: { color: 0x000000, emissive: 0xfff2dc, rough: 1, metal: 0 },
    Ruby: { color: 0xb00818, rough: 0.12, metal: 0.3 },
    Sapphire: { color: 0x1040c0, rough: 0.12, metal: 0.3 },
  };
  for (const name of Object.values(GAME)) cache[name] = { color: 0xffffff, rough: 0.7, metal: 0.15 };
  return cache;
}
