import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── one tab ──────────────────────────────────────────────────────
Item {
    id: tc
    required property var win
    property var tab: null
    property int idx: 0
    readonly property bool current: tc.idx === win.tabIndex
    readonly property var face: tc.tab ? ((tc.tab.focus === 1 && tc.tab.right) ? tc.tab.right : tc.tab.left) : null
    height: 32
    SmoothRect {
        anchors.fill: parent
        radius: Theme.r2
        color: tcDrop.containsDrag ? Theme.soften(Theme.accent, 0.30)
               : (tc.current ? Theme.soften(Theme.accent, 0.20) : Theme.soften(Theme.textDim, 0.06))
        border.width: 1
        border.color: Theme.soften(tc.current ? Theme.lookSeam : Theme.lookSeam, tc.current ? 0.8 : 0.35)
    }
    HoverWash { anchors.fill: parent; radius: Theme.r2; hovered: tcHov.hovered && !tc.current }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.s4
        anchors.rightMargin: Theme.s2
        spacing: Theme.s3
        SetGlyph {
            name: !tc.face ? "folder" : (tc.face.inTrash ? "trash" : (tc.face.inRecent ? "clock" : (tc.face.inStarred ? "star" : (tc.face.searchMode ? "search" : "folder"))))
            size: 14
            color: tc.current ? Theme.accent : Theme.textMuted
        }
        Text {
            Layout.fillWidth: true
            text: !tc.face ? "" : (tc.face.searchMode ? qsTr("Search: %1").arg(tc.face.filter || "…") : (tc.face.crumb || qsTr("Loading…")))
                  + (tc.tab && tc.tab.right ? "  ⇆" : "")
            color: tc.current ? Theme.text : Theme.textMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            font.weight: tc.current ? Font.DemiBold : Font.Normal
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }
        Item {
            Layout.preferredWidth: 22
            Layout.preferredHeight: 22
            opacity: tc.current || tcHov.hovered ? 1 : 0
            HoverWash { anchors.fill: parent; radius: Theme.r1; hovered: tcxHov.hovered }
            SetGlyph { anchors.centerIn: parent; name: "x"; size: 12; color: tcxHov.hovered ? Theme.text : Theme.textMuted }
            HoverHandler { id: tcxHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: win.closeTab(tc.idx) }
        }
    }
    HoverHandler { id: tcHov; cursorShape: Qt.PointingHandCursor }
    MouseArea {
        anchors.fill: parent
        anchors.rightMargin: 26
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        onClicked: function (m) {
            if (m.button === Qt.MiddleButton) { win.closeTab(tc.idx); return; }
            if (m.button === Qt.RightButton) { win.openMenuAt(tc, Qt.point(m.x, m.y), win.tabEntries(tc.idx), qsTr("Tab")); return; }
            win.switchTab(tc.idx);
        }
    }
    DropArea {
        id: tcDrop
        anchors.fill: parent
        onEntered: function (drag) { if (!drag.hasUrls) { drag.accepted = false; return; } tcSpring.restart(); }
        onExited: tcSpring.stop()
        onDropped: function (drop) {
            tcSpring.stop();
            if (tc.face && !tc.face.virtualView) win.dropUrls(drop, tc.face.currentPath);
        }
    }
    Timer { id: tcSpring; interval: 650; onTriggered: if (tcDrop.containsDrag) win.switchTab(tc.idx) }
}
