pragma Singleton
// Nyxus Suxyn — WINDOW TITLE BARS for programs that have none.   2026-12-04 · roadmap win-titlebar · S04-19
//
// A Nyxus app draws its own title bar (AppWindow). Most other programs do too (a GTK header bar, a browser's
// tab strip). The ones that do NOT — the Terminal (ghostty), every Qt program, players, games, X11 programs —
// were bare rectangles: no close button, nothing to grab. This gives each of those a Nyxus title bar: a glass
// plate that floats a few pixels above the window, with the app's icon and title, minimise / maximise / close,
// drag to move, double-click to maximise, right-click for the window menu.
//
// ── WHY IT IS DRAWN BY THE SHELL (the three ways that were weighed) ─────────────────────────────────────
//   a compositor plugin (hyprbars)   the tightest attachment, but it is native code inside the compositor: it
//                                    must be rebuilt for every Hyprland version (this machine is pinned to 0.56.2
//                                    and will move to 0.57), a fault in it takes the whole session down, it
//                                    cannot draw this look or open this menu, and it cannot be tried anywhere
//                                    but the live session. This build has a standing "no plugins" rule for
//                                    exactly those reasons.
//   each program's own bar           only exists for a few programs, each in its own toolkit's look.
//   the shell (this)                 one look for every bare window, the shell's own menu and snapping, nothing
//                                    in the compositor. Its hard part is staying ON the window; see below.
//
// ── HOW THE BAR STAYS ON ITS WINDOW ─────────────────────────────────────────────────────────────────────
//   · Window events (open, close, focus, desktop, full screen, title …) re-read the window list (WinCtl).
//   · Dragging BY THE BAR is driven from here: the bar moves with the pointer in the same frame, and the
//     window's new place is sent to the compositor right after that frame is handed over (`frameSwapped`), so
//     both land together. The compositor's move animation is switched off for that window for the drag.
//   · Super+drag, edge resize, Super+right-drag: the compositor says nothing while they run, so WinCtl samples
//     the active window while a button is held (only then) and the bar follows.
//   · A program that resizes itself (a terminal's font size) sends no event at all: while at least one bar is
//     on screen the window list is compared about three times a second, and nothing happens when it is
//     unchanged (one short socket exchange and a string comparison).
//   · Where another window lies over a bar, the bar is cut away there, in the picture and for the pointer, so
//     stacking looks and clicks right (the compositor lists windows bottom-most first).
//
// ── WHICH WINDOWS GET ONE ───────────────────────────────────────────────────────────────────────────────
//   never      Nyxus windows, tiled windows, full-screen windows, tiny windows, menus and tooltips
//   your say   Settings › Windows, or the window menu › Title bar: Always / Never for that app
//   known      a short built-in list of programs that draw their own (browsers, mail …)
//   judged     everything else is asked once, when it opens (winbar-probe.py): X11 windows by their own
//              properties (exact), Wayland windows by toolkit (header-bar toolkits draw their own)
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Singleton {
    id: deco

    // ── switches ─────────────────────────────────────────────────────────
    // Moving and raising a window by address are sent as classic dispatchers; the Lua dispatch API of Hyprland
    // 0.57 has no checked translation for them yet (HyprCompat.toLua), so there the bars stay off rather than
    // show a bar that cannot move its window.
    readonly property bool supported: !HyprCompat.lua
    readonly property bool on: deco.supported && SettingsStore.boolValue("win_bars", true)
    function _csv(text) {
        return String(text || "").split(",")
            .map(function (s) { return s.trim().toLowerCase(); }).filter(function (s) { return s.length > 0; });
    }
    // read as strings first: a string only announces a change when it IS one, so a write of any other setting
    // does not hand out new lists (and a rebuild of every bar)
    readonly property string _alwaysCsv: SettingsStore.stringValue("win_bars_always", "")
    readonly property string _neverCsv: SettingsStore.stringValue("win_bars_never", "")
    readonly property var alwaysList: deco._csv(deco._alwaysCsv)
    readonly property var neverList: deco._csv(deco._neverCsv)

    // ── measures ─────────────────────────────────────────────────────────
    readonly property int barH: 36          // the plate
    readonly property int gap: 6            // air between the plate and the window's top edge
    readonly property int inset: deco.barH + deco.gap
    readonly property int tuckedMaxW: 260   // centred drag handle when a bar tucks over its window's top edge
    readonly property int tuckedH: 24
    property int winRadius: 18              // the compositor's window corner radius, read from it (for the cut-outs)
    readonly property int minW: 200         // narrower than this is not a window anyone drags by a bar
    readonly property int minH: 90

    // Programs that draw their own title bar and that the toolkit judgement would get wrong.
    readonly property var ownRx: /^(org\.quickshell|chromium(-browser)?|google-chrome.*|chrome-.*|brave-browser.*|vivaldi.*|microsoft-edge.*|opera.*|firefox.*|librewolf.*|zen.*|floorp.*|org\.mozilla\..*|thunderbird.*|betterbird.*|steam|steamwebhelper|discord|vesktop|slack|com\.anthropic\.claude|claude-desktop|claude|antigravity|cursor|org\.telegram\.desktop|telegramdesktop|xdg-desktop-portal-.*|io\.nyxus\..*|dev\.nyxus\..*|app\.nyxus\..*|com\.nyxus\..*|nyxus[-.].*|org\.gnome\..*|wdisplays|network\.cycles\.wdisplays|hyprland-.*|hyprpolkitagent|org\.freedesktop\.impl\.portal\..*)$/
    // Programs that are bare whatever the toolkit says.
    readonly property var bareRx: /^(com\.mitchellh\.ghostty|ghostty|kitty|alacritty|foot(client)?|org\.wezfurlong\.wezterm|mpv|vlc|imv|scrcpy|blender|org\.blender\..*|libreoffice.*|soffice.*|gimp.*|org\.gimp\..*|org\.inkscape\..*|org\.kde\..*|bambustudio|bambu-studio|obsidian|spotify|signal|element)$/

    // ── what each window was judged to be ────────────────────────────────
    property var probed: ({})       // addr -> { bare, why, toolkit }
    property var _asked: ({})       // addr -> true while a probe runs
    property int rev: 0             // bumps when a judgement or a list changes
    property int probes: 0
    readonly property string probePath: Quickshell.shellPath("winbar-probe.py")

    Component {
        id: probeC
        Process {
            id: pr
            property string addr: ""
            stdout: StdioCollector {
                onStreamFinished: {
                    var res = null;
                    try { res = JSON.parse(String(this.text)); } catch (e) { res = null; }
                    if (!res || typeof res.bare !== "boolean")
                        res = { bare: true, why: "could not be judged (shown, so the window can be closed)", toolkit: "" };
                    deco.probed[pr.addr] = res;
                    delete deco._asked[pr.addr];
                    deco.rev++;
                    deco.refresh();
                    pr.destroy(200);
                }
            }
        }
    }
    function _probe(w) {
        if (deco._asked[w.address] || deco.probed[w.address]) return;
        deco._asked[w.address] = true;
        deco.probes++;
        probeC.createObject(deco, {
            addr: w.address,
            command: ["python3", "-I", deco.probePath, String(w.pid), w.cls, w.xw ? "1" : "0", w.title],
            running: true
        });
    }

    // "always" | "never" | "auto" for an app (window class)
    function modeOf(cls) {
        cls = String(cls || "").toLowerCase();
        if (deco.alwaysList.indexOf(cls) >= 0) return "always";
        if (deco.neverList.indexOf(cls) >= 0) return "never";
        return "auto";
    }
    function setMode(cls, m) {
        cls = String(cls || "").toLowerCase().replace(/,/g, "");
        if (!cls) return;
        var al = deco.alwaysList.filter(function (c) { return c !== cls; });
        var nl = deco.neverList.filter(function (c) { return c !== cls; });
        if (m === "always") al.push(cls);
        else if (m === "never") nl.push(cls);
        SettingsStore.setValues({ "win_bars_always": al.join(","), "win_bars_never": nl.join(",") });
        deco.rev++;
        deco.refresh();
    }

    // { show, why, pending }
    function verdict(w) {
        if (!w) return { show: false, why: qsTr("no such window") };
        if (!deco.on) return { show: false, why: qsTr("title bars are switched off") };
        var cls = w.cls.toLowerCase();
        if (cls === "org.quickshell") return { show: false, why: qsTr("a Nyxus window (its own title bar)") };
        var mode = deco.modeOf(cls);
        if (mode === "never") return { show: false, why: qsTr("you chose: never for this app") };
        if (!w.floating) return { show: false, why: qsTr("tiled") };
        if (w.fs === 2) return { show: false, why: qsTr("full screen") };
        if (w.w < deco.minW || w.h < deco.minH) return { show: false, why: qsTr("too small to be a main window") };
        if (mode === "always") return { show: true, why: qsTr("you chose: always for this app") };
        if (cls === "" && w.title === "") return { show: false, why: qsTr("unnamed (a menu or tooltip)") };
        if (deco.ownRx.test(cls)) return { show: false, why: qsTr("known to draw its own title bar") };
        if (deco.bareRx.test(cls) && !w.xw && cls.indexOf("ghostty") < 0) return { show: true, why: qsTr("known to have no title bar") };
        var p = deco.probed[w.address];
        if (!p) return { show: false, why: qsTr("being judged"), pending: true };
        return { show: p.bare === true, why: p.why };
    }

    // ── the bars ─────────────────────────────────────────────────────────
    // bars: bottom-most first.
    //   { address, cls, app, icon, title, active, pinned, zone, mon,
    //     wx, wy, ww, wh        the window
    //     x, y, w, h            the plate (layout coordinates)
    //     tucked                the plate had to sit inside the window's top (no room above)
    //     cuts: [{x,y,w,h,r}]   what lies over it (windows and plates above it in the stack) }
    property var bars: []
    property var inputRects: []     // [{ mon, x, y, w, h, address }] the parts of the plates that can be pointed at
    property var shown: ({})        // addr -> true
    readonly property int count: deco.bars.length
    function shownFor(a) { return deco.shown[WinCtl.addr(a)] === true; }
    // how much lower a snap zone must start for this window (0 = it has no bar)
    function insetFor(a) {
        a = WinCtl.addr(a);
        if (deco.shown[a] === true) return deco.inset;
        var w = WinCtl.byAddr[a];
        return (w && deco.verdict(w).show) ? deco.inset : 0;
    }

    // the app a window belongs to: by its class, else by the name of the program that owns it
    function _exeOf(w) {
        var p = deco.probed[w.address];
        return (p && p.exe) ? String(p.exe) : "";
    }
    function entryFor(w) {
        var de = w.cls.length ? DesktopEntries.heuristicLookup(w.cls) : null;
        if (de) return de;
        var exe = deco._exeOf(w);
        if (!exe.length) return null;
        return DesktopEntries.heuristicLookup(exe) || deco._byProgram(exe);
    }
    // The desktop entry that STARTS this program (its Exec's program is `exe`), for a window whose class names
    // no app: ghostty started with its own class or without a session bus ("GTK Application"), a Java or Wine
    // window. Interpreters never match (python3 is not "the Python app"). Worked out once per program.
    // Several entries can start the same program: a terminal is also the program behind every "open X in a
    // terminal" entry (`ghostty -e …`). Those name something else, so the program's own entry wins: an Exec
    // that hands the program another command (-e, -x, -c, --command, --) or another identity (--class) ranks
    // last, a hidden entry below a shown one.
    property var _progCache: ({})
    readonly property var _interpRx: /^(python[0-9.]*|perl[0-9.]*|ruby[0-9.]*|node(js)?|java|sh|bash|dash|zsh|env|gjs.*|lua.*|wine.*|flatpak|electron[0-9]*)$/
    readonly property var _launchArgRx: /^(-e|-x|-c|--|--command(=.*)?|-e=.*|--class(=.*)?|--app-id(=.*)?|--title(=.*)?)$/
    function _byProgram(exe) {
        exe = String(exe || "").toLowerCase();
        if (!exe.length || deco._interpRx.test(exe)) return null;
        if (deco._progCache[exe] !== undefined) return deco._progCache[exe];
        var vals = DesktopEntries.applications ? DesktopEntries.applications.values : [], hit = null, best = 0;
        for (var i = 0; i < vals.length; i++) {
            var cmd = vals[i].command || [];
            var k = 0;
            if (cmd.length && String(cmd[0]).replace(/^.*\//, "") === "env")
                for (k = 1; k < cmd.length && String(cmd[k]).indexOf("=") > 0; k++) {}
            if (k >= cmd.length || String(cmd[k]).replace(/^.*\//, "").toLowerCase() !== exe) continue;
            var own = true;
            for (var j = k + 1; j < cmd.length; j++) if (deco._launchArgRx.test(String(cmd[j]))) own = false;
            // (a tie goes to the entry named after the program: the same one its own class would have found)
            var score = 1 + (own ? 2 : 0) + (vals[i].noDisplay ? 0 : 1)
                      + (String(vals[i].id || "").toLowerCase().indexOf(exe) >= 0 ? 0.5 : 0);
            if (score > best) { best = score; hit = vals[i]; }
        }
        deco._progCache[exe] = hit;
        return hit;
    }
    Connections {
        target: DesktopEntries
        function onApplicationsChanged() { deco._progCache = ({}); deco.rev++; deco.refresh(); }
    }
    function plateInputRect(b) {
        if (!b) return null;
        if (!b.tucked) return { x: b.x, y: b.y, w: b.w, h: b.h };
        const hw = Math.min(b.w, deco.tuckedMaxW);
        const hh = Math.min(b.h, deco.tuckedH);
        return { x: b.x + Math.round((b.w - hw) / 2), y: b.y, w: hw, h: hh };
    }
    function _onScreen(w) {
        if (!w || w.mini || w.vis === false) return false;
        for (let i = 0; i < WinCtl.mons.length; i++) {
            const m = WinCtl.mons[i];
            if (w.special ? (m.special !== "" && m.special === w.wsName)
                          : (m.wsId > 0 && w.wsId > 0 && m.wsId === w.wsId)) return true;
        }
        return false;
    }
    function _geom(w) {
        var d = deco.drag;
        if (d && d.moved && d.addr === w.address) return { x: d.x, y: d.y, w: d.w, h: d.h };
        var lv = WinCtl.live;
        if (lv && lv.addr === w.address) return lv;
        return w;
    }
    function _rank(w) { return (w.pinned ? 2000000 : 0) + (w.special ? 1000000 : 0) + (w.z | 0); }

    function refresh() { refreshLater.restart(); }
    Timer { id: refreshLater; interval: 0; onTriggered: deco._rebuild() }

    function _rebuild() {
        var wins = WinCtl.wins, out = [], shown = {}, stack = [];
        var i, w, v;
        // a drag whose window has gone (closed, or taken away mid-press) ends here: nothing will release it
        if (deco.drag && !WinCtl.byAddr[deco.drag.addr]) deco.cancelDrag();
        // anything left over from windows that are gone
        for (var k in deco.probed) if (!WinCtl.byAddr[k]) delete deco.probed[k];
        for (k in deco._roomed) if (!WinCtl.byAddr[k]) delete deco._roomed[k];
        // a full-screen window hides everything else on its desktop (and the bars' layer with it)
        var fsWs = {};
        for (i = 0; i < wins.length; i++) if (wins[i].fs === 2 && !wins[i].mini && wins[i].vis !== false) fsWs[wins[i].wsName] = true;
        for (i = 0; i < wins.length; i++) {
            w = wins[i];
            if (!deco._onScreen(w) || w.w <= 0 || w.h <= 0) continue;
            stack.push(w);
        }
        stack.sort(function (p, q) { return deco._rank(p) - deco._rank(q); });
        var items = [];
        for (i = 0; i < stack.length; i++) {
            w = stack[i];
            var g = deco._geom(w);
            var m = WinCtl.monAt(g.x + g.w / 2, g.y + Math.min(g.h, 40) / 2) || WinCtl.monById(w.mon);
            // while the bar is held, its plate stays on the screen where the press began (the surface that holds
            // the press must not be taken away from under the pointer); it moves to the new screen on release
            var dr = deco.drag;
            if (dr && dr.moved && dr.addr === w.address && dr.home) m = WinCtl.monById(dr.home) || m;
            v = fsWs[w.wsName] ? { show: false } : deco.verdict(w);
            // asked once for every real window, also where the answer is already known (it brings the program's
            // name, which finds the icon of a window whose class matches no desktop entry)
            if (v.pending || (v.show && !deco.probed[w.address])) deco._probe(w);
            var it = { w: w, g: g, m: m, bar: null };
            if (v.show && m) {
                var by = g.y - deco.gap - deco.barH, tucked = false;
                if (by < m.wy) {
                    by = m.wy; tucked = true;
                    if (!deco._roomed[w.address] && w.fs === 0 && !WinCtl.snapRec[w.address] && !WinCtl.lmbDown && !WinCtl.rmbDown && g === w) deco._makeRoom(w, m);
                }
                var de = deco.entryFor(w);
                it.bar = {
                    address: w.address, cls: w.cls, title: w.title,
                    app: (de && de.name) ? String(de.name) : (deco._exeOf(w) || w.cls || w.title),
                    icon: (de && de.icon) ? String(de.icon) : deco._exeOf(w),
                    active: WinCtl.activeAddr === w.address, pinned: w.pinned,
                    zone: w.fs === 1 ? "max" : (WinCtl.snapRec[w.address] ? WinCtl.snapRec[w.address].zone : ""),
                    mon: m.name, wx: g.x, wy: g.y, ww: g.w, wh: g.h,
                    x: g.x, y: by, w: g.w, h: deco.barH, tucked: tucked, cuts: []
                };
                shown[w.address] = true;
            }
            items.push(it);
        }
        // what lies over each plate: every window (and its plate) higher in the stack
        let rects = [];
        for (i = 0; i < items.length; i++) {
            const b = items[i].bar;
            if (!b) continue;
            // A tucked bar overlaps its own window's top edge: only the compact centred drag handle
            // claims pointer input so the app's own top-left and top-right controls stay clickable.
            const bRect = deco.plateInputRect(b);
            let vis = [bRect];
            const mm = items[i].m;
            // never over the taskbar's strip or off the screen
            vis = deco._clipTo(vis, mm.wx, mm.wy, mm.ww, mm.wh);
            for (let j = i + 1; j < items.length; j++) {
                const o = items[j];
                const cut = { x: o.g.x, y: o.g.y, w: o.g.w, h: o.g.h, r: deco.winRadius };
                if (deco._hits(cut, bRect)) { b.cuts.push(cut); vis = deco._minus(vis, cut); }
                // (a higher plate is simply drawn over this one; only the pointer needs to know)
                if (o.bar) vis = deco._minus(vis, deco.plateInputRect(o.bar));
            }
            // a tucked plate sits over its own window's top edge: that part is not cut
            for (let q = 0; q < vis.length; q++)
                if (vis[q].w >= 4 && vis[q].h >= 4)
                    rects.push({ mon: b.mon, x: vis[q].x, y: vis[q].y, w: vis[q].w, h: vis[q].h, address: b.address });
            out.push(b);
        }
        // Nothing changed (the usual case for a re-read with no news): assign nothing, so no binding, mask or
        // frame of the bars' surface is touched. Idle must cost the bars nothing (decision 12-04 #20).
        deco.rebuilds++;
        var sig = JSON.stringify(out) + "|" + JSON.stringify(rects);
        if (sig !== deco._sig) {
            deco._sig = sig;
            deco.changes++;
            deco.shown = shown;
            deco.bars = out;
            deco.inputRects = rects;
        }
        deco._convertMax();
    }
    property string _sig: ""
    property int rebuilds: 0        // how often the bar list was worked out …
    property int changes: 0         // … and how often that changed anything on screen
    // A window that gets a bar while it stands too close to the top of the screen is moved down once, so the
    // bar has its place above it (what any window frame does). Once per window: if you then push it back up
    // yourself, it stays where you put it and the bar sits on the window's top edge instead.
    property var _roomed: ({})
    property int roomed: 0
    function _makeRoom(w, m) {
        deco._roomed[w.address] = true;
        deco.roomed++;
        deco._glide();
        var ny = m.wy + deco.inset;
        var nh = Math.min(w.h, m.wy + m.wh - ny);
        WinCtl.d("movewindowpixel exact " + Math.round(w.x) + " " + Math.round(ny) + ",address:" + w.address);
        if (nh < w.h && nh >= deco.minH)
            WinCtl.d("resizewindowpixel exact " + Math.round(w.w) + " " + Math.round(nh) + ",address:" + w.address);
        WinCtl.touch();
    }
    function _hits(a, b) { return a.x < b.x + b.w && a.x + a.w > b.x && a.y < b.y + b.h && a.y + a.h > b.y; }
    function _clipTo(list, x, y, w, h) {
        var out = [];
        for (var i = 0; i < list.length; i++) {
            var r = list[i];
            var x0 = Math.max(r.x, x), y0 = Math.max(r.y, y), x1 = Math.min(r.x + r.w, x + w), y1 = Math.min(r.y + r.h, y + h);
            if (x1 > x0 && y1 > y0) out.push({ x: x0, y: y0, w: x1 - x0, h: y1 - y0 });
        }
        return out;
    }
    // list of rectangles minus one rectangle
    function _minus(list, c) {
        var out = [];
        for (var i = 0; i < list.length; i++) {
            var r = list[i];
            if (!deco._hits(c, r)) { out.push(r); continue; }
            var rx1 = r.x + r.w, ry1 = r.y + r.h, cx1 = c.x + c.w, cy1 = c.y + c.h;
            if (c.y > r.y) out.push({ x: r.x, y: r.y, w: r.w, h: c.y - r.y });
            if (cy1 < ry1) out.push({ x: r.x, y: cy1, w: r.w, h: ry1 - cy1 });
            var my0 = Math.max(r.y, c.y), my1 = Math.min(ry1, cy1);
            if (c.x > r.x) out.push({ x: r.x, y: my0, w: c.x - r.x, h: my1 - my0 });
            if (cx1 < rx1) out.push({ x: cx1, y: my0, w: rx1 - cx1, h: my1 - my0 });
        }
        return out;
    }

    // A barred window that was maximised by the compositor's own state (Super+Shift+F, a program asking) would
    // cover the whole work area with no room for its bar: turn that into "maximised under the bar".
    property var _converted: ({})
    function _convertMax() {
        for (var i = 0; i < deco.bars.length; i++) {
            var b = deco.bars[i], w = WinCtl.byAddr[b.address];
            if (!w || w.fs !== 1) { delete deco._converted[b.address]; continue; }
            if (deco._converted[b.address]) continue;
            deco._converted[b.address] = true;
            (function (a) {
                WinCtl.setMax(a, false);
                WinCtl.sync(function () { WinCtl.snap(a, "max"); });
            })(b.address);
        }
    }

    Connections {
        target: WinCtl
        function onWinsChanged() { deco.warm(); deco.refresh(); }
        function onMonsChanged() { deco.warm(); deco.refresh(); }
        function onActiveAddrChanged() { deco.warm(); deco.refresh(); }
        function onLiveChanged() { deco.warm(); if (deco.count > 0 || WinCtl.live === null) deco.refresh(); }
        function onLmbDownChanged() { deco.warm(); }
        function onRmbDownChanged() { deco.warm(); }
        function onSnapRevChanged() { deco._glide(); deco.refresh(); }
    }
    // A plate GLIDES only when the shell itself has just placed its window (snap, maximise, restore, make room):
    // the compositor eases those, and the plate uses the same curve and time. Any other change of place (the
    // program resized itself, something moved it at once) is followed at once.
    property bool gliding: false
    function _glide() { deco.gliding = true; glideEnd.restart(); }
    Timer { id: glideEnd; interval: deco.moveMs + 200; onTriggered: deco.gliding = false }
    onOnChanged: deco.refresh()
    onAlwaysListChanged: deco.refresh()
    onNeverListChanged: deco.refresh()
    Component.onCompleted: { deco.refresh(); deco._readAnim(); }

    // The quiet check for windows that moved or resized without an event (see the header). Only with a bar up,
    // and only for a few seconds after something happened (a window event, any compositor event, a press or
    // release): once nothing has changed for `warmMs` it stops, so an idle desktop asks for nothing.
    property bool hot: false
    property int warmMs: 5000
    function warm() { deco.hot = true; coolDown.restart(); }
    Timer { id: coolDown; interval: deco.warmMs; onTriggered: deco.hot = false }
    Timer {
        interval: 330
        repeat: true
        running: deco.hot && deco.count > 0 && !deco.dragging && !WinCtl.lmbDown && !WinCtl.rmbDown && !deco.locked
        onTriggered: WinCtl.recheck()
    }

    // ── how the compositor animates a window that is moved for it (snap, maximise) ──
    // The plate glides with the same curve and time, so the two arrive together.
    property int moveMs: 400
    property var moveCurve: [0.16, 1.0, 0.2, 1.0, 1.0, 1.0]
    property bool moveAnimated: true
    function _readAnim() {
        WinCtl.ask("j/getoption decoration:rounding", function (t) {
            var o = WinCtl._json(t);
            if (o && typeof o["int"] === "number" && o["int"] >= 0 && o["int"] !== deco.winRadius) {
                deco.winRadius = o["int"];
                deco.refresh();
            }
        });
        WinCtl.ask("j/animations", function (t) {
            var a = WinCtl._json(t);
            if (!a || !a.length || !a[0]) return;
            var row = null, i;
            for (i = 0; i < a[0].length; i++) if (a[0][i].name === "windowsMove") row = a[0][i];
            if (!row) return;
            deco.moveAnimated = row.enabled !== false;
            deco.moveMs = Math.max(60, Math.min(1200, Math.round((Number(row.speed) || 4) * 100)));
            var bz = a[1] || [];
            for (i = 0; i < bz.length; i++)
                if (bz[i].name === row.bezier)
                    deco.moveCurve = [bz[i].X0, bz[i].Y0, bz[i].X1, bz[i].Y1, 1.0, 1.0];
        });
    }
    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            if (deco.count > 0) deco.warm();
            if (String(ev.name || "") === "configreloaded") deco._readAnim();
        }
    }

    // ── actions ──────────────────────────────────────────────────────────
    // winbar-1212 THE JUMP. Raising a window from its bar must not move the pointer: the hand is ON the bar, with a
    // button down. Hyprland's focuswindow always ends by warping the pointer to the middle of the window it focused
    // (v0.56.2 src/config/shared/actions/ConfigActions.cpp, Actions::focus: fullWindowFocus(...); window->warpCursor();
    // only cursor:no_warps stops it, src/pointer/PointerController.cpp). So a press on the bar of a window that was
    // not in front threw the pointer to the middle of that window, the next motion was far past the drag slop, and
    // the window was dragged by that jump (and a right-click menu opened where the pointer had been thrown to).
    // The focus is asked for with warping held off for that one request, and put back as it was in the same
    // request; nothing in the compositor's config files is touched and nothing stays changed.
    property int quietFocuses: 0
    property int warpRestores: 0
    function _focusQuiet(a) {
        deco.quietFocuses++;
        WinCtl.ask("j/getoption cursor:no_warps", function (t) {
            var o = WinCtl._json(t);
            var was = (o && typeof o["int"] === "number") ? o["int"] : 0;
            var go = "dispatch focuswindow address:" + a + ";dispatch alterzorder top,address:" + a;
            WinCtl.ask("[[BATCH]]" + (was ? go : "keyword cursor:no_warps 1;" + go + ";keyword cursor:no_warps 0"), function () {
                // safety net: whatever happened to the batch (a window that closed meanwhile, a dropped socket), the option
                // must end up as it was. Read it back and put it right if it is not; never leave warping off.
                WinCtl.ask("j/getoption cursor:no_warps", function (t2) {
                    var o2 = WinCtl._json(t2);
                    var now = (o2 && typeof o2["int"] === "number") ? o2["int"] : was;
                    if (now !== was) { deco.warpRestores++; WinCtl.ask("keyword cursor:no_warps " + was, null); }
                });
            });
            WinCtl.touch();
        });
    }
    // true when the window had to be focused (so a pointer jump right after this is the compositor's, not the hand's)
    function raise(a) {
        a = WinCtl.addr(a);
        if (!a) return false;
        if (WinCtl.activeAddr !== a) { deco._focusQuiet(a); return true; }
        WinCtl.d("alterzorder top,address:" + a);
        WinCtl.touch();
        return false;
    }
    function lower(a) {
        a = WinCtl.addr(a);
        if (a) { WinCtl.d("alterzorder bottom,address:" + a); WinCtl.touch(); }
    }
    function close(a) { WinCtl.close(a); }
    function minimise(a) { WinCtl.minimise(a); }
    function toggleMax(a) { deco.raise(a); WinCtl.toggleMax(a); }
    function isMax(a) { return WinCtl.zoneOf(a) === "max"; }

    // ── dragging by the bar ──────────────────────────────────────────────
    // drag: { addr, px, py (pointer at the press, layout px), ox, oy (window at the press), x, y, w, h (now),
    //         moved, sentX, sentY, zone, mon, pre }
    property var drag: null
    readonly property bool dragging: deco.drag !== null && deco.drag.moved === true
    property bool locked: false     // the lock screen is up (shell.qml binds it): nothing to keep in step
    property int dragSends: 0
    property int drags: 0
    property int swaps: 0
    property int frames: 0          // frames drawn by the bars' surfaces (WinBars), for the idle check
    property double _flushedAt: 0
    // If the frame signal ever stops coming (a surface that is not being redrawn), the window still follows.
    Timer {
        interval: 24
        repeat: true
        running: deco.dragging
        onTriggered: if (Date.now() - deco._flushedAt > 40) deco.flush()
    }
    readonly property int dragSlop: 5
    // winbar-1212: no hand moves this far between two pointer events before it has even left the slop. A first
    // motion further than this from a press that focused its window is the compositor having moved the pointer
    // after all (a build or a setting the quiet focus above does not cover): the drag is re-based there and the
    // window stays where it is.
    readonly property int jumpPx: 64
    // an edge zone only counts once the bar has really been dragged: a click with a shaky hand on a bar that sits
    // at the top of the screen is a click, not "maximise" (the pointer is already inside the top zone there)
    readonly property int zoneArmPx: 24
    property int jumpsCaught: 0

    function press(a, px, py) {
        a = WinCtl.addr(a);
        var w = WinCtl.byAddr[a];
        if (!w) return;
        var focused = deco.raise(a);
        WinCtl._dragOff = true;         // this press is ours (the button's own event may come before or after)
        WinCtl.drag = null;
        deco.drag = { addr: a, px: px, py: py, ox: w.x, oy: w.y, x: w.x, y: w.y, w: w.w, h: w.h,
                      moved: false, sentX: w.x, sentY: w.y, zone: "", mon: null, pre: null, home: w.mon,
                      settle: focused, armed: false };
    }
    function motion(px, py) {
        if (!deco.drag) return;
        // a NEW object every time: assigning the same object back to a `var` property announces nothing, and
        // `dragging` (and with it the frame-synced sending) would never learn that the drag began
        var d = Object.assign({}, deco.drag);
        var far = Math.abs(px - d.px) + Math.abs(py - d.py);
        if (!d.moved) {
            if (d.settle && far > deco.jumpPx) {
                d.px = px; d.py = py; d.settle = false;
                deco.jumpsCaught++;
                deco.drag = d;
                return;
            }
            if (far < deco.dragSlop) return;
            d.settle = false;
            d.moved = true;
            deco.drags++;
            var w = WinCtl.byAddr[d.addr];
            // a snapped or maximised window comes off the snap as it is picked up, at its own size, under the pointer
            var rec = WinCtl.snapRec[d.addr];
            if (w && rec) {
                var pre = rec.pre;
                var fx = w.w > 0 ? Math.max(0.05, Math.min(0.95, (d.px - w.x) / w.w)) : 0.5;
                d.pre = pre;
                d.ox = Math.round(d.px - fx * pre.w);
                d.oy = w.y;
                d.w = pre.w; d.h = pre.h;
                WinCtl._dropSnap(d.addr);
                WinCtl.d("resizewindowpixel exact " + Math.round(pre.w) + " " + Math.round(pre.h) + ",address:" + d.addr);
            }
            // the compositor must not ease a window that is following the pointer
            WinCtl.d("setprop address:" + d.addr + " no_anim 1");
        }
        var m = WinCtl.monAt(px, py);
        var nx = Math.round(d.ox + (px - d.px)), ny = Math.round(d.oy + (py - d.py));
        // the plate never leaves the top of the screen the pointer is on (as on Windows and macOS)
        if (m && ny - deco.inset < m.wy) ny = m.wy + deco.inset;
        d.x = nx; d.y = ny;
        // screen edges: the same zones as any other window drag
        if (far >= deco.zoneArmPx) d.armed = true;
        var z = (WinCtl.snapDragOn && m && d.armed) ? WinCtl.zoneAt(px, py, m) : "";
        if (z !== d.zone || (m && d.mon && m.id !== d.mon.id)) {
            d.zone = z; d.mon = m;
            if (z === "") WinCtl.preview = null;
            else {
                var r = WinCtl.zoneRect(z, m, d.addr);
                WinCtl.preview = { x: r.x, y: r.y, w: r.w, h: r.h, mon: m.name, zone: z,
                                   from: { x: d.x, y: d.y, w: d.w, h: d.h } };
            }
        }
        deco.drag = d;
        deco._rebuild();                // this frame, not the next
    }
    // called by the surface that shows the dragged plate, right after a frame was handed to the compositor
    function flush() {
        var d = deco.drag;
        if (!d || !d.moved) return;
        if (d.x === d.sentX && d.y === d.sentY) return;
        d.sentX = d.x; d.sentY = d.y;
        deco._flushedAt = Date.now();
        deco.dragSends++;
        WinCtl.d("movewindowpixel exact " + d.x + " " + d.y + ",address:" + d.addr);
    }
    function release(px, py) {
        var d = deco.drag;
        if (!d) return false;
        var moved = d.moved;
        if (moved) {
            deco.flush();
            WinCtl.d("setprop address:" + d.addr + " no_anim unset");
            var z = d.zone, m = d.mon, a = d.addr;
            var pre = d.pre ? d.pre : (WinCtl._normal[a] ? WinCtl._normal[a] : { x: d.ox, y: d.oy, w: d.w, h: d.h });
            WinCtl.preview = null;
            // keep the plate where the window was let go until the compositor's list says the same
            var w = WinCtl.byAddr[a];
            if (w) { w.x = d.x; w.y = d.y; w.w = d.w; w.h = d.h; }
            deco.drag = null;
            if (z !== "" && WinCtl.snapDragOn) WinCtl.sync(function () { WinCtl.snap(a, z, m, pre); });
            else WinCtl.touch();
        } else {
            deco.drag = null;
        }
        deco.refresh();
        return moved;
    }
    function cancelDrag() {
        var d = deco.drag;
        if (!d) return;
        if (d.moved) WinCtl.d("setprop address:" + d.addr + " no_anim unset");
        WinCtl.preview = null;
        deco.drag = null;
        WinCtl.touch();
    }

    // ── the window menu (right-click on a bar; `qs ipc call winbar menu` for the window you are in) ──
    function appName(w) {
        var de = deco.entryFor(w);
        return (de && de.name) ? String(de.name) : (deco._exeOf(w) || w.cls || qsTr("this app"));
    }
    function menuEntries(a) {
        a = WinCtl.addr(a);
        var w = WinCtl.byAddr[a];
        if (!w) return [];
        var zone = WinCtl.zoneOf(a), maxed = zone === "max";
        var mode = deco.modeOf(w.cls), app = deco.appName(w), has = deco.shownFor(a);
        var desks = [];
        for (var i = 1; i <= 10; i++) {
            (function (n) {
                desks.push({ label: qsTr("Desktop %1").arg(n), check: w.wsId === n,
                             action: function () { WinCtl.toDesktop(a, String(n)); } });
            })(i);
        }
        var rows = [
            { label: maxed ? qsTr("Restore") : qsTr("Maximise"), icon: "win", hint: maxed ? "Super+Down" : "Super+Up",
              action: function () { deco.toggleMax(a); } },
            { label: qsTr("Minimise"), icon: "minus", hint: "Super+M", action: function () { deco.minimise(a); } },
            { separator: true },
            { label: qsTr("Snap left"), check: zone === "left", hint: "Super+Left",
              action: function () { WinCtl.sync(function () { WinCtl.snap(a, "left"); }); } },
            { label: qsTr("Snap right"), check: zone === "right", hint: "Super+Right",
              action: function () { WinCtl.sync(function () { WinCtl.snap(a, "right"); }); } },
            { separator: true },
            { label: qsTr("Move to desktop"), icon: "layers", items: desks },
            { label: qsTr("Always on top"), check: w.pinned, action: function () { WinCtl.togglePinned(a); } },
            { separator: true }
        ];
        if (w.cls.toLowerCase() !== "org.quickshell" && w.cls !== "") {
            rows.push({ label: qsTr("Title bar"), items: [
                { label: qsTr("Automatic"), check: mode === "auto", action: function () { deco.setMode(w.cls, "auto"); } },
                { label: qsTr("Always show for %1").arg(app), check: mode === "always", action: function () { deco.setMode(w.cls, "always"); } },
                { label: qsTr("Never show for %1").arg(app), check: mode === "never", action: function () { deco.setMode(w.cls, "never"); } }
            ] }, { separator: true });
        }
        rows.push({ label: qsTr("Close"), icon: "x", hint: "Alt+F4", danger: true, confirm: false, why: "closes-window",
                    action: function () { deco.close(a); } });
        return rows;
    }
    // at layout point (x, y) on the named monitor
    function openMenu(a, x, y, monName) {
        a = WinCtl.addr(a);
        var w = WinCtl.byAddr[a];
        if (!w) return "no such window";
        var scr = null, all = Quickshell.screens, mon = null;
        for (var i = 0; i < WinCtl.mons.length; i++) if (WinCtl.mons[i].name === monName) mon = WinCtl.mons[i];
        for (i = 0; i < all.length; i++) if (all[i].name === monName) scr = all[i];
        Menu.openAt(x - (mon ? mon.x : 0), y - (mon ? mon.y : 0), deco.menuEntries(a), scr,
                    w.title.length ? w.title : deco.appName(w), "");
        return "ok";
    }
    // the window menu for the window you are in, at its top-left corner (Alt+Space on other systems)
    function menuForActive() {
        if (!WinCtl.haveHypr) return "no compositor";
        WinCtl.sync(function () {
            var a = WinCtl.activeAddr, w = WinCtl.byAddr[a];
            if (!w || w.mini) return;
            var m = WinCtl.monOfWin(w) || WinCtl.focusedMon();
            if (!m) return;
            deco.openMenu(a, Math.max(m.wx + 8, w.x + 10), Math.max(m.wy + 8, w.y + 10), m.name);
        });
        return "ok";
    }

    // ── what main can ask (`qs ipc call winbar status`) ──────────────────
    function status() {
        return JSON.stringify({
            on: deco.on, supported: deco.supported, bars: deco.bars.map(function (b) {
                return { address: b.address, cls: b.cls, title: b.title, x: b.x, y: b.y, w: b.w, h: b.h,
                         active: b.active, zone: b.zone, cuts: b.cuts.length, tucked: b.tucked, mon: b.mon };
            }),
            inputRects: deco.inputRects.length, probes: deco.probes, roomed: deco.roomed, drags: deco.drags, dragSends: deco.dragSends, quietFocuses: deco.quietFocuses, warpRestores: deco.warpRestores, jumpsCaught: deco.jumpsCaught, swaps: deco.swaps, frames: deco.frames, rebuilds: deco.rebuilds, changes: deco.changes,
            dragging: deco.dragging, always: deco.alwaysList, never: deco.neverList,
            moveMs: deco.moveMs, rechecks: WinCtl.rechecks, recheckHits: WinCtl.recheckHits
        });
    }
    // For Settings › Windows › Title bars: one row per app that is open or that you have set.
    //   [{ cls, name, icon, mode, why }]
    readonly property var apps: {
        var r = deco.rev, wins = WinCtl.wins, seen = {}, out = [], i, cls;      // (rev: re-evaluate on a judgement)
        function add(cls, w) {
            if (!cls || cls === "org.quickshell" || seen[cls]) return;
            seen[cls] = true;
            var de = w ? deco.entryFor(w) : DesktopEntries.heuristicLookup(cls), mode = deco.modeOf(cls), why;
            if (mode === "always") why = qsTr("Always wears a Nyxus title bar");
            else if (mode === "never") why = qsTr("Never wears one");
            else if (!w) why = qsTr("Automatic");
            else {
                // in words, not in toolkit terms (`qs ipc call winbar why` keeps the technical reason)
                var v = deco.verdict(w), p = deco.probed[w.address];
                why = v.pending ? qsTr("Automatic · being looked at")
                    : v.show ? qsTr("Automatic · it has no title bar of its own, so it wears one")
                    : (p && v.why === p.why) ? qsTr("Automatic · it draws its own title bar")
                    : qsTr("Automatic · none: %1").arg(v.why);
            }
            out.push({ cls: cls, name: (de && de.name) ? String(de.name) : cls,
                       icon: (de && de.icon) ? String(de.icon) : cls, mode: mode, why: why });
        }
        for (i = 0; i < wins.length; i++) add(wins[i].cls.toLowerCase(), wins[i]);
        for (i = 0; i < deco.alwaysList.length; i++) add(deco.alwaysList[i], null);
        for (i = 0; i < deco.neverList.length; i++) add(deco.neverList[i], null);
        out.sort(function (p, q) { return p.name.toLowerCase() < q.name.toLowerCase() ? -1 : 1; });
        return out;
    }

    // every window and why it has (or has not) a bar
    function why() {
        return JSON.stringify(WinCtl.wins.map(function (w) {
            var v = deco.verdict(w), p = deco.probed[w.address];
            return { cls: w.cls, title: w.title, show: v.show === true && deco.shownFor(w.address), verdict: v.why,
                     toolkit: p ? p.toolkit : "" };
        }));
    }
}
