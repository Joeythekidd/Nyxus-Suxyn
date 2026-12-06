// node tests/test_account_presets.js — AccountPresets.js (Q-038 / aud-N1)
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(__dirname + "/../AccountPresets.js", "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
let fails = 0;
const eq = (a, b, m) => { if (JSON.stringify(a) !== JSON.stringify(b)) { console.error("FAIL", m, JSON.stringify(a), "!=", JSON.stringify(b)); fails++; } };
eq(ctx.find("icloud").server, "caldav.icloud.com", "icloud");
eq(ctx.find("nope"), null, "unknown id");
eq(ctx.presets().every(p => p.server && p.hint && p.name), true, "complete presets");
eq(ctx.unavailable("https://apidata.googleusercontent.com/caldav/v2/").length > 0, true, "google refused");
eq(ctx.unavailable("outlook.office365.com").length > 0, true, "microsoft refused");
for (const h of ["https://google.com","https://gmail.com","https://outlook.com","https://live.com","http://www.google.com/x"])
    eq(ctx.unavailable(h).length > 0, true, "scheme+bare domain refused " + h);
eq(ctx.unavailable("cloud.example.com"), "", "own server ok");
eq(ctx.unavailable("http://cloud.example.com/").length > 0, true, "plain http refused (https only)");
eq(ctx.unavailable("https://cloud.example.com/"), "", "https ok");
eq(ctx.unavailable("notgoogle.com.evil.example"), "", "no false positive on lookalike host tail");
if (fails) { console.error(fails + " failed"); process.exit(1); }
console.log("test_account_presets: all passed");
