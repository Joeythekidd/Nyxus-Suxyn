pragma Singleton
// Nyxus Suxyn — WHEN A CLOSED APP IS LET GO (perf-memory-keep-1213, the owner's ruling 2026-12-13).
//
// A closed app stays built, so opening it again is instant. It goes only for one of two reasons:
//   1. MEMORY PRESSURE. Every `pollMs` the shell reads its own anonymous memory (RssAnon in /proc/self/status: the part that is
//      really ours; RSS also counts shared font and library pages again for every mapping) and the machine's MemAvailable.
//      Over `budgetAnonMb`, or under `lowAvailMb` available: the closed app that was closed LONGEST AGO is released (apps that
//      are not warm first, the warm set last), then `cooldownMs` is given for the memory to show, then again if still needed.
//   2. IDLE. Closed and untouched for `idleMs` (15 min, set on each AppSlot): released by the slot itself, no pressure needed.
// Never the 30 s rule. And NEVER an app that holds work (AppSlot.holdReason(): unsaved text, a running timer or stopwatch,
// a transfer, a form half filled ...): it is skipped, whatever the pressure, and asked again on the next pass.
//
// These are constants, not Settings. The numbers (measured on the Alienware 2026-12-13, see the hand-back):
//   budget 1100 MB anon: the warm set rests near 0.9 GB, the 21-app everything-built shell was 1.7 GB.
//   low available 1500 MB: below that the machine itself starts to swap/stall.
// The NYX_APP_* environment variables override them for the sealed test fence only (a 20-minute rule cannot be waited for in a
// 15-minute test); the live session sets none.
import Quickshell
import Quickshell.Io
import QtQuick
import "AppSlotKeep.js" as Keep

Singleton {
    id: pol

    function _env(name, dflt) { const v = parseInt(Quickshell.env(name) || ""); return isFinite(v) && v > 0 ? v : dflt; }
    readonly property int idleMs: pol._env("NYX_APP_IDLE_MS", 15 * 60 * 1000)
    readonly property int budgetAnonMb: pol._env("NYX_APP_BUDGET_MB", 1100)
    readonly property int lowAvailMb: pol._env("NYX_APP_LOWAVAIL_MB", 1500)
    readonly property int pollMs: pol._env("NYX_APP_POLL_MS", 15000)
    readonly property int cooldownMs: pol._env("NYX_APP_COOLDOWN_MS", 20000)
    readonly property int graceMs: pol._env("NYX_APP_GRACE_MS", 120000)    // login: the warm set is being built, the peak is not pressure

    property int anonMb: 0                          // the shell, last read
    property int availMb: 0                         // the machine, last read
    property bool forced: false                     // `qs ipc call apppolicy squeeze`: a test says "pressure now"
    readonly property bool pressure: pol.forced || (pol.anonMb > 0 && pol.anonMb > pol.budgetAnonMb) || (pol.availMb > 0 && pol.availMb < pol.lowAvailMb)
    property double _lastRelease: 0
    property string _lastNote: ""
    readonly property double _t0: Date.now()

    function _reading() {
        const a = /RssAnon:\s+(\d+)/.exec(String(statusFile.text()));
        if (a) pol.anonMb = Math.round(parseInt(a[1]) / 1024);
        const m = /MemAvailable:\s+(\d+)/.exec(String(memFile.text()));
        if (m) pol.availMb = Math.round(parseInt(m[1]) / 1024);
    }
    FileView { id: statusFile; path: "/proc/self/status"; printErrors: false; onLoaded: pol._reading() }
    FileView { id: memFile; path: "/proc/meminfo"; printErrors: false; onLoaded: pol._reading() }

    // closed apps, the one to let go first first: not warm before warm, then the longest closed
    function candidates() {
        const out = Keep.slots.filter(function (s) { return s.built && !s.want && !s.stay; });
        out.sort(function (a, b) { return (a.warm === b.warm ? 0 : (a.warm ? 1 : -1)) || (a.closedAt - b.closedAt); });
        return out;
    }
    // one release at most; returns what it did
    function pass() {
        pol.sample();
        if (!pol.forced && Date.now() - pol._t0 < pol.graceMs) return "none: the shell is still starting";
        if (!pol.pressure) return "none: no pressure (anon " + pol.anonMb + " MB / " + pol.budgetAnonMb + ", available " + pol.availMb + " MB / " + pol.lowAvailMb + ")";
        if (Date.now() - pol._lastRelease < pol.cooldownMs) return "waiting: the last release is still settling";
        const c = pol.candidates(), skipped = [];
        for (let i = 0; i < c.length; i++) {
            const h = c[i].holdReason();
            if (h !== "") { skipped.push(c[i].target + ":" + h); continue; }
            if (c[i].reclaim("pressure")) {
                pol._lastRelease = Date.now();
                console.info("[AppPolicy] pressure (anon " + pol.anonMb + " MB, available " + pol.availMb + " MB): letting " + c[i].target + " go; held: " + skipped.join(" "));
                return "released " + c[i].target;
            }
        }
        const note = skipped.join(" ");
        if (skipped.length && note !== pol._lastNote) console.info("[AppPolicy] pressure (anon " + pol.anonMb + " MB): nothing can go, held: " + note);   // said once per change, not every poll
        pol._lastNote = note;
        return "nothing to release" + (skipped.length ? "; held: " + skipped.join(" ") : "");
    }
    function sample() { statusFile.reload(); memFile.reload(); }
    Timer { interval: pol.pollMs; running: true; repeat: true; triggeredOnStart: true; onTriggered: { pol.sample(); if (pol.pressure) pol.pass(); } }

    // ── PARTS THAT COME IN AFTER THE WINDOW (T-0304) ──
    // An opened app is built in a third of each frame, so that nothing else on screen stands still (AppSlot.qml). Everything declared
    // in it is built in that third, seen or not: Calendar's month waited 1.8 s behind seven closed sheets and a second month, and what
    // was left after `rushMs` was made in one go, which held the whole shell still for half a second. So an app leaves out what need not
    // be there first, and asks here for it:
    //     QtObject { property int up: 0; property bool all: false; readonly property var host: win; readonly property int to: <parts>; readonly property int rank: 1 }
    // `up` counts to `to`, as many parts per frame as fit in about half of it, the lowest rank first; then `all` is true for good (a part
    // that is added later is there at once). A part that takes several frames itself (an asynchronous Loader) says `busy: true` until it is
    // there: the next one waits for it. It starts when the window (`host`) is whole: what is made before that is made in the slow
    // third with the rest of it. Nothing runs while nothing waits.
    property var _fills: []
    function fill(f) {
        const q = pol._fills.filter(function (x) { return !!x && x !== f; });
        let i = 0;
        while (i < q.length && q[i].rank <= f.rank) i++;
        q.splice(i, 0, f);
        pol._fills = q;
    }
    function _whole(host) { return !host || Keep.slots.some(function (s) { return s.item === host; }) || !Keep.slots.some(function (s) { return s.holdReason() === "building"; }); }
    function _fillSome(frameMs) {
        const t0 = Date.now(), room = Math.max(3, Math.min(30, frameMs * 0.55));
        // Always from the front: a part just made may have asked for parts of its own, and `fill` has put those where their rank belongs.
        for (let i = 0; i < pol._fills.length;) {
            const f = pol._fills[i];
            if (f && (f.up < f.to || f.busy === true)) {
                if (!pol._whole(f.host)) { i++; continue; }
                if (f.busy === true || Date.now() - t0 >= room) return;       // the last part is still coming in, or this frame is full
                f.up++;
            } else {
                pol._fills = pol._fills.filter(function (x) { return !!x && x !== f; });       // all in, or its app went meanwhile
                if (f) f.all = true;
            }
            i = 0;
        }
    }
    FrameAnimation { running: pol._fills.length > 0; onTriggered: pol._fillSome(frameTime * 1000) }

    IpcHandler {
        target: "apppolicy"
        // every slot: what it is and what holds it
        function status(): string {
            const rows = Keep.slots.map(function (s) {
                return { app: s.target, built: s.built, open: s.want, warm: s.warm, closedS: Math.round((Date.now() - s.closedAt) / 1000), hold: s.holdReason() };
            });
            return JSON.stringify({ anonMb: pol.anonMb, availMb: pol.availMb, budgetMb: pol.budgetAnonMb, lowAvailMb: pol.lowAvailMb, pressure: pol.pressure, forced: pol.forced, idleMs: pol.idleMs, slots: rows });
        }
        function squeeze(): string { pol.forced = true; pol._lastRelease = 0; return pol.pass(); }       // test: pressure now
        function relax(): string { pol.forced = false; return "relaxed"; }
        function pass(): string { return pol.pass(); }
    }
}
