import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// Page heading: title, live readout, and the shared controls
// (history range, pause, export) every graph page carries.
RowLayout {
    id: ph
    required property var win
    property string title: ""
    property string sub: ""
    property color subColor: FaceKit.instDim
    property bool showRange: true
    default property alias extra: phExtra.data
    Layout.fillWidth: true
    spacing: Theme.s4
    Text {
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        text: ph.title
        color: Theme.swaText
        font.family: Theme.fUiTitle
        font.pixelSize: Theme.tDisplay - 6
        font.weight: Theme.wTitle
    }
    Text {
        renderType: Theme.textCrisp
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignBaseline
        textFormat: Text.PlainText
        text: ph.sub
        color: ph.subColor
        font.family: Theme.swaNum
        font.pixelSize: Theme.tCaption
        font.features: ({ "tnum": 1 })
        elide: Text.ElideRight
    }
    RowLayout { id: phExtra; spacing: Theme.s3 }
    AppSeg {
        visible: ph.showRange
        small: true
        options: [{ value: 60, label: qsTr("1 min") }, { value: 300, label: qsTr("5 min") }, { value: 3600, label: qsTr("1 h") }]
        value: win.rangeSecs
        onSelected: function (v) { SettingsStore.setValue("app_mon_graph_span", v); }
    }
    SmBtn {
        mark: win.paused ? qsTr("Resume") : qsTr("Pause")
        icon: win.paused ? "play" : "pause"
        on: win.paused
        checked: win.paused
        onTapped: win.paused = !win.paused
    }
    SmBtn {
        mark: qsTr("Export")
        icon: "save"
        onTapped: win.exportMenu()
    }
}
