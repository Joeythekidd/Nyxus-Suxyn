// ORRERY · Now Playing (widget themes, 2026-11-20). Not in the mockup;
// designed in the family's language. The track is a body on an orbit
// round its album art (the star): where it sits on the orbit IS the
// position in the track, and the lit arc behind it is the time played. A
// star-chart line under the title repeats the progress and takes a tap to
// seek. Same controls and bindings as the classic chip.
//
// Host: the now-playing chip — media (MediaSource), posSec, lenSec,
// hasTimeline, frac, fmt(), artSource.
import QtQuick
import QtQuick.Shapes
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 170

    readonly property var md: host ? host.media : null
    readonly property bool motion: host ? host.motionOn === true : false
    FaceAmbient { id: amb; active: face.motion && face.md !== null && face.md.playing }
    readonly property real frac: host && host.hasTimeline ? host.frac : 0
    readonly property bool timeline: host ? host.hasTimeline === true : false

    readonly property real ocx: 76
    readonly property real ocy: 96
    readonly property real orx: 56
    readonly property real tilt: 0.62

    FaceSlab {}

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        FaceStars {
            x: 8; y: 8; width: 332; height: face.height - 4
            seed: 67; count: 40; hardN: 2
            t: amb.t; twinkle: face.motion
        }

        // the orbit: remaining time dashed, played time lit
        Shape {
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: FaceKit.a(FaceKit.l4, 0.45); strokeWidth: 1; fillColor: "transparent"
                strokeStyle: ShapePath.DashLine; dashPattern: [2, 3]
                PathAngleArc { centerX: face.ocx; centerY: face.ocy; radiusX: face.orx; radiusY: face.orx * face.tilt; startAngle: 0; sweepAngle: 360 }
            }
        }
        Item {
            visible: face.timeline
            width: 348; height: 182
            transform: Scale { origin.x: face.ocx; origin.y: face.ocy; yScale: face.tilt }
            FaceArc {
                cx: face.ocx; cy: face.ocy; r: face.orx; lw: 1.8
                a0: -90; sweep: 360; n: 0; frac: face.frac
                on: FaceKit.l0; off: "transparent"
                capStyle: ShapePath.RoundCap
            }
        }
        Repeater {
            model: 4
            Rectangle {
                required property int index
                readonly property real a: index * Math.PI / 2 - Math.PI / 2
                x: face.ocx + Math.cos(a) * (face.orx + 6) - 1
                y: face.ocy + Math.sin(a) * (face.orx + 6) * face.tilt - 1
                width: 2; height: 2
                color: FaceKit.a(FaceKit.l5, 0.7)
            }
        }
        // a slow outer ring that turns while something plays
        Item {
            width: 348; height: 182
            transform: Scale { origin.x: face.ocx; origin.y: face.ocy; yScale: face.tilt }
            Item {
                x: face.ocx; y: face.ocy
                rotation: amb.t * 6
                Shape {
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: FaceKit.a(FaceKit.l5, 0.22); strokeWidth: 1; fillColor: "transparent"
                        strokeStyle: ShapePath.DashLine; dashPattern: [1, 6]
                        PathAngleArc { centerX: 0; centerY: 0; radiusX: face.orx + 14; radiusY: face.orx + 14; startAngle: 0; sweepAngle: 360 }
                    }
                }
            }
        }

        // the star: the album art, in a corona
        FaceDisc {
            cx: face.ocx; cy: face.ocy; radius: 40; mid: 0.45
            c0: FaceKit.a(FaceKit.l6, 0.45); c1: FaceKit.a(FaceKit.l0, 0.2); c2: FaceKit.a(FaceKit.l0, 0)
        }
        Rectangle {
            id: art
            x: face.ocx - 20; y: face.ocy - 20; width: 40; height: 40
            radius: 20
            color: FaceKit.void_
            border.width: 1; border.color: FaceKit.a(FaceKit.l6, 0.6)
            antialiasing: true
            MediaGlyph {
                anchors.centerIn: parent
                visible: artImg.status !== Image.Ready
                name: "note"; size: 18; color: FaceKit.l6
            }
            Image {
                id: artImg
                anchors.centerIn: parent
                width: 28; height: 28
                fillMode: Image.PreserveAspectCrop
                source: face.host ? face.host.artSource : ""
                sourceSize.width: 64; sourceSize.height: 64
                visible: status === Image.Ready
                asynchronous: true
            }
        }

        // the track, a body on its orbit
        Item {
            visible: face.timeline
            readonly property real a: face.frac * 2 * Math.PI - Math.PI / 2
            x: face.ocx + Math.cos(a) * face.orx
            y: face.ocy + Math.sin(a) * face.orx * face.tilt
            z: Math.sin(a) < 0 ? 0 : 2
            FaceDisc {
                cx: 0; cy: 0; radius: 12; mid: 0.4
                c0: FaceKit.a(FaceKit.l6, 0.6); c1: FaceKit.a(FaceKit.l0, 0.25); c2: FaceKit.a(FaceKit.l0, 0)
            }
            Rectangle { x: Theme.px(-3.5); y: Theme.px(-3.5); width: 7; height: 7; radius: 3.5; color: FaceKit.l6; antialiasing: true }
        }

        // ── the readout ─────────────────────────────────────────────
        readonly property real tx: 158
        FaceLabel {
            bx: m.tx; by: 32; maxW: 168
            text: face.md && face.md.sourceLabel.length > 0 ? face.md.sourceLabel.toUpperCase() : qsTr("NOW PLAYING")
            fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 2
        }
        FaceLabel {
            bx: m.tx; by: 54; maxW: 168
            text: face.md && face.md.displayTitle.length > 0 ? face.md.displayTitle : qsTr("Nothing playing")
            px: 14; w: 600; color: FaceKit.text
        }
        FaceLabel {
            bx: m.tx; by: 71; maxW: 168
            text: face.md ? face.md.displaySubtitle : ""
            px: 10.5; color: FaceKit.muted
        }
        FaceLabel {
            visible: face.timeline
            bx: m.tx; by: 92
            text: face.host ? face.host.fmt(face.host.posSec) : ""
            fam: "num"; px: 9; color: FaceKit.l5
        }
        FaceLabel {
            visible: face.timeline
            bx: 326; by: 92; align: "right"
            text: face.host ? face.host.fmt(face.host.lenSec) : ""
            fam: "num"; px: 9; color: FaceKit.dim
        }
        // the star-chart line: dotted remaining, lit played, a star at now
        Item {
            id: chart
            visible: face.timeline
            x: m.tx; y: 104; width: 326 - m.tx; height: 12
            Repeater {
                model: Math.floor(chart.width / 6) + 1
                Rectangle {
                    required property int index
                    x: index * 6; y: Theme.px(5.5); width: Theme.px(1.5); height: Theme.px(1.5)
                    color: index * 6 <= chart.width * face.frac ? FaceKit.l0 : FaceKit.a(FaceKit.l4, 0.55)
                }
            }
            Rectangle { x: 0; y: 6; width: chart.width * face.frac; height: Theme.px(0.8); color: FaceKit.a(FaceKit.l0, 0.6) }
            Rectangle { x: Theme.px(chart.width * face.frac - 0.5); y: 1; width: 1; height: 11; color: FaceKit.l6 }
            Rectangle { x: chart.width * face.frac - 5; y: 6; width: 11; height: 1; color: FaceKit.l6 }
            TapHandler {
                enabled: face.md !== null && face.md.canSeek
                onTapped: function (pt) { face.md.seekFraction(pt.position.x / chart.width); }
            }
        }

        // ── controls: the classic chip's, same gates ────────────────
        Row {
            x: m.tx - 2; y: 128
            spacing: 22
            MediaGlyph {
                name: "prev"; size: 15
                anchors.verticalCenter: parent.verticalCenter
                color: face.md && face.md.canGoPrevious ? FaceKit.muted : FaceKit.seam
                TapHandler { enabled: face.md !== null && face.md.canGoPrevious; onTapped: face.md.previous() }
            }
            MediaGlyph {
                name: face.md && face.md.playing ? "pause" : "play"; size: 20
                anchors.verticalCenter: parent.verticalCenter
                color: face.md && face.md.canTogglePlaying ? FaceKit.l0 : FaceKit.seam
                TapHandler { enabled: face.md !== null && face.md.canTogglePlaying; onTapped: face.md.togglePlaying() }
            }
            MediaGlyph {
                name: "next"; size: 15
                anchors.verticalCenter: parent.verticalCenter
                color: face.md && face.md.canGoNext ? FaceKit.muted : FaceKit.seam
                TapHandler { enabled: face.md !== null && face.md.canGoNext; onTapped: face.md.next() }
            }
        }
        MediaGlyph {
            x: 326 - 15; y: 131
            name: "more"; size: 15
            color: FaceKit.dim
            TapHandler { onTapped: Bus.openMedia() }
        }
    }
}
