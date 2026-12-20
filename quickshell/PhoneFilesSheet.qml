// PhoneFilesSheet.qml — phone-hub-1211, mockup frame 7A: browse an iPhone's files over AFC, read-only.
// Finder's device view: the places on the phone on the left (Camera Roll, Downloads, Books, Recordings, whatever the
// phone offers), the folder on the right, and "Copy to…" at the foot. Copy OUT only: there is no delete, rename,
// move or copy-in anywhere (the helper has no such verb), and a copy never overwrites a file that is already there.
// Keyboard: arrows move, Enter opens a folder, Backspace goes up, Ctrl+A selects all, Esc closes.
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
    cardW: 1060
    glyph: "folder"
    title: PhoneHub.nameOf(fs.udid)
    sub: qsTr("The phone's files over the cable (AFC) · copy out only")
    onShownChanged: if (shown) { fs.picked = ({}); fs.filter = ""; PhoneHub.list(fs.udid, "/DCIM"); }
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

    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 470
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
        PhoneT {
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
        SetButton { visible: PhoneHub.pullBusy; text: qsTr("Stop copying"); onClicked: PhoneHub.stopPull() },
        SetButton { visible: !PhoneHub.pullBusy; text: qsTr("Close"); ghost: true; onClicked: fs.closeRequested() },
        SetButton {
            visible: !PhoneHub.pullBusy && PhoneHub.pullResults.length > 0
            text: qsTr("Show copies")
            icon: "folder"
            onClicked: PhoneHub.openFolder(PhoneHub.pullDest)
        },
        SetButton {
            visible: !PhoneHub.pullBusy
            enabled: fs.pickedList.length > 0
            text: qsTr("Copy to…")
            onClicked: pick.go()
        },
        SetButton {
            visible: !PhoneHub.pullBusy
            enabled: fs.pickedList.length > 0
            primary: true
            icon: "dl"
            text: qsTr("Copy to Downloads")
            onClicked: fs.copyTo("")
        }
    ]

    // "Copy to…": the system's own folder picker (Files in picker mode, nyxus_pick.py)
    Process {
        id: pick
        readonly property string dir: decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, ""))
        function go() {
            if (pick.running) return;
            pick.command = ["python3", "-I", "-c",
                "import sys, json; sys.path.insert(0, sys.argv[1]); import nyxus_pick; print(json.dumps(nyxus_pick.pick('folder', title=sys.argv[2], directory=sys.argv[3])))",
                pick.dir, qsTr("Copy to"), PhoneHub.copyDir];
            pick.running = true;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (v && v.ok && v.path) fs.copyTo(String(v.path));
            }
        }
    }
}
