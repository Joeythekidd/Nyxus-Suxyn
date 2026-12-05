// REACTOR CORE · Weather (widget themes, 2026-11-20). A thermal bloom whose
// core colour is the temperature (ice to magma), a ring showing where now
// sits between today's low and high, and the sun's path as a segmented
// track from sunrise to sunset. Mockup rxWx(). A view of the lock-weather
// cache through the chip — never a fetcher.
import QtQuick
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 161

    readonly property bool motion: host ? host.motionOn === true : false
    readonly property bool hasData: host ? host.hasData === true : false
    readonly property bool hasSun: host ? host.hasSun === true : false
    readonly property real temp: host ? FaceKit.wxTemp(host.big) : NaN
    readonly property string sub: host ? host.sub : ""
    readonly property real hi: FaceKit.wxHi(sub)
    readonly property real lo: FaceKit.wxLo(sub)
    readonly property string sky: host ? FaceKit.wxSky(host.cond) : "clear"
    readonly property string word: host ? FaceKit.wxWord(host.cond) : ""
    readonly property var parts: {
        var p = String(sub).split("·");
        for (var i = 0; i < p.length; i++) p[i] = p[i].trim();
        return p;
    }
    readonly property string place: parts.length > 1 ? parts[parts.length - 1] : ""
    readonly property string detail: parts.length > 1 ? parts.slice(0, parts.length - 1).join(" · ") : sub
    readonly property int nowMin: host ? host.wxNow.getHours() * 60 + host.wxNow.getMinutes() : 0
    readonly property bool night: hasSun ? (nowMin < host.sunriseMin || nowMin > host.sunsetMin) : false
    readonly property real sf: host ? host.dayFrac : 0
    // °F (the cache's unit) mapped onto the heat ramp's input range
    readonly property real heatC: 35 + FaceKit.clamp(((isNaN(temp) ? 50 : temp) - 20) / 80) * 55
    readonly property color hc: FaceKit.heat(heatC)

    FaceAmbient { id: amb; active: face.motion }

    readonly property real cx: 72
    readonly property real cy: 84

    FaceSlab {}

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        FaceLabel {
            visible: !face.hasData
            bx: 174; by: 88; align: "center"
            text: qsTr("Waiting for weather."); px: 10; color: FaceKit.dim
        }
        Rectangle {
            visible: !face.hasData
            x: 162; y: 100; width: 24; height: 2; radius: 1
            color: FaceKit.a(FaceKit.seam, 0.55)
        }

        Item {
            visible: face.hasData
            anchors.fill: parent

            FaceDisc {
                cx: face.cx; cy: face.cy; radius: 76; mid: 0.6
                c0: FaceKit.a(face.hc, 0.3); c1: FaceKit.a(face.hc, 0.09); c2: FaceKit.a(face.hc, 0)
                opacity: face.motion ? 0.88 + 0.12 * Math.sin(amb.t * 1.1) : 1
            }
            RxSpin {
                cx: face.cx; cy: face.cy
                rotation: amb.t * 8 / 52 * 180 / Math.PI
                Item {
                    x: -56; y: -56; width: 112; height: 112
                    layer.enabled: true; layer.textureSize: Theme.texSize(width, height); layer.smooth: true
                    FaceArc { cx: 56; cy: 56; r: 52; lw: 1.2; a0: 0; sweep: 360; n: 47; gapDeg: 4.4; frac: 1; on: FaceKit.a(FaceKit.l5, 0.4); off: "transparent" }
                }
            }
            FaceArc {
                layer.enabled: true; layer.textureSize: Theme.texSize(width, height); layer.smooth: true
                x: face.cx - 50; y: face.cy - 50; width: 100; height: 100
                cx: 50; cy: 50; r: 45; lw: 4; a0: 135; sweep: 270; n: 27
                frac: isNaN(face.hi) || isNaN(face.lo) || isNaN(face.temp) ? 0
                      : FaceKit.clamp((face.temp - face.lo) / Math.max(1, face.hi - face.lo))
                on: face.hc; off: FaceKit.a(FaceKit.l4, 0.2)
            }
            FaceDisc {
                cx: face.cx; cy: face.cy; radius: 38; mid: 0.5
                c0: FaceKit.a(face.hc, 0.3); c1: FaceKit.mix(FaceKit.a(face.hc, 0.3), FaceKit.a(FaceKit.void_, 0.9), 0.5); c2: FaceKit.a(FaceKit.void_, 0.9)
            }
            FaceGlyph { cx: face.cx; cy: face.cy; s: 34; sky: face.sky; night: face.night; color: FaceKit.l6; t: amb.t }
            FaceLabel {
                visible: !isNaN(face.lo)
                bx: face.cx - 30; by: face.cy + 46; align: "center"
                text: "L " + face.lo + "°"; fam: "num"; px: 7; color: FaceKit.dim
            }
            FaceLabel {
                visible: !isNaN(face.hi)
                bx: face.cx + 30; by: face.cy + 46; align: "center"
                text: "H " + face.hi + "°"; fam: "num"; px: 7; color: FaceKit.dim
            }

            FaceLabel {
                bx: 140; by: 64
                text: isNaN(face.temp) ? String(face.host ? face.host.big : "").trim() : face.temp + "°"
                fam: "tech"; px: 34; w: 900; color: FaceKit.text
            }
            FaceLabel {
                bx: 140; by: 82; maxW: 186
                text: face.word.toUpperCase()
                fam: "tech"; px: 8; w: 700; color: face.hc; track: 1.6
            }
            FaceLabel {
                bx: 140; by: 100; maxW: 186
                text: face.detail
                fam: "num"; px: 9; color: FaceKit.muted
            }
            FaceLabel {
                bx: 140; by: 114; maxW: 186
                text: face.place
                px: 9; color: FaceKit.dim
            }
            Item {
                visible: face.hasSun
                anchors.fill: parent
                RxSegBar {
                    x: 140; y: 128; width: Theme.px(26 * 7.1); height: 6
                    n: 26; frac: face.sf; gapPx: 1.5
                    on: FaceKit.l5; off: FaceKit.a(FaceKit.l4, 0.2)
                }
                Rectangle {
                    visible: !face.night
                    x: Theme.px(140 + face.sf * 184 - 3.5); y: Theme.px(131 - 3.5); width: 7; height: 7; radius: 3.5
                    color: FaceKit.l6; antialiasing: true
                }
                FaceLabel {
                    bx: 140; by: 152
                    text: "↑ " + (face.host ? face.host.hhmm(face.host.sunriseMin) : "")
                    fam: "num"; px: 8.5; color: FaceKit.muted
                }
                FaceLabel {
                    bx: 326; by: 152; align: "right"
                    text: "↓ " + (face.host ? face.host.hhmm(face.host.sunsetMin) : "")
                    fam: "num"; px: 8.5; color: FaceKit.muted
                }
            }
        }
    }
}
