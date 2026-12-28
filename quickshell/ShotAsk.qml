// ShotAsk — one question to screenshot-io.py, with an end to it (T-0266).
//
// Every reading of the Screenshot app goes through here, so that each of them ends in one of two ways: what the helper
// said, or "" when it said nothing (it died, it was not there, or it did not answer within `limit`). The caller decides
// what a good answer looks like; "" is never one. A question that is put again while the last one is still open is asked
// again AFTER it, and the older answer is not told: it was true before the thing that made the caller ask again.
import Quickshell.Io
import QtQuick

Process {
    id: ask
    property int limit: 15000
    property string got: ""
    property bool open: false              // a question is out
    property bool again: false
    property bool late: false              // it did not answer in time and was ended
    signal answered(string text)

    function put(cmd) {
        ask.command = cmd;
        if (ask.open) { ask.again = true; return; }
        ask._go();
    }
    function _go() {
        ask.got = "";
        ask.late = false;
        ask.open = true;
        ask.guard.restart();
        ask.running = true;
    }
    function _end() {
        if (!ask.open) return;
        ask.guard.stop();
        ask.open = false;
        if (ask.again) { ask.again = false; ask._go(); return; }
        ask.answered(ask.late ? "" : ask.got);
    }
    stdout: StdioCollector { onStreamFinished: ask.got = String(this.text) }
    // the end of the program, not the end of its words: what it said is in `got` by then
    onRunningChanged: if (!ask.running) Qt.callLater(ask._end)
    property Timer guard: Timer {
        interval: ask.limit
        onTriggered: { ask.late = true; ask.signal(9); }
    }
}
