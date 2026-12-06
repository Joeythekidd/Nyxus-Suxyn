import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell.Wayland
import Quickshell.Hyprland

// A ring gauge for Daily's vitals rail: full-circle hairline track, the
// value as an arc of its tone, the number in the middle. Drawn, not a
// font glyph — Vitals.qml's rule, for Vitals.qml's reason.
ColumnLayout {
    id: gauge
    required property var root
    property real value: 0            // 0..1
    property color tone: root.icePrimary
    property string label: ""
    property string readout: ""
    spacing: Theme.s2

    Item {
        Layout.alignment: Qt.AlignHCenter
        Layout.preferredWidth: 54
        Layout.preferredHeight: 54

        Shape {
            anchors.fill: parent
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: Theme.soften(Theme.washInk, 0.08)
                strokeWidth: 4
                fillColor: "transparent"
                PathAngleArc { centerX: 27; centerY: 27; radiusX: 23; radiusY: 23; startAngle: 0; sweepAngle: 360 }
            }
            ShapePath {
                strokeColor: gauge.tone
                strokeWidth: 4
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: 27; centerY: 27; radiusX: 23; radiusY: 23
                    startAngle: -90
                    sweepAngle: 360 * Math.min(1, Math.max(0, gauge.value))
                    Behavior on sweepAngle {
                        NumberAnimation {
                            duration: Theme.durBase
                            easing.type: Easing.Bezier
                            easing.bezierCurve: Theme.curveMove
                        }
                    }
                }
            }
        }
        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: gauge.readout
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Font.Medium
        }
    }
        Text {
        renderType: Theme.textCrisp
        Layout.alignment: Qt.AlignHCenter
        textFormat: Text.PlainText
        text: gauge.label
        color: Theme.textDim
        font.family: Theme.fUi
        font.pixelSize: Theme.tMicro
        font.letterSpacing: Theme.trackMicro
    }
}
