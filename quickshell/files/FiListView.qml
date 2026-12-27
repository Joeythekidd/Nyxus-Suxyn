import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

ListView {
    id: listView
    required property var win
    required property var headerItem
    required property var paneDrag
    required property var pn
    anchors.top: headerItem.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.margins: Theme.s2
    visible: pn.viewMode !== "grid"
    clip: true
    cacheBuffer: 400
    spacing: 0
    model: pn.viewMode === "grid" ? [] : pn.shown
    interactive: false              // a press-and-drag on a row is a FILE drag
    boundsBehavior: Flickable.StopAtBounds

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad   // a touchpad swipe scrolls too (Qt's default is the mouse wheel only)
        target: null
        onWheel: function (ev) {
            if (ev.modifiers & Qt.ControlModifier) {
                pn.zoomAcc += ev.angleDelta.y; if (Math.abs(pn.zoomAcc) < 120) return; var zu = pn.zoomAcc > 0; pn.zoomAcc = 0; pn.setZoom(pn.zoom + (zu ? 1 : -1));
                return;
            }
            var dy = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y / 120 * 66;
            var maxY = Math.max(0, listView.contentHeight - listView.height);
            listView.contentY = Math.max(0, Math.min(maxY, listView.contentY - dy));
        }
    }
    // Empty space: click clears, a drag draws a band, right-click is the folder menu,
    // the mouse's back / forward buttons step through history.
    MouseArea {
        id: listBg
        // UNDER the rows (the grid's gridBg has always had this). Without it this area sat
        // on top of every row and took the press, so a press-and-move on a file drew a
        // selection band instead of dragging the file (owner 2026-12-01: "trying to drag a
        // file, it doesn't seem to be working"; reproduced with a real pointer in the fence).
        z: -1
        width: listView.width
        height: Math.max(listView.height, listView.contentHeight)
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
            if (mouse.button === Qt.RightButton) { win.openViewMenu(pn, listBg, Qt.point(mouse.x, mouse.y)); return; }
            listBg.base = held ? Object.assign({}, pn.sel) : ({});
            listBg.ax = listBg.bx = mouse.x;
            listBg.ay = listBg.by = mouse.y;
            listBg.banding = false;
        }
        onPositionChanged: function (mouse) {
            if (!(mouse.buttons & Qt.LeftButton) || win.pickMode) return;
            listBg.bx = Math.max(0, Math.min(listView.width, mouse.x));
            listBg.by = Math.max(0, Math.min(listBg.height, mouse.y));
            if (!listBg.banding && (Math.abs(listBg.bx - listBg.ax) > 4 || Math.abs(listBg.by - listBg.ay) > 4))
                listBg.banding = true;
            if (listBg.banding)
                pn.bandSelectList(Math.min(listBg.ay, listBg.by), Math.max(listBg.ay, listBg.by), listBg.base);
        }
        onReleased: listBg.banding = false
        onCanceled: listBg.banding = false
    }
    Rectangle {
        z: 20
        visible: listBg.banding
        x: Math.min(listBg.ax, listBg.bx)
        y: Math.min(listBg.ay, listBg.by)
        width: Math.abs(listBg.bx - listBg.ax)
        height: Math.abs(listBg.by - listBg.ay)
        color: Theme.soften(Theme.swaAccFill, 0.16)
        border.width: Theme.hair
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.85)
    }

    delegate: Item {
        id: rowItem
        required property var modelData
        required property int index
        width: listView.width
        height: pn.rowH
        readonly property bool chosen: pn.isSel(rowItem.modelData.path) || (win.pickMode && win.isPicked(rowItem.modelData.path))
        readonly property string thumbSrc: win.thumbFor(rowItem.modelData)
        readonly property bool compact: pn.viewMode === "columns"
        readonly property bool lit: rowHov.hovered || rowItem.chosen       // under the pointer or chosen: its words are at full white
        opacity: win.isCut(rowItem.modelData.path) ? 0.5 : 1
        z: pn.editPath === rowItem.modelData.path ? 5 : 0          // the name box and its "why not" line sit above the next rows
        Accessible.role: Accessible.ListItem
        Accessible.name: rowItem.modelData.name + ((rowItem.modelData.dir) ? ", " + qsTr("folder") : "")
        Accessible.selectable: true
        Accessible.selected: rowItem.chosen
        Accessible.focusable: true
        RoseFace {
            asRow: true; on: rowItem.chosen || rowDrop.containsDrag; rowLit: pn.isActive ? 0.5 : 0.25
            anchors.fill: parent
            anchors.topMargin: 1
            anchors.bottomMargin: 1
            radius: Theme.r1
            color: rowItem.chosen || rowDrop.containsDrag ? Theme.soften(Theme.swaAccFill, pn.isActive ? 0.22 : 0.12) : "transparent"
            border.width: rowItem.chosen || rowDrop.containsDrag ? Theme.hair : 0
            border.color: Theme.soften(rowDrop.containsDrag ? Theme.swaAccInk : Theme.swaSeamInk, 0.8)
        }
        // the keyboard is here: the shell's one focus ring, inside the row's own bounds so it never lies on a neighbour
        Loader {
            active: body.activeFocus && listView.pn.ringAt(rowItem.index, rowItem.chosen)
            anchors.fill: parent; anchors.margins: 2
            z: 2
            sourceComponent: FocusRing { active: true; radius: Theme.rose ? Theme.rIn : Theme.r1 }
        }
        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.rose ? Theme.rIn : Theme.r1; hovered: rowHov.hovered && !rowItem.chosen }
        FiLight { anchors.fill: parent; anchors.bottomMargin: 1; inset: Theme.r1; on: rowHov.hovered; at: rowHov.point.position.x }
        SwaMark { on: rowItem.chosen; hover: rowHov.hovered; inset: 4 }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.s4
            anchors.rightMargin: Theme.s5
            spacing: Theme.s4
            Item {
                Layout.preferredWidth: 28
                Layout.preferredHeight: Math.min(28, pn.rowH - 6)
                Loader { active: Theme.mxBleed && !rowThumb.visible && !rowArt.visible; anchors.centerIn: parent; width: Math.min(28, parent.height); height: width
                    sourceComponent: MbPool { kind: "soft"; plain: true; radius: Theme.r1; wear: false; reading: false; feather: [0, 0, 0] } }
                // T-0133: the entry's nyxus-4k picture, as the file is, in the slot the glyph and its pool had. A kind
                // the theme does not draw, another icon theme as the look's, or a file that will not load keeps the glyph.
                Image {
                    id: rowArt
                    readonly property string art: LookIcons.entryArt(rowItem.modelData)
                    readonly property int px: Math.min(24, parent.height)
                    anchors.centerIn: parent
                    width: px; height: px
                    visible: !rowThumb.visible && art !== "" && status !== Image.Error
                    source: art
                    sourceSize: Qt.size(Math.round(px * Theme.dpr), Math.round(px * Theme.dpr))
                    asynchronous: false
                    smooth: true
                }
                SetGlyph { mx: Theme.mx
                    anchors.centerIn: parent
                    visible: !rowThumb.visible && !rowArt.visible
                    name: win.glyphName(rowItem.modelData)
                    size: pn.rowH >= 44 ? 20 : 16
                    color: rowItem.lit ? Theme.swaIcePrime : rowItem.modelData.dir ? Theme.swaAccInk : (rowItem.modelData.hidden ? Theme.swaTextLabel : Theme.swaTextSoft)
                }
                Image {
                    id: rowThumb
                    anchors.fill: parent
                    visible: pn.rowH >= 36 && rowItem.thumbSrc.length > 0 && status === Image.Ready
                    source: rowItem.thumbSrc.length && pn.rowH >= 36 ? "file://" + rowItem.thumbSrc : ""
                    sourceSize.width: 64
                    sourceSize.height: 64
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                }
            }
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 96
                textFormat: Text.PlainText
                text: rowItem.modelData.name
                color: rowItem.modelData.hidden && !rowItem.lit ? Theme.swaTextSoft : Theme.swaTextValue
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                font.weight: rowItem.chosen ? Font.Medium : Font.Normal
                elide: Text.ElideMiddle
                renderType: Theme.textCrisp
                FiNameEdit {
                    win: listView.win
                    pn: listView.pn
                    path: rowItem.modelData.path
                    anchors.verticalCenter: parent.verticalCenter
                    x: -Theme.s2
                    width: parent.width + Theme.s2
                }
            }
            SetGlyph { mx: Theme.mx
                visible: !!rowItem.modelData.starred
                name: "star"
                size: 12
                color: Theme.swaAccInk
            }
            SetGlyph { mx: Theme.mx
                visible: !!rowItem.modelData.link && !rowItem.compact
                name: "share"
                size: 12
                color: Theme.swaTextLabel
            }
            Text {
                visible: rowItem.modelData.via === "contents" && !rowItem.compact
                text: qsTr("text match")
                color: Theme.swaAccInk
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
            Text {
                visible: pn.showWhere && !rowItem.compact
                Layout.preferredWidth: Theme.typePx(190)
                textFormat: Text.PlainText
                text: pn.inTrash ? win.tildify(rowItem.modelData.orig || "") : (rowItem.modelData.where || "")
                color: Theme.swaTextLabel
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideMiddle
                renderType: Theme.textCrisp
            }
            Text {
                visible: !rowItem.compact && pn.showSize
                Layout.preferredWidth: Theme.typePx(win.colW.size)
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: rowItem.modelData.sizeText || ""
                color: Theme.swaTextLabel
                font.family: Theme.swaNum
                font.pixelSize: Theme.tCaption
                font.features: ({ "tnum": 1 })
                renderType: Theme.textCrisp
            }
            Text {
                visible: pn.showKind && !rowItem.compact
                Layout.preferredWidth: Theme.typePx(win.colW.kind)
                Layout.leftMargin: Theme.s5
                textFormat: Text.PlainText
                text: win.kindText(rowItem.modelData)
                color: Theme.swaTextLabel
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            Text {
                visible: !rowItem.compact && pn.showDate
                Layout.preferredWidth: Theme.typePx(win.colW.date)
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: rowItem.modelData.mtimeText || ""
                color: Theme.swaTextLabel
                font.family: Theme.swaNum
                font.pixelSize: Theme.tCaption
                font.features: ({ "tnum": 1 })
                renderType: Theme.textCrisp
            }
            SetGlyph { mx: Theme.mx
                visible: rowItem.compact && rowItem.modelData.dir
                name: "chev"
                size: 12
                color: Theme.swaTextLabel
            }
        }
        HoverHandler { id: rowHov; cursorShape: Qt.PointingHandCursor }
        // dragged OUT through the pane's one drag source (paneDrag, in Pane)
        MouseArea {
            id: rowMouse
            anchors.fill: parent
            enabled: pn.editPath !== rowItem.modelData.path
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton | Qt.BackButton | Qt.ForwardButton
            drag.target: pn.inTrash ? null : paneDrag
            drag.threshold: 10
            drag.onActiveChanged: if (rowMouse.drag.active) pn.startFileDrag(
                rowItem.chosen && !win.pickMode ? pn.selPaths : [rowItem.modelData.path],
                rowItem.thumbSrc.length ? "file://" + rowItem.thumbSrc
                    : Quickshell.iconPath(rowItem.modelData.dir ? "folder" : "text-x-generic", true))
            onPressed: function (mouse) {
                pn.endEdit();
                win.focusPane(pn);
                body.forceActiveFocus();
                if (mouse.button === Qt.BackButton) { pn.back(); return; }
                if (mouse.button === Qt.ForwardButton) { pn.forward(); return; }
                if (win.pickMode || mouse.button !== Qt.LeftButton) return;
                if (!rowItem.chosen && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                    pn.selectOnly(rowItem.modelData.path, rowItem.index);
            }
            onClicked: function (mouse) {
                if (mouse.button === Qt.MiddleButton) {
                    if (rowItem.modelData.dir && !pn.inTrash) win.newTab(rowItem.modelData.path, false);
                    return;
                }
                if (mouse.button === Qt.RightButton) {
                    if (win.pickMode) return;
                    if (!rowItem.chosen) pn.selectOnly(rowItem.modelData.path, rowItem.index);
                    win.openFileContext(pn, rowItem, rowItem.modelData.path, rowItem.modelData.dir,
                                        Qt.point(mouse.x, mouse.y),
                                        pn.selPaths.length > 1 ? qsTr("%1 items").arg(pn.selPaths.length) : rowItem.modelData.name);
                    return;
                }
                if (mouse.button !== Qt.LeftButton) return;
                if (win.pickMode) { win.openEntry(pn, rowItem.modelData); return; }
                pn.clickRow(rowItem.index, rowItem.modelData, mouse.modifiers);
                if (rowItem.compact && rowItem.modelData.dir && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                    colOpen.restart();
            }
            onDoubleClicked: function (mouse) {
                if (mouse.button !== Qt.LeftButton) return;
                colOpen.stop();
                if (win.pickMode) { win.pickDouble(pn, rowItem.modelData); return; }
                win.openEntry(pn, rowItem.modelData);
            }
        }
        // columns view: a single click on a folder opens its column (after the double-click window)
        Timer { id: colOpen; interval: 260; onTriggered: pn.go(rowItem.modelData.path) }
        DropArea {
            id: rowDrop
            anchors.fill: parent
            enabled: rowItem.modelData.dir && !pn.virtualView
            onEntered: function (drag) {
                if (!drag.hasUrls || (win.ownDrag && rowItem.chosen)) { drag.accepted = false; return; }
                spring.restart();
            }
            onExited: spring.stop()
            onDropped: function (drop) { spring.stop(); win.dropUrls(drop, rowItem.modelData.path); }
        }
        // spring-loaded folder: hold a drag over it and it opens
        Timer { id: spring; interval: 1100; onTriggered: if (rowDrop.containsDrag) pn.go(rowItem.modelData.path) }
    }
}
