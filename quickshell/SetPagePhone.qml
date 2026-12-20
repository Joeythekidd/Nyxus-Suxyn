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
    onReshown: { linkRead.running = true; page.refresh(); PhoneHub.refresh(); }
    Component.onCompleted: { linkRead.running = true; page.refresh(); page.hubStart(); }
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

    // ══ PHONE HUB (phone-hub-1211, mockup approved 12-11 6:15 PM) ══════════════════════════════════════════════
    // Phones on the CABLE join the page: a Finder-style rail (cable phones, the KDE Connect phones above, remembered
    // phones), the picked phone's card (PhoneHero) with Back up / Import / Browse, the backup's don't-unplug banner,
    // the Backup and When-plugged-in settings, the Trusted phones list (Rename, Forget) and the three sheets (Trust,
    // Import summary, Browse files). Everything reads PhoneHub (the shell singleton that watches the cable).
    // ONE-STEP UNDO: settings key `phone_hub` false = this whole part goes, and the page is the KDE Connect page it was.
    readonly property bool hub: PhoneHub.enabled
    readonly property bool wide: page.width >= 940
    readonly property int hubTick: PhoneHub.seq
    property string pick: ""                    // "usb:<udid>" | "kde:<id>"
    readonly property string pickUdid: page.pick.indexOf("usb:") === 0 ? page.pick.substring(4) : ""
    readonly property bool pickKde: page.pick.indexOf("kde:") === 0
    property string sheet: ""                   // "" | trust | import | files
    property string sheetUdid: ""
    property string renaming: ""                // the trusted phone whose name is being edited
    property string forgetAsk: ""
    readonly property var rememberedList: {
        page.hubTick;
        var out = [], r = PhoneHub.remembered;
        for (var k in r) out.push({ udid: k, info: r[k] });
        out.sort(function (a, b) { return (PhoneHub.onCable(b.udid) ? 1 : 0) - (PhoneHub.onCable(a.udid) ? 1 : 0)
                                          || String(b.info.last_seen || "").localeCompare(String(a.info.last_seen || "")); });
        return out;
    }
    // what the page shows when nothing was picked yet: what the hub asked for, a cable phone, a remembered one, a KDE one
    function autoPick() {
        if (!page.hub) return;
        var cur = page.pick;
        if (cur.indexOf("usb:") === 0 && (PhoneHub.onCable(cur.substring(4)) || PhoneHub.rememberedFor(cur.substring(4)))) return;
        if (cur.indexOf("kde:") === 0 && page.lookupDevice(cur.substring(4)).id) return;
        if (PhoneHub.pageUdid !== "" && (PhoneHub.onCable(PhoneHub.pageUdid) || PhoneHub.rememberedFor(PhoneHub.pageUdid))) { page.pick = "usb:" + PhoneHub.pageUdid; return; }
        if (PhoneHub.devices.length > 0) { page.pick = "usb:" + PhoneHub.devices[0].udid; return; }
        if (page.rememberedList.length > 0) { page.pick = "usb:" + page.rememberedList[0].udid; return; }
        if (page.devices.length > 0) { page.pick = "kde:" + page.devices[0].id; return; }
        page.pick = "";
    }
    onHubTickChanged: page.autoPick()
    onDevicesChanged: page.autoPick()
    onPickChanged: {
        if (page.pickKde) page.selectedDeviceId = page.pick.substring(4);
        else if (page.pickUdid !== "") PhoneHub.pageUdid = page.pickUdid;
    }
    Connections {
        target: PhoneHub
        function onPageUdidChanged() { if (PhoneHub.pageUdid !== "" && page.pick !== "usb:" + PhoneHub.pageUdid) page.pick = "usb:" + PhoneHub.pageUdid; }
        function onWantSheetChanged() { page.takeSheet(); }
        function onTrustUdidChanged() { if (PhoneHub.trustUdid === "" && page.sheet === "trust") page.sheet = ""; }
    }
    function takeSheet() {
        var w = PhoneHub.wantSheet;
        if (w === "" || !page.hub) return;
        var i = w.indexOf(":");
        page.sheetUdid = w.substring(i + 1);
        page.pick = "usb:" + page.sheetUdid;
        page.sheet = w.substring(0, i);
        PhoneHub.wantSheet = "";
    }
    function hubStart() {
        page.colMax = Qt.binding(function () { return page.hub ? Theme.wContent : Theme.wColumn; });
        PhoneHub.refresh();
        page.autoPick();
        if (PhoneHub.trustUdid !== "" && PhoneHub.wantSheet === "") PhoneHub.wantSheet = "trust:" + PhoneHub.trustUdid;
        page.takeSheet();
    }

    // "Change…" for the backup and import folders: the system's folder picker (Files in picker mode)
    Process {
        id: folderPick
        property string key: ""
        readonly property string dir: decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, ""))
        function go(key, title, start) {
            if (folderPick.running) return;
            folderPick.key = key;
            folderPick.command = ["python3", "-I", "-c",
                "import sys, json; sys.path.insert(0, sys.argv[1]); import nyxus_pick; print(json.dumps(nyxus_pick.pick('folder', title=sys.argv[2], directory=sys.argv[3])))",
                folderPick.dir, title, start];
            folderPick.running = true;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (v && v.ok && v.path) SettingsStore.setValue(folderPick.key, String(v.path));
            }
        }
    }

    GridLayout {
        id: hubGrid
        Layout.fillWidth: true
        columns: page.hub && page.wide ? 2 : 1
        columnSpacing: Theme.s8
        rowSpacing: Theme.s8

        PhoneRail {
            visible: page.hub
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: page.wide ? 176 : -1
            Layout.fillWidth: !page.wide
            kdeDevices: page.phoneOn ? page.devices : []
            kdeOn: page.phoneOn
            picked: page.pick
            onPick: function (key) { page.pick = key; }
        }

        ColumnLayout {
            id: mainCol
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: Theme.s9

            SetBanner {
                visible: page.hub && PhoneHub.helperMissing
                kind: "warn"
                icon: "phone"
                text: qsTr("The phone helper (nyxus-phone-usb) isn't installed yet, so phones on the cable can't be seen. KDE Connect below works as before.")
            }

            PhoneHero {
                id: hero
                visible: page.hub && page.pickUdid !== ""
                Layout.fillWidth: true
                udid: page.pickUdid
                onRenameRequested: page.renaming = page.pickUdid
                onForgetRequested: page.forgetAsk = page.pickUdid
            }

            // the don't-unplug line while files are written, and the paused line after an unplug (3A / 3B)
            SetBanner {
                id: jobBanner
                readonly property var j: { page.hubTick; return page.pickUdid !== "" ? PhoneHub.jobFor(page.pickUdid) : null; }
                visible: page.hub && page.pickUdid !== "" && !!j && (j.state === "running" || j.state === "paused")
                Layout.topMargin: -Theme.s5
                kind: "warn"
                icon: j && j.state === "paused" ? "usb" : "warn"
                text: j && j.state === "paused"
                      ? (PhoneHub.autoResume ? qsTr("Plug it back in to carry on. It resumes by itself when this phone comes back (same cable or another port).")
                                             : qsTr("Plug it back in and press Back up to carry on. What was copied is kept."))
                      : qsTr("Don't unplug your phone. If it does come out, nothing is lost: plug it back in and the backup picks up where it stopped.")
                SetButton {
                    visible: !!jobBanner.j && jobBanner.j.state === "running"
                    text: qsTr("Stop")
                    icon: "pause"
                    onClicked: PhoneHub.stop(page.pickUdid)
                }
                SetButton {
                    visible: !!jobBanner.j && jobBanner.j.state === "paused" && PhoneHub.onCable(page.pickUdid)
                    text: qsTr("Carry on")
                    onClicked: PhoneHub.backup(page.pickUdid)
                }
            }

            SetCard {
                heading: qsTr("Backup")
                summary: qsTr("idevicebackup2 · incremental · resumable")
                tone: page.tone
                visible: page.hub
                SetRow {
                    icon: "refresh"
                    title: qsTr("Back up when plugged in")
                    sub: PhoneHub.backupDays === 0 ? qsTr("Every time a trusted iPhone is plugged in. Toast first, never silent.")
                         : qsTr("Starts by itself if the last backup is over %1 days old. Toast first, never silent.").arg(PhoneHub.backupDays)
                    SetSwitch { key: "phone_backup_on_plug"; defaultValue: true; tone: page.tone }
                }
                SetRow {
                    visible: PhoneHub.autoBackup
                    icon: "clock"
                    title: qsTr("How often")
                    sub: qsTr("The age of the last backup that starts a new one")
                    SetChoice {
                        key: "phone_backup_days"
                        defaultValue: 7
                        tone: page.tone
                        options: [{ value: 0, label: qsTr("Every time") }, { value: 1, label: qsTr("1 day") }, { value: 7, label: qsTr("7 days") },
                                  { value: 14, label: qsTr("14 days") }, { value: 30, label: qsTr("30 days") }]
                    }
                }
                SetRow {
                    icon: "disk"
                    title: qsTr("Backups go to")
                    sub: qsTr("One folder per phone, inside this one")
                    valueText: PhoneHub.backupDir.replace(PhoneHub.home, "~")
                    SetButton { text: qsTr("Change…"); tone: page.tone; busy: folderPick.running && folderPick.key === "phone_backup_dir"
                        onClicked: folderPick.go("phone_backup_dir", qsTr("Phone backups go to"), PhoneHub.backupDir) }
                }
                SetRow {
                    icon: "usb"
                    title: qsTr("Carry on after an unplug")
                    sub: qsTr("A paused backup resumes by itself when the phone comes back")
                    SetSwitch { key: "phone_auto_resume"; defaultValue: true; tone: page.tone }
                }
            }

            SetCard {
                heading: qsTr("When a phone is plugged in")
                tone: page.tone
                visible: page.hub
                SetRow {
                    icon: "bell"
                    title: qsTr("Show a toast")
                    sub: qsTr("\"iPhone connected\", with Trust for a new phone")
                    SetSwitch { key: "phone_toast"; defaultValue: true; tone: page.tone }
                }
                SetRow {
                    available: PhoneHub.canImport    // F-D3-14 (T-0050): only where the helper found an organizer
                    icon: "img"
                    title: qsTr("Import after each backup")
                    sub: qsTr("New photos, videos and messages go to the vault, sorted")
                    SetSwitch { key: "phone_import_after"; defaultValue: false; tone: page.tone }
                }
                SetRow {
                    available: PhoneHub.canImport    // the folder only imports use: shown with them
                    icon: "folder"
                    title: qsTr("Imports go to")
                    sub: qsTr("Photos, Videos and Messages folders, by kind and date")
                    valueText: PhoneHub.vaultDir.replace(PhoneHub.home, "~")
                    SetButton { text: qsTr("Change…"); tone: page.tone; busy: folderPick.running && folderPick.key === "phone_vault"
                        onClicked: folderPick.go("phone_vault", qsTr("Phone imports go to"), PhoneHub.vaultDir) }
                }
                SetRow {
                    icon: "shield"
                    title: qsTr("Never delete from phones")
                    sub: qsTr("Always on. There's no setting that changes this.")
                    chip: qsTr("Always on")
                    chipTone: "ok"
                }
            }

            SetCard {
                heading: qsTr("Trusted phones")
                summary: page.rememberedList.length === 1 ? qsTr("1 remembered") : qsTr("%1 remembered").arg(page.rememberedList.length)
                tone: page.tone
                visible: page.hub
                note: qsTr("Forget only changes this computer: Nyxus stops trusting the phone. Backups and imports you already have are kept, and the phone isn't touched.")
                SetRow {
                    visible: page.rememberedList.length === 0
                    icon: "phone"
                    title: qsTr("No trusted phones yet")
                    sub: qsTr("Plug a phone in and trust it from the toast")
                }
                Repeater {
                    model: page.rememberedList
                    delegate: SetRow {
                        id: tr
                        required property var modelData
                        readonly property bool here: PhoneHub.onCable(tr.modelData.udid)
                        icon: "phone"
                        title: PhoneHub.nameOf(tr.modelData.udid)
                        chip: tr.here ? qsTr("on the cable") : ""
                        chipTone: "ok"
                        sub: {
                            var i = tr.modelData.info, b = [];
                            b.push(i.kind === "android" ? (i.model || qsTr("Android")) + (i.os_version ? ", Android " + i.os_version : "")
                                                        : (i.product_type || qsTr("iPhone")) + (i.os_version ? ", iOS " + i.os_version : ""));
                            // most useful first: the caption is one line (the full text is the row's hover text)
                            b.push(i.last_backup && i.last_backup.at ? qsTr("backed up %1").arg(PhoneHub.when(i.last_backup.at)) : qsTr("never backed up"));
                            if (!tr.here && i.last_seen) b.push(qsTr("last seen %1").arg(PhoneHub.ago(i.last_seen)));
                            if (i.first_trusted) b.push(qsTr("trusted %1").arg(Qt.formatDate(new Date(i.first_trusted), "MMM d, yyyy")));
                            return b.join("  ·  ");
                        }
                        Row {
                            spacing: Theme.s4
                            SetField {
                                id: nameField
                                visible: page.renaming === tr.modelData.udid
                                width: 200; implicitWidth: 200
                                placeholder: qsTr("A name for this phone")
                                onVisibleChanged: if (visible) { nameField.text = PhoneHub.nameOf(tr.modelData.udid); Qt.callLater(nameField.focusField); }
                                onAccepted: { PhoneHub.rename(tr.modelData.udid, nameField.text); page.renaming = ""; }
                                Keys.onEscapePressed: page.renaming = ""
                            }
                            SetButton { visible: page.renaming === tr.modelData.udid; text: qsTr("Save"); primary: true
                                onClicked: { PhoneHub.rename(tr.modelData.udid, nameField.text); page.renaming = ""; } }
                            SetButton { visible: page.renaming === tr.modelData.udid; text: qsTr("Cancel"); ghost: true; onClicked: page.renaming = "" }
                            SetButton { visible: page.renaming !== tr.modelData.udid; text: qsTr("Rename"); tone: page.tone; onClicked: page.renaming = tr.modelData.udid }
                            SetButton {
                                visible: page.renaming !== tr.modelData.udid
                                text: qsTr("Forget…")
                                danger: true
                                confirmText: qsTr("Forget %1").arg(PhoneHub.nameOf(tr.modelData.udid))
                                tone: page.tone
                                onClicked: PhoneHub.forget(tr.modelData.udid)
                            }
                        }
                    }
                }
            }

            SetCard {
                heading: qsTr("Phones on the cable")
                tone: page.tone
                SetRow {
                    icon: "usb"
                    title: qsTr("Watch the cable for phones")
                    sub: page.hub ? qsTr("Toasts, trust, backups and imports for iPhones and Android phones on a USB cable")
                                  : qsTr("Off: phones on the cable are not watched. KDE Connect below works as before.")
                    SetSwitch { key: "phone_hub"; defaultValue: true; tone: page.tone }
                }
            }

            // ══ LAYOUT (suxyn batch 3, 2026-11-28) ═════════════════════════════════════════════════
            // Every action sits on its own row, as the approved pages draw them (Direction A): the nine
            // buttons stood in strips under the cards, and seven of them were greyed with the reason in a
            // pseudo-row ("Selected device · Choose a phone above"). Now an action is shown only when it
            // can run (grammar 9c): pairing rows appear for the phone you picked when it can pair, the
            // phone actions when it is paired and has the plugin for them. Picking a phone marks its row.
            SetInstGeneric {
                visible: !page.hub || page.pickKde || page.pick === ""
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

            // Not reset from here: phone_link_enabled (a consent choice with a service behind it, kept by Privacy) and
            // the two folders, phone_backup_dir and phone_vault (moving them back would make the backups look gone).
            SetResetRow {
                what: qsTr("Phone")
                keys: ["phone_hub", "phone_toast", "phone_backup_on_plug", "phone_backup_days",
                       "phone_import_after", "phone_auto_resume"]
            }
        }
    }

    // ── the sheets: over the whole page, the page's own glass dimmed under them ──
    // each is built when it opens and dropped once it has faded out: three hidden sheets are not free
    PhoneSlot {
        parent: page
        id: trustSlot
        want: page.hub && page.sheet === "trust" && PhoneHub.trustUdid !== ""
        sourceComponent: PhoneTrustSheet { shown: trustSlot.want && trustSlot.up }
    }
    PhoneSlot {
        parent: page
        id: importSlot
        want: page.hub && page.sheet === "import"
        sourceComponent: PhoneImportSheet { udid: page.sheetUdid; shown: importSlot.want && importSlot.up; onCloseRequested: page.sheet = "" }
    }
    PhoneSlot {
        parent: page
        id: filesSlot
        want: page.hub && page.sheet === "files"
        sourceComponent: PhoneFilesSheet { udid: page.sheetUdid; shown: filesSlot.want && filesSlot.up; onCloseRequested: page.sheet = "" }
    }
    AppSheet {
        parent: page
        shown: page.forgetAsk !== ""
        title: qsTr("Forget %1?").arg(PhoneHub.nameOf(page.forgetAsk))
        body: qsTr("Nyxus stops trusting it: no backups or imports from it until you trust it again. The phone isn't touched, and the backups and imports you already have stay.")
        primaryText: qsTr("Forget")
        primaryDanger: true
        onPrimary: { PhoneHub.forget(page.forgetAsk); page.forgetAsk = ""; }
        onCancelled: page.forgetAsk = ""
    }
}
