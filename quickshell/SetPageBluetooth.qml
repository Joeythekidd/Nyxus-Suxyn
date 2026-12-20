pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ Bluetooth.   MODULE 3.
//
// Backend: BlueZ, through Quickshell.Bluetooth. Not bluetoothctl and not
// blueman. Device lists are ice plates, not name/state/button spreadsheet
// rows. Forget is magma (pairing keys go).
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: "Bluetooth"
    blurb: qsTr("Pair, connect and forget devices, and see what is in range.")

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool hasAdapter: page.adapter !== null
    readonly property bool on: page.hasAdapter && page.adapter.enabled

    // bt-flyout-1204: the lists are Sys.btMine / Sys.btNearby (BtModel.js rules, tests/test_bt_model.js):
    // paired = "Connected" only while BlueZ says so, else "Not connected" (it said "Paired"); nearby = the
    // unpaired devices the radio hears during THIS scan, strongest first — not whatever objects BlueZ
    // still holds from an earlier scan.
    readonly property var paired: page.on ? Sys.btMine : []
    // aw/bt-1204b (12-04, "JBL none of that"): paired devices that are not connected and not heard fold
    // into ONE collapsed "Saved devices · N not nearby" row; weaker than -85 dBm waits behind
    // "Show N distant devices". Both close again whenever the page opens (not remembered).
    readonly property var saved: page.on ? Sys.btSaved : []
    readonly property var nearby: page.on ? Sys.btNearby : []
    readonly property var distant: page.on ? Sys.btDistant : []
    property bool savedOpen: false
    property bool showDistant: false
    readonly property var devices: page.paired.concat(page.saved).concat(page.nearby)

    function batteryText(d) {
        if (!d)
            return "";
        if (d.batteryAvailable === false)
            return "";
        var b = d.battery;
        if (b === undefined || b === null)
            return "";
        var n = Number(b);
        if (!isFinite(n) || n < 0)
            return "";
        if (n <= 1)
            n = n * 100;
        return Math.max(0, Math.min(100, Math.round(n))) + "%";
    }

    // one scan session while this page is open (bt-scan.py via BtScan: retried when the adapter refuses,
    // stops itself after a minute; Scan / Stop restart or end it)
    function setScanning(v) {
        if (v) BtScan.rescan(); else BtScan.stop();
    }

    readonly property bool scanning: page.on && Sys.btScanning

    LiveMark { id: radioMark; visible: false; actual: page.on }
    LiveMark { id: discMark; visible: false; actual: page.on && page.adapter && page.adapter.discoverable === true }
    LiveMark { id: btActMark; visible: false; actual: page.actDev ? !!page.actDev.connected : false }
    property var actDev: null
    // the paired device whose own rows are open under it (its Forget, its audio profile)
    property string openDev: ""
    function devKey(d) { return d ? String(d.address || Sys.btLabel(d)) : ""; }
    // the house glyph for what a device IS (BlueZ's icon name), so a mouse is not drawn as headphones
    function devIcon(d) {
        var i = String(d && d.icon ? d.icon : "");
        if (/headset|headphone/.test(i)) return "headphones";
        if (/audio|speaker|card/.test(i)) return "speaker";
        if (/mouse|tablet/.test(i)) return "mouse";
        if (/keyboard/.test(i)) return "kb";
        if (/phone/.test(i)) return "phone";
        if (/joystick|gaming/.test(i)) return "pad";
        if (/computer/.test(i)) return "display";
        return "bt";
    }
    property var audioCards: []
    property bool profileBusy: false

    Process {
        id: audioCardProc
        running: false
        command: ["sh", "-c",
                  "if command -v pactl >/dev/null 2>&1; then pactl -f json list cards 2>/dev/null || echo []; else echo []; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var rows = JSON.parse(String(this.text).trim() || "[]");
                    page.audioCards = rows;
                } catch (e) {
                    page.audioCards = [];
                }
            }
        }
    }

    Process {
        id: profileProc
        running: false
        command: ["true"]
        onRunningChanged: page.profileBusy = running
        onExited: page.reloadAudioCards()
    }

    function reloadAudioCards() {
        audioCardProc.running = false;
        audioCardProc.running = true;
    }

    function normAddr(s) {
        return String(s || "").replace(/[^0-9A-Fa-f]/g, "").toLowerCase();
    }

    function audioCardFor(d) {
        var want = page.normAddr(d ? d.address : "");
        if (!want)
            return null;
        for (var i = 0; i < page.audioCards.length; ++i) {
            var c = page.audioCards[i];
            var p = (c && c.properties) || {};
            var addr = page.normAddr(p["api.bluez5.address"] || p["device.string"]);
            if (addr === want)
                return c;
        }
        return null;
    }

    function codecFromProfile(key, p) {
        var text = String((p && p.description) || key || "");
        var m = /codec\s+([^)]+)/i.exec(text);
        return m ? m[1] : "";
    }

    function profileMode(key, p) {
        var hay = String(key + " " + ((p && p.description) || "")).toLowerCase();
        if (hay.indexOf("a2dp") >= 0)
            return qsTr("A2DP");
        if (hay.indexOf("hfp") >= 0 || hay.indexOf("hsp") >= 0
                || hay.indexOf("headset") >= 0 || hay.indexOf("handsfree") >= 0)
            return qsTr("Headset");
        return qsTr("Audio");
    }

    function profileOptions(d) {
        var c = page.audioCardFor(d);
        if (!c || !c.profiles)
            return [];
        var out = [];
        var keys = Object.keys(c.profiles);
        for (var i = 0; i < keys.length; ++i) {
            var k = keys[i];
            var p = c.profiles[k] || {};
            var hay = String(k + " " + (p.description || "")).toLowerCase();
            if (k === "off" || p.available === false)
                continue;
            if (hay.indexOf("a2dp") < 0 && hay.indexOf("hfp") < 0
                    && hay.indexOf("hsp") < 0 && hay.indexOf("headset") < 0)
                continue;
            var codec = page.codecFromProfile(k, p);
            var label = page.profileMode(k, p);
            if (codec)
                label += " · " + codec;
            out.push({ value: k, label: label, sub: p.description || "" });
        }
        out.sort(function (a, b) {
            if ((a.value === c.active_profile) !== (b.value === c.active_profile))
                return a.value === c.active_profile ? -1 : 1;
            return String(a.label).localeCompare(String(b.label));
        });
        return out;
    }

    function activeCodecText(d) {
        var c = page.audioCardFor(d);
        if (!c || !c.profiles || !c.active_profile)
            return qsTr("Audio quality not reported");
        var p = c.profiles[c.active_profile] || {};
        var codec = page.codecFromProfile(c.active_profile, p);
        return codec ? qsTr("Audio format %1").arg(codec)
                     : qsTr("Audio format not reported");
    }

    function setProfile(d, profile) {
        var c = page.audioCardFor(d);
        if (!c || !profile || profileProc.running)
            return;
        profileProc.command = ["pactl", "set-card-profile", c.name, profile];
        profileProc.running = false;
        profileProc.running = true;
    }

    Timer {
        id: profileRefresh
        interval: 1200
        repeat: false
        onTriggered: page.reloadAudioCards()
    }

    Component.onDestruction: Sys.btSetScanning(false, "settings")

    // ── open it and it looks ────────────────────────────────────────────────
    // Owner: "where it will actually bring up bluewtooth devies like a regular
    // sysatem would do". Every mainstream Bluetooth panel begins discovery on
    // open; this one waited for the Scan button, so it always greeted you with
    // an empty list and "No devices in range".
    //
    // ⚠ DEFERRED BY A BEAT, deliberately. At Component.onCompleted the adapter
    // is frequently not resolved yet (`Bluetooth.defaultAdapter` is still
    // null), so calling setScanning() there is a silent no-op -- which would
    // look exactly like the bug being fixed.
    //
    // bt-flyout-1204: holding BtScan starts the helper at once; it waits for the adapter itself (and retries
    // NotReady), so the 500 ms guess is gone.
    Component.onCompleted: {
        Sys.btSetScanning(true, "settings");
        page.reloadAudioCards();
    }
    // and again if he switches the adapter on while the page is already up
    onOnChanged: {
        if (page.on && !page.scanning)
            BtScan.rescan();
        page.reloadAudioCards();
    }

    SetInstGeneric {
        label: qsTr("Adapter")
        status: !page.hasAdapter ? qsTr("No adapter") : (page.on ? qsTr("On") : qsTr("Off"))
        level: !page.hasAdapter || !page.on ? -1 : 0
        live: page.on && page.scanning ? qsTr("scanning") : ""
        readouts: [
            { label: qsTr("Paired"), value: page.on ? String(page.paired.length + page.saved.length) : "—" },
            { label: qsTr("Connected"), value: page.on ? String(page.paired.filter(function (d) { return d.connected; }).length) : "—" },
            { label: qsTr("Visible"), value: page.on ? (page.adapter.discoverable === true ? qsTr("On") : qsTr("Off")) : "—" },
            { label: qsTr("Nearby"), value: page.on ? String(page.nearby.length) : "—" }
        ]
        // ── settings-hub-1211: the hero's own words and readings ──
        readonly property var links: page.paired.filter(function (d) { return d.connected; })
        readonly property var lowest: {
            var b = null;
            for (var i = 0; i < links.length; i++) if (page.batteryText(links[i]) !== "" && (b === null || parseInt(page.batteryText(links[i]), 10) < parseInt(page.batteryText(b), 10))) b = links[i];
            return b;
        }
        artState: ({ on: page.on, n: links.length })
        heroTitle: !page.hasAdapter ? qsTr("Bluetooth") : !page.on ? qsTr("Bluetooth is off") : links.length === 0 ? qsTr("Ready to connect") : links.length === 1 ? Sys.btLabel(links[0]) : qsTr("%1 devices connected").arg(links.length)
        heroSub: !page.hasAdapter ? qsTr("No Bluetooth adapter was found on this computer. A USB one works as soon as it is plugged in.")
                 : !page.on ? qsTr("Turn it on to use your headphones, mouse and keyboard")
                 : [page.adapter.name ? qsTr("This computer shows up as %1").arg(page.adapter.name) : "", page.scanning ? qsTr("looking for devices") : ""].filter(function (x) { return x !== ""; }).join(" · ")
        heroReads: !page.hasAdapter ? [] : [
            { label: qsTr("Connected"), value: page.on ? String(links.length) : "", pips: Math.min(8, page.paired.length + page.saved.length), pipsOn: links.length, note: page.on ? qsTr("of %1 paired").arg(page.paired.length + page.saved.length) : qsTr("Bluetooth is off") },
            { label: qsTr("Battery"), value: lowest ? String(parseInt(page.batteryText(lowest), 10)) : "", unit: "%", frac: lowest ? parseInt(page.batteryText(lowest), 10) / 100 : 0, hot: lowest !== null && parseInt(page.batteryText(lowest), 10) <= 15, hotText: qsTr("LOW"),
              note: lowest ? qsTr("lowest: %1").arg(Sys.btLabel(lowest)) : qsTr("No device reports one") },
            { label: qsTr("Nearby"), value: page.on ? String(page.nearby.length) : "", corner: page.scanning ? qsTr("looking") : "", note: page.on ? (page.nearby.length > 0 ? qsTr("not paired yet") : page.scanning ? qsTr("Still looking…") : qsTr("Nothing new in range")) : qsTr("Bluetooth is off") },
            { label: qsTr("Visible"), value: page.on ? (page.adapter.discoverable === true ? qsTr("Yes") : qsTr("No")) : "", note: page.on && page.adapter.discoverable === true ? qsTr("Others can find you") : qsTr("Hidden from others") }
        ]
        heroActions: Component { Flow {
            spacing: 8
            SetButton { visible: page.hasAdapter && !page.on; text: qsTr("Turn Bluetooth on"); icon: "bt"; primary: true; onClicked: { radioMark.request(true); page.adapter.enabled = true; } }
            SetButton { visible: page.on; text: page.scanning ? qsTr("Stop looking") : qsTr("Look for devices"); icon: "refresh"; onClicked: page.setScanning(!page.scanning) }
            SetButton { visible: page.on; text: qsTr("Sound settings"); icon: "sound-high"; onClicked: Bus.openSettings("sound") }
        } }
    }

    SetCard {
        heading: qsTr("Bluetooth")
        tone: page.tone
        note: !page.hasAdapter
              ? qsTr("No Bluetooth adapter is present on this machine.")
              : ""

        SetRow {
            title: qsTr("Bluetooth")
            sub: page.hasAdapter
                 ? (page.on ? qsTr("This computer can connect to devices") : qsTr("Off"))
                 : ""
            available: page.hasAdapter
            unavailableReason: qsTr("No Bluetooth adapter was found")

            SetSwitch {
                tone: page.tone
                checked: page.on
                pending: radioMark.pending
                failed: radioMark.failed
                onToggled: function (v) {
                    radioMark.request(v);
                    if (page.adapter)
                        page.adapter.enabled = v;
                }
            }
        }

        SetRow {
            title: qsTr("Visible to other devices")
            sub: qsTr("Lets nearby phones find this computer · turn off after pairing")
            available: page.on
            unavailableReason: qsTr("Bluetooth is off")

            SetSwitch {
                tone: page.tone
                checked: page.on && page.adapter.discoverable === true
                pending: discMark.pending
                failed: discMark.failed
                onToggled: function (v) {
                    discMark.request(v);
                    if (page.on && page.adapter.discoverable !== undefined)
                        page.adapter.discoverable = v;
                }
            }
        }
    }

    // (black from the glass: your devices come first, this sits below what is nearby)
    Component { id: pairingCard
        SetCard {
            heading: qsTr("Pairing")
            tone: page.tone
            SetRow {
                title: qsTr("Show pairing codes and PIN prompts")
                sub: Theme.mxBleed ? (SettingsStore.boolValue("bt_pair_agent", true) ? qsTr("Asks you here to match the code, type the PIN or allow the device") : qsTr("Off · Bluetooth has no pairing prompt")) : qsTr("Nyxus asks you here: does the code match, type the PIN, allow this device · off = Bluetooth has no pairing prompt")
                available: page.on
                unavailableReason: qsTr("Bluetooth is off")
                SetSwitch {
                    tone: page.tone
                    // default ON, the same as BtPair.qml's `wanted` (F-D3-03): the two read one key
                    checked: SettingsStore.boolValue("bt_pair_agent", true)
                    onToggled: function (v) { SettingsStore.setValue("bt_pair_agent", v); }
                }
            }
        }
    }
    Loader { Layout.fillWidth: true; active: !Theme.mxBleed; visible: active; sourceComponent: pairingCard }

    SetCard {
        heading: qsTr("Your devices")
        tone: page.tone
        // each paired device is a group of rows (the device, its Forget, its audio profile) that draw
        // their own cards; SetCard would otherwise put a second card behind every group
        bare: true

        SetRow {
            visible: page.paired.length === 0 && page.saved.length === 0
            icon: "bt"
            title: qsTr("Paired devices")
            // the same words as the summary chip: no adapter is not "off"
            sub: !page.hasAdapter ? qsTr("No Bluetooth adapter was found")
                 : page.on ? qsTr("Nothing is paired yet · scan below to find a device")
                 : qsTr("Bluetooth is off")
        }

        // settings-hub-1211: each device is a card with its drawing and its charge; a click opens its own settings below
        Loader { Layout.fillWidth: true; active: Theme.mxBleed && page.devCards.length > 0; visible: active; sourceComponent: GridLayout {
            id: devGrid
            columns: Theme.typeScale >= 1.5 ? 1 : devGrid.width >= 960 && page.devCards.length !== 4 && page.devCards.length > 2 ? 3 : 2; columnSpacing: Theme.s5; rowSpacing: Theme.s5
            Repeater {
                model: page.devCards
                delegate: SetDeviceTile {
                    id: dt
                    required property var modelData
                    readonly property string bat: page.batteryText(dt.modelData)
                    readonly property bool acting: page.actDev === dt.modelData && btActMark.pending
                    art: ({ headphones: "headphones", speaker: "speaker", mouse: "mouse", kb: "keyboard", display: "laptop" })[page.devIcon(dt.modelData)] || "bluetooth"
                    artState: ({ on: !!dt.modelData.connected, v: dt.modelData.connected ? 0.7 : 0 })
                    title: Sys.btLabel(dt.modelData)
                    on: !!dt.modelData.connected
                    failed: page.actDev === dt.modelData && btActMark.failed
                    state_: dt.acting ? (dt.modelData.connected ? qsTr("Disconnecting…") : qsTr("Connecting…")) : dt.failed ? qsTr("Did not answer · is it on and near?") : Sys.btState(dt.modelData)
                    charge: dt.bat !== "" ? parseInt(dt.bat, 10) / 100 : -1
                    detail: dt.modelData.connected && page.devIcon(dt.modelData).match(/head|speak/) ? page.activeCodecText(dt.modelData) : String(dt.modelData.address || "")
                    opened: page.openDev === page.devKey(dt.modelData)
                    onActivated: page.openDev = dt.opened ? "" : page.devKey(dt.modelData)
                    SetButton {
                        text: dt.modelData.connected ? qsTr("Disconnect") : qsTr("Connect")
                        danger: !!dt.modelData.connected; busy: dt.acting; busyText: dt.modelData.connected ? qsTr("Disconnecting…") : qsTr("Connecting…")
                        confirmText: qsTr("Disconnect?")
                        onClicked: { page.actDev = dt.modelData; btActMark.request(!dt.modelData.connected); Sys.btActivate(dt.modelData); profileRefresh.restart(); }
                    }
                }
            }
        } }
        Repeater { model: Theme.mxBleed ? [] : page.paired; delegate: page.pairedRow }

        // the saved (paired, not here) devices: one line, opened on request
        SetRow {
            visible: page.saved.length > 0
            icon: "bt-off"
            title: page.saved.length === 1 ? qsTr("Saved devices · 1 not nearby") : qsTr("Saved devices · %1 not nearby").arg(page.saved.length)
            sub: page.savedOpen ? qsTr("Paired before, not in range now · they move up here when heard") : ""
            navigates: true
            chevron: false
            valueText: page.savedOpen ? qsTr("Hide") : qsTr("Show")
            onActivated: page.savedOpen = !page.savedOpen
        }

        Repeater { model: page.savedOpen && !Theme.mxBleed ? page.saved : []; delegate: page.pairedRow }
    }
    // the opened device's own settings (its audio mode, Forget), in a section of their own under the cards
    readonly property var devCards: page.savedOpen ? page.paired.concat(page.saved) : page.paired
    readonly property var openedDev: { for (var i = 0; i < page.devCards.length; i++) if (page.devKey(page.devCards[i]) === page.openDev) return page.devCards[i]; return null; }
    Loader { Layout.fillWidth: true; active: Theme.mxBleed && page.openedDev !== null; visible: active; sourceComponent: SetCard {
        heading: page.openedDev ? Sys.btLabel(page.openedDev) : ""
        Repeater { model: page.openedDev ? [page.openedDev] : []; delegate: page.pairedRow }
    } }

    // one paired device's rows (the device, its Forget, its audio profile): My devices and the opened
    // Saved devices list draw the same thing
    property Component pairedRow: Component {
            ColumnLayout {
                id: pd
                required property var modelData
                readonly property var audioCard: page.audioCardFor(pd.modelData)
                readonly property var audioProfiles: page.profileOptions(pd.modelData)

                Layout.fillWidth: true
                spacing: 0

                // ONE trailing control (Connect / Disconnect). A tap opens the device's own rows under it:
                // Forget and the audio profile (Forget stood beside Connect, two buttons on one row).
                SetRow {
                    visible: !Theme.mxBleed           // (its card above is this row)
                    icon: page.devIcon(pd.modelData)
                    title: Sys.btLabel(pd.modelData)
                    sub: {
                        var bits = [Sys.btState(pd.modelData)];
                        if (pd.modelData.address)
                            bits.push(String(pd.modelData.address));
                        if (pd.modelData.connected)
                            bits.push(page.activeCodecText(pd.modelData));
                        return bits.join(" · ");
                    }
                    valueText: page.batteryText(pd.modelData)
                    navigates: true
                    chevron: false
                    onActivated: page.openDev = page.openDev === page.devKey(pd.modelData) ? "" : page.devKey(pd.modelData)

                    RowLayout {
                        spacing: Theme.s4

                        StatusPip { mx: Theme.mx

                            tip: true
                            color: Theme.pipInk(kind)
                            Layout.alignment: Qt.AlignVCenter
                            kind: page.actDev === pd.modelData
                                  ? (btActMark.failed ? "amber" : (btActMark.pending ? "ice" : "off"))
                                  : "off"
                            pulse: page.actDev === pd.modelData && (btActMark.pending || btActMark.failed)
                        }

                        // ── TRK-2935 · DISCONNECT IS A DANGER CASE ──────────
                        // `SetButton.qml`'s own header defines `danger` as "the
                        // action destroys something OR INTERRUPTS THE SESSION",
                        // and cutting a live Bluetooth link is the second one
                        // literally: the headphones you are listening through,
                        // the keyboard you are typing on. The flag FOLLOWS
                        // `connected`, because this is one button wearing two
                        // actions. Connecting a device is not destructive and
                        // must not be armed; disconnecting is both.
                        SetButton {
                            text: pd.modelData.connected ? qsTr("Disconnect") : qsTr("Connect")
                            tone: page.tone
                            danger: !!pd.modelData.connected
                            confirmText: qsTr("Disconnect %1").arg(Sys.btLabel(pd.modelData))
                            onClicked: {
                                page.actDev = pd.modelData;
                                btActMark.request(!pd.modelData.connected);
                                Sys.btActivate(pd.modelData);
                                profileRefresh.restart();
                            }
                        }
                    }
                }

                SetRow {
                    visible: page.openDev === page.devKey(pd.modelData)
                    icon: "trash"
                    title: qsTr("Forget %1").arg(Sys.btLabel(pd.modelData))
                    sub: qsTr("Removes the pairing · pair it again to use it")
                    SetButton {
                        text: qsTr("Forget")
                        danger: true
                        confirmText: qsTr("Forget %1").arg(Sys.btLabel(pd.modelData))
                        onClicked: {
                            var d = pd.modelData;
                            page.openDev = "";
                            if (d.forget) d.forget();
                            else if (d.remove) d.remove();
                            else console.warn("Bluetooth: this Quickshell build exposes "
                                              + "no forget/remove on a device.");
                        }
                    }
                }

                // REL-39: BlueZ exposes pair/connect/battery through
                // Quickshell; it does NOT expose A2DP/HFP profile controls.
                // PipeWire does: `pactl -f json list cards` reports the
                // bluez_card profiles and their codec strings, and
                // `pactl set-card-profile` is the supported switch. If this
                // stack does not report a codec we say that, not a guess.
                // The profiles are ONE choice (they were a row of buttons, the active one "primary").
                SetRow {
                    visible: pd.modelData.connected && pd.audioProfiles.length > 0
                    icon: "headphones"
                    title: qsTr("Audio profile")
                    sub: page.profileBusy ? qsTr("Switching profile…") : page.activeCodecText(pd.modelData)

                    SetChoice {
                        tone: page.tone
                        value: pd.audioCard ? pd.audioCard.active_profile : ""
                        options: pd.audioProfiles
                        onChosen: function (v) { if (!page.profileBusy) page.setProfile(pd.modelData, v); }
                    }
                }

                SetRow {
                    visible: pd.modelData.connected && pd.audioCard !== null
                             && pd.audioProfiles.length === 0
                    icon: "headphones"
                    title: qsTr("Audio profile")
                    sub: qsTr("This device does not offer other audio modes")
                    valueText: page.activeCodecText(pd.modelData)
                }
            }
    }

    SetCard {
        heading: qsTr("Nearby")
        tone: page.tone
        // nothing to find with the radio off or absent (the empty section left a ~60 px gap)
        visible: page.on
        note: qsTr("Strongest signal first. Scanning stops on its own after a minute, so the list does not keep moving while you read it; a device that stops advertising drops out.")

        SetRow {
            icon: "search"
            title: page.scanning ? qsTr("Looking for devices") : qsTr("Find new devices")
            sub: page.scanning ? qsTr("Put the device into pairing mode now")
                                : qsTr("Finds devices in range that can be paired")
            available: page.on
            unavailableReason: qsTr("Bluetooth is off")

            SetButton {
                text: page.scanning ? qsTr("Stop") : qsTr("Scan")
                tone: page.tone
                onClicked: page.setScanning(!page.scanning)
            }
        }

        SetRow {
            visible: page.nearby.length === 0 && page.on
            icon: "bt"
            title: page.scanning ? qsTr("In range") : qsTr("No devices nearby")
            sub: page.scanning ? qsTr("Listening… devices appear here as the radio hears them")
                               : qsTr("Put the device in pairing mode, then Scan")
        }

        Repeater {
            model: page.showDistant ? page.nearby.concat(page.distant) : page.nearby
            delegate: SetRow {
                id: nd
                required property var modelData

                icon: page.devIcon(nd.modelData)
                title: Sys.btLabel(nd.modelData)
                sub: Sys.btState(nd.modelData) + (nd.modelData.address ? " · " + String(nd.modelData.address) : "")

                SetButton {
                    text: qsTr("Pair")
                    tone: page.tone
                    onClicked: Sys.btActivate(nd.modelData)
                }
            }
        }

        // weaker than -85 dBm: a neighbour's device through the walls, not shown as if it were his
        SetRow {
            visible: page.distant.length > 0
            icon: "bt"
            title: page.showDistant ? qsTr("Hide distant devices")
                   : (page.distant.length === 1 ? qsTr("Show 1 distant device") : qsTr("Show %1 distant devices").arg(page.distant.length))
            sub: qsTr("Weak signal · probably not yours (another room, a neighbour)")
            navigates: true
            chevron: false
            onActivated: page.showDistant = !page.showDistant
        }
    }

    Loader { Layout.fillWidth: true; active: Theme.mxBleed; visible: active; sourceComponent: pairingCard }
    // the cross-link block, by the one name the other pages give it (it was "Devices", right under
    // "Your devices", and read as a second device list)
    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone
        note: qsTr("Other settings for connecting and using devices.")

        SetRow {
            title: qsTr("Wi-Fi")
            sub: qsTr("Scan, join and forget networks")
            navigates: true
            onActivated: Bus.openSettings("network")
        }
        SetRow {
            title: qsTr("Sound")
            sub: qsTr("Choose where sound plays")
            navigates: true
            onActivated: Bus.openSettings("sound")
        }
        SetRow {
            title: qsTr("Display")
            sub: qsTr("Screens and Night light")
            navigates: true
            onActivated: Bus.openSettings("display")
        }
        SetRow {
            title: qsTr("Printers & scanners")
            sub: qsTr("Add a printer and see what is waiting to print")
            navigates: true
            onActivated: Bus.openSettings("printers")
        }
    }
}
