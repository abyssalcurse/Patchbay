// Players for the five locks. Each looks at the lock and says what it presses: a direction that is tapped (hit) or held (hold),
// or the button for "do it" (ok). HUMAN reacts late, aims a little off and forgets; QUICK does not.
'use strict';
const HUMAN = { think: 3, tap: 0.3, jitter: 0.05, late: 0.03, lag: 0.25, look: 1, react: 0.45, beat: 0.4, err: 0.03 };
const QUICK = { think: 0, tap: 0.1, jitter: 0, late: 0, lag: 0, look: 0, react: 0.05, beat: 0.1, err: 0 };
const WAYS = [[0, -1], [0, 1], [-1, 0], [1, 0]];
const beside = (at, w, n) => { const c = (at - 1) % n + WAYS[w][0], r = Math.floor((at - 1) / n) + WAYS[w][1]; return c < 0 || c >= n || r < 0 || r >= n ? 0 : r * n + c + 1; };
const gauss = r => Math.sqrt(-2 * Math.log(r() + 1e-9)) * Math.cos(2 * Math.PI * r());
const PLAY = {
  // Turns back every tile that was turned, the nearest first.
  route(p, h) { const left = new Map(), n = p.get('n'); for (let i = 1; i <= n * n; i++) { const k = (4 - p.get('twist').get(i)) % 4; if (k) left.set(i, k); } let next = h.think;
    return t => { if (t < next) return {}; next = t + h.tap; const at = p.get('at');
      if (left.has(at)) { left.set(at, left.get(at) - 1); if (!left.get(at)) left.delete(at); return { ok: true }; }
      let best = 0, d = 99; for (const i of left.keys()) { const q = Math.abs((i - 1) % n - (at - 1) % n) + Math.abs(Math.floor((i - 1) / n) - Math.floor((at - 1) / n)); if (q < d) { d = q; best = i; } }
      if (!best) return {}; const dc = (best - 1) % n - (at - 1) % n, dr = Math.floor((best - 1) / n) - Math.floor((at - 1) / n); return { hit: dc > 0 ? 4 : dc < 0 ? 3 : dr > 0 ? 2 : 1 }; }; },
  // Picks the moment the bar will be in the middle of the gate.
  timing(p, h, r) { let plan = null, seen = 0, ready = 0;
    return t => { const n = p.get('row'), row = p.get('rows').get(n); if (!row) return {}; if (n !== seen) { seen = n; ready = t + Math.min(0.35, h.react); plan = null; } if (t < ready || p.get('stun') > 0) { plan = null; return {}; }
      const bar = x => { const k = x / row.get('pass') % 2; return k > 1 ? 2 - k : k; };
      if (plan === null) { for (let a = 0.25; a < 4; a += 0.01) if (Math.abs(bar(row.get('t') + a) - row.get('at') - row.get('drift') * Math.sin((p.get('age') + a) * 1.7)) < 0.012) { plan = t + a + gauss(r) * h.jitter + h.late; break; } return {}; }
      if (t >= plan) { plan = null; ready = t + 0.3; return { ok: true }; } return {}; }; },
  // The nearest key it can reach before the tracer, else it waits, and runs when the tracer is close.
  chase(p, h) { const log = []; let hold = 0;
    return t => { log.push([t, { hs: [...p.get('hunters').m.values()].map(x => x.get('at')), keys: [...p.get('keys').m.keys()] }]); while (log.length > 1 && log[1][0] <= t - h.lag) log.shift(); if (t < h.look) return {};
      const s = log[0][1], me = p.get('me').get('at'), open = (a, w) => p.get('open').get(a).get(w + 1) ? beside(a, w, 7) : 0, pace = [0.48, 0.38, 0.55][p.get('level') - 1];
      const H = s.hs.map(from => { const d = { [from]: 0 }, q = [from]; for (const a of q) for (let w = 0; w < 4; w++) { const b = open(a, w); if (b && d[b] === undefined) { d[b] = d[a] + 1; q.push(b); } } return d; });
      const goals = s.keys.length ? s.keys : [p.get('exit')], seen = { [me]: [0, 0] }; let way = 0;
      for (const q = [me], left = q; left.length && !way;) { const a = left.shift(); for (let w = 0; w < 4 && !way; w++) { const b = open(a, w); if (!b || seen[b]) continue; const k = seen[a][0] + 1; if (H.some(d => d[b] * pace <= (k + 1) * 0.15 + h.lag)) continue; seen[b] = [k, seen[a][1] || w + 1]; left.push(b); if (goals.includes(b)) way = seen[b][1]; } }
      if (!way && Math.min(...H.map(x => x[me])) * pace <= 0.8 + h.lag) { let best = -1; for (let w = 0; w < 4; w++) { const b = open(me, w), d = b ? Math.min(...H.map(x => x[b])) : -1; if (d > best) { best = d; way = w + 1; } } }
      const hit = way && way !== hold ? way : undefined; hold = way; return { hit, hold: way || undefined }; }; },
  echo(p, h, r) { let next = 0; return t => { if (p.get('show') !== undefined) { next = t + h.react; return {}; } if (t < next) return {}; next = t + h.beat; const w = p.get('song').get(p.get('at')); return { hit: r() < h.err ? w % 4 + 1 : w }; }; },
};
// Listens for a moment, goes to the longest bar, stays until it is sure, and moves on if the bar gets shorter than another. A person sees the bars a little wrong.
PLAY.crack = (p, h, r) => { let next = h.think ? 1.2 : 0, digit = 0, since = 0, sure = 0; const see = (i, t) => { const n = 1 / (1 + p.get('heard').get(i) ** 2); return 0.34 + (i === p.get('right') ? 0.36 * (1 - 0.6 * n) : 0) + p.get('lead').get(i) * n + Math.sin(p.get('age') * (4 + i % 4) + i * 2) * (0.02 + 0.08 * n) + (h.think ? gauss(r) * 0.025 : 0); };
  return t => { if (p.get('at') !== digit) { digit = p.get('at'); since = t; sure = 0; } if (t < next || t - since < 0.5) return {}; next = t + h.tap; let best = 0, top = 0, second = 0; for (let i = 1; i <= 10; i++) { if (p.get('out').get(i)) continue; const v = see(i, t); if (v > top) { second = top; top = v; best = i; } else if (v > second) second = v; }
    const at = p.get('pick'); if (at !== best) { sure = 0; const d = ((best - at) % 10 + 10) % 10; return { hit: d <= 5 ? 4 : 3 }; } if (top - second > (h.think ? 0.13 : 0.16)) sure++; else sure = 0; return sure >= 2 ? { ok: true } : {}; }; };
module.exports = { HUMAN, QUICK, WAYS, play: (p, habits, rnd) => PLAY[p.get('kind')](p, habits, rnd || (() => 0.5)) };
