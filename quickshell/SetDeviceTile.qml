// SetDeviceTile.qml - settings-hub-1211: one thing that is paired, plugged in or signed in, as a card: the thing drawn
// (SetHeroArt), its name, its state with the point, its charge as a bar when it reports one, and the one action. The
// card itself opens the device's own settings (`opened` = they are open now: the deepest pool and the white point).
import QtQuick
import QtQuick.Layouts

Item {
    id: t
    property string art: "bluetooth"
    property var artState: ({})
    property string title: ""
    property string state_: ""
    property bool on: false
    property string detail: ""
    property real charge: -1             // 0..1
    property bool opened: false
    property bool opens: true
    property bool busy: false
    property bool failed: false
    property var menuRows: []
    default property alias action: act.data
    signal activated()
    Layout.fillWidth: true
    Layout.preferredWidth: 1
    Layout.fillHeight: true
    implicitHeight: Math.max(124, body.implicitHeight + 28)
    activeFocusOnTab: t.opens
    Accessible.role: Accessible.Button
    Accessible.name: t.title + ", " + t.state_ + (t.charge >= 0 ? ", " + qsTr("battery %1%").arg(Math.round(t.charge * 100)) : "")
    Keys.onReturnPressed: if (t.opens) t.activated()
    Keys.onEnterPressed: if (t.opens) t.activated()
    Keys.onSpacePressed: if (t.opens) t.activated()
    MbPool { anchors.fill: parent; kind: t.opened ? "deep" : "tile"; radius: Theme.r1 + 2; feather: Theme.mbRow; wear: false
        hover: t.opens && hh.hovered; pressed: t.opens && th.pressed; focused: t.activeFocus }
    MbDot { visible: t.opened; x: t.width - 14; y: 10 }
    HoverHandler { id: hh; enabled: t.opens; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: th; enabled: t.opens; onTapped: t.activated() }
    TapHandler { acceptedButtons: Qt.RightButton; enabled: t.menuRows.length > 0; onTapped: Menu.openAtPointer(t.menuRows, null, t.title, 0, 0) }
    SetHeroArt { id: tArt; x: 10; anchors.verticalCenter: parent.verticalCenter; width: 68; height: 82; kind: t.art; state_: t.artState; opacity: t.on || tArt.real || tArt.tile ? 1 : 0.5      // (a tile is never dimmed: the glyph on it says off, T-0184)
        Behavior on opacity { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs } } }
    ColumnLayout {
        id: body
        x: 90; width: t.width - x - 14
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4
        MbT { Layout.fillWidth: true; Layout.rightMargin: t.opened ? 10 : 0; px: 14; tone: 0; font.weight: Font.DemiBold; text: t.title; elide: Text.ElideRight }
        RowLayout {
            Layout.fillWidth: true; spacing: 6
            MbDot { hollow: !t.on; Layout.alignment: Qt.AlignVCenter }
            MbT { Layout.fillWidth: true; px: 11.5; tone: t.failed ? 0 : 1; text: t.state_; elide: Text.ElideRight }
        }
        RowLayout {
            visible: t.charge >= 0; Layout.fillWidth: true; spacing: 8
            MbBar { Layout.fillWidth: true; height: 8; trackH: 3; value: Math.max(0, t.charge); full: t.charge <= 0.15 }
            MbT { px: 11; tone: 1; text: Math.round(t.charge * 100) + "%" }
            MbHot { visible: t.charge >= 0 && t.charge <= 0.15; text: qsTr("LOW") }
        }
        MbT { visible: text !== ""; Layout.fillWidth: true; px: 11; tone: 3; text: t.detail; elide: Text.ElideRight }
        Flow { id: act; Layout.fillWidth: true; Layout.topMargin: 4; spacing: 6; visible: children.length > 0 }
    }
}
