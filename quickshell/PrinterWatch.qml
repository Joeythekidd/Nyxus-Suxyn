// PrinterWatch — a printer that needs somebody (T-0162).
//
//  * While a job waits: out of paper, a jam, an open cover, a missing tray, empty ink, a full output tray, paused,
//    or not reachable for a minute. One card per event, and it is taken back when it is solved or the job is gone.
//  * An ink that gets low: once per cartridge (`printer_ink_told` remembers it), again only after it was refilled.
//
// printer-watch.py does the asking and hears of changes through CUPS's own signals. It runs only when a printer is set
// up: CUPS keeps the list in /etc/printcap, and that file is watched, not read again and again. Sys.announce keeps
// Do Not Disturb, like every other card. One of these lives in shell.qml.
import Quickshell
import Quickshell.Io
import QtQuick
import "HealthGate.js" as HG

Scope {
    id: pw

    property bool started: true
    property bool hasPrinter: false
    property var shown: ({})             // printer -> { problem, title } of the card that is up
    property var printers: []
    property string error: ""
    property int failures: 0

    function title(p) {
        switch (p.problem) {
        case "paper": return qsTr("%1 is out of paper").arg(p.label);
        case "jam": return qsTr("Paper jam in %1").arg(p.label);
        case "cover": return qsTr("%1 is open").arg(p.label);
        case "tray": return qsTr("A tray is missing in %1").arg(p.label);
        case "ink": return qsTr("%1 is out of ink").arg(p.label);
        case "full": return qsTr("The output tray of %1 is full").arg(p.label);
        case "paused": return qsTr("%1 is paused").arg(p.label);
        default: return qsTr("%1 does not answer").arg(p.label);
        }
    }
    function advice(p) {
        switch (p.problem) {
        case "paper": return qsTr("Put paper in the tray. Your document prints by itself after that.");
        case "jam": return qsTr("Take the stuck paper out. Your document is waiting.");
        case "cover": return qsTr("Close its cover or door. Your document is waiting.");
        case "tray": return qsTr("Put the tray back in. Your document is waiting.");
        case "ink": return qsTr("Put in a new cartridge. Your document is waiting.");
        case "full": return qsTr("Take the printed pages out. Your document is waiting.");
        case "paused": return qsTr("Your document is waiting. Resume the printer to print it.");
        default: return qsTr("Check that it is switched on and connected. Your document is waiting.");
        }
    }
    function _card(title, body) {
        Bus.announceWith(title, body, "Printers", "notification",
                         [{ text: qsTr("Open Printers"), invoke: function () { Bus.openSettings("printers"); } }], false, false);
    }

    function _line(text) {
        var d = null;
        try { d = JSON.parse(String(text)); } catch (e) { return; }
        pw.error = d.ok ? "" : String(d.error || "");
        if (!d.ok) return;                                  // not known: nothing is said, nothing is taken back
        pw.failures = 0;
        pw.printers = d.printers;
        var next = {};
        for (var i = 0; i < d.printers.length; i++) {
            var p = d.printers[i], was = pw.shown[p.name];
            if (p.problem === "") continue;
            next[p.name] = { problem: p.problem, title: pw.title(p) };
            if (was && was.problem === p.problem) continue;
            pw._card(next[p.name].title, pw.advice(p));
        }
        for (var n in pw.shown)
            if (!next[n] || next[n].title !== pw.shown[n].title) Bus.toastWithdraw(pw.shown[n].title);
        pw.shown = next;
        pw._inks();
    }
    function _inks() {
        if (!SettingsStore.loaded) return;                   // asked again when it is (below)
        var r = HG.inks(pw.printers, SettingsStore.value("printer_ink_told", {}));
        if (r.changed) SettingsStore.setValue("printer_ink_told", r.told);
        for (var i = 0; i < r.say.length; i++) {
            var s = r.say[i];
            pw._card(qsTr("%1 is low on ink").arg(s.label),
                     s.inks.length ? qsTr("%1. Have a new cartridge ready.").arg(s.inks.map(function (k) { return k.ink + " " + k.pct + "%"; }).join(", "))
                                   : qsTr("Have a new cartridge ready."));
        }
        for (var g = 0; g < r.gone.length; g++) Bus.toastWithdraw(qsTr("%1 is low on ink").arg(r.gone[g]));
    }
    Connections { target: SettingsStore; function onLoadedChanged() { if (pw.printers.length) pw._inks(); } }

    FileView {
        path: pw.started ? (Quickshell.env("NYXUS_PRINTCAP") || "/etc/printcap") : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: pw.hasPrinter = /^[^#\s]/m.test(text())
        onLoadFailed: pw.hasPrinter = false
    }
    onHasPrinterChanged: if (!pw.hasPrinter) pw._line('{"ok":true,"printers":[]}')

    // setpriv --pdeathsig: it ends with the shell, however the shell ends (the Q-043 rule)
    Process {
        id: stream
        running: pw.started && pw.hasPrinter && !again.running
        stdinEnabled: true
        command: ["setpriv", "--pdeathsig", "TERM", "python3", String(Qt.resolvedUrl("printer-watch.py")).replace(/^file:\/\//, ""), "stream"]
        stdout: SplitParser { onRead: function (line) { pw._line(line); } }
        onExited: if (pw.started && pw.hasPrinter) { pw.failures++; again.restart(); }
    }
    // CUPS switched off, or no right to listen: ask again after 1, 2, 4 … minutes, an hour at most
    Timer { id: again; interval: Math.min(3600000, 60000 * Math.pow(2, Math.max(0, pw.failures - 1))) }

    IpcHandler {
        target: "printerwatch"
        function state(): string {
            return JSON.stringify({ printer: pw.hasPrinter, listening: stream.running, error: pw.error, shown: pw.shown, printers: pw.printers });
        }
    }
}
