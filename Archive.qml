pragma ComponentBehavior: Bound
// Nyxus Suxyn — ARCHIVE. GTK layout (crate slats on a bench), widget
// glass. bsdtar, same extract-to-named-folder rule. Magma pip on
// ARCHIVE only — Extract is not halt. Tape/Media untouched.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Archive")
    iconName: "nyxus-archive"
    subtitleText: win.archName.length ? win.archName : qsTr("No archive on the bench")
    open: Bus.archiveOpen
    onDismissed: Bus.archiveOpen = false
    implicitWidth: 880
    implicitHeight: 620
    minimumSize: Qt.size(640, 420)

    property string archPath: ""
    property string archName: ""
    property string cwd: ""
    property string filter: ""
    property string sort: "name"
    property var entries: []
    property int packed: 0
    property int total: 0
    property string status: qsTr("Open an archive to see what is inside it.")
    property string busy: ""

    readonly property color ice: Theme.tokenAccentPrimary
    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property color magma: Theme.paintLayers.magma[5]
    readonly property string crumb: win.cwd.length ? ("/" + win.cwd) : "/"

    function io() { return (Quickshell.env("HOME") || "") + "/.config/quickshell/archive-io.py"; }
    function load(p, dir) {
        if (!p || !p.length) return;
        listProc.command = ["python3", win.io(), "list", p, dir || "", win.filter, win.sort];
        listProc.running = false;
        listProc.running = true;
    }
    function pick() {
        pickProc.running = false;
        pickProc.running = true;
    }
    function goUp() {
        if (!win.cwd.length) return;
        var i = win.cwd.lastIndexOf("/");
        win.cwd = i <= 0 ? "" : win.cwd.substring(0, i);
        win.load(win.archPath, win.cwd);
    }
    function openEntry(ent) {
        if (!ent) return;
        if (ent.dir) {
            win.cwd = ent.member;
            win.load(win.archPath, win.cwd);
        }
    }
    function extractHere() {
        if (!win.archPath.length) return;
        win.busy = qsTr("Extracting…");
        exProc.command = ["python3", win.io(), "extract", win.archPath];
        exProc.running = false;
        exProc.running = true;
    }
    function createArchive() {
        win.busy = qsTr("Compressing…");
        mkProc.running = false;
        mkProc.running = true;
    }
    function sizeText(n) {
        if (!n) return "—";
        if (n < 1024) return n + " B";
        if (n < 1024 * 1024) return Math.round(n / 1024) + " KiB";
        return (n / (1024 * 1024)).toFixed(1) + " MiB";
    }

    onOpenChanged: if (open && win.archPath.length === 0)
        win.status = qsTr("Open an archive to see what is inside it.")

    IpcHandler {
        target: "archive"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.archiveOpen = true; return "archive"; }
        function at(path: string): string {
            Bus.archiveOpen = true;
            win.cwd = "";
            win.load(path, "");
            return path;
        }
        function dismiss(): string { Bus.archiveOpen = false; return "hidden"; }
    }

    Process {
        id: listProc
        running: false
        command: ["python3", win.io(), "pick"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (!j.ok) {
                        win.status = j.error || qsTr("Not an archive I can read.");
                        return;
                    }
                    win.archPath = j.path;
                    win.archName = j.name;
                    win.packed = j.bytes || 0;
                    win.total = j.count || 0;
                    win.cwd = j.cwd || "";
                    win.entries = j.entries || [];
                    win.status = win.archName + "  ·  " + win.sizeText(win.packed)
                                 + "  ·  " + win.total + " members";
                } catch (e) { win.status = qsTr("Could not read it."); }
            }
        }
    }
    Process {
        id: pickProc
        running: false
        command: ["python3", win.io(), "pick"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok) {
                        win.archPath = j.path;
                        win.archName = j.name;
                        win.packed = j.bytes || 0;
                        win.total = j.count || 0;
                        win.cwd = "";
                        win.entries = j.entries || [];
                        win.status = win.archName + "  ·  " + win.sizeText(win.packed);
                    }
                } catch (e) { }
            }
        }
    }
    Process {
        id: mkProc
        running: false
        command: ["python3", win.io(), "compress"]
        stdout: StdioCollector {
            onStreamFinished: {
                win.busy = "";
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.cancelled) return;
                    if (j.ok) {
                        win.status = qsTr("Created %1").arg(j.path);
                        win.load(j.path, "");
                    } else
                        win.status = j.error || qsTr("Could not create the archive.");
                } catch (e) { win.status = qsTr("Could not create the archive."); }
            }
        }
    }
    Process {
        id: exProc
        running: false
        command: ["python3", win.io(), "pick"]
        stdout: StdioCollector {
            onStreamFinished: {
                win.busy = "";
                try {
                    var j = JSON.parse(String(this.text));
                    win.status = j.ok ? qsTr("Extracted to %1").arg(j.dest)
                                      : (j.error || qsTr("Extract did not finish."));
                } catch (e) { win.status = qsTr("Extract did not finish."); }
            }
        }
    }

    readonly property bool hasArch: win.archPath.length > 0
    readonly property bool idle: win.busy.length === 0

    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s4

        AppInst {
            Layout.fillWidth: true
            label: qsTr("Archive")
            status: win.busy.length ? win.busy : (win.hasArch ? qsTr("Ready") : qsTr("Empty"))
            level: win.busy.length ? 1 : (win.hasArch ? 0 : -1)
            live: win.hasArch ? win.sizeText(win.packed) : ""
            readouts: win.hasArch
                ? [{ label: qsTr("Members"), value: String(win.total) },
                   { label: qsTr("Shown"), value: String(win.entries.length) },
                   { label: qsTr("Packed"), value: win.sizeText(win.packed) }]
                : [{ label: qsTr("Members"), value: "—" }, { label: qsTr("Packed"), value: "—" }]
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            SetButton { icon: "up"; small: true; ghost: true; enabled: win.cwd.length > 0; onClicked: win.goUp() }
            Text {
                renderType: Theme.textCrisp
                Layout.preferredWidth: 140
                text: win.crumb
                color: FaceKit.text
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTCap
                elide: Text.ElideLeft
            }
            SetField {
                id: filt
                Layout.fillWidth: true
                placeholder: qsTr("Filter this archive")
                onEdited: function (t) {
                    win.filter = t;
                    if (win.archPath.length) win.load(win.archPath, win.cwd);
                }
            }
            SetButton { text: qsTr("Open"); icon: "folder"; small: true; onClicked: win.pick() }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            SetEmpty {
                visible: !win.hasArch
                anchors.fill: parent
                anchors.topMargin: Theme.s4
                anchors.bottomMargin: Theme.s4
                icon: "box"
                title: qsTr("No archive on the bench")
                text: win.status
                SetButton { text: qsTr("Open"); primary: true; icon: "folder"; onClicked: win.pick() }
            }
            Flickable {
                id: fl
                visible: win.hasArch
                anchors.fill: parent
                anchors.rightMargin: Theme.s4
                clip: true
                contentWidth: width
                contentHeight: plate.height
                boundsBehavior: Flickable.StopAtBounds
                AppPlate {
                    id: plate
                    width: parent.width
                    Repeater {
                        model: win.entries
                        delegate: AppRow {
                            required property var modelData
                            required property int index
                            icon: modelData.dir ? "folder" : "note"
                            title: modelData.name
                            value: modelData.dir ? "" : win.sizeText(modelData.size)
                            last: index === win.entries.length - 1
                            elideMiddle: true
                            onTapped: win.openEntry(modelData)
                        }
                    }
                }
            }
            ScrollRail {
                flick: fl
                visible: win.hasArch
                anchors.right: parent.right
                anchors.top: parent.top; anchors.bottom: parent.bottom
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            SetButton { text: qsTr("Extract here"); primary: true; icon: "up"
                enabled: win.hasArch && win.idle; onClicked: win.extractHere() }
            SetButton { text: win.busy.length ? win.busy : qsTr("Extract to…"); ghost: true
                enabled: win.hasArch && win.idle; onClicked: win.extractHere() }
            SetButton { text: qsTr("Create archive…"); ghost: true; icon: "plus"
                enabled: win.idle; onClicked: win.createArchive() }
            Item { Layout.fillWidth: true }
        }

        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: win.status
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.instTCap
            elide: Text.ElideMiddle
        }
    }
}
