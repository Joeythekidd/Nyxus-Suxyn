const L = require('./load.js')(process.argv[2]);
const S = L.S, Art = L.Art;
const names = S.names();
let rows = [];
for (const n of names) {
  const r = S.resolve(n);
  const small = (r.drawn !== '' && S.hasSm(r.drawn)) ? 'SM:' + r.drawn : 'G:' + r.glyph;
  const disc  = (r.drawn !== '' && S.hasArt(r.drawn)) ? 'ART:' + r.drawn : 'G:' + r.glyph;
  rows.push([n, r.known, small, disc]);
}
console.log('names', names.length, 'unknown', rows.filter(x => !x[1]).map(x => x[0]).join(','));
const cnt = {};
for (const x of rows) { const k = x[2].split(':')[0] + '/' + x[3].split(':')[0]; cnt[k] = (cnt[k] || 0) + 1; }
console.log(JSON.stringify(cnt));
for (const x of rows) {
  const sm = x[2], dc = x[3];
  const same = (sm.startsWith('G:') && dc.startsWith('G:') && sm === dc) || (sm.startsWith('SM:') && dc.startsWith('ART:') && sm.slice(3) === dc.slice(4));
  if (!same) console.log('MIXED', x[0], '|', sm, '|', dc);
}
