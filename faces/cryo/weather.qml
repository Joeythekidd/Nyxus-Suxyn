// CRYO BANK · Weather (widget themes, 2026-11-20). A glass thermometer,
// the condition glyph, a daylight capsule filled from sunrise to sunset,
// and rain or snow drifting behind the glass. Mockup cyWx(); coordinates
// are the mockup's (layer space) in `m` at -6,-6.
//
// Host: the weather chip — big, cond, sub, sunriseMin, sunsetMin, hasData,
// hasSun, dayFrac, wxNow, hhmm(), motionOn. A view of the lock-weather
// cache; nothing here fetches.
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
    readonly property string sky: host ? FaceKit.wxSky(host.cond) : "clear"
    readonly property int nowMin: host ? host.wxNow.getHours() * 60 + host.wxNow.getMinutes() : 0
    readonly property bool night: hasSun && (nowMin < host.sunriseMin || nowMin > host.sunsetMin)

    FaceAmbient { id: amb; active: face.motion }

    FaceSlab { r: 12 }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        // rain / snow drifting behind the glass
        Item {
            visible: face.hasData && (face.sky === "rain" || face.sky === "snow")
            x: 7; y: 7; width: 334; height: 159
            clip: true
            Repeater {
                model: 26
                Rectangle {
                    required property int index
                    readonly property bool rain: face.sky === "rain"
                    // seeded positions (stable), fall off the ambient clock
                    function h(k) { var v = Math.sin(k * 12.9898 + 78.233) * 43758.5453; return v - Math.floor(v); }
                    readonly property real rx: 63 + h(index) * 260
                    readonly property real ry0: h(index + 101) * 160
                    readonly property real sp: rain ? 60 : 14
                    x: rx + (rain ? 0 : Math.sin(amb.t + index) * 3)
                    y: 3 + ((ry0 + amb.t * sp) % 160)
                    width: Theme.px(rain ? 1 : 2.4); height: Theme.px(rain ? 6 : 2.4)
                    radius: rain ? 0 : 1.2
                    color: FaceKit.a(FaceKit.l5, 0.25)
                    antialiasing: !rain
                }
            }
        }

        Item {
            visible: face.hasData
            width: 348; height: 173

            // the thermometer
            FaceFluid {
                x: 24; y: 24; width: 20; height: 112
                radius: 10; seed: 3; t: amb.t
                level: isNaN(face.temp) ? 0 : FaceKit.clamp(face.temp / 100)
            }
            Rectangle {
                x: 34 - 11; y: 144 - 11; width: 22; height: 22; radius: 11
                color: FaceKit.l5; border.width: 1; border.color: FaceKit.a(FaceKit.l6, 0.6)
                antialiasing: true
            }
            Repeater {
                model: [32, 50, 70, 90]
                Item {
                    required property var modelData
                    readonly property real gy: 136 - modelData / 100 * 112
                    Rectangle { x: 46; y: parent.gy; width: 5; height: 1; color: FaceKit.a(FaceKit.l6, 0.4) }
                    FaceLabel { bx: 54; by: parent.gy + 3; text: String(parent.modelData); fam: "num"; px: 6.5; color: FaceKit.dim }
                }
            }

            FaceGlyph {
                cx: 98; cy: 54; s: 36
                sky: face.sky; night: face.night; color: FaceKit.l6; t: amb.t
            }
            FaceLabel {
                bx: 128; by: 70
                text: isNaN(face.temp) ? "—" : face.temp + "°"
                fam: "tech"; px: 38; w: 900; color: FaceKit.text
            }
            FaceLabel {
                bx: 326; by: 66; align: "right"; maxW: 110
                text: face.host ? FaceKit.wxWord(face.host.cond) : ""
                px: 11; color: FaceKit.muted
            }
            FaceLabel {
                bx: 78; by: 96; maxW: 248
                text: face.host ? face.host.sub : ""
                px: 9; color: FaceKit.dim
            }

            // the daylight capsule
            FaceFluid {
                visible: face.hasSun
                x: 78; y: 108; width: 248; height: 14
                horizontal: true; radius: 7; seed: 4; t: amb.t
                level: face.host ? face.host.dayFrac : 0
            }
            FaceLabel {
                visible: face.hasSun
                bx: 78; by: 142
                text: face.host ? qsTr("Sunrise %1").arg(face.host.hhmm(face.host.sunriseMin)) : ""
                fam: "num"; px: 9; color: FaceKit.muted
            }
            FaceLabel {
                visible: face.hasSun
                bx: 326; by: 142; align: "right"
                text: face.host ? qsTr("Sunset %1").arg(face.host.hhmm(face.host.sunsetMin)) : ""
                fam: "num"; px: 9; color: FaceKit.muted
            }
        }

        // the empty state: deliberate, not broken
        Item {
            visible: !face.hasData
            width: 348; height: 173
            FaceFluid {
                x: 24; y: 24; width: 20; height: 112
                radius: 10; seed: 3; t: amb.t; level: 0
            }
            FaceLabel {
                bx: 186; by: 84; align: "center"
                text: qsTr("Waiting for weather."); px: 10; color: FaceKit.dim
            }
            Rectangle {
                x: 174; y: 96; width: 24; height: 2; radius: 1
                color: FaceKit.a(FaceKit.seam, 0.55)
            }
        }
    }
}
