// ENGINEERING DECK · a fan tachometer (mockup drawDeck() 03 · COOLING).
// The dial, ticks and redline are fixed per scale; only the needle moves —
// a rotation, with a little ambient jitter when motion is on.
import QtQuick
import QtQuick.Shapes
import "../.."

Item {
    id: tach
    property real cx: 96
    property real cy: 392
    property real r: 50
    property int rpm: 0
    property int fanMax: 0           // the published maximum (0 = none)
    property int lv: 0
    property string label: ""
    property real t: 0
    property bool motion: false
    // The dial runs to the next thousand past 7/6 of the published max
    // (6000 rpm → 7000, the mockup's dial); 7000 when there is none.
    readonly property int dialMax: fanMax > 0 ? Math.ceil(fanMax * 7 / 6 / 1000) * 1000 : 7000
    readonly property int ticks: Math.round(dialMax / 500)
    function toA(v) { return 135 + 270 * v / tach.dialMax; }

    // The dial: one cached texture (it changes only with the scale);
    // the needle's turn composites over it.
    Item {
        x: tach.cx - tach.r - 8; y: tach.cy - tach.r - 8
        width: 2 * tach.r + 16; height: 2 * tach.r + 16
        layer.enabled: true
        layer.textureSize: Theme.texSize(width, height)
        layer.smooth: true
        Item {
            x: -(tach.cx - tach.r - 8); y: -(tach.cy - tach.r - 8)
            FaceDisc {
                cx: tach.cx; cy: tach.cy; radius: tach.r + 4; mid: 0.5
                c0: FaceKit.a(FaceKit.void_, 0.55); c1: FaceKit.a(FaceKit.void_, 0.55); c2: FaceKit.a(FaceKit.void_, 0.55)
                stroke: FaceKit.a(FaceKit.seam, 0.6)
            }
            FaceArc {
                visible: tach.fanMax > 0
                cx: tach.cx; cy: tach.cy; r: tach.r - 3; lw: 4
                a0: tach.toA(tach.fanMax * 0.75); sweep: 270 * tach.fanMax * 0.15 / tach.dialMax
                frac: 1; on: FaceKit.a(FaceKit.warn, 0.7); off: "transparent"
            }
            FaceArc {
                visible: tach.fanMax > 0
                cx: tach.cx; cy: tach.cy; r: tach.r - 3; lw: 4
                a0: tach.toA(tach.fanMax * 0.9); sweep: 270 * (tach.dialMax - tach.fanMax * 0.9) / tach.dialMax
                frac: 1; on: FaceKit.a(FaceKit.hot, 0.85); off: "transparent"
            }
            Shape {
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: FaceKit.a(FaceKit.l5, 0.85); strokeWidth: 1.4; fillColor: "transparent"   // pixel-lint: vector — curved or diagonal stroke: the width is a weight, not a grid edge
                    PathSvg {
                        path: {
                            var p = "";
                            for (var i = 0; i <= tach.ticks; i += 2) {
                                var a = (135 + 270 * i / tach.ticks) * Math.PI / 180;
                                p += "M " + (tach.cx + Math.cos(a) * (tach.r - 10)) + " " + (tach.cy + Math.sin(a) * (tach.r - 10))
                                   + " L " + (tach.cx + Math.cos(a) * (tach.r - 1)) + " " + (tach.cy + Math.sin(a) * (tach.r - 1)) + " ";
                            }
                            return p;
                        }
                    }
                }
                ShapePath {
                    strokeColor: FaceKit.a(FaceKit.l5, 0.4); strokeWidth: 1; fillColor: "transparent"
                    PathSvg {
                        path: {
                            var p = "";
                            for (var i = 1; i <= tach.ticks; i += 2) {
                                var a = (135 + 270 * i / tach.ticks) * Math.PI / 180;
                                p += "M " + (tach.cx + Math.cos(a) * (tach.r - 6)) + " " + (tach.cy + Math.sin(a) * (tach.r - 6))
                                   + " L " + (tach.cx + Math.cos(a) * (tach.r - 1)) + " " + (tach.cy + Math.sin(a) * (tach.r - 1)) + " ";
                            }
                            return p;
                        }
                    }
                }
            }
            Repeater {
                model: Math.floor(tach.ticks / 2) + 1
                FaceLabel {
                    required property int index
                    readonly property real a: (135 + 270 * index * 2 / tach.ticks) * Math.PI / 180
                    bx: tach.cx + Math.cos(a) * (tach.r - 17); by: tach.cy + Math.sin(a) * (tach.r - 17) + 3
                    align: "center"; text: String(index); fam: "num"; px: 7; color: FaceKit.dim
                }
            }
            FaceLabel { bx: tach.cx; by: tach.cy - 14; align: "center"; text: "×1000"; fam: "num"; px: 6.5; color: FaceKit.dim }
        }
    }
    // the needle
    Item {
        x: tach.cx; y: tach.cy
        rotation: tach.toA(Math.min(tach.dialMax, tach.rpm + (tach.motion ? Math.sin(tach.t * 23 + tach.cx) * 12 : 0)))
        Rectangle {
            x: -8; y: -3; width: tach.r - 6 + 8; height: 6; radius: 3
            color: FaceKit.a(tach.lv ? FaceKit.tone(tach.lv) : FaceKit.l0, 0.25)
        }
        Rectangle {
            x: -8; y: -1; width: tach.r - 6 + 8; height: 2; radius: 1
            color: tach.lv ? FaceKit.tone(tach.lv) : FaceKit.l6
            antialiasing: true
        }
    }
    Rectangle { x: tach.cx - 4; y: tach.cy - 4; width: 8; height: 8; radius: 4; color: FaceKit.l5 }
    FaceLabel {
        bx: tach.cx; by: tach.cy + 25; align: "center"; text: String(tach.rpm)
        fam: "num"; px: 13; w: 700; color: tach.lv ? FaceKit.peak(tach.lv) : FaceKit.text
    }
    FaceLabel { bx: tach.cx; by: tach.cy + 36; align: "center"; text: "RPM"; fam: "tech"; px: 6.5; w: 700; color: FaceKit.dim; track: 1.4 }
    FaceLabel { bx: tach.cx; by: tach.cy + tach.r + 18; align: "center"; text: tach.label; fam: "tech"; px: 7.5; w: 700; color: FaceKit.muted; track: 1.6 }
}
