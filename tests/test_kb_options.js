// node tests/test_kb_options.js — KbOptions.js: the switch shortcut merges into kb_options, never overwrites it
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(__dirname + "/../KbOptions.js", "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
let fails = 0;
const eq = (a, b, m) => { if (a !== b) { console.error("FAIL", m, JSON.stringify(a), "!=", JSON.stringify(b)); fails++; } };
const base = "caps:escape,compose:ralt";
eq(ctx.merge(base, "alt_shift_toggle"), base + ",grp:alt_shift_toggle", "add keeps the others");
eq(ctx.merge(base + ",grp:alt_shift_toggle", ""), base, "None removes only grp:");
eq(ctx.merge(base + ",grp:alt_shift_toggle", "caps_toggle"), base + ",grp:caps_toggle", "replace the toggle");
eq(ctx.merge("[[EMPTY]]", "ralt_toggle"), "grp:ralt_toggle", "unset starts empty");
eq(ctx.merge("", ""), "", "nothing in, nothing out");
eq(ctx.merge("grp:ctrl_shift_toggle,caps:escape", "alt_space_toggle"), "caps:escape,grp:alt_space_toggle", "foreign grp: replaced, others kept");
eq(ctx.merge(base, "evil,grp:x"), base, "unknown toggle adds nothing");
eq(ctx.merge(" caps:escape , compose:ralt ", ""), base, "whitespace tidy");
if (fails) process.exit(1); console.log("test_kb_options: ok");
