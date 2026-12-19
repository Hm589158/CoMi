// GLB export: three.js GLTFExporter (geometry, skins, animations, material factors), then
// glTF-Transform attaches the baked JPEG/PNG textures to materials by name.
import * as THREE from 'three';
import { GLTFExporter } from 'three/examples/jsm/exporters/GLTFExporter.js';
import { NodeIO } from '@gltf-transform/core';

// GLTFExporter reads Blobs through FileReader, which Node does not have.
if (typeof globalThis.FileReader === 'undefined') {
  globalThis.FileReader = class {
    readAsArrayBuffer(blob) { blob.arrayBuffer().then((b) => { this.result = b; this.onloadend?.({ target: this }); this.onload?.({ target: this }); }); }
    readAsDataURL(blob) {
      blob.arrayBuffer().then((b) => {
        this.result = `data:${blob.type || 'application/octet-stream'};base64,` + Buffer.from(b).toString('base64');
        this.onloadend?.({ target: this }); this.onload?.({ target: this });
      });
    }
  };
}

// spec: {color: hex sRGB, rough, metal, emissive: hex, emissiveStrength, tex: {albedo, normal, orm, emissive}
//        (Buffers), alpha: 'OPAQUE' | 'MASK' | 'BLEND', alphaCutoff, doubleSided, unlit}
export function makeMaterials(specs) {
  const out = {};
  for (const [name, s] of Object.entries(specs)) {
    const m = new THREE.MeshStandardMaterial({
      name, color: new THREE.Color(s.color ?? 0xffffff), roughness: s.rough ?? (s.tex?.orm ? 1 : 0.7), metalness: s.metal ?? (s.tex?.orm ? 1 : 0),
      emissive: new THREE.Color(s.emissive ?? 0x000000), side: s.doubleSided ? THREE.DoubleSide : THREE.FrontSide,
      vertexColors: true,
    });
    out[name] = m;
  }
  return out;
}

export async function exportGLB(root, file, { animations = [], specs = {} } = {}) {
  const exporter = new GLTFExporter();
  const glb = await exporter.parseAsync(root, { binary: true, animations, onlyVisible: false });
  const io = new NodeIO();
  const doc = await io.readBinary(new Uint8Array(glb));
  const cache = new Map();
  const tex = (buf, mime, name) => {
    if (!buf) return null;
    if (cache.has(buf)) return cache.get(buf);
    const t = doc.createTexture(name).setImage(new Uint8Array(buf)).setMimeType(mime);
    cache.set(buf, t);
    return t;
  };
  for (const mat of doc.getRoot().listMaterials()) {
    const s = specs[mat.getName()];
    if (!s) continue;
    const t = s.tex || {};
    const mime = t.png ? 'image/png' : 'image/jpeg';
    if (t.albedo) mat.setBaseColorTexture(tex(t.albedo, mime, `${mat.getName()}_albedo`));
    if (t.normal) { mat.setNormalTexture(tex(t.normal, 'image/jpeg', `${mat.getName()}_normal`)); mat.setNormalScale(s.normalScale ?? 1); }
    if (t.orm) {
      const o = tex(t.orm, 'image/jpeg', `${mat.getName()}_orm`);
      mat.setMetallicRoughnessTexture(o); mat.setOcclusionTexture(o);
      mat.setRoughnessFactor(s.rough ?? 1); mat.setMetallicFactor(s.metal ?? 1);
    }
    if (t.emissive) { mat.setEmissiveTexture(tex(t.emissive, 'image/jpeg', `${mat.getName()}_emissive`)); mat.setEmissiveFactor([1, 1, 1]); }
    if (s.alpha) mat.setAlphaMode(s.alpha);
    if (s.alpha === 'MASK') mat.setAlphaCutoff(s.alphaCutoff ?? 0.5);
    if (s.doubleSided) mat.setDoubleSided(true);
    if (s.color !== undefined) {
      const c = new THREE.Color(s.color); // three converts hex (sRGB) to linear working space
      mat.setBaseColorFactor([c.r, c.g, c.b, s.opacity ?? 1]);
    }
  }
  const bin = await io.writeBinary(doc);
  const fs = await import('node:fs');
  fs.writeFileSync(file, bin);
  return bin.length;
}
