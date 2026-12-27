import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ancestor columns (Miller)
Flickable {
    id: colFlick
    required property var win
    required property var pn
    required property var previewCol
    required property var well
    visible: pn.viewMode === "columns" && pn.colChain.length > 0
    Layout.fillHeight: true
    // whole columns only: never a sliver of a half-scrolled one
    Layout.preferredWidth: Math.min(pn.colChain.length,
                                    Math.max(1, Math.floor((well.width - 260 - (previewCol.visible ? 240 : 0)) / 200))) * 200
    clip: true
    contentWidth: colRow.width
    contentHeight: height
    flickableDirection: Flickable.HorizontalFlick
    boundsBehavior: Flickable.StopAtBounds
    contentX: Math.max(0, contentWidth - width)
    Row {
        id: colRow
        height: colFlick.height
        Repeater {
            model: pn.colChain
            delegate: Item {
                id: colItem
                required property var modelData
                width: 200
                height: colRow.height
                FiHair { upright: true; anchors.right: parent.right }
                Text {
                    visible: colItem.modelData.entries === null
                    anchors.centerIn: parent
                    text: qsTr("Reading…")
                    color: Theme.swaTextLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    renderType: Theme.textCrisp
                }
                ListView {
                    id: colList
                    anchors.fill: parent
                    anchors.margins: Theme.s2
                    anchors.rightMargin: Theme.s2 + Theme.hair
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: colItem.modelData.entries || []
                    Component.onCompleted: {
                        var es = colItem.modelData.entries || [];
                        for (var i = 0; i < es.length; i++) if (es[i].path === colItem.modelData.next) { colList.positionViewAtIndex(i, ListView.Center); break; }
                    }
                    delegate: Item {
                        id: colRowItem
                        required property var modelData
                        readonly property bool onPath: colRowItem.modelData.path === colItem.modelData.next
                        width: colList.width
                        height: 30
                        SmoothRect { property color swaInk: colRowDrop.containsDrag ? Theme.swaFill(Theme.swaAccFill, 0.30) : (colRowItem.onPath ? Theme.swaFill(Theme.swaAccFill, 0.16) : "transparent"); SwaPool {}
                            anchors.fill: parent
                            radius: Theme.r1
                            color: Theme.mxBleed ? "transparent" : colRowDrop.containsDrag ? Theme.soften(Theme.swaAccFill, 0.30)
                                   : (colRowItem.onPath ? Theme.soften(Theme.swaAccFill, 0.16) : "transparent")
                        }
                        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.rose ? Theme.rIn : Theme.r1; hovered: colRowHov.hovered && !colRowItem.onPath }
                        FiLight { anchors.fill: parent; inset: Theme.r1; on: colRowHov.hovered; at: colRowHov.point.position.x }
                        SetGlyph { mx: Theme.mx
                            id: colGlyph
                            x: Theme.s3
                            anchors.verticalCenter: parent.verticalCenter
                            name: win.glyphName(colRowItem.modelData)
                            size: 14
                            color: colRowItem.modelData.dir ? Theme.swaAccInk : Theme.swaTextSoft
                            visible: !colArt.visible
                        }
                        // T-0133: the entry's nyxus-4k picture over the glyph's place (the glyph keeps the row's measure)
                        Image {
                            id: colArt
                            readonly property string art: LookIcons.entryArt(colRowItem.modelData)
                            anchors.centerIn: colGlyph
                            width: 20; height: 20
                            visible: art !== "" && status !== Image.Error
                            source: art
                            sourceSize: Qt.size(Math.round(20 * Theme.dpr), Math.round(20 * Theme.dpr))
                            asynchronous: false
                            smooth: true
                        }
                        Text {
                            anchors.left: colGlyph.right
                            anchors.leftMargin: Theme.s3
                            anchors.right: colChevron.left
                            anchors.rightMargin: Theme.s2
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: colRowItem.modelData.name
                            color: colRowItem.onPath || colRowHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft
                            Behavior on color { ColorAnimation { duration: Theme.durHover } }
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            font.weight: colRowItem.onPath ? Font.DemiBold : Font.Normal
                            elide: Text.ElideRight
                            renderType: Theme.textCrisp
                        }
                        SetGlyph { mx: Theme.mx
                            id: colChevron
                            visible: colRowItem.modelData.dir
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.s3
                            anchors.verticalCenter: parent.verticalCenter
                            name: "chev"
                            size: 12
                            color: Theme.swaTextLabel
                        }
                        HoverHandler { id: colRowHov; cursorShape: Qt.PointingHandCursor }
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                            onClicked: function (m) {
                                var e = colRowItem.modelData;
                                if (m.button === Qt.MiddleButton && e.dir) { win.newTab(e.path); return; }
                                if (e.dir) pn.go(e.path);
                                else pn.showInFolder(e.path);
                            }
                            onDoubleClicked: { if (!colRowItem.modelData.dir && !win.pickMode) win.runOp(["open", colRowItem.modelData.path], null); }
                        }
                        DropArea {
                            id: colRowDrop
                            anchors.fill: parent
                            enabled: colRowItem.modelData.dir
                            onEntered: function (drag) { if (!drag.hasUrls) drag.accepted = false; }
                            onDropped: function (drop) { win.dropUrls(drop, colRowItem.modelData.path); }
                        }
                    }
                }
            }
        }
    }
}
