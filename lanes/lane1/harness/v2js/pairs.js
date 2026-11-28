const L = require('./load.js')(process.argv[2]);
const Art = L.Art;
function geom(s) {
  // strip the outer transform group(s), stroke widths and colours: keep only element tags + geometry attributes
  return String(s).replace(/<g transform="[^"]*">/g, '<g>').replace(/stroke-width="[^"]*"/g, '').replace(/(fill|stroke)="[^"]*"/g, '')
    .replace(/stroke-(linecap|linejoin)="[^"]*"/g, '').replace(/opacity="[^"]*"/g, '').replace(/\s+/g, ' ').replace(/ \/>/g, '/>').replace(/<g>/g,'').replace(/<\/g>/g,'').trim();
}
const keys = Object.keys(Art.SM).filter(k => Art.ART[k] !== undefined);
let same = 0, diff = [];
for (const k of keys) { if (geom(Art.SM[k]) === geom(Art.ART[k])) same++; else diff.push(k); }
console.log('pairs', keys.length, 'same geometry', same, 'different', diff.length);
for (const k of diff) { console.log('--', k); console.log('  SM :', geom(Art.SM[k]).slice(0, 300)); console.log('  ART:', geom(Art.ART[k]).slice(0, 300)); }
console.log('SM only:', Object.keys(Art.SM).filter(k => Art.ART[k] === undefined).join(','));
console.log('ART only:', Object.keys(Art.ART).filter(k => Art.SM[k] === undefined).join(','));
