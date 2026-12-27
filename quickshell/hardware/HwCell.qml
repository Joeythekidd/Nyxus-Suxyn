import ".."
import "../sysmon"
import QtQuick
import QtQuick.Layouts

// ONE OF MANY OF A KIND, with its figure and its own graph (T-0246): a core, a fan, a sensor. A cell with room gives the
// figure a line of its own under the name; a low one keeps both on one line.
Item {
    id: cell
    required property var win                       // the window; the graph reads its `kept`
    property string label: ""
    property string value: ""
    property string aside: ""                       // a quieter word beside the name, whole or not at all
    property string key: ""                         // the kept reading it draws
    property real yMax: 0
    property real floorMax: 1
    property var fmt: null
    property bool hot: false
    readonly property bool tall: cell.height >= Theme.tMicro + Theme.tHead + 46
    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.minimumWidth: 0
    Layout.minimumHeight: 38
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: cell.win.copyMenu(cell.label, cell.value) }
    Text {
        id: nameT
        renderType: Theme.textCrisp; textFormat: Text.PlainText
        width: Math.min(implicitWidth, cell.width - (cell.tall ? 0 : fig.implicitWidth + Theme.s2))
        text: cell.label
        color: FaceKit.instDim
        font.family: Theme.fUi; font.features: Theme.swaTnum
        font.pixelSize: Theme.tMicro
        elide: Text.ElideRight
    }
    Text {
        anchors.right: parent.right
        visible: cell.tall && cell.aside.length > 0 && implicitWidth <= cell.width - nameT.implicitWidth - Theme.s3
        renderType: Theme.textCrisp; textFormat: Text.PlainText
        text: cell.aside
        color: FaceKit.instDim
        font.family: Theme.swaNum; font.features: Theme.swaTnum
        font.pixelSize: Theme.tMicro
    }
    Text {
        id: fig
        x: cell.tall ? 0 : cell.width - width
        y: cell.tall ? nameT.height : 0
        renderType: Theme.textCrisp; textFormat: Text.PlainText
        text: cell.value
        color: cell.hot ? cell.win.heatGlow : cell.tall ? Theme.swaText : FaceKit.instMuted
        font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
        font.pixelSize: cell.tall ? Theme.tHead : Theme.tMicro
        font.weight: cell.tall ? Theme.swaHeroW(Font.DemiBold) : Font.Normal
    }
    SmChart {
        win: cell.win.kept
        anchors.top: cell.tall ? fig.bottom : nameT.bottom
        anchors.topMargin: Theme.s1
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        axis: false
        yMax: cell.yMax; floorMax: cell.floorMax
        fmt: cell.fmt
        series: [{ key: cell.key, color: cell.win.kept.cTeal, label: cell.label }]
        emptyText: ""
    }
}
