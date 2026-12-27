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
    required property var strip
    property var tab: null
    property int idx: 0
    readonly property bool current: tc.idx === win.tabIndex
    // The Repeater hands each chip a COPY of its tab as modelData, so later changes to focus/right never reach `tab`.
    // Read the live tab object out of win.tabs instead. Its fields are plain JS (no change signals), and `live` keeps the
    // same object when they change, so every reader below names win.layoutRev itself (relayout bumps it).
    readonly property var live: { win.layoutRev; var ts = win.tabs; return (tc.idx >= 0 && tc.idx < ts.length) ? ts[tc.idx] : tc.tab; }
    readonly property var face: { win.layoutRev; var t = tc.live; return t ? ((t.focus === 1 && t.right) ? t.right : t.left) : null; }
    readonly property bool split: { win.layoutRev; var t = tc.live; return !!(t && t.right); }
    // reorder drag (see FiTabStrip): this chip is the one held, or it slides one slot aside for it
    readonly property bool dragged: strip.dragFrom === tc.idx
    readonly property real aside: strip.dragFrom < 0 || tc.dragged ? 0
        : (strip.dragFrom < tc.idx && tc.idx <= strip.dragTo ? -strip.slot
           : (strip.dragTo <= tc.idx && tc.idx < strip.dragFrom ? strip.slot : 0))
    property real asideNow: tc.aside
    Behavior on asideNow { enabled: strip.dragFrom >= 0; NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
    height: 32
    z: tc.dragged ? 5 : 0
    transform: Translate {
        x: tc.dragged ? Math.max(-tc.idx * strip.slot, Math.min((win.tabs.length - 1 - tc.idx) * strip.slot, strip.dragDx)) : tc.asideNow
    }
    // the held tab is lifted off the row: an opaque floor, so the tabs it passes over do not show through
    SmoothRect { property color swaInk: Theme.swaSheetInk; SwaPool { sheet: true } anchors.fill: parent; radius: Theme.r2; visible: tc.dragged; color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk }
    RoseFace { bare: Theme.mxBleed; SwaPlate {}
        small: true; spillA: 0; ignite: false; sink: false; on: tc.current || tc.dragged || tcDrop.containsDrag; hot: tcHov.hovered; pressed: tcMouse.pressed
        anchors.fill: parent
        radius: Theme.r2
        color: tcDrop.containsDrag ? Theme.soften(Theme.swaAccFill, 0.30)
               : (tc.dragged ? Theme.soften(Theme.swaAccFill, 0.34)
                  : (tc.current ? Theme.soften(Theme.swaAccFill, 0.20) : Theme.soften(Theme.swaWashDim, 0.06)))
        border.width: 1
        border.color: tc.dragged ? Theme.soften(Theme.swaAccFill, 0.9)
                                 : Theme.soften(Theme.swaSeamInk, tc.current ? 0.8 : 0.35)
    }
    HoverWash { visible: !Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: tcHov.hovered && !tc.current && strip.dragFrom < 0; pressed: tcMouse.pressed && !tc.current }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.s4
        anchors.rightMargin: Theme.s2
        spacing: Theme.s3
        // T-0171: the tab's place wears the picture it has in the side list (the home folder, Documents, the Trash ...);
        // a search tab keeps its line mark, and so does any place the theme draws no picture of.
        Item {
            implicitWidth: 14; implicitHeight: 14
            LookIcons.Art {
                id: tcArt
                anchors.centerIn: parent
                size: 16
                name: !tc.face || tc.face.searchMode ? "" : tc.face.inTrash ? "user-trash" : tc.face.inRecent ? "folder-recent" : tc.face.inStarred ? "folder-starred"
                    : String(tc.face.currentPath || "") === tc.win.homePath ? "user-home" : LookIcons.entryName({ "dir": true, "path": tc.face.currentPath })
            }
            SetGlyph { mx: Theme.mx
                visible: !tcArt.drawn
                anchors.centerIn: parent
                name: !tc.face ? "folder" : (tc.face.inTrash ? "trash" : (tc.face.inRecent ? "clock" : (tc.face.inStarred ? "star" : (tc.face.searchMode ? "search" : "folder"))))
                size: 14
                color: tc.current ? Theme.swaAccInk : Theme.swaTextSoft
            }
        }
        Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: !tc.face ? "" : (tc.face.searchMode ? qsTr("Search: %1").arg(tc.face.filter || "…") : (tc.face.crumb || qsTr("Loading…")))
                  + (tc.split ? "  ⇆" : "")
            color: tc.current ? Theme.swaTextValue : Theme.swaTextSoft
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
            HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: tcxHov.hovered }
            SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: "x"; size: 12; color: tcxHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft }
            HoverHandler { id: tcxHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: win.closeTab(tc.idx) }
        }
    }
    HoverHandler { id: tcHov; cursorShape: Qt.PointingHandCursor }
    MouseArea {
        id: tcMouse
        anchors.fill: parent
        anchors.rightMargin: 26
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        preventStealing: true
        property real pressAt: 0             // in the strip's coordinates (the chip itself moves under the pointer)
        // a tab answers on the press, as in a browser; holding on and moving sideways then carries it
        onPressed: function (m) {
            if (m.button !== Qt.LeftButton) return;
            tcMouse.pressAt = tcMouse.mapToItem(tc.strip, m.x, m.y).x;
            if (!tc.current) win.switchTab(tc.idx);
        }
        onPositionChanged: function (m) {
            if (!(tcMouse.pressedButtons & Qt.LeftButton) || win.tabs.length < 2) return;
            var dx = tcMouse.mapToItem(tc.strip, m.x, m.y).x - tcMouse.pressAt;
            if (tc.strip.dragFrom < 0 && Math.abs(dx) < 10) return;
            tc.strip.dragFrom = tc.idx;
            tc.strip.dragDx = dx;
        }
        onReleased: if (tc.strip.dragFrom === tc.idx) tc.strip.endDrag(true)
        onCanceled: if (tc.strip.dragFrom === tc.idx) tc.strip.endDrag(false)
        onClicked: function (m) {
            if (m.button === Qt.MiddleButton) { win.closeTab(tc.idx); return; }
            if (m.button === Qt.RightButton) win.openMenuAt(tc, Qt.point(m.x, m.y), win.tabEntries(tc.idx), qsTr("Tab"));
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
