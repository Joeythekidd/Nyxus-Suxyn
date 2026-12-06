.pragma library
// LauncherActions — what Start's search offers besides apps, settings and files (Q-037 / audit 1.11, #19):
//   ACTIONS   Lock, Sleep, Sign out, Restart, Shut down, Wi-Fi, Do Not Disturb, Screenshot, Clipboard history,
//             Emoji, Task View, Keyboard shortcuts. A toggle names what it will DO ("Turn Wi-Fi off"), never
//             its state. The ones that end the session (sign out / restart / shut down) go through
//             Bus.requestSessionEnd, which asks again with the list of open apps, so typing "shut" and
//             pressing Enter can never power the machine off by itself.
//   WINDOWS   open windows whose title or app matches: Enter brings that window forward.
//   WEB       the last row of a search: look it up in the browser. Nothing is sent anywhere until Enter.
//             (the words always go into a search URL; see webRow / webUrl)
// Pure functions (no I/O); tests/test_launcher_actions.js.

// state: { wifiOn, dnd } (booleans). Order = the order they are listed when equally good matches.
function actions(state) {
    var s = state || {};
    return [
        { id: "lock",       name: "Lock",                glyph: "lock",     keys: "lock screen secure win+l away" },
        { id: "sleep",      name: "Sleep",               glyph: "moon",     keys: "suspend standby" },
        { id: "logout",     name: "Sign out",            glyph: "logout",   keys: "log out logoff switch user end session" },
        { id: "restart",    name: "Restart",             glyph: "refresh",  keys: "reboot" },
        { id: "shutdown",   name: "Shut down",           glyph: "power",    keys: "power off turn off poweroff" },
        { id: "wifi",       name: s.wifiOn ? "Turn Wi-Fi off" : "Turn Wi-Fi on", glyph: "wifi",
          keys: "wifi wi-fi wireless network internet connection" },
        { id: "dnd",        name: s.dnd ? "Turn Do Not Disturb off" : "Turn Do Not Disturb on", glyph: "bell-off",
          keys: "dnd quiet focus notifications silence mute" },
        { id: "screenshot", name: "Take a screenshot",   glyph: "img",      keys: "capture snip screen grab region print" },
        { id: "clipboard",  name: "Clipboard history",   glyph: "clip",     keys: "paste copied copy" },
        { id: "emoji",      name: "Emoji and symbols",   glyph: "star",    keys: "emoticon smiley symbol picker" },
        { id: "taskview",   name: "Task View",           glyph: "win",      keys: "windows desktops switch overview workspaces" },
        { id: "shortcuts",  name: "Keyboard shortcuts",  glyph: "kb",       keys: "keys cheat sheet hotkeys bindings help" }
    ].map(function (a) { a.kind = "action"; a.exec = "@act:" + a.id; a.sub = ""; return a; });
}

// 0 = name starts with the query, 1 = a word of the name does, 2 = the name contains it, 3 = a keyword does,
// -1 = no match.
function score(name, keys, q) {
    var n = String(name).toLowerCase(), k = String(keys || "").toLowerCase();
    if (n.indexOf(q) === 0) return 0;
    if ((" " + n).indexOf(" " + q) >= 0) return 1;
    if (n.indexOf(q) >= 0) return 2;
    if ((" " + k).indexOf(" " + q) >= 0) return 3;
    return -1;
}

// The actions that match q, best first. One character is too vague to offer a power action for.
function matchActions(q, state) {
    q = String(q || "").trim().toLowerCase();
    if (q.length < 2) return [];
    var out = [], all = actions(state);
    for (var i = 0; i < all.length; i++) {
        var sc = score(all[i].name, all[i].keys, q);
        if (sc < 0) continue;
        all[i].sc = sc;
        // D9: Sleep fires on Enter only when the WHOLE word was typed ("sleep" / "suspend"). A part of it ("sl",
        // "standby", "sus") arms it instead and a second Enter (or click) puts the machine to sleep.
        if (all[i].id === "sleep" && q !== "sleep" && q !== "suspend") { all[i].exec = "@act:sleep?"; all[i].confirm = true; }
        out.push({ sc: sc, i: i, a: all[i] });
    }
    out.sort(function (x, y) { return (x.sc - y.sc) || (x.i - y.i); });
    return out.map(function (r) { return r.a; });
}

// windows: [{ address, title, app }] -> the rows that match q (title or app), best first, at most `cap`.
function matchWindows(q, windows, cap) {
    q = String(q || "").trim().toLowerCase();
    if (q.length < 2) return [];
    var out = [];
    for (var i = 0; i < windows.length; i++) {
        var w = windows[i], t = String(w.title || ""), a = String(w.app || "");
        if (!t.length && !a.length) continue;
        var sc = Math.min(score(t, "", q) < 0 ? 9 : score(t, "", q), score(a, "", q) < 0 ? 9 : score(a, "", q) + 1);
        if (sc >= 9) continue;
        out.push({ sc: sc, i: i, r: { kind: "window", sc: sc, name: t.length ? t : a, sub: a, glyph: "window",
                                      exec: "@win:" + w.address, keys: a, address: w.address } });
    }
    out.sort(function (x, y) { return (x.sc - y.sc) || (x.i - y.i); });
    return out.slice(0, cap || 4).map(function (r) { return r.r; });
}

// The web row: ONE for every search (aud-C2's no-match row and Q-037's last row are this same row). Its exec is
// "@web:" + the words as typed; Launcher.launch("@web:...") is the ONE handler and it never opens the words
// themselves: it hands webArgv(words) = ["xdg-open", webUrl(words)] (a fixed https search address, the words
// percent-encoded) to the default browser, argv only. So "file:///etc/passwd" or "javascript:..." typed into Start is a search for that text, nothing else.
// minLen: the shortest query that gets the row (2 for the last row of a search, 1 when nothing else matched).
function webRow(q, label, minLen) {
    var t = String(q || "").trim();
    if (t.length < (minLen || 2) || t.charAt(0) === ">") return null;
    return { kind: "web", name: label ? String(label).replace("%1", t) : t, icon: "web-browser", sub: "", keys: "",
             exec: "@web:" + t };
}
// Head #77: https only, EVERY character but A-Z a-z 0-9 _ . - ~ percent-encoded (Python's quote(safe='')), handed
// to the default browser as an argv list (xdg-open URL): no shell anywhere on the way.
var SEARCH_URL = "https://duckduckgo.com/?q=";
function quoteAll(s) {
    return encodeURIComponent(String(s)).replace(/[!'()*]/g, function (c) {
        return "%" + c.charCodeAt(0).toString(16).toUpperCase();
    });
}
function webUrl(words) { return SEARCH_URL + quoteAll(words === undefined || words === null ? "" : words); }
// The argv that opens the search; [] when the address would not be a plain https search address.
function webArgv(words) {
    var u = webUrl(words);
    return (u.indexOf("https://") === 0 && /^[A-Za-z0-9_.~%-]*$/.test(u.substring(SEARCH_URL.length))) ? ["xdg-open", u] : [];
}

// Start's pins (settings key start_pins: the command of each pin, in order). The file is hand-editable, so the
// value is checked before it is used (Q-037 D7): only a real array counts, only its string entries are kept
// (blank ones dropped), and a command listed twice is kept once. Anything else (an object, a string, a number,
// or an array with no usable entry) is a bad value and Start shows the default pins. An EMPTY array is a real
// choice (everything unpinned) and stays empty.
function sanitizePins(v, defaults) {
    var def = Array.prototype.slice.call(defaults || [], 0);
    if (!Array.isArray(v)) return def;
    var out = [], seen = {};
    for (var i = 0; i < v.length; i++) {
        var x = v[i];
        if (typeof x !== "string" || !x.trim().length || seen["k" + x]) continue;
        seen["k" + x] = true;
        out.push(x);
    }
    return (v.length > 0 && out.length === 0) ? def : out;
}

// start-allapps: the program a launcher really starts, from its argv (a desktop entry's Exec, split). `env` and
// its options / NAME=value settings, and leading NAME=value settings, are skipped: "env GDK_BACKEND=x11 steam %U"
// starts steam, so it is steam that must be installed. Anything else is the first word itself.
function realProgram(argv) {
    var a = [];
    for (var k = 0; argv && k < argv.length; k++) a.push(String(argv[k]));
    var i = 0, ASSIGN = /^[A-Za-z_][A-Za-z0-9_]*=/;
    var base = function (w) { var j = w.lastIndexOf("/"); return j >= 0 ? w.substring(j + 1) : w; };
    if (a.length && base(a[0]) === "env") {
        i = 1;
        while (i < a.length) {
            if (a[i] === "-u" || a[i] === "--unset" || a[i] === "-C" || a[i] === "--chdir") i += 2;
            else if (a[i] === "--") { i++; break; }
            else if (a[i].charAt(0) === "-" || ASSIGN.test(a[i])) i++;
            else break;
        }
    }
    while (i < a.length && ASSIGN.test(a[i])) i++;
    return i < a.length ? a[i] : (a.length ? a[0] : "");
}
