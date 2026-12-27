import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── grid (thumbnails) ────────────────────────
GridView {
    id: gridView
    required property var win
    required property var paneDrag
    required property var pn
    anchors.fill: parent
    anchors.margins: Theme.s3
    visible: pn.viewMode === "grid"
    clip: true
    interactive: false
    boundsBehavior: Flickable.StopAtBounds
    readonly property int cols: Math.max(1, Math.floor(width / pn.cellBase))
    cellWidth: Math.floor(width / cols)
    cellHeight: pn.cellBase + 30
    model: pn.viewMode === "grid" ? pn.shown : []
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad   // a touchpad swipe scrolls too (Qt's default is the mouse wheel only)
        target: null
        onWheel: function (ev) {
            if (ev.modifiers & Qt.ControlModifier) { pn.zoomAcc += ev.angleDelta.y; if (Math.abs(pn.zoomAcc) < 120) return; var zu = pn.zoomAcc > 0; pn.zoomAcc = 0; pn.setZoom(pn.zoom + (zu ? 1 : -1)); return; }
            var dy = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y / 120 * 66;
            var maxY = Math.max(0, gridView.contentHeight - gridView.height);
            gridView.contentY = Math.max(0, Math.min(maxY, gridView.contentY - dy));
        }
    }
    MouseArea {
        id: gridBg
        z: -1
        width: gridView.width
        height: Math.max(gridView.height, gridView.contentHeight)
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.BackButton | Qt.ForwardButton
        property real ax: 0
        property real ay: 0
        property real bx: 0
        property real by: 0
        property bool banding: false
        property var base: ({})
        onPressed: function (mouse) {
            pn.endEdit();
            win.focusPane(pn);
            body.forceActiveFocus();
            if (mouse.button === Qt.BackButton) { pn.back(); return; }
            if (mouse.button === Qt.ForwardButton) { pn.forward(); return; }
            var held = (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) !== 0;
            if (!held) pn.sel = ({});
            if (mouse.button === Qt.RightButton) { win.openViewMenu(pn, gridBg, Qt.point(mouse.x, mouse.y)); return; }
            gridBg.base = held ? Object.assign({}, pn.sel) : ({});
            gridBg.ax = gridBg.bx = mouse.x;
            gridBg.ay = gridBg.by = mouse.y;
            gridBg.banding = false;
        }
        onPositionChanged: function (mouse) {
            if (!(mouse.buttons & Qt.LeftButton) || win.pickMode) return;
            gridBg.bx = Math.max(0, Math.min(gridView.width, mouse.x));
            gridBg.by = Math.max(0, Math.min(gridBg.height, mouse.y));
            if (!gridBg.banding && (Math.abs(gridBg.bx - gridBg.ax) > 4 || Math.abs(gridBg.by - gridBg.ay) > 4))
                gridBg.banding = true;
            if (gridBg.banding)
                pn.bandSelectGrid(Math.min(gridBg.ax, gridBg.bx), Math.min(gridBg.ay, gridBg.by),
                                  Math.max(gridBg.ax, gridBg.bx), Math.max(gridBg.ay, gridBg.by), gridBg.base);
        }
        onReleased: gridBg.banding = false
        onCanceled: gridBg.banding = false
    }
    Rectangle {
        z: 20
        visible: gridBg.banding
        x: Math.min(gridBg.ax, gridBg.bx)
        y: Math.min(gridBg.ay, gridBg.by)
        width: Math.abs(gridBg.bx - gridBg.ax)
        height: Math.abs(gridBg.by - gridBg.ay)
        color: Theme.soften(Theme.swaAccFill, 0.16)
        border.width: Theme.hair
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.85)
    }
    delegate: Item {
        id: cell
        required property var modelData
        required property int index
        width: gridView.cellWidth
        height: gridView.cellHeight
        readonly property bool chosen: pn.isSel(cell.modelData.path) || (win.pickMode && win.isPicked(cell.modelData.path))
        readonly property string thumbSrc: win.thumbFor(cell.modelData)
        readonly property int tile: pn.cellBase - 28
        readonly property string badge: gridView.win.typeBadge(cell.modelData)
        opacity: win.isCut(cell.modelData.path) ? 0.5 : 1
        z: pn.editPath === cell.modelData.path ? 5 : 0          // the name box and its "why not" line sit above the next rows
        Accessible.role: Accessible.ListItem
        Accessible.name: cell.modelData.name + ((cell.modelData.dir) ? ", " + qsTr("folder") : "")
        Accessible.selectable: true
        Accessible.selected: cell.chosen
        Accessible.focusable: true
        RoseFace {
            asRow: true; on: cell.chosen || cellDrop.containsDrag; roseRadius: Theme.rPlate; rowLit: pn.isActive ? 0.5 : 0.25
            anchors.fill: parent
            anchors.margins: 4
            radius: Theme.r2
            color: cell.chosen || cellDrop.containsDrag ? Theme.soften(Theme.swaAccFill, pn.isActive ? 0.22 : 0.12) : "transparent"
            border.width: cell.chosen || cellDrop.containsDrag ? Theme.hair : 0
            border.color: Theme.soften(Theme.swaSeamInk, 0.8)
        }
        // the keyboard is here: the shell's one focus ring, on a chosen tile too
        Loader {
            active: body.activeFocus && gridView.pn.ringAt(cell.index, cell.chosen)
            anchors.fill: parent; anchors.margins: 6
            z: 2
            sourceComponent: FocusRing { active: true; radius: Theme.rose ? Theme.rPlate : Theme.r2 }
        }
        HoverWash { rose: Theme.rose; anchors.fill: parent; anchors.margins: 4; radius: Theme.rose ? Theme.rPlate : Theme.r2; hovered: cellHov.hovered && !cell.chosen }
        FiLight { anchors.fill: parent; anchors.margins: 4; inset: Theme.r2; on: cellHov.hovered; at: cellHov.point.position.x - 4 }
        SwaMark { on: cell.chosen; hover: cellHov.hovered; side: "top"; inset: 12 }
        Item {
            id: tileBox
            width: cell.tile
            height: cell.tile
            x: Math.round((cell.width - width) / 2)
            y: Theme.s3
            // the picture rises to the hand and gives under a press; the name stays where it is
            scale: cellMouse.pressed ? 0.98 : cellHov.hovered ? 1.05 : 1
            Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
            SetGlyph { mx: Theme.mx
                anchors.centerIn: parent
                visible: !cellThumb.visible && !cellArt.visible
                name: win.glyphName(cell.modelData)
                size: Math.round(cell.tile * 0.62)
                color: cell.modelData.dir || cellHov.hovered ? Theme.swaAccInk : Theme.swaTextSoft
            }
            // T-0133: the entry's nyxus-4k picture, as the file is (no plate, no tint, no effect). A kind the theme
            // does not draw, another icon theme as the look's, or a file that will not load keeps the glyph above.
            Image {
                id: cellArt
                readonly property string art: LookIcons.entryArt(cell.modelData)
                readonly property int px: Math.round(cell.tile * 0.8)
                anchors.centerIn: parent
                width: px; height: px
                visible: !cellThumb.visible && art !== "" && status !== Image.Error
                source: art
                sourceSize: Qt.size(Math.round(px * Theme.dpr), Math.round(px * Theme.dpr))
                asynchronous: false
                smooth: true
            }
            Image {
                id: cellThumb
                anchors.fill: parent
                anchors.margins: 2
                visible: cell.thumbSrc.length > 0 && status === Image.Ready
                source: cell.thumbSrc.length ? "file://" + cell.thumbSrc : ""
                sourceSize.width: 256
                sourceSize.height: 256
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
            }
            SetGlyph { mx: Theme.mx
                visible: !!cell.modelData.starred
                anchors.right: parent.right
                anchors.top: parent.top
                name: "star"
                size: 12
                color: Theme.swaAccInk
            }
            // what it is, in the words of the foot strip's badges: a picture or a drawn page does not say PNG or ODT
            Rectangle {
                visible: cell.badge.length > 0 && cell.tile >= 72
                anchors.right: parent.right; anchors.bottom: parent.bottom
                width: Math.max(height, badgeText.implicitWidth + 2 * Theme.s3); height: 16
                radius: height / 2
                antialiasing: true
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.tint(Theme.swaVoid, Theme.soften(Theme.calTodayPool, 0.5)) }
                    GradientStop { position: 1; color: Theme.calTodayPool }
                }
                Text {
                    id: badgeText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: cell.badge
                    color: Theme.swaTextValue
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Font.Bold
                    font.letterSpacing: 0.6
                    renderType: Theme.textCrisp
                }
            }
        }
        Text {
            anchors.top: tileBox.bottom
            anchors.topMargin: Theme.s2
            x: Theme.s4 + Theme.s1               // clear of the focus ring
            width: cell.width - 2 * x
            textFormat: Text.PlainText
            text: cell.modelData.name
            color: cell.modelData.hidden && !cellHov.hovered ? Theme.swaTextSoft : Theme.swaTextValue
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            font.weight: cell.chosen ? Font.Medium : Font.Normal
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WrapAnywhere
            maximumLineCount: 2
            elide: Text.ElideRight
            renderType: Theme.textCrisp
            FiNameEdit {
                win: gridView.win
                pn: gridView.pn
                path: cell.modelData.path
                centred: true
                anchors.top: parent.top
                anchors.topMargin: -4
                x: -Theme.s2
                width: parent.width + 2 * Theme.s2
            }
        }
        HoverHandler { id: cellHov; cursorShape: Qt.PointingHandCursor }
        // dragged OUT through the pane's one drag source (paneDrag, in Pane)
        MouseArea {
            id: cellMouse
            anchors.fill: parent
            enabled: pn.editPath !== cell.modelData.path
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton | Qt.BackButton | Qt.ForwardButton
            drag.target: pn.inTrash ? null : paneDrag
            drag.threshold: 10
            drag.onActiveChanged: if (cellMouse.drag.active) pn.startFileDrag(
                cell.chosen && !win.pickMode ? pn.selPaths : [cell.modelData.path],
                cell.thumbSrc.length ? "file://" + cell.thumbSrc
                    : Quickshell.iconPath(cell.modelData.dir ? "folder" : "text-x-generic", true))
            onPressed: function (mouse) {
                pn.endEdit();
                win.focusPane(pn);
                body.forceActiveFocus();
                if (mouse.button === Qt.BackButton) { pn.back(); return; }
                if (mouse.button === Qt.ForwardButton) { pn.forward(); return; }
                if (win.pickMode || mouse.button !== Qt.LeftButton) return;
                if (!cell.chosen && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                    pn.selectOnly(cell.modelData.path, cell.index);
            }
            onClicked: function (mouse) {
                if (mouse.button === Qt.MiddleButton) {
                    if (cell.modelData.dir && !pn.inTrash) win.newTab(cell.modelData.path, false);
                    return;
                }
                if (mouse.button === Qt.RightButton) {
                    if (win.pickMode) return;
                    if (!cell.chosen) pn.selectOnly(cell.modelData.path, cell.index);
                    win.openFileContext(pn, cell, cell.modelData.path, cell.modelData.dir, Qt.point(mouse.x, mouse.y),
                                        pn.selPaths.length > 1 ? qsTr("%1 items").arg(pn.selPaths.length) : cell.modelData.name);
                    return;
                }
                if (mouse.button !== Qt.LeftButton) return;
                if (win.pickMode) { win.openEntry(pn, cell.modelData); return; }
                pn.clickRow(cell.index, cell.modelData, mouse.modifiers);
            }
            onDoubleClicked: function (mouse) {
                if (mouse.button !== Qt.LeftButton) return;
                if (win.pickMode) { win.pickDouble(pn, cell.modelData); return; }
                win.openEntry(pn, cell.modelData);
            }
        }
        DropArea {
            id: cellDrop
            anchors.fill: parent
            enabled: cell.modelData.dir && !pn.virtualView
            onEntered: function (drag) {
                if (!drag.hasUrls || (win.ownDrag && cell.chosen)) { drag.accepted = false; return; }
                cellSpring.restart();
            }
            onExited: cellSpring.stop()
            onDropped: function (drop) { cellSpring.stop(); win.dropUrls(drop, cell.modelData.path); }
        }
        Timer { id: cellSpring; interval: 1100; onTriggered: if (cellDrop.containsDrag) pn.go(cell.modelData.path) }
    }
}
