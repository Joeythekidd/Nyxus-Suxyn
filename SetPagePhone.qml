pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ Phone. KDE Connect, through D-Bus.
// REL-59: the daemon and plugins ship already; this page is the reachable UI.
// Pairing is never automatic. Incoming requests name the peer and require an
// explicit accept; testing uses D-Bus command generation, not a real phone.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    // QA 2026-11-20: used below and never declared, so every status call ran
    // `env undefined nyxus-…` and the page reported its tools "not on PATH".
    // Same declaration as SetPageBackup.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")

    title: qsTr("Phone")
    blurb: qsTr("KDE Connect devices, pairing requests, file send and phone actions.")

    property var devices: []
    property var installedPlugins: ({})
    property var phoneTools: ({})
    property string selectedDeviceId: ""
    property string phoneNote: ""
    property string sendPath: ""

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        phoneStatus.running = true;
    }

    Component.onCompleted: phoneStatus.running = true

    function lookupDevice(id) {
        for (var i = 0; i < page.devices.length; i++)
            if (String(page.devices[i].id || "") === id)
                return page.devices[i];
        return ({});
    }

    readonly property var selectedDevice: page.lookupDevice(page.selectedDeviceId)
    readonly property bool hasSelection: !!page.selectedDevice.id

    function hasCapability(name) {
        var caps = page.selectedDevice.capabilities || ({});
        return !!caps[name];
    }

    function refresh() {
        if (!phoneStatus.running)
            phoneStatus.running = true;
    }

    function runPhone(action) {
        if (phoneAction.running)
            return;
        if (action === "open-app")
            phoneAction.command = ["env", page.execPath, "nyxus-phone", "open-app"];
        else if (action === "send-file")
            phoneAction.command = ["env", page.execPath, "nyxus-phone", action,
                                   page.selectedDevice.id, page.sendPath];
        else
            phoneAction.command = ["env", page.execPath, "nyxus-phone", action,
                                   page.selectedDevice.id];
        phoneAction.running = true;
    }

    Process {
        id: phoneStatus
        running: false
        command: ["env", page.execPath, "nyxus-phone", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text || "{}"));
                    page.devices = j.devices || [];
                    page.installedPlugins = j.installedPlugins || ({});
                    page.phoneTools = j.tools || ({});
                    page.phoneNote = j.note || "";
                    if (page.selectedDeviceId !== ""
                            && !page.lookupDevice(page.selectedDeviceId).id)
                        page.selectedDeviceId = "";
                } catch (e) {
                    page.phoneNote = qsTr("Could not read KDE Connect.");
                }
            }
        }
    }

    // ── battery + cell signal of the selected phone (KDE Connect plugins, read-only) ──
    // battery: org.kde.kdeconnect.device.battery {charge, isCharging}
    // connectivity_report: {cellularNetworkType, cellularNetworkStrength 0..4}
    // Both only exist while the phone is paired and reachable and has the plugin
    // enabled; anything else leaves the readouts at "—" (no invented numbers).
    property int phoneCharge: -1
    property int phoneCharging: -1        // -1 unknown, 0 no, 1 yes
    property int phoneSignal: -1          // 0..4
    property string phoneNet: ""
    readonly property bool vitalsEligible: page.hasSelection && !!page.selectedDevice.paired
                                           && !!page.selectedDevice.reachable
                                           && /^[A-Za-z0-9_]+$/.test(String(page.selectedDevice.id))
    function clearVitals() { page.phoneCharge = -1; page.phoneCharging = -1; page.phoneSignal = -1; page.phoneNet = ""; }
    function readVitals() {
        if (!page.vitalsEligible) { page.clearVitals(); return; }
        if (!phoneVitals.running) phoneVitals.running = true;
    }
    onVitalsEligibleChanged: page.readVitals()
    onSelectedDeviceIdChanged: { page.clearVitals(); page.readVitals(); }
    Timer { interval: 60000; running: page.vitalsEligible; repeat: true; onTriggered: page.readVitals() }
    Process {
        id: phoneVitals
        running: false
        command: ["sh", "-c",
            'D=/modules/kdeconnect/devices/"$1"; P=org.freedesktop.DBus.Properties.GetAll\n'
          + 'gdbus call --session --dest org.kde.kdeconnect --object-path "$D/battery" --method $P org.kde.kdeconnect.device.battery 2>/dev/null\n'
          + 'echo ---\n'
          + 'gdbus call --session --dest org.kde.kdeconnect --object-path "$D/connectivity_report" --method $P org.kde.kdeconnect.device.connectivity_report 2>/dev/null\n',
            "sh", String(page.selectedDevice.id)]
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text || "");
                var m = /'charge':\s*<(-?\d+)>/.exec(t);
                page.phoneCharge = m ? Math.max(0, Math.min(100, parseInt(m[1], 10))) : -1;
                m = /'isCharging':\s*<(true|false)>/.exec(t);
                page.phoneCharging = m ? (m[1] === "true" ? 1 : 0) : -1;
                m = /'cellularNetworkStrength':\s*<(-?\d+)>/.exec(t);
                page.phoneSignal = m ? Math.max(0, Math.min(4, parseInt(m[1], 10))) : -1;
                m = /'cellularNetworkType':\s*<'([^']*)'>/.exec(t);
                page.phoneNet = m ? m[1] : "";
            }
        }
    }

    Process {
        id: phoneAction
        running: false
        command: ["env", page.execPath, "nyxus-phone", "status"]
        onExited: function (_code) { page.refresh(); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text || "{}"));
                    page.phoneNote = j.note || "";
                } catch (e) {
                    page.phoneNote = qsTr("KDE Connect action finished.");
                }
            }
        }
    }

    SetInstGeneric {
        label: qsTr("Phone")
        status: page.hasSelection ? (page.selectedDevice.paired ? qsTr("Linked") : qsTr("Selected"))
                : (page.devices.length > 0 ? qsTr("Available") : qsTr("None seen"))
        level: page.devices.length === 0 ? -1 : 0
        live: page.hasSelection ? String(page.selectedDevice.name || page.selectedDevice.id) : ""
        // the selected phone's battery as the ring; absent (and the readouts say why) when unknown
        ringFrac: page.phoneCharge >= 0 ? page.phoneCharge / 100 : -1
        ringHot: page.phoneCharge >= 0 && page.phoneCharging !== 1 && page.phoneCharge <= 15
        ringValue: page.phoneCharge >= 0 ? String(page.phoneCharge) : ""
        ringUnit: page.phoneCharge >= 0 ? (page.phoneCharging === 1 ? qsTr("charging") : "%") : ""
        readouts: [
            { label: qsTr("Battery"), value: page.phoneCharge >= 0 ? String(page.phoneCharge) : "—", unit: page.phoneCharge >= 0 ? "%" : "" },
            { label: qsTr("Signal"), value: page.phoneSignal >= 0 ? String(page.phoneSignal) : "—",
              unit: page.phoneSignal >= 0 ? "/ 4" + (page.phoneNet !== "" ? " " + page.phoneNet : "") : "",
              level: page.phoneSignal === 0 ? 1 : 0 },
            { label: qsTr("Notifications"), value: page.hasSelection ? (page.hasCapability("notifications") ? qsTr("On") : qsTr("Off")) : "—" },
            { label: qsTr("Paired"), value: page.devices.filter(function (d) { return d.paired; }).length + " / " + page.devices.length }
        ]
    }

    SetCard {
        heading: qsTr("KDE Connect")
        tone: page.tone
        note: qsTr("Uses KDE Connect's D-Bus API. Pairing requests are shown by device name; NYXUS never accepts or requests pairing by itself.")

        SetIceFace {
            compact: true
            kicker: qsTr("DAEMON")
            reading: page.phoneTools.gdbus ? qsTr("D-Bus") : qsTr("Missing")
            caption: page.phoneTools.kdeconnectApp
                     ? qsTr("KDE Connect app can be opened from here")
                     : qsTr("kdeconnect-app is not on PATH")
            selected: !!page.phoneTools.gdbus
        }

        SetIceFace {
            compact: true
            kicker: qsTr("PLUGINS")
            reading: page.installedPlugins.share ? qsTr("Installed") : qsTr("Missing")
            caption: qsTr("Share, clipboard, find-my-phone and SFTP are probed per paired device")
            selected: !!page.installedPlugins.share
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s4

            SetButton {
                text: qsTr("Refresh phones")
                tone: page.tone
                busy: phoneStatus.running
                onClicked: page.refresh()
            }
            SetButton {
                text: qsTr("Open KDE Connect")
                tone: page.tone
                enabled: !phoneAction.running
                busy: phoneAction.running
                onClicked: page.runPhone("open-app")
            }
        }
    }

    SetCard {
        heading: qsTr("Phones")
        tone: page.tone
        note: qsTr("Reachable devices can request pairing. A phone that asks to pair appears here until you accept or decline it.")

        SetRow {
            visible: page.devices.length === 0
            title: qsTr("Paired phone")
            sub: qsTr("No KDE Connect device is visible right now")
        }

        Repeater {
            model: page.devices
            delegate: SetIceFace {
                required property var modelData
                compact: true
                kicker: modelData.pairRequestedByPeer ? qsTr("PAIR REQUEST")
                        : modelData.paired ? qsTr("PAIRED")
                        : modelData.reachable ? qsTr("REACHABLE") : qsTr("OFFLINE")
                reading: String(modelData.name || modelData.id || qsTr("Phone"))
                caption: String(modelData.type || qsTr("device")) + " · " + String(modelData.id || "")
                detail: modelData.pairRequestedByPeer
                        ? qsTr("This device is asking to pair; accept only if you recognise it")
                        : modelData.paired ? qsTr("Ready for KDE Connect plugins")
                        : qsTr("Not paired")
                selected: String(modelData.id || "") === page.selectedDeviceId
                interactive: true
                onActivated: page.selectedDeviceId = String(modelData.id || "")
            }
        }
    }

    SetCard {
        heading: qsTr("Pairing")
        tone: page.tone
        note: qsTr("Accept is deliberate and named. Request Pair only asks the selected reachable device; it does not trust it automatically.")

        SetRow {
            title: qsTr("Selected device")
            sub: page.hasSelection
                 ? (String(page.selectedDevice.name || page.selectedDevice.id)
                    + " · " + String(page.selectedDevice.id || ""))
                 : qsTr("Choose a phone above")
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s4

            SetButton {
                text: qsTr("Accept pair")
                danger: true
                confirmText: qsTr("Accept %1").arg(String(page.selectedDevice.name || page.selectedDevice.id || ""))
                tone: page.tone
                enabled: page.hasSelection && !!page.selectedDevice.pairRequestedByPeer
                         && !phoneAction.running
                busy: phoneAction.running
                onClicked: page.runPhone("accept")
            }
            SetButton {
                text: qsTr("Decline")
                danger: true
                confirmText: qsTr("Decline %1").arg(String(page.selectedDevice.name || page.selectedDevice.id || ""))
                tone: page.tone
                enabled: page.hasSelection && (!!page.selectedDevice.pairRequestedByPeer
                         || !!page.selectedDevice.pairRequested) && !phoneAction.running
                busy: phoneAction.running
                onClicked: page.runPhone("cancel")
            }
            SetButton {
                text: qsTr("Request pair")
                tone: page.tone
                enabled: page.hasSelection && !!page.selectedDevice.reachable
                         && !page.selectedDevice.paired && !phoneAction.running
                busy: phoneAction.running
                onClicked: page.runPhone("pair")
            }
        }
    }

    SetCard {
        heading: qsTr("Phone actions")
        tone: page.tone
        note: qsTr("These are KDE Connect plugin calls on the selected paired phone. Missing plugins disable their own button instead of pretending.")

        SetRow {
            title: qsTr("File to send")
            sub: qsTr("Type a file path; KDE Connect sends that file to the phone")
            available: page.hasSelection && !!page.selectedDevice.paired
            unavailableReason: qsTr("Choose a paired phone first")

            TextInput {
                renderType: Theme.textCrisp
                // TRK-4300: was implicitWidth/implicitHeight from a Theme.s10
                // that does not exist — TextInput's implicitHeight is
                // read-only, so the whole page failed to load.
                width: 260
                height: Theme.s9
                verticalAlignment: TextInput.AlignVCenter
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                clip: true
                text: page.sendPath
                onTextChanged: page.sendPath = text
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s4

            SetButton {
                text: qsTr("Send file")
                tone: page.tone
                enabled: page.hasSelection && !!page.selectedDevice.paired
                         && page.hasCapability("share")
                         && page.sendPath !== "" && !phoneAction.running
                busy: phoneAction.running
                onClicked: page.runPhone("send-file")
            }
            SetButton {
                text: qsTr("Send clipboard")
                tone: page.tone
                enabled: page.hasSelection && !!page.selectedDevice.paired
                         && page.hasCapability("clipboard") && !phoneAction.running
                busy: phoneAction.running
                onClicked: page.runPhone("clipboard")
            }
            SetButton {
                text: qsTr("Find phone")
                tone: page.tone
                enabled: page.hasSelection && !!page.selectedDevice.paired
                         && page.hasCapability("findmyphone") && !phoneAction.running
                busy: phoneAction.running
                onClicked: page.runPhone("find")
            }
            SetButton {
                text: qsTr("Browse phone")
                tone: page.tone
                enabled: page.hasSelection && !!page.selectedDevice.paired
                         && page.hasCapability("sftp") && !phoneAction.running
                busy: phoneAction.running
                onClicked: page.runPhone("browse")
            }
        }

        SetIceFace {
            visible: page.phoneNote !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: page.phoneNote
        }

        SetIceFace {
            visible: page.hasSelection && !!page.selectedDevice.paired
            compact: true
            kicker: qsTr("REMOTE MEDIA")
            reading: page.hasCapability("mprisremote") ? qsTr("Available") : qsTr("Missing")
            caption: page.hasCapability("notifications")
                     ? qsTr("Phone notifications and remote media plugins are exposed by KDE Connect")
                     : qsTr("Remote media is probed; phone notifications plugin is missing")
            selected: page.hasCapability("mprisremote")
        }
    }
}
