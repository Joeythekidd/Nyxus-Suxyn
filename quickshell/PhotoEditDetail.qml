import QtQuick
import Quickshell
import Quickshell.Io

// The editor's link to its helper for Retouch and Detail (viewer-io.py detail-serve, kept running while a picture is edited).
// Sharpen, clarity, texture, haze, noise and grain are not sums of one pixel, so they are made by the same
// function that makes the saved file (PhotoEditCore.detail), on a copy of the picture no longer than `side`:
// the editor shows that copy in place of the picture, with the light and colour of the edit laid over it as
// always. The 100 % loupe is the same function on the full-size pixels round one place. One request is on its
// way at a time; what was asked for meanwhile goes out when the answer is in, so a dragged slider is never
// behind by more than one answer and the window never waits.
Item {
    id: link
    visible: false
    required property var ed
    property string io: ""             // viewer-io.py
    property string path: ""           // the picture that is edited ("" = none)
    property bool active: false        // the editor is open
    property bool wantLoupe: false     // the Detail section is open
    property int side: 1280
    property int loupeW: 300
    property int loupeH: 170
    property var resultOps: null       // the whole edit, when a small picture of the result is wanted (Crop's finish)
    property int resultSide: 480

    // the answers ("" = show the picture itself)
    property string mainUrl: ""
    property string loupeUrl: ""
    property string plainUrl: ""
    property int fullW: 0
    property int fullH: 0
    property int lastMs: 0
    property string resultUrl: ""      // the result, small
    property int resultW: 0            // ... and the size the saved picture will have
    property int resultH: 0
    property string failed: ""

    readonly property string want: {
        if (!link.active || link.path === "" || !link.ed) return "";
        var loupe = link.wantLoupe && link.loupeW > 0 && link.loupeH > 0;
        if (!link.ed.detailChanged && !link.ed.retouched && !loupe && !link.resultOps) return "";
        var o = { path: link.path, ops: link.ed.detailOps(), side: link.side };
        if (link.ed.retouched) o.retouch = link.ed.retouch;         // (the helper keeps the retouched picture and adds what is new)
        if (link.resultOps) { o.result = link.resultOps; o.rside = link.resultSide; }
        if (loupe) { o.at = [link.ed.loupeX, link.ed.loupeY]; o.loupe = [link.loupeW, link.loupeH]; }
        return JSON.stringify(o);
    }
    property string sent: ""
    property string done: ""
    property int seq: 0
    onWantChanged: {
        // another picture: what is shown belongs to the one before
        if (link.want === "" || link.done === "" || JSON.parse(link.want).path !== JSON.parse(link.done).path) link.clear();
        kick.restart();
    }
    onActiveChanged: if (!link.active) link.stop()
    function clear() { link.mainUrl = ""; link.loupeUrl = ""; link.plainUrl = ""; link.resultUrl = ""; link.resultW = 0; link.resultH = 0; link.done = ""; }
    function stop() {
        link.clear();
        if (proc.running) proc.write(JSON.stringify({ quit: true }) + "\n");     // it takes its scratch files with it
        link.sent = "";
        if (link.ed) link.ed.detailBusy = false;
    }
    function pump() {
        if (link.want === "") { link.clear(); if (link.ed) link.ed.detailBusy = false; return; }
        if (link.sent !== "" || link.want === link.done) return;
        var o = JSON.parse(link.want);
        o.id = ++link.seq;
        link.sent = link.want;
        link.ed.detailBusy = true;
        if (!proc.running) proc.running = true;
        proc.write(JSON.stringify(o) + "\n");
    }
    function answer(line) {
        var a = null;
        try { a = JSON.parse(line); } catch (e) { return; }
        if (!a || a.id !== link.seq) return;
        var was = link.sent;
        link.sent = "";
        if (a.ok && link.want !== "" && JSON.parse(was).path === JSON.parse(link.want).path) {
            link.done = was;
            link.failed = "";
            link.fullW = a.w || 0;
            link.fullH = a.h || 0;
            link.mainUrl = a.main ? "file://" + encodeURI(a.main) : "";
            link.loupeUrl = a.loupe ? "file://" + encodeURI(a.loupe) : "";
            link.plainUrl = a.plain ? "file://" + encodeURI(a.plain) : "";
            link.lastMs = a.ms || 0;
            link.resultUrl = a.result ? "file://" + encodeURI(a.result) : "";
            link.resultW = a.rw || 0;
            link.resultH = a.rh || 0;
            if (a.at && link.wantLoupe) { link.ed.loupeX = a.at[0]; link.ed.loupeY = a.at[1]; }
        } else if (!a.ok) {
            link.done = was;                                    // not asked again until something changes
            link.failed = String(a.why || "?");
            link.clear();
            link.done = was;
        }
        if (link.want !== link.done && link.want !== "") link.pump();
        else link.ed.detailBusy = false;
    }
    Timer { id: kick; interval: 25; onTriggered: link.pump() }
    Process {
        id: proc
        running: false
        stdinEnabled: true
        command: ["python3", link.io, "detail-serve"]
        stdout: SplitParser { onRead: function (line) { link.answer(line); } }
        onExited: {
            // gone while something was asked: the picture itself is shown, and the next change starts it again
            if (link.sent !== "") { link.sent = ""; link.clear(); if (link.ed) link.ed.detailBusy = false; }
        }
    }
    Component.onDestruction: if (proc.running) proc.write(JSON.stringify({ quit: true }) + "\n")
}
