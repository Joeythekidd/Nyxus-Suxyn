import QtQuick
import Quickshell
import Quickshell.Io

// THE PICTURE OF THE DAY, for the Photos widget of every style. The host (Widgets.qml) has one of these; the faces only
// read it. It asks the Photos helper once a day, and again when something in the library changes. No timer runs all day.
//
// THE QUESTION is `photos-io.py day [--not FILE ...]`: the files are pictures of the library that could not be drawn here
// (cut short, or too large for Qt). The helper passes over them, so one of them does not cost the day its picture.
// THE ANSWER is one line of JSON:
//   {"ok": true, "day": "2026-12-25", "state": "picture", "path": "/home/me/Pictures/a.jpg", "file": "/home/me/Pictures/a.jpg", "title": "a",
//    "date": "2025-11-14", "place": "Mirror Lake", "w": 4032, "h": 3024}
//        day     the day it is the picture of (this machine's date). The same day always gets the same picture.
//        path    a file Qt can draw: for a kind it cannot (HEIC) the helper's own preview. Never a video.
//        file    the picture itself, in the library (what a click opens in Photos)
//        date    when it was taken, "" when the picture does not say. place: "" when it does not say.
//        w, h    as it is looked at (turned the way its camera says)
//        Hidden pictures and the ones in Recently Deleted are never answered.
//   {"ok": true, "day": "2026-12-25", "state": "empty"}      no library, or no picture in it
//   {"ok": false, "error": "..."}                            it could not be read (or: any other output, any other end)
// The helper writes the time into `changed` (beside its index) whenever a picture is added, hidden, deleted, put back
// or its details change. That file and the picture itself are watched.
//
// WHAT IS SHOWN (`face`): "reading" | "read" | "empty" | "failed". An answer of another day is never shown as today's, and
// after a question that failed nothing is shown but that it failed: the picture may be the very one that was just hidden.
Scope {
    id: ph
    property bool on: true
    property date now: new Date()                                     // the host's clock (it ticks once a minute)
    property var command: ["setpriv", "--pdeathsig", "TERM", "python3", "-I", Quickshell.shellPath("photos-io.py"), "day"]
    property string changedFile: (Quickshell.env("XDG_DATA_HOME") || (Quickshell.env("HOME") || "") + "/.local/share") + "/nyxus/photos/changed"
    property int patience: 20000                                      // ms until a helper that says nothing counts as failed
    property int again1: 30000                                        // after a failure it is asked twice more, then only on a change
    property int again2: 600000

    readonly property string today: Qt.formatDate(ph.now, "yyyy-MM-dd")
    property var answer: null
    property bool bad: false
    readonly property bool good: ph.answer !== null && ph.answer.day === ph.today
    readonly property string face: ph.bad ? "failed" : !ph.good ? "reading" : ph.answer.state === "empty" ? "empty" : "read"
    readonly property bool shown: ph.face === "read"
    readonly property string path: ph.shown ? String(ph.answer.path) : ""
    readonly property string file: ph.shown ? String(ph.answer.file || ph.answer.path) : ""
    readonly property string title: ph.shown ? String(ph.answer.title || "") : ""
    readonly property string place: ph.shown ? String(ph.answer.place || "") : ""
    readonly property string date: {
        var m = ph.shown ? /^(\d{4})-(\d\d)-(\d\d)/.exec(String(ph.answer.date || "")) : null;
        return m ? Qt.formatDate(new Date(+m[1], +m[2] - 1, +m[3]), "d MMMM yyyy") : "";
    }
    readonly property real ratio: ph.shown && ph.answer.w > 0 && ph.answer.h > 0 ? ph.answer.w / ph.answer.h : 0

    property int asked: 0                                             // how many questions were put (for the tests)
    property int misses: 0
    property bool more: false
    property var undrawn: []                                          // files of the library that could not be drawn; they are passed over
    property int undrawnMax: 8                                        // so many in a row are no accident: it says so and rests until a change
    onOnChanged: { if (!ph.on) { ph.answer = null; ph.bad = false; } ph.wake(); }     // back on, it is asked anew: the picture may be hidden by now
    onTodayChanged: ph.wake()
    Component.onCompleted: ph.wake()
    function wake() { ph.misses = 0; ph.ask(); }
    function refresh() { ph.undrawn = []; ph.wake(); }
    function ask() {
        if (!ph.on) return;
        if (job.running) { ph.more = true; return; }
        ph.more = false;
        retry.stop();
        ph.asked++;
        job.told = false;
        job.running = true;
        late.restart();
    }
    function take(text, code) {
        if (job.told) return;
        job.told = true;
        late.stop();
        if (!ph.on) return;
        var j = null;
        try { j = JSON.parse(String(text).trim()); } catch (e) { j = null; }
        var fine = code === 0 && j !== null && j.ok === true && j.day === ph.today && (j.state === "empty" || (j.state === "picture" && String(j.path || "").charAt(0) === "/"));
        if (!fine && j !== null && j.ok === true && j.day !== ph.today && code === 0 && ph.misses === 0) { ph.misses++; ph.more = true; return; }     // asked before midnight, answered after it
        if (fine && j.state === "picture" && ph.undrawn.indexOf(String(j.file || j.path)) >= 0) { ph.failed(); return; }     // named again all the same: a failure, and counted as one
        if (fine) { ph.answer = j; ph.bad = false; ph.misses = 0; return; }
        console.warn("[Widgets] the picture of the day could not be read (" + code + "): " + String(j && j.error ? j.error : errs.text).trim().split("\n").pop().slice(0, 160));
        ph.failed();
    }
    function ended() { if (!job.running && !job.told) ph.take("", -1); }
    function failed() {
        ph.answer = null;
        ph.bad = true;
        ph.misses++;
        if (ph.misses <= 2) { retry.interval = ph.misses === 1 ? ph.again1 : ph.again2; retry.restart(); }
    }
    // the face could not draw the file (damaged, too large, or deleted this minute): ask for another one
    function broken(path) {
        if (path === "" || path !== ph.path) return;
        ph.undrawn = ph.undrawn.concat([ph.file]);
        if (ph.undrawn.length >= ph.undrawnMax) { ph.misses = 2; ph.failed(); return; }
        ph.answer = null;
        ph.ask();
    }
    Timer { id: retry; onTriggered: ph.ask() }
    Timer { id: late; interval: ph.patience; onTriggered: { ph.take("", -1); job.running = false; } }
    Timer { id: soon; interval: 1200; onTriggered: ph.refresh() }     // many changes in a row are one question
    Process {
        id: job
        property bool told: false
        command: ph.undrawn.length ? ph.command.concat(["--not"], ph.undrawn) : ph.command
        stdout: StdioCollector { id: outs }
        stderr: StdioCollector { id: errs }
        onExited: function (code) { ph.take(outs.text, code); if (ph.more) Qt.callLater(ph.ask); }
        onRunningChanged: if (!job.running) Qt.callLater(ph.ended)     // a program that could not be started says no more than this
    }
    FileView { path: ph.on ? ph.changedFile : ""; preload: false; watchChanges: true; printErrors: false; onFileChanged: soon.restart() }
    FileView { path: ph.file; preload: false; watchChanges: true; printErrors: false; onFileChanged: soon.restart() }
}
