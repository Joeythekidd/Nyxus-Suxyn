// MONOLITH · Now Playing (widget themes, 2026-11-20 — designed for this
// family; the mockup did not draw it). The track title is the slab, cut and
// auto-fitted; the artist sits under it; a machined rail carries the
// elapsed / length cells, the transport and a 2 px progress rail with a
// tick every tenth. Same controls and bindings as the classic chip: prev /
// play-pause / next / more (the Media panel), seek by tapping the rail only
// where the player can seek, and a control the player cannot honour dims to
// the seam rung.
import QtQuick
import "../.."
import "."

Item {
    id: face
    property var host: null
    implicitHeight: 170

    readonly property bool motion: host ? host.motionOn === true : false
    readonly property var media: host ? host.media : null
    readonly property bool playing: media ? media.playing === true : false
    readonly property bool hasTimeline: host ? host.hasTimeline === true : false
    readonly property real frac: host ? host.frac : 0

    FaceAmbient { id: amb; active: face.motion && face.playing }

    FaceSlab { r: 4 }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        RailRuler { y0: 20; y1: 170 }

        FaceLabel {
            bx: 26; by: 28; maxW: 210
            text: face.media && face.media.sourceLabel ? String(face.media.sourceLabel).toUpperCase()
                                                       : qsTr("NOW PLAYING")
            fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 3
        }
        FaceLabel {
            bx: 326; by: 28; align: "right"
            text: face.playing ? qsTr("PLAYING") : qsTr("PAUSED")
            fam: "tech"; px: 7.5; w: 700; track: 1.2
            color: face.playing ? FaceKit.l5 : FaceKit.dim
        }

        SlabText {
            text: face.media && face.media.displayTitle ? face.media.displayTitle : qsTr("Nothing playing")
            bx: 26; by: 80; px: 46; maxW: 300; minPx: 24
            t: amb.t; motion: face.motion && face.playing; scan: 26
        }
        FaceLabel {
            bx: 26; by: 100; maxW: 300
            text: face.media ? face.media.displaySubtitle || "" : ""
            px: 11; color: FaceKit.muted
        }
        Rectangle { x: 26; y: 110; width: 300; height: 1; color: FaceKit.a(FaceKit.seam, 0.4) }

        MonoCell {
            visible: face.hasTimeline
            x: 26; y: 118; w: 66
            tag: qsTr("ELAPSED")
            val: face.host ? face.host.fmt(face.host.posSec) : "0:00"
        }
        MonoCell {
            visible: face.hasTimeline
            x: 104; y: 118; w: 66
            tag: qsTr("LENGTH")
            val: face.host ? face.host.fmt(face.host.lenSec) : "0:00"
        }
        MonoCell {
            visible: !face.hasTimeline
            x: 26; y: 118; w: 144
            tag: qsTr("STREAM")
            val: qsTr("live")
        }
        Rectangle { x: 98; y: 120; width: 1; height: 28; color: FaceKit.a(FaceKit.seam, 0.3) }
        Rectangle { x: 178; y: 120; width: 1; height: 28; color: FaceKit.a(FaceKit.seam, 0.3) }

        // transport
        Row {
            x: 196; y: 122
            spacing: 18
            height: 24
            MediaGlyph {
                anchors.verticalCenter: parent.verticalCenter
                name: "prev"; size: Theme.tHead
                color: face.media && face.media.canGoPrevious ? FaceKit.muted : FaceKit.seam
                TapHandler { enabled: face.media && face.media.canGoPrevious; onTapped: face.media.previous() }
            }
            MediaGlyph {
                anchors.verticalCenter: parent.verticalCenter
                name: face.playing ? "pause" : "play"; size: Theme.tTitle
                color: face.media && face.media.canTogglePlaying ? FaceKit.l6 : FaceKit.seam
                TapHandler { enabled: face.media && face.media.canTogglePlaying; onTapped: face.media.togglePlaying() }
            }
            MediaGlyph {
                anchors.verticalCenter: parent.verticalCenter
                name: "next"; size: Theme.tHead
                color: face.media && face.media.canGoNext ? FaceKit.muted : FaceKit.seam
                TapHandler { enabled: face.media && face.media.canGoNext; onTapped: face.media.next() }
            }
            MediaGlyph {
                anchors.verticalCenter: parent.verticalCenter
                name: "more"; size: Theme.tHead
                color: FaceKit.dim
                TapHandler { onTapped: Bus.openMedia() }
            }
        }

        // the progress rail
        Item {
            id: rail
            visible: face.hasTimeline
            x: 26; y: 158; width: 300; height: 8
            Repeater {
                model: 11
                Rectangle {
                    required property int index
                    x: Theme.px(Math.min(rail.width - 1, index * rail.width / 10)); y: 0
                    width: 1; height: index % 5 === 0 ? 4 : 3
                    color: FaceKit.a(FaceKit.l4, index % 5 === 0 ? 0.7 : 0.4)
                }
            }
            Rectangle {
                y: 5; width: rail.width; height: 2
                color: FaceKit.a(FaceKit.l4, 0.22)
                Rectangle { width: parent.width * face.frac; height: 2; color: FaceKit.l5 }
            }
            Rectangle {
                x: rail.width * face.frac - 1; y: 1; width: 2; height: 7
                color: FaceKit.l6
            }
            TapHandler {
                enabled: face.media && face.media.canSeek
                onTapped: function (pt) { face.media.seekFraction(pt.position.x / rail.width); }
            }
        }
    }
}
