// ENGINEERING DECK · Now Playing (widget themes, 2026-11-20). Not in the
// mockup; built in the family's language: elapsed time on a seven-segment
// LCD, the track on an LCD title strip, a segment progress bar (tap to seek
// where the player allows it), dot leaders between the stamps, and a run of
// chevrons that only rolls while something plays. Same controls as the
// classic chip: previous / play-pause / next / more (the Media panel); each
// dims to the seam rung when the player cannot do it.
import QtQuick
import QtQuick.Shapes
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 170

    readonly property var media: host ? host.media : null
    readonly property bool motion: host ? host.motionOn === true : false
    readonly property bool playing: media ? media.playing === true : false
    readonly property bool hasTimeline: host ? host.hasTimeline === true : false
    readonly property real frac: host ? host.frac : 0
    readonly property real posSec: host ? host.posSec : 0
    readonly property string elapsed: host && hasTimeline ? host.fmt(posSec) : "-:--"
    readonly property string total: host && hasTimeline ? host.fmt(host.lenSec) : ""

    FaceAmbient { id: amb; active: face.motion && face.playing }

    DeckCard { cut: 14 }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        FaceLabel { bx: 22; by: 30; text: qsTr("AUDIO DECK"); fam: "tech"; px: 8; w: 700; color: FaceKit.dim; track: 2.4 }
        FaceLabel {
            bx: 326; by: 30; align: "right"; maxW: 200
            text: face.media && face.media.sourceLabel ? String(face.media.sourceLabel).toUpperCase() : qsTr("NOW PLAYING")
            fam: "num"; px: 9; w: 600; color: FaceKit.muted
        }

        // elapsed, on the LCD
        Seg7Str {
            id: lcd
            x: 22; y: 42
            str: face.elapsed
            dw: 18; dh: 34; th: 4; gap: 5
            on: FaceKit.l6
            colonOn: !face.playing || !face.motion || Math.floor(face.posSec) % 2 === 0
        }
        FaceLabel {
            visible: face.total.length > 0
            bx: 22; by: 90
            text: "/ " + face.total; fam: "num"; px: 8.5; color: FaceKit.dim
        }
        Repeater {
            model: [qsTr("PLAY"), qsTr("HOLD")]
            Item {
                id: lamp
                required property int index
                required property string modelData
                readonly property bool lit: index === 0 ? face.playing : !face.playing
                x: 74 + index * 29; y: 80
                Rectangle {
                    x: Theme.px(0.5); y: Theme.px(0.5); width: 26; height: 12
                    color: "transparent"; border.width: 1
                    border.color: lamp.lit ? FaceKit.l5 : FaceKit.a(FaceKit.l4, 0.3)
                }
                Rectangle { visible: lamp.lit; x: 2; y: 2; width: 23; height: 9; color: FaceKit.a(FaceKit.l5, 0.85) }
                FaceLabel {
                    bx: 13.5; by: 9.5; align: "center"
                    text: lamp.modelData; fam: "tech"; px: 6; w: 700
                    color: lamp.lit ? FaceKit.void_ : FaceKit.dim
                }
            }
        }

        // the LCD title strip
        Chamfer {
            x: Theme.px(136.5); y: Theme.px(40.5); width: 189; height: 52; c1: 6; c2: 0
            fill: FaceKit.a(FaceKit.void_, 0.5)
            stroke: FaceKit.a(FaceKit.l4, 0.45)
        }
        FaceLabel {
            bx: 144; by: 60; maxW: 174
            text: face.media && face.media.displayTitle ? String(face.media.displayTitle).toUpperCase() : qsTr("NOTHING PLAYING")
            fam: "num"; px: 11; w: 600; color: FaceKit.l6
        }
        FaceLabel {
            bx: 144; by: 78; maxW: 174
            text: face.media && face.media.displaySubtitle ? face.media.displaySubtitle : ""
            fam: "num"; px: 9; color: FaceKit.muted
        }

        // progress: 32 segments, tap to seek
        Item {
            visible: face.hasTimeline
            x: 22; y: 102; width: 304; height: 9
            Repeater {
                model: 32
                Rectangle {
                    required property int index
                    readonly property int cur: Math.min(31, Math.floor(face.frac * 32))
                    x: Theme.px(index * 9.5); width: Theme.px(7.5); height: 9
                    color: index === cur ? FaceKit.l6 : (index + 0.5) / 32 <= face.frac ? FaceKit.l5 : FaceKit.a(FaceKit.l4, 0.16)
                }
            }
            TapHandler {
                enabled: face.media !== null && face.media.canSeek === true
                onTapped: function (pt) { face.media.seekFraction(Math.max(0, Math.min(1, pt.position.x / 304))); }
            }
        }
        FaceLabel {
            visible: !face.hasTimeline
            bx: 174; by: 110; align: "center"
            text: qsTr("STREAM · NO TIMELINE"); fam: "tech"; px: 7; w: 700; color: FaceKit.dim; track: 2
        }
        FaceLabel { id: te; visible: face.hasTimeline; bx: 22; by: 126; text: face.elapsed; fam: "num"; px: 9; color: FaceKit.dim }
        FaceLabel { id: tt; visible: face.hasTimeline; bx: 326; by: 126; align: "right"; text: face.total; fam: "num"; px: 9; color: FaceKit.dim }
        Leaders { visible: face.hasTimeline; x0: 22 + te.width + 6; x1: tt.x - 4; ly: 126 }

        // the chevron run: rolls only while playing
        Item {
            x: 22; y: 142; width: 120; height: 16
            clip: true
            Rectangle { anchors.fill: parent; color: FaceKit.a(FaceKit.void_, 0.6) }
            Shape {
                x: face.playing && face.motion ? -((amb.t * 14) % 18) : 0
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: "transparent"
                    fillColor: face.playing ? FaceKit.a(FaceKit.l5, 0.35) : FaceKit.a(FaceKit.l4, 0.18)
                    PathSvg {
                        path: {
                            var p = "";
                            for (var x = -18; x < 120 + 36; x += 18)
                                p += "M " + x + " 0 L " + (x + 7) + " 0 L " + (x + 15) + " 8 L " + (x + 7) + " 16 L "
                                   + x + " 16 L " + (x + 8) + " 8 Z ";
                            return p;
                        }
                    }
                }
            }
        }

        component Key: Item {
            id: key
            property string glyph: "play"
            property bool can: true
            property bool lit: false
            property real gs: 14
            signal pressed()
            Chamfer {
                anchors.fill: parent; c1: 4; c2: 0
                fill: key.lit ? FaceKit.a(FaceKit.l5, 0.16) : FaceKit.a(FaceKit.void_, 0.4)
                stroke: key.can ? FaceKit.a(FaceKit.l5, 0.55) : FaceKit.a(FaceKit.seam, 0.5)
            }
            MediaGlyph {
                anchors.centerIn: parent
                name: key.glyph; size: key.gs
                color: key.can ? (key.lit ? FaceKit.l6 : FaceKit.muted) : FaceKit.seam
            }
            TapHandler { enabled: key.can; onTapped: key.pressed() }
        }
        Key {
            x: 178; y: 139; width: 30; height: 22
            glyph: "prev"; can: face.media !== null && face.media.canGoPrevious === true
            onPressed: face.media.previous()
        }
        Key {
            x: 214; y: 136; width: 40; height: 28; gs: 18
            glyph: face.playing ? "pause" : "play"; lit: face.playing
            can: face.media !== null && face.media.canTogglePlaying === true
            onPressed: face.media.togglePlaying()
        }
        Key {
            x: 260; y: 139; width: 30; height: 22
            glyph: "next"; can: face.media !== null && face.media.canGoNext === true
            onPressed: face.media.next()
        }
        Key {
            x: 302; y: 139; width: 24; height: 22; gs: 13
            glyph: "more"; can: true
            onPressed: Bus.openMedia()
        }
    }
}
