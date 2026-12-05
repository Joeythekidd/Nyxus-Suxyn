// GreetingGlow — a very soft elliptical glow in the theme colour behind a greeting. Barely there:
// centre alpha is Theme.greetGlowA, fading to clear at the rim. Size it to the area it should bathe.
import QtQuick
import QtQuick.Shapes

Item {
    id: gg
    property real strength: 1.0
    opacity: strength
    Item {
        width: gg.width; height: gg.width
        y: Theme.px((gg.height - height) / 2)
        transform: Scale { origin.x: 0; origin.y: gg.width / 2; yScale: gg.width > 0 ? gg.height / gg.width : 1 }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: gg.width / 2; centerY: gg.width / 2
                    centerRadius: gg.width / 2
                    focalX: centerX; focalY: centerY
                    GradientStop { position: 0.0; color: Theme.greetGlow }
                    GradientStop { position: 0.55; color: Theme.soften(Theme.greetGlow, Theme.greetGlowA * 0.35) }
                    GradientStop { position: 1.0; color: Theme.soften(Theme.greetGlow, 0) }
                }
                startX: 0; startY: 0
                PathLine { x: gg.width; y: 0 }
                PathLine { x: gg.width; y: gg.width }
                PathLine { x: 0; y: gg.width }
            }
        }
    }
}
