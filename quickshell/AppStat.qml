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
//   ground   Theme.soften(Theme.swaTextValue,   Theme.aFaint)      lit: accent @ aHover
//   edge     Theme.soften(Theme.swaTextValue,   Theme.aWash)       lit: lookSeam @ aFocus
//   name     AppCap  (Theme.fNum / tLabel / trackLabel / textMuted)
//   value    Theme.fNum / tTitle  / DemiBold / Theme.swaTextValue
//   unit     Theme.fNum / tLabel  / Theme.swaTextLabel
//   meter    Theme.soften(Theme.swaAccent, Theme.aFocus) over textDim @ aRim
//   level    1 -> Theme.swaWarnMi · 2 -> Theme.swaDangerMi · -1 -> Theme.swaTextLabel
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

    readonly property color ink: s.level === 2 ? Theme.swaDangerMi
                               : s.level === 1 ? Theme.swaWarnMi
                               : s.level === -1 ? Theme.swaTextLabel
                               : Theme.swaTextValue

    readonly property int padX: Theme.s5
    readonly property int padY: Theme.s4

    implicitHeight: Theme.up4(s.padY * 2 + capText.height + Theme.s2 + valRow.height
                              + (s.meter >= 0 ? Theme.s2 + 3 : 0))
    TextMetrics { id: capTM; font: capText.font; text: Theme.mxBleed ? capText.text : "" }      // an elided text stops telling its full width
    implicitWidth: Theme.up4(Math.max(96, Math.max(Math.max(capText.implicitWidth, Theme.mxBleed ? Math.ceil(capTM.advanceWidth) + 2 + (s.level === 2 ? 34 : 0) : 0),
                                                   valRow.implicitWidth) + 2 * s.padX))

    // ── polish-1207 J — THE TILE CARRIES LIGHT (the owner 12-07, holding up his own Weather cards and the
    // Vitals gauges: "those things need a colour or something ... so it's not all just dark and gloomy").
    // He is right: stage I gave these tiles STRUCTURE, which only made them tidier grey.
    //
    // The hue is the SURFACE'S OWN accent — found the same way AppNav finds it, by walking up to the app
    // window — so the Weather tiles read sky, the Clock tiles cyan, the Store tiles indigo. It is the same
    // `HueWash` bloom already on every window and widget card, at the tile's own scale, so this adds light
    // rather than a new colour: nothing here is invented, and nothing jumps out of the glass's family.
    //
    // A tile that carries a METER is different: its hue is its READING, through the one shared threshold
    // scale. Cool while it is fine, amber only once it genuinely matters. So Humidity at 82 % and Humidity
    // at 12 % are no longer the same colour, which is the whole point of putting a number on a screen.
    readonly property color hue: s.meter >= 0 ? Theme.swaInkThresh(s.meter)
                               : s.level >= 2 ? Theme.swaStatusDanger
                               : s.level === 1 ? Theme.swaStatusWarn
                                               : s._winAccent
    property color _winAccent: Theme.swaAccentIce
    // An app window answers `isAppWindow`; a widget card answers `surfaceAccent` (it is not a window, so it
    // cannot claim that flag). Either way the tile ends up wearing the hue of the surface it sits on, and a
    // tile with no such ancestor quietly falls back to ice rather than looking broken.
    function _findAccent() {
        var p = s.parent, k = "isAppWindow", a = "surfaceAccent", i = 0;
        while (p && i++ < 24) {
            if (p[k] === true) { s._winAccent = Qt.binding(function () { return p.accent; }); return; }
            if (p[a] !== undefined) { s._winAccent = Qt.binding(function () { return p.surfaceAccent; }); return; }
            p = p.parent;
        }
    }
    Component.onCompleted: s._findAccent()

    // ROSE (PORT.md 3.1 right-now tiles): a small plate; still unless it opens something, lit when it is the one acted on
    RoseFace { bare: Theme.mxBleed; SwaPlate {}
        id: face
        on: s.lit; hot: s.tappable && hov.hovered; pressed: s.tappable && tap.pressed; still: !s.tappable && !s.lit
        anchors.fill: parent
        radius: Theme.r2
        color: s.lit ? Theme.soften(Theme.swaAccent, Theme.aHover)
                     : Theme.soften(Theme.swaTextValue, Theme.aFaint)
        border.width: 1
        border.color: s.lit ? Theme.soften(Theme.swaUiSeam, Theme.aFocus)
                            : Theme.soften(Theme.swaTextValue, Theme.aWash)

        Loader { active: !Theme.rose; visible: active; anchors.fill: parent
            sourceComponent: HoverWash {
                radius: face.radius
                hovered: s.tappable && hov.hovered
                pressed: s.tappable && tap.pressed
            } }
        // the tile's own light: the app-icon bloom at tile scale, plus the hue as a rim
        Loader { active: Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
            sourceComponent: HueWash {
                radius: face.radius
                hue: s.hue
                strength: 0.16
                edgeA: 0.20
            } }
    }

    AppCap {
        id: capText
        label: s.label
        x: s.padX
        y: s.padY
        width: Math.max(0, parent.width - 2 * s.padX - (Theme.mxBleed && s.level === 2 ? 32 : 0))      // room for the HOT tag
    }

    // HOT is never a colour: full white and this tag
    Loader { active: Theme.mxBleed && s.level === 2; anchors.right: parent.right; anchors.rightMargin: s.padX; y: s.padY + Math.round((capText.height - 12) / 2); sourceComponent: MbHot {} }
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
            font.family: Theme.mxBleed ? Theme.fUi : Theme.swaNum
            font.pixelSize: Theme.mxBleed ? Math.round(Theme.tTitle * 1.22) : Theme.tTitle       // black from the glass: the reading is the hero, set large and light
            font.weight: Theme.mxBleed ? Font.Light : Font.DemiBold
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
            color: Theme.swaTextLabel
            font.family: Theme.swaNum; font.features: Theme.swaTnum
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
        color: Theme.rose ? "transparent" : Theme.soften(Theme.swaTextLabel, Theme.aRim)
        RoseGroove { mx: Theme.mx; visible: Theme.rose; anchors.fill: parent; fillW: Math.round(width * Math.max(0, Math.min(1, s.meter))) }
        Rectangle {
            visible: !Theme.rose
            width: parent.width * Math.max(0, Math.min(1, s.meter))
            height: parent.height
            radius: parent.radius
            color: Theme.soften(Theme.swaAccent, Theme.aFocus)
        }
    }

    HoverHandler { id: hov; enabled: s.tappable; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; enabled: s.tappable; onTapped: s.tapped() }
}
