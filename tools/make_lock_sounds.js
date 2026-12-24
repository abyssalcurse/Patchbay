// Makes the short sounds of the locks and the app in patchbay_sounds, from nothing but sums.  node tools/make_lock_sounds.js
'use strict';
const fs = require('fs'), path = require('path');
const RATE = 22050, out = path.join(__dirname, '..', 'patchbay_sounds');
let seed = 11; const rnd = () => (seed = seed * 48271 % 2147483647) / 1073741823.5 - 1;
// An old terminal's voice: a rounded square wave that dies away. bend: how much the pitch moves on the way.
const tone = (hz, ms, { loud = 0.5, fade = 5, bend = 0, dirt = 0 } = {}) => { const n = Math.round(RATE * ms / 1000); let ph = 0;
  return Array.from({ length: n }, (_, i) => { const t = i / n; ph += hz * (1 + bend * t) / RATE; const s = Math.sin(2 * Math.PI * ph);
    return Math.tanh(s * 2.4) * 0.8 * loud * Math.exp(-fade * t) * Math.min(1, i / 40) * Math.min(1, (n - i) / 60) + rnd() * dirt * Math.exp(-fade * t); }); };
const join = (...parts) => parts.flat();
const SCALE = [523.25, 587.33, 659.25, 783.99, 880, 1046.5]; // five notes that go together in any order, and the first an octave up
const sounds = {
  turn: join(tone(190, 14, { loud: 0.5, fade: 4, dirt: 0.25 }), tone(120, 30, { loud: 0.35, fade: 6, dirt: 0.08 })),
  beep: tone(1318, 70, { loud: 0.3, fade: 3 }),
  bad: tone(150, 260, { loud: 0.6, fade: 2.5, bend: -0.35, dirt: 0.06 }),
  won: join(...[0, 2, 3].map(i => tone(SCALE[i], 85, { loud: 0.5, fade: 2 })), tone(SCALE[5], 360, { loud: 0.55, fade: 4 })),
  lost: join(tone(392, 130, { loud: 0.5, fade: 2 }), tone(311, 130, { loud: 0.5, fade: 2 }), tone(196, 420, { loud: 0.55, fade: 3.5, bend: -0.12 })),
  ...Object.fromEntries(SCALE.map((hz, i) => ['note_' + (i + 1), tone(hz, 170, { loud: 0.5, fade: 5 })])),
  // The app: one step, another page, a hack that goes out and spreads, a press that does nothing, a switch.
  app_move: tone(1560, 22, { loud: 0.32, fade: 5, dirt: 0.03 }),
  app_page: join(tone(880, 26, { loud: 0.3, fade: 4 }), tone(1318, 44, { loud: 0.3, fade: 4 })),
  app_run: join(tone(330, 150, { loud: 0.42, fade: 0.6, bend: 1.4, dirt: 0.05 }), tone(1046, 420, { loud: 0.4, fade: 5, bend: -0.05 })),
  app_no: join(tone(196, 60, { loud: 0.45, fade: 3 }), tone(0, 20), tone(165, 90, { loud: 0.45, fade: 3 })),
  app_on: join(tone(660, 24, { loud: 0.3, fade: 4 }), tone(990, 50, { loud: 0.32, fade: 4 })),
  app_off: join(tone(990, 24, { loud: 0.3, fade: 4 }), tone(600, 50, { loud: 0.32, fade: 4 })),
};
fs.mkdirSync(out, { recursive: true });
for (const [name, all] of Object.entries(sounds)) {
  const w = Buffer.alloc(44 + all.length * 2); w.write('RIFF', 0); w.writeUInt32LE(36 + all.length * 2, 4); w.write('WAVEfmt ', 8); w.writeUInt32LE(16, 16); w.writeUInt16LE(1, 20); w.writeUInt16LE(1, 22);
  w.writeUInt32LE(RATE, 24); w.writeUInt32LE(RATE * 2, 28); w.writeUInt16LE(2, 32); w.writeUInt16LE(16, 34); w.write('data', 36); w.writeUInt32LE(all.length * 2, 40);
  all.forEach((x, i) => w.writeInt16LE(Math.round(Math.max(-1, Math.min(1, x)) * 32767), 44 + i * 2)); fs.writeFileSync(path.join(out, (name.startsWith('app_') ? '' : 'lock_') + name + '.wav'), w);
  console.log(name.padEnd(8), (all.length / RATE * 1000).toFixed(0).padStart(4) + ' ms', 'loudest', Math.max(...all.map(Math.abs)).toFixed(2));
}
