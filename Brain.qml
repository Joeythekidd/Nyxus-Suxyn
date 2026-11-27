pragma ComponentBehavior: Bound
// Nyxus Suxyn — BRAIN. GTK chat that knows this machine, widget glass.
// You = coral. Machine = ice. Nothing leaves the laptop.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Brain")
    iconName: "nyxus-brain"
    subtitleText: win.status
    open: Bus.brainOpen
    onDismissed: Bus.brainOpen = false
    implicitWidth: 920
    implicitHeight: 680
    minimumSize: Qt.size(640, 480)

    property var messages: []
    property string draft: ""
    property bool busy: false
    property string status: qsTr("Ask this machine.")
    readonly property color ice: Theme.tokenAccentPrimary
    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property color magma: Theme.paintLayers.magma[5]
    readonly property color coral: "#e07a5f"

    function io() { return (Quickshell.env("HOME") || "") + "/.config/quickshell/brain-io.py"; }
    function send() {
        var q = win.draft.trim();
        if (!q.length || win.busy) return;
        win.messages = win.messages.concat([{ who: "you", text: q }]);
        win.draft = "";
        askField.text = "";
        win.busy = true;
        win.status = qsTr("Thinking…");
        askProc.command = ["python3", win.io(), "ask", q];
        askProc.running = false;
        askProc.running = true;
    }

    onOpenChanged: if (open && win.messages.length === 0)
        win.status = qsTr("Ask this machine.")

    IpcHandler {
        target: "brain"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.brainOpen = true; return "brain"; }
        function dismiss(): string { Bus.brainOpen = false; return "hidden"; }
    }

    Process {
        id: askProc
        running: false
        command: ["python3", win.io(), "ask", "ping"]
        stdout: StdioCollector {
            onStreamFinished: {
                win.busy = false;
                try {
                    var j = JSON.parse(String(this.text));
                    win.messages = win.messages.concat([{ who: "brain", text: j.text || "No answer." }]);
                    win.status = j.ok ? qsTr("Ready.") : qsTr("Could not answer.");
                } catch (e) {
                    win.messages = win.messages.concat([{ who: "brain", text: String(this.text).trim() || "No answer." }]);
                    win.status = qsTr("Ready.");
                }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s4

        AppInst {
            Layout.fillWidth: true
            label: qsTr("Agent")
            status: win.busy ? qsTr("Thinking") : qsTr("Ready")
            level: win.busy ? 1 : 0
            live: qsTr("local only")
            readouts: [{ label: qsTr("Asked"), value: String(win.messages.filter(function (m) { return m.who === "you"; }).length) },
                       { label: qsTr("Answered"), value: String(win.messages.filter(function (m) { return m.who !== "you"; }).length) },
                       { label: qsTr("Where"), value: qsTr("this machine") }]
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Flickable {
                id: chatFlick
                anchors.fill: parent
                anchors.rightMargin: Theme.s4
                clip: true
                contentWidth: width
                contentHeight: chatCol.height
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: chatCol
                    width: parent.width
                    spacing: Theme.s3
                    Repeater {
                        model: win.messages
                        Item {
                            id: bub
                            required property var modelData
                            readonly property bool mine: modelData.who === "you"
                            width: Math.min(chatCol.width - 8, 640)
                            height: Theme.up4(msg.implicitHeight + 2 * Theme.s4)
                            x: mine ? Math.max(0, chatCol.width - width) : 0
                            SetEtch {
                                anchors.fill: parent
                                cut: Theme.instChamfer
                                edge: bub.mine ? FaceKit.instLine : FaceKit.instLineSoft
                                fill: bub.mine ? FaceKit.instWash : FaceKit.a(Theme.void_, 0.34)
                            }
                            Text {
                                id: msg
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.margins: Theme.s4
                                text: bub.modelData.text
                                color: FaceKit.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.instTBody
                                font.hintingPreference: Theme.textHint
                                renderType: Theme.textRender
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }
                onContentHeightChanged: contentY = Math.max(0, contentHeight - height)
            }
            SetEmpty {
                visible: win.messages.length === 0
                anchors.fill: parent
                icon: "brain"
                title: qsTr("Ask this machine")
                text: qsTr("Nothing leaves this laptop. Ask about disk, heat, Hyprland, or the build.")
            }
            ScrollRail {
                flick: chatFlick
                visible: win.messages.length > 0
                anchors.right: parent.right
                anchors.top: parent.top; anchors.bottom: parent.bottom
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            SetField {
                id: askField
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.instBtnH
                placeholder: qsTr("Ask this machine…")
                onEdited: function (t) { win.draft = t; }
                onAccepted: win.send()
            }
            SetButton { text: win.busy ? qsTr("Thinking…") : qsTr("Ask"); primary: true; icon: "up"
                busy: win.busy; enabled: !win.busy; onClicked: win.send() }
            SetButton { text: qsTr("New topic"); ghost: true; icon: "plus"
                enabled: win.messages.length > 0
                onClicked: { win.messages = []; win.status = qsTr("New topic."); } }
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: win.status
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.instTCap
            elide: Text.ElideRight
        }
    }
}
