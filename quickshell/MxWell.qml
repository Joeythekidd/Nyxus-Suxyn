// MxWell.qml - THEME MASTER kit: DEEP, the lowest black (a sunken well: a graph bed, the clock plate, a field, a track).
// Flat Theme.mxDeep, cut IN: an inner shadow falling from its top edge, a dark hairline round its mouth, and a faint
// lit lip under its foot (the surface below catching the light). No rim of its own: a hole has no edge light on top.
// `focused` = the ONE light as a 1 px ring (keyboard / typing focus). Static. No layer, no shader.
import QtQuick
import QtQuick.Shapes

Item {
    id: w
    property real radius: 8
    property bool focused: false
    property bool lip: true
    property color fill: Theme.mxDeep
    // 2e: a warm hairline round the mouth (alpha; 0 = today's shade line). A well that sits on the plum glass (a
    // flyout switch track, a password box) has no Body around it to read against, so its shade mouth vanished.
    property real edge: 0
    // 2a: the etched plate (SetEtch through RimLight) keeps its 45 degree cuts under the master; 0 = the rounded shape
    property real cutTL: 0
    property real cutBR: 0
    readonly property bool _cut: w.cutTL > 0 || w.cutBR > 0
    function _poly(d, dy) {   // the cut outline inset by d px, moved down dy px
        var W = w.width, H = w.height, a = Math.max(0, Math.min(w.cutTL, W / 2, H / 2)), b = Math.max(0, Math.min(w.cutBR, W / 2, H / 2));
        var ea = a > 0 ? a + 0.414 * d : d, eb = b > 0 ? b + 0.414 * d : d;
        return "M " + ea + " " + (d + dy) + " L " + (W - d) + " " + (d + dy) + " L " + (W - d) + " " + (H - eb + dy) + " L " + (W - eb) + " " + (H - d + dy)
             + " L " + d + " " + (H - d + dy) + " L " + d + " " + (ea + dy) + " Z";
    }
    default property alias content: inner.data
    readonly property real _r: Math.max(0, Math.min(w.radius, Math.min(w.width, w.height) / 2))
    // 12-11 BLACK FROM THE GLASS (sw-apps-1211): the well is the deep pool; focus = the 1.5 px white ring; no lip, no mouth line
    readonly property bool bleed: Theme.mxBleed
    Loader { active: w.bleed; anchors.fill: parent
        sourceComponent: MbPool { kind: "deep"; plain: w.width >= 120 && w.height >= 64; radius: Math.max(6, w._r); focused: w.focused; wear: w.width >= 160 && w.height >= 64; feather: w.height < 72 ? Theme.mbRow : null } }
    // the lit lip: 0 1px 0 rgba(255,236,210,.05), the same shape one pixel down
    Rectangle { visible: !w.bleed && w.lip && !w._cut; x: 0; y: 1; width: w.width; height: w.height; radius: w._r; antialiasing: true; color: Theme.mxA(Theme.mxWarm, Theme.mxLip) }
    Rectangle { visible: !w.bleed && !w._cut; anchors.fill: parent; radius: w._r; antialiasing: true; color: w.fill }
    // inset 0 2px 6px rgba(0,0,0,.95): the shade under the top edge (in the well's own shape)
    Loader { active: !w.bleed && !w._cut && w.height >= 6; visible: active; anchors.fill: parent
        sourceComponent: Rectangle {
            radius: w._r; antialiasing: true
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.mxA(Theme.mxShade, 0.95) }
                GradientStop { position: Math.min(0.5, 3 / Math.max(6, w.height)); color: Theme.mxA(Theme.mxShade, 0.55) }
                GradientStop { position: Math.min(1.0, 8 / Math.max(8, w.height)); color: Theme.mxA(Theme.mxShade, 0) }
                GradientStop { position: 1.0; color: Theme.mxA(Theme.mxShade, 0) } }
        } }
    // inset 0 0 0 1px rgba(0,0,0,.7): the mouth
    Rectangle { visible: !w.bleed && !w._cut; anchors.fill: parent; radius: w._r; antialiasing: true; color: "transparent"; border.width: 1
        border.color: w.focused ? Theme.mxA(Theme.mxL, 0.85) : w.edge > 0 ? Theme.mxA(Theme.mxWarm, w.edge) : Theme.mxA(Theme.mxShade, 0.7) }
    // the etched plate: lip, fill, top shade and mouth, in the cut outline
    Loader { active: !w.bleed && w._cut && w.width > 2 && w.height > 2; visible: active; anchors.fill: parent
        sourceComponent: Shape {
            preferredRendererType: Shape.CurveRenderer
            ShapePath { strokeColor: "transparent"; fillColor: w.lip ? Theme.mxA(Theme.mxWarm, Theme.mxLip) : "transparent"; PathSvg { path: w._poly(0, 1) } }
            ShapePath { strokeColor: "transparent"; fillColor: w.fill; PathSvg { path: w._poly(0, 0) } }
            ShapePath {
                strokeColor: "transparent"
                fillGradient: LinearGradient {
                    x1: 0; y1: 0; x2: 0; y2: Math.max(8, w.height)
                    GradientStop { position: 0.0; color: w.height >= 6 ? Theme.mxA(Theme.mxShade, 0.95) : "transparent" }
                    GradientStop { position: Math.min(0.5, 3 / Math.max(6, w.height)); color: w.height >= 6 ? Theme.mxA(Theme.mxShade, 0.55) : "transparent" }
                    GradientStop { position: Math.min(1.0, 8 / Math.max(8, w.height)); color: Theme.mxA(Theme.mxShade, 0) }
                    GradientStop { position: 1.0; color: Theme.mxA(Theme.mxShade, 0) } }
                PathSvg { path: w._poly(0, 0) }
            }
            ShapePath { strokeColor: "transparent"; fillRule: ShapePath.OddEvenFill
                fillColor: w.focused ? Theme.mxA(Theme.mxL, 0.85) : w.edge > 0 ? Theme.mxA(Theme.mxWarm, w.edge) : Theme.mxA(Theme.mxShade, 0.7)
                PathSvg { path: w._poly(0, 0) + " " + w._poly(1, 0) } }
        } }
    Item { id: inner; anchors.fill: parent }
}
