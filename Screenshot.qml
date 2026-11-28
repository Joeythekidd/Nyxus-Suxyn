pragma ComponentBehavior: Bound
// Nyxus Suxyn — CAPTURE. Screenshot + record in one surface. grim/slurp
// and wf-recorder stay behind the glass; PrintScreen raises this menu.
import Quickshell
import Quickshell.Io
import "NyxOpen.js" as NyxOpen
import QtQuick
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Capture")
    iconName: "nyxus-screenshot"
    subtitleText: qsTr("Region · window · screen")
    open: Bus.screenshotOpen
    onDismissed: Bus.screenshotOpen = false
    implicitWidth: 560
    implicitHeight: 480
    minimumSize: Qt.size(480, 400)

    property var shots: []
    property string status: qsTr("esc cancel · pictures saved to Pictures/Screenshots")
    property string pending: ""
    property bool copyOnly: false

    readonly property color ice: Theme.tokenAccentPrimary
    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property color magma: Theme.paintLayers.magma[5]

    function io() { return (Quickshell.env("HOME") || "") + "/.config/quickshell/screenshot-io.py"; }
    function refresh() {
        recProc.running = false;
        recProc.running = true;
    }
    function shoot(mode) {
        win.pending = mode;
        Bus.screenshotOpen = false;
        hideTimer.restart();
    }
    function eyedrop() {
        win.pending = "eyedrop";
        Bus.screenshotOpen = false;
        hideTimer.restart();
    }
    function rec(kind) {
        recCmd.command = ["python3", win.io(), "record", kind];
        recCmd.running = false;
        recCmd.running = true;
        if (kind === "stop")
            win.status = qsTr("Recording stop sent.");
        else {
            Bus.screenshotOpen = false;
            win.status = qsTr("Recording…");
        }
    }

    onOpenChanged: if (open) win.refresh()

    Timer {
        id: hideTimer
        interval: 180
        onTriggered: {
            if (win.pending === "eyedrop")
                capProc.command = ["python3", win.io(), "eyedrop"];
            else
                capProc.command = ["python3", win.io(), win.pending];
            capProc.running = false;
            capProc.running = true;
        }
    }

    IpcHandler {
        target: "screenshot"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.screenshotOpen = true; win.refresh(); return "screenshot"; }
        function region(): string { win.shoot("region"); return "region"; }
        function dismiss(): string { Bus.screenshotOpen = false; return "hidden"; }
    }

    Process {
        id: recProc
        running: false
        command: ["python3", win.io(), "recents"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.shots = j.shots || [];
                } catch (e) { }
            }
        }
    }
    Process {
        id: capProc
        running: false
        command: ["python3", win.io(), "recents"]
        stdout: StdioCollector {
            onStreamFinished: {
                Bus.screenshotOpen = true;
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok && j.path)
                        win.status = qsTr("Saved %1").arg(j.path);
                    else if (j.ok && j.color)
                        win.status = qsTr("Colour %1").arg(j.color);
                    else if (j.error === "cancelled")
                        win.status = qsTr("Cancelled.");
                    else
                        win.status = j.error || qsTr("Capture did not finish.");
                } catch (e) { win.status = qsTr("Capture did not finish."); }
                win.refresh();
            }
        }
    }
    Process { id: recCmd; running: false; command: ["true"] }

    component Face: Item {
        id: f
        property string kicker: ""
        property string mode: ""
        property string icon: "cam"
        Layout.fillWidth: true
        implicitWidth: 120
        implicitHeight: 80
        SetEtch {
            anchors.fill: parent
            cut: Theme.instChamferTile
            edge: fh.hovered ? FaceKit.instLine : FaceKit.instLineSoft
            fill: fh.hovered ? FaceKit.instWashHot : FaceKit.instWash
        }
        Column {
            anchors.centerIn: parent
            spacing: Theme.s3
            NyxIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: f.icon; size: 24
                color: fh.hovered ? FaceKit.instLit : FaceKit.instMuted
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: f.kicker.toUpperCase()
                color: FaceKit.text
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTLabel
                font.weight: Font.DemiBold
                font.letterSpacing: 0.16 * Theme.instTLabel
                renderType: Theme.textRender
            }
        }
        HoverHandler { id: fh; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: win.shoot(f.mode) }
    }

    component Cap: Text {
        color: FaceKit.instDim
        font.family: FaceKit.fNum
        font.pixelSize: Theme.instTLabel
        font.weight: Font.DemiBold
        font.letterSpacing: 0.16 * Theme.instTLabel
        renderType: Theme.textRender
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s4

        AppInst {
            Layout.fillWidth: true
            label: qsTr("Capture")
            status: win.pending.length ? qsTr("Arming") : qsTr("Ready")
            level: win.pending.length ? 1 : 0
            live: qsTr("grim · wf-recorder")
            readouts: [{ label: qsTr("Recents"), value: String(win.shots.length) },
                       { label: qsTr("Saved to"), value: "Pictures/Screenshots" }]
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            Face { kicker: qsTr("Region"); mode: "region"; icon: "zoom" }
            Face { kicker: qsTr("Window"); mode: "window"; icon: "win" }
            Face { kicker: qsTr("Full screen"); mode: "fullscreen"; icon: "display" }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            Cap { text: qsTr("RECORD") }
            Item { Layout.fillWidth: true }
            SetButton { text: qsTr("Eyedropper"); ghost: true; small: true; icon: "brush"; onClicked: win.eyedrop() }
        }
        // REL-47: the backend already shipped region/window/fullscreen
        // recording modes (`bin/nyxus-record` advertises all three), but
        // the UI only exposed region plus a keybind-only toggle. Print now
        // opens this menu, so all capture choices have to be present here.
        Flow {
            Layout.fillWidth: true
            spacing: Theme.s3
            SetButton { text: qsTr("Rec region"); icon: "play"; onClicked: win.rec("region") }
            SetButton { text: qsTr("Rec window"); icon: "play"; onClicked: win.rec("window") }
            SetButton { text: qsTr("Rec screen"); icon: "play"; onClicked: win.rec("fullscreen") }
            SetButton { text: qsTr("Stop"); icon: "pause"; danger: true; onClicked: win.rec("stop") }
        }

        Cap { text: qsTr("RECENTS") }
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Flickable {
                id: recFlick
                anchors.fill: parent
                anchors.rightMargin: Theme.s4
                clip: true
                contentWidth: width
                contentHeight: recPlate.height
                boundsBehavior: Flickable.StopAtBounds
                AppPlate {
                    id: recPlate
                    width: parent.width
                    visible: win.shots.length > 0
                    Repeater {
                        model: win.shots
                        delegate: AppRow {
                            id: rec
                            required property var modelData
                            required property int index
                            icon: "img"
                            title: rec.modelData.name
                            elideMiddle: true
                            last: rec.index === win.shots.length - 1
                            onTapped: Quickshell.execDetached(NyxOpen.open(rec.modelData.path))
                            Image {
                                Layout.preferredWidth: 64; Layout.preferredHeight: 40
                                source: "file://" + rec.modelData.path
                                sourceSize.width: 128
                                sourceSize.height: 80
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                smooth: true
                            }
                        }
                    }
                }
            }
            SetEmpty {
                visible: win.shots.length === 0
                anchors.fill: parent
                icon: "cam"
                title: qsTr("No shots yet")
                text: qsTr("Pick a mode above, or press Print.")
            }
            ScrollRail {
                flick: recFlick
                visible: win.shots.length > 0
                anchors.right: parent.right
                anchors.top: parent.top; anchors.bottom: parent.bottom
            }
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
