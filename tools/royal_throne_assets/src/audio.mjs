// Procedural sound of the Royal Throne mod: every sample is synthesised here, then encoded to Ogg Vorbis.
//   audio/anthem.ogg        the royal anthem (strings, horns, trombones, timpani, field drum), seamless loop
//   audio/fanfare.ogg       trumpets and timpani when the great doors open
//   audio/ambience.ogg      room tone, torch fire and brazier crackle, seamless loop
//   audio/step_N.ogg        one footfall of a whole formation (several boots, armour jingle)
//   audio/clink_N.ogg       plate and mail clinks
//   audio/salute.ogg        gauntlets striking breastplates
//   audio/kneel.ogg         a rank going down on one knee: armour rattle, knees and halberd butts on stone
//   audio/rise.ogg          the rank getting up
//   audio/door_open.ogg, audio/door_close.ogg   latch, creaking hinges, rumbling oak, the boom at the stops
// The hall echo is added in Godot by a reverb bus; the music carries its own concert-hall reverb.
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

const SR = 44100;
const TAU = Math.PI * 2;

// ---------------------------------------------------------------- basics
function rng(seed) {
  let s = seed >>> 0 || 1;
  return () => { s ^= s << 13; s >>>= 0; s ^= s >>> 17; s ^= s << 5; s >>>= 0; return s / 4294967296; };
}
const mtof = (m) => 440 * 2 ** ((m - 69) / 12);
class Buf {
  constructor(sec) { this.n = Math.ceil(sec * SR); this.L = new Float32Array(this.n); this.R = new Float32Array(this.n); }
  // mix a mono signal at time t (seconds) with a pan in [-1, 1] (equal power)
  mix(sig, t, gain = 1, pan = 0) {
    const o = Math.round(t * SR), a = (pan + 1) * Math.PI / 4, gl = Math.cos(a) * gain * Math.SQRT2, gr = Math.sin(a) * gain * Math.SQRT2;
    for (let i = 0; i < sig.length; i++) { const j = o + i; if (j < 0 || j >= this.n) continue; this.L[j] += sig[i] * gl; this.R[j] += sig[i] * gr; }
  }
  mixStereo(b, t, gain = 1) {
    const o = Math.round(t * SR);
    for (let i = 0; i < b.n; i++) { const j = o + i; if (j < 0 || j >= this.n) continue; this.L[j] += b.L[i] * gain; this.R[j] += b.R[i] * gain; }
  }
}
// RBJ biquad, processed in place
function biquad(x, type, f, q = 0.707, gainDb = 0) {
  const w = TAU * Math.min(f, SR * 0.45) / SR, cw = Math.cos(w), sw = Math.sin(w), al = sw / (2 * q), A = 10 ** (gainDb / 40);
  let b0, b1, b2, a0, a1, a2;
  if (type === 'lp') { b0 = (1 - cw) / 2; b1 = 1 - cw; b2 = b0; a0 = 1 + al; a1 = -2 * cw; a2 = 1 - al; }
  else if (type === 'hp') { b0 = (1 + cw) / 2; b1 = -(1 + cw); b2 = b0; a0 = 1 + al; a1 = -2 * cw; a2 = 1 - al; }
  else if (type === 'bp') { b0 = al; b1 = 0; b2 = -al; a0 = 1 + al; a1 = -2 * cw; a2 = 1 - al; }
  else { b0 = 1 + al * A; b1 = -2 * cw; b2 = 1 - al * A; a0 = 1 + al / A; a1 = -2 * cw; a2 = 1 - al / A; } // peaking
  b0 /= a0; b1 /= a0; b2 /= a0; a1 /= a0; a2 /= a0;
  let x1 = 0, x2 = 0, y1 = 0, y2 = 0;
  for (let i = 0; i < x.length; i++) { const y = b0 * x[i] + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2; x2 = x1; x1 = x[i]; y2 = y1; y1 = y; x[i] = y; }
  return x;
}
function noise(sec, r, color = 'white') {
  const x = new Float32Array(Math.ceil(sec * SR));
  let b = 0;
  for (let i = 0; i < x.length; i++) {
    const w = r() * 2 - 1;
    if (color === 'brown') { b = (b + w * 0.02) * 0.998; x[i] = b * 3.5; } else x[i] = w;
  }
  return x;
}
const env = (x, fn) => { for (let i = 0; i < x.length; i++) x[i] *= fn(i / SR); return x; };
const expDecay = (tau, atk = 0.001) => (t) => (t < atk ? t / atk : Math.exp(-(t - atk) / tau));
// a struck resonant body: partials [ratio, amp, decay] on top of f0
function modal(f0, partials, sec, r, { glide = 0, glideT = 0.08, jitter = 0.01 } = {}) {
  const x = new Float32Array(Math.ceil(sec * SR));
  for (const [ratio, amp, tau] of partials) {
    const f = f0 * ratio * (1 + (r() - 0.5) * jitter), ph0 = r() * TAU;
    let ph = ph0;
    for (let i = 0; i < x.length; i++) {
      const t = i / SR;
      ph += TAU * f * (1 + glide * Math.exp(-t / glideT)) / SR;
      x[i] += Math.sin(ph) * amp * Math.exp(-t / tau) * Math.min(1, t * 4000);
    }
  }
  return x;
}
// band-limited sawtooth with polyBLEP; freq may be a function of time for vibrato and glides
function saw(freq, sec, ph = 0) {
  const x = new Float32Array(Math.ceil(sec * SR));
  const fixed = typeof freq === 'number';
  for (let i = 0; i < x.length; i++) {
    const dt = (fixed ? freq : freq(i / SR)) / SR;
    ph += dt; if (ph >= 1) ph -= 1;
    let v = 2 * ph - 1;
    if (ph < dt) { const k = ph / dt; v -= k + k - k * k - 1; } else if (ph > 1 - dt) { const k = (ph - 1) / dt; v -= k * k + k + k + 1; }
    x[i] = v;
  }
  return x;
}
// time-varying 2-pole state-variable lowpass (cutoff and resonance as functions of time)
function svf(x, cutoff, res = 0.2) {
  let lp = 0, bp = 0;
  const fixed = typeof cutoff === 'number';
  for (let i = 0; i < x.length; i++) {
    const fc = Math.min(SR * 0.13, fixed ? cutoff : cutoff(i / SR)); // the Chamberlin form is stable well below SR/6
    const f = 2 * Math.sin(Math.PI * fc / SR), qd = 2 - 2 * res;
    lp += f * bp; const hp = x[i] - lp - qd * bp; bp += f * hp;
    x[i] = lp;
  }
  return x;
}
function adsr(a, d, s, r, dur) {
  return (t) => {
    if (t < a) return t / a;
    if (t < a + d) return 1 - (1 - s) * (t - a) / d;
    if (t < dur) return s;
    return s * Math.max(0, 1 - (t - dur) / r);
  };
}
// Freeverb (Schroeder/Moorer): 8 damped combs and 4 allpasses per side
function reverb(b, { room = 0.86, damp = 0.35, wet = 0.3, dry = 1, pre = 0.02 } = {}) {
  const combs = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617], aps = [556, 441, 341, 225];
  const out = new Buf(b.n / SR);
  const preN = Math.round(pre * SR);
  for (const [src, dst, spread] of [[b.L, out.L, 0], [b.R, out.R, 23]]) {
    const cs = combs.map((c) => ({ buf: new Float32Array(c + spread), i: 0, f: 0 }));
    const as = aps.map((c) => ({ buf: new Float32Array(c + spread), i: 0 }));
    for (let n = 0; n < b.n; n++) {
      const inp = (n >= preN ? (b.L[n - preN] + b.R[n - preN]) : 0) * 0.015;
      let acc = 0;
      for (const c of cs) {
        const y = c.buf[c.i]; c.f = y * (1 - damp) + c.f * damp;
        c.buf[c.i] = inp + c.f * room; c.i = (c.i + 1) % c.buf.length; acc += y;
      }
      for (const a of as) { const y = a.buf[a.i]; const v = -acc + y; a.buf[a.i] = acc + y * 0.5; a.i = (a.i + 1) % a.buf.length; acc = v; }
      dst[n] = src[n] * dry + acc * wet;
    }
  }
  return out;
}
// fold the tail past `len` seconds back onto the start so the file loops without a seam
function loopFold(b, len) {
  const n = Math.round(len * SR), out = new Buf(len);
  for (let i = 0; i < b.n; i++) { const j = i % n; out.L[j] += b.L[i]; out.R[j] += b.R[i]; }
  return out;
}
function master(b, peakDb = -1.5, drive = 1.2) {
  let pk = 1e-9;
  for (let i = 0; i < b.n; i++) pk = Math.max(pk, Math.abs(b.L[i]), Math.abs(b.R[i]));
  const g = drive / pk, lim = 10 ** (peakDb / 20), norm = lim / Math.tanh(drive);
  for (let i = 0; i < b.n; i++) { b.L[i] = Math.tanh(b.L[i] * g) * norm; b.R[i] = Math.tanh(b.R[i] * g) * norm; }
  return b;
}
function fade(b, inS, outS) {
  const ni = Math.round(inS * SR), no = Math.round(outS * SR);
  for (let i = 0; i < ni && i < b.n; i++) { const g = i / ni; b.L[i] *= g; b.R[i] *= g; }
  for (let i = 0; i < no && i < b.n; i++) { const g = i / no, j = b.n - 1 - i; b.L[j] *= g; b.R[j] *= g; }
  return b;
}
function writeOgg(file, b, { mono = false, q = 4 } = {}) {
  const ch = mono ? 1 : 2, data = Buffer.alloc(44 + b.n * ch * 2);
  data.write('RIFF', 0); data.writeUInt32LE(36 + b.n * ch * 2, 4); data.write('WAVE', 8); data.write('fmt ', 12);
  data.writeUInt32LE(16, 16); data.writeUInt16LE(1, 20); data.writeUInt16LE(ch, 22); data.writeUInt32LE(SR, 24);
  data.writeUInt32LE(SR * ch * 2, 28); data.writeUInt16LE(ch * 2, 32); data.writeUInt16LE(16, 34); data.write('data', 36); data.writeUInt32LE(b.n * ch * 2, 40);
  const s = (v) => Math.max(-32768, Math.min(32767, Math.round(v * 32767)));
  for (let i = 0; i < b.n; i++) {
    if (mono) data.writeInt16LE(s((b.L[i] + b.R[i]) * 0.5), 44 + i * 2);
    else { data.writeInt16LE(s(b.L[i]), 44 + i * 4); data.writeInt16LE(s(b.R[i]), 46 + i * 4); }
  }
  const wav = file.replace(/\.ogg$/, '.wav');
  fs.writeFileSync(wav, data);
  execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-i', wav, '-c:a', 'libvorbis', '-q:a', String(q), '-map_metadata', '-1', file]);
  fs.unlinkSync(wav);
  return fs.statSync(file).size;
}

// ---------------------------------------------------------------- instruments
function strings(midi, dur, r, { amp = 1, bright = 1 } = {}) {
  const f = mtof(midi), sec = dur + 0.9, x = new Float32Array(Math.ceil(sec * SR));
  for (let v = 0; v < 3; v++) {
    const det = [-0.0042, 0, 0.0047][v], rate = 5 + r() * 1.2, ph = r() * TAU;
    const s = saw((t) => f * (1 + det + 0.0018 * Math.sin(TAU * rate * t + ph) * Math.min(1, t / 0.6)), sec, r());
    for (let i = 0; i < x.length; i++) x[i] += s[i] / 3;
  }
  svf(x, Math.min(5200, f * 5 + 900) * bright, 0.12);
  biquad(x, 'hp', 60);
  return env(x, adsr(0.32, 0.4, 0.85, 0.85, dur)).map((v) => v * amp);
}
function brass(midi, dur, r, { amp = 1, bright = 1, atk = 0.05 } = {}) {
  const f = mtof(midi), sec = dur + 0.4;
  const vib = (t) => 1 + 0.004 * Math.sin(TAU * 5.4 * t) * Math.min(1, Math.max(0, (t - 0.35) / 0.4));
  const a = saw((t) => f * vib(t) * (1 + 0.012 * Math.exp(-t / 0.04)), sec, r()), b = saw((t) => f * 1.003 * vib(t), sec, r());
  const x = a.map((v, i) => (v + b[i]) * 0.5);
  const e = adsr(atk, 0.25, 0.78, 0.28, dur);
  // the brass "bloom": the filter opens with the breath, a little brighter on loud notes
  svf(x, (t) => f * (1.6 + 5.5 * bright * Math.min(1, e(t) * 1.1)) + 300, 0.18);
  biquad(x, 'peak', 1200, 1.0, 3);
  return env(x, e).map((v) => v * amp);
}
function timpani(midi, r, { amp = 1, sec = 2.6 } = {}) {
  const x = modal(mtof(midi), [[1, 1, 1.1], [1.504, 0.55, 0.7], [1.742, 0.25, 0.5], [2.0, 0.35, 0.45], [2.245, 0.12, 0.3], [2.494, 0.08, 0.25]], sec, r, { glide: 0.025, glideT: 0.09 });
  const hit = env(biquad(noise(0.06, r), 'lp', 900), expDecay(0.012));
  for (let i = 0; i < hit.length; i++) x[i] += hit[i] * 0.9;
  return x.map((v) => v * amp);
}
function fieldDrum(r, amp = 1) {
  const tone = modal(185, [[1, 1, 0.07], [1.6, 0.5, 0.05]], 0.4, r);
  const snares = env(biquad(biquad(noise(0.4, r), 'hp', 2200), 'lp', 7000), expDecay(0.09, 0.002));
  return tone.map((v, i) => (v * 0.7 + snares[i] * 0.55) * amp);
}
function cymbal(r, sec = 4, amp = 1, swell = 0) {
  const x = biquad(biquad(noise(sec, r), 'hp', 4500), 'peak', 8000, 0.8, 4);
  return env(x, (t) => (swell > 0 ? (t < swell ? (t / swell) ** 2 : Math.exp(-(t - swell) / 0.5)) : Math.exp(-t / 1.4) * Math.min(1, t * 300))).map((v) => v * amp);
}

// ---------------------------------------------------------------- the anthem
// D major, 4/4 at 66 bpm, sixteen bars: a hymn-like horn melody over strings, the second half with
// trombones and a field drum, timpani on the strong beats and a roll into each half.
const CH = {
  D: [38, [50, 57, 62, 66]], G: [43, [55, 59, 62, 67]], DF: [42, [57, 62, 66]], A: [45, [57, 61, 64, 69]], Bm: [47, [54, 59, 62, 66]],
  Em7: [40, [55, 59, 62, 64]], Fm: [42, [54, 57, 61, 66]], DA: [45, [57, 62, 66, 69]], Asus: [45, [57, 62, 64, 69]],
};
const BARS = [
  [['D', 4]], [['G', 4]], [['DF', 4]], [['A', 4]], [['Bm', 4]], [['G', 4]], [['Em7', 4]], [['A', 4]],
  [['D', 4]], [['Fm', 4]], [['G', 4]], [['DA', 4]], [['Bm', 4]], [['G', 4]], [['Asus', 2], ['A', 2]], [['D', 4]],
];
const MEL = [
  [[74, 1.5], [73, 0.5], [74, 1], [69, 1]], [[71, 2], [67, 1], [71, 1]], [[69, 1.5], [66, 0.5], [69, 1], [74, 1]], [[76, 2], [73, 1], [69, 1]],
  [[78, 1.5], [76, 0.5], [74, 1], [71, 1]], [[79, 2], [78, 1], [76, 1]], [[76, 1.5], [74, 0.5], [73, 1], [71, 1]], [[69, 4]],
  [[74, 1.5], [76, 0.5], [78, 1], [81, 1]], [[81, 2], [78, 1], [73, 1]], [[74, 1.5], [76, 0.5], [78, 1], [79, 1]], [[81, 2], [78, 1], [74, 1]],
  [[83, 1.5], [81, 0.5], [78, 1], [74, 1]], [[79, 2], [76, 1], [71, 1]], [[76, 2], [73, 2]], [[74, 4]],
];
function anthem() {
  const BPM = 66, beat = 60 / BPM, bar = beat * 4, len = bar * BARS.length;
  const r = rng(1789), b = new Buf(len + 6);
  BARS.forEach((chords, bi) => {
    let t = bi * bar;
    const second = bi >= 8;
    for (const [name, beats] of chords) {
      const [bass, tones] = CH[name], d = beats * beat;
      // cellos and basses, violas and violins (spread across the stage)
      b.mix(strings(bass, d, r, { amp: 0.5 }), t, 1, -0.1);
      b.mix(strings(bass + 12, d, r, { amp: 0.32 }), t, 1, 0.15);
      tones.forEach((m, i) => b.mix(strings(m + (second ? 12 : 0) * (i === tones.length - 1 ? 1 : 0), d, r, { amp: 0.2, bright: second ? 1.15 : 1 }), t, 1, -0.6 + i * 0.4));
      // trombones carry the chord through the second half
      if (second) tones.slice(0, 3).forEach((m, i) => b.mix(brass(m - 12, d - 0.05, r, { amp: 0.16, bright: 0.7, atk: 0.09 }), t, 1, 0.3 + i * 0.12));
      t += d;
    }
    // horn melody (doubled by trumpets an octave up in the last four bars)
    let mt = bi * bar;
    for (const [m, beats] of MEL[bi]) {
      const d = beats * beat;
      b.mix(brass(m - 12, d * 0.97, r, { amp: 0.42, bright: 0.85 }), mt, 1, 0.12);
      if (bi >= 12) b.mix(brass(m, d * 0.95, r, { amp: 0.2, bright: 1.25, atk: 0.035 }), mt, 1, 0.3);
      mt += d;
    }
    // timpani: tonic and dominant on beats one and three
    const root = ['A', 'Asus', 'DA', 'Em7'].includes(BARS[bi][0][0]) ? 33 : 38;
    b.mix(timpani(root, r, { amp: 0.75 }), bi * bar, 1, -0.25);
    b.mix(timpani(root === 38 ? 33 : 38, r, { amp: 0.45 }), bi * bar + 2 * beat, 1, -0.25);
    // a roll into the next half
    if (bi === 7 || bi === 15) for (let k = 0; k < 24; k++) {
      const tt = bi * bar + 2 * beat + (k / 24) * 2 * beat;
      b.mix(timpani(33, r, { amp: 0.12 + 0.5 * (k / 24) ** 2, sec: 0.8 }), tt, 1, -0.25);
    }
    // the field drum marches through the second half
    if (second) for (let k = 0; k < 8; k++) {
      const accent = k % 2 === 0 ? 0.32 : 0.16, swing = k === 7 ? [0, 0.25] : [0];
      for (const sw of swing) b.mix(fieldDrum(r, accent * (sw ? 0.6 : 1)), bi * bar + k * beat * 0.5 + sw * beat, 1, 0.35);
    }
  });
  b.mix(cymbal(r, 5, 0.18), 8 * bar, 1, 0.4);
  b.mix(cymbal(r, 3.2, 0.12, 2 * beat), len - 2 * beat, 1, -0.4); // swells into the loop's first downbeat
  const wet = reverb(b, { room: 0.88, damp: 0.4, wet: 0.34, pre: 0.025 });
  return master(loopFold(wet, len), -2, 1.1);
}
function fanfare() {
  const r = rng(1066), beat = 0.42, b = new Buf(9);
  const tr = [[69, 1 / 3], [69, 1 / 3], [69, 1 / 3], [74, 1.5], [69, 0.5], [74, 0.5], [78, 0.5], [81, 3]];
  let t = 0.1;
  for (const [m, d] of tr) {
    for (const [o, pan, a] of [[0, -0.3, 0.45], [-5, 0.3, 0.28]]) // trumpets in octaves and a fourth below
      b.mix(brass(m + 12 + (o === -5 && d < 1 ? 0 : o), d * beat * 0.92, r, { amp: a, bright: 1.35, atk: 0.03 }), t, 1, pan);
    t += d * beat;
  }
  // low brass and strings hold the chord under the last note, timpani roll and cymbal
  const hold = 3.5 * beat;
  for (const m of [50, 57, 62, 66]) b.mix(brass(m, 3 * beat + 1.2, r, { amp: 0.2, bright: 0.8, atk: 0.12 }), hold, 1, -0.2);
  for (const m of [62, 66, 69, 74]) b.mix(strings(m, 3 * beat + 1.4, r, { amp: 0.2 }), hold, 1, 0.3);
  for (let k = 0; k < 18; k++) b.mix(timpani(38, r, { amp: 0.15 + 0.4 * (k / 18), sec: 0.6 }), 0.1 + k * (hold / 18), 1, -0.3);
  b.mix(timpani(38, r, { amp: 0.9 }), hold + 0.1, 1, -0.3);
  b.mix(cymbal(r, 4, 0.22), hold + 0.1, 1, 0.4);
  return fade(master(reverb(b, { room: 0.87, damp: 0.38, wet: 0.36 }), -2, 1.15), 0, 0.8);
}

// ---------------------------------------------------------------- the hall
function ambience() {
  const len = 24, r = rng(77), b = new Buf(len + 3);
  // room tone: a low air rumble with a slow breath
  const room = env(biquad(noise(len + 3, r, 'brown'), 'lp', 180), (t) => 0.5 + 0.15 * Math.sin(TAU * t / 9));
  b.mix(room, 0, 0.35, 0);
  // torch and brazier fire: a soft roar and crackling pops scattered left and right
  for (const pan of [-0.7, 0.7, 0]) {
    const roar = env(biquad(biquad(noise(len + 3, r), 'bp', 380, 0.6), 'lp', 1400), (t) => 0.5 + 0.3 * Math.sin(TAU * t * (0.31 + r() * 0.1)) * Math.sin(TAU * t * 0.07));
    b.mix(roar, 0, 0.05, pan);
    let t = 0;
    while (t < len) {
      t += -Math.log(1 - r()) / 5.5;
      const loud = r() < 0.12, s = biquad(noise(loud ? 0.05 : 0.02, r), 'bp', 1500 + r() * 3500, 1.4);
      env(s, expDecay(loud ? 0.012 : 0.004, 0.0005));
      b.mix(s, t, (loud ? 0.22 : 0.08) * (0.5 + r()), pan + (r() - 0.5) * 0.4);
    }
  }
  return master(loopFold(b, len), -12, 1.0);
}
// a boot on marble with the jingle of a sabaton
function boot(r) {
  const x = new Float32Array(Math.ceil(0.4 * SR));
  const thump = modal(70 + r() * 30, [[1, 1, 0.05], [2.3, 0.3, 0.03]], 0.4, r, { glide: 0.4, glideT: 0.02 });
  const heel = env(biquad(noise(0.4, r), 'bp', 2400 + r() * 1200, 1.2), expDecay(0.008, 0.0005));
  const scuff = env(biquad(noise(0.4, r), 'lp', 900), (t) => Math.exp(-t / 0.05) * Math.min(1, t / 0.01));
  const jingle = modal(2600 + r() * 1800, [[1, 0.3, 0.06], [1.47, 0.2, 0.04], [2.13, 0.15, 0.03]], 0.4, r);
  for (let i = 0; i < x.length; i++) x[i] = thump[i] * 0.9 + heel[i] * 0.45 + scuff[i] * 0.25 + jingle[i] * 0.3;
  return x;
}
function formationStep(seed) {
  const r = rng(seed), b = new Buf(0.6);
  for (let i = 0; i < 7; i++) b.mix(boot(r), 0.01 + r() * 0.028, 0.35, (r() - 0.5) * 1.4);
  for (let i = 0; i < 5; i++) b.mix(clinkSig(r, 0.4), 0.02 + r() * 0.06, 0.08, (r() - 0.5) * 1.6);
  return master(b, -3, 0.9);
}
// a plate clink: inharmonic partials with fast decay, plus a few mail rings
function clinkSig(r, sec = 0.7) {
  const f0 = 900 + r() * 1300;
  const x = modal(f0, [[1, 0.6, 0.18], [2.76, 0.4, 0.12], [5.4, 0.25, 0.07], [8.93, 0.12, 0.04]], sec, r, { jitter: 0.04 });
  for (let k = 0; k < 6; k++) {
    const o = Math.round((r() * 0.12) * SR), m = modal(3500 + r() * 4500, [[1, 0.12, 0.02 + r() * 0.03]], 0.12, r);
    for (let i = 0; i < m.length && o + i < x.length; i++) x[o + i] += m[i];
  }
  return x;
}
function clink(seed) { const r = rng(seed), b = new Buf(0.8); b.mix(clinkSig(r), 0, 1, (r() - 0.5) * 0.6); return master(b, -4, 0.8); }
function salute() {
  const r = rng(303), b = new Buf(1.8);
  for (let i = 0; i < 7; i++) {
    const t = 0.02 + r() * 0.035, pan = (r() - 0.5) * 1.5;
    // gauntlet on breastplate: a dull thud and the ring of a large plate
    b.mix(modal(130 + r() * 40, [[1, 1, 0.06]], 0.3, r, { glide: 0.3, glideT: 0.02 }), t, 0.35, pan);
    b.mix(modal(380 + r() * 160, [[1, 0.5, 0.5], [2.32, 0.3, 0.35], [4.25, 0.2, 0.2], [6.8, 0.1, 0.1]], 1.6, r, { jitter: 0.03 }), t, 0.13, pan);
    b.mix(clinkSig(r, 0.5), t + 0.04, 0.05, pan);
  }
  return master(b, -3, 1.0);
}
function kneel(rise = false) {
  const r = rng(rise ? 911 : 512), b = new Buf(1.8);
  // armour rattle while the rank moves
  for (let k = 0; k < 26; k++) b.mix(clinkSig(r, 0.35), (rise ? 0.05 : 0.0) + r() * 0.7, 0.05 + r() * 0.04, (r() - 0.5) * 1.6);
  for (let i = 0; i < 7; i++) {
    const pan = (r() - 0.5) * 1.5;
    if (!rise) {
      // knee pad on stone, then the halberd butt
      const t = 0.5 + r() * 0.08;
      b.mix(modal(75 + r() * 20, [[1, 1, 0.08], [2.1, 0.4, 0.05]], 0.4, r, { glide: 0.5, glideT: 0.015 }), t, 0.3, pan);
      b.mix(env(biquad(noise(0.3, r), 'bp', 1800, 1.5), expDecay(0.01)), t, 0.12, pan);
      b.mix(modal(820 + r() * 200, [[1, 1, 0.035], [2.6, 0.5, 0.02]], 0.2, r), t + 0.15 + r() * 0.05, 0.12, pan);
    } else {
      // the halberd butt pushes off, then boots on marble as they stand
      b.mix(modal(820 + r() * 200, [[1, 1, 0.035], [2.6, 0.5, 0.02]], 0.2, r), 0.05 + r() * 0.05, 0.1, pan);
      b.mix(boot(r), 0.75 + r() * 0.06, 0.28, pan);
    }
  }
  return master(b, -3, 1.0);
}
function door(open) {
  const sec = open ? 7.5 : 4.5, r = rng(open ? 1453 : 1492), b = new Buf(sec);
  // the iron latch and the bar lifting
  const latch = (t, a) => {
    b.mix(modal(480, [[1, 0.6, 0.25], [2.7, 0.4, 0.15], [5.1, 0.2, 0.08]], 0.8, r), t, a, -0.15);
    b.mix(modal(110, [[1, 1, 0.08]], 0.4, r, { glide: 0.3 }), t, a * 0.9, -0.15);
  };
  if (open) { latch(0.05, 0.4); latch(0.38, 0.3); }
  // creaking hinges: stick-slip impulses through the resonances of the oak leaves, one per leaf
  const t0 = open ? 0.75 : 0.1, dur = open ? 5.4 : 2.8;
  for (const [pan, seed] of [[-0.6, 1], [0.6, 2]]) {
    const rr = rng(seed * (open ? 31 : 37)), x = new Float32Array(Math.ceil((dur + 0.5) * SR));
    let ph = 0;
    for (let i = 0; i < x.length; i++) {
      const t = i / SR, u = t / dur;
      const f = 55 + 70 * Math.sin(u * Math.PI * (open ? 2.3 : 1.6) + seed) ** 2 + 20 * Math.sin(TAU * 0.9 * t + seed);
      ph += f * (1 + (rr() - 0.5) * 0.5) / SR;
      if (ph >= 1) { ph -= 1; x[i] = 1; }
    }
    // the leaves swing fast at first and slow down towards their stops; the creak never quite dies before the boom
    const shape = (t) => { const u = t / dur; return u > 1 ? 0 : Math.min(1, u * 6) * (0.3 + 0.7 * (1 - u) ** 0.6) * (0.55 + 0.45 * Math.sin(TAU * t * 0.37 + seed) ** 2); };
    const body = new Float32Array(x.length);
    for (const [f, q, g] of [[310, 6, 1], [720, 8, 0.7], [1350, 10, 0.45], [2400, 12, 0.2]]) {
      const y = biquad(Float32Array.from(x), 'bp', f * (1 + (rr() - 0.5) * 0.1), q);
      for (let i = 0; i < y.length; i++) body[i] += y[i] * g;
    }
    b.mix(env(body, shape), t0, 0.9, pan);
    // the weight of the oak: a low rumble on the floor
    b.mix(env(biquad(noise(dur + 0.5, rr, 'brown'), 'lp', 140), shape), t0, 0.9, pan * 0.5);
  }
  // the leaves reach their stops: a deep boom of oak and iron
  const boomT = t0 + dur - 0.05;
  b.mix(modal(48, [[1, 1, 0.9], [1.58, 0.5, 0.5], [2.4, 0.25, 0.3]], 2.5, r, { glide: 0.15, glideT: 0.05 }), boomT, 0.9, 0);
  b.mix(env(biquad(noise(1.0, r), 'lp', 600), expDecay(0.08)), boomT, 0.45, 0);
  if (!open) latch(boomT + 0.25, 0.45);
  return master(b, -2, 1.05);
}

export async function buildAudio(out, log) {
  const dir = path.join(out, 'audio');
  fs.mkdirSync(dir, { recursive: true });
  const jobs = [
    ['anthem.ogg', anthem, { q: 4 }], ['fanfare.ogg', fanfare, { q: 4 }], ['ambience.ogg', ambience, { q: 2 }],
    ['salute.ogg', salute, { q: 3 }], ['kneel.ogg', () => kneel(false), { q: 3 }], ['rise.ogg', () => kneel(true), { q: 3 }],
    ['door_open.ogg', () => door(true), { q: 3 }], ['door_close.ogg', () => door(false), { q: 3 }],
    ...[1, 2, 3, 4].map((i) => [`step_${i}.ogg`, () => formationStep(100 + i), { q: 3 }]),
    ...[1, 2, 3, 4].map((i) => [`clink_${i}.ogg`, () => clink(200 + i), { q: 3, mono: true }]),
  ];
  let total = 0;
  for (const [name, fn, opt] of jobs) { const size = writeOgg(path.join(dir, name), fn(), opt); total += size; log(`audio/${name} ${(size / 1024).toFixed(0)} KB`); }
  log(`audio total ${(total / 1024 / 1024).toFixed(2)} MB`);
}
