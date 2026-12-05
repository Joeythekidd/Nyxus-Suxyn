pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ Phone. KDE Connect, through D-Bus.
// REL-59: the daemon and plugins ship already; this page is the reachable UI.
// Pairing is never automatic. Incoming requests name the peer and require an
// explicit accept; testing uses D-Bus command generation, not a real phone.
import Quickshell
import Quickshell.Io
import QtQuick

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
    blurb: qsTr("Your phones through KDE Connect: pairing, sending files and phone actions.")

    property var devices: []
    property var installedPlugins: ({})
    property var phoneTools: ({})
    property string selectedDeviceId: ""
    property string phoneNote: ""         // what KDE Connect said when its status read FAILED
    property string actionNote: ""        // what the last action you ran said
    property string sendPath: ""

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    // Q-014: Phone link is a choice (Welcome / Settings > Privacy). While it is off this page must not talk to
    // KDE Connect at all: a D-Bus call would start kdeconnectd and open its network port by itself.
    readonly property bool phoneOn: SettingsStore.boolValue("phone_link_enabled", false)
    property bool linkDaemon: false       // kdeconnectd really running (nyxus-phone-link status), for honest wording
    property bool linkBusy: false
    property string linkNote: ""
    onPhoneOnChanged: { if (page.phoneOn) page.refresh(); else page.devices = []; }
    onReshown: { linkRead.running = true; page.refresh(); }
    Component.onCompleted: { linkRead.running = true; page.refresh(); }
    Process {
        id: linkRead
        command: ["nyxus-phone-link", "status"]
        stdout: StdioCollector {
            onStreamFinished: { try { page.linkDaemon = JSON.parse(String(this.text)).daemon === true; } catch (e) { } }
        }
    }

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
        if (!page.phoneOn)
            return;
        if (!phoneStatus.running)
            phoneStatus.running = true;
    }

    function runPhone(action) {
        if (!page.phoneOn || phoneAction.running)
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
                    // a status read that worked says only "KDE Connect status read": nothing to show
                    page.phoneNote = j.ok === false ? String(j.note || "") : "";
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
                    page.actionNote = String(j.note || "");
                } catch (e) {
                    page.actionNote = qsTr("KDE Connect action finished.");
                }
            }
        }
    }

    // ══ LAYOUT (suxyn batch 3, 2026-11-28) ═════════════════════════════════════════════════
    // Every action sits on its own row, as the approved pages draw them (Direction A): the nine
    // buttons stood in strips under the cards, and seven of them were greyed with the reason in a
    // pseudo-row ("Selected device · Choose a phone above"). Now an action is shown only when it
    // can run (grammar 9c): pairing rows appear for the phone you picked when it can pair, the
    // phone actions when it is paired and has the plugin for them. Picking a phone marks its row.
    SetInstGeneric {
        label: qsTr("Phone")
        status: !page.phoneOn ? qsTr("Off") : page.hasSelection ? (page.selectedDevice.paired ? qsTr("Linked") : qsTr("Selected"))
                : (page.devices.length > 0 ? qsTr("Available") : qsTr("None seen"))
        level: page.devices.length === 0 ? -1 : 0
        live: page.hasSelection ? String(page.selectedDevice.name || page.selectedDevice.id) : ""
        // what the last action said, or why KDE Connect could not be read (it was a "Note" row dressed
        // as a setting, and said "KDE Connect status read" after every read that worked)
        subtitle: page.actionNote !== "" ? page.actionNote : page.phoneNote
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
        heading: qsTr("Phone link")
        tone: page.tone
        visible: !page.phoneOn
        note: page.linkDaemon ? qsTr("Phone link is off, but KDE Connect is still running until you sign out. Nothing on this page talks to it.")
                           : qsTr("Phone link is off, so KDE Connect is not running and nothing listens for phones. Nothing on this page talks to it until you turn it on.")

        SetRow {
            icon: "phone"
            title: qsTr("Turn on phone link")
            sub: page.linkNote !== "" ? page.linkNote : page.linkDaemon ? qsTr("KDE Connect is still running until you sign out; turn on to keep it")
                 : qsTr("Starts KDE Connect so a phone on this network can ask to pair")
            SetButton {
                text: qsTr("Turn on")
                busy: page.linkBusy
                onClicked: {
                    if (page.linkBusy) return;
                    page.linkBusy = true; page.linkNote = "";
                    SettingsStore.setValue("phone_link_enabled", true);
                    linkOn.running = true;
                }
            }
        }
    }

    // the daemon can start or stop outside this page (sign-in, another window), so look again while it is shown and off
    Timer { interval: 4000; repeat: true; running: page.visible && page.Window.window !== null && page.Window.window.visible && !page.phoneOn; onTriggered: { if (!linkRead.running) linkRead.running = true; } }
    Timer { id: linkRefresh; interval: 700; onTriggered: page.refresh() }

    Process {
        id: linkOn
        command: ["nyxus-phone-link", "on"]
        onExited: function (code) {
            page.linkBusy = false;
            if (code !== 0) page.linkNote = qsTr("The phone-link helper is not installed yet.");
            else { linkRead.running = true; linkRefresh.restart(); }     // settings.json is saved ~0.3 s after the switch; nyxus-phone reads the file
        }
    }

    SetCard {
        heading: qsTr("KDE Connect")
        tone: page.tone
        visible: page.phoneOn
        note: qsTr("Uses KDE Connect. Pairing requests are shown by device name, and Nyxus never accepts or requests pairing by itself.")

        SetIceFace {
            compact: true
            icon: "gear"
            kicker: qsTr("SERVICE")
            reading: page.phoneTools.gdbus ? qsTr("Ready") : qsTr("Missing")
            caption: page.phoneTools.kdeconnectApp
                     ? qsTr("KDE Connect app can be opened from here")
                     : qsTr("The KDE Connect app is not installed")
            selected: !!page.phoneTools.gdbus
        }

        SetIceFace {
            compact: true
            icon: "box"        // installed parts (it wore the phone glyph of the page)
            kicker: qsTr("PLUGINS")
            reading: page.installedPlugins.share ? qsTr("Installed") : qsTr("Missing")
            caption: qsTr("Sharing, clipboard, find my phone and file browsing are checked for each paired phone")
            selected: !!page.installedPlugins.share
        }

        SetRow {
            icon: "refresh"
            title: qsTr("Look for phones")
            sub: qsTr("Asks KDE Connect again which phones it can see")
            SetButton {
                text: qsTr("Refresh")
                tone: page.tone
                busy: phoneStatus.running
                onClicked: page.refresh()
            }
        }

        SetRow {
            visible: !!page.phoneTools.kdeconnectApp
            icon: "apps"
            title: qsTr("KDE Connect app")
            sub: qsTr("Its own window, for plugins and per-phone settings")
            SetButton {
                text: qsTr("Open")
                tone: page.tone
                busy: phoneAction.running
                onClicked: page.runPhone("open-app")
            }
        }
    }

    SetCard {
        heading: qsTr("Phones")
        tone: page.tone
        visible: page.phoneOn
        note: qsTr("A phone in range can ask to pair. It appears here until you accept or decline it.")

        SetRow {
            visible: page.devices.length === 0
            icon: "phone"
            title: qsTr("No phone in sight")
            sub: qsTr("Open KDE Connect on the phone, on the same network as this computer")
        }

        Repeater {
            model: page.devices
            delegate: SetIceFace {
                required property var modelData
                readonly property bool picked: String(modelData.id || "") === page.selectedDeviceId
                compact: true
                icon: "phone"
                kicker: modelData.pairRequestedByPeer ? qsTr("PAIR REQUEST")
                        : modelData.paired ? qsTr("PAIRED")
                        : modelData.reachable ? qsTr("REACHABLE") : qsTr("OFFLINE")
                caption: String(modelData.name || modelData.id || qsTr("Phone"))
                detail: modelData.pairRequestedByPeer
                        ? qsTr("accept only if you recognise it")
                        : modelData.paired ? qsTr("Ready to use")
                        : qsTr("Not paired")
                // the phone the rows below act on wears the chip (it had a pseudo-row of its own)
                chip: picked ? qsTr("Selected") : ""
                chipTone: "ok"
                // marked by the chip alone: no accent stripe (Direction A rows carry none), no arrow
                chevron: !picked
                interactive: true
                onActivated: page.selectedDeviceId = String(modelData.id || "")
            }
        }
    }

    // pairing the picked phone: only the steps it can take now
    SetCard {
        heading: qsTr("Pairing")
        tone: page.tone
        visible: page.phoneOn && page.hasSelection && (!!page.selectedDevice.pairRequestedByPeer || !!page.selectedDevice.pairRequested
                                       || (!!page.selectedDevice.reachable && !page.selectedDevice.paired))
        note: qsTr("Accepting is always your choice. Request pair only asks the selected phone; it is not trusted automatically.")

        SetRow {
            visible: !!page.selectedDevice.pairRequestedByPeer
            icon: "check"
            title: qsTr("Accept the pair request")
            sub: qsTr("%1 is asking to pair · accept only if you recognise it").arg(String(page.selectedDevice.name || page.selectedDevice.id || ""))
            SetButton {
                text: qsTr("Accept")
                danger: true
                confirmText: qsTr("Accept %1").arg(String(page.selectedDevice.name || page.selectedDevice.id || ""))
                tone: page.tone
                busy: phoneAction.running
                onClicked: page.runPhone("accept")
            }
        }
        SetRow {
            visible: !!page.selectedDevice.pairRequestedByPeer || !!page.selectedDevice.pairRequested
            icon: "x"
            title: qsTr("Decline")
            sub: qsTr("Ends this pairing request")
            SetButton {
                text: qsTr("Decline")
                danger: true
                confirmText: qsTr("Decline %1").arg(String(page.selectedDevice.name || page.selectedDevice.id || ""))
                tone: page.tone
                busy: phoneAction.running
                onClicked: page.runPhone("cancel")
            }
        }
        SetRow {
            visible: !!page.selectedDevice.reachable && !page.selectedDevice.paired
                     && !page.selectedDevice.pairRequestedByPeer && !page.selectedDevice.pairRequested
            icon: "phone"
            title: qsTr("Request pairing")
            sub: qsTr("Asks %1 to pair · you accept on the phone").arg(String(page.selectedDevice.name || page.selectedDevice.id || ""))
            SetButton {
                text: qsTr("Request")
                tone: page.tone
                busy: phoneAction.running
                onClicked: page.runPhone("pair")
            }
        }
    }

    // what the picked, paired phone can do: one row per action its plugins allow
    SetCard {
        heading: qsTr("Phone actions")
        tone: page.tone
        visible: page.phoneOn && page.hasSelection && !!page.selectedDevice.paired
        note: qsTr("These actions work on the selected paired phone. An action is listed when the phone has its plugin turned on.")

        SetRow {
            visible: page.hasCapability("share")
            icon: "file"
            title: qsTr("File to send")
            sub: qsTr("Type the path to a file")
            SetField {
                width: 260
                implicitWidth: 260
                placeholder: "/home/you/file.pdf"
                text: page.sendPath
                onEdited: function (t) { page.sendPath = t; }
            }
        }
        SetRow {
            visible: page.hasCapability("share")
            icon: "share"
            title: qsTr("Send file")
            sub: page.sendPath !== "" ? page.sendPath : qsTr("Type the path above first")
            SetButton {
                visible: page.sendPath !== "" || phoneAction.running
                text: qsTr("Send")
                tone: page.tone
                busy: phoneAction.running
                onClicked: page.runPhone("send-file")
            }
        }
        SetRow {
            visible: page.hasCapability("clipboard")
            icon: "clip"
            title: qsTr("Send clipboard")
            sub: qsTr("Puts what you copied on the phone's clipboard")
            SetButton {
                text: qsTr("Send")
                tone: page.tone
                busy: phoneAction.running
                onClicked: page.runPhone("clipboard")
            }
        }
        SetRow {
            visible: page.hasCapability("findmyphone")
            icon: "bell"
            title: qsTr("Find phone")
            sub: qsTr("Makes the phone ring, even when it is on silent")
            SetButton {
                text: qsTr("Ring")
                tone: page.tone
                busy: phoneAction.running
                onClicked: page.runPhone("find")
            }
        }
        SetRow {
            visible: page.hasCapability("sftp")
            icon: "folder"
            title: qsTr("Browse phone")
            sub: qsTr("Opens the phone's files in Files")
            SetButton {
                text: qsTr("Browse")
                tone: page.tone
                busy: phoneAction.running
                onClicked: page.runPhone("browse")
            }
        }
        SetRow {
            visible: !page.hasCapability("share") && !page.hasCapability("clipboard")
                     && !page.hasCapability("findmyphone") && !page.hasCapability("sftp")
            icon: "phone"
            title: qsTr("No actions yet")
            sub: qsTr("Turn on sharing, clipboard, find my phone or file browsing for this phone in KDE Connect")
        }

        SetIceFace {
            compact: true
            icon: "media"
            kicker: qsTr("REMOTE MEDIA")
            reading: page.hasCapability("mprisremote") ? qsTr("Available") : qsTr("Missing")
            caption: page.hasCapability("notifications")
                     ? qsTr("Phone notifications and remote media are available")
                     : qsTr("Phone notifications are not available")
            selected: page.hasCapability("mprisremote")
        }
    }
}
