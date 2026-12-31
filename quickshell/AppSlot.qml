// Nyxus Suxyn — APP SLOT (perf-memory, 2026-12-05; v2 perf-memory-1212, 2026-12-12). An app window exists only while it is used.
//
// WHY. Every app used to be declared straight in shell.qml, so all 21 were built at login and never let go. Measured in
// the sealed fence on 2026-12-12: 600,000 objects and 1.7 GB 40 s after login, before anything was opened, two thirds of it
// app windows nobody had asked for; and each first open added another ~35 MB (scene graph, GL context, glyphs, textures)
// that closing never gave back.
//
// WHAT. `AppSlot { target: "weather"; flag: "weatherOpen"; Weather {} }`
//   · Bus.weatherOpen turns true -> the app is built a few ms per frame (nothing else on screen stands still) for up to
//                           `rushMs`, the rest in one go, then it appears;
//   · it is closed       -> it STAYS BUILT (a reopen is instant). It is released only when
//                           (a) the shell's memory is under pressure (AppPolicy.qml: shell anonymous memory over its budget, or
//                               the machine's MemAvailable low): the closed app that was closed longest ago goes first, one
//                               every AppPolicy.cooldownMs, until the pressure is gone; or
//                           (b) it has been closed and untouched for AppPolicy.idleMs (15 min);
//                           NEVER on a short timer (perf-memory-keep-1213: the 30 s rule made every reopen a rebuild);
//   · it is NEVER released while it has work (holdReason()): `keepAlive`, `busy` or `unsavedWork` on the app (or a function
//     `slotUnsaved()` for state a binding cannot see), a running Process, a pending one-shot Timer (a debounced save), or any
//     object in it that says `slotDirty: true` (a text field that was typed in and not sent). `property bool slotIgnore: true`
//     on a Process or Timer says "this one is only a watcher, it may go with the app". A kept app is asked again later;
//   · `warm: true` builds it once, shortly after login (`bootMs`), so it opens instantly: the owner's everyday set. A warm app is
//     exempt from (b); only memory pressure can release it, after every non-warm closed app;
//   · `boot: true` builds it once, shortly after login, for an app with something to check at start-up (mail accounts); it
//     is then an ordinary closed app (released by (a) or (b) when nothing holds it);
//   · `stay: true` builds it shortly after login and never lets go: for an app whose hotkey must act at once (Print must
//     catch what is on screen now, not half a second from now);
//   · run(fn) runs fn(app) once the app is there, building it if it has to.
//
// COMPILED LATE (login-speed-1213). `AppSlot { target: "weather"; …; src: "Weather.qml" }` names the app's FILE instead of
// writing `Weather {}`. Quickshell serves every config file as `qs:@/qs/…`, and Qt keeps its compiled-QML disk cache only
// for local `file:` URLs ("File has to be a local file", qt.qml.diskcache), so the whole shell is compiled from source on
// every start: 3.1 s of the 4 s before the first frame (qmlprofiler, fence 12-13), and the 21 apps were 1.7 s of it, for
// windows nobody sees at login. Written as `Weather {}` an app is compiled before anything can be drawn; named by `src` it
// is compiled on Qt's loader thread (the shell keeps drawing: longest frame gap 17 ms while Calendar compiled) once the
// desktop is up (Bus.loginSkyWait false, + `prepMs`). Asked for before that: build()/run() wait for it; buildNow() (a
// script that needs the answer now) compiles it on the spot, synchronously, ~40-270 ms, as the inline form did at start.
// Each app by its OWN file, on purpose: one file holding all 21 as `Component { App {} }` was tried and compiled every app on
// the GUI thread in one 1.8 s freeze (qmlprofiler); each file by URL compiles on the loader thread.
//
// A RELOAD (T-0150). Quickshell's LazyLoader, deleted while it is still building, never lets go of the half-built window: the tree
// lives on without its engine, and the next binding or animation in it ends the shell (segmentation fault, about 1 reload in 3).
// So a build must not be under way when the old shell goes: `_ending` below finishes it and starts no other.
//
// SCRIPTS. The app's own IpcHandler is never registered (`enabled: false`): AppDoors.qml holds every app's target for the
// whole session and hands each call on, so `qs ipc call weather …` answers the same whether the window exists or not, and
// there are never two handlers for one target. AppDoors.qml is written by scripts/gen-app-doors.py and gated by
// check-app-doors.py: a function added to an app without its door fails the check.
import QtQuick
import Quickshell
import "AppSlotKeep.js" as Keep

Scope {
    id: slot

    required property string target
    property string flag: ""                        // the Bus property that says the window is open
    readonly property bool want: slot.flag !== "" && Bus[slot.flag] === true
    property int idleMs: AppPolicy.idleMs          // closed and untouched this long: released (15 min; see AppPolicy)
    property bool warm: false                       // built at login, released only under memory pressure
    property int rushMs: 1500                       // an opened window may take this long in the background; then the rest is built at once
    property bool boot: false
    property int bootMs: 6000
    property bool stay: false
    default property Component app
    property string src: ""                         // the app's file, compiled once the desktop is up (COMPILED LATE, above)
    property int prepMs: 300
    property Component _comp: null
    property bool _pend: false                      // build() was asked before the app was compiled
    readonly property Component _use: slot.app !== null ? slot.app : (slot._comp !== null && slot._comp.status === Component.Ready ? slot._comp : null)

    readonly property var item: ld.item
    readonly property bool built: ld.item !== null
    readonly property bool ready: slot.built && ld.item.slotReady !== false      // an app that must read a file first says slotReady

    property var _calls: []
    property double _t0: 0
    property double closedAt: Date.now()            // when it was last closed or last answered a script: "untouched since"
    property string _why: "idle"

    function build() {                              // in the background
        idle.stop();
        if (slot.built || ld.loading || slot._ending) return;
        if (!slot._pend) slot._t0 = Date.now();
        if (!slot.prepare(false)) {
            slot._pend = slot._comp !== null && slot._comp.status === Component.Loading;
            return;
        }
        slot._pend = false;
        ld.loading = true;
    }
    function buildNow() {                           // a script is waiting for the answer
        if (slot.built) return;
        if (!ld.loading && !slot._pend) slot._t0 = Date.now();
        if (!slot.prepare(true)) return;
        slot._pend = false;
        ld.active = true;
    }
    // Compile the app named by `src` (nothing to do for an inline app). true = ready to build now.
    function prepare(sync) {
        if (slot.app !== null || slot.src === "") return true;
        if (slot._comp !== null && slot._comp.status === Component.Ready) return true;
        if (sync) {
            const c = Qt.createComponent(slot.src, Component.PreferSynchronous, slot);
            if (c.status === Component.Ready) { slot._comp = c; return true; }
            if (c.status === Component.Error) { slot._pend = false; console.warn("[AppSlot] " + slot.target + ": " + c.errorString()); return false; }
            if (slot._comp === null) { slot._comp = c; c.statusChanged.connect(slot._compiled); }
            return false;
        }
        if (slot._comp === null) {
            const c = Qt.createComponent(slot.src, Component.Asynchronous, slot);
            slot._comp = c;
            if (c.status === Component.Ready) return true;
            if (c.status === Component.Loading) c.statusChanged.connect(slot._compiled); else slot._compiled();
        }
        return false;
    }
    function _compiled() {
        if (slot._comp === null || slot._comp.status === Component.Loading) return;
        if (slot._comp.status !== Component.Ready) {
            slot._pend = false;
            if (slot._comp.status === Component.Error) console.warn("[AppSlot] " + slot.target + ": " + slot._comp.errorString());
            return;
        }
        if (slot._pend) Qt.callLater(slot.build);     // after the loader below has been handed the component
    }
    Timer { interval: slot.prepMs; running: slot.src !== "" && slot._comp === null && !Bus.loginSkyWait; onTriggered: slot.prepare(false) }
    function run(fn) {
        slot._calls = slot._calls.concat([fn]);
        if (slot.ready) slot._flush(); else slot.build();
    }
    function _flush() {
        while (slot.ready && slot._calls.length) {
            const f = slot._calls[0];
            slot._calls = slot._calls.slice(1);
            try { f(ld.item); } catch (e) { console.warn("[AppSlot] " + slot.target + ": " + e); }
        }
    }
    onBuiltChanged: {
        if (!slot.built) return;
        console.info("[AppSlot] " + slot.target + " built in " + (Date.now() - slot._t0) + " ms");
        if (!slot.want) slot._untouched();          // built for a script or at start-up: an ordinary closed app from now on
    }
    onReadyChanged: if (slot.ready) Qt.callLater(slot._flush)
    onWantChanged: if (slot.want) slot.build(); else slot._untouched();
    Component.onDestruction: Keep.forget(slot)
    Component.onCompleted: { Keep.add(slot); if (slot.want) slot.build(); }
    Timer { interval: slot.bootMs; running: (slot.boot || slot.stay || slot.warm) && !Bus.loginSkyWait; onTriggered: slot.build() }
    function _untouched() {                         // closed or answered a script just now: the idle clock starts again
        slot.closedAt = Date.now();
        if (slot.built && !slot.warm && !slot.stay) idle.restart(); else idle.stop();
    }

    // ── letting go ──────────────────────────────────────────────────
    Timer { id: idle; interval: slot.idleMs; onTriggered: if (!slot.reclaim("idle")) idle.restart() }
    // Why this app must not be released right now ("" = nothing holds it). Cheap: no tree walk (the walk is `scan`, below).
    function holdReason() {
        if (!slot.built) return (ld.loading || slot._pend) ? "building" : "";
        if (slot.stay) return "stay";
        if (slot.want) return "open";
        if (slot._calls.length > 0) return "calls";
        const it = ld.item;
        if (it.open === true) return "open";
        if (it.keepAlive === true) return "keepAlive";
        if (!!it.busy) return "busy";
        if (it.unsavedWork === true) return "unsaved";
        if (typeof it.slotUnsaved === "function" && it.slotUnsaved()) return "unsaved";
        return "";
    }
    // Ask to release it (`why`: idle | pressure). false = it is held (or not built); true = the look through the tree has begun
    // and it may still find something running, in which case the app stays.
    function reclaim(why) {
        if (!slot.built || scan.running) return false;
        if (slot.holdReason() !== "") return false;
        slot._why = why;
        slot._todo = [ld.item];
        scan.start();
        return true;
    }
    // Is anything in it still running? The whole tree is looked at, a little at a time (an app has thousands of objects and
    // the rest of the shell must not wait for this).
    property var _todo: []
    function _kept(what) {
        scan.stop(); slot._todo = [];
        console.info("[AppSlot] " + slot.target + " kept (" + slot._why + "): " + what);
        if (slot.built && !slot.want && !slot.warm && !slot.stay) idle.restart();
    }
    Timer {
        id: scan
        interval: 16
        repeat: true
        onTriggered: {
            if (!slot.built || slot.holdReason() !== "") { slot._kept(slot.built ? slot.holdReason() : "gone"); return; }
            const q = slot._todo;
            for (let n = 0; n < 250 && q.length; n++) {
                const o = q.pop();
                if (!o || o.slotIgnore === true) continue;
                if (o.slotDirty === true) { slot._kept("a field was typed in: " + o); return; }
                if (o.running === true && (o.command !== undefined || (o.interval !== undefined && o.repeat === false))) {
                    slot._kept((o.command !== undefined ? "a process is running: " : "a timer is pending: ") + o); return;
                }
                const kids = o.data;
                if (kids) for (let i = 0; i < kids.length; i++) q.push(kids[i]);
            }
            if (q.length) return;
            scan.stop();
            slot._todo = [];
            idle.stop();
            ld.active = false;
            console.info("[AppSlot] " + slot.target + " released (" + slot._why + ", closed " + Math.round((Date.now() - slot.closedAt) / 1000) + " s)");
        }
    }

    LazyLoader {
        id: ld
        component: slot._use
    }
    // The only word the old shell gets of a reload: Quickshell turns watchFiles on for every load and the new shell.qml turns it off
    // again (`settings.watchFiles: false`), which both shells hear, while the old one is still whole. A load that fails never gets
    // that far, so this shell is certain to go. The word of this shell's own start comes before this listens.
    property bool _ending: false
    Connections {
        target: Quickshell
        function onWatchFilesChanged() {
            slot._ending = true;                    // an app that is still compiling must not start to build now
            if (ld.loading) ld.active = true;       // the rest of this one in one go: then it goes with its shell
        }
    }
    // Quickshell builds a few ms per frame only while Qt's animation clock runs; with nothing moving it would build in one
    // go and hold the shell still. Nothing is drawn by this, and it runs only while the app is being built.
    property real _beat: 0
    NumberAnimation on _beat { running: ld.loading; loops: Animation.Infinite; from: 0; to: 1; duration: 1000 }

    // A few ms per frame is as slow as the frames are: on a busy machine Hardware took 10 s to appear that way. This is the net
    // under that: after `rushMs` whatever is left is done there and then. Not sooner: on a quiet machine the apps are there in
    // 0.3 to 1.6 s with nothing standing still, and at 400 ms Hardware held the whole shell for 0.67 s, Calendar for 0.54 s.
    Timer { interval: slot.rushMs; running: ld.loading && slot.want; onTriggered: if (ld.loading) slot.buildNow() }

    // ── scripts (AppDoors.qml) ──────────────────────────────────────
    // now: build it if it has to and answer. later: the caller only wants it done; answer at once, do it when it is there.
    function now(fn, args) {
        slot.buildNow();
        slot._flush();                              // what was asked before this goes first
        if (!slot.want) slot._untouched();
        // login-speed-1213 r2: buildNow()'s synchronous compile cannot finish while the same file is still compiling on the loader
        // thread (the component stays Loading), so in that window the app is not there yet: say so, never "has no <fn>".
        if (!slot.built && slot._comp !== null && slot._comp.status === Component.Loading) {
            slot.build();                           // make sure it is built as soon as the compile ends
            // pick / pickx (file chooser): a late dialog nobody waits for would be orphaned, so these are NOT queued. The answer
            // holds "not found", which is what nyxus-portal-filechooser already retries on (wakes Files, waits 0.5 s, asks once more).
            if (fn === "pick" || fn === "pickx") return "not found: " + slot.target + " is still compiling, ask again in a moment";
            slot.run(function (it) { it.ipcDoor[fn].apply(it.ipcDoor, args); });
            return "loading";
        }
        const h = slot.built ? ld.item.ipcDoor : null;
        if (!h || typeof h[fn] !== "function") return "error: " + slot.target + " has no " + fn;
        return h[fn].apply(h, args);
    }
    function later(fn, args, answer) {
        if (slot.ready) return slot.now(fn, args);
        slot.run(function (it) { it.ipcDoor[fn].apply(it.ipcDoor, args); });
        return answer;
    }
    function shut(answer) {                         // `dismiss`: an app that is not there is simply not opened
        if (slot.built) return slot.now("dismiss", []);
        slot._calls = [];
        if (slot.flag !== "") Bus[slot.flag] = false;
        return answer;
    }
}
