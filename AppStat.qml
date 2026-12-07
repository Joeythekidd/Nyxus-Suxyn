import QtQuick

// ── APP KIT ─────────────────────────────────────────────────────────────────
// AppStat — ONE STAT. The apps' unit of summary.
//
// WHAT IT REPLACES. Every app opened on a big framed hero card (AppInst ->
// SetInstClassic) holding three or four SetReadouts. Two things were wrong
// with it and only one of them was the frame:
//
//  1. THE FRAME. A 120 px card whose job is to carry four short values reads
//     as an empty box, because it mostly is one. The shell has no such card
//     anywhere: the shell says a thing on a ROW and a number on a TILE.
//
//  2. THE ZERO. SetReadout draws a numeric value through SetNum in
//     `FaceKit.fTech` (Orbitron). Orbitron ships no tabular figures, so SetNum
//     lays every digit out by hand in a fixed cell AND substitutes the LETTER O
//     for the DIGIT 0, because Orbitron's own zero is slashed
//     (SetNum.qml:12-15). Orbitron's capital O is a rounded SQUARE. That is the
//     whole of Calendar's "three empty boxes" where TODAY / SELECTED / LOADED
//     should be: the card was never blank, it was drawing three zeros in a face
//     whose zero looks like an empty tile.
//
// So a stat here is the shell's quick tile (FlyCard.qml's `Chip`, and the
// chosen segment of SetChoice) at stat size, with the value in `Theme.fNum`
// with `tnum` on, so a 0 is a 0 and a live column does not jitter as it counts.
//
// Tokens only, both looks:
//   ground   Theme.soften(Theme.textValue,   Theme.aFaint)      lit: accent @ aHover
//   edge     Theme.soften(Theme.textValue,   Theme.aWash)       lit: lookSeam @ aFocus
//   name     AppCap  (Theme.fNum / tLabel / trackLabel / textMuted)
//   value    Theme.fNum / tTitle  / DemiBold / Theme.textValue
//   unit     Theme.fNum / tLabel  / Theme.textLabel
//   meter    Theme.soften(Theme.accent, Theme.aFocus) over textDim @ aRim
//   level    1 -> Theme.warnMi · 2 -> Theme.dangerMi · -1 -> Theme.textLabel
Item {
    id: s

    property string label: ""
    property string value: ""
    property string unit: ""
    property int level: 0            // 0 plain · 1 warn · 2 hot · -1 quiet
    property bool lit: false         // this stat is the one being acted on
    property real meter: -1          // 0..1 draws a hairline meter on the foot
    property bool tappable: false
    signal tapped()

    readonly property color ink: s.level === 2 ? Theme.dangerMi
                               : s.level === 1 ? Theme.warnMi
                               : s.level === -1 ? Theme.textLabel
                               : Theme.textValue

    readonly property int padX: Theme.s5
    readonly property int padY: Theme.s4

    implicitHeight: Theme.up4(s.padY * 2 + capText.height + Theme.s2 + valRow.height
                              + (s.meter >= 0 ? Theme.s2 + 3 : 0))
    implicitWidth: Theme.up4(Math.max(96, Math.max(capText.implicitWidth,
                                                   valRow.implicitWidth) + 2 * s.padX))

    // ROSE (PORT.md 3.1 right-now tiles): a small plate; still unless it opens something, lit when it is the one acted on
    RoseFace {
        id: face
        on: s.lit; hot: s.tappable && hov.hovered; pressed: s.tappable && tap.pressed; still: !s.tappable && !s.lit
        anchors.fill: parent
        radius: Theme.r2
        color: s.lit ? Theme.soften(Theme.accent, Theme.aHover)
                     : Theme.soften(Theme.textValue, Theme.aFaint)
        border.width: 1
        border.color: s.lit ? Theme.soften(Theme.lookSeam, Theme.aFocus)
                            : Theme.soften(Theme.textValue, Theme.aWash)

        HoverWash {
            visible: !Theme.rose
            anchors.fill: parent
            radius: face.radius
            hovered: s.tappable && hov.hovered
            pressed: s.tappable && tap.pressed
        }
    }

    AppCap {
        id: capText
        label: s.label
        x: s.padX
        y: s.padY
        width: Math.max(0, parent.width - 2 * s.padX)
    }

    Row {
        id: valRow
        x: s.padX
        y: capText.y + capText.height + Theme.s2
        height: Theme.lhTitle
        spacing: Theme.s2
        Text {
            text: s.value
            anchors.verticalCenter: parent.verticalCenter
            color: s.ink
            font.family: Theme.fNum
            font.pixelSize: Theme.tTitle
            font.weight: Font.DemiBold
            font.features: ({ "tnum": 1 })
            renderType: Theme.textCrisp
            elide: Text.ElideRight
            width: Math.min(implicitWidth, 220)
            maximumLineCount: 1
        }
        Text {
            text: s.unit
            visible: s.unit !== ""
            anchors.verticalCenter: parent.verticalCenter
            color: Theme.textLabel
            font.family: Theme.fNum
            font.pixelSize: Theme.tLabel
            renderType: Theme.textCrisp
        }
    }

    // the hairline meter, exactly the one SetRow rides under its caption
    Rectangle {
        visible: s.meter >= 0
        x: s.padX
        anchors.bottom: parent.bottom
        anchors.bottomMargin: s.padY
        width: Math.max(0, parent.width - 2 * s.padX)
        height: 3
        radius: 1.5
        color: Theme.rose ? "transparent" : Theme.soften(Theme.textLabel, Theme.aRim)
        RoseGroove { visible: Theme.rose; anchors.fill: parent; fillW: Math.round(width * Math.max(0, Math.min(1, s.meter))) }
        Rectangle {
            visible: !Theme.rose
            width: parent.width * Math.max(0, Math.min(1, s.meter))
            height: parent.height
            radius: parent.radius
            color: Theme.soften(Theme.accent, Theme.aFocus)
        }
    }

    HoverHandler { id: hov; enabled: s.tappable; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; enabled: s.tappable; onTapped: s.tapped() }
}
