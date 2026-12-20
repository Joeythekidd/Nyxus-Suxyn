// RoseWell.qml - the well of the widget column (clock face, weather banner, Right Now plates, graph beds): since
// Midnight Ink it IS a MatteWell (opaque matteWell, grain, inner top shadow, hairline). No pool, no floor line, no tint.
// The API is unchanged so the widgets keep working: `floorLine`, `pool`, `poolA`, `water`, `ring` are accepted and ignored.
// `nowX` >= 0 keeps the clock / weather hero's quiet ice glow under "now". Static: no animation clock.
import QtQuick
import QtQuick.Shapes

Item {
    id: w
    property real radius: Theme.rIn
    property bool water: false
    property bool floorLine: true
    property bool pool: true
    property real poolA: 1
    property real nowX: -1
    property color ring: Theme.matteHairline
    property bool mx: false                   // THEME MASTER: the Mx kit's Deep well (see MatteWell.mx)
    MatteWell { anchors.fill: parent; radius: w.radius; mx: w.mx }
    Loader { active: w.nowX >= 0 && !w.mx; visible: active; anchors.fill: parent
        sourceComponent: Shape {
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillGradient: RadialGradient { centerX: w.nowX; centerY: w.height; focalX: centerX; focalY: centerY; centerRadius: 64
                    GradientStop { position: 0.0; color: Qt.rgba(Theme.accentIceDim.r, Theme.accentIceDim.g, Theme.accentIceDim.b, 0.16) }
                    GradientStop { position: 1.0; color: Qt.rgba(Theme.accentIceDim.r, Theme.accentIceDim.g, Theme.accentIceDim.b, 0) } }
                PathRectangle { x: 0; y: 0; width: w.width; height: w.height; radius: w.radius }
            }
        } }
}
