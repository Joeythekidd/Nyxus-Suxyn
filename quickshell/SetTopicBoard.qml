pragma ComponentBehavior: Bound
// SetTopicBoard.qml - homepod-rows-1213: a set of on/off settings SWITCHED BY PICTURE.
//
// A long run of switches reads as a wall. Here each setting is a tile: a small drawing of the thing (SetHeroArt, the
// same pictures as the page heroes), its name, a line on what it does, and the word On or Off. A tile that is on is
// drawn bright and carries the chosen mark along its foot; one that is off is dim. Clicking a tile, or Space / Enter
// on it, switches it. Each tile is its own stop for Tab and reads as a check box to a screen reader.
// No tile draws a pool at rest (one surface): a thin rim tells it apart.
//
//   items   [{ key, def, art, title, sub }]   key = the SettingsStore key, def = its default, art = a SetHeroArt kind
//   live    false = the whole board is dimmed and cannot be switched (its master switch is off)
// Black look only (SetHeroArt exists under it); the caller shows plain rows under the other look.
import QtQuick

Item {
    id: tb
    property var items: []
    property bool live: true
    // The tiles share the width in BALANCED rows: as few rows as fit, each row the same count (five = one row of five,
    // six on a narrow card = three and three, never four and a lone one).
    property int minTileW: 150
    property int maxTileW: 220
    readonly property int _maxCols: Math.max(1, Math.floor((tb.width + Theme.s5) / (tb.minTileW + Theme.s5)))
    readonly property int _rows: Math.max(1, Math.ceil(tb.items.length / tb._maxCols))
    readonly property int _cols: Math.max(1, Math.ceil(tb.items.length / tb._rows))
    readonly property int tileW: Math.max(1, Math.floor(Math.min(tb.maxTileW, (tb.width - (tb._cols - 1) * Theme.s5) / tb._cols)))
    property int faceH: 76
    readonly property int onCount: {
        var n = 0;
        for (var i = 0; i < tb.items.length; ++i)
            if (SettingsStore.boolValue(tb.items[i].key, tb.items[i].def !== false)) n++;
        return n;
    }
    implicitHeight: grid.implicitHeight

    Grid {
        id: grid
        columns: tb._cols
        spacing: Theme.s5
        Repeater {
            model: tb.items
            Item {
                id: tile
                required property var modelData
                readonly property bool on: SettingsStore.boolValue(tile.modelData.key, tile.modelData.def !== false)
                readonly property bool lit: tile.on && tb.live
                function flip() { if (tb.live) SettingsStore.setValue(tile.modelData.key, !tile.on); }
                width: tb.tileW
                height: tb.faceH + Theme.s3 + name.height + Theme.s1 + what.height
                opacity: tb.live ? 1 : 0.45
                activeFocusOnTab: tb.live
                Keys.onSpacePressed: tile.flip()
                Keys.onReturnPressed: tile.flip()
                Keys.onEnterPressed: tile.flip()
                Accessible.role: Accessible.CheckBox
                Accessible.name: String(tile.modelData.title)
                Accessible.description: String(tile.modelData.sub)
                Accessible.checkable: true
                Accessible.checked: tile.on
                Accessible.focusable: tb.live
                Accessible.onPressAction: tile.flip()
                Accessible.onToggleAction: tile.flip()

                Item {
                    id: face
                    width: parent.width
                    height: tb.faceH
                    MbPool { anchors.fill: parent; kind: "tile"; plain: true; radius: Theme.r1; wear: false; hover: hov.hovered && tb.live }
                    Rectangle { anchors.fill: parent; radius: Theme.r1; color: "transparent"; antialiasing: true
                                border.width: 1; border.color: Theme.mbA(tile.lit ? 0.30 : 0.10) }
                    SetHeroArt {
                        anchors.centerIn: parent
                        width: tb.faceH - Theme.s4; height: width
                        kind: String(tile.modelData.art || "bell")
                        state_: ({ on: tile.lit, v: tile.lit ? 1 : 0, n: tile.lit ? 4 : 0 })
                        opacity: tile.lit ? 1 : 0.5
                    }
                    MbMark { on: tile.lit; under: true }
                    // the keyboard's place: a thin white rim while the tile has focus
                    Rectangle { anchors.fill: parent; radius: Theme.r1; color: "transparent"; antialiasing: true
                                visible: tile.activeFocus; border.width: 1; border.color: Theme.mbA(0.66) }
                }
                MbT {
                    id: name
                    anchors { top: face.bottom; topMargin: Theme.s3 }
                    width: tile.width - onOff.width - Theme.s2; elide: Text.ElideRight
                    px: 11; tone: tile.lit ? 0 : 2
                    text: String(tile.modelData.title)
                }
                MbT {
                    id: onOff
                    anchors { right: parent.right; baseline: name.baseline }
                    px: 9; caps: true; track: 0.12; tone: tile.lit ? 0 : 3
                    text: tile.on ? qsTr("On") : qsTr("Off")
                }
                MbT {
                    id: what
                    anchors { top: name.bottom; topMargin: Theme.s1 }
                    width: tile.width; wrapMode: Text.WordWrap; maximumLineCount: 4; elide: Text.ElideRight
                    px: 10; tone: 3
                    text: String(tile.modelData.sub)
                }
                HoverHandler { id: hov; enabled: tb.live; cursorShape: Qt.PointingHandCursor }
                TapHandler { enabled: tb.live; onTapped: tile.flip() }
            }
        }
    }
}
