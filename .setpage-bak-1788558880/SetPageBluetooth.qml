pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ Bluetooth.   MODULE 3.
//
// Backend: BlueZ, through Quickshell.Bluetooth. Not bluetoothctl and not
// blueman. Device lists are ice plates, not name/state/button spreadsheet
// rows. Forget is magma (pairing keys go).
import Quickshell
import Quickshell.Bluetooth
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

    readonly property var devices: {
        var out = [];
        if (!page.on)
            return out;
        var a = page.adapter;
        var list = a.devices ? (a.devices.values || a.devices) : null;
        if (!list || !list.length)
            return out;
        for (var i = 0; i < list.length; ++i) {
            var d = list[i];
            if (!d || !Sys.btLabel(d))
                continue;
            out.push(d);
        }
        out.sort(function (x, y) {
            var rx = (x.connected ? 0 : (x.paired ? 1 : 2));
            var ry = (y.connected ? 0 : (y.paired ? 1 : 2));
            if (rx !== ry) return rx - ry;
            return String(Sys.btLabel(x)).localeCompare(String(Sys.btLabel(y)));
        });
        return out;
    }

    readonly property var paired: page.devices.filter(function (d) { return d.paired; })
    readonly property var nearby: page.devices.filter(function (d) { return !d.paired; })

    function batteryText(d) {
        if (!d)
            return "";
        var b = d.battery;
        if (b === undefined || b === null)
            return "";
        var n = Number(b);
        if (!isFinite(n) || n <= 0)
            return "";
        if (n <= 1)
            n = n * 100;
        return Math.round(n) + "%";
    }

    function setScanning(v) {
        if (!page.on)
            return;
        if (page.adapter.discovering !== undefined)
            page.adapter.discovering = v;
        else if (page.adapter.discovery !== undefined)
            page.adapter.discovery = v;
        if (v)
            scanStop.restart();
    }

    readonly property bool scanning: page.on
        && (page.adapter.discovering === true || page.adapter.discovery === true)

    Timer {
        id: scanStop
        interval: 30000
        repeat: false
        onTriggered: page.setScanning(false)
    }

    Component.onDestruction: if (page.scanning) page.setScanning(false)

    SetCard {
        heading: qsTr("Bluetooth")
        tone: page.tone
        note: !page.hasAdapter
              ? "No Bluetooth adapter is present. If this machine has one, it may "
                + "be disabled in firmware or blocked by rfkill."
              : ""

        SetIceFace {
            kicker: qsTr("BLUETOOTH")
            reading: !page.hasAdapter ? qsTr("None") : (page.on ? qsTr("On") : qsTr("Off"))
            caption: !page.hasAdapter
                     ? "No adapter found"
                     : (page.on ? "This machine can connect to devices" : "Radio off")
            selected: page.on
            interactive: page.hasAdapter
            onActivated: {
                if (page.hasAdapter)
                    page.adapter.enabled = !page.on;
            }
        }

        SetIceFace {
            compact: true
            kicker: qsTr("VISIBLE")
            reading: (page.on && page.adapter.discoverable === true) ? qsTr("On") : qsTr("Off")
            caption: qsTr("Lets phones nearby find this machine. Turn it off once pairing is done.")
            selected: page.on && page.adapter.discoverable === true
            interactive: page.on
            onActivated: {
                if (page.on && page.adapter.discoverable !== undefined)
                    page.adapter.discoverable = !(page.adapter.discoverable === true);
            }
        }
    }

    SetCard {
        heading: qsTr("Your devices")
        tone: page.tone

        SetIceFace {
            visible: page.paired.length === 0
            compact: true
            kicker: qsTr("PAIRED")
            caption: page.on ? qsTr("Nothing is paired yet") : qsTr("Bluetooth is off")
            detail: page.on ? qsTr("Scan below to find a device, then pair it.") : ""
        }

        Repeater {
            model: page.paired
            delegate: ColumnLayout {
                id: pd
                required property var modelData
                Layout.fillWidth: true
                spacing: Theme.s2

                SetIceFace {
                    Layout.fillWidth: true
                    compact: true
                    // TRK-3428: connected = the FILLED GROUND, the build's
                    // own state language — the word alone did not read.
                    // TRK-3506: `selected` was bound TWICE on this object (here
                    // and again below `detail`). QML rejects the whole object
                    // rather than merging the two, so the TYPE was unavailable
                    // and Settings > Bluetooth loaded nothing at all — the pane
                    // stayed empty when clicked. Same defect, same day, as
                    // SetPageNetwork.qml. The `!!` coercion from the duplicate
                    // is kept here so the rendered state is unchanged.
                    selected: !!pd.modelData.connected
                    kicker: pd.modelData.connected ? qsTr("CONNECTED") : qsTr("PAIRED")
                    reading: page.batteryText(pd.modelData)
                    caption: Sys.btLabel(pd.modelData)
                    detail: {
                        var bits = [Sys.btState(pd.modelData)];
                        if (pd.modelData.address)
                            bits.push(String(pd.modelData.address));
                        return bits.join(" · ");
                    }
                    fillPct: {
                        var t = page.batteryText(pd.modelData);
                        if (t === "")
                            return -1;
                        return Number(String(t).replace("%", ""));
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.s4
                    Layout.rightMargin: Theme.s4
                    spacing: Theme.s4

                    // ── TRK-2935 · DISCONNECT IS A DANGER CASE ──────────
                    // `SetButton.qml`'s own header defines `danger` as "the
                    // action destroys something OR INTERRUPTS THE SESSION",
                    // and cutting a live Bluetooth link is the second one
                    // literally: the headphones you are listening through,
                    // the keyboard you are typing on. Its sibling "Forget"
                    // was already `danger: true` while this one — which is
                    // what you actually reach for by mistake, since it sits
                    // first and reads milder — painted like a safe button.
                    //
                    // The flag FOLLOWS `connected`, because this is one
                    // button wearing two actions. Connecting a device is not
                    // destructive and must not be armed; disconnecting is
                    // both. So the magma appears exactly when the label says
                    // "Disconnect" and not a moment otherwise.
                    SetButton {
                        text: pd.modelData.connected ? qsTr("Disconnect") : qsTr("Connect")
                        glyph: ""
                        tone: page.tone
                        danger: !!pd.modelData.connected
                        confirmText: qsTr("Disconnect %1").arg(Sys.btLabel(pd.modelData))
                        onClicked: Sys.btActivate(pd.modelData)
                    }

                    SetButton {
                        text: qsTr("Forget")
                        glyph: ""
                        danger: true
                        confirmText: "Forget " + Sys.btLabel(pd.modelData)
                        onClicked: {
                            var d = pd.modelData;
                            if (d.forget) d.forget();
                            else if (d.remove) d.remove();
                            else console.warn("Bluetooth: this Quickshell build exposes "
                                              + "no forget/remove on a device.");
                        }
                    }
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Nearby")
        tone: page.tone
        note: qsTr("Scanning stops on its own after thirty seconds — it costs radio ")
              + "time and makes the list move while you are reading it."

        SetIceFace {
            compact: true
            kicker: page.scanning ? qsTr("SCANNING") : qsTr("SCAN")
            caption: page.scanning
                     ? "Put the device into pairing mode now"
                     : "Finds anything in range that is advertising itself"
            // TRK-1781: scanning is BUSY, not switched on.
            attention: page.scanning
            interactive: page.on
            onActivated: page.setScanning(!page.scanning)
        }

        SetIceFace {
            visible: page.nearby.length === 0 && page.on && !page.scanning
            compact: true
            kicker: qsTr("IN RANGE")
            caption: qsTr("Nothing advertising. Put the device in pairing mode, then Scan.")
        }

        Repeater {
            model: page.nearby
            delegate: ColumnLayout {
                id: nd
                required property var modelData
                Layout.fillWidth: true
                spacing: Theme.s2

                SetIceFace {
                    Layout.fillWidth: true
                    compact: true
                    kicker: qsTr("AVAILABLE")
                    caption: Sys.btLabel(nd.modelData)
                    detail: nd.modelData.address ? String(nd.modelData.address) : ""
                    interactive: true
                    onActivated: Sys.btActivate(nd.modelData)
                }

                SetButton {
                    Layout.leftMargin: Theme.s4
                    text: qsTr("Pair")
                    glyph: ""
                    tone: page.tone
                    onClicked: Sys.btActivate(nd.modelData)
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone
        note: qsTr("Wi-Fi, sound, displays, printers — the same Devices story.")

        SetRow {
            title: qsTr("Wi-Fi")
            sub: qsTr("Scan, join, forget")
            navigates: true
            onActivated: Bus.openSettings("network")
        }
        SetRow {
            title: qsTr("Sound")
            sub: qsTr("Default output — tap a stone, no terminal")
            navigates: true
            onActivated: Bus.openSettings("sound")
        }
        SetRow {
            title: qsTr("Display")
            sub: qsTr("Monitors and Night Light")
            navigates: true
            onActivated: Bus.openSettings("display")
        }
        SetRow {
            title: qsTr("Printers & scanners")
            navigates: true
            onActivated: Bus.openSettings("printers")
        }
    }
}
