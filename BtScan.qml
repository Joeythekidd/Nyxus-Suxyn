pragma Singleton
// BtScan — "what is the radio hearing right now", for the Bluetooth lists (bt-flyout-1204, 2026-12-04).
//
// Quickshell.Bluetooth carries BlueZ's objects and their Connected / Paired truth (PropertiesChanged),
// but not RSSI, so on its own the shell cannot tell a device that is HERE from a paired one at home or
// from a leftover object of an earlier scan. bt-scan.py runs one discovery session while a Bluetooth
// list is on screen (the flyout's Bluetooth list, Settings > Bluetooth), retries the adapter's
// transient refusals (NotReady right after switching on — the failure that left the flyout empty), and
// reports each device it hears with its signal, and each one that goes quiet.
//
//   BtScan.hold(tag)    a list came on screen: scan (60 s, then it stops; "Scan again" = rescan())
//   BtScan.drop(tag)    it went away: the helper exits, BlueZ ends the session with it
//   BtScan.rssi(addr)   dBm heard during this session, or null (not heard / gone quiet)
//   BtScan.scanning     our session is running
//
// The process only runs while something holds it; nothing polls. NYXUS_BT_SCAN_BUS (tests) is passed
// through by the environment.
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import QtQuick

Singleton {
    id: bs

    property int secs: 60
    property var holders: ({})
    readonly property bool wanted: Object.keys(bs.holders).length > 0
    readonly property bool hasAdapter: Bluetooth.defaultAdapter !== null
    readonly property bool running: proc.running

    property bool scanning: false
    property string why: ""                 // started | timeout | stopped | off | adapter | error
    property string err: ""
    property real startedAt: 0
    property var seen: ({})                 // "AA:BB:..." (upper) -> { rssi, t }
    property var _m: ({})
    property bool _dirty: false

    function key(addr) { return String(addr || "").toUpperCase(); }
    function rssi(addr) {
        var s = bs.seen[bs.key(addr)];
        return s ? s.rssi : null;
    }
    function hold(tag) {
        var h = Object.assign({}, bs.holders);
        var had = Object.keys(h).length > 0;
        h[tag] = true;
        bs.holders = h;
        if (had && proc.running && !bs.scanning) bs.rescan();
    }
    function drop(tag) {
        var h = Object.assign({}, bs.holders);
        delete h[tag];
        bs.holders = h;
    }
    function send(o) { if (proc.running) proc.write(JSON.stringify(o) + "\n"); }
    function rescan() { bs.send({ cmd: "scan", secs: bs.secs }); }
    function stop() { bs.send({ cmd: "stop" }); }

    function onLine(line) {
        var e;
        try { e = JSON.parse(line); } catch (x) { return; }
        if (e.ev === "scan") {
            bs.scanning = e.on === true;
            bs.why = String(e.why || "");
            bs.err = String(e.err || "");
            if (e.on === true && e.why === "started") bs.startedAt = Date.now();
        } else if (e.ev === "seen") {
            bs._m[bs.key(e.addr)] = { rssi: Number(e.rssi), t: Date.now() };
            bs._dirty = true;
            if (!flush.running) flush.start();
        } else if (e.ev === "lost") {
            delete bs._m[bs.key(e.addr)];
            bs._dirty = true;
            if (!flush.running) flush.start();
        } else if (e.ev === "retry") {
            console.info("[BtScan] discovery refused (" + e.err + "), retry " + e.n);
        }
    }

    // batch the signal updates: one new map at most every 300 ms, so 30 devices advertising do not
    // re-evaluate every list binding 30 times a second
    Timer {
        id: flush
        interval: 300
        onTriggered: if (bs._dirty) { bs._dirty = false; bs.seen = Object.assign({}, bs._m); }
    }

    Process {
        id: proc
        command: ["python3", "-u", Quickshell.shellPath("bt-scan.py"), "--timeout", String(bs.secs)]
        running: bs.wanted && bs.hasAdapter
        stdinEnabled: true
        stdout: SplitParser { onRead: function (line) { bs.onLine(String(line)); } }
        stderr: SplitParser { onRead: function (line) { console.warn("[BtScan] " + line); } }
        onRunningChanged: {
            if (!proc.running) {
                bs.scanning = false;
                bs.why = "stopped";
                bs._m = {};
                bs._dirty = false;
                bs.seen = {};
            }
        }
    }
}
