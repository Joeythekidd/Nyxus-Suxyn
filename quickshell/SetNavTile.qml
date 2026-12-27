// SetNavTile.qml - settings-hub-1211: one ROOM or one PAGE as a tile (Home's rooms, every section's pages): its drawn
// disc, its name, what it is doing now in white, and what it is for in the hint white. The whole tile opens it: click,
// Enter or Space, right-click for Open / Copy; arrows walk the grid. `quick` makes it a quick control instead: the tile
// opens the page and the switch on its right flips the thing itself.
import QtQuick
import QtQuick.Layouts
import Quickshell

Item {
    id: t
    property string disc: ""
    property string glyph: "gear"
    property string title: ""
    property string line: ""             // live state ("" = not known: only the blurb shows)
    property string blurb: ""
    property string count: ""
    property bool quick: false
    property bool checked: false
    property bool pending: false
    property bool failed: false
    property int columns: 2              // of the grid it stands in (for the arrows)
    readonly property bool isNavTile: true
    signal activated()
    signal toggled(bool on)

    Layout.fillWidth: true
    Layout.preferredWidth: 1
    Layout.fillHeight: true
    implicitHeight: Math.max(64, words.implicitHeight + 24)
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: t.title + (t.line !== "" ? ", " + t.line : "") + (t.blurb !== "" ? ", " + t.blurb : "")
    Keys.onReturnPressed: t.activated()
    Keys.onEnterPressed: t.activated()
    Keys.onSpacePressed: t.activated()
    function _go(d) {
        var k = t.parent.children, me = [], at = -1;
        for (var i = 0; i < k.length; i++) if (k[i] && k[i].isNavTile === true && k[i].visible) { if (k[i] === t) at = me.length; me.push(k[i]); }
        var to = at + d; if (to < 0 || to >= me.length) return false; me[to].forceActiveFocus(Qt.TabFocusReason); return true;
    }
    Keys.onLeftPressed: function (e) { e.accepted = t._go(-1); }
    Keys.onRightPressed: function (e) { e.accepted = t._go(1); }
    Keys.onUpPressed: function (e) { e.accepted = t._go(-t.columns); }
    Keys.onDownPressed: function (e) { e.accepted = t._go(t.columns); }

    MbPool { anchors.fill: parent; kind: "tile"; radius: Theme.r1 + 2; feather: Theme.mbRow; wear: false
        hover: hh.hovered; pressed: th.pressed; focused: t.activeFocus }
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: th; onTapped: t.activated() }
    TapHandler { acceptedButtons: Qt.RightButton
        onTapped: Menu.openAtPointer([{ label: qsTr("Open"), action: function () { t.activated(); } }].concat(
            t.line !== "" ? [{ separator: true }, { label: qsTr("Copy"), action: function () { Quickshell.execDetached(["wl-copy", "--", t.title + ": " + t.line]); } }] : []), null, t.title, 0, 0) }
    SetDisc { id: dc; x: 12; y: Math.round((parent.height - height) / 2); width: 32; height: 32; size: 32; disc: t.disc; glyph: t.glyph }
    Column {
        id: words
        anchors.verticalCenter: parent.verticalCenter
        x: 56; width: Math.max(20, t.width - x - (t.quick ? 60 : 34))
        spacing: 2
        MbT { width: parent.width; px: 13; tone: 0; font.weight: Font.DemiBold; text: t.title; elide: Text.ElideRight }
        MbT { visible: text !== ""; width: parent.width; px: 11.5; tone: 1; text: t.line; elide: Text.ElideRight }
        MbT { visible: text !== "" && !t.quick; width: parent.width; px: 11; tone: 3; text: t.blurb; wrapMode: Text.WordWrap; maximumLineCount: t.line !== "" ? 1 : 2; elide: Text.ElideRight }
    }
    MbT { visible: !t.quick && t.count !== ""; anchors.verticalCenter: parent.verticalCenter; x: t.width - 16 - width; px: 11; tone: 3; text: t.count }
    NyxIcon { visible: !t.quick && t.count === ""; anchors.verticalCenter: parent.verticalCenter; x: t.width - 14 - width; name: "chev"; size: 12; color: hh.hovered || t.activeFocus ? Theme.mbW : Theme.mbT3 }
    SetSwitch { visible: t.quick; anchors.verticalCenter: parent.verticalCenter; x: t.width - 10 - width; checked: t.checked; pending: t.pending; failed: t.failed
        onToggled: function (v) { t.toggled(v); } }
}
