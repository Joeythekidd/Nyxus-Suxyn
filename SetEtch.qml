import QtQuick
import QtQuick.Shapes

// SetEtch — the etched (chamfered) plate of the instrument family: a polygon
// with the TOP-LEFT and BOTTOM-RIGHT corners cut at 45 degrees, a fill, and a
// ONE-DEVICE-PIXEL edge that is lit like the look (v2, 2026-11-25): Ice is lit
// from above (bright top, shadowed foot), Magma from below (dim top, ember
// foot + a one-hair lip). Pure drawing; never takes input.
//   cut        corner cut in px (Theme.instChamfer, clamped to a multiple of 4);
//              cutTL / cutBR set one corner (0 = square)
//   fill       solid fill (ignored when `gradient` is set)
//   fillTop    top colour of the vertical gradient (bottom = `fill`)
//   edge       OPTIONAL single colour for the whole outline (overrides the
//              three below); leave unset for the lit bevel
//   edgeTop / edgeSide / edgeBottom   bevel colours (FaceKit roles)
//   edgeWidth  in px; default Theme.hair (exactly 1 device pixel); 0 hides it
//   hi         inner highlight hairline one hair under the top edge
//   lip        one hair above the foot (Magma only by default)
//   snap       nudge onto whole device px (default true)
Item {
    id: et
    property real cut: Theme.instChamfer
    property real cutTL: cut          // per-corner override (0 = square)
    property real cutBR: cut
    property color fill: "transparent"
    property color fillTop: "transparent"
    property bool gradient: false
    property var edge: undefined
    property color edgeTop: FaceKit.instEdgeTop
    property color edgeSide: FaceKit.instEdgeSide
    property color edgeBottom: FaceKit.instEdgeBot
    property real edgeWidth: Theme.hair
    property color hi: FaceKit.instHi
    property color lip: FaceKit.instLip
    property bool snap: true

    readonly property color _eT: edge !== undefined ? edge : edgeTop
    readonly property color _eS: edge !== undefined ? edge : edgeSide
    readonly property color _eB: edge !== undefined ? edge : edgeBottom
    // device-snapped size and half stroke
    readonly property real _w: Theme.px(width)
    readonly property real _ht: Theme.px(height)
    readonly property real _hw: edgeWidth / 2
    function _cl(v) { return v <= 0 ? 0 : Math.min(Math.max(4, Math.round(v / 4) * 4), _w / 2, _ht / 2); }
    readonly property real _c: _cl(cutTL)          // top-left cut
    readonly property real _cb: _cl(cutBR)         // bottom-right cut

    // snap the plate onto whole device pixels (a fractional origin blurs every edge)
    PxSnap { id: snp; enabled: et.snap }
    readonly property real _dx: snap ? snp.dx : 0
    readonly property real _dy: snap ? snp.dy : 0

    // Straight edges are 1-device-pixel RECTANGLES (a stroked path is rasterised
    // wider than 1 device px at a fractional dpr; a rectangle on whole device px
    // is exact). Only the fill and the two 45-degree cuts are paths.
    readonly property bool _edge: edgeWidth > 0
    readonly property real _e: edgeWidth

    // ROSE (#97): the same plate in the rose material, one reading of the call site for all of them. What the caller
    // says with the FaceKit roles is what the light does: the void ground holds data = a carved well; the hot line = the
    // rim awake; the hot wash = lit; an opaque ground = a sheet; a thick line on nothing = a focus ring. `on` / `hot`
    // can be bound when the roles do not say it. No cut corners: rIn inside a surface, rPlate from 12 px of cut.
    property bool on: Qt.colorEqual(et.fill, FaceKit.instWashHot)
    property bool hot: et.edge !== undefined && Qt.colorEqual(et.edge, FaceKit.instLine)
    property bool still: false
    property real roseRadius: et.cut >= 12 ? Theme.rPlate : Theme.rIn
    readonly property bool _voidFill: et.fill.a > 0.2 && et.fill.r === Theme.void_.r && et.fill.g === Theme.void_.g && et.fill.b === Theme.void_.b
    readonly property string roseRole: et.edgeWidth <= 0 ? "bare"
                                     : et.fill.a === 0 && et.edgeWidth > Theme.hair ? "ring"
                                     : et.fill.a >= 0.9 ? "sheet" : et._voidFill ? "well" : "plate"
    // made the first time it can be seen, then kept (as RoseFace)
    readonly property bool _onScreen: et.visible && et.Window.window !== null && et.Window.window.visible
    property bool _made: false
    on_OnScreenChanged: if (et._onScreen) et._made = true
    Component.onCompleted: if (et._onScreen) et._made = true
    Loader {
        active: Theme.rose && et._made
        anchors.fill: parent
        sourceComponent: et.roseRole === "well" ? roseWell : et.roseRole === "plate" ? rosePlate : roseFlat
    }
    Component { id: roseWell
        Item {
            RoseWell { anchors.fill: parent; radius: et.roseRadius; pool: et.height <= 160
                poolA: 0.7 }
            RimLight { anchors.fill: parent; radius: et.roseRadius; body: false; spill: 0; still: true; rimRest: 1
                visible: opacity > 0; opacity: et.hot ? 0.62 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.durHover } } }
        } }
    Component { id: rosePlate
        RimLight { radius: et.roseRadius; small: et.height <= 40; on: et.on; hot: et.hot; still: et.still
            heat: et._dangerEdge; rimRest: et._dangerEdge ? 1 : et.fill.a === 0 ? 0.30 : Theme.rimRest } }
    Component { id: roseFlat
        SmoothRect { radius: et.roseRole === "ring" ? et.roseRadius + 4 : et.roseRole === "bare" ? width / 2 : et.roseRadius
            color: et.fill
            border.width: et.roseRole === "bare" ? 0 : et.edgeWidth
            border.color: et.edge !== undefined ? et.edge : et.edgeSide } }
    // the window's close key under the pointer (the caller's danger line)
    readonly property bool _dangerEdge: et.edge !== undefined && Qt.color(et.edge).r === Theme.danger.r && Qt.color(et.edge).g === Theme.danger.g && Qt.color(et.edge).b === Theme.danger.b

    Item {
        visible: !Theme.rose
        x: et._dx; y: et._dy
        width: et._w; height: et._ht

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {                                   // fill
                fillColor: et.gradient ? "transparent" : et.fill
                strokeColor: "transparent"
                fillGradient: et.gradient ? grad : null
                startX: et._c;        startY: 0
                PathLine { x: et._w;      y: 0 }
                PathLine { x: et._w;      y: et._ht - et._cb }
                PathLine { x: et._w - et._cb; y: et._ht }
                PathLine { x: 0;          y: et._ht }
                PathLine { x: 0;          y: et._c }
                PathLine { x: et._c;      y: 0 }
            }
            ShapePath {                                   // the two 45-degree cuts
                strokeColor: et._edge ? et._eS : "transparent"
                strokeWidth: et._e; fillColor: "transparent"
                capStyle: ShapePath.FlatCap
                startX: et._c;                startY: et._e / 2
                PathLine { x: et._e / 2;      y: et._c }
            }
            ShapePath {
                strokeColor: et._edge && et._cb > 0 ? et._eS : "transparent"
                strokeWidth: et._e; fillColor: "transparent"
                capStyle: ShapePath.FlatCap
                startX: et._w - et._e / 2;    startY: et._ht - et._cb
                PathLine { x: et._w - et._cb; y: et._ht - et._e / 2 }
            }
            LinearGradient {
                id: grad
                x1: 0; y1: 0; x2: 0; y2: et._ht
                GradientStop { position: 0; color: et.fillTop }
                GradientStop { position: 1; color: et.fill }
            }
        }
        // top / bottom / side runs
        Rectangle { visible: et._edge; x: et._c; y: 0; width: et._w - et._c; height: et._e; color: et._eT }
        Rectangle { visible: et._edge; x: 0; y: et._ht - et._e; width: et._w - et._cb; height: et._e; color: et._eB }
        Rectangle { visible: et._edge; x: 0; y: et._c; width: et._e; height: et._ht - et._c; color: et._eS }
        Rectangle { visible: et._edge; x: et._w - et._e; y: 0; width: et._e; height: et._ht - et._cb; color: et._eS }
        // inner highlight one hair under the top edge, ember lip one hair above the foot
        Rectangle { visible: et._edge; x: et._c + et._e; y: et._e; width: et._w - et._c - 2 * et._e; height: et._e; color: et.hi }
        Rectangle { visible: et._edge; x: 2 * et._e; y: et._ht - 2 * et._e; width: et._w - et._cb - 3 * et._e; height: et._e; color: et.lip }
    }
}
