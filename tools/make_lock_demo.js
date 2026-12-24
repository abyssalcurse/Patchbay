// Puts the mod's own locks into a web page, to try them without the game.  node tools/make_lock_demo.js
// The page runs lib/patchbay_locks.luau itself, by way of the small Lua compiler in tests/lua.js.
'use strict';
const fs = require('fs'), path = require('path'), root = path.join(__dirname, '..');
const { compile } = require('../tests/lua.js');
const lua = fs.readFileSync(path.join(root, 'tests', 'lua.js'), 'utf8').replace("'use strict';", '').replace(/module\.exports = .*/, '');
const locks = compile(fs.readFileSync(path.join(root, 'lib', 'patchbay_locks.luau'), 'utf8'));
const dir = path.join(root, 'patchbay_sounds'), sounds = Object.fromEntries(fs.readdirSync(dir).filter(f => f.startsWith('lock_')).map(f => [f.slice(5, -4), fs.readFileSync(path.join(dir, f)).toString('base64')]));
const page = `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Patchbay locks</title>
<style>
:root{--hot:rgb(58,214,100);--ink:rgb(160,220,176);--back:rgb(2,9,5)}
*{box-sizing:border-box}body{margin:0;min-height:100vh;background:#050807;color:var(--ink);font:16px/1.5 Consolas,Menlo,monospace;display:flex;justify-content:center;padding:24px 16px}
main{display:grid;grid-template-columns:auto minmax(220px,300px);gap:32px;align-items:start}
canvas{display:block;width:min(429px,100vw - 32px);height:auto;border:1px solid #12301c}
h1{font-size:20px;color:var(--hot);margin:0 0 12px;font-weight:600}p{margin:0 0 16px}
.row{display:flex;flex-wrap:wrap;gap:8px;margin:0 0 16px}
button{font:inherit;color:var(--ink);background:#0b1a11;border:1px solid #1d4a2b;padding:8px 14px;cursor:pointer}
button[aria-pressed=true]{background:var(--hot);color:var(--back)}button:focus-visible{outline:2px solid var(--ink);outline-offset:2px}
@media(max-width:760px){main{grid-template-columns:1fr}}
</style></head><body><main>
<canvas id="c" width="858" height="1414" aria-label="The lock"></canvas>
<div><h1>Patchbay locks</h1><p>The same locks as in the mod. Pick one, or let them take turns as they do in the game.</p>
<div class="row" id="kinds"></div><div class="row" id="levels"></div>
<p>Keyboard: arrows, Enter, P to quit.<br>Controller: d-pad or left stick, A, B to quit.</p>
<p>After a lock, press Enter or A for the next one.</p><p id="tally"></p></div>
</main><script>
${lua}
const locks=R=>{${locks}};
const rnd=()=>Math.random(),M={};for(const k of['sin','cos','sqrt','floor','ceil','min','max','abs'])M[k]=(...a)=>[Math[k](...a)];M.random=(a,b)=>[a===undefined?rnd():a+Math.floor(rnd()*(b-a+1))];
const R=runtime({math:from(M),table:from({insert:(t,a,b)=>{if(b===undefined){t.set(t.len()+1,a);return[]}for(let k=t.len();k>=a;k--)t.set(k+1,t.get(k));t.set(a,b);return[]},remove:(t,i)=>{const n=t.len();if(!n)return[];i=i||n;const v=t.get(i);for(let k=i;k<n;k++)t.set(k,t.get(k+1));t.set(n,undefined);return[v]}}),
string:from({lower:v=>[v.toLowerCase()]}),pairs:t=>[[...t.m].map(x=>x)],ipairs:t=>[Array.from({length:t.len()},(_,i)=>[i+1,t.get(i+1)])],type:v=>[type(v)]});
const L=locks(R)[0],KINDS=['route','timing','chase','echo'],$=id=>document.getElementById(id);
const HOT=from([58,214,100]),INK=from([160,220,176]),BAD=from([255,72,66]),BACK=from([2,9,5]);
let kind='turns',level=1,bag=[],was='',p=null,count={played:0,opened:0,free:0};
const wav=${JSON.stringify(sounds)};let audio=null;const clips={};
const wake=async()=>{if(audio)return;audio=new AudioContext();for(const[n,b]of Object.entries(wav))clips[n]=await audio.decodeAudioData(Uint8Array.from(atob(b),c=>c.charCodeAt(0)).buffer)};
const sound=n=>{if(!audio||!clips[n])return;const s=audio.createBufferSource(),g=audio.createGain();g.gain.value=.6;s.buffer=clips[n];s.connect(g).connect(audio.destination);s.start()};
const deal=()=>{let k=kind;if(k==='turns'){if(!bag.length){bag=[...KINDS].sort(()=>rnd()-.5);if(bag.at(-1)===was)bag.unshift(bag.pop())}k=bag.pop()}was=k;R.reset();p=L.get('new')(k,level)[0];p.set('title','the lock');count.shown=false};
const buttons=(id,list,get,set)=>{for(const[v,t]of list){const b=document.createElement('button');b.textContent=t;b.onclick=()=>{set(v);wake();mark();deal();b.blur()};b.dataset.v=v;$(id).append(b)}const mark=()=>{for(const b of $(id).children)b.setAttribute('aria-pressed',String(get())===b.dataset.v)};mark()};
buttons('kinds',[['turns','taking turns'],...KINDS.map(k=>[k,k])],()=>kind,v=>kind=v);buttons('levels',[[1,'1-2 stars'],[2,'3 stars'],[3,'4-5 stars']],()=>level,v=>level=+v);
const down=new Set(),hits=new Set(),KEYS={ArrowUp:1,ArrowDown:2,ArrowLeft:3,ArrowRight:4,i:1,k:2,j:3,l:4,Enter:'ok',o:'ok',' ':'ok',p:'quit',Backspace:'quit'};
addEventListener('keydown',e=>{const k=KEYS[e.key.length===1?e.key.toLowerCase():e.key];if(!k||e.ctrlKey||e.metaKey||e.target.tagName==='BUTTON'&&k==='ok')return;e.preventDefault();wake();if(!e.repeat){hits.add(k);down.add(k)}});
addEventListener('keyup',e=>down.delete(KEYS[e.key.length===1?e.key.toLowerCase():e.key]));addEventListener('blur',()=>down.clear());
let held=new Set(),tilt=0,last=0,lastPad=false;
const pads=()=>{const g=[...navigator.getGamepads()].find(Boolean),now=new Set();if(g){for(const[b,k]of[[12,1],[13,2],[14,3],[15,4],[0,'ok'],[1,'quit']])if(g.buttons[b]&&g.buttons[b].pressed)now.add(k);const[x,y]=g.axes;if(Math.max(Math.abs(x),Math.abs(y))>(tilt?.4:.6)){tilt=Math.abs(x)>Math.abs(y)?x>0?4:3:y>0?2:1;now.add(tilt)}else tilt=0}for(const k of now)if(!held.has(k)){hits.add(k);wake()}held=now};
const x=$('c').getContext('2d'),K=2*1.3,fill=(c,a)=>x.fillStyle=\`rgba(\${c.get(1)},\${c.get(2)},\${c.get(3)},\${a===undefined?1:a})\`;
const rect=(a,b,w,h,c,al)=>{fill(c,al);x.fillRect(a*K,b*K,w*K,h*K);return[]},wide=(v,s)=>[String(v).length*s*.6];
const line1=(a,b,v,c,al,s)=>{fill(c,al);x.font=\`600 \${s*1.09*K}px Consolas,Menlo,monospace\`;x.textBaseline='top';x.fillText(v,a*K,(b-s*.12)*K);return[]};
const text=(a,b,v,c,al,s,w)=>{if(!w)return line1(a,b,v,c,al,s);let line='';for(const q of v.split(' ')){if((line+' '+q).length*s*.6>w){line1(a,b,line,c,al,s);b+=s*1.15;line=q}else line=line?line+' '+q:q}return line1(a,b,line,c,al,s)};
let then=performance.now();
const frame=now=>{const dt=Math.min(.1,(now-then)/1000);then=now;pads();R.reset();let hit;for(const k of[1,2,3,4])if(hits.has(k))hit=k;if(hit)last=hit;const on=k=>down.has(k)||held.has(k),hold=last&&on(last)?last:[1,2,3,4].find(on),ok=hits.has('ok'),quit=hits.has('quit');hits.clear();
 if(count.shown){if(ok)deal()}else{const out=L.get('step')(p,from({hit,hold,ok}),dt)[0];for(const n of p.get('sounds').m.values())sound(n);if(out||quit){count.played++;if(out==='won'){count.opened++;if(p.get('free'))count.free++}count.shown=true;$('tally').textContent=count.opened+' of '+count.played+' opened, '+count.free+' of them for free';if(!out)deal()}}
 x.fillStyle='rgb(2,9,5)';x.fillRect(0,0,858,1414);rect(0,0,330,26,HOT);text(12,7,'patchbay:~/'+p.get('kind')+'/level'+p.get('level')+'$',BACK,1,15);
 const pad=held.size>0||lastPad;if(held.size)lastPad=true;if(down.size)lastPad=false;const up=36;
 L.get('page')(p,from({hot:HOT,ink:INK,bad:BAD,back:BACK,wide,rect:(a,b,w,h,c,al)=>rect(a,b-up,w,h,c,al),text:(a,b,v,c,al,z,w)=>text(a,b-up,v,c,al,z,w)}),L.get('help')(p,pad,'A','B')[0]);
 if(count.shown)text(25,388,(pad?'A':'Enter')+': the next one',INK,1,15);
 requestAnimationFrame(frame)};
deal();requestAnimationFrame(frame);
</script></body></html>
`;
fs.writeFileSync(path.join(root, 'try_locks.html'), page); console.log('try_locks.html', Math.round(page.length / 1024) + ' KB');
