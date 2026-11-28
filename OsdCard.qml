pragma ComponentBehavior: Bound
// Nyxus Suxyn — THE OSD CARD (redesign build phase, 2026-11-28).
//
// There is NO approved render of the OSD. This is built from the grammar and from the approved
// family as it is drawn elsewhere, and the change is kept to material, shape, icons, type and
// position (position is the host's, Osd.qml):
//   material  the toast's card exactly: StartSlab (canonical floating glass, floorOn, the one 0.90
//             floor), r3, the GlassEdge lip and the outer rule the approved toast draws
//   shape     a card lying ALONG the bar it now sits above (it stood up the left edge before):
//             one row, the approved flyout's "Sound & Light" row (FxFlyoutPanel.qml)
//   icon      a drawn house glyph (OsdGlyph = NyxIcon's painter), never an icon-font character
//   meter     the approved bar (FxBar.qml): groove + glow fill, no knob (nothing here is touched)
//   value     the mono face (Theme.fNum), right-aligned, as the flyout row draws its percent
// A message (Caps Lock, `qs ipc call osd …`) is the same card with the glyph and its sentence.
//
// NON-INTERACTIVE, as INTERACTION_GAPS.md §17 says it must stay: nothing in this file takes a
// pointer or a key. The host keeps WlrKeyboardFocus.None and the input mask.
import QtQuick

Item {
    id: card

    property string kind: "volume"      // volume | brightness | mic | message
    property real value: 0              // 0..1, the meter
    property string readout: ""         // "52%", "—", "ON", "OFF"
    property string glyph: "sound"      // a house glyph name (OsdGlyph / NyxIcons.js)
    property string message: ""         // the sentence, for kind "message"
    property bool silenced: false       // muted output / muted mic: the ember mark
    property bool shown: false
    property bool still: false          // reduced motion

    readonly property bool metered: card.kind !== "message"
    readonly property bool fading: fadeAnim.running
    readonly property color markHot: Theme.magmaEmber

    // ── measures ─────────────────────────────────────────────────────────────────────────
    readonly property int rad: Theme.r3
    readonly property int pad: Theme.s6                 // card inner padding (grammar §2)
    readonly property int rowH: Theme.gramRowCompact    // 36, the flyout's slider row
    readonly property int glyphSize: 16
    readonly property int valueW: 40                    // the flyout row's percent column (no token)

    width: card.metered
           ? Theme.wMenu
           : Math.max(Theme.wMenu, Math.min(Theme.wDialog,
                 Math.ceil(msgLabel.implicitWidth) + card.glyphSize + Theme.s4 + 2 * card.pad))
    height: card.rowH + 2 * card.pad

    function ms(v) { return card.still ? 0 : v }

    opacity: card.shown ? 1 : 0
    scale: card.shown ? 1 : 0.94
    transformOrigin: Item.Bottom
    Behavior on opacity {
        NumberAnimation { id: fadeAnim; duration: card.ms(card.shown ? Theme.durRise : Theme.durSink)
                          easing.type: Easing.BezierSpline
                          easing.bezierCurve: card.shown ? Theme.curveRise : Theme.curveSink }
    }
    Behavior on scale {
        NumberAnimation { duration: card.ms(card.shown ? Theme.durRise : Theme.durSink)
                          easing.type: Easing.BezierSpline
                          easing.bezierCurve: card.shown ? Theme.curveRise : Theme.curveSink }
    }

    // ── the material: the approved toast's card ─────────────────────────────────────────
    StartSlab {
        anchors.fill: parent
        anchors.margins: 1
        cornerRadius: card.rad
        floorOn: true
        seam: true
    }
    // Direction A floor mode "token": the one shared floor at
    // Theme.floorAlpha. Restored after a stale push reverted this file.
    SurfaceFloor { cornerRadius: Theme.r3 }

    GlassEdge {
        anchors.fill: parent
        radiusTL: card.rad
        radiusTR: card.rad
        radiusBR: card.rad
        radiusBL: card.rad
        edging: 0.22
        body: 0
        wash: 0
        glaze: 0
        bleed: 0
    }
    SmoothRect {
        anchors.fill: parent
        radius: card.rad
        color: "transparent"
        border.width: 1
        border.color: Theme.soften(Theme.lookLayer[5], 0.72)
    }

    // ── the row: glyph · meter · value  (or glyph · sentence) ─────────────────────────
    Item {
        id: row
        x: card.pad
        y: card.pad
        width: card.width - 2 * card.pad
        height: card.rowH

        Item {
            id: mark
            x: 0
            y: Math.round((row.height - card.glyphSize) / 2)
            width: card.glyphSize
            height: card.glyphSize
            OsdGlyph {
                anchors.fill: parent
                name: card.glyph
                size: card.glyphSize
                color: card.silenced ? card.markHot : Theme.textMuted
            }
        }

        // the approved bar (FxBar): groove, then the fill. Empty at zero rather than a dot.
        Item {
            id: meter
            visible: card.metered
            x: card.glyphSize + Theme.s6
            y: Math.round((row.height - height) / 2)
            width: row.width - x - card.valueW - Theme.s4
            height: Theme.s4
            SmoothRect {
                anchors.fill: parent
                radius: height / 2
                color: Theme.soften(Theme.void_, 0.9)
                border.width: 1
                border.color: Theme.soften(Theme.text, 0.07)
            }
            Rectangle {
                x: 1
                y: 1
                visible: card.value > 0.004
                width: Math.round(Math.max(meter.height - 2, (meter.width - 2) * Math.max(0, Math.min(1, card.value))))
                height: meter.height - 2
                radius: height / 2
                antialiasing: true
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: card.silenced ? Theme.soften(card.markHot, Theme.aRule) : Theme.lookLayer[3] }
                    GradientStop { position: 1; color: card.silenced ? card.markHot : Theme.lookLayer[5] }
                }
                Behavior on width { NumberAnimation { duration: card.ms(Theme.durBase); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
            }
        }

        Text {
            id: valueText
            visible: card.metered
            x: row.width - width
            width: card.valueW
            height: row.height
            text: card.readout
            color: card.silenced ? card.markHot : Theme.textMuted
            font.family: Theme.fNum
            font.pixelSize: Theme.tLabel
            font.features: ({ "tnum": 1 })
            horizontalAlignment: Text.AlignRight
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }

        Text {
            id: msgLabel
            visible: !card.metered
            x: card.glyphSize + Theme.s4
            width: row.width - x
            height: row.height
            text: card.message
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }
    }
}
