// node tests/test_power_rule.js — PowerRule.js: screen-off timeout, idle blockers, heat notice (Q-031)
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(__dirname + "/../PowerRule.js", "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
let fails = 0, n = 0;
const eq = (a, b, m) => { n++; if (JSON.stringify(a) !== JSON.stringify(b)) { console.error("FAIL", m, JSON.stringify(a), "!=", JSON.stringify(b)); fails++; } };

// ── displaySecs ──
eq(ctx.displaySecs(false, 600, 300), 600, "plugged in uses the AC time");
eq(ctx.displaySecs(true, 600, 300), 300, "on battery uses the battery time");
eq(ctx.displaySecs(false, 0, 300), 0, "0 = never");
eq(ctx.displaySecs(true, 600, -5), 0, "negative = never");
eq(ctx.displaySecs(false, 3, 300), 15, "hand edit under 15 s raised to 15");
eq(ctx.displaySecs(false, "abc", 300), 0, "garbage = never (screen stays on)");
eq(ctx.displaySecs(false, 600.4, 300), 600, "rounded");

// ── screen off waits for the lock (r1, D5) ──
eq(ctx.screenOffAt(600, 600), 600, "defaults: off at 10 min, after the lock");
eq(ctx.screenOffAt(120, 600), 600, "2 min against a 10 min lock: off right after the lock");
eq(ctx.screenOffAt(900, 600), 900, "later than the lock: its own time");
eq(ctx.screenOffAt(120, 0), 120, "no idle lock: its own time");
eq(ctx.screenOffAt(0, 600), 0, "never stays never");
eq(ctx.waitsForLock(120, 600), true, "2 min waits for the lock");
eq(ctx.waitsForLock(600, 600), false, "equal: same moment, order kept by the stage");
eq(ctx.waitsForLock(120, 0), false, "no lock: nothing to wait for");
eq(ctx.waitsForLock(0, 600), false, "never: nothing to wait for");

// ── idle blockers (systemd-inhibit --list --json=short, as the real tool prints it) ──
const live = [
  {"who":"NetworkManager","uid":0,"user":"root","pid":1115,"comm":"NetworkManager","what":"sleep","why":"NetworkManager needs to turn off networks","mode":"delay"},
  {"who":"Nyxus","uid":1001,"user":"u","pid":3,"comm":"systemd-inhibit","what":"handle-power-key","why":"Nyxus asks before shutting down","mode":"block"},
  {"who":"hypridle","uid":1001,"user":"u","pid":4,"comm":"hypridle","what":"sleep","why":"delay sleep","mode":"delay"}];
eq(ctx.idleBlockers(live), [], "live list today: nothing keeps the screen on");
const keep = live.concat([{"who":"Nyxus Suxyn","uid":1001,"user":"u","pid":9,"comm":"systemd-inhibit","what":"idle:sleep","why":"Keep awake","mode":"block"}]);
eq(ctx.idleBlockers(keep), [{who: "Nyxus Suxyn", why: "Keep awake"}], "flyout Keep awake blocks");
eq(ctx.idleBlockers([{"who":"x","what":"idle","mode":"delay"}]), [], "delay mode never blocks");
eq(ctx.idleBlockers([{"comm":"mpv","what":"idle","mode":"block"}]), [{who: "mpv", why: ""}], "who falls back to comm");
eq(ctx.idleBlockers(null), [], "null");
eq(ctx.parseInhibitors(JSON.stringify(keep)).length, 1, "parse json");
eq(ctx.parseInhibitors(""), [], "empty output = none");
eq(ctx.parseInhibitors("Failed to connect to bus"), null, "unreadable = null (caller keeps the screen on)");

// ── keeping it awake (r1, minor 7): Nyxus's own power-key hold is not a warning ──
const awakeRows = [
  {who:"Nyxus", why:"Nyxus asks before shutting down", what:["handle-power-key"], mode:"block"},
  {who:"NetworkManager", why:"", what:["sleep"], mode:"delay"}];
eq(ctx.awakeHolders(awakeRows).length, 0, "live machine: nothing holding");
eq(ctx.keyHandlers(awakeRows), ["Nyxus"], "power key handled by Nyxus, listed apart");
const awakeRows2 = awakeRows.concat([{who:"Nyxus Suxyn", why:"Keep awake", what:["idle","sleep"], mode:"block"},
                                    {who:"mpv", why:"video", what:"idle", mode:"block"}]);
eq(ctx.awakeHolders(awakeRows2).map(r => r.who), ["Nyxus Suxyn", "mpv"], "Keep awake and a video hold it");
eq(ctx.awakeHolders(null), [], "null rows");

// ── heat limit ──
eq(ctx.heatLimit("k10temp", NaN), 95, "AMD Tctl");
eq(ctx.heatLimit("coretemp", 100), 95, "crit 100 -> 95");
eq(ctx.heatLimit("acpitz", undefined), 90, "unknown sensor");
eq(ctx.heatLimit("k10temp", 20), 95, "absurd crit ignored");

// ── heat steps ──
let st = { hot: 0, cool: 0, armed: true, lastMs: 0 };
const T0 = 1e12, MIN = 60000;
st = ctx.heatStep(st, 96, 95, T0, false); eq(st.notify, false, "one hot sample is a spike");
st = ctx.heatStep(st, 97, 95, T0 + 20000, false); eq(st.notify, true, "two in a row -> notice");
st = ctx.heatStep(st, 97, 95, T0 + 40000, false); eq(st.notify, false, "no repeat while still hot");
st = ctx.heatStep(st, 90, 95, T0 + 60000, false); st = ctx.heatStep(st, 96, 95, T0 + 80000, false);
st = ctx.heatStep(st, 96, 95, T0 + 100000, false); eq(st.notify, false, "not re-armed: only 5 C under");
st = ctx.heatStep(st, 80, 95, T0 + 2 * MIN, false); st = ctx.heatStep(st, 80, 95, T0 + 3 * MIN, false);
eq(st.armed, true, "re-armed after two cool samples");
st = ctx.heatStep(st, 96, 95, T0 + 4 * MIN, false); st = ctx.heatStep(st, 96, 95, T0 + 5 * MIN, false);
eq(st.notify, false, "re-armed but inside 30 min: quiet");
st = ctx.heatStep(st, 96, 95, T0 + 31 * MIN, false); eq(st.notify, true, "after 30 min: notice again");
let s2 = { hot: 1, cool: 0, armed: true, lastMs: 0 };
s2 = ctx.heatStep(s2, 70, 95, T0, true); eq(s2.notify, true, "Intel throttle counter rose: proof on its own");
let s3 = ctx.heatStep({}, NaN, 95, T0, false); eq([s3.hot, s3.notify], [0, false], "no reading: nothing");

console.log(fails ? `power_rule: ${fails} of ${n} FAILED` : `power_rule: ${n} checks OK`);
process.exit(fails ? 1 : 0);
