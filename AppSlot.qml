// Nyxus Suxyn — APP SLOT (perf-memory, 2026-12-05). Builds an app window only while it is open.
//
// WHY. Every app used to be declared straight in shell.qml, so all of them were built at login and
// never let go: a closed FloatingWindow still holds its whole object tree, and once it has been shown
// it also keeps its scene graph, GL context, glyph caches and textures (Qt keeps a hidden window's
// graphics by default). Measured in the fence 12-05: each first open added 25-80 MB that closing never
// gave back, which is how the shell reached 1.6-1.7 GB after a day.
//
// WHAT. `AppSlot { target: "weather"; want: Bus.weatherOpen; Weather {} }`
//   · the app is built when `want` turns true (synchronously, so the first frame is the real window);
//   · after it closes it LINGERS for `lingerMs` (a quick reopen is instant and costs nothing), then it is
//     destroyed: window, scene graph, textures and all;
//   · it is NOT destroyed while it still has work in flight: any running Process, or a pending one-shot
//     Timer (a debounced save), or `busy: true` / `unsavedWork: true` on the app, re-arms the linger instead
//     (an app that holds edits nobody saved yet stays built until they are saved or dropped);
//   · while it is not built, a stand-in IPC handler answers its target, so scripts and binds keep working:
//     engage / at / dismiss / ready / state build the app (hidden unless the call opens it) and hand the
//     call to the app's own handler. Every other function is the app's own and exists once it is built.
// The two handlers never overlap: the stand-in switches off BEFORE the app is built and back on only
// AFTER the app is gone, so the target always has exactly one handler.
import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: slot

    required property string target
    property bool want: false
    property int lingerMs: 30000
    default property Component app

    readonly property bool built: ld.active
    readonly property var item: ld.item

    property bool _stubOn: true
    property bool _hold: false

    function build() {
        if (ld.active) return;
        slot._stubOn = false;        // the stand-in leaves first ...
        ld.active = true;            // ... then the app (and its own IpcHandler) is built, synchronously
        console.info("[AppSlot] " + slot.target + " built");
    }
    function drop() {
        if (!ld.active || slot.want) return;
        // hand the target over BEFORE the app goes: the app's handler is only deleteLater()'d, so re-arming
        // the stand-in after `active = false` registered it while the old one still held the target.
        const h = slot._appHandler();
        if (h) h.enabled = false;    // the app's handler leaves the target now ...
        slot._stubOn = true;         // ... the stand-in takes it (exactly one handler, no gap) ...
        ld.active = false;           // ... then the app is destroyed
        console.info("[AppSlot] " + slot.target + " released");
    }

    onWantChanged: {
        if (slot.want) { linger.stop(); slot.build(); }
        else linger.restart();
    }
    Component.onCompleted: if (slot.want) slot.build()

    // work in flight: a running Process, a pending one-shot Timer (debounced save), or the app's own `busy`
    function _busy(o, depth, seen) {
        if (!o || depth > 14 || seen.n > 6000) return false;
        seen.n++;
        if (o.slotIgnore === true) return false;   // HF1: a long-lived watcher (Photos library) never pins the app
        if (o.running === true && (o.command !== undefined || (o.interval !== undefined && o.repeat === false)))
            return true;
        var kids = o.data;
        if (kids === undefined || kids === null) return false;
        for (var i = 0; i < kids.length; i++)
            if (slot._busy(kids[i], depth + 1, seen)) return true;
        return false;
    }
    Timer {
        id: linger
        interval: slot.lingerMs
        onTriggered: {
            if (slot.want || !ld.active) return;
            const it = ld.item;
            if (it && (!!it.busy || it.unsavedWork === true || it.open === true || slot._busy(it, 0, { n: 0 }))) { linger.restart(); return; }
            slot.drop();
        }
    }

    LazyLoader {
        id: ld
        active: false
        component: slot.app
    }

    // ── IPC while the app is not built ───────────────────────────────
    function _handler(o, depth) {
        if (!o || depth > 4) return null;
        if (o !== stub && o.target === slot.target && o.enabled !== undefined && o.data === undefined) return o;
        var kids = o.data;
        if (kids === undefined || kids === null) return null;
        for (var i = 0; i < kids.length; i++) {
            var h = slot._handler(kids[i], depth + 1);
            if (h) return h;
        }
        return null;
    }
    function _appHandler() {
        // an AppWindow's own children (the IpcHandler among them) live in its `content` slot
        const it = ld.item;
        const top = it && it.content !== undefined ? it.content : (it ? it.data : null);
        var h = null;
        if (top) for (var i = 0; i < top.length && !h; i++) h = slot._handler(top[i], 0);
        return h;
    }
    function forward(fn, args) {
        slot.build();
        if (!slot.want) linger.restart();            // built hidden for this call: let it go again afterwards
        const h = slot._appHandler();
        if (!h || typeof h[fn] !== "function") return "error: " + slot.target + " has no " + fn;
        return String(h[fn].apply(h, args));
    }
    IpcHandler {
        id: stub
        target: slot.target
        enabled: slot._stubOn
        function engage(): string { return slot.forward("engage", []); }
        function at(arg: string): string { return slot.forward("at", [arg]); }
        function dismiss(): string { return slot.forward("dismiss", []); }
        function ready(): string { return slot.forward("ready", []); }
        function state(): string { return slot.forward("state", []); }
    }
}
