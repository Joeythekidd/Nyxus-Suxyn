// HelperAsk — one question to a helper program, with an end to it (T-0276).
//
// Every question ends in one of two ways: what the helper said, or "" when it said nothing (it died, it was not there, or it
// did not answer within `limit`). The caller decides what a good answer looks like; "" is never one.
// A newer question ends the older one, and the older answer is never told: what arrives belongs to `about`.
import Quickshell.Io
import QtQuick

Process {
    id: ask
    property int limit: 12000              // no answer by then: the helper is ended and the answer is ""
    property bool open: false              // a question is out
    property bool slow: false              // and has been for longer than a glance
    property var about: null               // what the question on its way is about
    property string got: ""
    property bool again: false
    property bool late: false
    signal answered(string text, var about)

    function put(cmd, about) {
        ask.about = about === undefined ? null : about;
        ask.command = cmd;
        ask.open = true;
        ask.slow = false;
        ask.guard.restart(); ask.patience.restart();
        if (ask.running) { ask.again = true; ask.running = false; return; }      // the older one ends first
        ask._go();
    }
    // the answer is no longer wanted
    function drop() {
        if (!ask.open) return;
        ask.open = false; ask.again = false; ask.slow = false;
        ask.guard.stop(); ask.patience.stop();
        ask.running = false;
    }
    function _go() {
        ask.again = false;
        ask.got = "";
        ask.late = false;
        ask.running = true;
    }
    function _end() {
        if (!ask.open || ask.running) return;
        if (ask.again) { ask._go(); return; }
        ask.guard.stop(); ask.patience.stop();
        ask.open = false; ask.slow = false;
        ask.answered(ask.late ? "" : ask.got, ask.about);
    }
    stdout: StdioCollector { onStreamFinished: ask.got = String(this.text) }
    // the end of the program, not the end of its words: what it said is in `got` by then
    onRunningChanged: if (!ask.running) Qt.callLater(ask._end)
    property Timer guard: Timer {
        interval: ask.limit
        // a question that waited for the older one to end is given up too: "" is told, nothing is started after that
        onTriggered: { ask.again = false; ask.late = true; if (ask.running) ask.signal(9); else ask._end(); }
    }
    property Timer patience: Timer { interval: 600; onTriggered: ask.slow = true }
}
