.pragma library
// BtModel.js — what the Bluetooth lists SAY about a device (pure: no QML, no I/O). bt-flyout-1204.
//
// Joseph, away from home, 2026-12-04: "my bluetooth on here says im still connected to my jbl sound
// system at home which i am not and it isnt bringing any near by devices either ... and its saying my
// govee lights are available again, those are only at home".
//
// What the radio actually said that night (live Quickshell log + a read-only scan): the JBL was
// Connected=false all evening, but every list labelled a paired-and-absent device "Paired" at the top of
// "My devices", which reads as "linked". Nearby devices came from whatever objects BlueZ happened to hold
// (including leftovers of an earlier scan), alphabetical, with no signal and no sign of a scan running.
// (The Govee he saw, Govee_H705D_446B, WAS on the radio, at -94 dBm: someone else's lamp, far away —
// the list just never said "weak signal".)
//
// The rules here are the ones Windows / macOS / GNOME follow:
//   * tr("Connected") only while BlueZ says Device1.Connected; Connecting… / Disconnecting… / Pairing… while
//     those are in flight.
//   * a paired device that is not connected is tr("Not connected") — and tr("Not connected · in range") when the
//     radio heard it during this scan. Never "Paired" / tr("Available") for something that is not here.
//   * "Nearby" lists only unpaired devices the radio heard during THIS scan session (bt-scan.py), named
//     (a MAC or a bare hex id is not a name), strongest signal first, each with its signal in words;
//     weaker than -85 dBm they wait behind "Show N distant devices".
//   * paired devices that are neither connected nor heard do not take a row: they fold into one collapsed
//     "Saved devices · N not nearby" line (main's decision after "JBL none of that", 12-04 01:53).
//   * a device that stops advertising drops out (bt-scan reports it lost: BlueZ removed it, or nothing
//     heard for 35 s).

// qsTr where the QML engine provides it (the shell), the English text where it does not (node tests)
function tr(s) { return (typeof qsTr === "function") ? qsTr(s) : s; }

var MAC = /^([0-9A-F]{2}[-:_]){5}[0-9A-F]{2}$/i;
var HEXID = /^(0x)?[0-9a-f]{8,}$/i;            // "730445c3", "e85c5fa9253e": ids, not names

// A label a person could recognise, or "" for noise (BlueZ's Alias falls back to the address).
function cleanName(s) {
    var t = String(s === undefined || s === null ? "" : s).trim();
    if (!t || MAC.test(t) || HEXID.test(t))
        return "";
    return t;
}

// d: anything with name / alias / deviceName (Quickshell: name = Alias, deviceName = Name)
function label(d) {
    if (!d)
        return "";
    return cleanName(d.alias) || cleanName(d.name) || cleanName(d.deviceName) || "";
}

// RSSI (dBm) -> { bars 0..4, word }. Thresholds as the common OS meters use them for Bluetooth.
function signal(rssi) {
    if (rssi === undefined || rssi === null || !isFinite(Number(rssi)) || Number(rssi) === 0)
        return { bars: 0, word: "" };
    var r = Number(rssi);
    if (r >= -60) return { bars: 4, word: tr("Strong signal") };
    if (r >= -72) return { bars: 3, word: tr("Good signal") };
    if (r >= -85) return { bars: 2, word: tr("Fair signal") };
    return { bars: 1, word: tr("Weak signal") };
}

// A failed operation, in words a person can act on (BlueZ's error names / messages -> why).
// short: for a row whose actions leave little room (the opened Saved devices list) — the why alone
function failWord(kind, err, short) {
    var e = String(err || "");
    var what = kind === "pair" ? tr("Couldn't pair") : kind === "disconnect" ? tr("Couldn't disconnect") : tr("Couldn't connect");
    if (/paired; connect/.test(e)) return tr("Paired · couldn't connect yet");
    if (/page-timeout|Page Timeout|HostDown|Host is down|ConnectionAttemptFailed|NotAvailable/i.test(e))
        return short ? tr("Not in range or switched off") : what + " · " + tr("not in range or switched off");
    if (/Canceled|Cancelled/i.test(e)) return tr("Pairing cancelled");
    if (/Rejected/i.test(e)) return tr("Pairing refused");
    if (/AuthenticationTimeout|NoReply|Timeout/i.test(e)) return what + " · " + tr("the device didn't answer");
    if (/AuthenticationFailed/i.test(e)) return what + " · " + tr("the code didn't match");
    if (/InProgress|AlreadyExists/i.test(e)) return tr("Already in progress");
    return what;
}

// i: { connected, paired, pairing, connecting, disconnecting, rssi (null = not heard this scan),
//      recent (was connected while this list was open), failed: { kind, err } | null }
function stateWord(i, short) {
    if (!i)
        return "";
    if (i.pairing) return tr("Pairing…");
    if (i.disconnecting) return tr("Disconnecting…");
    if (i.connecting) return tr("Connecting…");
    if (i.connected) return tr("Connected");
    if (i.failed) return failWord(i.failed.kind, i.failed.err, short);
    var heard = i.rssi !== undefined && i.rssi !== null;
    // a paired device the radio does not hear is "Not nearby" (Joseph, 3 h from home: "JBL none of that");
    // one he just disconnected here is plainly "Not connected"
    if (i.paired) return heard ? tr("Not connected · in range") : (i.recent ? tr("Not connected") : tr("Not nearby"));
    var s = signal(i.rssi);
    return s.word ? tr("Available") + " · " + s.word.toLowerCase() : tr("Available");
}

// weaker than this a device is "distant": a neighbour's lamp through two walls (Govee_H705D_446B at
// -94 dBm read as if it were his). Shown only behind "Show N distant devices".
var DISTANT = -85;

// items: [{ key, label, connected, paired, pairing, connecting, disconnecting, rssi, recent }]
// -> { mine:    paired (or connected) devices that are HERE: connected, heard this scan, or connected
//               while this list was open — connected first, then heard by signal, then A-Z
//      saved:   paired devices not connected and not heard ("Saved devices · N not nearby", collapsed), A-Z
//      nearby:  unpaired, named, heard this scan at DISTANT or stronger: strongest first, then A-Z
//      distant: unpaired, named, heard this scan but weaker than DISTANT: strongest first }
// A saved device being connected stays in saved until it IS connected (rows do not jump under the
// pointer); a device being paired stays where it was tapped.
function split(items) {
    var mine = [], saved = [], nearby = [], distant = [];
    function rs(x) { return (x.rssi === undefined || x.rssi === null) ? -999 : Number(x.rssi); }
    for (var n = 0; n < items.length; n++) {
        var it = items[n];
        if (!it || !it.label)
            continue;
        var heard = rs(it) > -999;
        var linked = it.connected && !it.pairing;
        if (it.paired) {
            if (linked || heard || it.recent) mine.push(it);
            else saved.push(it);
        } else if (linked) {
            mine.push(it);
        } else if (heard) {
            if (rs(it) < DISTANT) distant.push(it);
            else nearby.push(it);
        } else if (it.pairing) {
            nearby.push(it);
        }
    }
    function byName(a, b) { return String(a.label).localeCompare(String(b.label)); }
    // rows do not jump while something is IN FLIGHT: a tap on JBL made it "Connecting…" and sorted it to the
    // top, the Keychron row slid under the pointer and the second tap disconnected it (fence run C,
    // 2026-12-04). Only a real Connected (the outcome) moves a row; Connecting… stays where it was tapped.
    function rank(x) {
        var linked = x.connected && !x.connecting;
        return linked ? 0 : (rs(x) > -999 || x.connecting ? 1 : 2);
    }
    mine.sort(function (a, b) {
        var ra = rank(a), rb = rank(b);
        if (ra !== rb) return ra - rb;
        if (ra === 1 && rs(a) !== rs(b)) return rs(b) - rs(a);
        return byName(a, b);
    });
    function strongest(a, b) {
        if (rs(a) !== rs(b)) return rs(b) - rs(a);
        return byName(a, b);
    }
    saved.sort(byName);
    nearby.sort(strongest);
    distant.sort(strongest);
    return { mine: mine, saved: saved, nearby: nearby, distant: distant };
}

// The headline under "Bluetooth": what is connected, else whether we are looking.
function headline(on, connectedNames, scanning) {
    if (!on) return tr("Off");
    if (connectedNames.length === 1) return tr("Connected") + " · " + connectedNames[0];
    if (connectedNames.length > 1) return tr("%1 devices connected").replace("%1", connectedNames.length);
    return scanning ? tr("On · nothing connected · searching…") : tr("On · nothing connected");
}
