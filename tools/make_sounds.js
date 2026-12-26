// Makes the radio exchanges in patchbay_sounds and writes their words and timing into patchbay.luau.
// Windows voices read the lines, then they are cut and coloured to sound like a police radio.
// Change the lines below and run:  node tools/make_sounds.js
// Only some of them, without touching the script:  node tools/make_sounds.js radio_check
'use strict';
const fs = require('fs'), os = require('os'), path = require('path'), { spawnSync } = require('child_process');
// Who is talking: voice, pitch, speed, and how clear their signal is. The dispatcher sits at a desk with a
// good microphone and speaks flat and fast, in short groups. The officers are on handhelds, on the move.
const WHO = {
  dispatch: { voice: 'Zira', pitch: '-8%', rate: '+22%', hiss: 0.012, band: [330, 3300], drive: 5, name: 'DISPATCH' },
  unit1: { voice: 'David', pitch: '-6%', rate: '+26%', hiss: 0.035, band: [520, 2500], drive: 9, name: 'UNIT 42' },
  unit2: { voice: 'David', pitch: '+16%', rate: '+32%', hiss: 0.045, band: [580, 2350], drive: 10, name: 'UNIT 47' },
};
// "/" is a short pause inside a line, as dispatchers leave between groups of information.
const CALLS = {
  police_1: [['dispatch', 'Forty-two, / forty-seven.'], ['unit1', 'Forty-two, go.'], ['dispatch', 'Subject on foot, your area. / Hold for questioning. / No weapons seen.'], ['unit1', 'Forty-two copies, / en route.'], ['unit2', 'Forty-seven, right behind him.']],
  police_2: [['dispatch', 'Any unit, / downtown, / for a pedestrian stop.'], ['unit2', 'Forty-seven, we can take that.'], ['dispatch', 'Forty-seven, / description is on your screen. / Forty-two to assist.'], ['unit1', 'Forty-two, assisting.']],
  police_3: [['dispatch', 'Forty-two, / priority.'], ['unit1', 'Go for forty-two.'], ['dispatch', 'Flagged subject, / confirmed location, / detain on contact.'], ['unit1', 'Copy, detain on contact. / Two minutes.'], ['dispatch', 'Copy, forty-two.']],
  custody_1: [['unit1', 'Forty-two, dispatch. / One in custody.'], ['dispatch', 'Copy, one in custody. / Transport is rolling.'], ['unit2', 'Forty-seven, holding here.']],
  custody_2: [['unit2', 'Dispatch, forty-seven. / Subject detained, / no injuries.'], ['dispatch', 'Forty-seven, copy. / Hold for transport.']],
  radio_check: [['dispatch', 'Radio check.']], // what you hear when you set the volume; without a number, so it is no call
  lost_1: [['unit2', 'Forty-seven, / negative contact.'], ['dispatch', 'Copy, no contact. / Forty-two, forty-seven, / back in service.'], ['unit1', 'Forty-two, copy.']],
};
const RATE = 22050, root = path.join(__dirname, '..'), out = path.join(root, 'patchbay_sounds'), tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'patchbay-voice-'));
const xml = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/'/g, "''").replace(/ \/ /g, " <break time=\"170ms\"/> ");
const only = process.argv[2], chosen = Object.entries(CALLS).filter(([n]) => !only || n.startsWith(only)); if (!chosen.length) { console.error('no such call: ' + only); process.exit(1); }
const jobs = chosen.flatMap(([n, ls]) => ls.map(([who, words], i) => ({ file: path.join(tmp, `${n}-${i}.wav`), w: WHO[who], words })));
const ps = ['Add-Type -AssemblyName System.Speech', '$s = New-Object System.Speech.Synthesis.SpeechSynthesizer',
  '$f = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(22050, [System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen, [System.Speech.AudioFormat.AudioChannel]::Mono)',
  ...jobs.flatMap(j => [`$s.SetOutputToWaveFile('${j.file}', $f)`, `$s.SpeakSsml('<speak version="1.0" xmlns="http://www.w3.org/2001/10/synthesis" xml:lang="en-US"><voice name="Microsoft ${j.w.voice} Desktop"><prosody pitch="${j.w.pitch}" rate="${j.w.rate}">${xml(j.words)}</prosody></voice></speak>')`]), '$s.Dispose()'].join('\n');
fs.writeFileSync(path.join(tmp, 'speak.ps1'), '\ufeff' + ps);
const r = spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', path.join(tmp, 'speak.ps1')], { encoding: 'utf8', timeout: 60000 });
if (r.status !== 0 || r.stderr) { console.error(r.stderr || r.error); process.exit(1); }
let seed = 7; const rnd = () => (seed = seed * 48271 % 2147483647) / 1073741823.5 - 1;
const noise = (ms, level, tone, amp) => Array.from({ length: Math.round(RATE * ms / 1000) }, (_, i) => (tone ? Math.sin(2 * Math.PI * tone * i / RATE) * amp : 0) + rnd() * level);
function voice(j) {
  const b = fs.readFileSync(j.file); let p = 12; while (b.toString('latin1', p, p + 4) !== 'data') p += 8 + b.readUInt32LE(p + 4);
  const end = Math.min(b.length, p + 8 + b.readUInt32LE(p + 4)); let v = []; for (let i = p + 8; i + 1 < end; i += 2) v.push(b.readInt16LE(i) / 32768);
  let a = v.findIndex(x => Math.abs(x) > 0.012), z = v.length - 1; while (z > 0 && Math.abs(v[z]) <= 0.012) z--; v = v.slice(Math.max(0, a - 250), z + 350);
  const k = f => 1 - Math.exp(-2 * Math.PI * f / RATE), kl = k(j.w.band[1]), kh = k(j.w.band[0]); let l1 = 0, l2 = 0, h1 = 0, h2 = 0;
  return v.map(x => { l1 += kl * (x - l1); l2 += kl * (l1 - l2); h1 += kh * (l2 - h1); const y = l2 - h1; h2 += kh * (y - h2); return Math.tanh((y - h2) * j.w.drive) * 0.6 + rnd() * j.w.hiss; });
}
const table = {}; fs.mkdirSync(out, { recursive: true }); if (!only) for (const f of fs.readdirSync(out)) if (/^(police|custody|lost|crew)_\d\.wav$/.test(f)) fs.unlinkSync(path.join(out, f));
let at = 0;
for (const [name, ls] of chosen) {
  const all = [], times = []; if (name.startsWith('police')) all.push(...noise(130, 0.01, 940, 0.22), ...noise(40, 0.01), ...noise(130, 0.01, 1240, 0.22), ...noise(180, 0.008)); // attention tones
  ls.forEach(([who, words], i) => { const j = jobs[at++]; all.push(...noise(45, 0.14)); times.push([+(all.length / RATE).toFixed(1), WHO[who].name, words.replace(/ \/ /g, ' ')]); all.push(...voice(j), ...noise(90, 0.17), ...noise(who === 'dispatch' ? 260 : 190 + i * 25, 0.006)); });
  const w = Buffer.alloc(44 + all.length * 2); w.write('RIFF', 0); w.writeUInt32LE(36 + all.length * 2, 4); w.write('WAVEfmt ', 8); w.writeUInt32LE(16, 16); w.writeUInt16LE(1, 20); w.writeUInt16LE(1, 22);
  w.writeUInt32LE(RATE, 24); w.writeUInt32LE(RATE * 2, 28); w.writeUInt16LE(2, 32); w.writeUInt16LE(16, 34); w.write('data', 36); w.writeUInt32LE(all.length * 2, 40);
  all.forEach((x, i) => w.writeInt16LE(Math.round(Math.max(-1, Math.min(1, x)) * 32767), 44 + i * 2)); fs.writeFileSync(path.join(out, name + '.wav'), w);
  if (/_\d$/.test(name)) table[name] = { length: +(all.length / RATE).toFixed(1), times }; console.log(name.padEnd(10), (all.length / RATE).toFixed(1) + ' s', Math.round(w.length / 1024) + ' KB', times.map(t => t[0] + ' ' + t[1]).join(', '));
}
fs.rmSync(tmp, { recursive: true }); if (only) process.exit(0);
const kinds = [...new Set(Object.keys(table).map(n => n.split('_')[0]))];
const lua = 'local RADIO = {\n' + kinds.map(k => `    ${k} = {\n` + Object.keys(table).filter(n => n.startsWith(k)).map(n => `        { file = "${n}", length = ${table[n].length}, lines = {\n` + table[n].times.map(t => `            { ${t[0]}, "${t[1]}: ${t[2]}" },\n`).join('') + '        } },\n').join('') + '    },\n').join('') + '}\n';
const tabs = t => t.replace(/^( {4})+/gm, m => '\t'.repeat(m.length / 4)); // the script is indented with tabs: VISE takes no more than 262,144 bytes
const modFile = path.join(root, 'patchbay.luau'), START = '-- RADIO LINES, written by tools/make_sounds.js\n', END = '-- END OF RADIO LINES\n';
let mod = fs.readFileSync(modFile, 'utf8').replace(/\r\n/g, '\n'); const a = mod.indexOf(START), z = mod.indexOf(END);
if (a >= 0 && z > a) { fs.writeFileSync(modFile, mod.slice(0, a) + START + tabs(lua) + mod.slice(z)); console.log('words and timing written into patchbay.luau'); } else console.log('patchbay.luau has no place for the words yet');
