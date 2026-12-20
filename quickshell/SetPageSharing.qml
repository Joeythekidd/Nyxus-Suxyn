pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ File sharing.
// REL-61: browsing someone else's share and serving this machine are different
// risk profiles. Browsing uses packaged GVFS backends; serving stays off unless
// Samba exists and the user confirms one named folder.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "NetLogic.js" as L

SetPage {
    id: page
    property var entry: null
    // QA 2026-11-20: used below and never declared, so every status call ran
    // `env undefined nyxus-…` and the page reported its tools "not on PATH".
    // Same declaration as SetPageBackup.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")

    title: qsTr("File sharing")
    blurb: qsTr("Send files to nearby devices, open network shares, share a folder.")

    // Nearby Share: which device row is open, and the typed address
    property string openDev: ""
    property string addText: ""
    property string pickFor: ""

    // Q-034c D2: the device list is a ListModel kept in step with NearbyShare.devices BY FINGERPRINT, so a
    // device that stays keeps its row (no rebuild of every row on each update), only one page of rows
    // exists at a time, the action rows are built only for the device that is open, and the rows go
    // when the window is hidden (a flood of made-up devices can not grow the shell).
    readonly property int devPageSize: 8
    property int devPage: 0
    readonly property int devCount: NearbyShare.devices.length
    readonly property int devPages: Math.max(1, Math.ceil(page.devCount / page.devPageSize))
    readonly property bool devShown: NearbyShare.ready && page.visible && (page.Window.window ? page.Window.window.visible : true)
    ListModel { id: devModel }
    function devRole(d) {
        return { fp: String(d.fingerprint), name: String(d.alias), sub: L.deviceTrustSub(d, NearbyShare.trustCtx),
                 word: (L.trustKind(d, NearbyShare.trustCtx) !== "" || L.deviceMark(d) !== "") ? L.menuHint(d, NearbyShare.trustCtx) : "", tone: L.trustTone(d, NearbyShare.trustCtx),
                 kind: String(d.type || ""), http: String(d.protocol) === "http", marked: NearbyShare.isTrusted(String(d.fingerprint)) };
    }
    function syncDevices() {
        if (!page.devShown) { if (devModel.count > 0) devModel.clear(); return; }
        if (page.devPage > page.devPages - 1) { page.devPage = page.devPages - 1; return; }   // re-enters via onDevPageChanged
        var all = NearbyShare.devices, from = page.devPage * page.devPageSize;
        var want = all.slice(from, from + page.devPageSize), wanted = {};
        for (var w = 0; w < want.length; w++) wanted[String(want[w].fingerprint)] = true;
        for (var i = 0; i < want.length; i++) {
            var r = page.devRole(want[i]), at = -1;
            for (var j = i; j < devModel.count; j++) if (devModel.get(j).fp === r.fp) { at = j; break; }
            if (at < 0) {
                // a device new to this page takes over a row whose device left it (its text changes, the row
                // stays): a page flip or a flood re-uses the 8 rows instead of building new ones
                if (i < devModel.count && !wanted[devModel.get(i).fp]) at = i;
                else { devModel.insert(i, r); continue; }
            }
            if (at !== i) devModel.move(at, i, 1);
            var cur = devModel.get(i);
            for (var k in r) if (cur[k] !== r[k]) devModel.setProperty(i, k, r[k]);
        }
        if (devModel.count > want.length) devModel.remove(want.length, devModel.count - want.length);
    }
    onDevShownChanged: { if (!page.devShown) page.openDev = ""; page.syncDevices(); }
    onDevPageChanged: page.syncDevices()
    Connections {
        target: NearbyShare
        function onDevicesChanged() { page.syncDevices(); }
        function onTrustCtxChanged() { page.syncDevices(); }
    }
    // devices marked trusted that are not nearby now: listed, so they can always be unmarked (D4)
    readonly property var awayTrusted: {
        var out = [], t = NearbyShare.trusted || [], names = NearbyShare.trustedNames || {};
        for (var i = 0; i < t.length && out.length < 32; i++)
            if (!NearbyShare.deviceByFp(t[i])) out.push({ fp: String(t[i]), name: String(names[t[i]] || qsTr("A device you marked")) });
        return out;
    }
    Process {
        id: nbPicker
        running: false
        // the same Files-window picker Settings > Network uses: one path, or __CANCEL__
        command: ["sh", "-c",
            'out="${XDG_RUNTIME_DIR:-/tmp}/nyxus-settings-pick"; : > "$out" || exit 3; '
          + 'start="$HOME/Downloads"; [ -d "$start" ] || start="$HOME"; '
          + 'n=0; while :; do r=$(qs ipc call files pick "$out" "$start" 0 2>&1); rc=$?; '
          + '  [ $rc -eq 0 ] && [ "${r#*not found}" = "$r" ] && break; '
          + '  n=$((n+1)); [ $n -ge 6 ] && { echo __NOPICKER__; exit 0; }; '
          + '  [ $n -eq 1 ] && qs ipc call nyxus files >/dev/null 2>&1; sleep 0.5; done; '
          + 'i=0; while [ $i -lt 4000 ]; do [ -s "$out" ] && { head -n 1 "$out"; : > "$out"; exit 0; }; '
          + 'sleep 0.15; i=$((i+1)); done; echo __CANCEL__']
        stdout: StdioCollector {
            onStreamFinished: {
                var p = String(this.text).trim();
                if (p === "" || p === "__CANCEL__") return;
                if (p === "__NOPICKER__") { NearbyShare.note = qsTr("The Files picker did not open, so nothing was sent."); return; }
                if (p.indexOf("file://") === 0) p = decodeURIComponent(p.slice(7));
                NearbyShare.sendFiles(page.pickFor, [p]);
            }
        }
    }
    Process {
        id: clip
        running: false
        command: ["wl-paste", "-n"]
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text || "");
                if (t.trim() === "") { NearbyShare.note = qsTr("The clipboard is empty."); return; }
                NearbyShare.sendText(page.pickFor, t.slice(0, 20000));
            }
        }
    }


    property var shareTools: ({})
    property var sharePackages: ({})
    property var shares: []
    property bool servingPossible: false
    property bool servingActive: false
    property string shareNote: ""
    property string browseUri: "network:///"
    property string shareName: "nyxus-drop"
    property string shareFolder: ""
    property string shareConfirm: ""
    property string enableConfirm: ""

    readonly property string sharePhrase: page.shareName !== "" && page.shareFolder !== ""
        ? "SHARE " + page.shareName + " " + page.shareFolder : ""

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        shareStatus.running = true;
    }

    Component.onCompleted: { shareStatus.running = true; page.syncDevices(); }

    function refresh() {
        if (!shareStatus.running)
            shareStatus.running = true;
    }

    function browseNetwork(uri) {
        if (shareAction.running)
            return;
        shareAction.command = ["env", page.execPath, "nyxus-share", "browse", uri];
        shareAction.running = true;
    }

    function serveFolder() {
        if (shareAction.running || page.shareConfirm !== page.sharePhrase)
            return;
        shareAction.command = ["env", page.execPath, "nyxus-share", "serve",
                               page.shareName, page.shareFolder,
                               "--confirm", page.shareConfirm];
        shareAction.running = true;
    }

    function enableServing() {
        if (shareAction.running || page.enableConfirm !== "ENABLE FILE SHARING")
            return;
        shareAction.command = ["env", page.execPath, "nyxus-share", "enable-serving",
                               "--confirm", page.enableConfirm];
        shareAction.running = true;
    }

    Process {
        id: shareStatus
        running: false
        command: ["env", page.execPath, "nyxus-share", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text || "{}"));
                    page.shareTools = j.tools || ({});
                    page.sharePackages = j.packaged || ({});
                    page.servingPossible = !!j.servingPossible;
                    page.servingActive = !!j.servingActive && !!j.servingPossible;      // a server that is not installed cannot be on
                    page.shares = j.shares || [];
                    page.shareNote = j.note || "";
                } catch (e) {
                    page.shareNote = qsTr("Could not read sharing status.");
                }
            }
        }
    }

    Process {
        id: shareAction
        running: false
        command: ["env", page.execPath, "nyxus-share", "status"]
        onExited: function (_code) { page.refresh(); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text || "{}"));
                    page.shareNote = j.note || "";
                } catch (e) {
                    page.shareNote = qsTr("Sharing action finished.");
                }
            }
        }
    }

    // ══ LAYOUT (suxyn batch 3, 2026-11-28) ═════════════════════════════════════════════════
    // Every control sits in its own row, as the approved pages draw them (Direction A, set-display):
    // the address field in the Direct address row with Open on the row under it; the two typed
    // confirmations in rows of their own, with the action on the row after. They were bare text
    // inputs with no frame and helper lines floating between rows, and the actions were greyed
    // buttons under the cards. The serving rows appear only once Samba is there to serve with; a
    // button appears only when its action can run, and its row says what is still missing.
    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        art: "share"; artState: ({ on: page.servingActive || NearbyShare.devices.length > 0 })
        heroTitle: page.servingActive ? (page.shares.length === 1 ? qsTr("Sharing 1 folder") : qsTr("Sharing %1 folders").arg(page.shares.length)) : qsTr("Nothing is shared")
        heroSub: page.servingActive ? qsTr("People on your network with the password can open it") : page.servingPossible ? qsTr("This computer is private. Share a folder below when you want to.") : qsTr("Nearby Share works now; sharing folders needs the file server installed")
        heroReads: [
            { label: qsTr("Folders"), value: String(page.shares.length), note: page.servingActive ? qsTr("open to your network") : qsTr("nobody can open them") },
            { label: qsTr("Nearby"), value: NearbyShare.ready ? String(NearbyShare.devices.length) : "", note: !NearbyShare.ready ? qsTr("Nearby Share is off") : NearbyShare.devices.length === 0 ? qsTr("no device in sight") : qsTr("devices you can send to") },
            { label: qsTr("Server"), value: page.servingActive ? qsTr("On") : page.servingPossible ? qsTr("Off") : qsTr("Missing"), note: page.servingPossible ? qsTr("for shared folders") : qsTr("not installed") } ]
        // "File sharing", not "Sharing": the section label, this row and the service row below
        // all read "Sharing" three times over
        label: qsTr("File sharing")
        icon: "share"
        status: page.servingActive ? qsTr("Sharing") : (page.servingPossible ? qsTr("Off") : qsTr("Not set up"))
        level: page.servingActive ? 0 : -1
        readouts: [
            { label: qsTr("Folders"), value: String(page.shares.length) },
            { label: qsTr("Sharing"), value: page.servingActive ? qsTr("On") : qsTr("Off"), level: page.servingActive ? 1 : 0 },
            { label: qsTr("Available"), value: page.servingPossible ? qsTr("Yes") : qsTr("No") }
        ]
    }

    SetCard {
        heading: qsTr("Nearby Share")
        tone: page.tone
        note: qsTr("Send files, links and text to a phone or another computer on the same network, and receive from them. It works with the free LocalSend app on iPhone, Android, Windows, Mac and Linux. While it is on, other devices on your network can see this computer's name. Nothing arrives until you press Accept.")

        SetRow {
            icon: "share"
            title: qsTr("Nearby Share")
            sub: !NearbyShare.enabled ? qsTr("Off · other devices cannot see this computer")
                 : NearbyShare.error !== "" ? NearbyShare.error
                 : !NearbyShare.ready ? qsTr("Starting…")
                 : qsTr("On · visible as %1").arg(NearbyShare.myName)
            SetSwitch {
                checked: NearbyShare.enabled
                tone: page.tone
                onToggled: function (v) { NearbyShare.setEnabled(v); }
            }
        }

        SetRow {
            visible: NearbyShare.ready && NearbyShare.pending !== null
            icon: "share"
            title: NearbyShare.pending ? qsTr("%1 wants to send you %2").arg(String(NearbyShare.pending.from.alias)).arg(NearbyShare.pending.kind === "text" ? qsTr("a message") : L.filesSummary(NearbyShare.pending.files)) : ""
            // where it came from, and that LocalSend can not prove the sender (Q-034c): every offer asks
            sub: !NearbyShare.pending ? "" : L.offerOrigin(NearbyShare.pending.from, NearbyShare.trustCtx) + " · "
                 + (NearbyShare.pending.kind === "text" ? String(NearbyShare.pending.text || "").slice(0, 120) : qsTr("It is saved to %1 once you accept").arg(NearbyShare.folder))
            Row {
                spacing: Theme.s3
                SetButton {
                    text: qsTr("Accept")
                    primary: true
                    tone: page.tone
                    onClicked: { var o = NearbyShare.pending; if (o) NearbyShare.accept(o.id); }
                }
                SetButton {
                    text: qsTr("Decline")
                    tone: page.tone
                    onClicked: { var o = NearbyShare.pending; if (o) NearbyShare.decline(o.id); }
                }
            }
        }

        SetRow {
            visible: NearbyShare.enabled
            icon: "edit"
            title: qsTr("Device name")
            sub: qsTr("What other devices see in their list · press Enter to apply")
            SetField {
                implicitWidth: 200
                text: NearbyShare.alias !== "" ? NearbyShare.alias : NearbyShare.myName
                placeholder: qsTr("this computer's name")
                maximumLength: 40
                onAccepted: { NearbyShare.setName(text); NearbyShare.restart(); }
            }
        }

        SetRow {
            visible: NearbyShare.enabled
            icon: "folder"
            title: qsTr("Save received files to")
            sub: NearbyShare.folder
            navigates: true
            onActivated: Quickshell.execDetached(["xdg-open", NearbyShare.folder])
        }

        SetRow {
            visible: NearbyShare.ready
            icon: "refresh"
            title: qsTr("Devices nearby")
            sub: NearbyShare.devices.length === 0 ? qsTr("None found yet · both devices need to be on the same network, with LocalSend open")
                 : qsTr("Tap a device to send it something")
            chip: String(NearbyShare.devices.length)
            chipTone: NearbyShare.devices.length > 0 ? "ok" : "dim"
            SetButton {
                text: qsTr("Look again")
                tone: page.tone
                onClicked: NearbyShare.scan()
            }
        }

        // a flood of devices is paged, never one endless list (the pager sits above the rows, always in view)
        SetRow {
            visible: NearbyShare.ready && page.devCount > page.devPageSize
            icon: "sitemap"
            title: qsTr("Devices %1–%2 of %3").arg(page.devPage * page.devPageSize + 1)
                   .arg(Math.min(page.devCount, (page.devPage + 1) * page.devPageSize)).arg(page.devCount)
            sub: qsTr("Page %1 of %2").arg(page.devPage + 1).arg(page.devPages)
            Row {
                spacing: Theme.s3
                SetButton {
                    text: qsTr("Previous")
                    tone: page.tone
                    enabled: page.devPage > 0
                    onClicked: page.devPage = Math.max(0, page.devPage - 1)
                }
                SetButton {
                    text: qsTr("Next")
                    tone: page.tone
                    enabled: page.devPage < page.devPages - 1
                    onClicked: page.devPage = Math.min(page.devPages - 1, page.devPage + 1)
                }
            }
        }

        Repeater {
            model: devModel
            delegate: ColumnLayout {
                id: drow
                required property string fp
                required property string name
                required property string sub
                required property string word
                required property string tone
                required property string kind
                required property bool http
                required property bool marked
                Layout.fillWidth: true
                spacing: Theme.s2
                SetRow {
                    icon: drow.kind === "mobile" ? "phone" : "screen"
                    title: drow.name
                    sub: drow.sub
                    chip: drow.word
                    chipTone: drow.tone
                    navigates: true
                    chevron: false
                    onActivated: page.openDev = page.openDev === drow.fp ? "" : drow.fp
                }
                // the actions exist only for the open device (they used to be built, hidden, for every row)
                Loader {
                    Layout.fillWidth: true
                    active: page.openDev === drow.fp
                    visible: active
                    sourceComponent: Component {
                        ColumnLayout {
                            spacing: Theme.s2
                            SetRow {
                                icon: "dl"
                                title: qsTr("Send a file…")
                                sub: qsTr("Choose it in the Files window")
                                navigates: !nbPicker.running
                                onActivated: { page.pickFor = drow.fp; nbPicker.running = true; }
                            }
                            SetRow {
                                icon: "copy"
                                title: qsTr("Send the clipboard")
                                sub: qsTr("A link or text you copied arrives as a message")
                                navigates: !clip.running
                                onActivated: { page.pickFor = drow.fp; clip.running = true; }
                            }
                            SetRow {
                                icon: "check"
                                title: qsTr("Mark as trusted")
                                // a plain-http device can not be marked (D4); one marked earlier can always be unmarked
                                sub: drow.http && !drow.marked
                                     ? qsTr("Not for an unencrypted device: it can't prove who it is, and a trusted device is never sent anything unencrypted.")
                                     : drow.http ? qsTr("Marked earlier, but this device only takes unencrypted transfers, so nothing is sent to it. Switch off to unmark.")
                                     : qsTr("A label on its offers, and never sent to unencrypted. Offers still ask: LocalSend can't prove who is sending.")
                                SetSwitch {
                                    checked: drow.marked
                                    enabled: drow.marked || !drow.http
                                    tone: page.tone
                                    onToggled: function (v) { NearbyShare.trust(drow.fp, v, drow.name); }
                                }
                            }
                        }
                    }
                }
            }
        }

        Repeater {
            model: NearbyShare.ready ? page.awayTrusted : []
            delegate: SetRow {
                id: arow
                required property var modelData
                icon: "check"
                title: String(arow.modelData.name)
                sub: qsTr("Marked trusted · not nearby now · switch off to unmark")
                SetSwitch {
                    checked: true
                    tone: page.tone
                    onToggled: function (v) { if (!v) NearbyShare.trust(arow.modelData.fp, false); }
                }
            }
        }

        SetRow {
            visible: NearbyShare.ready
            icon: "globe"
            title: qsTr("Connect by address")
            sub: qsTr("For networks where devices cannot find each other · for example 192.168.1.20")
            SetField {
                implicitWidth: 170
                text: page.addText
                placeholder: qsTr("192.168.1.20")
                onEdited: function (t) { page.addText = t; }
                onAccepted: { if (NearbyShare.addAddress(page.addText)) page.addText = ""; }
            }
        }

        SetIceFace {
            visible: NearbyShare.note !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: NearbyShare.note
        }
    }

    SetCard {
        heading: qsTr("Browse another computer")
        tone: page.tone
        note: qsTr("This opens a shared folder on another computer. It does not open anything on this one.")

        SetIceFace {
            compact: true
            icon: "folder"
            kicker: qsTr("BROWSING")
            reading: page.sharePackages["gvfs-smb"] ? qsTr("Installed") : qsTr("Missing")
            caption: page.shareTools.gio
                     ? qsTr("Network folders open in Files")
                     : qsTr("Browsing needs the gio tool, which is missing")
            detail: page.sharePackages["gvfs-wsdd"] && page.sharePackages["gvfs-dnssd"]
                    ? qsTr("Windows and local network discovery are installed")
                    : qsTr("Network discovery is not installed")
            selected: !!page.sharePackages["gvfs-smb"]
        }

        SetRow {
            icon: "sitemap"    // the machines on the network (it wore the globe, Time & language's glyph)
            title: qsTr("Network browser")
            sub: qsTr("Shows Windows, Mac and NAS shares that announce themselves")

            SetButton {
                text: qsTr("Open Network")
                tone: page.tone
                busy: shareAction.running
                onClicked: page.browseNetwork("network:///")
            }
        }

        SetRow {
            title: qsTr("Direct address")
            sub: qsTr("Type an address like smb://host/share or sftp://host/")

            SetField {
                width: 260
                implicitWidth: 260
                placeholder: "smb://host/share"
                text: page.browseUri
                onEdited: function (t) { page.browseUri = t; }
                onAccepted: if (page.browseUri !== "") page.browseNetwork(page.browseUri)
            }
        }

        SetRow {
            icon: "folder"
            title: qsTr("Open address")
            sub: page.browseUri !== "" ? page.browseUri : qsTr("Type an address above first")

            SetButton {
                visible: page.browseUri !== ""
                text: qsTr("Open")
                tone: page.tone
                busy: shareAction.running
                onClicked: page.browseNetwork(page.browseUri)
            }
        }
    }

    SetCard {
        heading: qsTr("Share from this computer")
        tone: page.tone
        note: qsTr("Sharing opens this computer to the network, so it is off by default and only shares one named folder after you type an exact confirmation.")

        SetIceFace {
            compact: true
            icon: "share"
            kicker: qsTr("SAMBA")
            reading: page.sharePackages.samba ? qsTr("Installed") : qsTr("Not installed")
            caption: qsTr("Sharing service")
            detail: page.sharePackages.samba
                    ? (!page.shareTools.smbd ? qsTr("Part of the system, but its service is not installed")
                       : page.servingActive ? qsTr("Running") : qsTr("Installed · sharing is off"))
                    : qsTr("Needs the samba package · browsing does not")
            selected: page.servingActive
        }

        // turning serving on: the typed confirmation, then the action (only while it is off and Samba is there)
        SetRow {
            visible: page.sharePackages.samba === true && !page.servingActive
            icon: "key"
            title: qsTr("Confirm turning sharing on")
            sub: qsTr("Type exactly: ENABLE FILE SHARING")

            SetField {
                width: 260
                implicitWidth: 260
                placeholder: "ENABLE FILE SHARING"
                text: page.enableConfirm
                onEdited: function (t) { page.enableConfirm = t; }
            }
        }
        SetRow {
            visible: page.sharePackages.samba === true && !page.servingActive
            icon: "power"
            title: qsTr("Turn on sharing")
            sub: page.enableConfirm === "ENABLE FILE SHARING"
                 ? qsTr("Starts Samba and opens its firewall port · no folder is shared until you add one")
                 : qsTr("Type the confirmation above first")

            SetButton {
                visible: page.enableConfirm === "ENABLE FILE SHARING" || shareAction.running
                text: qsTr("Turn on")
                danger: true
                confirmText: qsTr("Start Samba")
                tone: page.tone
                busy: shareAction.running
                onClicked: page.enableServing()
            }
        }

        SetRow {
            visible: page.shares.length === 0
            icon: "folder"
            title: qsTr("Shared folders")
            sub: page.servingActive ? qsTr("No folder is shared") : qsTr("Sharing is off")
        }

        Repeater {
            model: page.shares
            delegate: SetIceFace {
                required property var modelData
                compact: true
                icon: "folder"
                kicker: qsTr("SHARE")
                reading: String(modelData.name || "")
                caption: String(modelData.path || "")
                detail: qsTr("Shared read only")
                selected: true
            }
        }

        // sharing a folder: its name, its path, the typed confirmation, then the action
        SetRow {
            title: qsTr("Share name")
            sub: qsTr("Letters, numbers, dashes or underscores")
            available: page.servingPossible
            unavailableReason: qsTr("Turn on sharing first")

            SetField {
                width: 220
                implicitWidth: 220
                text: page.shareName
                onEdited: function (t) { page.shareName = t; }
            }
        }

        SetRow {
            icon: "folder"
            title: qsTr("Folder")
            sub: qsTr("Type the full path · never your whole home folder")
            available: page.servingPossible
            unavailableReason: qsTr("Turn on sharing first")

            SetField {
                width: 260
                implicitWidth: 260
                placeholder: "/home/you/Public"
                text: page.shareFolder
                onEdited: function (t) { page.shareFolder = t; }
            }
        }

        SetRow {
            icon: "key"
            title: qsTr("Confirm sharing this folder")
            sub: page.sharePhrase !== "" ? qsTr("Type exactly: %1").arg(page.sharePhrase)
                                         : qsTr("Fill in the share name and folder first")
            available: page.servingPossible

            SetField {
                visible: page.sharePhrase !== ""
                width: 260
                implicitWidth: 260
                text: page.shareConfirm
                onEdited: function (t) { page.shareConfirm = t; }
            }
        }

        SetRow {
            icon: "share"
            title: qsTr("Share folder")
            sub: page.sharePhrase !== "" && page.shareConfirm === page.sharePhrase
                 ? qsTr("Shares %1 read only as %2").arg(page.shareFolder).arg(page.shareName)
                 : qsTr("Type the confirmation above first")
            available: page.servingPossible

            SetButton {
                visible: (page.sharePhrase !== "" && page.shareConfirm === page.sharePhrase) || shareAction.running
                text: qsTr("Share")
                danger: true
                confirmText: qsTr("Share %1").arg(page.shareName)
                tone: page.tone
                busy: shareAction.running
                onClicked: page.serveFolder()
            }
        }

        SetIceFace {
            visible: page.shareNote !== ""
            compact: true
            icon: "note"       // the house note (the "i" disc draws its ink in an accent, off-family: P4)
            kicker: qsTr("NOTE")
            caption: page.shareNote
        }
    }

    // F-D3-04 (T-0049): Nearby Share's switch and device name are settings this page changes through
    // NearbyShare.setEnabled / setName, and the page had no Reset at all. Back to how it came: off (other
    // devices cannot see this computer) and the computer's own name. The devices marked as trusted are the
    // person's own list, not a setting, and stay.
    SetResetRow {
        what: qsTr("Nearby Share")
        keys: ["nearby_enabled", "nearby_name"]
        onCleared: NearbyShare.restart()       // a running service takes the name back at once
    }
}
