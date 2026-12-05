.pragma library
// Nyxus Suxyn - window-behaviour logic (Q-033). Pure functions, no QML and no compositor, so the rules are
// tested with node (tests/test_winlogic.js) and used by WinCtl / Desktops / Tasks / the not-responding dialog.
//
//   minimise spots   where a window was when it was put away, and what puts it back exactly there
//   focus policy     a new window takes focus, unless you are typing in something else and it is not yours
//   desktops         the list of virtual desktops: add, remove, rename, reorder, auto-clean
//   not responding   the words Hyprland's own dialog is started with, read back into an app and a window

// ── minimise spots ──────────────────────────────────────────────────────────
var PARK = "special:minimized";

// c is one entry of `hyprctl clients -j`. Returns null for a window that is already parked or unusable.
function captureSpot(c) {
    if (!c || !c.address) return null;
    var wn = (c.workspace && c.workspace.name) ? String(c.workspace.name) : "";
    if (wn.indexOf("special") === 0) return null;
    var wid = (c.workspace && typeof c.workspace.id === "number") ? c.workspace.id : 0;
    if (wid < 1) return null;
    var at = c.at || [0, 0], size = c.size || [0, 0];
    return { ws: wid, floating: c.floating === true, x: at[0] | 0, y: at[1] | 0, w: size[0] | 0, h: size[1] | 0,
             mon: (typeof c.monitor === "number") ? c.monitor : -1, fs: c.fullscreen | 0, pinned: c.pinned === true };
}

// What to dispatch to bring a parked window back where it was. `ctx` = { activeWs, hasWs(id), mon (the window's
// monitor now, -1 if unknown), scale-free pixels }. A tiled window goes back to its desktop and the layout
// places it; a floating one gets its exact rectangle back (when its screen is still there).
function restorePlan(addr, spot, ctx) {
    ctx = ctx || {};
    var active = ctx.activeWs > 0 ? ctx.activeWs : 1;
    var target = active, goes = false;
    if (spot && spot.ws > 0 && (!ctx.hasWs || ctx.hasWs(spot.ws) || spot.ws <= 10)) { target = spot.ws; goes = target !== active; }
    var cmds = ["movetoworkspacesilent " + target + ",address:" + addr];
    if (goes) cmds.push("workspace " + target);
    cmds.push("focuswindow address:" + addr);
    if (spot && spot.floating && spot.w > 0 && spot.h > 0 && (spot.mon < 0 || ctx.mon === undefined || ctx.mon < 0 || ctx.mon === spot.mon)) {
        cmds.push("resizewindowpixel exact " + spot.w + " " + spot.h + ",address:" + addr);
        cmds.push("movewindowpixel exact " + spot.x + " " + spot.y + ",address:" + addr);
    }
    cmds.push("bringactivetotop");
    return { target: target, switchesDesktop: goes, cmds: cmds };
}

// The click on a taskbar button, as one decision. `wins` = the app's windows, each { address, mini, focused }.
//   none running            launch
//   one window              minimised -> restore, focused -> minimise, otherwise -> focus
//   several windows         a picker (the caller shows it); `pickerRows` says what each row would do
function clickAction(wins) {
    if (!wins || !wins.length) return { kind: "launch" };
    if (wins.length > 1) return { kind: "picker" };
    var w = wins[0];
    if (w.mini) return { kind: "restore", address: w.address };
    if (w.focused) return { kind: "minimise", address: w.address };
    return { kind: "focus", address: w.address };
}
// A picker row: restore it if parked, minimise it if it is the one you are in, else go to it.
function rowAction(w) {
    if (w.mini) return "restore";
    if (w.focused) return "minimise";
    return "focus";
}

// ── focus policy ────────────────────────────────────────────────────────────
// A new window takes focus (that is what every desktop does). The one exception is focus STEALING: you are
// typing in a window, and something you did not start opens another. "Yours" = started from the shell
// (Start, the bar, a shortcut the shell handles), or by the window you are typing in (a terminal command).
// in.typing   input in the last moment      in.origin   "shell" | "launched" | "focused-app" | "other" | "unknown"
// in.prev     the window that had focus     in.fresh    true when `prev` is a different window than the new one
function openFocus(inp) {
    if (!inp || inp.enabled === false) return { keep: true };
    if (!inp.typing || !inp.prev || !inp.fresh) return { keep: true };
    if (inp.origin === "shell" || inp.origin === "launched" || inp.origin === "focused-app") return { keep: true };
    if (inp.origin === "other") return { keep: false, returnTo: inp.prev };
    return { keep: true };      // unknown: when in doubt the window you asked for is not taken away
}

// From a process chain (child first) decide who started a window. pids: [pid, ppid, ...]
function originOf(chain, shellPid, focusedPid) {
    for (var i = 1; i < chain.length; i++) {
        if (shellPid > 0 && chain[i] === shellPid) return "shell";
        if (focusedPid > 0 && chain[i] === focusedPid) return "focused-app";
    }
    return chain.length > 1 ? "other" : "unknown";
}

// ── the shell's own launches (Q-033 D3/D10) ─────────────────────────────────
// The shell starts apps detached (double fork), so a window it started has PID 1 as its parent and the parent
// chain cannot tell it from a stranger. So the shell writes its launches down instead: { t, hint, pid } where
// hint is what was started (a desktop id, an exec line, a door like "terminal") and pid is filled in by the first
// window that claims it. A window claims a launch when
//   1. the launch was already claimed by this window's program (its second window, a splash then the main one)
//   2. the launch's hint fits the window (class or initial class), within LAUNCH_MS
//   3. kind "launched" only: the newest unclaimed launch within LAUNCH_MS. "launched" means nyxus-win-origin has
//      already found the window's program (or a process up its chain) in the shell's launch dir, so the window
//      really comes from a shell launch; a door such as "terminal" opens whatever app the user chose, whose class
//      the shell cannot know beforehand. A plain new window ("open") never gets this rule: a stranger that opens
//      while a slow app is still starting is not the user's.
// An app that is already running and asks to be brought forward ("urgent": focus_on_activate is off) claims a launch
// ONLY by 1 or 2: the app the user just started, by name. Any other app that pings during someone else's start
// (a chat app, a mail client) only gets its taskbar button lit; it is never raised and gets no keys.
var LAUNCH_MS = 10000;

function hintTokens(h) {
    h = String(h || "").toLowerCase().replace(/\.desktop\b/g, "").trim();
    if (!h) return [];
    var out = [h];
    var first = h.split(/\s+/)[0];
    first = first.substring(first.lastIndexOf("/") + 1);
    if (first && out.indexOf(first) < 0) out.push(first);
    var dot = first.lastIndexOf(".");
    if (dot >= 0 && first.length - dot > 3 && out.indexOf(first.substring(dot + 1)) < 0) out.push(first.substring(dot + 1));
    return out.filter(function (x) { return x.length >= 3; });
}
function hintFits(hint, win) {
    var toks = hintTokens(hint);
    if (!toks.length || !win) return false;
    var names = [win.cls, win.initCls, win.initialClass].map(function (x) { return String(x || "").toLowerCase(); })
                                                         .filter(function (x) { return x.length >= 3; });
    for (var i = 0; i < toks.length; i++)
        for (var j = 0; j < names.length; j++) {
            var t = toks[i], n = names[j];
            if (n === t || n.indexOf(t) >= 0 || t.indexOf(n) >= 0) return true;
            var nd = n.lastIndexOf(".");
            if (nd >= 0 && n.substring(nd + 1) === t) return true;
        }
    return false;
}
// launches: the list (newest last). kind: "open" | "launched" | "urgent". Returns the index of the launch the window
// claims, or -1.
function claimLaunch(launches, win, now, kind) {
    if (!launches || !win) return -1;
    var i, L, age, pid = win.pid | 0;
    for (i = launches.length - 1; i >= 0; i--) {
        L = launches[i]; age = now - L.t;
        if (age < 0 || age > LAUNCH_MS) continue;
        if (pid > 1 && L.pid === pid) return i;
    }
    for (i = launches.length - 1; i >= 0; i--) {
        L = launches[i]; age = now - L.t;
        if (age < 0 || age > LAUNCH_MS || L.pid) continue;
        if (hintFits(L.hint, win)) return i;
    }
    if (kind !== "launched") return -1;
    for (i = launches.length - 1; i >= 0; i--) {
        L = launches[i]; age = now - L.t;
        if (age < 0 || age > LAUNCH_MS || L.pid) continue;
        return i;
    }
    return -1;
}
function pruneLaunches(launches, now) {
    return (launches || []).filter(function (L) { return now - L.t <= 3 * LAUNCH_MS; }).slice(-16);
}

// ── desktops ────────────────────────────────────────────────────────────────
var MAXD = 10;

function _num(v) { v = Number(v); return (isFinite(v) && v >= 1 && v <= MAXD && Math.floor(v) === v) ? v : 0; }
function cleanIds(v) {
    var out = [], seen = {};
    if (!v || !v.length) return [1, 2, 3, 4];
    for (var i = 0; i < v.length; i++) { var n = _num(v[i]); if (n && !seen[n]) { seen[n] = true; out.push(n); } }
    out.sort(function (a, b) { return a - b; });
    return out.length ? out : [1, 2, 3, 4];
}

// The desktops to show. ids = settings `desktop_ids`; counts = { id: windows } from the compositor; active = the
// desktop you are on. A desktop with windows or the one you are on is always shown, even if it was never added.
// With autoclean on, an empty desktop you are not on is dropped from the view (and the caller prunes the store).
function view(ids, counts, active, autoclean) {
    var base = cleanIds(ids), seen = {}, out = [];
    counts = counts || {};
    var i, id;
    for (i = 0; i < base.length; i++) seen[base[i]] = true;
    for (id in counts) { var n = _num(id); if (n && counts[id] > 0) seen[n] = true; }
    if (_num(active)) seen[active] = true;
    for (id in seen) out.push(Number(id));
    out.sort(function (a, b) { return a - b; });
    if (autoclean) {
        var keepFirst = out[0];
        out = out.filter(function (d) { return d === active || (counts[d] || 0) > 0 || d === keepFirst; });
        // the first desktop is only the floor: if another desktop is in use, an empty first one goes too
        if (out.length > 1 && (counts[keepFirst] || 0) === 0 && keepFirst !== active)
            out = out.filter(function (d) { return d !== keepFirst; });
    }
    return out;
}

// the id a new desktop gets, or 0 when all ten exist
function nextId(shown) {
    var seen = {};
    for (var i = 0; i < shown.length; i++) seen[shown[i]] = true;
    for (var n = 1; n <= MAXD; n++) if (!seen[n]) return n;
    return 0;
}

// Remove a desktop: its windows go to its neighbour on the left (on the right when it is the first), the
// way Windows does it. Returns null when it is the last one left.
function removePlan(id, shown, active) {
    if (shown.length < 2 || shown.indexOf(id) < 0) return null;
    var idx = shown.indexOf(id);
    var to = idx > 0 ? shown[idx - 1] : shown[idx + 1];
    return { moveTo: to, switchTo: active === id ? to : 0 };
}

// Reorder: swap two desktops (windows and names). A temporary desktop 99 holds one side's windows meanwhile.
function swapPlan(a, b, addrsA, addrsB) {
    var tmp = 99, cmds = [], i;
    for (i = 0; i < addrsA.length; i++) cmds.push("movetoworkspacesilent " + tmp + ",address:" + addrsA[i]);
    for (i = 0; i < addrsB.length; i++) cmds.push("movetoworkspacesilent " + a + ",address:" + addrsB[i]);
    for (i = 0; i < addrsA.length; i++) cmds.push("movetoworkspacesilent " + b + ",address:" + addrsA[i]);
    return cmds;
}
// neighbour to swap with: dir -1 = left, +1 = right; 0 when already at the end
function neighbour(id, shown, dir) {
    var i = shown.indexOf(id), j = i + dir;
    return (i < 0 || j < 0 || j >= shown.length) ? 0 : shown[j];
}

function cleanName(s) {
    s = String(s === undefined || s === null ? "" : s).replace(/[\u0000-\u001f]/g, " ").replace(/\s+/g, " ").trim();
    return s.length > 24 ? s.slice(0, 24).trim() : s;
}
function label(id, names) {
    var n = names ? cleanName(names[String(id)]) : "";
    return n.length ? n : String(id);
}

// ── not responding ──────────────────────────────────────────────────────────
// Hyprland starts `hyprland-dialog --title "Application Not Responding" --text "<app> ... is not responding..."
// --buttons "Terminate;Wait"` and reads the button name back on stdout. Returns the words found in the text.
function isAnrDialog(args) {
    var t = "";
    for (var i = 0; i < args.length - 1; i++) if (args[i] === "--title") t = String(args[i + 1]);
    return /not responding/i.test(t);
}
function anrText(args) {
    for (var i = 0; i < args.length - 1; i++) if (args[i] === "--text") return String(args[i + 1]);
    return "";
}
// Pick the window the text is about: the one whose class or title the text names, preferring the longest match.
function anrWindow(text, clients) {
    var t = String(text || "").toLowerCase(), best = null, bl = 0;
    for (var i = 0; i < (clients || []).length; i++) {
        var c = clients[i];
        var names = [String(c["class"] || ""), String(c.initialClass || ""), String(c.title || "")];
        for (var k = 0; k < names.length; k++) {
            var n = names[k].toLowerCase();
            if (n.length >= 3 && t.indexOf(n) >= 0 && n.length > bl) { best = c; bl = n.length; }
        }
    }
    return best;
}
// The not-responding veil dims the frozen window in place. It is a layer drawn over the window's rectangle, so it
// is only right when that rectangle shows the frozen window: the window is on the desktop its screen shows, not
// parked, and no other window sits on top of any part of it. Otherwise the veil would dim (and swallow clicks on)
// a window that has nothing to do with it, so it is left out and the card says where the app is instead.
// Stacking as Hyprland draws it: fullscreen over everything, floating over tiled, the more recently focused
// floating window over the other (focusId: 0 = focused now). w/wins as WinCtl.wins, mon as WinCtl.mons[i].
function _over(o, w) {
    if (w.fs) return false;
    if (o.fs) return true;
    if (o.floating !== w.floating) return o.floating === true;
    return o.focusId >= 0 && o.focusId < w.focusId;
}
function _overlaps(a, b) {
    return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
}
// A special workspace (the scratchpad, Super+S) shown on that screen is drawn over every window on it, full screen
// included: a window of it on top of any part of the frozen one means no veil (Q-033c-fix defect 3). mon.special is
// the name of the special workspace the screen shows ("" = none); a monitor record without it (not known) counts any
// special window on that screen as shown, so the veil errs towards leaving well alone.
function _specialShown(o, w, mon) {
    if (!o.special || o.mini || o.address === w.address) return false;
    if (mon && typeof mon.special === "string") {
        var n = mon.special;
        if (n === "") return false;
        var on = String(o.wsName || "");
        if (on !== "" && on !== n && on !== "special:" + n && "special:" + on !== n) return false;
    } else if (o.mon !== w.mon) return false;
    return true;
}
function veilFits(w, wins, mon) {
    if (!w || w.mini || w.special || w.w <= 0 || w.h <= 0) return false;
    if (mon && mon.wsId && w.wsId !== mon.wsId && !w.pinned) return false;
    for (var i = 0; i < (wins || []).length; i++) {
        var o = wins[i];
        if (!o || o.address === w.address || o.mini) continue;
        if (o.special) {
            if (_specialShown(o, w, mon) && _overlaps(o, w)) return false;
            continue;
        }
        var sameDesk = o.wsId === w.wsId || (o.pinned && o.mon === w.mon);
        if (!sameDesk) continue;
        if (_over(o, w) && _overlaps(o, w)) return false;
    }
    return true;
}
