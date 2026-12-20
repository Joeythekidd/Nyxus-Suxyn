// PhoneRailRow.qml — phone-hub-1211: one row of the phone rail (PhoneRail.qml): a phone glyph, the name and what
// the phone is doing now, with a status lamp. The picked row is a raised plate (MxRaised `on`), hover lifts it.
import QtQuick
import QtQuick.Layouts

Item {
    id: row
    property string key: ""
    property string title: ""
    property string sub: ""
    property bool android: false
    property int lamp: 0                 // MxLamp quiet: 0 lit, 1 dim, 2 ring
    property bool on: false
    signal chosen()
    Layout.fillWidth: true
    Layout.preferredHeight: 48
    PhoneRaised { anchors.fill: parent; radius: Theme.r1; visible: row.on || hov.hovered; on: row.on; hot: hov.hovered; point: true }
    NyxIcon { x: Theme.s5; anchors.verticalCenter: parent.verticalCenter; name: "phone"; size: 16; color: row.on ? Theme.phLight : Theme.phT2 }
    Column {
        x: Theme.s5 + 28; anchors.verticalCenter: parent.verticalCenter
        width: row.width - x - Theme.s4
        spacing: 1
        PhoneT { width: parent.width; px: 13; tone: 1; text: row.title; elide: Text.ElideRight }
        Row {
            spacing: Theme.s3
            PhoneLamp { anchors.verticalCenter: parent.verticalCenter; quiet: row.lamp; scale: 0.8 }
            PhoneT { px: 11; tone: 2; text: row.sub; width: Math.min(implicitWidth, row.width - 60); elide: Text.ElideRight }
        }
    }
    HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: row.chosen() }
    Accessible.role: Accessible.ListItem
    Accessible.name: row.title + ", " + row.sub
}
