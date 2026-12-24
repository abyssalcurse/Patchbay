// Small compiler from the plain-Lua part of Luau to JavaScript, for tests only.
// Undefined globals, nil indexing and arithmetic on nil raise errors, as in Luau.
'use strict';
const KW = new Set('and break do else elseif end false for function if in local nil not or repeat return then true until while'.split(' '));
class Table { constructor() { this.m = new Map(); } get(k) { return this.m.get(k); }
  set(k, v) { if (k === undefined) throw Error('table index is nil'); v === undefined ? this.m.delete(k) : this.m.set(k, v); }
  len() { let n = 0; while (this.m.has(n + 1)) n++; return n; } }
function lex(src) {
  const out = []; let i = 0, line = 1;
  const re = /(--[^\n]*)|(\s+)|([A-Za-z_]\w*)|(0x[0-9A-Fa-f]+|\d+\.?\d*)|("(?:[^"\\\n]|\\.)*")|(\.\.\.|\.\.|==|~=|<=|>=|[-+*\/%<>=(){}\[\],;.:#])/y;
  while (i < src.length) {
    re.lastIndex = i; const m = re.exec(src);
    if (!m) throw Error(`line ${line}: unexpected ${JSON.stringify(src[i])}`);
    i = re.lastIndex;
    if (m[3]) out.push({ t: KW.has(m[3]) ? 'kw' : 'id', v: m[3], line });
    else if (m[4]) out.push({ t: 'num', v: String(Number(m[4])), line });
    else if (m[5]) out.push({ t: 'str', v: m[5], line });
    else if (m[6]) out.push({ t: 'op', v: m[6], line });
    line += (m[0].match(/\n/g) || []).length;
  }
  out.push({ t: 'eof', v: '<eof>', line }); return out;
}
function compile(src) {
  const T = lex(src); let p = 0, uid = 0, scope = null;
  const is = v => T[p].v === v && T[p].t !== 'str';
  const take = v => is(v) ? (p++, true) : false;
  const need = v => { if (!take(v)) throw Error(`line ${T[p].line}: expected '${v}' near '${T[p].v}'`); };
  const name = () => { if (T[p].t !== 'id') throw Error(`line ${T[p].line}: expected a name near '${T[p].v}'`); return T[p++].v; };
  const declare = n => (scope.v[n] = `${n}$${++uid}`);
  const find = n => { for (let s = scope; s; s = s.up) if (Object.hasOwn(s.v, n)) return s.v[n]; return null; };
  const inner = fn => { scope = { v: {}, up: scope }; const r = fn(); scope = scope.up; return r; };
  const PREC = { or: 1, and: 2, '<': 3, '>': 3, '<=': 3, '>=': 3, '==': 3, '~=': 3, '..': 4, '+': 5, '-': 5, '*': 6, '/': 6, '%': 6 };
  const one = e => e.multi ? `(${e.js})[0]` : e.js;
  const list = es => '[' + es.map((e, i) => e.multi && i === es.length - 1 ? '...' + e.js : one(e)).join(',') + ']';
  function exprs() { const r = [expr(0)]; while (take(',')) r.push(expr(0)); return r; }
  function body() {
    return inner(() => { need('('); const ps = []; let rest = '';
      while (!is(')')) { if (take('...')) { rest = '...va'; break; } ps.push(declare(name())); if (!take(',')) break; }
      need(')'); const b = block(); need('end'); return `(function(${[...ps, rest].filter(Boolean).join(',')}){${b};return []})`; });
  }
  function primary() {
    const k = T[p], L = k.line; let e;
    if (take('(')) { e = { js: `(${one(expr(0))})` }; need(')'); }
    else { const n = name(), v = find(n); e = { js: v || `R.global(${JSON.stringify(n)},${L})`, v }; }
    for (;;) {
      const l = T[p].line;
      if (take('.')) { const n = name(); e = { o: one(e), k: JSON.stringify(n), l }; e.js = `R.index(${e.o},${e.k},${l})`; }
      else if (take('[')) { const i = one(expr(0)); need(']'); e = { o: one(e), k: i, l }; e.js = `R.index(${e.o},${i},${l})`; }
      else if (is('(') ) { p++; const a = is(')') ? [] : exprs(); need(')'); e = { js: `R.call(${one(e)},${list(a)},${l})`, multi: true, call: true }; }
      else return e;
    }
  }
  function simple() {
    const k = T[p];
    if (k.t === 'num' || k.t === 'str') { p++; return { js: k.v }; }
    if (take('nil')) return { js: 'undefined' };
    if (take('true')) return { js: 'true' };
    if (take('false')) return { js: 'false' };
    if (take('...')) return { js: 'va', multi: true };
    if (take('function')) return { js: body() };
    if (take('not')) return { js: `!R.truthy(${one(expr(7))})` };
    if (take('-')) return { js: `R.arith('-',0,${one(expr(7))},${k.line})` };
    if (take('#')) return { js: `R.len(${one(expr(7))},${k.line})` };
    if (take('{')) {
      const items = []; let multi = null;
      while (!is('}')) {
        multi = null;
        if (T[p].t === 'id' && T[p + 1].v === '=' ) { const n = name(); p++; items.push(`[1,${JSON.stringify(n)},${one(expr(0))}]`); }
        else if (take('[')) { const i = one(expr(0)); need(']'); need('='); items.push(`[1,${i},${one(expr(0))}]`); }
        else { const e = expr(0); items.push(`[0,${one(e)}]`); if (e.multi) multi = e.js; }
        if (!take(',') && !take(';')) break;
      }
      need('}'); if (multi) items.pop();
      return { js: `R.table([${items.join(',')}],${multi || '[]'})` };
    }
    return primary();
  }
  function expr(min) {
    let a = simple();
    for (;;) {
      const o = T[p]; const q = o.t === 'str' ? 0 : PREC[o.v];
      if (!q || q <= min) return a;
      p++; const b = expr(o.v === '..' ? q - 1 : q), x = one(a), y = one(b);
      if (o.v === 'and') a = { js: `R.and(${x},()=>${y})` };
      else if (o.v === 'or') a = { js: `R.or(${x},()=>${y})` };
      else if (o.v === '==') a = { js: `(${x}===${y})` };
      else if (o.v === '~=') a = { js: `(${x}!==${y})` };
      else a = { js: `R.arith('${o.v}',${x},${y},${o.line})` };
    }
  }
  function block() { return inner(() => { let s = ''; while (!['end', 'else', 'elseif', 'until', '<eof>'].some(is)) s += stat() + ';\n'; return s; }); }
  function stat() {
    if (take(';')) return '';
    if (take('break')) return 'break';
    if (take('return')) { const e = ['end', 'else', 'elseif', 'until', '<eof>', ';'].some(is) ? [] : exprs(); return `return ${list(e)}`; }
    if (take('do')) { const b = block(); need('end'); return `{${b}}`; }
    if (take('while')) { const c = one(expr(0)); need('do'); const b = block(); need('end'); return `while(R.truthy(${c})){R.step();${b}}`; }
    if (take('repeat')) return inner(() => { let b = ''; while (!is('until')) b += stat() + ';\n'; need('until'); return `while(true){R.step();${b}if(R.truthy(${one(expr(0))}))break;}`; });
    if (take('if')) {
      let s = `if(R.truthy(${one(expr(0))}))`; need('then'); s += `{${block()}}`;
      for (;;) { if (take('elseif')) { s += `else if(R.truthy(${one(expr(0))}))`; need('then'); s += `{${block()}}`; }
        else if (take('else')) { s += `else{${block()}}`; need('end'); return s; } else { need('end'); return s; } }
    }
    if (take('for')) {
      const ns = [name()];
      if (take('=')) { const e = exprs().map(one); need('do'); return inner(() => { const v = declare(ns[0]); const b = block(); need('end');
        return `for(const ${v} of R.range(${e.join(',')})){${b}}`; }); }
      while (take(',')) ns.push(name()); need('in'); const e = exprs(); need('do');
      return inner(() => { const vs = ns.map(declare); const b = block(); need('end'); return `for(let [${vs.join(',')}] of R.iter(${list(e)})){${b}}`; });
    }
    if (take('local')) {
      if (take('function')) { const v = declare(name()); return `let ${v}=${body()}`; }
      const ns = [name()]; while (take(',')) ns.push(name());
      const e = take('=') ? list(exprs()) : '[]'; return `let [${ns.map(declare).join(',')}]=${e}`;
    }
    const L = T[p].line, e = primary();
    if (e.call) { if (!is('=')) return e.js; }
    const targets = [e]; while (take(',')) targets.push(primary());
    need('='); const v = list(exprs());
    return `{const t=${v};` + targets.map((x, i) => { if (x.v) return `${x.js}=t[${i}]`; if (!x.k) throw Error(`line ${L}: assignment to a global`); return `R.setindex(${x.o},${x.k},t[${i}],${x.l})`; }).join(';') + '}';
  }
  const out = block(); if (!is('<eof>')) throw Error(`line ${T[p].line}: unexpected '${T[p].v}'`); return out;
}
const type = v => v === undefined ? 'nil' : v instanceof Table ? 'table' : v && v.buf ? 'buffer' : typeof v;
function runtime(globals) {
  let steps = 0; const bad = (l, m) => { throw Error(`line ${l}: ${m}`); };
  const R = {
    step() { if (++steps > 5e6) throw Error('loop never ended'); }, reset() { steps = 0; },
    truthy: v => v !== undefined && v !== false,
    and: (a, f) => R.truthy(a) ? f() : a, or: (a, f) => R.truthy(a) ? a : f(),
    global(n, l) { return n in globals ? globals[n] : bad(l, `unknown global '${n}'`); },
    index(o, k, l) { if (o instanceof Table) return o.get(k); return bad(l, `attempt to index ${type(o)} with '${k}'`); },
    setindex(o, k, v, l) { o instanceof Table ? o.set(k, v) : bad(l, `attempt to set '${k}' on ${type(o)}`); },
    call(f, a, l) { return typeof f === 'function' ? (f(...a) || []) : bad(l, `attempt to call a ${type(f)} value`); },
    len(v, l) { return v instanceof Table ? v.len() : typeof v === 'string' ? v.length : bad(l, `length of ${type(v)}`); },
    arith(op, a, b, l) {
      if (op === '..') return ['string', 'number'].includes(type(a)) && ['string', 'number'].includes(type(b)) ? `${a}${b}` : bad(l, `concat ${type(a)} with ${type(b)}`);
      if (type(a) !== type(b) || !(type(a) === 'number' || ('<>=<=>='.includes(op) && type(a) === 'string'))) bad(l, `${type(a)} ${op} ${type(b)}`);
      switch (op) { case '+': return a + b; case '-': return a - b; case '*': return a * b; case '/': return a / b; case '%': return a - Math.floor(a / b) * b;
        case '<': return a < b; case '>': return a > b; case '<=': return a <= b; case '>=': return a >= b; }
    },
    table(items, rest) { const t = new Table(); let n = 0; for (const i of items) i[0] ? t.set(i[1], i[2]) : t.set(++n, i[1]); for (const v of rest) t.set(++n, v); return t; },
    *range(a, b, s = 1) { for (let i = a; s > 0 ? i <= b : i >= b; i += s) yield i; },
    *iter([kind]) { yield* kind; },
  };
  return R;
}
const from = o => { if (Array.isArray(o)) { const t = new Table(); o.forEach((v, i) => t.set(i + 1, from(v))); return t; }
  if (o && Object.getPrototypeOf(o) === Object.prototype && !o.buf) { const t = new Table(); for (const k in o) t.set(k, from(o[k])); return t; } return o; };
module.exports = { compile, runtime, Table, type, from };
