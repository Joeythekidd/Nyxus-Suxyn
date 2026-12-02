pragma ComponentBehavior: Bound
// Nyxus Suxyn — SCREENSHOT. Capture hub + annotation editor + pinned pictures + the delay countdown, as ONE
// surface the shell instantiates (`Screenshot {}`). PrintScreen raises the hub; grim / slurp / wf-recorder /
// hyprpicker / tesseract stay behind the glass (screenshot-io.py).
//
//   ShotHub        the 560 x 480 capture window       ShotEditor    the annotation editor window
//   ShotCountdown  the on-screen countdown            ShotPin       one pinned picture (a layer surface)
//
// `qs ipc call screenshot <fn>`:  engage · region · window · screen · last · text · scroll · scrollregion · scrollstop · ocr · colour · cancel
//   delayed <mode> <secs> · annotate <path> · pin <path> · state · dismiss
import Quickshell
import Quickshell.Io
import QtQuick

Scope {
    id: root

    // the two windows, for scripting and tests
    property alias hubWindow: hub
    property alias editorWindow: editor

    property var pins: []
    property int pinSeq: 0

    function annotate(path) {
        Bus.screenshotOpen = false;
        editor.load(path);
    }
    function pin(path) {
        var n = root.pins.slice();
        n.push({ id: root.pinSeq, path: path, x: 96 + 28 * (root.pinSeq % 8), y: 96 + 28 * (root.pinSeq % 8) });
        root.pinSeq++;
        root.pins = n;
    }
    function unpin(id) {
        var n = [];
        for (var i = 0; i < root.pins.length; i++) if (root.pins[i].id !== id) n.push(root.pins[i]);
        root.pins = n;
    }

    ShotHub {
        id: hub
        onAnnotateRequested: function (path) { root.annotate(path); }
        onPinRequested: function (path) { root.pin(path); }
        onViewerRequested: function (path) { Quickshell.execDetached(["qs", "ipc", "call", "viewer", "at", path]); }
    }
    ShotEditor {
        id: editor
        onSaved: hub.refresh()
        onPinRequested: function (path) { root.pin(path); }
        onViewerRequested: function (path) { Quickshell.execDetached(["qs", "ipc", "call", "viewer", "at", path]); }
        onRevealRequested: function (path) { hub.reveal(path); }
    }
    ShotScroll {
        shown: hub.scrolling
        frames: hub.scrollInfo.frames || 0
        height_: hub.scrollInfo.height || 0
        atTop: { var m = /,(\d+) /.exec(hub.scrollGeom || ""); return !m || Number(m[1]) > 160; }
        onStopRequested: hub.scrollStop()
    }
    ShotCountdown {
        shown: hub.counting
        seconds: hub.remaining
        total: hub.total
        label: qsTr("%1 capture").arg(hub.modeNames[hub.pending] || "")
        onCancelled: hub.cancelPending()
    }
    Variants {
        model: root.pins
        delegate: ShotPin {
            id: pn
            required property var modelData
            path: pn.modelData.path
            startX: pn.modelData.x
            startY: pn.modelData.y
            onUnpinned: root.unpin(pn.modelData.id)
            onAnnotate: function (path) { root.annotate(path); }
            onCopyRequested: function (path) { hub.copyShot({ path: path, name: path.replace(/^.*\//, "") }); }
        }
    }

    IpcHandler {
        target: "screenshot"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.screenshotOpen = true; hub.refresh(); return "screenshot"; }
        function region(): string { hub.shoot("region", 0); return "region"; }
        function window(): string { hub.shoot("window", 0); return "window"; }
        function screen(): string { hub.shoot("fullscreen", 0); return "screen"; }
        function last(): string { hub.shoot("lastregion", 0); return "last region"; }
        function text(): string { hub.shoot("text", 0); return "text"; }
        function scroll(): string { hub.shoot("scroll", 0); return "scrolling capture"; }
        function scrollregion(geom: string): string { hub.scrollRegion = geom; hub.shoot("scroll", 0); return "scrolling capture of " + geom; }
        function scrollstop(): string { hub.scrollStop(); return "stopping"; }
        function ocr(path: string): string { hub.ocrOpen(path); return path; }
        function colour(): string { hub.shoot("eyedrop", 0); return "colour"; }
        function delayed(mode: string, secs: int): string { hub.shoot(mode, secs); return mode + " in " + secs; }
        function cancel(): string { hub.cancelPending(); return "cancelled"; }
        function annotate(path: string): string { root.annotate(path); return path; }
        function pin(path: string): string { root.pin(path); return path; }
        function dismiss(): string { Bus.screenshotOpen = false; return "hidden"; }
        function state(): string {
            return JSON.stringify({ open: Bus.screenshotOpen, page: hub.page, pending: hub.pending, counting: hub.counting,
                                    shots: hub.shots.length, pins: root.pins.length, editing: editor.shown,
                                    marks: editor.items.length, tool: editor.tool });
        }
    }
}
