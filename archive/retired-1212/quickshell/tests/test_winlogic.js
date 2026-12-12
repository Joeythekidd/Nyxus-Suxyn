// node tests/test_winlogic.js : the window-behaviour rules (Q-033). No compositor needed.
const fs = require("fs"), path = require("path"), vm = require("vm");
const src = fs.readFileSync(path.join(__dirname, "..", "WinLogic.js"), "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
const W = ctx;
let n = 0, bad = 0;
function ok(c, m) { n++; if (!c) { bad++; console.log("FAIL " + m); } }
function eq(a, b, m) { ok(JSON.stringify(a) === JSON.stringify(b), m + "\n  got  " + JSON.stringify(a) + "\n  want " + JSON.stringify(b)); }

// spots
const cl = { address: "0xaa", workspace: { id: 3, name: "3" }, floating: true, at: [120, 80], size: [900, 600], monitor: 0 };
const sp = W.captureSpot(cl);
eq(sp.ws, 3, "spot ws"); ok(sp.floating && sp.x === 120 && sp.w === 900, "spot geometry");
eq(W.captureSpot({ address: "0xbb", workspace: { id: -98, name: "special:minimized" } }), null, "parked window has no spot");
let p = W.restorePlan("0xaa", sp, { activeWs: 3, mon: 0 });
eq(p.cmds[0], "movetoworkspacesilent 3,address:0xaa", "restore to its own desktop");
ok(!p.switchesDesktop && p.cmds.indexOf("workspace 3") < 0, "no desktop switch when already there");
ok(p.cmds.indexOf("resizewindowpixel exact 900 600,address:0xaa") >= 0 && p.cmds.indexOf("movewindowpixel exact 120 80,address:0xaa") >= 0, "floating gets exact rectangle");
p = W.restorePlan("0xaa", sp, { activeWs: 1, mon: 0 });
ok(p.switchesDesktop && p.cmds.indexOf("workspace 3") >= 0, "restoring from another desktop goes to the window's desktop");
p = W.restorePlan("0xaa", sp, { activeWs: 1, mon: 1 });
ok(p.cmds.every(c => c.indexOf("pixel") < 0), "other screen now: no stale rectangle");
p = W.restorePlan("0xcc", W.captureSpot({ address: "0xcc", workspace: { id: 2, name: "2" }, floating: false, at: [0, 0], size: [800, 500] }), { activeWs: 2 });
ok(p.cmds.every(c => c.indexOf("pixel") < 0), "tiled window: layout places it");
p = W.restorePlan("0xdd", null, { activeWs: 4 });
eq(p.cmds[0], "movetoworkspacesilent 4,address:0xdd", "no memory: the desktop you are on");
eq(p.cmds[p.cmds.length - 1], "bringactivetotop", "raised");

// taskbar click
eq(W.clickAction([]).kind, "launch", "not running launches");
eq(W.clickAction([{ address: "a", focused: true }]).kind, "minimise", "focused window minimises");
eq(W.clickAction([{ address: "a", focused: false }]).kind, "focus", "unfocused window focuses");
eq(W.clickAction([{ address: "a", mini: true, focused: true }]).kind, "restore", "minimised window restores (even when still 'focused')");
eq(W.clickAction([{ address: "a" }, { address: "b" }]).kind, "picker", "a group shows a picker");
eq(W.rowAction({ mini: true }), "restore", "row restore"); eq(W.rowAction({ focused: true }), "minimise", "row minimise"); eq(W.rowAction({}), "focus", "row focus");

// focus
eq(W.openFocus({ typing: false, prev: "a", fresh: true, origin: "other" }).keep, true, "nobody typing: new window focused");
eq(W.openFocus({ typing: true, prev: "a", fresh: true, origin: "shell" }).keep, true, "yours from the shell: focused");
eq(W.openFocus({ typing: true, prev: "a", fresh: true, origin: "focused-app" }).keep, true, "terminal command: focused");
eq(W.openFocus({ typing: true, prev: "a", fresh: true, origin: "other" }), { keep: false, returnTo: "a" }, "typing + stranger: focus goes back");
eq(W.openFocus({ typing: true, prev: "a", fresh: true, origin: "unknown" }).keep, true, "unknown origin: not taken away");
eq(W.openFocus({ typing: true, prev: "", fresh: true, origin: "other" }).keep, true, "nothing was focused");
eq(W.openFocus({ typing: true, prev: "a", fresh: true, origin: "other", enabled: false }).keep, true, "switch off");
eq(W.originOf([100, 50, 10, 1], 10, 0), "shell", "chain through the shell"); eq(W.originOf([100, 50, 7], 10, 50), "focused-app", "chain through the focused app");
eq(W.originOf([100, 1], 10, 50), "other", "stranger"); eq(W.originOf([100], 10, 50), "unknown", "no chain");

// desktops
eq(W.view(undefined, {}, 1, false), [1, 2, 3, 4], "default four");
eq(W.view([1, 2], { 6: 2 }, 1, false), [1, 2, 6], "a desktop with windows always shows");
eq(W.view([1, 2], {}, 7, false), [1, 2, 7], "the one you are on always shows");
eq(W.view([1, 2, 3, 4], { 2: 1 }, 2, true), [2], "autoclean: empty desktops vanish, the first floor goes when another is in use");
eq(W.view([1, 2, 3, 4], { 1: 1 }, 1, true), [1], "autoclean: only the used one stays");
eq(W.view([1, 2, 3], {}, 3, true), [3], "autoclean: the one you are on stays even empty");
eq(W.view([1, 2, 99, "x", 2, 0], {}, 1, false), [1, 2], "junk ids dropped");
eq(W.nextId([1, 2, 3, 4]), 5, "add: next free"); eq(W.nextId([1, 3]), 2, "add fills gaps"); eq(W.nextId([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]), 0, "add: full");
eq(W.removePlan(3, [1, 2, 3, 4], 3), { moveTo: 2, switchTo: 2 }, "remove: windows go left, you follow");
eq(W.removePlan(1, [1, 2], 2), { moveTo: 2, switchTo: 0 }, "remove first: goes right");
eq(W.removePlan(1, [1], 1), null, "cannot remove the last desktop");
eq(W.neighbour(2, [1, 2, 3], -1), 1, "left"); eq(W.neighbour(1, [1, 2, 3], -1), 0, "no left of first"); eq(W.neighbour(3, [1, 2, 3], 1), 0, "no right of last");
eq(W.swapPlan(1, 2, ["x"], ["y", "z"]), ["movetoworkspacesilent 99,address:x", "movetoworkspacesilent 1,address:y", "movetoworkspacesilent 1,address:z", "movetoworkspacesilent 2,address:x"], "swap plan");
eq(W.cleanName("  Mail \n and   chat  "), "Mail and chat", "name tidy"); eq(W.cleanName("x".repeat(40)).length, 24, "name length");
eq(W.label(3, { "3": "Work" }), "Work", "named"); eq(W.label(3, {}), "3", "unnamed shows number");

// not responding
const args = ["--title", "Application Not Responding", "--text", "Chromium - chromium is not responding.\nWhat do you want to do?", "--buttons", "Terminate;Wait"];
ok(W.isAnrDialog(args), "anr dialog recognised"); ok(!W.isAnrDialog(["--title", "Welcome", "--text", "x"]), "other dialogs untouched");
const cs = [{ "class": "kitty", title: "kitty", address: "0x1" }, { "class": "chromium", title: "Tab", address: "0x2" }];
eq(W.anrWindow(W.anrText(args), cs).address, "0x2", "anr window found by class");
eq(W.anrWindow("nothing here", cs), null, "no match");

// the shell's own launches (D3, D10)
const T0 = 100000;
const term = { cls: "com.mitchellh.ghostty", initCls: "com.mitchellh.ghostty", pid: 500 };
eq(W.claimLaunch([{ t: T0, hint: "terminal", pid: 0 }], term, T0 + 900, "launched"), 0, "door launch: a window from the launch dir takes it");
eq(W.claimLaunch([{ t: T0, hint: "terminal", pid: 0 }], term, T0 + 900, "open"), -1, "door launch: a plain new window does not (R2-2)");
eq(W.claimLaunch([{ t: T0, hint: "terminal", pid: 0 }], term, T0 + 11000, "launched"), -1, "too late: not the shell's");
eq(W.claimLaunch([], term, T0, "open"), -1, "no launch: a stranger");
eq(W.claimLaunch([{ t: T0, hint: "terminal", pid: 500 }], { cls: "x", pid: 500 }, T0 + 2000, "open"), 0, "second window of the claimed program");
eq(W.claimLaunch([{ t: T0, hint: "terminal", pid: 500 }], { cls: "x", pid: 501 }, T0 + 2000, "open"), -1, "a claimed launch is not given twice");
eq(W.claimLaunch([{ t: T0, hint: "firefox.desktop", pid: 0 }, { t: T0 + 10, hint: "org.gnome.Nautilus", pid: 0 }],
                 { cls: "firefox", pid: 9 }, T0 + 500, "open"), 0, "the hint that fits wins over the newer one");
eq(W.claimLaunch([{ t: T0, hint: "org.gnome.Nautilus", pid: 0 }], { cls: "org.gnome.Nautilus", pid: 9 }, T0 + 8000, "urgent"), 0, "already running app asked forward: hint fits");
eq(W.claimLaunch([{ t: T0, hint: "chromium", pid: 0 }], { cls: "discord", pid: 9 }, T0 + 5000, "urgent"), -1, "a chat app pinging during another start is not it");
eq(W.claimLaunch([{ t: T0, hint: "terminal", pid: 0 }], { cls: "ghostty", pid: 9 }, T0 + 1500, "urgent"), -1, "urgent never takes a launch by recency alone (R2-2)");
eq(W.claimLaunch([{ t: T0, hint: "ghostty nyxus-terminal.desktop", pid: 0 }], { cls: "com.mitchellh.ghostty", pid: 9 }, T0 + 1500, "urgent"), 0, "door noted with what it resolves to: the running app asked forward by name");
// R2-2: the verifier's claim-probe, every case must say -1
const slowL = [{ t: T0, hint: "slowapp q.slow 6", pid: 0 }];
const stranger = { cls: "q.stranger", initCls: "q.stranger", pid: 4242 }, chat = { cls: "discord", initCls: "discord", pid: 777 };
eq(W.claimLaunch(slowL, stranger, T0 + 1500, "open"), -1, "stranger opening 1.5 s into a slow launch: not the user's");
eq(W.claimLaunch(slowL, stranger, T0 + 9000, "open"), -1, "stranger opening 9 s into a slow launch: not the user's");
eq(W.claimLaunch(slowL, chat, T0 + 1000, "urgent"), -1, "running chat app urgent 1 s into a slow launch: not raised");
eq(W.claimLaunch([{ t: T0, hint: "", pid: 0 }], stranger, T0 + 5000, "open"), -1, "empty launch: a stranger cannot take it");
eq(W.claimLaunch([{ t: T0, hint: "", pid: 0 }], chat, T0 + 2000, "urgent"), -1, "empty launch: an urgent app cannot take it");
eq(W.claimLaunch(slowL, { cls: "q.slow", pid: 5151 }, T0 + 6500, "open"), 0, "the slow app itself: its name fits");
eq(W.claimLaunch(slowL, { cls: "qslowx", pid: 5151 }, T0 + 6500, "launched"), 0, "the slow app with another class: from the launch dir");
eq(W.claimLaunch([{ t: T0, hint: "Discord", pid: 0 }], chat, T0 + 1200, "urgent"), 0, "a notification action of the sender: the sender comes forward");
eq(W.openFocus({ enabled: true, typing: true, prev: "0x1", fresh: true, origin: "launched" }).keep, true, "launched keeps focus");
eq(W.openFocus({ enabled: true, typing: true, prev: "0x1", fresh: true, origin: "other" }).keep, false, "other gives focus back");
ok(W.hintFits("sh -c exec /usr/bin/gimp-2.10 %U", { cls: "gimp-2.10" }), "exec line hint");
ok(!W.hintFits("", { cls: "x" }), "empty hint fits nothing");
eq(W.pruneLaunches([{ t: 0 }, { t: T0 }], T0 + 1000).length, 1, "old launches forgotten");

// the not-responding veil only where the frozen window shows (minor: veil over an unrelated window)
const fz = { address: "0xf", wsId: 1, mon: 0, x: 100, y: 100, w: 800, h: 600, floating: false, fs: 0, focusId: 1 };
const m1 = { wsId: 1 };
ok(W.veilFits(fz, [fz], m1), "alone on its desktop: veil");
ok(!W.veilFits(fz, [fz, { address: "0xs", wsId: 1, mon: 0, x: 300, y: 300, w: 600, h: 400, floating: true, fs: 0, focusId: 0 }], m1), "a floating window (Settings) over it: no veil");
ok(W.veilFits(fz, [fz, { address: "0xs", wsId: 1, mon: 0, x: 1000, y: 100, w: 300, h: 300, floating: true, fs: 0, focusId: 0 }], m1), "a floating window beside it: veil");
ok(W.veilFits(fz, [fz, { address: "0xt", wsId: 1, mon: 0, x: 900, y: 100, w: 800, h: 600, floating: false, fs: 0, focusId: 0 }], m1), "a tiled neighbour: veil");
ok(!W.veilFits(fz, [fz, { address: "0xg", wsId: 1, mon: 0, x: 100, y: 100, w: 800, h: 600, floating: false, fs: 0, focusId: 0 }], m1), "a tab in front of it (same spot, newer): no veil");
ok(!W.veilFits(fz, [fz, { address: "0xu", wsId: 1, mon: 0, x: 0, y: 0, w: 1920, h: 1200, floating: false, fs: 2, focusId: 3 }], m1), "a fullscreen window on that desktop: no veil");
ok(!W.veilFits(fz, [fz], { wsId: 2 }), "its desktop is not on screen: no veil");
ok(!W.veilFits(Object.assign({}, fz, { mini: true }), [fz], m1), "minimised: no veil");
ok(W.veilFits(Object.assign({}, fz, { floating: true, focusId: 0 }), [fz, { address: "0xo", wsId: 1, mon: 0, x: 100, y: 100, w: 800, h: 600, floating: true, fs: 0, focusId: 2 }], m1), "it is the top floating window: veil");
ok(!W.veilFits(fz, [fz, { address: "0xp", wsId: 7, mon: 0, pinned: true, x: 200, y: 200, w: 200, h: 200, floating: true, fs: 0, focusId: 4 }], m1), "a pinned window on its screen over it: no veil");

// Q-033c-fix defect 3: the scratchpad (a special workspace shown on that screen) is drawn over every window there
const scw = { address: "0xk", wsId: -98, wsName: "special:magic", special: true, mon: 0, x: 200, y: 150, w: 900, h: 600, floating: true, fs: 0, focusId: 0 };
ok(!W.veilFits(fz, [fz, scw], { wsId: 1, special: "special:magic" }), "scratchpad shown over it: no veil");
ok(W.veilFits(fz, [fz, scw], { wsId: 1, special: "" }), "scratchpad hidden (window parked on it): veil");
ok(W.veilFits(fz, [fz, scw], { wsId: 1, special: "special:other" }), "another special workspace shown: its windows only count");
ok(W.veilFits(fz, [fz, Object.assign({}, scw, { x: 1000, y: 100, w: 300, h: 300 })], { wsId: 1, special: "special:magic" }), "scratchpad shown beside it: veil");
ok(!W.veilFits(Object.assign({}, fz, { fs: 1 }), [fz, scw], { wsId: 1, special: "special:magic" }), "scratchpad over a maximised/full-screen frozen window: no veil");
ok(!W.veilFits(fz, [fz, scw], { wsId: 1, special: "magic" }), "special name without its prefix still matches");
ok(!W.veilFits(fz, [fz, scw], { wsId: 1 }), "screen record without the special field: a special window over it counts (errs safe)");
ok(W.veilFits(fz, [fz, Object.assign({}, scw, { mon: 1 })], { wsId: 1 }), "unknown field, special window on another screen: veil");
ok(W.veilFits(fz, [fz, Object.assign({}, scw, { mini: true, wsName: "special:minimized" })], { wsId: 1, special: "special:magic" }), "parked (minimised) windows never count");

// Q-033d (r2 defect 3): a scratchpad toggled while a card is up. Hyprland sends activespecial(v2) and, with the
// focus change refused or not following, no activewindowv2: WinCtl.onRawEvent itself must refresh the monitors.
// The event switch is lifted out of WinCtl.qml and run against a stand-in WinCtl whose sync() reads a stand-in compositor.
{
    const qml = fs.readFileSync(path.join(__dirname, "..", "WinCtl.qml"), "utf8");
    const at = qml.indexOf("function onRawEvent(ev) {");
    ok(at > 0, "WinCtl.onRawEvent found");
    let i = qml.indexOf("{", at), depth = 0, end = -1;
    for (; i < qml.length; i++) { if (qml[i] === "{") depth++; else if (qml[i] === "}") { depth--; if (depth === 0) { end = i; break; } } }
    const onRawEvent = new Function("ctl", "ev", qml.slice(qml.indexOf("{", at) + 1, end));
    const comp = { special: "" };                       // what the compositor shows on that screen right now
    const sc = { address: "0xk", wsId: -98, wsName: "special:magic", special: true, mon: 0, x: 200, y: 150, w: 900, h: 600, floating: true, fs: 0, focusId: 0 };
    const ctl = { events: 0, touches: 0, mons: [], attn: {}, attnRev: 0, mru: [], launches: [], _opened: {},
                  addr: function (a) { return String(a || "").trim(); },
                  sync: function () { ctl.mons = [{ id: 0, wsId: 1, special: comp.special }]; },
                  touch: function () { ctl.touches++; ctl.sync(); } };
    ctl.sync();
    const veil = function () { return W.veilFits(fz, [fz, sc], ctl.mons[0]); };
    ok(veil(), "scratchpad hidden: veil");
    comp.special = "special:magic";                     // Super+S while the card is up
    ok(veil(), "before the event the monitors are stale (the r2 defect: veil over the scratchpad)");
    onRawEvent(ctl, { name: "activespecial", data: "special:magic,eDP-1" });
    ok(ctl.touches === 1 && ctl.events === 1, "activespecial refreshes the monitors");
    ok(!veil(), "after activespecial: no veil over the shown scratchpad");
    comp.special = "";
    onRawEvent(ctl, { name: "activespecialv2", data: "-98,special:magic,eDP-1" });
    ok(ctl.touches === 2, "activespecialv2 refreshes the monitors");
    ok(veil(), "scratchpad hidden again (activespecialv2 alone): veil back");
    onRawEvent(ctl, { name: "somethingelse", data: "" });
    ok(ctl.touches === 2 && ctl.events === 2, "unrelated events still ignored");
}

console.log(n + " checks, " + bad + " failed"); process.exit(bad ? 1 : 0);
