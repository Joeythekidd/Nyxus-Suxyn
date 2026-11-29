// discfit-gen.js <tree>: the inner markup (24-grid commands drawn as SVG) of every generated house glyph, as JSON,
// for discfit.py. Uses the harness loader (lanes/lane1/harness/v2js/load.js) on the tree's own SetIcons / NyxIcons.
const path = require('path');
const L = require(path.resolve(__dirname, '../harness/v2js/load.js'))(process.argv[2]);
const out = {};
for (const n of Array.from(new Set(Object.keys(L.Icons.ICONS).concat(Object.keys(L.S.EXTRA))))) out[n] = L.S.glyphSvg(n, "#ffffff", 1);
console.log(JSON.stringify(out));
