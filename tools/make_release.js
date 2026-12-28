// Builds what is uploaded, into release/: the mod as a zip that unzips onto a VISE folder, the drone model as a second zip, and the folder for GitHub.
//   node tools/make_release.js
// Stops if something is in there that must not be: files of the game or made from them, personal paths, or the drone as anything but its locked file, and
// what could make it anew.
'use strict';
const fs = require('fs'), path = require('path'), crypto = require('crypto'), { spawnSync } = require('child_process');
const root = path.join(__dirname, '..'), at = (...p) => path.join(root, ...p), out = at('release');
const version = fs.readFileSync(at('patchbay.luau'), 'utf8').match(/^-- PATCHBAY (\d+\.\d+\.\d+)/)[1];
fs.mkdirSync(out, { recursive: true });
const NOT = [/\.(glb|gltf|obj|fbx|blend|kite\.png)$/i, /viewer\.html$/, /patchbay_kite_\w+\.png$/, /tools[\\/](lock_drone|bake|gadgets|fit_model|game_files|make_drone|make_viewer|slim|unwrap|check_game_files|fit_spider|spider_viewer)\./, /[\\/]spider[\\/]/, /patchbay_spider_\w+\.(obj|png)$/i, /for_game|homemade/, /from_my_game/, /\.(zdr|ztyp|dgtex|rpf|log)$/i, /[\\/]build[\\/]test/, /__pycache__|\.pyc$/];
const copy = (from, to, but = []) => { const s = fs.statSync(from); if ([...NOT, ...but].some(r => r.test(from))) return; if (s.isDirectory()) { for (const n of fs.readdirSync(from)) copy(path.join(from, n), path.join(to, n), but); return; } fs.mkdirSync(path.dirname(to), { recursive: true }); fs.copyFileSync(from, to); };
const fresh = dir => { fs.rmSync(dir, { recursive: true, force: true }); fs.mkdirSync(dir, { recursive: true }); return (...p) => path.join(dir, ...p); };
const files = dir => fs.readdirSync(dir, { withFileTypes: true }).filter(e => e.name !== '.git').flatMap(e => e.isDirectory() ? files(path.join(dir, e.name)) : [path.join(dir, e.name)]);
const read = md => fs.readFileSync(at('publish', md), 'utf8').replace(/\r/g, '').replaceAll('VERSION', version); // VERSION: the one of this release
const plain = md => read(md).replace(/^<.*\n/gm, '').replace(/^portwatch-verify-.*\n/gm, '').replace(/^!\[.*\n\n?/gm, '').replace(/\n{3,}/g, '\n\n').replace(/\r?\n/g, '\r\n');

// ---- the mod
const mod = fresh(path.join(out, `Patchbay-${version}`));
copy(at('patchbay.luau'), mod('scripts', 'patchbay.luau'));
copy(at('lib'), mod('scripts', 'lib'));
copy(at('patchbay_sounds'), mod('scripts', 'patchbay_sounds'));
copy(at('panel', 'build', 'patchbay-panel.asi'), mod('plugins', 'patchbay-panel.asi'));
copy(at('setup'), mod());
// Names of their own, so that they do not land on VISE's.
for (const [from, to] of [['README.md', 'Patchbay README.txt'], ['CREDITS.md', 'Patchbay CREDITS.txt'], ['LICENSE', 'Patchbay LICENSE.txt'], ['CHANGELOG.md', 'Patchbay CHANGELOG.txt']]) fs.writeFileSync(mod(to), plain(from));
// How to install it on a page of its own, to be read in Notepad: no web markup, and the table as a list.
const notepad = md => 'PATCHBAY ' + version + ' - HOW TO INSTALL IT\r\n' + md.replace(/\r/g, '').replace(/^## Install\n/, '').replace(/^\|(---\|)+\n/gm, '').replace(/^\| What you see .*\n/gm, '')
	.replace(/^\| (.*?) \| (.*?) \|$/gm, '* $1\n    -> $2').replace(/\[([^\]]*)\]\((https?:[^)]*)\)/g, '$1 ($2)').replace(/^ *```\n/gm, '').replace(/\*\*/g, '').replace(/^### (.*)$/gm, (_, t) => t.toUpperCase() + '\n' + '-'.repeat(t.length))
	.replace(/^(.*)$/gm, l => /\|--|`--/.test(l) ? l : l.replace(/`/g, '')).replace(/\n/g, '\r\n');
fs.writeFileSync(mod('Patchbay INSTALL.txt'), notepad(plain('README.md').match(/## Install\r\n[\s\S]*?(?=## Controls)/)[0]));

// ---- the drone model
const kite = fresh(path.join(out, `Patchbay-Drone-models-${version}`));
copy(at('drone', 'convert'), kite('drone', 'convert'));
if (!fs.existsSync(kite('drone', 'convert', 'drone.kite'))) { console.error('STOPPED: no drone.kite, run tools/lock_drone.py first'); process.exit(1); }
copy(at('publish', 'KITE README.md'), kite('README.md'));
copy(at('drone', 'model.jpg'), kite('drone.jpg'));
fs.mkdirSync(kite('drone', 'convert', 'from_my_game'), { recursive: true });
fs.writeFileSync(kite('drone', 'convert', 'from_my_game', 'PUT THE TWO FILES HERE.txt'), 'The two files from your own copy of the game go here. README.md says which, and how to get them.\r\nDo not share them, nor what is made from them.\r\n');

// ---- GitHub
// Its history (.git) stays when the rest is made anew.
fs.mkdirSync(path.join(out, 'github'), { recursive: true });
for (const n of fs.readdirSync(path.join(out, 'github'))) if (n !== '.git') fs.rmSync(path.join(out, 'github', n), { recursive: true, force: true });
const git = (...p) => path.join(out, 'github', ...p);
for (const n of ['patchbay.luau', 'lib', 'patchbay_sounds', 'setup', 'tests', 'tools']) copy(at(n), git(n), [/tests[\\/]convert\.py$/]);
copy(at('panel'), git('panel'), [/panel[\\/]build[\\/]/]);
for (const n of ['README.md', 'CREDITS.md', 'LICENSE', 'CHANGELOG.md', 'DEVELOPING.md']) fs.writeFileSync(git(n), read(n));
copy(at('publish'), git('publish'), [/publish[\\/](UPLOAD|KITE)/]);
copy(at('publish', 'images'), git('images'));
fs.writeFileSync(git('.gitignore'), 'release/\npanel/build/\ndrone/\n*.kite\n*.glb\n*.obj\n*.zdr\n*.ztyp\n*.dgtex\nnode_modules/\n');

// ---- nothing that must not be there
const me = require('os').userInfo().username.toLowerCase(), bad = [];
for (const dir of [mod(), kite(), git()]) for (const f of files(dir)) {
  const name = path.relative(out, f); if (NOT.some(r => r.test(name)) && !/PUT THE TWO FILES HERE/.test(name)) bad.push(name + ': must not be shared');
  if (/convert[\\/]python[\\/]/.test(name) || /\.(png|jpg|glb|wav|obj)$/i.test(name)) continue;
  const text = fs.readFileSync(f, 'latin1').toLowerCase();
  if (text.includes('users\\' + me) || text.includes('users/' + me)) bad.push(name + ': a path of this PC');
}
if (bad.length) { console.error('STOPPED:\n' + bad.join('\n')); process.exit(1); }

// ---- zips
const sums = [];
for (const n of [`Patchbay-${version}`, `Patchbay-Drone-models-${version}`]) {
  const zip = path.join(out, n + '.zip'); fs.rmSync(zip, { force: true });
  const r = spawnSync(path.join(process.env.SystemRoot || 'C:\\Windows', 'System32', 'tar.exe'), ['-a', '-c', '-f', zip, '-C', path.join(out, n), ...fs.readdirSync(path.join(out, n))], { encoding: 'utf8' });
  if (r.status !== 0) { console.error(r.stderr || r.error); process.exit(1); }
  sums.push(crypto.createHash('sha256').update(fs.readFileSync(zip)).digest('hex') + '  ' + n + '.zip');
  console.log(n + '.zip', (fs.statSync(zip).size / 1048576).toFixed(1) + ' MB,', files(path.join(out, n)).length, 'files');
}
// The mod also stays there as it is in the zip, ready for its own setup; the drone, and older ones that this script left, go.
for (const n of fs.readdirSync(out)) if (/^Patchbay-(Kite-model-|Drone-models-)?\d+\.\d+\.\d+$/.test(n) && n !== `Patchbay-${version}`) fs.rmSync(path.join(out, n), { recursive: true, force: true });
fs.writeFileSync(path.join(out, 'UPLOAD TEXTS.md'), fs.readFileSync(at('publish', 'UPLOAD TEXTS.md'), 'utf8').replaceAll('VERSION', version));
fs.writeFileSync(path.join(out, 'SHA256.txt'), sums.join('\n') + '\n');
const g = files(git()); console.log('github', (g.reduce((n, f) => n + fs.statSync(f).size, 0) / 1048576).toFixed(1) + ' MB,', g.length, 'files, the largest', (Math.max(...g.map(f => fs.statSync(f).size)) / 1048576).toFixed(1) + ' MB');
