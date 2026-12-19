// Every material of the palace and its characters, baked once and shared by name.
// A material spec: see lib/export.mjs (color/rough/metal factors multiply the textures).
import * as T from './lib/textures.mjs';
import { bake } from './lib/image.mjs';

let cache = null;
export function palaceSpecs(q = 1) {
  if (cache) return cache;
  const s = (n) => Math.max(64, Math.round(n * q));
  const plain = (c, r, m) => bake(8, 8, () => ({ c, h: 0.5, r, m }));
  cache = {
    Floor: { tex: T.floorMarble(s(1024)), rough: 1, metal: 1 },
    Stone: { tex: T.wallStone(s(1024)), rough: 1, metal: 1 },
    MarbleWhite: { tex: T.marble('white', s(512)), rough: 1, metal: 1 },
    MarbleVerde: { tex: T.marble('verde', s(512)), rough: 1, metal: 1 },
    MarbleRose: { tex: T.marble('rose', s(512)), rough: 1, metal: 1 },
    Carpet: { tex: T.carpet(s(512), s(512)), rough: 1, metal: 1 },
    Gold: { tex: T.gold(s(512)), rough: 1, metal: 0.92 },
    Mosaic: { tex: T.mosaic(s(512)), rough: 1, metal: 1 },
    Coffer: { tex: T.coffer(s(512)), rough: 1, metal: 1 },
    Oak: { tex: T.oak(s(512), s(1024)), rough: 1, metal: 1 },
    Iron: { color: 0x2a2826, rough: 0.55, metal: 0.9 },
    Banner: { tex: T.heraldry(s(512), s(1352)), rough: 1, metal: 1, doubleSided: true },
    Tapestry: { tex: T.heraldry(s(1024), s(1536), { field: 0x3a0f5c, field2: 0x1f0633, rays: true, cy: 0.5, scale: 0.9 }), rough: 1, metal: 1, doubleSided: true },
    Velvet: { tex: T.wovenCloth(s(256)), color: 0x8a1020, rough: 1, metal: 1, doubleSided: true },
    Fringe: { tex: { albedo: T.fringe(256, 64), png: true }, rough: 0.35, metal: 0.8, alpha: 'MASK', alphaCutoff: 0.5, doubleSided: true },
    Glass: { tex: T.quarryGlass(s(256), s(512)), rough: 1, metal: 1 },
    Rose: { tex: T.roseWindow(s(1024)), rough: 1, metal: 1 },
    Daylight: { color: 0x000000, emissive: 0xffffff, rough: 1, metal: 0, tex: { emissive: plain([1, 0.93, 0.8], 1, 0).albedo } },
    Candle: { color: 0xf3ead6, rough: 0.6, metal: 0 },
    Crystal: { color: 0xe8f0ff, rough: 0.05, metal: 0.6 },
    Ruby: { color: 0x9a0410, rough: 0.1, metal: 0.3 },
    Sapphire: { color: 0x0b2a8a, rough: 0.1, metal: 0.3 },
    Ember: { color: 0x200500, emissive: 0xff5a10, rough: 0.9, metal: 0 },
  };
  return cache;
}

let ccache = null;
export function charSpecs(q = 1) {
  if (ccache) return ccache;
  const s = (n) => Math.max(64, Math.round(n * q));
  const steel = T.brushedSteel(s(256));
  ccache = {
    Steel: { tex: steel, rough: 1.5, metal: 0.7, color: 0xb4c6e0 },
    SteelDark: { tex: steel, rough: 1, metal: 1, color: 0x34363a },
    KingArmor: { tex: steel, rough: 1.3, metal: 0.82, color: 0xf0c674 },
    Mail: { tex: T.chainmail(s(256)), rough: 1, metal: 1 },
    Gold: { tex: T.gold(s(256)), rough: 1, metal: 0.92 },
    Tabard: { tex: T.heraldry(s(256), s(360), { scale: 1.15, cy: 0.42 }), rough: 1, metal: 1, doubleSided: true },
    CapeRed: { tex: T.wovenCloth(s(256)), color: 0x9a1222, rough: 1, metal: 1, doubleSided: true },
    Robe: { tex: T.wovenCloth(s(256)), color: 0x4b1466, rough: 1, metal: 1, doubleSided: true },
    Ermine: { tex: T.ermine(s(256)), rough: 1, metal: 1 },
    Leather: { tex: T.leather(s(256)), rough: 1, metal: 1 },
    Cloth: { tex: T.wovenCloth(s(256)), color: 0x2a2220, rough: 1, metal: 1 },
    Plume: { tex: T.wovenCloth(s(128)), color: 0xb0101c, rough: 1, metal: 1, doubleSided: true },
    Wood: { color: 0x4a2c16, rough: 0.55, metal: 0 },
    Skin: { color: 0xd8a487, rough: 0.6, metal: 0 },
    Hair: { color: 0x3b2c22, rough: 0.75, metal: 0 },
    EyeWhite: { color: 0xe8e2d8, rough: 0.2, metal: 0 },
    Iris: { color: 0x2a1a10, rough: 0.1, metal: 0 },
    Ruby: { color: 0x9a0410, rough: 0.1, metal: 0.3 },
    Sapphire: { color: 0x0b2a8a, rough: 0.1, metal: 0.3 },
    Crystal: { color: 0xe8f0ff, rough: 0.05, metal: 0.6 },
    MarbleWhite: { color: 0xf0ece4, rough: 0.5, metal: 0 },
  };
  return ccache;
}
