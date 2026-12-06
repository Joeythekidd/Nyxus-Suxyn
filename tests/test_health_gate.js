// node tests/test_health_gate.js — HealthGate.js: quiet memory/disk toasts (health-quiet-1205)
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(__dirname + "/../HealthGate.js", "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
const eq = (a, b, m) => { if (JSON.stringify(a) !== JSON.stringify(b)) { console.error("FAIL", m, JSON.stringify(a), "!=", JSON.stringify(b)); process.exit(1); } };
const H = 3600e3; let st = JSON.parse(JSON.stringify(ctx.newState())), t = 1e9;
function feed(r, dt) { t += (dt || 0); const o = ctx.decide(st, Object.assign({ memAvailGiB: 8, swapPercent: 0, diskPercent: 50 }, r), t);
    st = JSON.parse(JSON.stringify(o.state)); return o.events.map(e => e.key + (e.crit ? "!" : "")).join(","); }
// normal
eq(feed({}), "", "normal is silent");
eq(feed({ memAvailGiB: 1.5, diskPercent: 85 }, 1000), "", "1.5 GiB free is not low; disk 85 silent");
eq(feed({ memAvailGiB: -1, swapPercent: 0 }), "", "unknown availability is silent");
eq(feed({ swapPercent: 80 }), "", "swap exactly 80 is not above 80");
// tight (the old 90%-used-with-cache case: lots available) must NOT toast
eq(feed({ memAvailGiB: 3.0 }), "", "90% used but 3 GiB available: quiet");
// memory low
eq(feed({ memAvailGiB: 0.9 }), "ram", "under 1 GiB: toast");
eq(feed({ memAvailGiB: 0.2 }, 10 * 60e3), "", "repeat 10 min later: quiet (even critical)");
eq(feed({ memAvailGiB: 0.2 }, 3 * H), "", "3 h later: quiet");
eq(feed({ memAvailGiB: 0.2 }, 1.1 * H), "ram!", "after 4 h: again, critical");
eq(feed({ swapPercent: 85 }, 4.1 * H), "ram", "swap > 80 after 4 h");
eq(feed({ swapPercent: 96 }, 4.1 * H), "ram!", "swap 96 critical");
// disk
st = ctx.newState(); t = 2e9;
eq(feed({ diskPercent: 91 }), "disk", "first at 91");
eq(feed({ diskPercent: 91 }, 60e3), "", "repeat quiet");
eq(feed({ diskPercent: 92 }, 60e3), "", "+1 point quiet");
eq(feed({ diskPercent: 93 }, 60e3), "disk", "+2 points since toast (91->93) speaks");
eq(feed({ diskPercent: 93 }, 3 * H), "", "same level 3 h: quiet");
eq(feed({ diskPercent: 94 }, 60e3), "", "+1 quiet");
eq(feed({ diskPercent: 97 }, 60e3), "disk", "crosses 97");
eq(feed({ diskPercent: 98 }, 60e3), "", "98: +1 only, quiet");
eq(feed({ diskPercent: 98 }, 4.1 * H), "disk!", "4 h later: again, critical");
eq(feed({ diskPercent: 80 }, 5 * H), "", "dropped below 90: quiet");
// both kinds in one reading, state not mutated
st = ctx.newState(); const s0 = JSON.stringify(st);
const o = ctx.decide(st, { memAvailGiB: 0.4, swapPercent: 0, diskPercent: 99 }, 5e9);
eq(o.events.map(e => e.key + (e.crit ? "!" : "")).join(","), "ram!,disk!", "both critical");
eq(JSON.stringify(st), s0, "input state untouched");
console.log("health gate: OK");
// Home Base fleet toast
const own = (a, s, b, h) => ctx.isOwnFleetUrgent(a, s, b, h);
eq(own("Home Base", "FLEET URGENT — disk full", "alienware: / is 98% used", "testbox-alienware"), true, "own machine hidden");
eq(own("Home Base", "FLEET URGENT — disk full", "msi: / is 98% used", "testbox-alienware"), false, "other machine shown");
eq(own("Home Base", "FLEET URGENT — disk full", "alienware and msi both", "testbox-alienware"), false, "both named: shown");
eq(own("Home Base", "FLEET URGENT — disk full", "no machine named", "testbox-alienware"), false, "no machine: shown");
eq(own("Home Base", "backup finished", "alienware ok", "testbox-alienware"), false, "not urgent: shown");
eq(own("Other", "FLEET URGENT — alienware", "", "testbox-alienware"), false, "other app: shown");
eq(own("Home Base", "fleet urgent: Alienware disk full", "", "testbox-alienware"), true, "case-insensitive");
eq(own("Home Base", "FLEET URGENT — alienware", "", ""), false, "unknown host: shown");
console.log("fleet filter: OK");

// head HF1/HF2 (Gate 2, 12-05 11:10 PM)
(function () {
    var HG = ctx;
    var low = { memAvailGiB: 0.8, swapPercent: 0, diskPercent: 50 };
    var st = HG.decide({}, low, 10 * 3600e3).state;
    var back = HG.decide(st, low, 1 * 3600e3);          // clock jumped back 9 h
    if (back.events.length !== 1) throw new Error("HF1: toast suppressed after clock went back");
    var dst = HG.decide({}, { diskPercent: 92 }, 10 * 3600e3).state;
    if (HG.decide(dst, { diskPercent: 92 }, 3600e3).events.length !== 1) throw new Error("HF1 disk");
    if (HG.isOwnFleetUrgent("Home Base", "FLEET URGENT", "alienware and pi5 down", "nyxus-alienware"))
        throw new Error("HF2: mixed-host toast dropped");
    if (!HG.isOwnFleetUrgent("Home Base", "FLEET URGENT", "alienware disk 96%", "nyxus-alienware"))
        throw new Error("HF2: own toast not dropped");
    console.log("head HF1/HF2: OK");
})();
if (!ctx.isOwnFleetUrgent("FleetMonitor", "⚠ FLEET URGENT — Alienware", "• Disk / 95% full (>=95) on Alienware", "nyxus-alienware")) { console.error("FAIL FleetMonitor own toast not dropped"); process.exit(1); }
if (ctx.isOwnFleetUrgent("FleetMonitor", "⚠ FLEET URGENT — MSI", "• Disk / 95% full on MSI", "nyxus-alienware")) { console.error("FAIL MSI toast dropped"); process.exit(1); }
console.log("FleetMonitor app name: OK");
