// node tests/test_bt_model.js — BtModel.js: what the Bluetooth lists say (bt-flyout-1204)
// The away-from-home evening of 2026-12-04, as data: a paired JBL that is not here, a stale Govee object
// BlueZ still holds from an earlier scan (never heard this session), a real but far Govee, neighbours.
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(__dirname + "/../BtModel.js", "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
let fails = 0;
const eq = (a, b, m) => { if (JSON.stringify(a) !== JSON.stringify(b)) { console.error("FAIL", m, JSON.stringify(a), "!=", JSON.stringify(b)); fails++; } };

// ── names: a MAC (either separator) or a bare hex id is not a name ──
eq(ctx.label({ name: "34-D0-B8-82-52-76", deviceName: "" }), "", "alias fallback to MAC");
eq(ctx.label({ name: "61:15:2A:11:5D:CE" }), "", "colon MAC");
eq(ctx.label({ name: "730445c3", deviceName: "730445c3" }), "", "hex id");
eq(ctx.label({ name: "NCNAe85c5fa9253e" }), "NCNAe85c5fa9253e", "not pure hex: kept");
eq(ctx.label({ name: "JBL CINEMA SB580" }), "JBL CINEMA SB580", "real name");
eq(ctx.label({ name: "AA-BB-CC-DD-EE-FF", deviceName: "Joey's Pods" }), "Joey's Pods", "Name behind a MAC alias");
eq(ctx.label(null), "", "null");

// ── signal words ──
eq(ctx.signal(-52).word, "Strong signal", "strong");
eq(ctx.signal(-71).word, "Good signal", "good");
eq(ctx.signal(-79).word, "Fair signal", "fair");
eq(ctx.signal(-94).word, "Weak signal", "weak");
eq(ctx.signal(null).bars, 0, "none");
eq(ctx.signal(0).bars, 0, "0 = invalid");

// ── state words: never "Connected"/"Available" for something that is not here ──
eq(ctx.stateWord({ paired: true, connected: false, rssi: null }), "Not nearby", "JBL at home");
eq(ctx.stateWord({ paired: true, connected: false, rssi: null, recent: true }), "Not connected", "just disconnected here");
eq(ctx.stateWord({ paired: true, connected: false, rssi: -58 }), "Not connected · in range", "paired, heard");
eq(ctx.stateWord({ paired: true, connected: true, rssi: null }), "Connected", "connected");
eq(ctx.stateWord({ paired: true, connected: false, connecting: true }), "Connecting…", "connecting");
eq(ctx.stateWord({ paired: true, connected: true, disconnecting: true }), "Disconnecting…", "disconnecting");
eq(ctx.stateWord({ paired: false, pairing: true }), "Pairing…", "pairing");
eq(ctx.stateWord({ paired: false, connected: false, rssi: -94 }), "Available · weak signal", "far Govee");
eq(ctx.stateWord({ paired: false, connected: false, rssi: -52 }), "Available · strong signal", "buds");

// ── the lists ──
const items = [
    { key: "jbl", label: "JBL CINEMA SB580", paired: true, connected: false, rssi: null },
    { key: "staleGovee", label: "Govee_H6008_7C1E", paired: false, connected: false, rssi: null },   // stale object
    { key: "govee", label: "Govee_H705D_446B", paired: false, connected: false, rssi: -94 },
    { key: "tv50", label: "[TV] 50\" Crystal UHD", paired: false, connected: false, rssi: -71 },
    { key: "tv65", label: "65\" Crystal UHD", paired: false, connected: false, rssi: -79 },
    { key: "buds", label: "Galaxy Buds2 Pro", paired: false, connected: false, rssi: -52 },
    { key: "beacon", label: "", paired: false, connected: false, rssi: -35 },                       // unnamed
    { key: "mouse", label: "MX Anywhere 3", paired: true, connected: true, rssi: null },
    { key: "kb", label: "Keychron K3", paired: true, connected: false, rssi: -60 },
];
let r = ctx.split(items);
eq(r.mine.map(x => x.key), ["mouse", "kb"], "mine: connected, in range — the absent JBL takes no row");
eq(r.saved.map(x => x.key), ["jbl"], "saved: paired, not here");
eq(r.nearby.map(x => x.key), ["buds", "tv50", "tv65"], "nearby: heard, strongest first, no stale, no unnamed, no distant");
eq(r.distant.map(x => x.key), ["govee"], "the far Govee (-94) is distant");

// a device that walks closer re-sorts; one that drops out (rssi -> null) leaves "nearby"
items.find(x => x.key === "tv65").rssi = -48;
items.find(x => x.key === "buds").rssi = null;
r = ctx.split(items);
eq(r.nearby.map(x => x.key), ["tv65", "tv50"], "re-sort + drop-out");

// coming home: the JBL connects (PropertiesChanged Connected=true) -> first, "Connected"
items.find(x => x.key === "jbl").connected = true;
r = ctx.split(items);
eq(r.mine[0].key === "jbl" || r.mine[1].key === "jbl", true, "connected JBL in the connected block");
eq(ctx.stateWord(items.find(x => x.key === "jbl")), "Connected", "JBL connected");

// ── THE AWAY CASE (12-04 01:53, 3 h from home): only the JBL is saved, BlueZ hears nothing ──
r = ctx.split([{ key: "jbl", label: "JBL CINEMA SB580", paired: true, connected: false, rssi: null }]);
eq([r.mine.length, r.saved.length, r.nearby.length, r.distant.length], [0, 1, 0, 0], "away: no JBL row, one saved, empty nearby");
// tapping Connect on it from the opened Saved list: it stays there (no row jump) until it IS connected
r = ctx.split([{ key: "jbl", label: "JBL CINEMA SB580", paired: true, connected: false, connecting: true, rssi: null }]);
eq([r.mine.length, r.saved.length], [0, 1], "connecting saved device stays in saved");
// heard again (coming home) -> back in My devices, "in range"; connected -> My devices, "Connected"
r = ctx.split([{ key: "jbl", label: "JBL CINEMA SB580", paired: true, connected: false, rssi: -61 }]);
eq([r.mine.length, r.saved.length], [1, 0], "heard: back in mine");
r = ctx.split([{ key: "jbl", label: "JBL CINEMA SB580", paired: true, connected: true, rssi: null }]);
eq([r.mine.length, r.saved.length], [1, 0], "connected: mine");
// disconnected while the list is open (recent): stays in mine, reads "Not connected", does not vanish into Saved
r = ctx.split([{ key: "jbl", label: "JBL CINEMA SB580", paired: true, connected: false, rssi: null, recent: true }]);
eq([r.mine.length, r.saved.length], [1, 0], "just disconnected: stays in mine");
// distant boundary: -85 is nearby, -86 distant; distant strongest first
r = ctx.split([{ key: "a", label: "A", rssi: -85 }, { key: "b", label: "B", rssi: -86 }, { key: "c", label: "C", rssi: -97 }]);
eq([r.nearby.map(x => x.key), r.distant.map(x => x.key)], [["a"], ["b", "c"]], "distant threshold");

// a tapped device that starts connecting does NOT jump above the others (the row under the pointer stays)
r = ctx.split([
    { key: "kb", label: "Keychron K3", paired: true, connected: true, rssi: -58 },
    { key: "jbl", label: "JBL CINEMA SB580", paired: true, connected: false, connecting: true, rssi: -70 },
    { key: "lock", label: "Yale Assure Lock", paired: true, connected: false, rssi: -66 },
]);
eq(r.mine.map(x => x.key), ["kb", "lock", "jbl"], "order while JBL connects = order before the tap");

// ── failures, in words (the errors of 2026-12-03/04) ──
eq(ctx.failWord("connect", "org.bluez.Error.Failed: br-connection-page-timeout"), "Couldn't connect · not in range or switched off", "JBL away");
eq(ctx.failWord("pair", "org.bluez.Error.AuthenticationFailed: Page Timeout"), "Couldn't pair · not in range or switched off", "TV page timeout");
eq(ctx.stateWord({ paired: true, rssi: null, failed: { kind: "connect", err: "org.bluez.Error.Failed: br-connection-page-timeout" } }, true),
   "Not in range or switched off", "short form for the Saved rows");
eq(ctx.failWord("pair", "org.bluez.Error.AuthenticationCanceled: Authentication Canceled"), "Pairing cancelled", "cancelled");
eq(ctx.failWord("pair", "org.bluez.Error.AuthenticationTimeout"), "Couldn't pair · the device didn't answer", "no answer");
eq(ctx.failWord("pair", "paired; connect: org.bluez.Error.Failed"), "Paired · couldn't connect yet", "paired, connect failed");
eq(ctx.stateWord({ paired: false, rssi: -79, failed: { kind: "pair", err: "org.bluez.Error.AuthenticationTimeout" } }),
   "Couldn't pair · the device didn't answer", "row shows the failure");
eq(ctx.stateWord({ paired: true, connected: true, failed: { kind: "connect", err: "x" } }), "Connected", "connected wins over a stale failure");

// a device mid-pairing (BlueZ: Connected=true) stays in Nearby, shown "Pairing…"
r = ctx.split([{ key: "tv", label: "65\" Crystal UHD", paired: false, connected: true, pairing: true, rssi: -79 }]);
eq([r.mine.length, r.nearby.length], [0, 1], "pairing stays nearby");
eq(ctx.stateWord({ paired: false, connected: true, pairing: true }), "Pairing…", "pairing word");

// ── headline ──
eq(ctx.headline(false, [], false), "Off", "off");
eq(ctx.headline(true, [], true), "On · nothing connected · searching…", "searching");
eq(ctx.headline(true, ["JBL CINEMA SB580"], false), "Connected · JBL CINEMA SB580", "one");
eq(ctx.headline(true, ["a", "b"], false), "2 devices connected", "two");

if (fails) { console.error(fails + " failure(s)"); process.exit(1); }
console.log("ok");
