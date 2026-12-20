// Nyxus Suxyn — what the Bar window drew UNDER the analyser, drawn under it in the seam window.
//
// bar-viz-over-icons-1202. The analyser moved from the Bar window (Top) to BarSeam (Bottom) so that the
// launcher tiles and the Start sigil, which live in BarSeam, paint ON TOP of its lines. Everything the
// Bar window used to put beneath the analyser (the type scrim, the hazes behind the controls, the three
// resting hairlines, the open-menu Pools) would then have sat ABOVE the lines and shaded them. So while the
// analyser is up, the same items are drawn here instead, beneath it, and Bar stands its own copies down
// (`bar.flipAngle < 90`). The lines therefore see exactly what they saw before. Same tokens, same
// geometry; the numbers that come from Bar's widgets arrive through BarGeo (underRun, underHazes,
// underPools). Visible exactly when the analyser plate is: FlipPlate face 180 shows from angle 90.
import QtQuick

Item {
    id: under
    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
    height: Theme.chromeH
    visible: BarGeo.flipAngle >= 90

    readonly property color black: Qt.rgba(0, 0, 0, 1)

    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.chromeH
        visible: Prefs.swirlEnabled
        opacity: BarGeo.underRun ? 1.0 : 0.55
        Behavior on opacity {
            NumberAnimation { duration: Theme.durBase; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove }
        }
        gradient: Gradient {
            GradientStop { position: 0.00; color: Theme.soften(under.black, 0.00) }
            GradientStop { position: 0.17; color: Theme.soften(under.black, 0.05) }
            GradientStop { position: 0.45; color: Theme.soften(under.black, 0.30) }
            GradientStop { position: 0.74; color: Theme.soften(under.black, 0.18) }
            GradientStop { position: 1.00; color: Theme.soften(under.black, 0.00) }
        }
    }

    Repeater {
        model: BarGeo.underHazes
        delegate: Rectangle {
            id: haze
            required property var modelData
            x: haze.modelData[0]
            width: haze.modelData[1]
            anchors { bottom: parent.bottom }
            height: Theme.chromeH
            opacity: BarGeo.underRun ? 1.0 : 0.0
            Behavior on opacity {
                NumberAnimation { duration: Theme.durBase; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove }
            }
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.00; color: Theme.soften(under.black, 0.00) }
                GradientStop { position: 0.50; color: Theme.soften(under.black, 0.16) }
                GradientStop { position: 1.00; color: Theme.soften(under.black, 0.00) }
            }
        }
    }

    Repeater {
        model: [
            { h: Theme.seamH, a: 0.30 }   /* 12-10: darker (was .72) - the owner: bar edges match the card edges */,
            { h: 7,           a: 0.07 },
            { h: 20,          a: 0.03 }
        ]
        delegate: Rectangle {
            id: hairline
            required property var modelData
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: hairline.modelData.h
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.00; color: "transparent" }
                GradientStop { position: 0.06; color: Theme.soften(Theme.driftAt(0.22), hairline.modelData.a) }
                GradientStop { position: 0.32; color: Theme.soften(Theme.driftAt(0.28), hairline.modelData.a) }
                GradientStop { position: 0.58; color: Theme.soften(Theme.driftAt(0.34), hairline.modelData.a) }
                GradientStop { position: 0.80; color: Theme.soften(Theme.driftAt(0.40), hairline.modelData.a) }
                GradientStop { position: 0.96; color: Theme.soften(Theme.driftAt(0.46), hairline.modelData.a) }
                GradientStop { position: 1.00; color: "transparent" }
            }
        }
    }

    // [x, width, strength, toneIndex] per pool: sigil (sweep0) then gauge (sweep4), as in Bar
    Repeater {
        model: BarGeo.underPools
        delegate: Pool {
            id: pl
            required property var modelData
            x: pl.modelData[0]
            width: pl.modelData[1]
            height: 34
            anchors.bottom: parent.bottom
            tone: pl.modelData[3] === 0 ? Theme.sweep0 : Theme.sweep4
            focusRatio: 0.35
            strength: pl.modelData[2]
        }
    }
}
