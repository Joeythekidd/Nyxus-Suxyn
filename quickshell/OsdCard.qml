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
    property string device: ""           // sw-shell-1211 (bleed): the output / display / microphone the level belongs to
    readonly property bool bleed: Theme.mxBleed   // 12-11 BLACK FROM THE GLASS
    property string message: ""         // the sentence, for kind "message"
    property bool silenced: false       // muted output / muted mic: the ember mark
    property bool shown: false
    // B7: the OSD is an alert: "Volume 52%" / the message sentence
    Accessible.role: Accessible.AlertMessage
    Accessible.name: card.kind === "message" ? card.message
        : ({ "volume": qsTr("Volume"), "brightness": qsTr("Brightness"), "mic": qsTr("Microphone") })[card.kind] + " " + card.readout
    property bool still: false          // reduced motion

    readonly property bool metered: card.kind !== "message"
    readonly property bool fading: fadeAnim.running
    readonly property color markHot: Theme.dangerMi   // §9c3: follows the look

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
    height: card.bleed && card.metered ? 84 : card.rowH + 2 * card.pad

    function ms(v) { return card.still ? 0 : v }

    opacity: card.shown ? 1 : 0
    transform: Translate {
        y: (card.shown || card.still) ? 0 : Theme.openRisePx
        Behavior on y { NumberAnimation { duration: card.ms(Theme.durOpen); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveRise } }
    }
    Behavior on opacity {
        NumberAnimation { id: fadeAnim; duration: card.ms(card.shown ? Theme.durOpen : Theme.durSink)
                          easing.type: Easing.BezierSpline
                          easing.bezierCurve: card.shown ? Theme.curveRise : Theme.curveSink }
    }

    // ── the material: the approved toast's card ─────────────────────────────────────────
    StartSlab {
        anchors.fill: parent
        cornerRadius: card.rad
        floorOn: true
        floorAlpha: Theme.floorAlpha   // floating: 0.95 (owner 2026-11-28)
        seam: true
    }
    // ── the row: glyph · meter · value  (or glyph · sentence) ─────────────────────────
    // BLACK FROM THE GLASS: a glyph in a deep round pool, the kind and its device, the level as the hero number
    // (Inter 200), and the level as a white fade-up bar with a knob. Muted = the number gives way to a hollow ring.
    Item {
        id: bl
        visible: card.bleed && card.metered
        x: card.pad; y: card.pad - 2
        width: card.width - 2 * card.pad; height: card.height - 2 * card.pad + 4
        MbPool { id: disc; kind: "deep"; plain: true; radius: 17; width: 34; height: 34; reading: false
            SetGlyph { anchors.centerIn: parent; mx: Theme.mx; name: card.glyph; size: 16; color: card.silenced ? Theme.mbT3 : Theme.mbW } }
        MbT { x: 46; y: 1; text: card.kind === "brightness" ? qsTr("Brightness") : card.kind === "mic" ? qsTr("Microphone") : qsTr("Volume"); px: 9; tone: 2; track: 0.2; caps: true }
        MbT { x: 46; y: 15; width: Math.min(implicitWidth, bl.width - 46 - 80); text: card.device; px: 10.5; tone: 3; elide: Text.ElideRight; visible: card.device !== "" }
        Row { anchors.right: parent.right; y: -3; spacing: 2
            MbT { id: heroN; text: card.kind === "mic" ? card.readout : (card.silenced && card.kind === "volume" ? "\u2014" : String(Math.round(card.value * 100))); px: 28; tone: 0
                font.weight: Font.ExtraLight; track: -0.02 }
            MbT { visible: card.kind !== "mic"; text: "%"; px: 11; tone: 2; y: 14 }
        }
        MbBar { x: 0; y: 48; width: parent.width; value: card.value; knob: true; knobD: 9; full: false; opacity: card.silenced ? 0.45 : 1 }
        MbT { visible: card.silenced; anchors.right: parent.right; y: 40; text: qsTr("MUTED"); px: 8; tone: 3; track: 0.18 }
    }
    Item {
        id: row
        visible: !(card.bleed && card.metered)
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
            SetGlyph { mx: Theme.mx
                anchors.fill: parent
                name: card.glyph
                size: card.glyphSize
                color: card.bleed ? Theme.mbW : card.silenced ? card.markHot : Theme.swBase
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
            RoseGroove { mx: Theme.mx; visible: Theme.rose && !card.silenced; anchors.fill: parent; slider: true
                fillW: card.value > 0.004 ? Math.round(osdFill.width + 2) : 0 }
            SmoothRect {
                visible: !Theme.rose || card.silenced
                anchors.fill: parent
                radius: height / 2
                color: Theme.soften(Theme.void_, 0.9)
                border.width: 1
                border.color: Theme.soften(Theme.washInk, 0.07)
            }
            Rectangle {
                id: osdFill
                opacity: Theme.rose && !card.silenced ? 0 : 1
                x: 1
                y: 1
                visible: card.value > 0.004
                width: Math.round(Math.max(meter.height - 2, (meter.width - 2) * Math.max(0, Math.min(1, card.value))))
                height: meter.height - 2
                radius: height / 2
                antialiasing: true
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: card.silenced ? Theme.soften(card.markHot, Theme.aRule) : Theme.litLook[3] }
                    GradientStop { position: 1; color: card.silenced ? card.markHot : Theme.weaveGlow }   // copper weave: the lit end of the meter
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
            textFormat: Text.PlainText
            text: card.readout
            color: card.silenced ? card.markHot : Theme.swBody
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
            color: card.bleed ? Theme.mbW : Theme.swText
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }
    }
}
