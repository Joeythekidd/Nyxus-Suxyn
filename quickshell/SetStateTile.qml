// SetStateTile.qml - settings-hub-1211: one protection, service or part as a tile: its glyph on a black disc, its name,
// the point that says on or not, its state in words and what it is for. `links` = the tile opens the place to change it.
import QtQuick
import QtQuick.Layouts

Item {
    id: t
    property string glyph: "gear"
    property string title: ""
    property string line: ""
    property string blurb: ""
    property bool on: false
    property bool known: true            // false = not read yet: neither on nor off is claimed
    property bool links: false
    signal activated()
    Layout.fillWidth: true
    Layout.preferredWidth: 1
    Layout.fillHeight: true
    implicitHeight: Math.max(64, w.implicitHeight + 24)
    activeFocusOnTab: t.links
    Accessible.role: t.links ? Accessible.Button : Accessible.StaticText
    Accessible.name: t.title + ", " + t.line
    Keys.onReturnPressed: if (t.links) t.activated()
    Keys.onEnterPressed: if (t.links) t.activated()
    Keys.onSpacePressed: if (t.links) t.activated()
    MbPool { anchors.fill: parent; kind: "tile"; radius: Theme.r1 + 2; feather: Theme.mbRow; wear: false; hover: t.links && hh.hovered; pressed: t.links && th.pressed; focused: t.activeFocus }
    HoverHandler { id: hh; enabled: t.links; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: th; enabled: t.links; onTapped: t.activated() }
    SetDisc { x: 12; anchors.verticalCenter: parent.verticalCenter; width: 32; height: 32; size: 32; glyph: t.glyph; opacity: t.on ? 1 : 0.6 }
    ColumnLayout {
        id: w
        x: 56; width: t.width - x - (t.links ? 34 : 14); anchors.verticalCenter: parent.verticalCenter; spacing: 1
        MbT { Layout.fillWidth: true; px: 13; tone: 0; font.weight: Font.DemiBold; text: t.title; elide: Text.ElideRight }
        RowLayout { Layout.fillWidth: true; spacing: 6
            MbDot { visible: t.known; hollow: !t.on; Layout.alignment: Qt.AlignVCenter }
            MbT { Layout.fillWidth: true; px: 11.5; tone: t.on ? 1 : 0; text: t.line; elide: Text.ElideRight } }
        MbT { visible: text !== ""; Layout.fillWidth: true; px: 11; tone: 3; text: t.blurb; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight }
    }
    NyxIcon { visible: t.links; anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; name: "chev"; size: 12; color: Theme.mbT2 }
}
