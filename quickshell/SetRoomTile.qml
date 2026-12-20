// SetRoomTile.qml - settings-hub-1211 (head follow-up 12-12): one PAGE on its section's landing, as a full tile: the thing
// drawn on a plinth, its name, what it is doing now in white, two to four of its figures, and the one or two things people
// go there to do. It takes the size its field gives it: a short tile stands the drawing at its left, a tall one gives it the
// top of the tile and shows every figure, so a section with two pages fills the window as well as one with seven.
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
    // The shape follows the room it is given, and every tile of a row is given the same:
    //   tall   the drawing on top, the figures as readings (one column where the height allows it, else two), the buttons
    //   stack  narrow and not that tall: the drawing on top, the figures as lines
    //   side   wide and not that tall: the drawing down the left, the rest beside it
    //   short  the drawing small at the left, two figures as lines at the foot
    readonly property int cellH: Math.ceil(44 * Theme.typeScale)
    readonly property int blurbH: Math.ceil(30 * Theme.typeScale)
    readonly property int actsH: t.acts.length > 0 ? Math.ceil(36 * Theme.typeScale) + 12 : 0
    readonly property int bare: t.headH + 3 + t.blurbH + 14 + 2 * t.pad              // the words and the margins
    readonly property int spare: t.height - t.bare - t.actsH
    readonly property int linesH: t.factRows > 0 ? 12 + t.factRows * (t.lineH + 6) : 0
    readonly property string shape: t.spare >= 104 + 2 * (t.cellH + 8) ? "tall" : t.twoUp && t.height >= 170 * Theme.typeScale ? "side"
                                  : !t.twoUp && t.height - t.bare - t.linesH >= 84 ? "stack" : "short"
    // (named artTop, not top: Item already has a final `top`, and the engine refuses to load a type that redeclares it)
    readonly property bool artTop: t.shape === "tall" || t.shape === "stack"            // the drawing stands over the words
    readonly property bool cellsOn: t.shape === "tall" || t.shape === "side"
    readonly property bool actsOn: t.acts.length > 0 && (t.shape === "tall" || (t.shape === "side" && t.height - 2 * t.pad - t.headH - t.blurbH - t.actsH >= 12 + t.cellH + 8))
    readonly property int cellCols: t.shape === "side" || (t.twoUp && t.spare < 190 + t.facts.length * (t.cellH + 8)) ? 2 : 1
    readonly property int cellRoom: t.shape === "side" ? t.height - 2 * t.pad - t.headH - t.blurbH - 12 - (t.actsOn ? t.actsH : 0) : t.spare - 104 - 12
    readonly property int cellRows: Math.min(Math.ceil(t.facts.length / t.cellCols), Math.max(1, Math.floor((t.cellRoom + 8) / (t.cellH + 8))))
    readonly property int cellN: Math.min(t.facts.length, t.cellRows * t.cellCols)
    readonly property int plinthH: t.shape === "tall" ? t.spare - (t.facts.length > 0 ? 4 + t.cellRows * (t.cellH + 8) : 0) : t.shape === "stack" ? t.height - t.bare - t.linesH
                                 : t.shape === "side" ? t.height - 2 * t.pad : 64
    readonly property int plinthW: t.artTop ? t.width - 2 * t.pad : t.shape === "side" ? Math.min(Math.round(t.plinthH * 0.95), Math.round(t.width * 0.34)) : 56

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
        width: t.plinthW
        height: t.plinthH
        MbPool { anchors.fill: parent; kind: "deep"; plain: true; radius: Theme.r1; feather: Theme.mbRow; wear: false }   // one-surface: a bed inside the tile, printed on its glass
        SetHeroArt {
            anchors.centerIn: parent
            height: t.shape === "short" ? 56 : Math.min(parent.height - 16, 250, (parent.width - 16) * 1.2); width: Math.round(height / 1.2)
            kind: Art.forTile(t.pageKey)
            state_: t.live ? t.live.artState(t.pageKey) : ({})
        }
    }
    MbT { id: ask; visible: false; width: t.shortW; px: 11; text: t.blurb; wrapMode: Text.WordWrap; maximumLineCount: 3 }
    Column {
        id: words
        x: t.artTop ? t.pad : plinth.x + plinth.width + (t.shape === "side" ? 18 : 14)
        y: t.artTop ? plinth.y + plinth.height + 14 : t.shape === "side" ? t.pad : t.pad + Math.max(0, Math.round((64 - implicitHeight) / 2))
        width: Math.max(20, t.width - x - t.pad - 18)
        spacing: Theme.s1
        MbT { id: tw; width: parent.width; px: 14; tone: 0; font.weight: Font.DemiBold; text: t.title; elide: Text.ElideRight }
        MbT { id: lw; visible: text !== ""; width: parent.width; px: 12; tone: 1; text: t.line; elide: Text.ElideRight }
        MbT { visible: text !== ""; width: parent.width; px: 11; tone: 3; text: t.blurb; wrapMode: Text.WordWrap; maximumLineCount: t.shape === "short" ? 3 : 2; elide: Text.ElideRight }
    }
    NyxIcon { x: t.width - t.pad - width; y: words.y + 3; name: "chev"; size: 12; color: hh.hovered || t.activeFocus ? Theme.mbW : Theme.mbT3 }

    // short: the figures as lines at the foot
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
    // tall: the figures as readings, and what to do
    Grid {
        id: cells
        visible: t.cellsOn && t.facts.length > 0
        x: words.x; y: t.height - t.pad - (t.actsOn ? btns.implicitHeight + 12 : 0) - height; width: t.width - x - t.pad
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
        x: words.x; width: t.width - x - t.pad; y: t.height - t.pad - implicitHeight
        spacing: 8
        Repeater {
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
