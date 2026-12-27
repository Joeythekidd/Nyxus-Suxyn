// node tests/test_about_model.js — AboutModel.js (Q-038 / set-about)
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(__dirname + "/../AboutModel.js", "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
let fails = 0;
const eq = (a, b, m) => { if (JSON.stringify(a) !== JSON.stringify(b)) { console.error("FAIL", m, JSON.stringify(a), "!=", JSON.stringify(b)); fails++; } };

eq(ctx.parse("a\tb\n\nc\t \nnotab\n\tx\nd\te f \n"), { a: "b", d: "e f" }, "parse");
eq(ctx.parse(null), {}, "parse null");
eq(ctx.bytes(1023671603200), "953 GiB", "bytes GiB");
eq(ctx.bytes(1536), "1.5 KiB", "bytes KiB");
eq(ctx.bytes(0), "0 B", "zero");
eq(ctx.bytes(""), "", "empty");
eq(ctx.bytes("x"), "", "nan");
eq(ctx.bytes(-5), "", "negative");
eq(ctx.percentUsed(1000, 250), 25, "pct");
eq(ctx.percentUsed(0, 1), -1, "pct zero total");
eq(ctx.percentUsed(10, 50), 100, "pct clamp");
eq(ctx.storageLine({ storage_total: 1023671603200, storage_used: 802783891456, storage_free: 178444627968 }), "748 GiB used of 953 GiB · 166 GiB free", "storage line");
eq(ctx.storageLine({}), "", "storage unknown");
eq(ctx.installDate("2026-09-02 19:25:07.4 -0400"), "2 Sep 2026", "install date");
eq(ctx.installDate("-"), "", "install unknown");
eq(ctx.installDate("2026-13-02"), "", "bad month");
eq(ctx.firmwareLine({ bios_vendor: "ACME", bios_version: "1.5", bios_date: "01/02/2026" }), "ACME 1.5 · 01/02/2026", "firmware");
eq(ctx.firmwareLine({ bios_date: "x" }), "x", "firmware partial");
eq(ctx.realSerial("To Be Filled By O.E.M."), "", "placeholder");
eq(ctx.realSerial("ABC123"), "ABC123", "serial");
eq(ctx.components().length >= 5, true, "components");
if (fails) { console.error(fails + " failed"); process.exit(1); }
console.log("test_about_model: all passed");
