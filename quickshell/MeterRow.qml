// Nyxus Suxyn — a labelled read-only meter (processor, memory).
//
// The same visual grammar as SliderRow, minus the handle: a label, a track
// that fills with the signature sweep, and a readout. A meter and a slider
// look related because they are the same object with and without a grip.
import QtQuick
import QtQuick.Layouts

// TRK-1808: this was a ROW -- label | track | readout -- so two fixed text
// columns ate 140 px of a 284 px pane and the meter itself was a ~140 px stub
// between them. It is now a COLUMN: the label and the readout share one line,
// and the track gets the whole width underneath. Every caller already places
// MeterRow inside a ColumnLayout with fillWidth, so no call site changes; the
// row is ~10 px taller, which is the cost of the track being a track.
ColumnLayout {
    id: mrow       // T-0185 cycle 2: not `meter`: MbBar has a property of that name, and the id shadowed it inside the bar
    property string label: ""
    property real value: 0          // 0..1
    property string readout: ""
    // Rest follows the look: pale ice, or the ember paint when Magma is on.
    // Near the limit the bar steps brighter. At the limit it goes hot.
    // On Magma the rest fill IS magma[5], so the hot step cannot also be
    // magma[5] or the bar would not change. Gold is that hotter step.
    property bool hot: false
    property bool warn: false
    // ACCEPTED, DELIBERATELY INERT (owner 2026-09-07). d3e96c6f made the
    // fill's colour follow its magnitude; he asked for "how they were
    // before", and before is glacier at every reading with magma only when
    // the caller says `hot`. The property stays declared so that the call
    // sites still passing it keep LOADING -- see the module docstring.
    property bool banded: true
    // amber only AT the limit (a real warning); near it the mark stays ice (Midnight Ink review)
    readonly property color markOn: Theme.mxBleed ? Theme.mbW : (mrow.hot ? Theme.matteWarn : Theme.litLook[5])
    readonly property color markPeak: Theme.mxBleed ? Theme.mbW : (mrow.hot ? Theme.matteWarnGlow : Theme.litLook[6])

    spacing: Theme.s3

    // The label takes the width it needs and the readout sits hard right.
    // 2026-11-27, the polish pass: the two are different faces at different
    // sizes, so they are put on ONE baseline, and both land on whole pixels
    // (a layout's own baseline alignment would park the text on a fraction of
    // a pixel, which is soft text).
    Item {
        id: meterHead
        Layout.fillWidth: true
        implicitHeight: Math.ceil(Math.max(meterLabel.implicitHeight, meterReadout.implicitHeight))

    Text {
        id: meterLabel
        renderType: Theme.textCrisp
        x: 0
        y: 0
        width: Math.max(0, meterReadout.x - Theme.s5)
        textFormat: Text.PlainText
        text: mrow.label
        color: Theme.swBody
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        elide: Text.ElideRight
    }

    Text {
        id: meterReadout
        renderType: Theme.textCrisp
        x: Math.round(meterHead.width - implicitWidth)
        y: Math.round(meterLabel.y + meterLabel.baselineOffset - baselineOffset)
        textFormat: Text.PlainText
        text: mrow.readout
        color: mrow.hot ? mrow.markPeak : Theme.swPrime
        font.family: Theme.fUi; font.features: ({ "tnum": 1 })
        font.pixelSize: Theme.tMicro
    }
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 12
        radius: height / 2
        // Was `soften(text, 0.10)` -- white at 10%, a GREY, which §4.5 bans:
        // a dark in this palette is a saturated colour. Same defect the slider
        // groove carried.
        //
        // Deliberately NO GlassEdge here, and the reason is arithmetic rather
        // than taste. `edging` scales the Lip's OPACITY, never its height:
        // GlassEdge fixes the Lip at Theme.glassLipH (3 px). On a 12 px groove
        // that Lip is a quarter of the height and would eat the inner well.
        // Sliders at 14 px carry GlassEdge because they also have a cap; a
        // meter has no cap and stays a short track. The 4 px well + 4 px fill
        // catch-light are the cut-glass that fits, and none of the part that
        // does not.
        color: Theme.rose || Theme.mxBleed ? "transparent" : Theme.shelfDeep
        // T-0189: under the black glass Start's readings are the system's one meter fill too, wine into copper
        MbBar { visible: Theme.mxBleed; anchors.verticalCenter: parent.verticalCenter; width: parent.width; trackH: 4; value: mrow.value; meter: true; full: mrow.hot }
        // ROSE: the one groove; copper only when the caller says it is hot
        RoseGroove { mx: Theme.mx; visible: Theme.rose && !Theme.mxBleed; anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 6
            warm: false; tint: mrow.hot ? (Theme.mxBleed ? Theme.mbW : Theme.matteWarn) : "transparent"; fillW: Math.round(width * Math.max(0, Math.min(1, mrow.value))) }

        // Inner well — the cut inside the glass. 4 px at the top of the
        // groove. Not a 1 px hairline (Calendar: 2 px was invisible).
        Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; height: 4
            sourceComponent: Rectangle {
                radius: 2
                gradient: Gradient {
                    GradientStop {
                        position: 0.0
                        color: Theme.soften(Theme.void_, 0.55)
                    }
                    GradientStop { position: 1.0; color: Theme.shelfNone }
                }
            } }

        Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
            sourceComponent: Item {
                clip: true

                Rectangle {
                    // whole pixels: a fill that ends on a fraction has a grey end cap
                    width: Math.round(parent.width * Math.max(0, Math.min(1, mrow.value)))
                    height: parent.height
                    radius: height / 2
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop {
                            position: 0.0
                            color: Theme.soften(mrow.markOn, 0.55)
                        }
                        GradientStop { position: 1.0; color: mrow.markOn }
                    }
                    // 4 px catch-light along the TOP of the fill. Ice is
                    // glacier[6] / tokenAccentPeak; hot is magma[0]. Rides the
                    // FILL rather than the track because §11.1 is that glass marks
                    // what is live -- the empty half of a meter is not. No cap:
                    // a meter is the same groove as a slider without a grip.
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 4
                        radius: 2
                        visible: parent.width > 3
                        gradient: Gradient {
                            GradientStop {
                                position: 0.0
                                color: Theme.soften(mrow.markPeak, 0.90)
                            }
                            GradientStop { position: 1.0; color: Theme.shelfNone }
                        }
                    }

                    Behavior on width {
                        NumberAnimation {
                            duration: Theme.durBase
                            easing.type: Easing.Bezier
                            easing.bezierCurve: Theme.curveMove
                        }
                    }
                }
            } }
    }
}
