// SetRoomTile.qml - settings-hub-1211 (head follow-up 12-12): one PAGE on its section's landing, as a full tile: the thing
// drawn on a plinth, its name, what it is doing now in white, two to four of its figures, and the one or two things people
// go there to do. T-0185 (the owner, 2026-12-24): every room lays its tiles out as Apps does. The drawing stands at the
// left of the name in ONE size, whatever the tile's size, the window's width or the text size; a tile with room to spare
// shows its figures as readings and its buttons under that same head (it used to give the drawing the top of the tile,
// large and centred, in a room of one or two pages). `fullH` is the height at which it shows everything: its field
// gives it no more, so a tile is never a head with a hole under it.
// The tile itself opens the page (click, Enter, Space; right-click for Open / Copy); the buttons do their own thing.
import QtQuick
import Quickshell
import "SetHeroArt.js" as Art

Item {
    id: t
    property string pageKey: ""
    property string title: ""
    property string blurb: ""
    property var live: null
    property var field: null                     // the SetTileField it stands in: arrows walk it
    readonly property string line: t.live ? t.live.of(t.pageKey) : ""
    readonly property var facts: t.live ? t.live.facts(t.pageKey) : []
    readonly property var acts: t.live ? t.live.acts(t.pageKey) : []
    readonly property bool isNavTile: true
    signal activated()
    signal openKey(string key)

    readonly property int pad: 16
    // what it needs as a short tile (its width decides, never its height, so the field can ask before it deals out rows)
    readonly property bool twoUp: t.width >= 460
    readonly property int factRows: Math.ceil(Math.min(t.facts.length, t.twoUp ? 4 : 2) / (t.twoUp ? 2 : 1))
    // (heights are asked of the title and the live line, one line each, and of `ask`, the blurb at a short tile's width: never of
    // the column itself, whose width follows the tile's shape)
    readonly property int headH: tw.implicitHeight + (t.line !== "" ? lw.implicitHeight + 3 : 0)
    readonly property int shortW: Math.max(20, t.width - 2 * t.pad - 56 - 14 - 18)
    readonly property int shortH: 2 * t.pad + Math.max(64, t.headH + 3 + ask.implicitHeight) + (t.factRows > 0 ? 12 + t.factRows * (t.lineH + 6) : 0)
    readonly property int lineH: Math.ceil(16 * Theme.typeScale)
    implicitHeight: t.shortH
    // The head is the same in every tile: the drawing (56 wide on a 64 high bed) and the words beside it. What stands
    // under it follows the room the tile is given, and every tile of a row is given the same:
    //   lines   the figures as lines at the foot (two, or four on a wide tile): the tile as its field first asks for it
    //   cells   with room for it, the same figures as readings under the head, and then the buttons at the foot
    readonly property int cellH: Math.ceil(44 * Theme.typeScale)
    // the buttons' height: one row, or as many as they fold into on a narrow tile (worked out from their widths: the Flow
    // itself has no height while it is hidden, and it is hidden until this says that it fits)
    readonly property int actRows: { var w = t.width - 2 * t.pad, x = 0, rows = 1, i, it; for (i = 0; i < btnRep.count; i++) { it = btnRep.itemAt(i); if (!it) continue; if (x > 0 && x + it.width > w) { rows++; x = 0; } x += it.width + 8; } return rows; }
    readonly property int actsH: t.acts.length > 0 ? Math.ceil(36 * Theme.typeScale) + (t.actRows - 1) * (Theme.instBtnH + 8) + 12 : 0
    readonly property int headBlock: Math.max(64, t.headH + 3 + ask.implicitHeight)
    readonly property int below: t.height - 2 * t.pad - t.headBlock                      // what the tile has under its head
    readonly property int cellCols: t.twoUp ? 2 : 1
    readonly property int cellsAll: Math.ceil(t.facts.length / t.cellCols)
    readonly property bool cellsOn: t.factRows > 0 && t.below >= 12 + t.factRows * (t.cellH + 8) - 8     // never fewer figures than the lines show
    readonly property bool actsOn: t.cellsOn && t.acts.length > 0 && t.below >= 12 + t.factRows * (t.cellH + 8) - 8 + t.actsH
    readonly property int cellRoom: t.below - 12 - (t.actsOn ? t.actsH : 0)
    readonly property int cellRows: Math.min(t.cellsAll, Math.max(1, Math.floor((t.cellRoom + 8) / (t.cellH + 8))))
    readonly property int cellN: Math.min(t.facts.length, t.cellRows * t.cellCols)
    readonly property int fullH: 2 * t.pad + t.headBlock + (t.cellsAll > 0 ? 12 + t.cellsAll * (t.cellH + 8) - 8 : 0) + t.actsH

    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: t.title + (t.line !== "" ? ", " + t.line : "") + (t.blurb !== "" ? ", " + t.blurb : "")
    Accessible.onPressAction: t.activated()
    Keys.onReturnPressed: t.activated()
    Keys.onEnterPressed: t.activated()
    Keys.onSpacePressed: t.activated()
    Keys.onPressed: function (e) { if (t.field && t.field.walk(t, e.key)) e.accepted = true; }

    MbPool { anchors.fill: parent; kind: "tile"; radius: Theme.r2; hover: hh.hovered; pressed: th.pressed; focused: t.activeFocus }
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: th; onTapped: t.activated() }
    TapHandler { acceptedButtons: Qt.RightButton
        onTapped: Menu.openAtPointer([{ label: qsTr("Open"), action: function () { t.activated(); } }].concat(
            t.line !== "" ? [{ separator: true }, { label: qsTr("Copy"), action: function () { Quickshell.execDetached(["wl-copy", "--", t.title + ": " + t.line]); } }] : []), null, t.title, 0, 0) }

    // the thing, drawn
    Item {
        id: plinth
        x: t.pad; y: t.pad
        width: 56; height: 64                    // one size in every room (T-0185)
        MbPool { anchors.fill: parent; kind: "deep"; plain: true; radius: Theme.r1; feather: Theme.mbRow; wear: false }   // one-surface: a bed inside the tile, printed on its glass
        SetHeroArt {
            anchors.centerIn: parent
            height: 56; width: Math.round(height / 1.2)
            kind: Art.forTile(t.pageKey)
            state_: t.live ? t.live.artState(t.pageKey) : ({})
        }
    }
    MbT { id: ask; visible: false; width: t.shortW; px: 11; text: t.blurb; wrapMode: Text.WordWrap; maximumLineCount: 3 }
    Column {
        id: words
        x: plinth.x + plinth.width + 14
        y: t.pad + Math.max(0, Math.round((64 - implicitHeight) / 2))
        width: Math.max(20, t.width - x - t.pad - 18)
        spacing: Theme.s1
        MbT { id: tw; width: parent.width; px: 14; tone: 0; font.weight: Font.DemiBold; text: t.title; elide: Text.ElideRight }
        MbT { id: lw; visible: text !== ""; width: parent.width; px: 12; tone: 1; text: t.line; elide: Text.ElideRight }
        MbT { visible: text !== ""; width: parent.width; px: 11; tone: 3; text: t.blurb; wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight }
    }
    NyxIcon { x: t.width - t.pad - width; y: words.y + 3; name: "chev"; size: 12; color: hh.hovered || t.activeFocus ? Theme.mbW : Theme.mbT3 }

    // lines: the figures at the foot
    Grid {
        visible: !t.cellsOn && t.factRows > 0
        x: t.pad; width: t.width - 2 * t.pad
        y: t.height - t.pad - height
        columns: t.twoUp ? 2 : 1; columnSpacing: Theme.s8; rowSpacing: 6
        Repeater {
            model: t.cellsOn ? 0 : Math.min(t.facts.length, t.twoUp ? 4 : 2)
            delegate: Item {
                id: fl
                required property int index
                readonly property var d: t.facts[index] || ["", ""]
                width: t.twoUp ? (parent.width - 28) / 2 : parent.width; height: t.lineH
                MbT { id: fk; anchors.verticalCenter: parent.verticalCenter; px: 11; tone: 3; text: String(fl.d[0]) }
                MbT { anchors.verticalCenter: parent.verticalCenter; x: parent.width - width; width: Math.min(Math.ceil(implicitWidth), parent.width - fk.width - 12); px: 11.5; tone: 1; text: String(fl.d[1]); elide: Text.ElideRight }
            }
        }
    }
    // cells: the figures as readings under the head, and what to do at the foot
    Grid {
        id: cells
        visible: t.cellsOn && t.facts.length > 0
        x: t.pad; y: t.pad + t.headBlock + 12; width: t.width - 2 * t.pad
        columns: t.cellCols; columnSpacing: 8; rowSpacing: 8
        Repeater {
            model: t.cellsOn ? t.cellN : 0
            delegate: Item {
                id: fc
                required property int index
                readonly property var d: t.facts[index] || ["", ""]
                width: t.cellCols === 2 ? (cells.width - 8) / 2 : cells.width; height: t.cellH
                MbPool { anchors.fill: parent; kind: "deep"; plain: true; radius: Theme.r1; feather: Theme.mbRow; wear: false }   // one-surface: a bed inside the tile, printed on its glass
                MbT { id: ck; x: 12; anchors.verticalCenter: parent.verticalCenter; px: 11; tone: 2; text: String(fc.d[0]) }
                MbT { anchors.verticalCenter: parent.verticalCenter; x: parent.width - 12 - width; width: Math.min(Math.ceil(implicitWidth), parent.width - ck.width - 36); px: 13; tone: 0; text: String(fc.d[1]); elide: Text.ElideRight }
            }
        }
    }
    Flow {
        id: btns
        visible: t.actsOn
        x: t.pad; width: t.width - 2 * t.pad; y: t.height - t.pad - implicitHeight
        spacing: 8
        Repeater {
            id: btnRep
            model: t.acts.length
            delegate: SetButton {
                required property int index
                readonly property var d: t.acts[index] || ({})
                text: d.t || ""; icon: d.i || ""
                onClicked: { if (d.k) t.openKey(d.k); else if (typeof d.f === "function") d.f(); }
            }
        }
    }
}
