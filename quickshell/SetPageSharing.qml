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
    property var gvfs: ({})              // the browsing backends that are really on this disk: { smb, wsdd, dnssd }
    property var shares: []
    property bool servingPossible: false
    property bool servingActive: false
    property bool gvfsKnown: false       // the disk has answered: before that, an empty `gvfs` means nothing
    property bool statusFailed: false
    // T-0242: before the status helper has answered once, Off / Not set up / Not installed
    // are guesses, and the page wore them as facts while loading (audit row)
    property bool statusRead: false
    property bool sharesRead: true         // false: `net usershare info` failed, so the list of folders is not known
    property string actionNote: ""       // what the last action said, an error included: it stays until the next one
    // T-0122: the note `nyxus-share status` sends is written from the ISO's package list too, so it said "SMB browsing
    // backend is missing" under a tile that says Installed. It is not shown: this is worked out from the same readings
    // as the tiles (Samba's tile already says when its package is needed).
    readonly property string shareNote: page.actionNote !== "" ? page.actionNote
        : page.statusFailed ? qsTr("Could not read sharing status.")
        : page.gvfsKnown && !page.gvfs.smb ? qsTr("Opening Windows shares needs the gvfs-smb package") : ""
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
        gvfsRead.running = true;
    }

    Component.onCompleted: { shareStatus.running = true; page.syncDevices(); }

    // T-0122: "Missing" stood here on every installed machine, for the same reason as Samba below (`packaged`)
    Process {
        id: gvfsRead
        running: true
        command: ["sh", "-c", "for b in smb wsdd dnssd; do if [ -e /usr/lib/gvfsd-$b ]; then echo $b; fi; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                var g = {};
                String(this.text).split("\n").forEach(function (b) { if (b !== "") g[b] = true; });
                page.gvfs = g;
                page.gvfsKnown = true;
            }
        }
    }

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
        // T-0242: whether this run's stream was seen at all; a run that ends badly
        // without one must not leave the page wearing "Being read…" for ever
        property bool answered: false
        onStarted: shareStatus.answered = false
        onExited: function (code) {
            if (code !== 0 && !shareStatus.answered) {
                page.statusFailed = true;
                page.statusRead = false;
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                shareStatus.answered = true;
                try {
                    var j = JSON.parse(String(this.text || "{}"));
                    page.shareTools = j.tools || ({});
                    // T-0122: `packaged` is read from the ISO's package list, which an installed machine does not have, so a
                    // computer with Samba on it said "Not installed" and offered none of this. The programs themselves decide.
                    var pk = Object.assign({}, j.packaged || ({}));
                    pk.samba = !!(page.shareTools.smbd && page.shareTools.net);
                    page.sharePackages = pk;
                    page.servingPossible = !!j.servingPossible || pk.samba;
                    page.servingActive = !!j.servingActive && page.servingPossible;      // a server that is not installed cannot be on
                    page.shares = j.shares || [];
                    page.sharesRead = j.sharesRead !== false;        // (an older tool does not say: as before)
                    page.statusFailed = !j.tools;       // no answer at all (the tool is not there) reads as {}
                    page.statusRead = !page.statusFailed;
                } catch (e) {
                    page.statusFailed = true;
                    page.statusRead = false;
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
                    page.actionNote = j.note || "";
                } catch (e) {
                    page.actionNote = qsTr("Sharing action finished.");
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
    ownStage: true

    // ══ WHO CAN REACH THIS COMPUTER (T-0146): what the page opens on ═════════════════════════════
    // This computer on the left, in its own colour, and two wires out of it. The upper wire carries the folders it
    // serves to the network, each by name: lit while the file server runs, outlines while it does not. The lower wire
    // carries the devices Nearby Share can see right now, each as the kind of thing it says it is. Both are what the
    // page already holds (the share tool's answer, the Nearby Share list): the stage asks for nothing itself.
    readonly property string myName: NearbyShare.alias !== "" ? NearbyShare.alias : String(NearbyShare.myName || Sys.hostName || "")
    function deviceIcon(kind) {
        var k = String(kind || "").toLowerCase();
        return k === "mobile" ? "smartphone" : k === "desktop" ? "computer" : k === "laptop" ? "computer-laptop" : k === "server" || k === "headless" ? "network-server" : "";
    }
    component Wire: Item {
        id: wire
        property string name: ""
        property string says: ""                   // what stands on the wire when nothing hangs on it
        property bool live: false
        property var things: []                    // [{ name, icon, lit }]
        property int more: 0
        Layout.fillWidth: true
        implicitHeight: 20 + 36 + Theme.s2 + Theme.tCaption + Theme.s3
        Accessible.role: Accessible.StaticText
        Accessible.name: wire.name + ": " + (wire.things.length > 0 ? wire.things.map(function (t) { return t.name; }).join(", ") : wire.says)
        SetHero.Tag { x: 0; y: 0; text: wire.name; on: wire.live }
        SetHero.Rule { x: 0; y: 38; width: parent.width; half: true; strength: wire.live ? 0.6 : 0.24; ink: wire.live ? Theme.swaOkMi : Theme.swaPlumLit }
        Text {
            visible: wire.things.length === 0
            x: Theme.s6; y: 44
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: wire.says
            color: Theme.swHint
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
        }
        Row {
            x: Theme.s6; y: 20
            spacing: Theme.s4
            Repeater {
                model: wire.things
                delegate: Column {
                    id: thing
                    required property var modelData
                    spacing: Theme.s2
                    width: 104
                    SetHero.Mark { size: 36; glow: thing.modelData.lit ? 0.36 : 0; opacity: thing.modelData.lit ? 1 : 0.45; icon: String(thing.modelData.icon); name: String(thing.modelData.name); Accessible.ignored: true }
                    Text {
                        width: parent.width
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: String(thing.modelData.name)
                        color: thing.modelData.lit ? Theme.swText : Theme.swLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                    }
                }
            }
            SetHero.Tag { visible: wire.more > 0; y: 12; text: qsTr("and %1 more").arg(wire.more) }
        }
    }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("File sharing")
            readonly property int room: stage.wide ? 4 : 2
            tone: page.statusFailed ? "bad" : (page.servingActive && page.shares.length > 0) || (NearbyShare.ready && NearbyShare.devices.length > 0) ? "ok" : "dim"
            SetHero.Words {
                tone: stage.tone
                // what is wrong comes first: the share tool gave no answer.
                // T-0242 fault 19: before the first answer nothing here is a fact —
                // "Nothing is shared" and "needs the file server installed" were guesses.
                title: page.statusFailed ? qsTr("Sharing status cannot be read")
                     : !page.statusRead ? qsTr("Reading the sharing status…")
                     : page.servingPossible && !page.sharesRead ? qsTr("The list of shared folders could not be read")
                     : page.servingActive && page.shares.length === 0 ? qsTr("The file server is on, no folder is shared")
                     : page.servingActive ? (page.shares.length === 1 ? qsTr("Sharing 1 folder") : qsTr("Sharing %1 folders").arg(page.shares.length)) : qsTr("Nothing is shared")
                sub: page.statusFailed ? qsTr("The sharing tool gave no answer, so what is shared right now is not known. Nearby Share below still works.")
                   : !page.statusRead ? qsTr("One moment")
                   : page.servingPossible && !page.sharesRead ? (page.servingActive ? qsTr("The file server is on, but Samba did not say which folders it shares. Check again in a moment.")
                                                                                       : qsTr("Samba did not say which folders are shared. Check again in a moment."))
                   : page.servingActive && page.shares.length === 0 ? qsTr("No folder is shared yet. Share one below.")
                   : page.servingActive ? (page.shares.length === 1 ? qsTr("People on your network with the password can open it") : qsTr("People on your network with the password can open them"))
                   : page.servingPossible ? qsTr("This computer is private. Share a folder below when you want to.") : qsTr("Nearby Share works now; sharing folders needs the file server installed")
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s6
                // this computer
                Column {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: stage.wide ? 132 : 96
                    spacing: Theme.s3
                    SetHero.Mark { anchors.horizontalCenter: parent.horizontalCenter; size: 52; glow: stage.tone === "ok" ? 0.4 : 0.22; icon: "computer"; name: qsTr("This computer") }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: page.myName !== "" ? page.myName : qsTr("This computer")
                        color: Theme.swText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        elide: Text.ElideRight
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    Wire {
                        name: qsTr("Folders")
                        live: page.servingActive && page.statusRead
                        says: page.statusFailed ? qsTr("not known") : !page.statusRead ? qsTr("being read") : !page.servingPossible ? qsTr("not installed") : !page.sharesRead ? qsTr("could not be read") : page.shares.length === 0 ? qsTr("no folder is shared") : !page.servingActive ? qsTr("nobody can open them") : ""
                        things: page.shares.slice(0, stage.room).map(function (f) { return { name: String(f.name || ""), icon: "folder-remote", lit: page.servingActive && page.statusRead }; })
                        more: Math.max(0, page.shares.length - stage.room)
                    }
                    Wire {
                        name: qsTr("Nearby")
                        live: NearbyShare.ready && NearbyShare.devices.length > 0
                        says: !NearbyShare.ready ? qsTr("Nearby Share is off") : qsTr("no device in sight")
                        things: NearbyShare.ready ? NearbyShare.devices.slice(0, stage.room).map(function (d) { return { name: String(d.alias || ""), icon: page.deviceIcon(d.type), lit: true }; }) : []
                        more: NearbyShare.ready ? Math.max(0, NearbyShare.devices.length - stage.room) : 0
                    }
                }
            }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.s3
                SetHero.Pill { label: qsTr("Server"); value: !page.statusRead ? (page.statusFailed ? qsTr("Not known") : qsTr("…")) : page.servingActive ? qsTr("On") : page.servingPossible ? qsTr("Off") : qsTr("Missing"); tone: page.servingActive ? "ok" : ""; hollow: !page.servingActive; go: function () { page.reveal(serveCard); } }
                SetHero.Pill { label: qsTr("Folders"); value: !page.statusRead ? (page.statusFailed ? qsTr("not known") : qsTr("…")) : page.servingPossible && !page.sharesRead ? qsTr("could not be read") : page.shares.length === 0 ? qsTr("none shared") : page.shares.length + " \u00b7 " + (page.servingActive ? qsTr("open to your network") : qsTr("nobody can open them")); go: function () { page.reveal(serveCard); } }
                SetHero.Pill { label: qsTr("Nearby"); value: !NearbyShare.ready ? qsTr("Nearby Share is off") : NearbyShare.devices.length === 0 ? qsTr("no device in sight") : NearbyShare.devices.length + " \u00b7 " + qsTr("devices you can send to")
                               tone: NearbyShare.ready ? "ok" : ""; hollow: !NearbyShare.ready || NearbyShare.devices.length === 0; go: function () { page.reveal(nearbyCard); } }
                SetHero.Pill { visible: page.gvfsKnown && !page.gvfs.smb; label: qsTr("Windows shares"); value: qsTr("needs the gvfs-smb package"); tone: "warn"; go: function () { page.reveal(browseCard); } }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        // "File sharing", not "Sharing": the section label, this row and the service row below
        // all read "Sharing" three times over
        label: qsTr("File sharing")
        icon: "share"
        status: page.statusFailed ? qsTr("Not known") : !page.statusRead ? qsTr("Reading") : page.servingActive ? qsTr("Sharing") : (page.servingPossible ? qsTr("Off") : qsTr("Not set up"))
        level: page.servingActive ? 0 : -1
        readouts: [
            { label: qsTr("Folders"), value: !page.statusRead ? (page.statusFailed ? qsTr("Not known") : "…") : !page.sharesRead ? qsTr("Not read") : String(page.shares.length) },
            { label: qsTr("Sharing"), value: !page.statusRead ? "" : page.servingActive ? qsTr("On") : qsTr("Off"), note: page.statusFailed ? qsTr("could not be read") : !page.statusRead ? qsTr("being read") : "", level: page.servingActive ? 1 : 0 },
            { label: qsTr("Available"), value: !page.statusRead ? (page.statusFailed ? qsTr("Not known") : "…") : page.servingPossible ? qsTr("Yes") : qsTr("No") }
        ]
    }

    SetCard {
        id: nearbyCard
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
        id: browseCard
        heading: qsTr("Browse another computer")
        tone: page.tone
        note: qsTr("This opens a shared folder on another computer. It does not open anything on this one.")

        SetIceFace {
            compact: true
            icon: "folder"
            kicker: qsTr("BROWSING")
            // T-0242 fault 19: "Missing" before the disk answered, and "needs the gio tool,
            // which is missing" from a status helper that never answered, were guesses
            reading: !page.gvfsKnown ? qsTr("Being read…") : page.gvfs.smb ? qsTr("Installed") : qsTr("Missing")
            caption: page.statusFailed ? qsTr("Could not be read just now")
                     : !page.statusRead ? qsTr("Being read…")
                     : page.shareTools.gio
                     ? qsTr("Network folders open in Files")
                     : qsTr("Browsing needs the gio tool, which is missing")
            detail: !page.gvfsKnown ? ""
                    : page.gvfs.wsdd && page.gvfs.dnssd
                    ? qsTr("Windows and local network discovery are installed")
                    : qsTr("Network discovery is not installed")
            selected: page.gvfsKnown && !!page.gvfs.smb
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
        id: serveCard
        heading: qsTr("Share from this computer")
        tone: page.tone
        note: qsTr("Sharing opens this computer to the network, so it is off by default and only shares one named folder after you type an exact confirmation.")

        SetIceFace {
            compact: true
            icon: "share"
            kicker: qsTr("SAMBA")
            reading: !page.statusRead ? (page.statusFailed ? qsTr("Not known") : qsTr("Being read…")) : page.sharePackages.samba ? qsTr("Installed") : qsTr("Not installed")
            caption: qsTr("Sharing service")
            // T-0242 fault 19: "Needs the samba package" unread, and "Running" after garbage,
            // were worn as facts beside "Not known"
            detail: page.statusFailed ? qsTr("Could not be read just now")
                    : !page.statusRead ? qsTr("Being read…")
                    : page.sharePackages.samba
                    ? (!page.shareTools.smbd ? qsTr("Part of the system, but its service is not installed")
                       : page.servingActive ? qsTr("Running") : qsTr("Installed · sharing is off"))
                    : qsTr("Needs the samba package · browsing does not")
            selected: page.servingActive && page.statusRead
        }

        // turning serving on: the typed confirmation, then the action (only while it is off and
        // Samba is there — and only while the status helper's answer is current, T-0242)
        SetRow {
            visible: page.statusRead && page.sharePackages.samba === true && !page.servingActive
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
            visible: page.statusRead && page.sharePackages.samba === true && !page.servingActive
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
            // T-0242 fault 19: "Sharing is off" is a fact only once the status answered
            sub: page.statusFailed ? qsTr("Could not be read just now")
                 : !page.statusRead ? qsTr("Being read…")
                 : page.servingActive ? qsTr("No folder is shared") : qsTr("Sharing is off")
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
                // the stale share stays listed, said as old, while the status cannot be read
                detail: page.statusRead ? qsTr("Shared read only") : qsTr("From the last good read · could not be re-read just now")
                selected: page.statusRead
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
