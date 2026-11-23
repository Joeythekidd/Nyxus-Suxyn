// Nyxus Suxyn — one seven-segment LCD digit (widget themes, 2026-11-20,
// Engineering Deck). Hex-ended segments with GHOSTS: the unlit segments are
// still drawn, faint, the way a real LCD shows them. The geometry is fixed;
// a new digit only recolours seven paths. `ch` takes 0-9, " " and "-".
import QtQuick
import QtQuick.Shapes

Shape {
    id: dig
    property string ch: "8"
    property real th: 7                 // segment thickness
    property color on: FaceKit.l6
    property color off: FaceKit.a(FaceKit.l4, 0.13)
    property real glow: 0               // > 0: halo copy of the lit segments
    width: 40; height: 72
    preferredRendererType: Shape.CurveRenderer

    readonly property var map: ({ "0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd",
        "4": "fgbc", "5": "afgcd", "6": "afgedc", "7": "abc", "8": "abcdefg", "9": "abcdfg",
        " ": "", "-": "g" })
    readonly property string segs: map[ch] !== undefined ? map[ch] : ""
    function lit(k) { return dig.segs.indexOf(k) >= 0; }
    readonly property real hh: height / 2
    readonly property real g: 1

    // horizontal hex segment path
    component HSeg: ShapePath {
        id: hs
        property real sx: 0
        property real sy: 0
        property real sw: 10
        property real sh: 4
        strokeColor: "transparent"
        startX: sx; startY: sy + sh / 2
        PathLine { x: hs.sx + hs.sh / 2; y: hs.sy }
        PathLine { x: hs.sx + hs.sw - hs.sh / 2; y: hs.sy }
        PathLine { x: hs.sx + hs.sw; y: hs.sy + hs.sh / 2 }
        PathLine { x: hs.sx + hs.sw - hs.sh / 2; y: hs.sy + hs.sh }
        PathLine { x: hs.sx + hs.sh / 2; y: hs.sy + hs.sh }
        PathLine { x: hs.sx; y: hs.sy + hs.sh / 2 }
    }
    component VSeg: ShapePath {
        id: vs
        property real sx: 0
        property real sy: 0
        property real sw: 4
        property real sh: 10
        strokeColor: "transparent"
        startX: sx + sw / 2; startY: sy
        PathLine { x: vs.sx + vs.sw; y: vs.sy + vs.sw / 2 }
        PathLine { x: vs.sx + vs.sw; y: vs.sy + vs.sh - vs.sw / 2 }
        PathLine { x: vs.sx + vs.sw / 2; y: vs.sy + vs.sh }
        PathLine { x: vs.sx; y: vs.sy + vs.sh - vs.sw / 2 }
        PathLine { x: vs.sx; y: vs.sy + vs.sw / 2 }
        PathLine { x: vs.sx + vs.sw / 2; y: vs.sy }
    }
    HSeg { fillColor: dig.lit("a") ? dig.on : dig.off; sx: dig.th / 2 + dig.g; sy: 0; sw: dig.width - dig.th - 2 * dig.g; sh: dig.th }
    HSeg { fillColor: dig.lit("g") ? dig.on : dig.off; sx: dig.th / 2 + dig.g; sy: dig.hh - dig.th / 2; sw: dig.width - dig.th - 2 * dig.g; sh: dig.th }
    HSeg { fillColor: dig.lit("d") ? dig.on : dig.off; sx: dig.th / 2 + dig.g; sy: dig.height - dig.th; sw: dig.width - dig.th - 2 * dig.g; sh: dig.th }
    VSeg { fillColor: dig.lit("f") ? dig.on : dig.off; sx: 0; sy: dig.th / 2 + dig.g; sw: dig.th; sh: dig.hh - dig.th / 2 - 2 * dig.g }
    VSeg { fillColor: dig.lit("b") ? dig.on : dig.off; sx: dig.width - dig.th; sy: dig.th / 2 + dig.g; sw: dig.th; sh: dig.hh - dig.th / 2 - 2 * dig.g }
    VSeg { fillColor: dig.lit("e") ? dig.on : dig.off; sx: 0; sy: dig.hh + dig.g; sw: dig.th; sh: dig.hh - dig.th / 2 - 2 * dig.g }
    VSeg { fillColor: dig.lit("c") ? dig.on : dig.off; sx: dig.width - dig.th; sy: dig.hh + dig.g; sw: dig.th; sh: dig.hh - dig.th / 2 - 2 * dig.g }
}
