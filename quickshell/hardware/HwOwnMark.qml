import ".."
import QtQuick
import QtQuick.Shapes

// THE MARK OF A THING, in its own colour (the owner, Dec 23: "certain things have its own color").
// A kind of device is something, so its small mark is not one more white line: it carries the colour the finished icon
// set gives that kind (Hardware.qml, ownTones), and that colour's soft light lies in the glass under it. The same kind
// has the same colour on every page of Hardware. A mark that reports a fault keeps the page's warning colour, and its
// light goes out: copper and red stay what they mean.
// Drawn once; nothing in it moves.
Item {
    id: om
    property string name: "chip"
    property int size: 16
    property color mark: FaceKit.instAcc      // the line mark
    property color light: "transparent"       // its light in the glass (alpha 0 = none)
    property bool wrong: false
    property color wrongColor: FaceKit.instAcc
    readonly property int reach: Math.round(om.size * 1.9)   // the light's width
    implicitWidth: om.size
    implicitHeight: om.size
    Shape {
        visible: !om.wrong && om.light.a > 0
        anchors.centerIn: parent
        width: om.reach; height: om.reach
        ShapePath {
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: om.reach / 2; centerY: om.reach / 2
                focalX: om.reach / 2; focalY: om.reach / 2
                centerRadius: om.reach / 2
                GradientStop { position: 0.0; color: Qt.rgba(om.light.r, om.light.g, om.light.b, 0.30) }
                GradientStop { position: 0.5; color: Qt.rgba(om.light.r, om.light.g, om.light.b, 0.11) }
                GradientStop { position: 1.0; color: Qt.rgba(om.light.r, om.light.g, om.light.b, 0) }
            }
            startX: 0; startY: 0
            PathLine { x: om.reach; y: 0 }
            PathLine { x: om.reach; y: om.reach }
            PathLine { x: 0; y: om.reach }
            PathLine { x: 0; y: 0 }
        }
    }
    GlyphIcon {
        anchors.centerIn: parent
        size: om.size
        name: om.name
        color: om.wrong ? om.wrongColor : om.mark
    }
}
