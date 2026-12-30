// Applies a list of exact replacements to files in the test copy. Every "from" must fit exactly once.
// usage: node ed.cjs <edits.cjs>   where edits.cjs exports { 'path': [[from, to], ...] } ; from === null appends
const fs = require('fs'), path = require('path');
const C = 'C:/Users/SHREE/AppData/Local/Temp/claude/s/286999642179/scratchpad/copy';
const edits = require(path.resolve(process.argv[2]));
const out = {};
for (const [file, list] of Object.entries(edits)) {
  const p = path.join(C, file);
  let t = fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
  const crlf = t.includes('\r\n'); if (crlf) t = t.replace(/\r\n/g, '\n');
  for (const [from, to] of list) {
    if (from === null) { t += to; continue; }
    const n = t.split(from).length - 1;
    if (n !== 1) { console.error(`${file}: fits ${n} times:\n${from.slice(0, 200)}`); process.exit(1); }
    t = t.replace(from, () => to);
  }
  out[p] = crlf ? t.replace(/\n/g, '\r\n') : t;
}
for (const [p, t] of Object.entries(out)) { fs.mkdirSync(path.dirname(p), { recursive: true }); fs.writeFileSync(p, t); }
console.log('changed', Object.keys(out).length, 'files');
