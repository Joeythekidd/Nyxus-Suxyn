// load.js -- verifier L1 r2: evaluates the QML JS libraries (NyxIcons, SetDiscArt, SetIcons) in node, read-only
const fs = require('fs'), vm = require('vm');
function lib(path, imports) {
  let src = fs.readFileSync(path, 'utf8').replace(/^\.pragma library.*$/m, '').replace(/^\.import .*$/mg, '');
  const ctx = Object.assign({ console, Math, String, Object, Array, JSON, encodeURIComponent, parseInt, parseFloat, isNaN }, imports || {});
  vm.createContext(ctx); vm.runInContext(src, ctx, { filename: path }); return ctx;
}
module.exports = function (dir) {
  const Icons = lib(dir + '/NyxIcons.js');
  const Art = lib(dir + '/SetDiscArt.js');
  const S = lib(dir + '/SetIcons.js', { Icons, Art });
  return { Icons, Art, S };
};
