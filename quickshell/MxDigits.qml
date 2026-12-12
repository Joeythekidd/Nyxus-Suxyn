// MxDigits.qml - THEME MASTER kit: large numerals as LIT type. The glyphs are a vector path (PathText) filled with a
// soft-white gradient that runs top to bottom (#FFFBF4 -> #EDE5D8 at 55 % -> #C9BEAD), over a faint warm glow of the
// ONE light. Sized like a Text of the same font (width = the advance, height = `lineHeight`), baseline on
// `baselineOffset`. Static: it rebuilds its path only when the text changes. No layer, no shader.
import QtQuick
import QtQuick.Shapes

Item {
    id: d
    property string text: ""
    property string family: Theme.fUiTitle
    property int pixelSize: 64
    property int weight: Font.ExtraLight
    property real letterSpacing: 0
    property int lineHeight: pixelSize
    property bool glow: true
    baselineOffset: Math.round((d.lineHeight - fm.height) / 2 + fm.ascent)
    width: Math.ceil(tm.advanceWidth); height: d.lineHeight
    implicitWidth: width; implicitHeight: height
    FontMetrics { id: fm; font.family: d.family; font.pixelSize: d.pixelSize; font.weight: d.weight; font.letterSpacing: d.letterSpacing }
    TextMetrics { id: tm; text: d.text; font.family: d.family; font.pixelSize: d.pixelSize; font.weight: d.weight; font.letterSpacing: d.letterSpacing }
    // the glow: drop-shadow(0 0 16px light at .16) of thin strokes = a haze the shape of the numerals' block
    MxGlow { visible: d.glow; x: -d.pixelSize * 0.32; y: d.baselineOffset - d.pixelSize * 1.12; width: d.width + d.pixelSize * 0.64; height: d.pixelSize * 1.5
        peak: Theme.mxGlowA * 0.085 }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillGradient: LinearGradient {
                x1: 0; y1: d.baselineOffset - d.pixelSize * 0.86; x2: 0; y2: d.baselineOffset + d.pixelSize * 0.14
                GradientStop { position: 0.0; color: Theme.mxDigitTop }
                GradientStop { position: 0.55; color: Theme.mxDigitMid }
                GradientStop { position: 1.0; color: Theme.mxDigitBot } }
            PathText {
                x: 0; y: d.baselineOffset + tm.tightBoundingRect.y
                text: d.text
                font.family: d.family; font.pixelSize: d.pixelSize; font.weight: d.weight; font.letterSpacing: d.letterSpacing
            }
        }
    }
}
