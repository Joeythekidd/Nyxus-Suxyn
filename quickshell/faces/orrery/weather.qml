// ORRERY · Weather (widget themes, 2026-11-20). Mockup orWx(). A planet's
// limb with an atmosphere tinted by the temperature; the sun crosses a dome
// from sunrise to sunset (the moon at night); rain or snow falls through
// the air. Reads nyxus-lock-weather's cache through the host chip and never
// fetches.
//
// Host: the weather chip — big, cond, sub, sunriseMin, sunsetMin, wxNow,
// hasData, hasSun, dayFrac, hhmm().
import QtQuick
import QtQuick.Shapes
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 161

    readonly property bool motion: host ? host.motionOn === true : false
    FaceAmbient { id: amb; active: face.motion }

    readonly property bool hasData: host ? host.hasData === true : false
    readonly property bool hasSun: host ? host.hasSun === true : false
    readonly property real temp: host ? FaceKit.wxTemp(host.big) : NaN
    readonly property string sky: host ? FaceKit.wxSky(host.cond) : "clear"
    readonly property var subParts: host ? String(host.sub).split("·").map(function (x) { return x.trim(); })
                                               .filter(function (x) { return x.length > 0; }) : []
    readonly property string place: subParts.length > 1 ? subParts[subParts.length - 1] : ""
    readonly property string facts: subParts.length > 1 ? subParts.slice(0, subParts.length - 1).join(" · ")
                                                        : (subParts.length ? subParts[0] : "")
    readonly property int nowMin: host ? host.wxNow.getHours() * 60 + host.wxNow.getMinutes() : 720
    readonly property bool night: hasSun && (nowMin < host.sunriseMin || nowMin > host.sunsetMin)
    // °F → the heat ramp's input range (the mockup's wxHeatC)
    readonly property color hc: FaceKit.heat(35 + FaceKit.clamp(((isNaN(temp) ? 50 : temp) - 20) / 80) * 55)
    readonly property color atm: sky === "clear" ? hc : sky === "snow" ? FaceKit.l6 : FaceKit.mix(hc, FaceKit.l4, 0.5)
    // how far across the dome the sun (or the moon) is
    readonly property real sf: {
        if (!hasSun) return 0.5;
        if (!night) return host.dayFrac;
        var nightLen = 1440 - (host.sunsetMin - host.sunriseMin);
        return FaceKit.clamp(((nowMin - host.sunsetMin + 1440) % 1440) / Math.max(1, nightLen));
    }

    FaceSlab {}

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        Item {
            id: air
            x: 7; y: 7; width: 334; height: 159
            clip: true
            Item {
                x: -7; y: -7; width: 348; height: 173

                FaceStars {
                    x: 8; y: 8; width: 200; height: 120
                    seed: 44; count: face.night ? 40 : 12; hardN: face.night ? 2 : 0
                    t: amb.t; twinkle: face.motion
                }
                // the atmosphere, then the planet
                FaceDisc {
                    cx: 112; cy: 330; radius: 226; mid: 192 / 226
                    c0: FaceKit.a(face.atm, 0.6); c1: FaceKit.a(face.atm, 0.6); c2: FaceKit.a(face.atm, 0)
                }
                Shape {
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: FaceKit.a(FaceKit.l6, 0.6); strokeWidth: 1
                        fillGradient: LinearGradient {
                            x1: 0; y1: 134; x2: 0; y2: 194
                            GradientStop { position: 0; color: FaceKit.limb }
                            GradientStop { position: 1; color: FaceKit.void_ }
                        }
                        PathAngleArc { centerX: 112; centerY: 330; radiusX: 196; radiusY: 196; startAngle: 0; sweepAngle: 360 }
                    }
                    // the sky dome the sun crosses
                    ShapePath {
                        strokeColor: face.hasSun ? FaceKit.a(FaceKit.l5, 0.25) : "transparent"
                        strokeWidth: 1; fillColor: "transparent"
                        strokeStyle: ShapePath.DashLine; dashPattern: [2, 4]
                        PathAngleArc { centerX: 112; centerY: 126; radiusX: 84; radiusY: 82; startAngle: 180; sweepAngle: 180 }
                    }
                }
                Item {
                    visible: face.hasSun
                    readonly property real sa: Math.PI + face.sf * Math.PI
                    readonly property real sx: 112 + Math.cos(sa) * 84
                    readonly property real sy: 126 + Math.sin(sa) * 82
                    FaceDisc {
                        visible: !face.night
                        cx: parent.sx; cy: parent.sy; radius: 18; mid: 0.3
                        c0: FaceKit.l6; c1: FaceKit.a(face.hc, 0.6); c2: FaceKit.a(face.hc, 0)
                    }
                    FaceMoon {
                        visible: face.night
                        cx: parent.sx; cy: parent.sy; r: 7
                        phase: FaceKit.moonPhase(face.host ? face.host.wxNow : new Date())
                        lit: FaceKit.l6; dark: FaceKit.a(FaceKit.l4, 0.4)
                    }
                }
                // a cloud drifting, and rain or snow through the air
                FaceGlyph {
                    visible: face.sky !== "clear"
                    bare: true; sky: "cloudy"
                    cx: 70 + Math.sin(amb.t * 0.2) * 8; cy: 76; s: 40
                    color: FaceKit.a(FaceKit.l5, 0.6)
                }
                Repeater {
                    model: face.sky === "rain" || face.sky === "snow" ? 24 : 0
                    Rectangle {
                        required property int index
                        readonly property real rx: 40 + ((index * 73 + 11) % 150)
                        readonly property real r0: (index * 37 + 5) % 60
                        readonly property bool rain: face.sky === "rain"
                        x: rx
                        y: 90 + ((r0 + amb.t * (rain ? 40 : 10)) % 60)
                        width: Theme.px(rain ? 1 : 1.6)
                        height: Theme.px(rain ? 5 : 1.6)
                        color: FaceKit.a(FaceKit.l5, 0.45)
                    }
                }
            }
        }

        // the readings
        FaceLabel {
            visible: face.hasData
            bx: 326; by: 64; align: "right"
            text: isNaN(face.temp) ? "" : face.temp + "°"
            fam: "tech"; px: 36; w: 900; color: FaceKit.text
        }
        FaceLabel {
            visible: face.hasData
            bx: 326; by: 82; align: "right"
            text: face.host ? FaceKit.wxWord(face.host.cond).toUpperCase() : ""
            fam: "tech"; px: 8; w: 700; color: face.hc; track: 1.6
        }
        FaceLabel {
            visible: face.hasData
            bx: 326; by: 100; align: "right"; maxW: 128
            text: face.facts
            fam: "num"; px: 9; color: FaceKit.muted
        }
        FaceLabel {
            visible: face.hasData
            bx: 326; by: 114; align: "right"; maxW: 128
            text: face.place
            px: 9; color: FaceKit.dim
        }
        FaceLabel {
            visible: face.hasSun
            bx: 216; by: 150
            text: "↑ " + (face.host ? face.host.hhmm(face.host.sunriseMin) : "")
            fam: "num"; px: 8.5; color: FaceKit.muted
        }
        FaceLabel {
            visible: face.hasSun
            bx: 326; by: 150; align: "right"
            text: "↓ " + (face.host ? face.host.hhmm(face.host.sunsetMin) : "")
            fam: "num"; px: 8.5; color: FaceKit.muted
        }
        // the wait, said quietly and on purpose
        FaceLabel {
            visible: !face.hasData
            bx: 270; by: 90; align: "center"
            text: qsTr("Waiting for weather.")
            px: 10; color: FaceKit.dim
        }
    }
}
