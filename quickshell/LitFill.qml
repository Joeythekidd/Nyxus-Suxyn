// LitFill.qml - THE VALUE OF THE KIT (cream-blacks-1211): how a reading is drawn on the three blacks.
// Light is a LINE or a POINT, never an area. The value's body is a RAISED black riding in its Deep channel (the
// caller's groove); what you read is
//   the lit edge   a warm cream line along its top (one light, from above), faint where the value starts and
//                  brightening toward the value: 1 px, and a second row at half strength on a band 4 px or taller
//   the under-glow that edge's light falling into the band along the whole filled length (low: the band stays a
//                  black, but the FILLED part reads against the empty channel from across a desk)
//   the gather     the light collecting inside the last few px before the value
//   the cap        the point of light AT the value: a 2 px bar across the channel (`cap`; a slider's thumb is its cap)
//   the halo       a small bloom round the cap (`bloom`), gone in ~7 px. `glow` scales it (0..1.5): the hook for a
//                  live reading (a caller may ease or breathe it; nothing animates in here)
// `tone`     the light's colour (Theme.bvAt(value) for a reading: cream, copper in its top quarter, ember at the limit;
//            a warning's own colour for a reading at its limit)
// `capStart` a RANGE (a day's low to high): a quieter cap at its start too
// `capOver`  px the cap stands proud of the body, above and below (1 in a 6 px groove: it spans the whole channel)
// Static: Rectangles and one small Shape; no layer, no shader, no clock.
import QtQuick
import QtQuick.Shapes

Item {
    id: lf
    property real radius: Math.min(2, height / 2)
    property color tone: Theme.bvLight
    property real rootA: Theme.bvEdgeRoot
    property real tipA: Theme.bvEdgeTip
    property bool cap: true
    property bool capStart: false
    property real capOver: 0
    property bool bloom: true
    property real glow: 1
    function _c(a) { return Qt.rgba(lf.tone.r, lf.tone.g, lf.tone.b, Math.max(0, Math.min(1, a))); }
    readonly property real _capW: lf.cap ? Math.min(2, lf.width) : 0

    // the body: the Raised black, with its own hairline so it reads on the Deep channel
    Rectangle {
        anchors.fill: parent; radius: lf.radius; antialiasing: true
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.tbRaisedTop }
            GradientStop { position: 1; color: Theme.tbRaisedFoot } }
        border.width: lf.height >= 4 ? 1 : 0; border.color: Theme.bvBandEdge
    }
    // the under-glow: the edge's light falling into the band
    Rectangle {
        visible: lf.height >= 3 && lf.width > 2
        x: 1; y: 1; width: Math.max(0, lf.width - 2); height: Math.max(0, lf.height - 2); radius: Math.max(0, lf.radius - 1); antialiasing: true
        gradient: Gradient {
            GradientStop { position: 0; color: lf._c(Theme.bvBodyGlow) }
            GradientStop { position: 1; color: lf._c(Theme.bvBodyGlow * 0.45) } }
    }
    // the gather: light collecting toward the value
    Rectangle {
        visible: lf.width > 6
        anchors.right: parent.right; anchors.rightMargin: lf._capW
        y: 1; height: Math.max(0, lf.height - 2); width: Math.max(0, Math.min(lf.width - lf._capW - lf.radius, 22))
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: lf._c(0) }
            GradientStop { position: 1; color: lf._c(0.20 * lf.tipA) } }
    }
    // the lit edge
    Rectangle {
        visible: width > 0
        x: lf.capStart ? 2 : lf.radius * 0.6; y: 0; height: 1
        width: Math.max(0, lf.width - x - (lf.cap ? lf._capW : lf.radius * 0.6))
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: lf._c(lf.rootA) }
            GradientStop { position: 1; color: lf._c(lf.tipA) } }
    }
    Rectangle {
        visible: lf.height >= 4 && width > 0
        x: lf.capStart ? 2 : lf.radius * 0.6; y: 1; height: 1
        width: Math.max(0, lf.width - x - (lf.cap ? lf._capW : lf.radius * 0.6))
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: lf._c(lf.rootA * Theme.bvEdgeSecond) }
            GradientStop { position: 1; color: lf._c(lf.tipA * Theme.bvEdgeSecond) } }
    }
    // a range's start
    Rectangle {
        visible: lf.capStart && lf.width >= 6
        x: 0; y: 0; width: 2; height: lf.height; radius: 1; antialiasing: true
        color: lf._c(Math.min(1, lf.rootA + 0.22))
    }
    // the halo round the point of light
    Shape {
        visible: lf.cap && lf.bloom && lf.glow > 0
        x: lf.width - lf._capW / 2 - 7; y: lf.height / 2 - 7; width: 14; height: 14
        opacity: Math.min(1, Theme.bvBloom * lf.glow)
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillGradient: RadialGradient { centerX: 7; centerY: 7; focalX: 7; focalY: 7; centerRadius: 7
                GradientStop { position: 0.0; color: lf._c(1) }
                GradientStop { position: 0.45; color: lf._c(0.30) }
                GradientStop { position: 1.0; color: lf._c(0) } }
            PathRectangle { x: 0; y: 0; width: 14; height: 14; radius: 7 }
        }
    }
    // the cap: the point of light at the value
    Rectangle {
        visible: lf.cap
        x: lf.width - lf._capW; y: -lf.capOver; width: lf._capW; height: lf.height + 2 * lf.capOver; radius: 1; antialiasing: true
        color: lf._c(1)
    }
}
