// PhoneFilesSheet.qml — the phone sheet of Settings ▸ Phone, with two sides:
//   Organize photos  (T-0055) what is new on an iPhone, an Android phone, a camera or a card, and one button that copies it
//                    into dated folders. Everything is done by `nyxus-phone-organizer`; this file only asks and shows.
//   Browse files     (phone-hub-1211, mockup frame 7A) an iPhone's files over AFC, Finder's device view, read-only.
// Both copy OUT only: nothing on the phone is deleted, renamed or moved, and a copy never overwrites a file.
//
// A scan is a child of this sheet and ends with it. An import or an undo runs on its own (execDetached, `--job`): the sheet
// is dropped when it is closed, and the work must not stop with it. The organizer keeps its latest step in
// $XDG_RUNTIME_DIR/nyxus-phone-organizer/job.json; a sheet that opens while one runs picks it up from there.
// Keyboard while browsing: arrows move, Enter opens a folder, Backspace goes up, Ctrl+A selects all. Esc closes.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

PhoneSheet {
    id: fs
    property string udid: ""
    property var picked: ({})              // name -> true
    property int cursor: 0
    property string filter: ""
    readonly property var entries: PhoneHub.lsEntries.filter(function (e) { return fs.filter === "" || e.name.toLowerCase().indexOf(fs.filter.toLowerCase()) >= 0; })
    readonly property var pickedList: Object.keys(fs.picked).filter(function (k) { return fs.picked[k]; })
    readonly property real pickedBytes: {
        var n = 0, e = PhoneHub.lsEntries;
        for (var i = 0; i < e.length; i++) if (fs.picked[e[i].name] && e[i].size > 0) n += e[i].size;
        return n;
    }
    readonly property var crumbs: PhoneHub.lsPath.split("/").filter(function (x) { return x !== ""; })
    property string mode: "organize"       // "organize" | "browse"
    readonly property bool organizing: fs.mode === "organize"
    readonly property bool canBrowse: fs.udid !== "" && PhoneHub.kindOf(fs.udid) === "ios"      // AFC is an iPhone's
    // as tall as the window lets it be: the head, the switch and the foot (the buttons) stay in sight in a small one
    readonly property int bodyH: Math.max(372, Math.min(470, fs.height - (fs.canBrowse ? 292 : 244)))
    cardW: 1060
    glyph: fs.organizing ? "img" : "folder"
    title: fs.organizing ? qsTr("Phone Organizer") : PhoneHub.nameOf(fs.udid)
    sub: fs.organizing ? qsTr("Photos and videos from your phone into dated folders · copies only, nothing on the phone changes")
                       : qsTr("The phone's files over the cable (AFC) · copy out only")
    onShownChanged: if (shown) { fs.picked = ({}); fs.filter = ""; if (fs.organizing) org.open(); else PhoneHub.list(fs.udid, "/DCIM"); }
    function setMode(m) {
        if (m === fs.mode) return;
        fs.mode = m;
        if (m === "browse") { fs.picked = ({}); fs.filter = ""; PhoneHub.list(fs.udid, "/DCIM"); }
        else org.open();
        Qt.callLater(function () { fs.forceActiveFocus(); });
    }
    Keys.onEscapePressed: function (ev) { fs.closeRequested(); ev.accepted = true; }
    function go(path) { fs.picked = ({}); fs.cursor = 0; PhoneHub.list(fs.udid, path); }
    function up() { var c = fs.crumbs.slice(0, -1); fs.go("/" + c.join("/")); }
    function openAt(i) {
        var e = fs.entries[i];
        if (!e) return;
        if (e.dir) fs.go((PhoneHub.lsPath === "/" ? "" : PhoneHub.lsPath) + "/" + e.name);
        else fs.toggle(e.name, false);
    }
    function toggle(name, add) {
        var m = add ? fs.picked : ({});
        if (add && m[name]) delete m[name]; else m[name] = true;
        fs.picked = Object.assign({}, m);
    }
    function copyTo(dir) {
        var base = PhoneHub.lsPath === "/" ? "" : PhoneHub.lsPath;
        PhoneHub.pull(fs.udid, fs.pickedList.map(function (n) { return base + "/" + n; }), dir);
    }
    Keys.onPressed: function (ev) {
        if (fs.organizing) return;
        var cols = Math.max(1, Math.floor(grid.width / grid.cellWidth));
        if (ev.key === Qt.Key_Right) fs.cursor = Math.min(fs.entries.length - 1, fs.cursor + 1);
        else if (ev.key === Qt.Key_Left) fs.cursor = Math.max(0, fs.cursor - 1);
        else if (ev.key === Qt.Key_Down) fs.cursor = Math.min(fs.entries.length - 1, fs.cursor + cols);
        else if (ev.key === Qt.Key_Up) fs.cursor = Math.max(0, fs.cursor - cols);
        else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) fs.openAt(fs.cursor);
        else if (ev.key === Qt.Key_Space && fs.entries[fs.cursor] && !fs.entries[fs.cursor].dir) fs.toggle(fs.entries[fs.cursor].name, true);
        else if (ev.key === Qt.Key_Backspace) fs.up();
        else if (ev.key === Qt.Key_A && (ev.modifiers & Qt.ControlModifier)) {
            var m = {};
            for (var i = 0; i < fs.entries.length; i++) if (!fs.entries[i].dir) m[fs.entries[i].name] = true;
            fs.picked = m;
        } else return;
        grid.positionViewAtIndex(fs.cursor, GridView.Contain);
        ev.accepted = true;
    }

    // ══ the organizer: what it knows, and the four things it asks nyxus-phone-organizer for ══════════════════════════
    QtObject {
        id: org
        readonly property string tool: Quickshell.env("NYXUS_PHONE_ORG") || "nyxus-phone-organizer"
        readonly property string jobPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000") + "/nyxus-phone-organizer/job.json"
        property var devices: []
        property bool loaded: false            // the first `devices` answer is in
        property bool missing: false           // the organizer is not installed
        property string pick: ""               // the device chosen here, "" = the sheet's phone, else the first one
        property string folder: ""             // a folder chosen instead of a device
        property string defaultDest: PhoneHub.home + "/Pictures/Phone Imports"
        readonly property string dest: SettingsStore.stringValue("phone_organizer_dest", "") || org.defaultDest
        readonly property var device: {
            var d = org.devices, want = org.pick !== "" ? org.pick : fs.udid;
            if (org.folder !== "") return null;
            for (var i = 0; i < d.length; i++) if (d[i].id === want) return d[i];
            return d.length > 0 ? d[0] : null;
        }
        readonly property bool ready: org.folder !== "" || (org.device !== null && org.device.state === "ready")
        // what a scan depends on: when this changes, what is on screen is about something else
        readonly property string key: org.ready ? (org.folder !== "" ? "dir:" + org.folder : org.device.id) + "\n" + org.dest : ""
        // "" | scan | plan | copy | done | undo | undone | stopped | error
        property string phase: ""
        property var step: ({})                // the latest progress line
        property var plan: null                // what the scan found
        property var result: null              // what the import or the undo did
        property string errorCode: ""
        property string errorNote: ""
        property string token: ""              // the job this sheet follows
        property var last: null                // the newest import into this destination that can be undone
        readonly property bool working: org.phase === "copy" || org.phase === "undo"
        readonly property bool busy: org.working || org.phase === "scan"
        readonly property int fresh: org.plan ? Number(org.plan.new || 0) : 0

        function open() { org.look = true; devProc.running = true; jobProc.running = true; org.loadHistory(); }
        property bool look: false              // a scan is owed as soon as it is known what is connected
        onKeyChanged: if (!org.working) { org.look = org.key !== ""; org.clear(); org.loadHistory(); org.maybeScan(); }
        function clear() { scanProc.again = false; scanProc.running = false; org.phase = ""; org.plan = null; org.result = null; org.step = ({}); org.errorCode = ""; org.errorNote = ""; }
        function maybeScan() { if (org.look && org.loaded && org.key !== "" && !org.working && !jobProc.running && fs.organizing && fs.shown) org.scan(); }
        function from() { return org.folder !== "" ? ["--source", org.folder] : ["--device", String(org.device.id)]; }
        function scan() {
            if (!org.ready || org.working) return;
            org.look = false;
            org.clear();
            org.phase = "scan";
            scanProc.command = [org.tool, "scan", "--json-progress", "--dest", org.dest].concat(org.from());
            if (scanProc.running) scanProc.again = true; else scanProc.running = true;
        }
        function stop() {
            if (org.phase === "scan") { org.clear(); org.phase = "stopped"; }
            else if (org.working) Quickshell.execDetached([org.tool, "stop"]);
        }
        function start(phase, args) {
            org.clear();
            org.token = String(Date.now());
            org.phase = phase;
            org.startedAt = Date.now();
            Quickshell.execDetached([org.tool].concat(args, ["--job", org.token]));
        }
        property real startedAt: 0
        function importNew() { if (org.ready && !org.busy && org.fresh > 0) org.start("copy", ["import", "--apply", "--dest", org.dest].concat(org.from())); }
        function undoLast() { if (org.last && !org.busy) org.start("undo", ["undo", String(org.last.manifest)]); }
        function loadHistory() { if (historyProc.running) historyProc.again = true; else historyProc.running = true; }
        function setDest(path) { if (path === org.defaultDest) SettingsStore.clearValue("phone_organizer_dest"); else SettingsStore.setValue("phone_organizer_dest", path); }

        function parse(text) {
            var v = null;
            try { v = JSON.parse(String(text)); } catch (e) { v = null; }
            return v && typeof v === "object" ? v : null;
        }
        function fail(v) { org.errorCode = String(v.error || ""); org.errorNote = String(v.message || ""); org.phase = v.phase === "stopped" ? "stopped" : "error"; }
        function takeScan(v) {
            if (!v || org.phase !== "scan") return;
            if (v.phase === "planned") { org.plan = v; org.phase = "plan"; }
            else if (v.phase === "error" || v.phase === "stopped") org.fail(v);
            else org.step = v;
        }
        // one state of job.json: ours (the token), or one that still runs when the sheet opens
        function takeJob(v) {
            if (!v || !v.token) return;
            if (String(v.token) !== org.token) {
                if (!v.running || org.working) return;
                org.clear();
                org.token = String(v.token);
                org.phase = v.job === "undo" ? "undo" : "copy";
            }
            if (!org.working) return;
            if (v.running) { org.step = v; return; }
            if (v.phase === "done" || v.phase === "undone" || v.manifest) {
                org.result = v;
                org.errorNote = String(v.message || "");
                org.phase = v.phase === "failed" ? "error" : String(v.phase);
            } else org.fail(v);
            org.loadHistory();
        }
        function errorText() {
            var c = org.errorCode;
            if (c === "locked") return qsTr("The phone is locked. Unlock it, then look again.");
            if (c === "untrusted") return qsTr("Unlock the iPhone and tap Trust when it asks about this computer, then look again.");
            if (c === "charge-only") return qsTr("The phone is only charging. Open its USB notification and choose File transfer.");
            if (c === "no-media") return qsTr("No camera folder is visible. Unlock the phone, choose File transfer, then look again.");
            if (c === "device-gone") return qsTr("The phone went away while it was being read. Plug it in again. What was copied is kept.");
            if (c === "no-device") return qsTr("The phone is not connected any more.");
            if (c === "no-space") return qsTr("There isn't enough room in that folder. Pick another one, or free some space.");
            if (c === "no-drive") return qsTr("The drive with that folder isn't connected or isn't unlocked. Nothing was copied.");
            if (c === "busy") return qsTr("Another import into this folder is running.");
            return org.errorNote !== "" ? org.errorNote : qsTr("That didn't work.");
        }
        function kindName(d) { return d.kind === "iphone" ? qsTr("iPhone") : d.kind === "android" ? qsTr("Android") : qsTr("Camera"); }
        function stateText(d) {
            if (d.state === "locked") return qsTr("Locked. Unlock the phone.");
            if (d.state === "untrusted") return qsTr("Unlock it and tap Trust on the phone.");
            if (d.state === "charge-only") return qsTr("Charging only. On the phone, choose File transfer.");
            if (d.state !== "ready") return String(d.message || "");
            var t = [qsTr("Connected")];
            if (d.battery !== null && d.battery !== undefined) t.push(d.charging ? qsTr("%1%, charging").arg(d.battery) : qsTr("%1%").arg(d.battery));
            return t.join(" · ");
        }
        function files(n) { return Number(n) === 1 ? qsTr("1 file") : qsTr("%1 files").arg(PhoneHub.count(n)); }
        // the numbers behind the tiles and the year bars: the plan, or an import that did all of it
        readonly property var shown: org.phase === "plan" ? org.plan
                                     : org.phase === "done" && org.result.failed === 0 && org.result.imported > 0 ? org.result : null
        function shortPath(p) { return PhoneHub.home !== "" && String(p).indexOf(PhoneHub.home + "/") === 0 ? "~" + String(p).substring(PhoneHub.home.length) : String(p); }
    }
    Process {
        id: devProc
        command: [org.tool, "devices", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = org.parse(this.text);
                if (!v || !v.ok) return;
                if (v.default_dest) org.defaultDest = String(v.default_dest);
                // the same answer again must not rebuild the cards or start a new scan
                if (JSON.stringify(v.devices) !== JSON.stringify(org.devices)) org.devices = v.devices;
                org.missing = false;
                org.loaded = true;
                org.maybeScan();
            }
        }
        onRunningChanged: if (!devProc.running) missCheck.restart()
    }
    Timer { id: missCheck; interval: 400; onTriggered: if (!org.loaded) org.missing = true }
    Process {
        id: scanProc
        property bool again: false
        stdout: SplitParser { splitMarker: "\n"; onRead: function (line) { if (!scanProc.again) org.takeScan(org.parse(line)); } }
        onRunningChanged: {
            if (scanProc.running) return;
            if (scanProc.again) { scanProc.again = false; Qt.callLater(function () { scanProc.running = true; }); }
            else scanEnd.restart();
        }
    }
    // the scan ended and said nothing at all: say so instead of turning for ever
    Timer { id: scanEnd; interval: 600; onTriggered: if (org.phase === "scan" && !scanProc.running) org.fail({ phase: "error" }) }
    Process {
        id: jobProc                                // asks with a live check of the process, which the file alone can't give
        command: [org.tool, "job", "--json"]
        stdout: StdioCollector { onStreamFinished: { org.takeJob(org.parse(this.text)); Qt.callLater(org.maybeScan); } }
    }
    FileView {
        id: jobFile
        path: org.working ? org.jobPath : ""
        watchChanges: true
        printErrors: false
        onFileChanged: jobFile.reload()
        onLoaded: org.takeJob(org.parse(jobFile.text()))
    }
    Timer {
        // the safety net under the file watch, and how a job that died is noticed
        interval: 2000; repeat: true; running: fs.shown && org.working
        onTriggered: {
            if (!jobProc.running) jobProc.running = true;
            if (org.step.phase === undefined && Date.now() - org.startedAt > 20000) org.fail({ phase: "error" });
        }
    }
    Timer { interval: 4000; repeat: true; running: fs.shown && fs.organizing && !org.busy; onTriggered: devProc.running = true }
    Process {
        id: historyProc
        property bool again: false
        command: [org.tool, "history", "--json", "--dest", org.dest]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = org.parse(this.text), l = (v && v.imports) || [];
                org.last = l.filter(function (x) { return !x.undone && x.files > 0; })[0] || null;
            }
        }
        onRunningChanged: if (!historyProc.running && historyProc.again) { historyProc.again = false; Qt.callLater(function () { historyProc.running = true; }); }
    }

    AppSeg {
        visible: fs.canBrowse
        options: [{ value: "organize", label: qsTr("Organize photos") }, { value: "browse", label: qsTr("Browse files") }]
        value: fs.mode
        onSelected: function (v) { fs.setMode(v); }
    }

    // ══ ORGANIZE ═════════════════════════════════════════════════════════════════════════════════════════════════
    RowLayout {
        visible: fs.organizing
        Layout.fillWidth: true
        Layout.preferredHeight: fs.bodyH
        spacing: Theme.s6
        // ── from where, and to where ──
        ColumnLayout {
            Layout.preferredWidth: 264
            Layout.maximumWidth: 264
            Layout.fillWidth: false
            Layout.fillHeight: true
            spacing: Theme.s3
            PhoneLabel { text: qsTr("From") }
            Repeater {
                model: org.devices.slice(0, 3)
                delegate: PhoneTile {
                    id: dc
                    required property var modelData
                    readonly property bool on: org.device !== null && org.device.id === dc.modelData.id
                    Layout.fillWidth: true
                    Layout.preferredHeight: 88
                    radius: Theme.r1
                    lit: dc.on
                    hot: dh.hovered && !org.busy
                    PhoneRaised {
                        x: Theme.s5; y: Theme.s5; width: 36; height: 36; radius: Theme.r1
                        NyxIcon { anchors.centerIn: parent; name: dc.modelData.kind === "camera" ? "cam" : "phone"; size: 18; color: dc.on ? Theme.phLight : Theme.phT2 }
                    }
                    PhoneLabel { x: Theme.s5 + 48; y: Theme.s5 - 2; text: org.kindName(dc.modelData) }
                    PhoneT { x: Theme.s5 + 48; y: Theme.s5 + 14; width: dc.width - x - Theme.s6; px: 14; tone: 1; elide: Text.ElideRight; text: String(dc.modelData.name) }
                    PhoneT { x: Theme.s5 + 48; y: Theme.s5 + 33; width: dc.width - x - Theme.s5; px: 10; tone: 3; elide: Text.ElideRight
                          text: [dc.modelData.model, dc.modelData.os_version].filter(function (t) { return !!t; }).join(" · ") }
                    Row {
                        x: Theme.s5 + 48; y: dc.height - Theme.s5 - 14
                        spacing: Theme.s3
                        PhoneLamp { anchors.verticalCenter: parent.verticalCenter; quiet: dc.modelData.state === "ready" ? 0 : 2; scale: 0.8 }
                        PhoneT { width: Math.min(implicitWidth, dc.width - Theme.s5 * 2 - 66); px: 11; tone: 2; elide: Text.ElideRight; text: org.stateText(dc.modelData) }
                    }
                    HoverHandler { id: dh; cursorShape: Qt.PointingHandCursor }
                    TapHandler { enabled: !org.busy; onTapped: { org.folder = ""; org.pick = String(dc.modelData.id); } }
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: dc.on
                    Accessible.name: org.kindName(dc.modelData) + ", " + dc.modelData.name + ", " + org.stateText(dc.modelData)
                }
            }
            PhoneT {
                visible: org.devices.length > 3
                Layout.fillWidth: true; px: 11; tone: 3; wrapMode: Text.WordWrap
                text: qsTr("%1 more connected. Unplug one to see it.").arg(org.devices.length - 3)
            }
            PhoneTile {
                visible: org.folder !== ""
                Layout.fillWidth: true
                Layout.preferredHeight: 52
                radius: Theme.r1
                lit: true
                NyxIcon { x: Theme.s5; anchors.verticalCenter: parent.verticalCenter; name: "folder"; size: 16; color: Theme.phLight }
                PhoneT { x: Theme.s5 + 28; anchors.verticalCenter: parent.verticalCenter; width: parent.width - x - Theme.s7; px: 12; tone: 1; elide: Text.ElideMiddle; text: org.shortPath(org.folder) }
            }
            SetButton {
                enabled: !org.busy
                text: org.folder !== "" ? qsTr("Use a phone instead") : qsTr("From a folder…")
                icon: org.folder !== "" ? "phone" : "folder"
                ghost: true; small: true
                tip: qsTr("A camera card, a mounted phone, or any folder with photos")
                onClicked: if (org.folder !== "") org.folder = ""; else pick.go("source")
            }
            PhoneLabel { text: qsTr("Into"); Layout.topMargin: Theme.s5 }
            PhoneWell {
                Layout.fillWidth: true
                Layout.preferredHeight: 60
                radius: Theme.r1
                PhoneT { anchors.fill: parent; anchors.margins: Theme.s4; px: 11; tone: 1; mono: true; wrapMode: Text.WrapAnywhere; maximumLineCount: 3; elide: Text.ElideRight
                      verticalAlignment: Text.AlignVCenter; text: org.shortPath(org.dest) }
            }
            RowLayout {
                spacing: Theme.s3
                SetButton { enabled: !org.busy; text: qsTr("Change…"); icon: "folder"; small: true; onClicked: pick.go("dest") }
                SetButton { visible: org.dest !== org.defaultDest; enabled: !org.busy; text: qsTr("Default"); ghost: true; small: true; onClicked: org.setDest(org.defaultDest) }
            }
            PhoneT { Layout.fillWidth: true; px: 10; tone: 3; mono: true; wrapMode: Text.WordWrap; text: qsTr("Year / Year-Month / Photos, Videos or Screenshots") }
            Item { Layout.fillHeight: true }
            PhoneT {
                visible: org.last !== null && !org.busy
                Layout.fillWidth: true; px: 11; tone: 2; wrapMode: Text.WordWrap
                text: org.last ? qsTr("Last import: %1, %2").arg(org.files(org.last.files)).arg(PhoneHub.when(org.last.made)) : ""
            }
        }

        // ── what is there, what is happening ──
        PhoneWell {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Theme.r2

            // nothing plugged in, or the phone wants something first
            ColumnLayout {
                visible: !org.busy && org.phase === "" && !org.ready
                anchors.centerIn: parent
                width: Math.min(parent.width - 2 * Theme.s8, 440)
                spacing: Theme.s5
                NyxIcon { Layout.alignment: Qt.AlignHCenter; name: "phone"; size: 44; color: Theme.phT2 }
                PhoneT {
                    Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; px: 17; tone: 1; wrapMode: Text.WordWrap
                    text: org.missing ? qsTr("The phone organizer isn't installed") : !org.loaded ? qsTr("Looking for phones…")
                          : org.device ? org.stateText(org.device) : qsTr("Plug in an iPhone or Android phone with a USB cable")
                }
                Repeater {
                    model: org.missing ? [qsTr("Update Nyxus, then open this again.")] : !org.loaded ? []
                           : [qsTr("iPhone: unlock it, then tap Trust when it asks about this computer."),
                              qsTr("Android: unlock it, open the USB notification and choose File transfer."),
                              qsTr("Camera or card: plug it in, or use From a folder.")]
                    delegate: PhoneT { required property var modelData; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; px: 12; tone: 2; wrapMode: Text.WordWrap; text: modelData }
                }
            }

            // looking, copying, taking back
            ColumnLayout {
                visible: org.busy
                anchors.fill: parent; anchors.margins: Theme.s6
                spacing: Theme.s5
                Item { Layout.fillHeight: true }
                RowLayout {
                    spacing: Theme.s4
                    PhoneLamp {}
                    PhoneT { px: 17; tone: 1
                          text: org.phase === "scan" ? qsTr("Looking for what's new") : org.phase === "undo" ? qsTr("Taking the last import back")
                                : org.step.phase === "copy" ? qsTr("Copying") : qsTr("Getting ready to copy") }
                }
                RowLayout {
                    Layout.fillWidth: true
                    PhoneDigits { text: PhoneHub.count(org.step.done || 0); pixelSize: Theme.tDisplay; lineHeight: Theme.tDisplay + Theme.s4 }
                    PhoneT { Layout.alignment: Qt.AlignBottom; Layout.bottomMargin: Theme.s3; px: 13; tone: 2
                          text: Number(org.step.total || 0) > 0 ? qsTr("of %1 files").arg(PhoneHub.count(org.step.total)) : qsTr("files") }
                    Item { Layout.fillWidth: true }
                    PhoneT { visible: org.phase === "copy" && Number(org.step.bytes_total || 0) > 0; Layout.alignment: Qt.AlignBottom; Layout.bottomMargin: Theme.s3; px: 13; tone: 2; mono: true
                          text: qsTr("%1 of %2").arg(PhoneHub.human(org.step.bytes_copied || 0)).arg(PhoneHub.human(org.step.bytes_total || 0)) }
                }
                PhoneGroove {
                    Layout.fillWidth: true
                    // bytes while copying: one long video is not one small photo
                    value: Number(org.step.bytes_total || 0) > 0 ? Math.min(1, org.step.bytes_copied / org.step.bytes_total)
                           : Number(org.step.total || 0) > 0 ? Math.min(1, org.step.done / org.step.total) : 0
                }
                PhoneT { Layout.fillWidth: true; px: 11; tone: 2; mono: true; elide: Text.ElideMiddle; text: String(org.step.current_file || " ") }
                PhoneT { visible: org.phase === "copy"; Layout.fillWidth: true; px: 11; tone: 3; wrapMode: Text.WordWrap
                      text: qsTr("%1 duplicates skipped").arg(PhoneHub.count(org.step.skipped_dupes || 0))
                            + (Number(org.step.failed || 0) > 0 ? " · " + qsTr("%1 couldn't be read").arg(PhoneHub.count(org.step.failed)) : "") }
                Item { Layout.fillHeight: true }
                PhoneT { Layout.fillWidth: true; px: 11; tone: 3; wrapMode: Text.WordWrap
                      text: org.phase === "scan" ? qsTr("This only looks. Nothing is copied until you press Import.")
                            : org.phase === "copy" ? qsTr("Every copy is checked after it's written. You can close this window; the import carries on. Keep the phone plugged in.")
                            : qsTr("Files you changed since the import stay where they are.") }
            }

            // the preview, and the result
            ColumnLayout {
                visible: org.phase === "plan" || org.phase === "done" || org.phase === "undone" || org.phase === "stopped" || org.phase === "error"
                anchors.fill: parent; anchors.margins: Theme.s6
                spacing: Theme.s5
                PhoneT {
                    Layout.fillWidth: true; px: 17; tone: 1; wrapMode: Text.WordWrap
                    text: org.phase === "plan" ? (org.fresh > 0 ? (org.fresh === 1 ? qsTr("1 new file to import") : qsTr("%1 new files to import").arg(PhoneHub.count(org.fresh)))
                                                  : Number(org.plan.found || 0) > 0 ? qsTr("Everything is already here") : qsTr("No photos or videos found"))
                          : org.phase === "done" ? qsTr("%1 imported").arg(org.files(org.result.imported))
                          : org.phase === "undone" ? qsTr("%1 taken back").arg(org.files(org.result.undone))
                          : org.phase === "stopped" ? qsTr("Stopped") : qsTr("That didn't finish")
                }
                SetBanner { visible: org.phase === "error"; kind: "error"; text: org.phase === "error" ? org.errorText() : "" }
                SetBanner {
                    visible: org.phase === "plan" && !org.plan.enough_space
                    text: org.phase === "plan" ? qsTr("Not enough room: %1 to copy, %2 free. Pick another folder.").arg(PhoneHub.human(org.plan.bytes_new)).arg(PhoneHub.human(org.plan.free_bytes)) : ""
                }
                RowLayout {
                    visible: org.shown !== null
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    Repeater {
                        model: org.shown === null ? [] : [
                            { t: org.phase === "plan" ? qsTr("New photos") : qsTr("Photos"), g: "img", v: PhoneHub.count(org.shown.counts.photos),
                              n: org.shown.counts.live_photos > 0 ? qsTr("%1 Live Photos").arg(PhoneHub.count(org.shown.counts.live_photos)) : "" },
                            { t: org.phase === "plan" ? qsTr("New videos") : qsTr("Videos"), g: "play", v: PhoneHub.count(org.shown.counts.videos), n: "" },
                            { t: qsTr("Screenshots"), g: "display", v: PhoneHub.count(org.shown.counts.screenshots), n: "" },
                            { t: qsTr("Duplicates"), g: "layers", v: PhoneHub.count(org.shown.duplicates), n: qsTr("skipped") },
                            { t: qsTr("Size"), g: "disk", v: PhoneHub.human(org.shown.bytes_new), n: org.phase === "plan" ? qsTr("%1 free").arg(PhoneHub.human(org.shown.free_bytes)) : qsTr("copied") }]
                        delegate: PhoneTile {
                            id: ct
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.preferredHeight: 92
                            radius: Theme.r1
                            tight: true
                            RowLayout {
                                x: Theme.s4; y: Theme.s4; width: ct.width - 2 * Theme.s4
                                PhoneLabel { Layout.fillWidth: true; font.letterSpacing: 0.8; elide: Text.ElideRight; text: ct.modelData.t }
                                NyxIcon { name: ct.modelData.g; size: 12; color: Theme.phT2 }
                            }
                            PhoneDigits { x: Theme.s4; y: Theme.s4 + 22; text: ct.modelData.v; pixelSize: ct.modelData.v.length > 6 ? 18 : 24; lineHeight: 30 }
                            PhoneT { x: Theme.s4; y: Theme.s4 + 56; width: ct.width - 2 * Theme.s4; px: 10; tone: 2; elide: Text.ElideRight; text: ct.modelData.n }
                            Accessible.role: Accessible.StaticText
                            Accessible.name: ct.modelData.t + ": " + ct.modelData.v + (ct.modelData.n !== "" ? ", " + ct.modelData.n : "")
                        }
                    }
                }
                // by year
                Row {
                    id: yearRow
                    readonly property var years: org.shown !== null ? org.shown.years : ({})
                    readonly property var names: Object.keys(yearRow.years).sort().slice(-12)
                    readonly property int most: { var m = 1; for (var i = 0; i < yearRow.names.length; i++) m = Math.max(m, yearRow.years[yearRow.names[i]].files); return m; }
                    visible: yearRow.names.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: 128
                    Repeater {
                        model: yearRow.names
                        delegate: Item {
                            id: yb
                            required property var modelData
                            readonly property var info: yearRow.years[yb.modelData]
                            width: Math.min(84, yearRow.width / Math.max(1, yearRow.names.length)); height: 128
                            PhoneT { anchors.horizontalCenter: parent.horizontalCenter; y: bar.y - 16; px: 10; tone: 2; text: PhoneHub.count(yb.info.files) }
                            Rectangle {
                                id: bar
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.max(6, Math.min(36, yb.width - 8)); height: Math.max(3, Math.round(88 * yb.info.files / yearRow.most)); y: 108 - height
                                radius: 2
                                gradient: Gradient { GradientStop { position: 0; color: Theme.phLight } GradientStop { position: 1; color: Theme.phLight2 } }
                            }
                            PhoneT { anchors.horizontalCenter: parent.horizontalCenter; y: 112; px: 10; tone: 3; text: yb.modelData === "undated" ? qsTr("no date") : yb.modelData }
                        }
                    }
                }
                Repeater {
                    model: {
                        var out = [], p = org.plan, d = org.result;
                        if (org.phase === "plan") {
                            var n = 0;
                            for (var k in p.ignored) n += p.ignored[k];
                            if (n > 0) out.push(qsTr("Not photos or videos, so left out: %1.").arg(org.files(n)));
                            if (p.unreadable > 0) out.push(qsTr("Couldn't be read on the phone: %1.").arg(PhoneHub.count(p.unreadable)));
                            out.push(qsTr("Nothing on the phone is deleted. An import can be undone."));
                        } else if (org.phase === "done" || ((org.phase === "stopped" || org.phase === "error") && d)) {
                            if (org.phase !== "done") out.push(qsTr("Copied before that: %1. Import again for the rest.").arg(org.files(d.imported)));
                            out.push(qsTr("%1 copied, every copy checked.").arg(PhoneHub.human(d.bytes_copied)));
                            if (org.shown === null) out.push(qsTr("%1 duplicates skipped.").arg(PhoneHub.count(d.skipped_dupes)));
                            if (d.failed > 0) out.push(qsTr("%1 couldn't be copied: %2").arg(PhoneHub.count(d.failed)).arg(d.errors.slice(0, 3).map(function (e) { return e.file.split("/").pop(); }).join(", ")));
                        } else if (org.phase === "undone") {
                            if (d.undone > 0) out.push(d.went_to === "trash" ? qsTr("They are in the Trash, not deleted.") : qsTr("They are in the folder .nyxus-undone inside the destination, not deleted."));
                            if (d.changed.length > 0) out.push(qsTr("%1 changed since the import, so they stay.").arg(PhoneHub.count(d.changed.length)));
                            if (d.missing > 0) out.push(qsTr("%1 were already gone.").arg(PhoneHub.count(d.missing)));
                            if (d.errors.length > 0) out.push(qsTr("%1 couldn't be moved. Undo can be tried again.").arg(PhoneHub.count(d.errors.length)));
                        } else if (org.phase === "stopped") out.push(qsTr("Nothing was copied."));
                        return out;
                    }
                    delegate: PhoneT { required property var modelData; Layout.fillWidth: true; px: 12; tone: 2; wrapMode: Text.WordWrap; text: modelData }
                }
                Item { Layout.fillHeight: true }
            }
        }
    }

    // ══ BROWSE ═══════════════════════════════════════════════════════════════════════════════════════════════════
    RowLayout {
        visible: !fs.organizing
        Layout.fillWidth: true
        Layout.preferredHeight: fs.bodyH
        spacing: Theme.s6
        // ── places ──
        ColumnLayout {
            Layout.preferredWidth: 200
            Layout.maximumWidth: 200
            Layout.fillWidth: false             // its rows fill it; it does not fill the sheet
            Layout.fillHeight: true
            spacing: Theme.s2
            PhoneLabel { text: qsTr("Devices"); Layout.bottomMargin: Theme.s3 }
            PhoneRailRow { title: PhoneHub.nameOf(fs.udid); sub: qsTr("AFC · read-only"); on: true; lamp: 0 }
            PhoneLabel { text: qsTr("On the phone"); Layout.topMargin: Theme.s6; Layout.bottomMargin: Theme.s3 }
            Repeater {
                model: [{ p: "/DCIM", t: qsTr("Camera Roll (DCIM)"), g: "cam" }, { p: "/Downloads", t: qsTr("Downloads"), g: "folder" },
                        { p: "/Books", t: qsTr("Books"), g: "book" }, { p: "/Recordings", t: qsTr("Recordings"), g: "sound" },
                        { p: "/", t: qsTr("Everything (top)"), g: "list" }]
                delegate: Item {
                    required property var modelData
                    readonly property bool on: PhoneHub.lsPath === modelData.p || (modelData.p !== "/" && PhoneHub.lsPath.indexOf(modelData.p + "/") === 0)
                    Layout.fillWidth: true
                    Layout.preferredHeight: 36
                    PhoneRaised { anchors.fill: parent; radius: Theme.r1; visible: parent.on || ph.hovered; on: parent.on; hot: ph.hovered; point: true }
                    NyxIcon { x: Theme.s5; anchors.verticalCenter: parent.verticalCenter; name: modelData.g; size: 14; color: parent.on ? Theme.phLight : Theme.phT2 }
                    PhoneT { x: Theme.s5 + 26; anchors.verticalCenter: parent.verticalCenter; px: 12; tone: 1; text: modelData.t }
                    HoverHandler { id: ph; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: fs.go(modelData.p) }
                }
            }
            PhoneLabel { text: qsTr("Copies go to"); Layout.topMargin: Theme.s6; Layout.bottomMargin: Theme.s3 }
            PhoneT { Layout.fillWidth: true; Layout.leftMargin: Theme.s4; px: 11; tone: 2; mono: true; wrapMode: Text.WrapAnywhere
                  text: (PhoneHub.copyDir + "/" + PhoneHub.nameOf(fs.udid)).replace(PhoneHub.home, "~") }
            Item { Layout.fillHeight: true }
        }
        // ── the folder ──
        PhoneWell {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Theme.r2
            ColumnLayout {
                anchors.fill: parent; anchors.margins: Theme.s5
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    SetButton { icon: "up"; ghost: true; small: true; enabled: fs.crumbs.length > 0; tip: qsTr("Up one level (Backspace)"); onClicked: fs.up() }
                    PhoneT { px: 12; tone: 2; text: PhoneHub.nameOf(fs.udid) }
                    Repeater {
                        model: fs.crumbs
                        delegate: Row {
                            required property var modelData
                            required property int index
                            spacing: Theme.s3
                            PhoneT { px: 12; tone: 3; text: "›" }
                            PhoneT { px: 12; tone: index === fs.crumbs.length - 1 ? 1 : 2; font.weight: index === fs.crumbs.length - 1 ? Font.DemiBold : Font.Normal; text: modelData
                                  TapHandler { onTapped: fs.go("/" + fs.crumbs.slice(0, index + 1).join("/")) } }
                        }
                    }
                    Item { Layout.fillWidth: true }
                    PhoneT { px: 11; tone: 2; text: PhoneHub.lsBusy ? qsTr("Reading…") : (PhoneHub.lsEntries.length === 1 ? qsTr("1 item") : qsTr("%1 items").arg(PhoneHub.count(PhoneHub.lsEntries.length))) }
                    SetField { Layout.preferredWidth: 170; placeholder: qsTr("Search"); text: fs.filter; onEdited: function (t) { fs.filter = t; fs.cursor = 0; } }
                }
                PhoneWell {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    radius: Theme.r1
                    NyxIcon { x: Theme.s5; anchors.verticalCenter: parent.verticalCenter; name: "shieldok"; size: 13; color: Theme.phLight }
                    PhoneT { x: Theme.s5 + 24; anchors.verticalCenter: parent.verticalCenter; width: parent.width - x - Theme.s5; elide: Text.ElideRight
                          px: 12; tone: 1; text: qsTr("Read-only. Copy things off; nothing on the phone is deleted, renamed or moved.") }
                }
                PhoneT {
                    visible: PhoneHub.lsError !== "" && !PhoneHub.lsBusy
                    Layout.fillWidth: true; px: 12; wrapMode: Text.WordWrap; color: Theme.phWarn
                    text: PhoneHub.lsError
                }
                PhoneT {
                    visible: PhoneHub.lsError === "" && !PhoneHub.lsBusy && fs.entries.length === 0
                    Layout.fillWidth: true; px: 12; tone: 2
                    text: fs.filter !== "" ? qsTr("Nothing here matches “%1”.").arg(fs.filter) : qsTr("This folder is empty.")
                }
                GridView {
                    id: grid
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    cellWidth: Math.floor(width / Math.max(1, Math.floor(width / 138))); cellHeight: 122      // the row is filled, no gap at the end
                    model: fs.entries
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollRail { flick: grid }
                    delegate: Item {
                        id: cell
                        required property var modelData
                        required property int index
                        readonly property bool sel: !!fs.picked[modelData.name]
                        width: grid.cellWidth; height: grid.cellHeight
                        PhoneTile {
                            x: 4; y: 4; width: cell.width - 8; height: 84
                            radius: Theme.r1
                            lit: cell.sel
                            tight: true
                            hot: ch.hovered || fs.cursor === cell.index
                            NyxIcon {
                                anchors.centerIn: parent
                                size: 26
                                name: cell.modelData.dir ? "folder" : /\.(mov|mp4|m4v)$/i.test(cell.modelData.name) ? "play"
                                      : /\.(heic|jpe?g|png|gif|dng|webp)$/i.test(cell.modelData.name) ? "img" : /\.(m4a|mp3|wav|aac)$/i.test(cell.modelData.name) ? "music" : "note"
                                color: cell.sel ? Theme.phLight : Theme.phT2
                            }
                        }
                        PhoneT { x: 6; y: 92; width: cell.width - 12; px: 10; mono: true; tone: cell.sel ? 1 : 2; elide: Text.ElideMiddle; text: cell.modelData.name }
                        PhoneT { visible: cell.modelData.size > 0; x: 6; y: 106; px: 9; tone: 3; text: PhoneHub.human(cell.modelData.size) }
                        HoverHandler { id: ch; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            onSingleTapped: function (ev) {
                                fs.cursor = cell.index;
                                fs.forceActiveFocus();
                                if (cell.modelData.dir) return;
                                fs.toggle(cell.modelData.name, (ev.modifiers & Qt.ControlModifier) !== 0);
                            }
                            onDoubleTapped: fs.openAt(cell.index)
                        }
                    }
                }
            }
        }
    }

    footerLead: [
        SetButton {
            visible: fs.organizing && org.last !== null && !org.busy
            text: qsTr("Undo last import")
            icon: "undo"
            danger: true
            confirmText: org.last ? qsTr("Move %1 to the Trash").arg(org.files(org.last.files)) : ""
            onClicked: org.undoLast()
        },
        Item { visible: fs.organizing; Layout.fillWidth: true },
        PhoneT {
            visible: !fs.organizing
            Layout.fillWidth: true
            px: 12; tone: 1
            text: PhoneHub.pullBusy ? qsTr("Copying %1 of %2…").arg(PhoneHub.pullDone + 1).arg(PhoneHub.pullTotal)
                  : PhoneHub.pullTotal > 0 && PhoneHub.pullResults.length > 0
                    ? qsTr("Copied %1 of %2 to %3").arg(PhoneHub.pullResults.filter(function (r) { return r.ok; }).length).arg(PhoneHub.pullTotal).arg(PhoneHub.pullDest.replace(PhoneHub.home, "~"))
                      + (PhoneHub.pullResults.some(function (r) { return !r.ok; }) ? " · " + qsTr("%1 skipped (already there or unreadable)").arg(PhoneHub.pullResults.filter(function (r) { return !r.ok; }).length) : "")
                  : fs.pickedList.length > 0 ? qsTr("%1 selected").arg(fs.pickedList.length) + (fs.pickedBytes > 0 ? " · " + PhoneHub.human(fs.pickedBytes) : "")
                  : qsTr("Click to select, Ctrl+click for more, double-click a folder to open it.")
        }
    ]
    footer: [
        SetButton { visible: fs.organizing; text: org.working ? qsTr("Hide") : qsTr("Close"); ghost: true; onClicked: fs.closeRequested() },
        SetButton { visible: fs.organizing && org.busy; text: qsTr("Stop"); onClicked: org.stop() },
        SetButton {
            visible: fs.organizing && !org.busy && (org.last !== null || org.phase === "done")
            text: qsTr("Open folder")
            icon: "folder"
            onClicked: PhoneHub.openFolder(org.dest)
        },
        SetButton { visible: fs.organizing && !org.busy && org.phase !== ""; enabled: org.ready; text: qsTr("Look again"); icon: "refresh"; onClicked: org.scan() },
        SetButton {
            visible: fs.organizing && org.phase === "plan" && org.fresh > 0
            enabled: org.ready && org.phase === "plan" && org.plan.enough_space
            primary: true
            icon: "dl"
            text: qsTr("Import %1").arg(org.files(org.fresh))
            onClicked: org.importNew()
        },
        SetButton { visible: !fs.organizing && PhoneHub.pullBusy; text: qsTr("Stop copying"); onClicked: PhoneHub.stopPull() },
        SetButton { visible: !fs.organizing && !PhoneHub.pullBusy; text: qsTr("Close"); ghost: true; onClicked: fs.closeRequested() },
        SetButton {
            visible: !fs.organizing && !PhoneHub.pullBusy && PhoneHub.pullResults.length > 0
            text: qsTr("Show copies")
            icon: "folder"
            onClicked: PhoneHub.openFolder(PhoneHub.pullDest)
        },
        SetButton {
            visible: !fs.organizing && !PhoneHub.pullBusy
            enabled: fs.pickedList.length > 0
            text: qsTr("Copy to…")
            onClicked: pick.go("copy")
        },
        SetButton {
            visible: !fs.organizing && !PhoneHub.pullBusy
            enabled: fs.pickedList.length > 0
            primary: true
            icon: "dl"
            text: qsTr("Copy to Downloads")
            onClicked: fs.copyTo("")
        }
    ]

    // every "which folder" of this sheet: the system's own folder picker (Files in picker mode, nyxus_pick.py)
    Process {
        id: pick
        property string what: ""               // copy | dest | source
        readonly property string dir: decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, ""))
        function go(what) {
            if (pick.running) return;
            pick.what = what;
            pick.command = ["python3", "-I", "-c",
                "import sys, json; sys.path.insert(0, sys.argv[1]); import nyxus_pick; print(json.dumps(nyxus_pick.pick('folder', title=sys.argv[2], directory=sys.argv[3])))",
                pick.dir, what === "dest" ? qsTr("Phone photos go to") : what === "source" ? qsTr("Import photos from") : qsTr("Copy to"),
                what === "dest" ? org.dest : what === "source" ? PhoneHub.home : PhoneHub.copyDir];
            pick.running = true;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                var v = org.parse(this.text);
                if (!v || !v.ok || !v.path) return;
                if (pick.what === "dest") org.setDest(String(v.path));
                else if (pick.what === "source") org.folder = String(v.path);
                else fs.copyTo(String(v.path));
            }
        }
    }
}
