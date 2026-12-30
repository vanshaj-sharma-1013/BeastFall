// node sync.cjs pull   project -> test copy (files I have not touched)
// node sync.cjs diff   what I changed in the copy
// node sync.cjs push   test copy -> project, only where the project still has what I started from
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const P = 'd:/New folder/New folder (4)/New folder (4)/New folder/New folder/New folder/New folder/New folder/New folder/New folder (3)/New folder/beastfall-first-hunt';
const S = 'C:/Users/SHREE/AppData/Local/Temp/claude/s/286999642179/scratchpad';
const C = S + '/copy', BASE = S + '/base.json';
const SKIP = new Set(['.git', '.godot', 'node_modules', '.netlify', '.wrangler', 'exports', '__pycache__']);
const hash = f => crypto.createHash('sha1').update(fs.readFileSync(f)).digest('hex');
function list(root, dir = '', out = {}) {
  for (const e of fs.readdirSync(path.join(root, dir), { withFileTypes: true })) {
    const rel = dir ? dir + '/' + e.name : e.name;
    if (SKIP.has(e.name) || e.name === '.env' || e.name.endsWith('.ply') || e.name.endsWith('.uid') && false) continue;
    if (e.isDirectory()) list(root, rel, out);
    else out[rel] = true;
  }
  return out;
}
const mode = process.argv[2];
const base = fs.existsSync(BASE) ? JSON.parse(fs.readFileSync(BASE)) : {};
const inP = list(P), inC = list(C);
const all = [...new Set([...Object.keys(inP), ...Object.keys(inC)])].sort();
const get = (root, has, f) => has[f] ? hash(path.join(root, f)) : null;
const put = (from, to, f) => { fs.mkdirSync(path.dirname(path.join(to, f)), { recursive: true }); fs.copyFileSync(path.join(from, f), path.join(to, f)); };
let n = 0;
for (const f of all) {
  const p = get(P, inP, f), c = get(C, inC, f), b = base[f] ?? null;
  if (p === c) { if (p) base[f] = p; continue; }
  const mine = c !== b, theirs = p !== b;
  if (mode === 'pull') {
    if (process.argv[3] === 'first') { if (p) { put(P, C, f); base[f] = p; n++; } continue; }
    if (theirs && !mine) { if (p) { put(P, C, f); base[f] = p; console.log('pulled', f); } else { fs.unlinkSync(path.join(C, f)); delete base[f]; console.log('gone', f); } }
    else if (theirs && mine) console.log('BOTH CHANGED', f);
  } else if (mine) {
    if (f.endsWith('.import') && inP[f] && !process.argv.includes('--imports')) continue; // Godot rewrites these by itself.
    if (theirs) { console.log('BOTH CHANGED', f); continue; }
    if (mode === 'diff') { console.log(c ? (b ? 'changed ' : 'new     ') : 'deleted ', f); continue; }
    if (mode === 'push') {
      if (c) { put(C, P, f); base[f] = c; console.log('installed', f); }
      else { console.log('NOT deleting by itself:', f); }
    }
  }
}
if (mode !== 'diff') fs.writeFileSync(BASE, JSON.stringify(base));
if (n) console.log('first pull:', n, 'files');
