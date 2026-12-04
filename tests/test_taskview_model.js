// node tests/test_taskview_model.js — TaskViewModel.js: which desktops Task View shows (Q-037)
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(__dirname + "/../TaskViewModel.js", "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
let fails = 0, n = 0;
const eq = (a, b, m) => { n++; if (JSON.stringify(a) !== JSON.stringify(b)) { console.error("FAIL", m, JSON.stringify(a), "!=", JSON.stringify(b)); fails++; } };
const ids = l => l.map(d => (d.isNew ? "+" : "") + d.id);

eq(ids(ctx.desktopList([], 1)), ["1", "+2"], "fresh session: desktop 1 and a new one");
eq(ids(ctx.desktopList([{ id: 1, windows: 2 }, { id: 3, windows: 1 }], 1)), ["1", "3", "+2"], "occupied only, gaps are not shown, new = lowest free");
eq(ids(ctx.desktopList([{ id: 1, windows: 0 }, { id: 2, windows: 0 }, { id: 3, windows: 0 }], 3)), ["1", "3", "+2"], "empty desktops vanish unless you are on one");
eq(ids(ctx.desktopList([{ id: 1, windows: 1 }, { id: 2, windows: 1 }], 2)), ["1", "2", "+3"], "new follows the last");
eq(ids(ctx.desktopList([{ id: -98, windows: 3 }, { id: 11, windows: 1 }, { id: 2, windows: 1 }], 2)), ["1", "2", "+3"], "special / out of range workspaces ignored");
const all = []; for (let i = 1; i <= 10; i++) all.push({ id: i, windows: 1 });
eq(ids(ctx.desktopList(all, 5)).length, 10, "all ten in use: no new tile");
eq(ctx.desktopList([{ id: 1, windows: 2 }], 1)[0].windows, 2, "window count carried");
eq(ctx.desktopList([{ id: 2, windows: 1 }, { id: 2, windows: 2 }], 1).find(d => d.id === 2).windows, 3, "duplicate rows add up");
eq(ctx.desktopList([], 1).find(d => d.isNew).name, "+", "new tile reads +");
eq(ctx.desktopList([], 1)[0].name, "1", "number as name");
eq(ctx.desktopList([], 99).length, 2, "active out of range is ignored");

const d = ctx.desktopList([{ id: 1, windows: 1 }, { id: 2, windows: 1 }, { id: 4, windows: 1 }], 1);
eq(ctx.removeTarget(d, 4), 2, "removing 4 sends windows to 2");
eq(ctx.removeTarget(d, 2), 1, "removing 2 sends windows to 1");
eq(ctx.removeTarget(d, 1), 2, "removing the first sends to the next");
eq(ctx.removeTarget(d, 3), 0, "unknown desktop");
eq(ctx.removeTarget(ctx.desktopList([], 1), 1), 0, "the only desktop cannot be removed");
eq(ctx.removeTarget(d, 5), 0, "the + tile is not removable");

eq(ctx.countWord(0), "empty", "empty"); eq(ctx.countWord(1), "1 window", "1"); eq(ctx.countWord(4), "4 windows", "4");
console.log(fails ? fails + " FAILED of " + n : "OK " + n + " checks");
process.exit(fails ? 1 : 0);
