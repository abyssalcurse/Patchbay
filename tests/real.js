// Runs the mod on the real Luau engine with VISE's own drawing library, read from your VISE folder.
// Usage: node tests/real.js <path to luau.exe> <VISE bundle folder>
'use strict';
const fs = require('fs'), os = require('os'), path = require('path'), { spawnSync } = require('child_process');
const [exe, bundle] = process.argv.slice(2);
if (!exe || !bundle) { console.error('usage: node tests/real.js <path to luau.exe> <VISE bundle folder>'); process.exit(2); }
const lib = n => fs.readFileSync(path.join(bundle, 'scripts/lib', n + '.luau'), 'utf8').replace(/^export type/gm, 'type');
const mod = fs.readFileSync(path.join(__dirname, '..', 'patchbay.luau'), 'utf8'), own = n => fs.readFileSync(path.join(__dirname, '..', 'lib', n + '.luau'), 'utf8');
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'patchbay-')), file = path.join(dir, 'run.luau');
const [part, parts] = (process.env.PART || '1/1').split('/').map(Number);
fs.writeFileSync(file, `local PART, PARTS = ${part}, ${parts}\nlocal function load_font() ${lib('ui_kit_font')}\nend\nlocal function load_draw(vise, require) ${lib('ui_kit_draw')}\nend\n`
  + `local function load_nav(vise, require) ${lib('world_nav')}\nend\nlocal function load_npc(vise, require) ${lib('npc_director')}\nend\n`
  + `local function load_locks() ${own('patchbay_locks')}\nend\nlocal function load_letters(vise) ${own('patchbay_font')}\nend\nlocal function load_kite(vise) ${own('patchbay_kite')}\nend\nlocal function load_atms(vise) ${own('patchbay_atms')}\nend\nlocal function load_safes(vise) ${own('patchbay_safes')}\nend\nlocal function load_cams(vise, require) ${own('patchbay_cams')}\nend\nlocal function load_pads(vise) ${own('patchbay_pads')}\nend\nlocal function load_app(vise) ${own('patchbay_app')}\nend\nlocal function load_look(vise, require) ${lib('ui_kit_look')}\nend\nlocal function load_parts(vise, require) ${lib('ui_kit_parts')}\nend\nlocal function load_keys(vise, require) ${own('patchbay_keys')}\nend\nlocal function load_people(vise) ${own('patchbay_people')}\nend\nlocal function load_tags(vise) ${own('patchbay_tags')}\nend\nlocal function load_custody() ${own('patchbay_custody')}\nend\nlocal function load_crawler(vise, require) ${own('patchbay_crawler')}\nend\nlocal function load_spider() ${own('patchbay_spider')}\nend\nlocal function load_jammer(vise, require) ${own('patchbay_jammer')}\nend\nlocal function load_glow(vise) ${own('patchbay_screen')}\nend\nlocal function load_mod(vise, require) ${mod}\nreturn S, save, lock end\n` + fs.readFileSync(path.join(__dirname, 'city.luau'), 'utf8'));
const r = spawnSync(exe, [file], { stdio: 'inherit', timeout: 230000 });
fs.rmSync(dir, { recursive: true }); process.exit(r.status === 0 ? 0 : 1);
