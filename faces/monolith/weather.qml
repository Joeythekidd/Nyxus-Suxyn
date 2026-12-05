// MONOLITH · Weather (widget themes, 2026-11-20). The temperature as the
// slab, condition / feels / high-low in a rail beside it, and a half-hour
// sun ruler with a "now" needle. Mockup moWx(); mockup coordinates via `m`.
// A view of nyxus-lock-weather's cache through the host chip — never a fetch.
import QtQuick
import "../.."
import "."

Item {
    id: face
    property var host: null
    implicitHeight: 161

    readonly property bool motion: host ? host.motionOn === true : false
    readonly property bool hasData: host ? host.hasData === true : false
    readonly property bool hasSun: host ? host.hasSun === true : false
    readonly property date wxNow: host ? host.wxNow : new Date()
    readonly property int temp: FaceKit.wxTemp(host ? host.big : "")
    readonly property string sky: FaceKit.wxSky(host ? host.cond : "")
    readonly property var subParts: {
        var p = String(host ? host.sub : "").split("·");
        var out = [];
        for (var i = 0; i < p.length; i++) out.push(p[i].trim());
        return out;
    }
    readonly property string place: subParts.length > 1 ? subParts[subParts.length - 1] : ""
    readonly property int feels: FaceKit.wxFeels(host ? host.sub : "")
    readonly property int hi: FaceKit.wxHi(host ? host.sub : "")
    readonly property int lo: FaceKit.wxLo(host ? host.sub : "")
    readonly property int nowMin: wxNow.getHours() * 60 + wxNow.getMinutes()
    readonly property bool night: hasSun && (nowMin < host.sunriseMin || nowMin > host.sunsetMin)
    function deg(v) { return isNaN(v) ? "—" : v + "°"; }

    FaceAmbient { id: amb; active: face.motion }

    FaceSlab { r: 4 }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        FaceLabel {
            bx: 22; by: 28; maxW: 270
            text: face.place !== "" ? qsTr("OUTSIDE · %1").arg(face.place.toUpperCase()) : qsTr("OUTSIDE")
            fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 2.4
        }
        FaceGlyph {
            visible: face.hasData
            cx: 312; cy: 26; s: 22
            sky: face.sky; night: face.night
            color: FaceKit.l5; t: amb.t
        }

        // ── waiting: deliberate, not broken ─────────────────────────
        FaceLabel {
            visible: !face.hasData
            bx: 174; by: 88; align: "center"
            text: qsTr("Waiting for weather.")
            px: 10; color: FaceKit.dim
        }
        Rectangle {
            visible: !face.hasData
            x: 162; y: 100; width: 24; height: 2; radius: 1
            color: FaceKit.a(FaceKit.seam, 0.55)
        }

        Item {
            anchors.fill: parent
            visible: face.hasData

            SlabText {
                text: isNaN(face.temp) ? "—" : face.temp + "°"
                bx: 22; by: 108; px: 80; maxW: 168
                t: amb.t; motion: face.motion; scan: 24
            }

            Repeater {
                model: [[qsTr("COND"), FaceKit.wxWord(face.host ? face.host.cond : "") || "—"],
                        [qsTr("FEELS"), face.deg(face.feels)],
                        [qsTr("HIGH / LOW"), face.deg(face.hi) + " / " + face.deg(face.lo)]]
                Item {
                    required property var modelData
                    required property int index
                    FaceLabel {
                        bx: 206; by: 46 + index * 24 + 2
                        text: modelData[0]
                        fam: "tech"; px: 6.8; w: 700; color: FaceKit.dim; track: 1.5
                    }
                    FaceLabel {
                        bx: 206; by: 46 + index * 24 + 16; maxW: 120
                        text: modelData[1]
                        fam: "num"; px: 11.5; w: 600; color: FaceKit.text
                    }
                }
            }
            Rectangle { x: 196; y: 40; width: 1; height: 76; color: FaceKit.a(FaceKit.seam, 0.3) }

            // the half-hour sun ruler and the "now" needle
            Item {
                anchors.fill: parent
                visible: face.hasSun
                readonly property real now: face.wxNow.getHours() + face.wxNow.getMinutes() / 60
                readonly property real r0: face.host ? face.host.sunriseMin / 60 : 0
                readonly property real r1: face.host ? face.host.sunsetMin / 60 : 0
                id: ruler
                Repeater {
                    model: 49
                    Rectangle {
                        required property int index
                        readonly property real h: index / 2
                        readonly property bool day: h >= ruler.r0 && h <= ruler.r1
                        x: Theme.px(22 + index * 6.33)
                        y: 126 + (index % 4 ? 3 : 0)
                        width: 1; height: index % 4 ? 6 : 9
                        color: day ? (h <= ruler.now ? FaceKit.l5 : FaceKit.a(FaceKit.l5, 0.4))
                                   : FaceKit.a(FaceKit.l4, 0.3)
                    }
                }
                Rectangle { x: Theme.px(22 + ruler.now * 12.66); y: 122; width: Theme.px(1.5); height: 15; color: FaceKit.warn }
                FaceLabel {
                    bx: 22; by: 154
                    text: "↑ " + (face.host ? face.host.hhmm(face.host.sunriseMin) : "")
                    fam: "num"; px: 9; color: FaceKit.muted
                }
                FaceLabel {
                    bx: 326; by: 154; align: "right"
                    text: "↓ " + (face.host ? face.host.hhmm(face.host.sunsetMin) : "")
                    fam: "num"; px: 9; color: FaceKit.muted
                }
            }
        }
    }
}
