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
//     (a MAC or a bare hex id is not a name), strongest signal first, each with its signal in words.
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
function failWord(kind, err) {
    var e = String(err || "");
    var what = kind === "pair" ? tr("Couldn't pair") : kind === "disconnect" ? tr("Couldn't disconnect") : tr("Couldn't connect");
    if (/paired; connect/.test(e)) return tr("Paired · couldn't connect yet");
    if (/page-timeout|Page Timeout|HostDown|Host is down|ConnectionAttemptFailed|NotAvailable/i.test(e))
        return what + " · " + tr("not in range or switched off");
    if (/Canceled|Cancelled/i.test(e)) return tr("Pairing cancelled");
    if (/Rejected/i.test(e)) return tr("Pairing refused");
    if (/AuthenticationTimeout|NoReply|Timeout/i.test(e)) return what + " · " + tr("the device didn't answer");
    if (/AuthenticationFailed/i.test(e)) return what + " · " + tr("the code didn't match");
    if (/InProgress|AlreadyExists/i.test(e)) return tr("Already in progress");
    return what;
}

// i: { connected, paired, pairing, connecting, disconnecting, rssi (null = not heard this scan),
//      failed: { kind, err } | null }
function stateWord(i) {
    if (!i)
        return "";
    if (i.pairing) return tr("Pairing…");
    if (i.disconnecting) return tr("Disconnecting…");
    if (i.connecting) return tr("Connecting…");
    if (i.connected) return tr("Connected");
    if (i.failed) return failWord(i.failed.kind, i.failed.err);
    var heard = i.rssi !== undefined && i.rssi !== null;
    if (i.paired) return heard ? tr("Not connected · in range") : tr("Not connected");
    var s = signal(i.rssi);
    return s.word ? tr("Available") + " · " + s.word.toLowerCase() : tr("Available");
}

// items: [{ key, label, connected, paired, pairing, connecting, disconnecting, rssi }]
// -> { mine: [...] (paired or connected: connected first, then heard by signal, then A-Z),
//      nearby: [...] (unpaired, named, heard this scan: strongest first, then A-Z) }
function split(items) {
    var mine = [], nearby = [];
    for (var n = 0; n < items.length; n++) {
        var it = items[n];
        if (!it)
            continue;
        // a device being paired stays where it was tapped (Nearby) until it IS paired, even though BlueZ
        // shows it Connected for the pairing
        if (it.paired || (it.connected && !it.pairing)) {
            if (it.label) mine.push(it);
        } else if (it.label && (it.pairing || (it.rssi !== undefined && it.rssi !== null))) {
            nearby.push(it);
        }
    }
    function byName(a, b) { return String(a.label).localeCompare(String(b.label)); }
    function rs(x) { return (x.rssi === undefined || x.rssi === null) ? -999 : Number(x.rssi); }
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
    nearby.sort(function (a, b) {
        if (rs(a) !== rs(b)) return rs(b) - rs(a);
        return byName(a, b);
    });
    return { mine: mine, nearby: nearby };
}

// The headline under "Bluetooth": what is connected, else whether we are looking.
function headline(on, connectedNames, scanning) {
    if (!on) return tr("Off");
    if (connectedNames.length === 1) return tr("Connected") + " · " + connectedNames[0];
    if (connectedNames.length > 1) return tr("%1 devices connected").replace("%1", connectedNames.length);
    return scanning ? tr("On · nothing connected · searching…") : tr("On · nothing connected");
}
