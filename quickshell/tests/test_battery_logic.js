// node tests/test_battery_logic.js — BatteryLogic.js crossing rules (Q-008)
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(__dirname + "/../BatteryLogic.js", "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
const eq = (a, b, m) => { if (JSON.stringify(a) !== JSON.stringify(b)) { console.error("FAIL", m, JSON.stringify(a), "!=", JSON.stringify(b)); process.exit(1); } };
let st = JSON.parse(JSON.stringify(ctx.newState()));
function feed(pct, chg, notify) {
    const r = ctx.step(st, pct, chg, true, notify !== false);
    st = JSON.parse(JSON.stringify(r.state));
    return r.events.map(e => e.kind).join(",");
}
eq([ctx.LOW, ctx.CRITICAL, ctx.ACTION], [15, 5, 3], "the three numbers");
eq(feed(30, false), "", "first reading is silent");
eq(feed(20, false), "", "20 is above low");
eq(feed(15, false), "low", "15 fires low");
eq(feed(16, false), "", "hover up"); eq(feed(15, false), "", "hover back: no repeat");
eq(feed(14, false), "", "still low, no repeat");
eq(feed(6, false), "", "6 above critical");
eq(feed(5, false), "critical", "5 fires critical once");
eq(feed(4, false), "", "4 silent"); eq(feed(3, false), "", "3 silent (UPower acts)");
eq(feed(6, false), "", "hover 6"); eq(feed(5, false), "", "hover 5: no repeat");
// plugging in clears; unplugging at 4 announces unplug and arms again -> critical on the next reading
eq(feed(4, true), "plug", "plug in at 4");
eq(feed(4, false), "unplug,critical", "unplug at 4: notice + critical (re-armed by the charger)");
eq(feed(4, false), "", "and not again");
feed(4, true);
// climb back past the margin, drop: low fires again
eq(feed(25, true), "", "charging 25 (already charging)"); eq(feed(25, false), "unplug", "unplug 25");
eq(feed(14, false), "low", "second discharge fires low again");
// 20 -> 14 -> 6 -> 4 -> 3 straight from a fresh start
st = JSON.parse(JSON.stringify(ctx.newState()));
feed(20, false);
eq([feed(14, false), feed(6, false), feed(4, false), feed(3, false)], ["low", "", "critical", ""], "walk");
// jump 20 -> 6 -> 4: critical supersedes (no low card on top)
st = JSON.parse(JSON.stringify(ctx.newState())); feed(20, false);
eq(feed(4, false), "critical", "jump straight to critical"); eq(feed(3, false), "", "no low after");
// charging never warns; notify=false is silent; no battery is silent
st = JSON.parse(JSON.stringify(ctx.newState())); feed(50, true); eq(feed(4, true), "", "charging at 4 silent");
st = JSON.parse(JSON.stringify(ctx.newState())); feed(50, false, false); eq(feed(4, false, false), "", "notify off silent");
eq(ctx.step(ctx.newState(), 4, false, false, true).events.length, 0, "no battery");
eq(ctx.criticalBody(5, "HybridSleep").indexOf("at 3% this computer will save your session to disk and go to sleep") > 0, true, "body text");
console.log("ok");
// D1: what we tell the user follows UPower's resolved action; "saved" is promised only when it is real
eq(ctx.parseCriticalAction("  critical-action:       Sleep\n"), "Sleep", "parse Sleep");
eq(ctx.parseCriticalAction("daemon:\n  critical-action: HybridSleep\n  x: y"), "HybridSleep", "parse HybridSleep");
eq(ctx.parseCriticalAction("critical-action:  PowerOff"), "PowerOff", "parse PowerOff");
eq(ctx.parseCriticalAction("No such file or directory"), "", "an error string is never an action");
eq(ctx.parseCriticalAction(""), "", "empty"); eq(ctx.parseCriticalAction(undefined), "", "undefined");
const saves = a => /save your session/.test(ctx.actionPhrase(a));
eq(["HybridSleep","Hibernate"].map(saves), [true, true], "disk-writing actions may say saved");
eq(["PowerOff","Sleep","Suspend","Ignore","","Auto","SuspendThenHibernate","weird"].map(saves),
   [false,false,false,false,false,false,false,false], "nothing else promises a saved session");
eq(/shut down/.test(ctx.actionPhrase("PowerOff")) && /lost/.test(ctx.actionPhrase("PowerOff")), true, "PowerOff warns");
eq(/do nothing/.test(ctx.actionPhrase("Ignore")), true, "Ignore says nothing will happen");
eq(/sleep/.test(ctx.criticalBody(5, "Sleep")) && !/hibernate/.test(ctx.criticalBody(5, "Sleep")), true, "Sleep body");
console.log("ok-D1");
eq(ctx.step(ctx.newState(), NaN, false, true, true).state.primed, false, "NaN reading does not prime");
