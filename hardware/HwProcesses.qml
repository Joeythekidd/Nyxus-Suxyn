import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── PROCESSES ─────────────────────────────────────────────
ColumnLayout {
    id: hw
    required property var win
    anchors.fill: parent
    visible: win.view === "Processes"
    spacing: Theme.s3
    RowLayout {
        Layout.fillWidth: true
        Text {
            renderType: Theme.textCrisp
            text: qsTr("Processes")
            color: Theme.text
            font.family: Theme.fUiTitle
            font.pixelSize: Theme.tDisplay
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            clip: true
        }
        Item { Layout.fillWidth: true }
        SetButton {
            text: qsTr("End task")
            enabled: win.selPid > 1
            onClicked: {
                var pid = win.selPid, nm = "";
                for (var i = 0; i < win.procs.length; i++)
                    if (win.procs[i].pid === pid) nm = String(win.procs[i].name || "");
                ask.show({ title: qsTr("End this task?"),
                           body: qsTr("It is asked to close. Unsaved work in it may be lost. If it belongs to another user you will be asked for the administrator password."),
                           detail: (nm.length ? nm + "  " : "") + "(PID " + pid + ")",
                           choices: [{ id: "go", label: qsTr("End task") }], defaultId: "go",
                           cancelLabel: qsTr("Keep running") },
                         function (id) { if (id === "go") { win.refKiller.pid = pid; win.kick(win.refKiller); } });
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s3
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 32
            radius: Theme.r1
            color: Theme.soften(Theme.void_, 0.62)
            border.width: 1
            border.color: Theme.soften(win.iceHairline, filtHov.hovered ? 0.85 : 0.45)
            TextInput {
                renderType: Theme.textCrisp
                id: filtField
                FieldMenu { target: filtField }   // Phase 10: Cut / Copy / Paste / Select all
                anchors.fill: parent
                anchors.margins: 8
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                clip: true
                onTextChanged: win.procFilter = text
            }
            Text {
                renderType: Theme.textCrisp
                anchors.fill: filtField
                visible: filtField.text.length === 0 && !filtField.activeFocus
                text: qsTr("Filter processes…")
                color: FaceKit.instDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                enabled: false
            }
            HoverHandler { id: filtHov }
        }
        Repeater {
            model: [
                { id: "cpu", label: qsTr("CPU%") },
                { id: "rss", label: qsTr("MEM") },
                { id: "pid", label: qsTr("PID") },
                { id: "name", label: qsTr("Name") }
            ]
            HwIceBtn {
                required property var modelData
                text: modelData.label
                checked: win.procSort === modelData.id
                onTapped: win.procSort = modelData.id
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Text {
            renderType: Theme.textCrisp
            Layout.preferredWidth: 64
            text: qsTr("PID")
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Theme.wStrong
            elide: Text.ElideRight
            clip: true
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: qsTr("Name")
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Theme.wStrong
            elide: Text.ElideRight
            clip: true
        }
        Text {
            renderType: Theme.textCrisp
            Layout.preferredWidth: 64
            text: qsTr("CPU%")
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Theme.wStrong
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            clip: true
        }
        Text {
            renderType: Theme.textCrisp
            Layout.preferredWidth: 72
            text: qsTr("RSS")
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Theme.wStrong
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            clip: true
        }
    }
    Flickable {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        contentWidth: width
        contentHeight: procCol.height
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: procCol
            width: parent.width
            spacing: 2
            Repeater {
                model: win.shownProcs
                Item {
                    id: prow
                    required property var modelData
                    width: procCol.width
                    height: 30
                    readonly property bool on: win.selPid === modelData.pid
                    // hover grows sharp (owner 12-04): this item keeps its layout size; `prowFace` below is its real, whole-pixel size
                    property real hv: pTap.pressed ? 0.985 : (pHov.hovered ? 1.012 : 1.0)
                    Behavior on hv {
                        NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
                    }
                    Item {
                        id: prowFace
                        anchors.centerIn: parent
                        width: Theme.grow(parent.width, prow.hv); height: Theme.grow(parent.height, prow.hv)
                        CutRect {
                            anchors.fill: parent
                            radius: Theme.r1
                            color: prow.on ? Theme.elevated : Theme.shelfNone
                            borderWidth: (prow.on || pHov.hovered) ? 1 : 0
                            borderColor: pHov.hovered ? win.iceFocus : Theme.soften(win.iceHairline, 0.70)
                        }
                        Rectangle {
                            width: 3
                            height: parent.height - 6
                            anchors.verticalCenter: parent.verticalCenter
                            radius: 1
                            color: Theme.tokenAccentPrimary
                            opacity: Math.max(0.15, Math.min(1, Number(prow.modelData.cpu || 0) / 40))
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s4
                            anchors.rightMargin: Theme.s3
                            spacing: Theme.s3
                            Text {
                                renderType: Theme.textCrisp
                                Layout.preferredWidth: 56
                                text: String(prow.modelData.pid)
                                color: FaceKit.instDim
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tCaption
                                font.features: ({ "tnum": 1 })
                                elide: Text.ElideRight
                                clip: true
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: win.n(prow.modelData.name)
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                                clip: true
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.preferredWidth: 56
                                text: Number(prow.modelData.cpu || 0).toFixed(1)
                                color: FaceKit.instMuted
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tCaption
                                font.features: ({ "tnum": 1 })
                                horizontalAlignment: Text.AlignRight
                                elide: Text.ElideRight
                                clip: true
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.preferredWidth: 72
                                text: win.mib(prow.modelData.rss)
                                color: FaceKit.instMuted
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tCaption
                                font.features: ({ "tnum": 1 })
                                horizontalAlignment: Text.AlignRight
                                elide: Text.ElideRight
                                clip: true
                            }
                        }
                    }
                    HoverHandler { id: pHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: pTap; onTapped: win.selPid = prow.modelData.pid }
                }
            }
        }
    }
    Text {
        renderType: Theme.textCrisp
        Layout.fillWidth: true
        text: qsTr("%1 shown").arg(win.shownProcs.length)
              + (win.selPid ? qsTr(" · selected PID %1").arg(win.selPid) : "")
        color: FaceKit.instDim
        font.family: Theme.fUi
        font.pixelSize: Theme.tMicro
        elide: Text.ElideRight
        clip: true
    }
}
