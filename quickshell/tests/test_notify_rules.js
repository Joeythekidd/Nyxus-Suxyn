// node tests/test_notify_rules.js — NotifyRules.js: per-app notification rules (Q-038 / AUD-025)
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(__dirname + "/../NotifyRules.js", "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
let fails = 0;
const eq = (a, b, m) => { if (JSON.stringify(a) !== JSON.stringify(b)) { console.error("FAIL", m, JSON.stringify(a), "!=", JSON.stringify(b)); fails++; } };

eq(ctx.allowed(null, "Mail"), true, "absent = allowed");
eq(ctx.sound(undefined, "Mail"), true, "absent = sound");
eq(ctx.allowed({ Mail: { allow: false } }, "Mail"), false, "blocked");
eq(ctx.allowed({ Mail: { sound: false } }, "Mail"), true, "silent still allowed");
eq(ctx.sound({ Mail: { sound: false } }, "Mail"), false, "silent");
eq(ctx.allowed([], "Mail"), true, "array map ignored");

const m0 = { Mail: { allow: true } };
const m1 = ctx.withRule(m0, "Mail", "sound", false);
eq(m1, { Mail: { allow: true, sound: false } }, "withRule keeps other field");
eq(m0, { Mail: { allow: true } }, "input not mutated");
eq(ctx.withRule({}, "  ", "allow", false), {}, "blank name ignored");
eq(ctx.withRule({}, "X", "colour", true), {}, "unknown field ignored");
eq(ctx.withRule(null, "X", "allow", 0), { X: { allow: false } }, "null map, coerced bool");
eq(ctx.withoutRule({ A: {}, B: { allow: false } }, "B"), { A: {} }, "forget one");
eq(ctx.withoutRule({ A: {} }, "Z"), { A: {} }, "forget absent");

eq(ctx.apps(["B", "A", "B", "", "  "], { C: {}, A: {} }), ["B", "A", "C"], "seen order then rule-only, deduped");
eq(ctx.apps(null, null), [], "empty");
eq(ctx.filter(["Thunderbird", "Firefox"], "FIRE"), ["Firefox"], "filter ci");
eq(ctx.filter(["A", "B"], " "), ["A", "B"], "blank query = all");
eq(ctx.summary(["A", "B", "C"], { A: { allow: false }, B: { sound: false } }), { total: 3, blocked: 1, quiet: 1 }, "summary");
eq(ctx.describe({ A: { allow: false } }, "A").indexOf("Blocked"), 0, "describe blocked");
eq(ctx.describe({ A: { sound: false } }, "A"), "Allowed · silent", "describe silent");
eq(ctx.describe({}, "A"), "Allowed · with sound", "describe default");
eq(ctx.nameError(""), "Type the app's name, as it shows on its notifications.", "empty name");
eq(ctx.nameError("x".repeat(65)), "Keep it to 64 characters.", "long");
eq(ctx.nameError("a\u0007b"), "Plain text only.", "control");
eq(ctx.nameError("Signal"), "", "ok name");
eq(ctx.withAll({ A: { sound: false } }, ["A", "B"], false), { A: { sound: false, allow: false }, B: { allow: false } }, "block all");
if (fails) { console.error(fails + " failed"); process.exit(1); }
console.log("test_notify_rules: all passed");
