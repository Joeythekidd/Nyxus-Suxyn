// StoreTile — one app on a shelf or in a category grid. Click / Enter / Space
// opens its details, right-click / the Menu key opens its menu, Tab and the
// arrow keys move between tiles. Icon, name, a two-line summary, where it comes
// from, its size, and the one action it needs now.
import ".."
import QtQuick
import QtQuick.Layouts

Item {
    id: tile
    property var store: null
    property var app: ({})
    property string ctx: ""
    readonly property bool hot: hov.hovered || tile.activeFocus
    readonly property bool inst: tile.store ? tile.store.isInstalled(tile.app) : false
    readonly property var upd: tile.store ? tile.store.updateFor(tile.app) : null
    implicitWidth: 220
    implicitHeight: 156
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: String(tile.app.name || "") + (tile.inst ? ", " + qsTr("installed") : "")
        + (tile.upd ? ", " + qsTr("update available") : "")
    Accessible.description: String(tile.app.summary || "")
    Accessible.focusable: true
    Accessible.onPressAction: tile.store.openDetail(tile.app)

    Keys.onReturnPressed: tile.store.openDetail(tile.app)
    Keys.onEnterPressed: tile.store.openDetail(tile.app)
    Keys.onSpacePressed: tile.store.openDetail(tile.app)
    Keys.onMenuPressed: tile.store.appMenu(tile.app, tile.ctx)
    Keys.onRightPressed: { var n = tile.nextItemInFocusChain(true); if (n) n.forceActiveFocus(); }
    Keys.onLeftPressed: { var n = tile.nextItemInFocusChain(false); if (n) n.forceActiveFocus(); }

    RoseFace { bare: Theme.mxBleed; SwaPlate {}
        roseRadius: Theme.rPlate; hot: hov.hovered; pressed: tap.pressed
        anchors.fill: parent
        radius: Theme.r2
        color: Theme.soften(Theme.swaVoid, tile.hot ? 0.50 : 0.34)
        border.width: Theme.hair
        border.color: tile.hot ? Theme.soften(Theme.swaSeamInk, Theme.aFocus) : Theme.soften(Theme.swaWashInk, Theme.aWash)
        Behavior on border.color { ColorAnimation { duration: Theme.durQuick } }
    }
    HoverWash { visible: !Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: hov.hovered; pressed: tap.pressed }
    Rectangle {
        anchors.fill: parent
        anchors.margins: -2
        radius: Theme.r2 + 2
        color: "transparent"
        visible: tile.activeFocus
        border.width: 2
        border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(Theme.swaRingInk, Theme.aFocus)) : Theme.soften(Theme.swaRingInk, Theme.aFocus)
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.s5
        spacing: Theme.s3

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s5
            StoreIcon {
                size: 48
                path: tile.store ? tile.store.iconOf(tile.app) : ""
                glyph: tile.store ? tile.store.glyphFor(tile.app) : "box"
                Layout.alignment: Qt.AlignTop
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: tile.app.name || tile.app.id || ""
                    color: Theme.swaText
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tHead
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: tile.app.summary || ""
                    color: Theme.swaTextMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    lineHeight: 1.1
                }
            }
        }
        Item { Layout.fillHeight: true }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            StoreChip {
                text: tile.store ? tile.store.srcLabel(tile.app) : ""
                tone: tile.store ? tile.store.srcColor(tile.app) : Theme.swaAccInk
            }
            StoreChip {
                visible: tile.upd !== null
                text: qsTr("Update")
                tone: Theme.swaWeave
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: tile.upd === null
                textFormat: Text.PlainText
                text: tile.inst ? qsTr("Installed") : (tile.store ? tile.store.fmtBytes(tile.app.instSize) : "")
                color: tile.inst ? Theme.swaOkMi : Theme.swaTextDim
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
            }
            Item { Layout.fillWidth: true; visible: tile.upd !== null }
            StoreAction { store: tile.store; app: tile.app }
        }
    }

    HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
    TapHandler {
        id: tap
        acceptedButtons: Qt.LeftButton
        onTapped: { tile.forceActiveFocus(); tile.store.openDetail(tile.app); }
    }
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: { tile.forceActiveFocus(); tile.store.appMenu(tile.app, tile.ctx); }
    }
}
