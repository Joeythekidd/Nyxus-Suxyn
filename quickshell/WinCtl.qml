pragma Singleton
// Nyxus Suxyn — WINDOW CONTROL. One place that knows every window by its Hyprland ADDRESS.
// (audit batch 3, 2026-12-02: A2 Alt+Tab, A6 edge snapping, A7 remembered position, B-F5 window by address)
//
// What lives here
//   • the window list           `wins` / `byAddr` — a fresh `clients` snapshot (address, class, title, desktop,
//                               monitor, geometry, floating, maximised, pinned), re-read on window events
//   • most-recently-used order  `mru` (from the compositor's own focus events) — Alt+Tab reads it
//   • actions by address        focus / close / minimise / maximise / pin / move to desktop / exact geometry
//   • window ownership          an AppWindow `claim()`s the address of its own toplevel, so its title-bar
//                               actions and its state never depend on the (translated, changing) title
//   • snapping                  halves, quarters, maximise, free layout cells; the pre-snap size comes back
//                               when the window is un-snapped; the Windows Super+Arrow state machine
//   • Snap Assist               a window was snapped and there is room beside it: which space is left and which
//                               windows could go there (SnapLayouts.qml shows them)
//   • Snap Groups               windows snapped side by side belong together until one is moved away: going to one
//                               of them brings the others up with it, and Task View has the group as one card
//   • drag-to-edge              while the left button is down and a window is really being moved, the pointer
//                               at a screen edge arms a zone (`preview`), the drop snaps the window there
//   • remembered positions      per app, per monitor, in ~/.config/nyxus/winpos.json
//   • title bars (WinDeco)       2026-12-04: `wins` keeps the compositor's STACKING order (bottom first), each
//                               window says whether it is on screen (`vis`), and a window that wears a Nyxus
//                               title bar snaps and maximises BELOW that bar (`topInset`)
//
// How it talks to the compositor
//   Reads go over Hyprland's request socket directly (`ask`), one short-lived socket per request and NO
//   processes; writes go through HyprCompat.dispatch. Nothing polls while idle: the snapshot is re-read on
//   window events only, and the pointer is sampled only while the left button is held (≈30 Hz).
//   Without Hyprland (the sealed test compositor) everything here is inert and nothing errors.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Singleton {
    id: ctl

    // ── switches (Settings › Windows) ────────────────────────────────────
    readonly property bool snapDragOn:    SettingsStore.boolValue("win_snap_drag", true)
    readonly property bool snapLayoutsOn: SettingsStore.boolValue("win_snap_layouts", true)
    readonly property bool snapAssistOn:  SettingsStore.boolValue("win_snap_assist", true)
    readonly property bool snapGroupsOn:  SettingsStore.boolValue("win_snap_groups", true)
    readonly property bool rememberOn:    SettingsStore.boolValue("win_remember", true)
    // classes whose position is never restored (comma separated), e.g. games that place themselves
    readonly property var rememberSkip: String(SettingsStore.stringValue("win_remember_skip", ""))
        .split(",").map(function (s) { return s.trim().toLowerCase(); }).filter(function (s) { return s.length > 0; })

    readonly property bool haveHypr: String(Hyprland.requestSocketPath || "") !== ""

    // a key bound to `global, nyxus:<name>` went down or up (shell.qml says what each one does)
    signal shellKey(string name, bool down)

    // ── the snapshot ─────────────────────────────────────────────────────
    property var wins: []          // [{ address, cls, initCls, title, wsId, wsName, mon, x, y, w, h, floating, fs, pinned, pid, focusId, mini }]
    property var byAddr: ({})
    property var mons: []          // [{ id, name, x, y, w, h, wx, wy, ww, wh, focused, wsId }]  (logical px; w* = work area)
    property var mru: []           // addresses, most recently focused first
    property string activeAddr: ""
    property bool firstSync: false
    property int syncs: 0

    function addr(a) {
        a = String(a || "");
        return (a.length && a.indexOf("0x") !== 0) ? "0x" + a : a;
    }
    function win(a) { return ctl.byAddr[ctl.addr(a)] || null; }
    function topFor(a) {            // the Quickshell HyprlandToplevel (its `.wayland` is the picture source)
        var all = (Hyprland.toplevels && Hyprland.toplevels.values) ? Hyprland.toplevels.values : [];
        var want = String(a || "").replace(/^0x/, "");
        for (var i = 0; i < all.length; i++)
            if (String(all[i].address || "").replace(/^0x/, "") === want)
                return all[i];
        return null;
    }
    function monById(id) {
        for (var i = 0; i < ctl.mons.length; i++)
            if (ctl.mons[i].id === id) return ctl.mons[i];
        return ctl.mons.length ? ctl.mons[0] : null;
    }
    function monAt(x, y) {
        for (var i = 0; i < ctl.mons.length; i++) {
            var m = ctl.mons[i];
            if (x >= m.x && x < m.x + m.w && y >= m.y && y < m.y + m.h) return m;
        }
        return null;
    }
    function monOfWin(w) {
        if (!w) return null;
        return ctl.monAt(w.x + w.w / 2, w.y + w.h / 2) || ctl.monById(w.mon);
    }
    function focusedMon() {
        for (var i = 0; i < ctl.mons.length; i++)
            if (ctl.mons[i].focused) return ctl.mons[i];
        return ctl.mons.length ? ctl.mons[0] : null;
    }

    // ── asking Hyprland: one socket per request, the reply is the whole answer ──
    property int asks: 0
    Component {
        id: askC
        Socket {
            id: s
            property string req: ""
            property var cb: null
            property string buf: ""
            property bool sent: false
            property bool done: false
            path: Hyprland.requestSocketPath
            parser: SplitParser {
                splitMarker: ""
                onRead: function (d) {
                    s.buf += d;
                    // Every reply asked for here is one JSON value. Once it is whole, hang up first: waiting for
                    // the compositor to close the socket logs a "peer closed" warning for every single request.
                    if (!s.done && s.whole()) { s.connected = false; s.finish(); }
                }
            }
            function whole() {
                var t = s.buf.trim(), n = t.length;
                if (n < 2) return false;
                var a = t.charAt(0), z = t.charAt(n - 1);
                if (!((a === "{" && z === "}") || (a === "[" && z === "]"))) return false;
                try { JSON.parse(t); return true; } catch (e) { return false; }
            }
            onConnectionStateChanged: {
                if (s.connected && !s.sent) { s.sent = true; s.write(s.req); s.flush(); }
                else if (!s.connected && s.sent) s.finish();
            }
            onError: function (e) { s.finish(); }
            function finish() {
                if (s.done) return;
                s.done = true;
                var f = s.cb; s.cb = null;
                try { if (f) f(s.buf); } catch (e) { console.warn("[WinCtl] reply handler: " + e); }
                s.destroy(400);
            }
            property Timer guard: Timer { interval: 1200; running: true; onTriggered: s.finish() }
        }
    }
    function ask(req, cb) {
        if (!ctl.haveHypr) { if (cb) cb(""); return; }
        ctl.asks++;
        askC.createObject(ctl, { req: req, cb: cb || null, connected: true });
    }
    function _json(t) {
        try { return JSON.parse(String(t || "")); } catch (e) { return null; }
    }
    function d(cmd) { if (ctl.haveHypr) HyprCompat.dispatch(cmd); }

    // ── sync: monitors + clients, then everyone who asked for fresh data ──
    property bool syncBusy: false
    property bool syncAgain: false
    property var _waitNow: []
    property var _waitNext: []
    function sync(cb) {
        if (!ctl.haveHypr) { if (cb) cb(); return; }
        if (ctl.syncBusy) {
            if (cb) ctl._waitNext.push(cb);
            ctl.syncAgain = true;
            return;
        }
        if (cb) ctl._waitNow.push(cb);
        ctl.syncBusy = true;
        ctl.ask("j/monitors", function (mt) {
            ctl._ingestMons(ctl._json(mt));
            ctl.ask("j/clients", function (ct) {
                ctl._clientsText = String(ct || "");
                ctl._ingestClients(ctl._json(ct));
                ctl.syncBusy = false;
                ctl.syncs++;
                var run = ctl._waitNow; ctl._waitNow = ctl._waitNext; ctl._waitNext = [];
                for (var i = 0; i < run.length; i++) {
                    try { run[i](); } catch (e) { console.warn("[WinCtl] after sync: " + e); }
                }
                if (ctl.syncAgain || ctl._waitNow.length) { ctl.syncAgain = false; ctl.sync(); }
            });
        });
    }
    Timer { id: syncSoon; interval: 25; onTriggered: ctl.sync() }
    function touch() { syncSoon.restart(); }
    // The compositor sends NO event when a window is resized or moved by its own program (a terminal changing
    // its font size, a player loading a video) or by a keyboard dispatcher. `recheck` asks for the window list
    // and does nothing at all when the reply is byte-for-byte what it was (the usual case): no parsing, no
    // bindings touched. WinDeco calls it a few times a second ONLY while a Nyxus title bar is on screen.
    property string _clientsText: ""
    property int rechecks: 0
    property int recheckHits: 0
    function recheck() {
        if (!ctl.haveHypr || ctl.syncBusy || ctl._recheckBusy) return;
        ctl._recheckBusy = true;
        ctl.rechecks++;
        ctl.ask("j/clients", function (ct) {
            ctl._recheckBusy = false;
            var t = String(ct || "");
            if (t === ctl._clientsText || t.length < 2) return;
            ctl.recheckHits++;
            ctl.sync();
        });
    }
    property bool _recheckBusy: false
    // perf2 12-06: a window TITLE change (terminal spinners, media tabs: several a second) only needs the list
    // refreshed eventually, not a two-socket sync each time. Coalesced to one sync per 400 ms; focus,
    // open/close, move and workspace events still use the 25 ms path.
    Timer { id: syncTitle; interval: 400; onTriggered: ctl.touch() }
    function touchTitle() { if (!syncTitle.running) syncTitle.start(); }

    function _ingestMons(arr) {
        if (!arr || !arr.length) return;
        var out = [];
        for (var i = 0; i < arr.length; i++) {
            var m = arr[i];
            if (!m || m.disabled === true) continue;
            var sc = (typeof m.scale === "number" && m.scale > 0) ? m.scale : 1;
            var turned = (typeof m.transform === "number") && (m.transform % 2 === 1);
            var pw = turned ? m.height : m.width, ph = turned ? m.width : m.height;
            var w = Math.round(pw / sc), h = Math.round(ph / sc);
            var r = (m.reserved && m.reserved.length === 4) ? m.reserved : [0, 0, 0, 0];   // left, top, right, bottom
            out.push({
                id: m.id, name: String(m.name || ""), x: m.x | 0, y: m.y | 0, w: w, h: h,
                wx: (m.x | 0) + r[0], wy: (m.y | 0) + r[1], ww: w - r[0] - r[2], wh: h - r[1] - r[3],
                focused: m.focused === true,
                wsId: (m.activeWorkspace && typeof m.activeWorkspace.id === "number") ? m.activeWorkspace.id : 0,
                special: (m.specialWorkspace && m.specialWorkspace.name) ? String(m.specialWorkspace.name) : ""
            });
        }
        ctl.mons = out;
    }

    property var _known: ({})       // addr -> first seen (ms)
    property var _settled: ({})     // addr -> true once its opening position is decided (only then is it remembered)
    function _ingestClients(arr) {
        if (!arr) return;
        var out = [], map = {}, now = Date.now();
        var act = "", best = 1e9;
        for (var i = 0; i < arr.length; i++) {
            var c = arr[i];
            if (!c || c.mapped === false) continue;
            var a = ctl.addr(c.address);
            if (!a) continue;
            var ws = c.workspace || {};
            var wsName = String(ws.name || "");
            var w = {
                address: a,
                cls: String(c["class"] || ""),
                initCls: String(c.initialClass || c["class"] || ""),
                title: String(c.title || "").trim(),
                initTitle: String(c.initialTitle || ""),
                wsId: (typeof ws.id === "number") ? ws.id : 0,
                wsName: wsName,
                mini: wsName.indexOf("special:minimized") === 0,
                special: wsName.indexOf("special") === 0,
                mon: (typeof c.monitor === "number") ? c.monitor : 0,
                x: c.at ? (c.at[0] | 0) : 0, y: c.at ? (c.at[1] | 0) : 0,
                w: c.size ? (c.size[0] | 0) : 0, h: c.size ? (c.size[1] | 0) : 0,
                floating: c.floating === true,
                fs: (typeof c.fullscreen === "number") ? c.fullscreen : (c.fullscreen ? 2 : 0),
                pinned: c.pinned === true,
                pid: c.pid | 0,
                focusId: (typeof c.focusHistoryID === "number") ? c.focusHistoryID : 999,
                xw: c.xwayland === true,
                // on screen right now (not faded out under a full-screen window, not a hidden group member)
                vis: c.visible !== false && c.hidden !== true,
                z: i                    // the compositor lists windows bottom-most first
            };
            out.push(w);
            map[a] = w;
            if (w.focusId >= 0 && w.focusId < best) { best = w.focusId; act = a; }
            if (ctl._known[a] === undefined) {
                ctl._known[a] = now;
                // windows that were already there when the shell started are where the user left them
                if (!ctl.firstSync) ctl._settled[a] = true;
            }
        }
        // forget closed windows
        var k;
        for (k in ctl._known) if (!map[k]) {
            delete ctl._known[k]; delete ctl._settled[k]; delete ctl._normal[k];
            if (ctl.snapRec[k]) ctl._dropSnap(k);
            if (ctl.owners[k]) ctl._unbind(k);
        }
        ctl.wins = out;
        ctl.byAddr = map;
        ctl.activeAddr = act;
        // MRU: what the focus events gave us, then whatever is left in the compositor's own focus order
        var seen = {}, order = [];
        for (i = 0; i < ctl.mru.length; i++)
            if (map[ctl.mru[i]] && !seen[ctl.mru[i]]) { seen[ctl.mru[i]] = true; order.push(ctl.mru[i]); }
        var rest = out.filter(function (x) { return !seen[x.address]; });
        rest.sort(function (p, q) { return p.focusId - q.focusId; });
        for (i = 0; i < rest.length; i++) order.push(rest[i].address);
        ctl.mru = order;
        ctl.firstSync = true;

        ctl._resolveClaims(now);
        ctl._placeOpened(now);
        ctl._checkSnaps();
        ctl._remember(now);
    }

    // ── compositor events ────────────────────────────────────────────────
    property int events: 0
    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            var n = String(ev.name || ""), dt = String(ev.data || "");
            switch (n) {
            case "activewindowv2": {
                var a = ctl.addr(dt.trim());
                if (a.length > 2) {
                    ctl.mru = [a].concat(ctl.mru.filter(function (x) { return x !== a; }));
                    ctl.activeAddr = a;
                    ctl.touch();
                }
                break;
            }
            case "openwindow": {
                var p = dt.split(",");
                var oa = ctl.addr(p[0]);
                ctl._opened[oa] = { cls: String(p[2] || ""), title: p.slice(3).join(","), t: Date.now() };
                if (String(p[2] || "").toLowerCase() === "org.quickshell")
                    ctl._claimFor(oa, p.slice(3).join(","));
                ctl.touch();
                break;
            }
            case "minimized": {
                // a program (or a taskbar) asked for this window to be minimised: do what Super+M does
                var mp = dt.split(",");
                if (mp.length >= 2 && mp[1].trim() === "1") ctl.minimise(mp[0]);
                break;
            }
            case "windowtitlev2":
                ctl.touchTitle();
                break;
            case "closewindow":
            case "movewindowv2":
            case "fullscreen":
            case "pin":
            case "changefloatingmode":
            case "workspacev2":
            case "focusedmonv2":
            case "moveworkspacev2":
                ctl.touch();
                break;
            case "monitorremoved":
                // the screens that stay may have a hole between them now: plan again
                ctl._settleGaps = true;
                settleWait.restart();
                ctl.touch();
                break;
            case "monitoraddedv2":
                // a screen was plugged in (ID,NAME,DESCRIPTION): settle its scale once it is up (decision 37)
                ctl.settleNewScreen(dt);
                ctl.touch();
                break;
            default:
                return;
            }
            ctl.events++;
        }
    }
    Component.onCompleted: { ctl._loadStore(); ctl.sync(); }

    // ── a screen just plugged in: scale (head decision 37) ───────────────
    // The catch-all monitor rule gives a new screen `auto` scale. A screen that reports no physical
    // size (0 x 0 mm, as some TVs, projectors and AV receivers do) gets 100% instead, the way Windows
    // treats a 1080p TV. The helper leaves a screen with a saved line alone: a Keep always wins.
    // Names wait in a queue, so a dock that adds two screens within the wait settles both; the planner gets
    // them in one call. Once at start (_settleAll) it also looks at every screen that is already on, so a TV
    // that was plugged in before sign-in (or before a shell restart) gets the same rule.
    property var _settleQueue: []
    property bool _settleAll: true
    property bool _settleGaps: false        // a screen went away: close the place it had
    property bool _settleWarned: false
    function settleNewScreen(data) {
        var p = String(data || "").split(",");
        var name = p.length >= 2 ? String(p[1]).trim() : "";
        if (name === "")
            return;
        if (ctl._settleQueue.indexOf(name) < 0)
            ctl._settleQueue = ctl._settleQueue.concat([name]);
        settleWait.restart();
    }
    // emitted when a settle pass has finished (it may have changed a scale or a place): an open
    // Settings > Display page reads the screens again, or it would still show the 2x it saw at the plug
    signal screensSettled()
    property double _settleStarted: 0
    // what the running pass was given: if it is stopped at 15 s these go back in the queue (Q-010c N2)
    property var _settleInflight: []
    property bool _settleInflightAll: false
    property bool _settleInflightGaps: false
    // stop a pass that has run 15 s and put its screens back at the front of the queue (Q-010c N2)
    function _settleStopHung() {
        console.warn("WinCtl: new-screen scale: the last pass took over 15 s; stopping it and queueing its screens again");
        settleProc.running = false;
        // its screens were not finished: they go back in front of the queue so this pass (or the next) handles them
        var back = ctl._settleInflight.slice();
        for (var q = 0; q < ctl._settleQueue.length; q++)
            if (back.indexOf(ctl._settleQueue[q]) < 0) back.push(ctl._settleQueue[q]);
        ctl._settleQueue = back;
        if (ctl._settleInflightAll) ctl._settleAll = true;
        if (ctl._settleInflightGaps) ctl._settleGaps = true;
        ctl._settleInflight = [];
        ctl._settleInflightAll = false;
        ctl._settleInflightGaps = false;
    }
    function _settleRun() {
        if (!ctl._settleAll && !ctl._settleGaps && ctl._settleQueue.length === 0)
            return;
        if (settleProc.running) {
            // the last pass is still going: look again after the wait (onExited also does). A pass takes
            // well under a second; one that hangs for 15 s is stopped so new screens are never stuck behind it.
            if (Date.now() - ctl._settleStarted < 15000) {
                settleWait.restart();
                return;
            }
            ctl._settleStopHung();
        }
        var args = ["nyxus-monitor-plan", "--apply"];
        if (ctl._settleAll)
            args.push("--settle-all");
        if (ctl._settleGaps)
            args.push("--close-gaps");
        if (ctl._settleQueue.length > 0)
            args = args.concat(["--settle-new"], ctl._settleQueue);
        console.info("WinCtl: new-screen scale: " + [ctl._settleAll ? "every screen" : "", ctl._settleGaps ? "a screen went away" : "",
                                                              ctl._settleQueue.join(" ")].filter(function (s) { return s !== ""; }).join(" + "));
        ctl._settleInflight = ctl._settleQueue.slice();
        ctl._settleInflightAll = ctl._settleAll;
        ctl._settleInflightGaps = ctl._settleGaps;
        ctl._settleAll = false;
        ctl._settleGaps = false;
        ctl._settleQueue = [];
        ctl._settleStarted = Date.now();
        settleProc.command = ["env", "PATH=" + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin") + ":" + Quickshell.env("PATH")]
                             .concat(args);
        settleProc.running = true;
        settleWatch.restart();
    }
    // Q-010c D1: re-check a hung pass on a timer, so it is stopped and run again even when no other screen is plugged in
    Timer {
        id: settleWatch
        interval: 15000
        onTriggered: {
            if (!settleProc.running) return;
            ctl._settleStopHung();
            ctl._settleRun();
        }
    }
    Timer { id: settleWait; interval: 900; running: true; onTriggered: ctl._settleRun() }
    Process {
        id: settleProc
        onExited: function (code) {
            console.info("WinCtl: new-screen scale: pass done (" + code + ")");
            ctl.screensSettled();
            if (ctl._settleQueue.length > 0 || ctl._settleGaps) settleWait.restart();
        }
        stderr: StdioCollector { onStreamFinished: {
            var t = String(this.text).trim();
            if (t === "" || ctl._settleWarned) return;
            ctl._settleWarned = true;            // once per session: an old planner must not fill the log
            console.warn("WinCtl: new-screen scale: " + t);
        } }
    }

    // ── ownership: which address is which AppWindow ──────────────────────
    property var owners: ({})       // addr -> AppWindow
    property var _claims: []        // [{ win, title, t }] windows that became visible and wait for their address
    function claim(appWin) {
        if (!appWin || !ctl.haveHypr) return;
        ctl._claims = ctl._claims.filter(function (c) { return c.win !== appWin; });
        ctl._claims.push({ win: appWin, title: String(appWin.title || "").trim(), t: Date.now() });
        claimNudge.restart();
    }
    function release(appWin) {
        ctl._claims = ctl._claims.filter(function (c) { return c.win !== appWin; });
        for (var k in ctl.owners)
            if (ctl.owners[k] === appWin) ctl._unbind(k);
    }
    function _unbind(a) {
        var w = ctl.owners[a];
        delete ctl.owners[a];
        if (w && w.hyprAddress === a) w.hyprAddress = "";
    }
    function _bind(a, appWin) {
        ctl.owners[a] = appWin;
        appWin.hyprAddress = a;
        ctl._claims = ctl._claims.filter(function (c) { return c.win !== appWin; });
    }
    // the open event names the address, class and title of the new toplevel: first waiting window with that title
    function _claimFor(a, title) {
        title = String(title || "").trim();
        for (var i = 0; i < ctl._claims.length; i++)
            if (ctl._claims[i].title === title) { ctl._bind(a, ctl._claims[i].win); return true; }
        return false;
    }
    // …and if the event was missed (shell started with the window up), match on the snapshot instead
    function _resolveClaims(now) {
        if (!ctl._claims.length) return;
        var left = [];
        for (var i = 0; i < ctl._claims.length; i++) {
            var c = ctl._claims[i], got = "";
            if (!c.win || !c.win.visible) continue;
            var title = String(c.win.title || "").trim();
            if (now - c.t >= 120) {
                var newest = -1;
                for (var k = 0; k < ctl.wins.length; k++) {
                    var w = ctl.wins[k];
                    if (w.cls.toLowerCase() !== "org.quickshell" || ctl.owners[w.address]) continue;
                    if (w.title !== title && w.initTitle !== title && w.title !== c.title) continue;
                    if ((ctl._known[w.address] || 0) > newest) { newest = ctl._known[w.address] || 0; got = w.address; }
                }
            }
            if (got) ctl._bind(got, c.win);
            else if (now - c.t < 4000) left.push(c);
        }
        ctl._claims = left;
        if (left.length) claimNudge.restart();
    }
    Timer { id: claimNudge; interval: 160; onTriggered: ctl.sync() }

    // ── actions, always by address ───────────────────────────────────────
    function focus(a) {
        a = ctl.addr(a);
        var w = ctl.byAddr[a];
        if (!a) return;
        ctl._withGroup(a);
        if (w && w.special) {
            // parked (minimised) or on a scratchpad: bring it to the desktop you are on
            var m = ctl.focusedMon();
            ctl.d("movetoworkspacesilent " + (m && m.wsId > 0 ? m.wsId : "+0") + ",address:" + a);
        }
        ctl.d("focuswindow address:" + a);
        ctl.d("bringactivetotop");
        ctl.touch();
    }
    function close(a) {
        a = ctl.addr(a);
        if (a) { ctl.d("closewindow address:" + a); ctl.touch(); }
    }
    function minimise(a) {
        a = ctl.addr(a);
        if (!a) return;
        ctl.d("movetoworkspacesilent special:minimized,address:" + a);
        // the compositor can leave the keyboard with the window that has just gone: hand it to the last one in sight
        ctl.sync(function () {
            ctl.ask("j/activewindow", function (t) {
                var w = ctl._json(t), m = ctl.focusedMon();
                if (!m || !w || ctl.addr(w.address) !== a || !w.workspace || String(w.workspace.name).indexOf("special") !== 0) return;
                var next = ctl.mru.filter(function (x) { var o = ctl.byAddr[x]; return x !== a && o && !o.special && o.vis && o.wsId === m.wsId; })[0];
                if (next) ctl.d("focuswindow address:" + next);
            });
        });
    }
    // the key: the window you are in, read fresh
    function minimiseActive() {
        ctl.ask("j/activewindow", function (t) {
            var w = ctl._json(t);
            if (w && w.address) ctl.minimise(w.address);
        });
    }
    // Alt+Tab with the switcher switched off
    function cycle(dir) {
        ctl.d(dir < 0 ? "cyclenext prev" : "cyclenext");
        ctl.d("bringactivetotop");
    }
    // in front of every other window, without giving it the keyboard (0.57 has no checked translation: left alone)
    function raise(a) {
        if (!HyprCompat.lua) ctl.d("alterzorder top,address:" + ctl.addr(a));
    }
    function toDesktop(a, n) {
        a = ctl.addr(a);
        if (a) { ctl.d("movetoworkspacesilent " + String(n) + ",address:" + a); ctl.touch(); }
    }
    // maximise is the compositor's own state (fullscreen mode 1: fills the work area, keeps the bar)
    function setMax(a, on) {
        a = ctl.addr(a);
        var w = ctl.byAddr[a];
        if (!a) return;
        if (w && ((w.fs === 1) === on) && w.fs !== 2) return;
        if (ctl.activeAddr !== a) ctl.d("focuswindow address:" + a);
        if (HyprCompat.lua) {
            if (!w || (w.fs !== 0) !== on) ctl.d("fullscreen 1");
        } else {
            if (w && w.fs === 2 && on) ctl.d("fullscreen 0 unset");
            ctl.d("fullscreen 1 " + (on ? "set" : "unset"));
        }
        ctl.touch();
    }
    function toggleMax(a) {
        a = ctl.addr(a);
        var w = ctl.byAddr[a];
        if (w && ctl.topInset(a) > 0) {
            // a window with a Nyxus title bar: "maximised" is the whole work area UNDER its bar
            if (w.fs !== 0) { ctl.setMax(a, false); return; }
            if (ctl.zoneOf(a) === "max") ctl.unsnap(a); else ctl.snap(a, "max");
            return;
        }
        ctl.setMax(a, !(w && w.fs === 1));
    }
    function setPinned(a, on) {
        a = ctl.addr(a);
        var w = ctl.byAddr[a];
        if (!a || (w && w.pinned === on)) return;
        ctl.d("pin address:" + a);         // a toggle; the check above makes it a set
        ctl.touch();
    }
    function togglePinned(a) {
        a = ctl.addr(a);
        var w = ctl.byAddr[a];
        ctl.setPinned(a, !(w && w.pinned));
    }
    // exact geometry for a floating window (floats a tiled one first)
    function place(a, x, y, w, h) {
        a = ctl.addr(a);
        if (!a) return;
        var cur = ctl.byAddr[a];
        if (cur && !cur.floating) ctl.d("setfloating address:" + a);
        if (w > 0 && h > 0) ctl.d("resizewindowpixel exact " + Math.round(w) + " " + Math.round(h) + ",address:" + a);
        ctl.d("movewindowpixel exact " + Math.round(x) + " " + Math.round(y) + ",address:" + a);
        ctl.touch();
    }

    // ── snapping ─────────────────────────────────────────────────────────
    // zone: left | right | tl | tr | bl | br | max | "f:fx,fy,fw,fh" (fractions of the work area)
    property var snapRec: ({})      // addr -> { zone, rect, pre }   (pre = the geometry to come back to)
    property var _normal: ({})      // addr -> last free (un-snapped, un-maximised) geometry
    property int snapRev: 0
    readonly property var zoneFractions: ({
        left: [0, 0, 0.5, 1], right: [0.5, 0, 0.5, 1],
        tl: [0, 0, 0.5, 0.5], tr: [0.5, 0, 0.5, 0.5], bl: [0, 0.5, 0.5, 0.5], br: [0.5, 0.5, 0.5, 0.5],
        max: [0, 0, 1, 1]
    })
    function zoneFr(zone) {
        if (ctl.zoneFractions[zone]) return ctl.zoneFractions[zone];
        if (String(zone).indexOf("f:") === 0) {
            var p = String(zone).slice(2).split(",").map(Number);
            if (p.length === 4 && p.every(function (v) { return isFinite(v); })) return p;
        }
        return null;
    }
    // the rectangle of a zone on a monitor; edges are rounded once so neighbouring zones meet exactly
    // `a` (optional): the window the zone is for. A window that wears a Nyxus title bar (WinDeco) gets every
    // zone that much lower and shorter, so its bar is inside the zone and never off the top of the screen.
    function topInset(a) {
        a = ctl.addr(a);
        return a ? WinDeco.insetFor(a) : 0;
    }
    function zoneRect(zone, m, a) {
        var f = ctl.zoneFr(zone);
        if (!f || !m) return null;
        var x0 = m.wx + Math.round(m.ww * f[0]), x1 = m.wx + Math.round(m.ww * (f[0] + f[2]));
        var y0 = m.wy + Math.round(m.wh * f[1]), y1 = m.wy + Math.round(m.wh * (f[1] + f[3]));
        var ins = a ? ctl.topInset(a) : 0;
        if (ins > 0 && y1 - y0 > ins + 80) y0 += ins;
        return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 };
    }
    function zoneOf(a) {
        a = ctl.addr(a);
        var w = ctl.byAddr[a];
        if (w && w.fs === 1) return "max";
        return ctl.snapRec[a] ? ctl.snapRec[a].zone : "";
    }
    function _dropSnap(a) { delete ctl.snapRec[a]; ctl.snapRev++; ctl._leave(a); }
    function _checkSnaps() {
        // a snapped window the user has since moved or resized by hand is simply a free window again
        for (var a in ctl.snapRec) {
            var w = ctl.byAddr[a], r = ctl.snapRec[a];
            if (!w) continue;
            if (Date.now() - r.t < 700) continue;      // still travelling there
            if (w.fs !== 0 || w.special) continue;     // maximised or minimised: still snapped when it comes back
            if (Math.abs(w.x - r.rect.x) > 6 || Math.abs(w.y - r.rect.y) > 6
                    || Math.abs(w.w - r.rect.w) > 6 || Math.abs(w.h - r.rect.h) > 6)
                ctl._dropSnap(a);
        }
        for (var i = 0; i < ctl.wins.length; i++) {
            var x = ctl.wins[i];
            if (x.floating && x.fs === 0 && !x.special && !ctl.snapRec[x.address] && x.w > 0)
                ctl._normal[x.address] = { x: x.x, y: x.y, w: x.w, h: x.h };
        }
        ctl._checkGroups();
    }
    // `cells` (optional): the zones of the layout it was picked from; Snap Assist then offers the others of them.
    // `quiet`: do not offer anything (Snap Assist itself is filling a zone).
    function snap(a, zone, onMon, preGeom, cells, quiet) {
        a = ctl.addr(a);
        var w = ctl.byAddr[a];
        if (!w || !ctl.zoneFr(zone)) return false;
        var m = onMon || ctl.monOfWin(w);
        if (!m) return false;
        if (zone === "max" && ctl.topInset(a) === 0) {
            // Maximising a window that was snapped (or was dragged to the top edge) first gives it back the size
            // it had as a free window: that is what "Restore" must return to, not the half it was a moment ago.
            var back = preGeom ? preGeom : (ctl.snapRec[a] ? ctl.snapRec[a].pre : null);
            if (ctl.snapRec[a]) ctl._dropSnap(a);
            if (back && w.fs === 0) {
                ctl._normal[a] = back;
                ctl.place(a, back.x, back.y, back.w, back.h);
            }
            ctl.setMax(a, true); ctl._knock(); return true;
        }
        var r = ctl.zoneRect(zone, m, a);
        var pre = preGeom ? preGeom : (ctl.snapRec[a] ? ctl.snapRec[a].pre
                : (ctl._normal[a] ? ctl._normal[a] : { x: w.x, y: w.y, w: w.w, h: w.h }));
        if (w.fs !== 0) ctl.setMax(a, false);
        ctl.snapRec[a] = { zone: zone, rect: r, pre: pre, t: Date.now() };
        ctl.snapRev++;
        ctl.place(a, r.x, r.y, r.w, r.h);
        WinDeco.warm();
        ctl._knock();
        ctl._join(a, zone, m, w.special ? m.wsId : w.wsId);
        if (!quiet) ctl._offer(a, zone, m, cells);
        return true;
    }
    // back to the size it had before it was snapped / maximised. With `at` (a point, usually the pointer) the
    // window comes back under that point the way Windows does when you drag a snapped window away.
    function unsnap(a, at, preGeom) {
        a = ctl.addr(a);
        var w = ctl.byAddr[a];
        if (!w) return false;
        if (w.fs !== 0) { ctl.setMax(a, false); return true; }
        var r = ctl.snapRec[a];
        if (!r && !preGeom) return false;
        var pre = preGeom ? preGeom : r.pre;
        if (r) ctl._dropSnap(a);
        var x = pre.x, y = pre.y;
        if (at) {
            var fx = w.w > 0 ? Math.max(0, Math.min(1, (at.x - w.x) / w.w)) : 0.5;
            x = Math.round(at.x - fx * pre.w);
            y = w.y;
        }
        ctl.place(a, x, y, pre.w, pre.h);
        return true;
    }

    // ── what is snapped where ────────────────────────────────────────────
    function _overlap(p, q) {       // of two fraction rectangles, as a share of the work area
        var w = Math.min(p[0] + p[2], q[0] + q[2]) - Math.max(p[0], q[0]);
        var h = Math.min(p[1] + p[3], q[1] + q[3]) - Math.max(p[1], q[1]);
        return (w > 0 && h > 0) ? w * h : 0;
    }
    // most of the window is behind one other window: it is not part of what you see
    function _hiddenBehind(w, except) {
        for (var i = 0; i < ctl.wins.length; i++) {
            var o = ctl.wins[i];
            if (o.z <= w.z || o.wsId !== w.wsId || o.address === except || (w.vis && !o.vis)) continue;
            var ow = Math.min(w.x + w.w, o.x + o.w) - Math.max(w.x, o.x), oh = Math.min(w.y + w.h, o.y + o.h) - Math.max(w.y, o.y);
            if (ow > 0 && oh > 0 && ow * oh > 0.6 * w.w * w.h) return true;
        }
        return false;
    }
    // the snapped windows on this screen and desktop, `except` left out: [{ a, zone, fr, seen }]
    function tiles(m, ws, except) {
        var out = [];
        for (var a in ctl.snapRec) {
            var w = ctl.byAddr[a], fr = ctl.zoneFr(ctl.snapRec[a].zone), wm = ctl.monOfWin(w);
            if (a === except || !w || w.special || w.fs !== 0 || w.wsId !== ws || !fr || !wm || wm.id !== m.id) continue;
            out.push({ a: a, zone: ctl.snapRec[a].zone, fr: fr, seen: !ctl._hiddenBehind(w, except) });
        }
        return out;
    }

    // ── Snap Assist ──────────────────────────────────────────────────────
    // After a snap: { a, mon, ws, cells: [zones still free], key } for SnapLayouts.qml. Asked a moment later, so a
    // second key press (Super+Left, then Super+Up for the corner) is not met by a panel for the first.
    signal assistWanted(var ask)
    signal assistOver()
    property bool byKey: false      // the snap under way came from the keyboard
    property var _ask: null
    readonly property var _beside: ({
        left: ["right", "tr", "br"], right: ["left", "tl", "bl"],
        tl: ["bl", "right", "tr", "br"], bl: ["tl", "right", "tr", "br"],
        tr: ["br", "left", "tl", "bl"], br: ["tr", "left", "tl", "bl"]
    })
    function _offer(a, zone, m, cells) {
        ctl._ask = (ctl.snapAssistOn && (cells || ctl._beside[zone]))
                 ? { a: a, zone: zone, mon: m, cells: cells || ctl._beside[zone], key: ctl.byKey } : null;
        if (ctl._ask) askSoon.restart(); else askSoon.stop();
    }
    Timer {
        id: askSoon
        interval: 230
        onTriggered: ctl.sync(function () {
            var q = ctl._ask, w = q ? ctl.byAddr[q.a] : null;
            ctl._ask = null;
            if (!w || w.special || ctl.lmbDown || ctl.zoneOf(q.a) !== q.zone) return;
            var ask = { a: q.a, mon: ctl.monById(q.mon.id), ws: w.wsId, cells: q.cells, key: q.key };
            if (!ask.mon || ask.mon.wsId !== ask.ws) return;
            ask.cells = ctl.freeCells(ask);
            if (ask.cells.length && ctl.candidates(ask).length) ctl.assistWanted(ask);
        })
    }
    // the asked-for zones nothing you can see is snapped into, each once (a half, or else its free quarters)
    function freeCells(ask) {
        var taken = ctl.tiles(ask.mon, ask.ws, "").filter(function (t) { return t.seen; }).map(function (t) { return t.fr; });
        return ask.cells.filter(function (z) {
            var fr = ctl.zoneFr(z);
            if (!fr || taken.some(function (t) { return ctl._overlap(t, fr) > 0.004; })) return false;
            taken.push(fr);
            return true;
        });
    }
    // the windows to choose from: this desktop's, most recent first, then the minimised ones; not what is already
    // snapped in sight, not pinned or full-screen windows, not small ones (a dialog)
    function candidates(ask) {
        var used = {}, here = [], parked = [];
        ctl.tiles(ask.mon, ask.ws, "").forEach(function (t) { if (t.seen) used[t.a] = true; });
        for (var i = 0; i < ctl.mru.length; i++) {
            var w = ctl.byAddr[ctl.mru[i]];
            if (!w || used[w.address] || w.address === ask.a || w.pinned || w.fs === 2 || w.w < 240 || w.h < 140) continue;
            if (w.mini) parked.push(w);
            else if (!w.special && w.wsId === ask.ws) here.push(w);
        }
        return here.concat(parked);
    }
    // put a chosen window into a zone, in front, without moving the keyboard yet
    function fill(a, zone, m, cb) {
        a = ctl.addr(a);
        var w = ctl.byAddr[a];
        if (w && w.special) ctl.d("movetoworkspacesilent " + m.wsId + ",address:" + a);
        ctl.sync(function () {
            ctl.snap(a, zone, m, null, null, true);
            ctl.raise(a);
            ctl.sync(cb);
        });
    }

    // ── Snap Groups ──────────────────────────────────────────────────────
    // [{ id, mon (name), ws, t, over, m: [addresses] }], the newest arrangement last. A window can be in more than
    // one (it stayed while its neighbour was swapped); the newest one counts. `over`: made by snapping a window over
    // a member of another group; if its next member is replaced too, it was only a step on the way and goes.
    property var groups: []
    property int _groupSeq: 0
    function _setGroups(list) {
        ctl.groups = list.filter(function (g) { return g.m.length > 1; }).slice(-16);
    }
    function groupOf(a) {
        a = ctl.addr(a);
        for (var i = ctl.groups.length - 1; i >= 0; i--)
            if (ctl.groups[i].m.indexOf(a) >= 0) return ctl.groups[i];
        return null;
    }
    function _without(list, a) {
        return list.map(function (g) {
            return g.m.indexOf(a) < 0 ? g : Object.assign({}, g, { m: g.m.filter(function (x) { return x !== a; }) });
        });
    }
    function _leave(a) { if (ctl.groupOf(a)) ctl._setGroups(ctl._without(ctl.groups, a)); }
    function _join(a, zone, m, ws) {
        if (!ctl.snapGroupsOn) { if (ctl.groups.length) ctl._setGroups([]); return; }
        var fr = ctl.zoneFr(zone), all = ctl.tiles(m, ws, a);
        var beside = [], under = [];
        all.forEach(function (t) {
            if (ctl._overlap(t.fr, fr) > 0.004) under.push(t.a); else if (t.seen) beside.push(t.a);
        });
        var list = ctl._without(ctl.groups, a).filter(function (g) { return g.m.length > 1; });
        if (!beside.length) { ctl._setGroups(list); return; }
        var has = function (g, set) { return g.m.some(function (x) { return set.indexOf(x) >= 0; }); };
        var over = list.some(function (g) { return has(g, beside) && has(g, under); });
        list = list.filter(function (g) {
            if (g.over && has(g, beside) && has(g, under)) return false;                    // a step on the way
            return !g.m.every(function (x) { return beside.indexOf(x) >= 0; });             // grows into the new one
        });
        list.push({ id: ++ctl._groupSeq, mon: m.name, ws: ws, t: Date.now(), over: over, m: beside.concat([a]) });
        ctl._setGroups(list);
    }
    // a member taken to another desktop on its own has left; the whole group on another desktop has moved
    function _checkGroups() {
        var changed = false, now = Date.now();
        var list = ctl.groups.map(function (g) {
            if (now - g.t < 700) return g;
            var out = g.m.map(function (a) { return ctl.byAddr[a]; }).filter(function (w) { return w && !w.special; });
            var ws = out.length ? out[0].wsId : g.ws;
            if (out.length > 1 && ws !== g.ws && out.every(function (w) { return w.wsId === ws; })) {
                changed = true;
                return Object.assign({}, g, { ws: ws });
            }
            var gone = out.filter(function (w) { return w.wsId !== g.ws; }).map(function (w) { return w.address; });
            if (!gone.length) return g;
            changed = true;
            return Object.assign({}, g, { m: g.m.filter(function (a) { return gone.indexOf(a) < 0; }) });
        });
        if (changed) ctl._setGroups(list);
    }
    // you are going to `a`: its neighbours come up with it. A minimised neighbour stays down unless `a` was
    // minimised too (then the group was put away, and the group comes back).
    function _withGroup(a) {
        var g = ctl.snapGroupsOn ? ctl.groupOf(a) : null, w = ctl.byAddr[a];
        if (!g || !w) return;
        var here = ctl.focusedMon(), rest = g.m.filter(function (x) { return x !== a && ctl.byAddr[x]; });
        if (w.special) {
            var allDown = rest.every(function (x) { return ctl.byAddr[x].special; });
            if (!here || (!allDown && g.ws !== here.wsId)) return;       // its neighbours are on another desktop
            ctl._bring(g, rest.concat([a]), here);
            return;
        }
        rest.forEach(function (x) { if (!ctl.byAddr[x].special) ctl.raise(x); });
    }
    // every listed member on this screen's desktop, in its zone, in front
    function _bring(g, list, m) {
        ctl.groups = ctl.groups.map(function (x) { return x.id === g.id ? Object.assign({}, x, { ws: m.wsId, mon: m.name, t: Date.now() }) : x; });
        list.forEach(function (x) {
            var w = ctl.byAddr[x], rec = ctl.snapRec[x];
            if (!w || !rec) return;
            if (w.special || w.wsId !== m.wsId) ctl.d("movetoworkspacesilent " + m.wsId + ",address:" + x);
            if (w.fs !== 0) ctl.setMax(x, false);
            var r = ctl.zoneRect(rec.zone, m, x);
            ctl.snapRec[x] = { zone: rec.zone, rect: r, pre: rec.pre, t: Date.now() };
            ctl.place(x, r.x, r.y, r.w, r.h);
            ctl.raise(x);
        });
        WinDeco.warm();
    }
    function _groupById(id) { return ctl.groups.filter(function (g) { return g.id === id; })[0] || null; }
    // the whole group as it was, where it is (or on this desktop if all of it was minimised), and the keyboard to
    // the member used last
    function restoreGroup(id) {
        var g = ctl._groupById(id);
        if (!g) return false;
        var live = g.m.filter(function (a) { return ctl.byAddr[a]; });
        var m = ctl.mons.filter(function (x) { return x.name === g.mon; })[0] || ctl.focusedMon();
        if (!live.length || !m) return false;
        var up = live.some(function (a) { return !ctl.byAddr[a].special; });
        if (!up) m = ctl.focusedMon() || m;
        ctl._bring(g, live, up ? Object.assign({}, m, { wsId: g.ws }) : m);
        var last = ctl.mru.filter(function (a) { return live.indexOf(a) >= 0; })[0] || live[0];
        ctl.d("focuswindow address:" + last);
        ctl.touch();
        return true;
    }
    function moveGroup(id, n) {
        var g = ctl._groupById(id);
        if (!g) return;
        ctl.groups = ctl.groups.map(function (x) { return x.id === id ? Object.assign({}, x, { ws: n, t: Date.now() }) : x; });
        g.m.forEach(function (a) { ctl.toDesktop(a, n); });
    }
    function ungroup(id) { ctl._setGroups(ctl.groups.filter(function (g) { return g.id !== id; })); }

    function _knock() { Quickshell.execDetached(["sh", "-c", "command -v nyxus-sound >/dev/null 2>&1 && exec nyxus-sound --pitch 0.92 ui-knock"]); }

    // Super + arrows, the Windows 11 way (state → next state).
    //   left/right  free → half · the other half → free · a quarter → the quarter beside it
    //   up          free → maximised · half → top quarter · bottom quarter → half
    //   down        maximised → as it was · half → bottom quarter · top quarter → half · free → minimised
    function keyFor(zone, dir) {
        var t = {
            left:  { "": "left", max: "left", right: "", tr: "tl", br: "bl", left: "left", tl: "tl", bl: "bl" },
            right: { "": "right", max: "right", left: "", tl: "tr", bl: "br", right: "right", tr: "tr", br: "br" },
            up:    { "": "max", left: "tl", right: "tr", bl: "left", br: "right", tl: "max", tr: "max", max: "max" },
            down:  { max: "", left: "bl", right: "br", tl: "left", tr: "right", "": "min", bl: "min", br: "min" }
        };
        if (!t[dir]) return null;
        var z = (t[dir][zone] !== undefined) ? zone : "";      // a free layout cell behaves like a free window
        return t[dir][z];
    }
    // `sentMs`: when the caller sent the request (ms since the epoch, 0 = unknown). The helper scripts give up after
    // 0.4 s and do the job themselves; a request that reaches us later than 350 ms must then do nothing.
    function fresh(sentMs) {
        var t = Number(sentMs);
        return !(t > 0) || (Date.now() - t) <= 350;
    }
    function key(dir) {
        if (!ctl.haveHypr) return "no compositor";
        askSoon.stop();
        ctl.assistOver();
        ctl.sync(function () {
            ctl.byKey = true;
            ctl._key(dir);
            ctl.byKey = false;
        });
        return "ok";
    }
    function _key(dir) {
        var a = ctl.activeAddr, w = ctl.byAddr[a];
        if (!w || w.special) return;
        if (["tl", "tr", "bl", "br"].indexOf(dir) >= 0) { ctl.snap(a, dir); return; }
        var cur = ctl.zoneOf(a);
        var next = ctl.keyFor(cur, dir);
        if (next === null) return;
        if (next === cur) {
            // already there: on a second monitor the window crosses to it (left of left = the other screen's right)
            if ((dir === "left" || dir === "right") && ctl.mons.length > 1) {
                var m = ctl.monOfWin(w), best = null;
                for (var i = 0; i < ctl.mons.length; i++) {
                    var o = ctl.mons[i];
                    if (o.id === m.id) continue;
                    if (dir === "left" ? o.x < m.x : o.x > m.x)
                        if (!best || Math.abs(o.x - m.x) < Math.abs(best.x - m.x)) best = o;
                }
                if (best) {
                    var mirror = { left: "right", right: "left", tl: "tr", tr: "tl", bl: "br", br: "bl" };
                    ctl.snap(a, mirror[cur] || cur, best);
                }
            }
            return;
        }
        if (next === "min") { ctl.minimise(a); return; }
        if (next === "") { ctl.unsnap(a); return; }
        ctl.snap(a, next);
    }

    // ── drag to a screen edge ────────────────────────────────────────────
    // `lmb(true/false)` comes from the compositor (a non-consuming bind on the left button). While it is down
    // the active window and the pointer are sampled; a window whose position changes while its size does not
    // is being moved. The pointer at an edge arms a zone; letting go snaps.
    property bool lmbDown: false
    property int lmbEvents: 0
    property var drag: null         // { base, addr, moving, zone, mon, cx, cy, snapPre, free }
    property var preview: null      // { x, y, w, h, mon (name), from: {x,y,w,h}, zone }
    readonly property int edgePx: 10
    readonly property int cornerPx: 140
    function lmb(down) {
        ctl.lmbEvents++;
        if (down === ctl.lmbDown) return;
        ctl.lmbDown = down;
        if (down) {
            ctl.drag = null;
            ctl.preview = null;
            ctl._dragBusy = false;
            ctl._dragTicks = 0;
            // a press on a Nyxus title bar is WinDeco's drag, not the compositor's: nothing to sample
            ctl._dragOff = WinDeco.drag !== null;
            ctl._sizing = false;
        } else {
            ctl._dragEnd();
        }
    }
    // Super + right button resizes a window (bindm … mouse:273, resizewindow) and the compositor sends no event
    // for it either. `rmb` comes from a second non-consuming bind; while it is held the active window's
    // geometry is sampled (so a Nyxus title bar follows the resize), and the snapshot is re-read at the end.
    property bool rmbDown: false
    function rmb(down) {
        if (down === ctl.rmbDown) return;
        ctl.rmbDown = down;
        if (down) { ctl._dragBusy = false; ctl._dragTicks = 0; ctl._dragOff = false; ctl._sizing = false; }
        else if (!ctl.lmbDown) { ctl._landLive(); ctl.touch(); }
    }
    // the last sample becomes the snapshot's value until the next read, so nothing jumps back for a moment
    function _landLive() {
        var lv = ctl.live;
        if (lv && ctl.byAddr[lv.addr]) {
            var w = ctl.byAddr[lv.addr];
            w.x = lv.x; w.y = lv.y; w.w = lv.w; w.h = lv.h;
        }
        ctl.live = null;
    }
    // The active window's geometry as last sampled while a button is held: { addr, x, y, w, h }. WinDeco draws
    // the title bar from this instead of the (older) snapshot, so the bar follows a Super+drag or a resize.
    property var live: null
    property bool _sizing: false
    property bool _dragBusy: false
    property int _dragTicks: 0
    property bool _dragOff: false       // this press cannot be a window move (a full-screen window has the pointer)
    // Most presses are not window moves (a click, a text selection, a game). Sample fast for the first half
    // second, then slowly until a window is actually seen moving, and not at all under a full-screen window.
    readonly property bool _dragFast: (ctl.drag !== null && ctl.drag.moving === true) || ctl._sizing || ctl._dragTicks < 15
    // a window with a Nyxus title bar that is really being moved or resized: sample at the frame rate so its
    // bar stays on it (only for the length of that drag)
    readonly property bool _dragBar: ctl.live !== null && WinDeco.shownFor(ctl.live.addr)
                                     && ((ctl.drag !== null && ctl.drag.moving === true) || ctl._sizing)
    Timer {
        id: dragPoll
        interval: ctl._dragBar ? 12 : (ctl._dragFast ? 33 : 160)
        repeat: true
        running: (ctl.lmbDown || ctl.rmbDown) && !ctl._dragOff && ctl.haveHypr && (ctl.snapDragOn || WinDeco.count > 0)
                 && !WinDeco.dragging
        onTriggered: {
            if (ctl._dragBusy) return;
            // a button that never came back up (a lost release) must not sample for ever
            if (++ctl._dragTicks > 6000) { ctl.lmbDown = false; ctl.rmbDown = false; ctl.drag = null; ctl.preview = null; ctl.live = null; return; }
            ctl._dragBusy = true;
            ctl.ask("j/activewindow", function (wt) {
                ctl.ask("j/cursorpos", function (ct) {
                    ctl._dragBusy = false;
                    if (ctl.lmbDown || ctl.rmbDown) ctl._dragTick(ctl._json(wt), ctl._json(ct));
                });
            });
        }
    }
    function zoneAt(cx, cy, m) {
        if (!m) return "";
        var e = ctl.edgePx, c = ctl.cornerPx;
        var L = cx <= m.x + e, R = cx >= m.x + m.w - 1 - e, T = cy <= m.y + e;
        // an edge that another monitor continues past is a way through, not a wall
        if (L && ctl.monAt(m.x - 2, cy)) L = false;
        if (R && ctl.monAt(m.x + m.w + 1, cy)) R = false;
        if (T && ctl.monAt(cx, m.y - 2)) T = false;
        var nearTop = cy <= m.y + c, nearBottom = cy >= m.y + m.h - 1 - c;
        var nearLeft = cx <= m.x + c, nearRight = cx >= m.x + m.w - 1 - c;
        if (L) return nearTop ? "tl" : (nearBottom ? "bl" : "left");
        if (R) return nearTop ? "tr" : (nearBottom ? "br" : "right");
        if (T) return nearLeft ? "tl" : (nearRight ? "tr" : "max");
        return "";
    }
    function _dragTick(aw, cp) {
        if (!aw || !aw.address || !cp || typeof cp.x !== "number") return;
        if ((aw.fullscreen | 0) === 2) { ctl._dragOff = true; return; }     // a real full-screen window: nothing to snap
        var a = ctl.addr(aw.address);
        var g = { x: aw.at[0] | 0, y: aw.at[1] | 0, w: aw.size[0] | 0, h: aw.size[1] | 0 };
        var lv = ctl.live;
        if (!lv || lv.addr !== a || lv.x !== g.x || lv.y !== g.y || lv.w !== g.w || lv.h !== g.h) {
            if (lv && lv.addr === a && (lv.w !== g.w || lv.h !== g.h)) ctl._sizing = true;
            ctl.live = { addr: a, x: g.x, y: g.y, w: g.w, h: g.h };
        }
        if (!ctl.lmbDown) return;           // the right button: geometry only, nothing to snap
        var dg = ctl.drag;
        if (!dg || dg.addr !== a) {
            // snapPre: it is snapped now (dragging it away gives that size back). free: where it last stood as a
            // free window, read before this press — the first sample here may already be a few pixels into the move.
            ctl.drag = { addr: a, base: g, moving: false, zone: "", mon: null, cx: cp.x, cy: cp.y,
                         snapPre: ctl.snapRec[a] ? ctl.snapRec[a].pre : null,
                         free: ((aw.fullscreen | 0) === 0 && ctl._normal[a]) ? ctl._normal[a] : null,
                         fs: aw.fullscreen | 0 };
            return;
        }
        dg.cx = cp.x; dg.cy = cp.y;
        if (!dg.moving) {
            var moved = Math.abs(g.x - dg.base.x) + Math.abs(g.y - dg.base.y);
            var sized = Math.abs(g.w - dg.base.w) + Math.abs(g.h - dg.base.h);
            // a window that was maximised when the button went down comes off maximise as the compositor
            // starts moving it: its size changes once, then only its position does
            if (sized > 2 && dg.fs !== 0 && (aw.fullscreen | 0) === 0) { dg.base = g; dg.fs = 0; return; }
            if (sized > 2) { dg.base = g; return; }         // a resize, not a move
            if (moved < 6 || aw.floating !== true) return;
            dg.moving = true;
            ctl.drag = dg;          // (re-assign: the sampling rate reads drag.moving)
            ctl.dragChanged();
        }
        if (!ctl.snapDragOn) return;
        var m = ctl.monAt(cp.x, cp.y);
        var z = ctl.zoneAt(cp.x, cp.y, m);
        if (z === dg.zone && (!m || !dg.mon || m.id === dg.mon.id)) return;
        dg.zone = z; dg.mon = m;
        if (z === "") { ctl.preview = null; return; }
        var r = ctl.zoneRect(z, m, a);
        ctl.preview = { x: r.x, y: r.y, w: r.w, h: r.h, mon: m.name, zone: z, from: g };
    }
    function _dragEnd() {
        var dg = ctl.drag;
        ctl.drag = null;
        ctl.preview = null;
        ctl._sizing = false;
        if (!ctl.rmbDown) ctl._landLive();
        if (!dg || !dg.moving) { ctl.touch(); return; }
        var a = dg.addr, z = dg.zone, m = dg.mon, at = { x: dg.cx, y: dg.cy };
        // read where the compositor left it, then act on that
        ctl.sync(function () {
            if (!ctl.byAddr[a]) return;
            // what to come back to later: the size it had before it was ever snapped, where the drag began
            var pre = dg.snapPre ? dg.snapPre : (dg.free ? dg.free : dg.base);
            if (z !== "" && ctl.snapDragOn) { ctl.snap(a, z, m, pre); return; }
            // a snapped window dragged away gets its own size back, under the pointer
            if (dg.snapPre) ctl.unsnap(a, at, dg.snapPre);
        });
    }

    // ── remembered positions (per app, per monitor) ──────────────────────
    //   { "v": 1, "apps": { "<key>": { "<monitor name>": { x, y, w, h, max } } } }
    //   key: "qs:<app key>" for a Nyxus window (its AppWindow.sizeKey), the window class for everything else
    readonly property string storePath: (Quickshell.env("HOME") || "") + "/.config/nyxus/winpos.json"
    property var store: ({ v: 1, apps: {} })
    property bool storeDirty: false
    property var _opened: ({})      // addr -> { cls, title, t } from the open event, until placed
    property int restored: 0
    FileView {
        id: storeFile
        path: ctl.storePath
        blockLoading: true
        printErrors: false
        atomicWrites: true
    }
    Timer {
        id: storeWrite
        interval: 1500
        onTriggered: if (ctl.storeDirty) { ctl.storeDirty = false; storeFile.setText(JSON.stringify(ctl.store)); }
    }
    function _loadStore() {
        var j = ctl._json(storeFile.text());
        if (j && j.apps && typeof j.apps === "object") ctl.store = { v: 1, apps: j.apps };
    }
    function flushStore() { if (ctl.storeDirty) { ctl.storeDirty = false; storeFile.setText(JSON.stringify(ctl.store)); } }
    function memKey(w) {
        var own = ctl.owners[w.address];
        if (own) return "qs:" + String(own.sizeKey || own.title || "");
        if (w.cls.toLowerCase() === "org.quickshell") return "qs-title:" + (w.initTitle || w.title);
        return w.initCls || w.cls;
    }
    function _skipClass(w) {
        var c = (w.initCls || w.cls).toLowerCase();
        return c === "" || ctl.rememberSkip.indexOf(c) >= 0;
    }
    function _remember(now) {
        if (!ctl.rememberOn) return;
        var changed = false;
        // one window speaks for its app: the biggest one open (a dialog or a palette of the same app must not
        // overwrite where the app's main window lives)
        var lead = {};
        for (var j = 0; j < ctl.wins.length; j++) {
            var c = ctl.wins[j];
            if (!c.floating || c.special || c.w < 160 || c.h < 100) continue;
            var ck = ctl.memKey(c);
            var ca = ctl.snapRec[c.address] ? ctl.snapRec[c.address].pre.w * ctl.snapRec[c.address].pre.h : c.w * c.h;
            if (c.fs === 1 && ctl._normal[c.address]) ca = ctl._normal[c.address].w * ctl._normal[c.address].h;
            if (!lead[ck] || ca > lead[ck].area || (ca === lead[ck].area && c.focusId < lead[ck].focusId))
                lead[ck] = { address: c.address, area: ca, focusId: c.focusId };
        }
        for (var i = 0; i < ctl.wins.length; i++) {
            var w = ctl.wins[i];
            if (!ctl._settled[w.address]) {
                // an open event that never arrived must not leave a window unremembered for ever
                if (!ctl._opened[w.address] && now - (ctl._known[w.address] || now) > 2500) ctl._settled[w.address] = true;
                continue;
            }
            if (!w.floating || w.special || w.fs === 2 || w.w < 160 || w.h < 100 || ctl._skipClass(w)) continue;
            if (w.cls.toLowerCase() === "org.quickshell" && !ctl.owners[w.address] && ctl._claims.length) continue;
            var m = ctl.monById(w.mon);
            if (!m || !m.name) continue;
            var key = ctl.memKey(w);
            if (!key || !lead[key] || lead[key].address !== w.address) continue;
            var app = ctl.store.apps[key] || (ctl.store.apps[key] = {});
            var old = app[m.name];
            var g;
            if (ctl.snapRec[w.address]) {
                var pre = ctl.snapRec[w.address].pre;
                g = { x: pre.x, y: pre.y, w: pre.w, h: pre.h, max: w.fs === 1 };
            } else if (w.fs === 1) {
                var base = ctl._normal[w.address] || old;
                if (!base) continue;
                g = { x: base.x, y: base.y, w: base.w, h: base.h, max: true };
            } else {
                g = { x: w.x, y: w.y, w: w.w, h: w.h, max: false };
            }
            // the spot is kept together with where its screen sat in the layout, so that it still
            // means the same place on that screen after the screens are arranged differently
            g.mx = m.x; g.my = m.y;
            if (w.fs === 1 && !ctl.snapRec[w.address] && !ctl._normal[w.address] && old && typeof old.mx === "number") {
                g.mx = old.mx; g.my = old.my;      // an old spot carried over keeps the layout it was taken in
            }
            if (!old || old.x !== g.x || old.y !== g.y || old.w !== g.w || old.h !== g.h || (old.max === true) !== g.max
                    || old.mx !== g.mx || old.my !== g.my) {
                app[m.name] = g;
                changed = true;
            }
        }
        if (changed) { ctl.storeDirty = true; storeWrite.restart(); }
    }
    // a window that has just opened: put it where its app was last, if we know and it makes sense
    function _placeOpened(now) {
        for (var a in ctl._opened) {
            var o = ctl._opened[a], w = ctl.byAddr[a];
            if (!w) { if (now - o.t > 3000) delete ctl._opened[a]; continue; }
            // a Nyxus window waits a moment for its AppWindow to claim the address (the key depends on it)
            if (w.cls.toLowerCase() === "org.quickshell" && !ctl.owners[a] && now - o.t < 400) { claimNudge.restart(); continue; }
            delete ctl._opened[a];
            ctl._settled[a] = true;
            if (!ctl.rememberOn || !w.floating || w.special || w.fs !== 0 || ctl._skipClass(w)) continue;
            var m = ctl.monById(w.mon);
            var key = ctl.memKey(w);
            var g = (m && key && ctl.store.apps[key]) ? ctl.store.apps[key][m.name] : null;
            if (!g || !(g.w >= 160 && g.h >= 100)) continue;
            var nyx = !!ctl.owners[a];
            if (!nyx) {
                // only a window that looks like the app's main window: not a splash, not a dialog.
                // The first window of the app may differ a good deal from what is remembered (apps open at
                // their own default); a further window must look like the remembered one to be treated as one.
                var others = 0;
                for (var n = 0; n < ctl.wins.length; n++)
                    if (ctl.wins[n].address !== a && !ctl.wins[n].special && ctl.memKey(ctl.wins[n]) === key) others++;
                var area = w.w * w.h, was = g.w * g.h;
                if (area < was * 0.35 || area > was * 3.5) continue;
                if (others > 0 && (Math.abs(w.w - g.w) > g.w * 0.15 || Math.abs(w.h - g.h) > g.h * 0.15)
                        && (area < was * 0.8)) continue;
            }
            // other windows of the same app already there: cascade, the way a second window opens on Windows
            // remembered against the screen's old place in the layout: follow the screen to where it is now
            var x = g.x + (typeof g.mx === "number" ? m.x - g.mx : 0);
            var y = g.y + (typeof g.my === "number" ? m.y - g.my : 0), step = 0;
            for (var guard = 0; guard < 8; guard++) {
                var hit = false;
                for (var i = 0; i < ctl.wins.length; i++) {
                    var q = ctl.wins[i];
                    if (q.address !== a && !q.special && Math.abs(q.x - x) < 10 && Math.abs(q.y - y) < 10
                            && ctl.memKey(q) === key) { hit = true; break; }
                }
                if (!hit) break;
                x += 32; y += 32; step++;
            }
            // keep it on the screen it opened on: whole title bar reachable, never under the bar
            var gw = Math.min(g.w, m.ww), gh = Math.min(g.h, m.wh);
            x = Math.max(m.wx - gw + 160, Math.min(m.wx + m.ww - 160, x));
            y = Math.max(m.wy, Math.min(m.wy + m.wh - 60, y));
            if (Math.abs(w.x - x) > 1 || Math.abs(w.y - y) > 1 || Math.abs(w.w - gw) > 1 || Math.abs(w.h - gh) > 1)
                ctl.place(a, x, y, gw, gh);
            ctl._normal[a] = { x: x, y: y, w: gw, h: gh };
            if (g.max === true) ctl.setMax(a, true);
            ctl.restored++;
        }
    }
    // Settings › Windows › "Forget remembered positions"
    function forgetAll() {
        ctl.store = { v: 1, apps: {} };
        ctl.storeDirty = false;
        storeFile.setText(JSON.stringify(ctl.store));
    }
    readonly property int rememberedCount: {
        void ctl.syncs;
        var n = 0;
        for (var k in ctl.store.apps) n++;
        return n;
    }

    // ── snap layouts picker (SnapLayouts.qml listens) ────────────────────
    signal layoutsWanted(string address, real x, real y)
    signal layoutsLeft()
    signal layoutsClose()

    // ── what main can ask (`qs ipc call winctl status`) ──────────────────
    function status() {
        return JSON.stringify({
            hyprland: ctl.haveHypr, syncs: ctl.syncs, asks: ctl.asks, events: ctl.events,
            windows: ctl.wins.length, monitors: ctl.mons.length, active: ctl.activeAddr,
            owned: Object.keys(ctl.owners).length, waiting: ctl._claims.length,
            snapped: Object.keys(ctl.snapRec).length, groups: ctl.groups.length, lmbEvents: ctl.lmbEvents, lmbDown: ctl.lmbDown,
            remembered: Object.keys(ctl.store.apps).length, restored: ctl.restored,
            snapDrag: ctl.snapDragOn, remember: ctl.rememberOn,
            rechecks: ctl.rechecks, recheckHits: ctl.recheckHits
        });
    }
    function dump() {
        return JSON.stringify({ mons: ctl.mons, wins: ctl.wins, mru: ctl.mru, snap: ctl.snapRec, groups: ctl.groups,
                                owners: Object.keys(ctl.owners) });
    }
}
