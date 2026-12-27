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
    visible: hw.win.view === "Processes"
    spacing: Theme.s3
    RowLayout {
        Layout.fillWidth: true
        Text {
            renderType: Theme.textCrisp
            text: qsTr("Processes")
            color: Theme.swaText
            font.family: Theme.fUiTitle
            font.pixelSize: Theme.tDisplay
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            clip: true
        }
        Item { Layout.fillWidth: true }
        HwIceBtn {
            visible: hw.win.procsFailed
            text: qsTr("Retry")
            onTapped: hw.win.kick(hw.win.refProcSnap)
        }
        SetButton {
            text: qsTr("End task")
            enabled: hw.win.selPid > 1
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
        RoseFace {
            plain: true; asField: true; hot: filtHov.hovered
            Layout.fillWidth: true
            Layout.preferredHeight: 32
            radius: Theme.r1
            color: Theme.soften(Theme.swaVoid, 0.62)
            border.width: 1
            border.color: Theme.soften(win.iceHairline, filtHov.hovered ? 0.85 : 0.45)
            TextInput {
                renderType: Theme.textCrisp
                id: filtField
                FieldMenu { target: filtField }   // Phase 10: Cut / Copy / Paste / Select all
                anchors.fill: parent
                anchors.margins: 8
                color: Theme.swaText
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                clip: true
                onTextChanged: hw.win.procFilter = text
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
    // T-0246: a name's column of its own, and beside each figure what it is of the greatest one in the list, so that the
    // list reads as a picture too (the figures stood a whole window away from their names)
    readonly property int nameW: Math.round(Math.max(110, Math.min(Theme.typePx(300), hw.width * 0.22)))
    readonly property real mostCpu: hw.win.shownProcs.reduce(function (m, p) { return Math.max(m, Number(p.cpu) || 0); }, 0)
    readonly property real mostMem: hw.win.shownProcs.reduce(function (m, p) { return Math.max(m, Number(p.rss) || 0); }, 0)
    component Cap: Text {
        renderType: Theme.textCrisp
        color: FaceKit.instDim
        font.family: Theme.fUi
        font.pixelSize: Theme.tMicro
        font.weight: Theme.wStrong
        elide: Text.ElideRight
        clip: true
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Theme.s4
        Layout.rightMargin: Theme.s3
        spacing: Theme.s4
        Cap { Layout.preferredWidth: 56; text: qsTr("PID") }
        Cap { Layout.preferredWidth: hw.nameW; text: qsTr("Name") }
        Cap { Layout.preferredWidth: 56; horizontalAlignment: Text.AlignRight; text: qsTr("CPU%") }
        Item { Layout.fillWidth: true; Layout.preferredWidth: 1 }
        Cap { Layout.preferredWidth: 72; horizontalAlignment: Text.AlignRight; text: qsTr("RSS") }
        Item { Layout.fillWidth: true; Layout.preferredWidth: 1 }
    }
    HwWait {
        visible: !hw.win.procsLoaded
        text: hw.win.procsFailed ? qsTr("The processes could not be read.") : qsTr("Reading the processes…")
    }
    Flickable {
        visible: hw.win.procsLoaded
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
                model: hw.win.shownProcs
                Item {
                    id: prow
                    required property var modelData
                    width: procCol.width
                    height: 30
                    readonly property bool on: win.selPid === modelData.pid
                    scale: pTap.pressed ? 0.985 : (pHov.hovered ? 1.012 : 1.0)
                    Behavior on scale {
                        NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
                    }
                    CutRect {
                        anchors.fill: parent
                        radius: Theme.r1
                        color: prow.on ? Theme.swaElevated : "transparent"
                        borderWidth: (prow.on || pHov.hovered) ? 1 : 0
                        borderColor: pHov.hovered ? win.iceFocus : Theme.soften(win.iceHairline, 0.70)
                    }
                    Rectangle {
                        width: 3
                        height: parent.height - 6
                        anchors.verticalCenter: parent.verticalCenter
                        radius: 1
                        color: Theme.swaIcePrime
                        opacity: Math.max(0.15, Math.min(1, Number(prow.modelData.cpu || 0) / 40))
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s4
                        anchors.rightMargin: Theme.s3
                        spacing: Theme.s4
                        Text {
                            renderType: Theme.textCrisp
                            Layout.preferredWidth: 56
                            text: String(prow.modelData.pid)
                            color: FaceKit.instDim
                            font.family: Theme.swaNum
                            font.pixelSize: Theme.tCaption
                            font.features: ({ "tnum": 1 })
                            elide: Text.ElideRight
                            clip: true
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.preferredWidth: hw.nameW
                            textFormat: Text.PlainText
                            text: win.n(prow.modelData.name)
                            color: Theme.swaText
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
                            font.family: Theme.swaNum
                            font.pixelSize: Theme.tCaption
                            font.features: ({ "tnum": 1 })
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideRight
                            clip: true
                        }
                        MbBar {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.preferredHeight: 3
                            trackH: 3; knob: false
                            value: hw.mostCpu > 0 ? Math.min(1, (Number(prow.modelData.cpu) || 0) / hw.mostCpu) : 0
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.preferredWidth: 72
                            text: win.mib(prow.modelData.rss)
                            color: FaceKit.instMuted
                            font.family: Theme.swaNum
                            font.pixelSize: Theme.tCaption
                            font.features: ({ "tnum": 1 })
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideRight
                            clip: true
                        }
                        MbBar {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.preferredHeight: 3
                            trackH: 3; knob: false
                            value: hw.mostMem > 0 ? Math.min(1, (Number(prow.modelData.rss) || 0) / hw.mostMem) : 0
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
        // "0 shown" over a dead read was a lie: the footer says what really happened to the list
        // (before the first list it stands in the list's own place, above)
        text: (!hw.win.procsLoaded ? "" : qsTr("%1 shown").arg(hw.win.shownProcs.length)
                 + (hw.win.procsFailed ? qsTr(" · the last read failed — showing the previous list") : ""))
              + (hw.win.selPid ? qsTr(" · selected PID %1").arg(hw.win.selPid) : "")
        color: FaceKit.instDim
        font.family: Theme.fUi
        font.pixelSize: Theme.tMicro
        elide: Text.ElideRight
        clip: true
    }
}
