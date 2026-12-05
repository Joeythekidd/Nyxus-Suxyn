// ENGINEERING DECK · Weather (widget themes, 2026-11-20). Mockup dkWx():
// an atmospherics panel — LCD temperature, a framed condition glyph, a
// dot-leader table, and a 24-hour sun bar showing the daylight window with
// a "now" needle. Reads nyxus-lock-weather's cache through the chip; it
// never fetches.
import QtQuick
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 161

    readonly property bool motion: host ? host.motionOn === true : false
    readonly property bool hasData: host ? host.hasData === true : false
    readonly property bool hasSun: host ? host.hasSun === true : false
    readonly property date wxNow: host ? host.wxNow : new Date()
    readonly property int temp: host ? FaceKit.wxTemp(host.big) : NaN
    readonly property var subParts: host ? String(host.sub || "").split("·").map(function (x) { return x.trim(); }) : []
    readonly property string place: subParts.length > 1 ? subParts[subParts.length - 1] : ""
    readonly property int feels: host ? FaceKit.wxFeels(host.sub) : NaN
    readonly property int hi: host ? FaceKit.wxHi(host.sub) : NaN
    readonly property int lo: host ? FaceKit.wxLo(host.sub) : NaN
    readonly property real nowH: wxNow.getHours() + wxNow.getMinutes() / 60
    readonly property int nowMin: wxNow.getHours() * 60 + wxNow.getMinutes()
    readonly property bool night: hasSun && (nowMin < host.sunriseMin || nowMin > host.sunsetMin)
    readonly property string tempStr: isNaN(temp) ? "--" : (Math.abs(temp) < 10 && temp >= 0 ? " " + temp : String(temp))

    FaceAmbient { id: amb; active: face.motion }

    DeckCard { cut: 14 }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        FaceLabel { bx: 22; by: 30; text: qsTr("ATMOS"); fam: "tech"; px: 8; w: 700; color: FaceKit.dim; track: 2.4 }
        FaceLabel {
            bx: 326; by: 30; align: "right"; maxW: 220
            text: face.place.toUpperCase(); fam: "num"; px: 9; w: 600; color: FaceKit.muted
        }

        // the honest wait
        FaceLabel {
            visible: !face.hasData
            bx: 174; by: 86; align: "center"
            text: qsTr("Waiting for weather."); px: 10; color: FaceKit.dim
        }
        FaceLabel {
            visible: !face.hasData
            bx: 174; by: 104; align: "center"
            text: qsTr("NO TELEMETRY"); fam: "tech"; px: 7; w: 700; color: FaceKit.a(FaceKit.dim, 0.7); track: 2
        }

        Item {
            visible: face.hasData
            width: 348; height: 173

            Seg7Str {
                id: lcd
                x: 22; y: 42
                str: face.tempStr
                dw: 24; dh: 46; th: 5; gap: 6
            }
            FaceLabel {
                bx: 22 + lcd.advance; by: 52
                text: "°"; fam: "tech"; px: 10; w: 700; color: FaceKit.l5
            }
            Chamfer {
                x: Theme.px(106.5); y: Theme.px(40.5); width: 44; height: 44; c1: 6; c2: 0
                stroke: FaceKit.a(FaceKit.l5, 0.5)
            }
            FaceGlyph {
                cx: 128.5; cy: 62.5; s: 30
                sky: face.host ? FaceKit.wxSky(face.host.cond) : "clear"
                night: face.night
                color: FaceKit.l6
                t: amb.t
            }
            Repeater {
                model: [
                    [qsTr("COND"), face.host ? FaceKit.wxWord(face.host.cond).toUpperCase() : ""],
                    [qsTr("FEELS"), isNaN(face.feels) ? "—" : face.feels + "°"],
                    [qsTr("HI / LO"), (isNaN(face.hi) ? "—" : face.hi + "°") + " / " + (isNaN(face.lo) ? "—" : face.lo + "°")]
                ]
                Item {
                    id: tr
                    required property int index
                    required property var modelData
                    readonly property real ry: 52 + index * 17
                    FaceLabel { id: tk; bx: 164; by: tr.ry; text: tr.modelData[0]; fam: "num"; px: 8.5; w: 600; color: FaceKit.muted }
                    FaceLabel { id: tv; bx: 326; by: tr.ry; align: "right"; maxW: 110; text: tr.modelData[1]; fam: "num"; px: 9.5; w: 600; color: FaceKit.text }
                    Leaders { x0: 164 + tk.width + 5; x1: tv.x - 2; ly: tr.ry }
                }
            }

            // 24-hour sun bar
            Repeater {
                model: 24
                Rectangle {
                    required property int index
                    readonly property real r0: face.hasSun ? face.host.sunriseMin / 60 : 99
                    readonly property real r1: face.hasSun ? face.host.sunsetMin / 60 : -1
                    readonly property bool day: index + 1 > r0 && index < r1
                    x: Theme.px(22 + index * 12.7); y: 112; width: Theme.px(10.5); height: 12
                    color: index < face.nowH && day ? FaceKit.l5 : day ? FaceKit.a(FaceKit.l5, 0.3) : FaceKit.a(FaceKit.l4, 0.14)
                }
            }
            Rectangle { x: Theme.px(22 + face.nowH * 12.7 - 0.5); y: 106; width: Theme.px(1.5); height: 24; color: FaceKit.warn }
            FaceLabel {
                visible: face.hasSun
                bx: 22; by: 146; text: face.hasSun ? "↑ " + face.host.hhmm(face.host.sunriseMin) : ""
                fam: "num"; px: 9; color: FaceKit.muted
            }
            FaceLabel {
                visible: face.hasSun
                bx: 174; by: 146; align: "center"
                text: qsTr("DAYLIGHT %1%").arg(Math.round((face.host ? face.host.dayFrac : 0) * 100))
                fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 1.2
            }
            FaceLabel {
                visible: face.hasSun
                bx: 326; by: 146; align: "right"; text: face.hasSun ? "↓ " + face.host.hhmm(face.host.sunsetMin) : ""
                fam: "num"; px: 9; color: FaceKit.muted
            }
        }
    }
}
