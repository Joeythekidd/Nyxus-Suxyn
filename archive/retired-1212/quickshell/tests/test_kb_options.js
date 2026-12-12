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
// Gate 2 D6: Reset takes out only the toggle this shell added
eq(ctx.without(base + ",grp:alt_shift_toggle", "alt_shift_toggle"), base, "reset removes ours");
eq(ctx.without("grp:caps_toggle," + base + ",grp:alt_shift_toggle", "alt_shift_toggle"), "grp:caps_toggle," + base, "reset keeps a foreign grp:");
eq(ctx.without("[[EMPTY]]", "alt_shift_toggle"), "", "reset on empty");
eq(ctx.without(base, "alt_shift_toggle"), base, "reset when ours is not live changes nothing");
eq(ctx.isToggle("ralt_toggle"), true, "known toggle");
eq(ctx.isToggle("grp:x"), false, "unknown toggle");
eq(ctx.isToggle("__proto__"), false, "proto is not a toggle");
// a live value that could break out of the hyprctl --batch is never echoed back
eq(ctx.merge("caps:escape;dispatch exec x", "alt_shift_toggle"), null, "';' refused");
eq(ctx.without("caps:escape dispatch", "alt_shift_toggle"), null, "space inside an option refused");
eq(ctx.merge("caps:escape,lv3:ralt_switch,grp_led:scroll,terminate:ctrl_alt_bksp", ""), "caps:escape,lv3:ralt_switch,grp_led:scroll,terminate:ctrl_alt_bksp", "real XKB names pass");
// set-coverage-1205: Caps Lock + Compose families
eq(ctx.mergeFamily("grp:alt_shift_toggle,compose:ralt", "caps", "escape"), "grp:alt_shift_toggle,compose:ralt,caps:escape", "caps added, others kept");
eq(ctx.mergeFamily("caps:escape,compose:ralt", "caps", "ctrl_modifier"), "compose:ralt,caps:ctrl_modifier", "caps replaced");
eq(ctx.mergeFamily("caps:escape,compose:ralt", "caps", ""), "compose:ralt", "caps normal removes caps:");
eq(ctx.mergeFamily("caps:escape", "compose", "rwin"), "caps:escape,compose:rwin", "compose added");
eq(ctx.mergeFamily("caps:escape", "caps", "evil;x"), "", "unknown caps value adds nothing");
eq(ctx.mergeFamily("caps:escape", "__proto__", "x"), "caps:escape", "unknown family adds nothing");
eq(ctx.mergeFamily("caps:escape;dispatch", "caps", "none"), null, "unsafe live refused");
eq(ctx.withoutFamily("grp:caps_toggle,caps:swapescape,compose:menu", "caps", "swapescape"), "grp:caps_toggle,compose:menu", "reset takes out ours only");
eq(ctx.withoutFamily("caps:escape", "caps", "none"), "caps:escape", "reset when ours is not live changes nothing");
eq(ctx.familyValue("grp:alt_shift_toggle,caps:escape,compose:ralt", "compose"), "ralt", "live family value");
eq(ctx.familyValue("[[EMPTY]]", "caps"), "", "no family value");
eq(ctx.isFamilyValue("caps", "escape"), true, "known caps value");
eq(ctx.isFamilyValue("compose", "escape"), false, "caps value is not a compose value");
if (fails) process.exit(1); console.log("test_kb_options: ok");
