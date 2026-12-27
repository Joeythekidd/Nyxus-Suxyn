// SetStateTile.qml - settings-hub-1211: one protection, service or part as a tile: its glyph on a black disc, its name,
// the point that says on or not, its state in words and what it is for. `links` = the tile opens the place to change it.
// security-home-1212: a tile can say more than on or not (`state`), and can carry the one button that fixes it (`action`).
//   state   "on" (the accent point) · "attention" (warm) · "off" (red: something that should be on is not) ·
//           "idle" (a ring: optional, or only a report) · "" = from `on`, as before
//   action  the fix in a word or two ("Turn on", "Scan now"); "" = no button. The page does the work in `acted`.
import QtQuick
import QtQuick.Layouts

Item {
    id: t
    property string glyph: "gear"
    property string title: ""
    property string line: ""
    property string blurb: ""
    property bool on: false
    property string state: ""
    property bool known: true            // false = not read yet: neither on nor off is claimed
    property bool links: false
    property string action: ""
    property bool actionBusy: false
    property string actionBusyText: qsTr("Working…")
    signal activated()
    signal acted()
    readonly property string st: t.state !== "" ? t.state : (t.on ? "on" : "idle")
    readonly property bool lit: t.st === "on" || t.st === "attention"
    readonly property bool fixes: t.action !== ""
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
    // the parts start at the top, so a row of tiles reads along one line whether or not a tile carries a fix
    SetDisc { id: tDisc; x: 12; y: 14; width: 32; height: 32; size: 32; glyph: t.glyph; opacity: t.lit || tDisc.real ? 1 : 0.6 }      // (a real thing is never dimmed, T-0166)
    ColumnLayout {
        id: w
        x: 56; y: 12; width: t.width - x - (t.links && !t.fixes ? 34 : 14); spacing: 1
        MbT { Layout.fillWidth: true; px: 13; tone: 0; font.weight: Font.DemiBold; text: t.title; elide: Text.ElideRight }
        RowLayout { Layout.fillWidth: true; spacing: 6
            MbDot { visible: t.known; hollow: t.st === "idle"; tone: t.st === "attention" ? "hot" : t.st === "off" ? "bad" : t.st === "idle" ? "plain" : "live"; Layout.alignment: Qt.AlignVCenter }
            MbT { Layout.fillWidth: true; px: 11.5; tone: t.st === "on" ? 1 : 0; text: t.line; elide: Text.ElideRight } }
        MbT { visible: text !== ""; Layout.fillWidth: true; px: 11; tone: 3; text: t.blurb; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight }
        SetButton {
            visible: t.fixes
            Layout.topMargin: 8
            small: true; text: t.action; busy: t.actionBusy; busyText: t.actionBusyText
            onClicked: t.acted()
        }
    }
    NyxIcon { visible: t.links && !t.fixes; anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; name: "chev"; size: 12; color: Theme.mbT2 }
}
