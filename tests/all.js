// Runs both test suites in small parts, a few at a time and at low priority, and adds up the results.
// Usage: node tests/all.js <path to luau.exe> <VISE bundle folder> [folder of another copy of the mod]
'use strict';
const os = require('os'), path = require('path'), { spawn } = require('child_process');
const [exe, bundle, copy] = process.argv.slice(2), dir = copy ? path.join(copy, 'tests') : __dirname;
if (!exe || !bundle) { console.error('usage: node tests/all.js <path to luau.exe> <VISE bundle folder>'); process.exit(2); }
const NODE = 30, LUAU = copy ? 0 : 9, AT_ONCE = Math.max(2, os.cpus().length - 2), began = Date.now(), LIMIT = 240000;
const run = (name, file, args, part) => new Promise(done => {
  const p = spawn(process.execPath, [path.join(dir, file), ...args], { env: { ...process.env, PART: part } }); let out = '', late = false;
  try { os.setPriority(p.pid, 10); } catch {} // below normal: a game that is running comes first
  p.stdout.on('data', d => { out += d; }); p.stderr.on('data', d => { out += d; });
  const t = setTimeout(() => { late = true; p.kill(); }, LIMIT); p.on('close', code => { clearTimeout(t); done({ name, part, out, code, late, took: (Date.now() - began) / 1000 }); });
});
const todo = [...Array.from({ length: NODE }, (_, i) => () => run('Node', 'run.js', [bundle], `${i + 1}/${NODE}`)), ...Array.from({ length: LUAU }, (_, i) => () => run('Luau', 'real.js', [exe, bundle], `${i + 1}/${LUAU}`))].reverse();
const all_done = []; const worker = async () => { while (todo.length) all_done.push(await todo.shift()()); }; // the slow ones, on the real engine, go first
Promise.all(Array.from({ length: AT_ONCE }, worker)).then(() => {
  const all = all_done;
  let bad = false;
  for (const kind of ['Node', 'Luau']) {
    const mine = all.filter(r => r.name === kind); if (!mine.length) continue; let passed = 0, failed = 0, want = 0;
    for (const r of mine) { const m = r.out.match(/(\d+) passed, (\d+) failed(?:, part \d+ of \d+)?, (\d+) tests in all/); if (m) { passed += +m[1]; failed += +m[2]; want = +m[3]; } else { bad = true; console.log(`${kind} part ${r.part} ${r.late ? 'ran out of time' : 'broke off'}:\n` + r.out.slice(-600)); } for (const f of r.out.match(/^FAIL[^\n]*\n[^\n]*/gm) || []) console.log(kind + ' ' + f.slice(0, 460)); }
    if (failed || passed !== want) bad = true;
    console.log(`${kind}: ${passed} of ${want} passed, ${failed} failed, ${Math.max(...mine.map(r => r.took)).toFixed(0)} s`);
  }
  const peak = all.map(r => r.out.match(/one frame: (\d+)/)).filter(Boolean).map(m => +m[1]); if (peak.length) console.log('most pieces drawn in one frame:', Math.max(...peak), 'of 360');
  process.exit(bad ? 1 : 0);
});
