// A pretend place made of blocks for the spider to climb in: tests/run.js and tools/spider_viewer.js.
'use strict';
// blocks: [x0, y0, z0, x1, y1, z1]. The first one a ray meets, and which way that side of it faces, as lib/patchbay_spider.luau asks for it.
const probe = blocks => { const f = (x, y, z, dx, dy, dz, far) => { f.asked = (f.asked || 0) + 1; if (Math.abs(Math.hypot(dx, dy, dz) - 1) > 1e-6) throw Error('a direction of length ' + Math.hypot(dx, dy, dz)); const o = [x, y, z], d = [dx, dy, dz]; let best = far, face = null;
  for (const b of blocks) { let a = -Infinity, e = Infinity, side = -1; for (let k = 0; k < 3; k++) { if (Math.abs(d[k]) < 1e-12) { if (o[k] <= b[k] || o[k] >= b[k + 3]) { a = Infinity; break; } continue; } let p = (b[k] - o[k]) / d[k], q = (b[k + 3] - o[k]) / d[k]; if (p > q) [p, q] = [q, p]; if (p > a) { a = p; side = k; } e = Math.min(e, q); } if (a > e || a < 0 || a >= best) continue; /* from inside a block nothing is seen of it, as in the game */ best = a; face = [0, 1, 2].map(k => k === side ? -Math.sign(d[k]) : 0); }
  return face ? [x + dx * best, y + dy * best, z + dz * best, ...face] : []; }; return f; };
const inside = (blocks, p) => blocks.reduce((m, b) => Math.max(m, Math.min(...[0, 1, 2].flatMap(k => [p[k] - b[k], b[k + 3] - p[k]]))), -1); // how deep a point is in one, less than 0: how far it is outside, about
// A room of 3 x 3 m, 1.2 m high, open to the sides, with a crate in the middle.
const ROOM = [[-9, -9, -1, 9, 9, 0], [-9, 1.5, -1, 9, 3, 3], [-9, -3, -1, 9, -1.5, 3], [-9, -3, 1.2, 9, 3, 3]], CRATE = [-0.5, -0.25, 0, 0.5, 0.3, 0.3];
module.exports = { probe, inside, ROOM, CRATE };
