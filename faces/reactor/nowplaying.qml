// REACTOR CORE · Now Playing (widget themes, 2026-11-20). Not in the
// mockup; designed in the family's language. The track's progress is a
// segment ring round a hot core that holds the album art, a heat bloom
// breathes behind it while something plays, and a slow inner arc turns.
// Beside it: source, title, artist, a segment rail you can tap to seek, the
// two time stamps, and the same transport as the classic chip — each
// control dims to the seam when the player says it cannot do the thing.
//
// Host: the Now Playing chip — media (MediaSource), posSec, lenSec,
// hasTimeline, frac, fmt(), artSource, motionOn.
import QtQuick
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 170

    readonly property var media: host ? host.media : null
    readonly property bool playing: media ? media.playing === true : false
    readonly property bool motion: host ? host.motionOn === true : false
    readonly property bool hasTimeline: host ? host.hasTimeline === true : false
    readonly property real frac: host ? host.frac : 0
    readonly property string art: host && host.artSource ? host.artSource : ""

    FaceAmbient { id: amb; active: face.motion && face.playing }

    readonly property real cx: 78
    readonly property real cy: 91
    readonly property color heatC: face.playing ? FaceKit.l0 : FaceKit.l4

    FaceSlab {}

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        Item {
            x: 7; y: 7; width: 334; height: face.height
            clip: true
            FaceDisc {
                cx: face.cx - 7; cy: face.cy - 7; radius: 84; mid: 0.6
                c0: FaceKit.a(face.heatC, 0.24); c1: FaceKit.a(face.heatC, 0.07); c2: FaceKit.a(face.heatC, 0)
                opacity: face.motion && face.playing ? 0.86 + 0.14 * Math.sin(amb.t * 1.3) : 1
            }
        }
        // progress: 48 segments round the core
        FaceArc {
            layer.enabled: true; layer.textureSize: Theme.texSize(width, height); layer.smooth: true
            x: face.cx - 72; y: face.cy - 72; width: 144; height: 144
            cx: 72; cy: 72; r: 62; lw: 6; a0: -90; sweep: 360; n: 48
            frac: face.hasTimeline ? face.frac : 0
            on: FaceKit.l5; off: FaceKit.a(FaceKit.l4, 0.16); glow: 0.25
        }
        RxSpin {
            cx: face.cx; cy: face.cy
            rotation: amb.t * 0.6 * 180 / Math.PI
            FaceArc { cx: 0; cy: 0; r: 54; lw: 1.3; a0: 0; sweep: 68.75; n: 0; frac: 1; on: FaceKit.a(FaceKit.l0, 0.45); off: "transparent" }
        }
        FaceDisc {
            cx: face.cx; cy: face.cy; fy: face.cy - 6; radius: 46; mid: 0.7
            c0: FaceKit.a(face.heatC, 0.3); c1: FaceKit.a(FaceKit.void_, 0.75); c2: FaceKit.a(FaceKit.void_, 0.95)
            stroke: FaceKit.a(FaceKit.l5, 0.35)
        }
        Rectangle {
            x: face.cx - 23; y: face.cy - 23; width: 46; height: 46; radius: 4
            color: FaceKit.a(FaceKit.void_, 0.6)
            border.width: 1; border.color: FaceKit.a(FaceKit.l5, 0.45)
            clip: true
            MediaGlyph {
                anchors.centerIn: parent
                visible: artImg.status !== Image.Ready
                name: "note"; size: 20; color: FaceKit.l5
            }
            Image {
                id: artImg
                anchors.fill: parent
                anchors.margins: 1
                fillMode: Image.PreserveAspectCrop
                source: face.art
                visible: status === Image.Ready
                asynchronous: true
            }
        }

        // ── the readout column ──────────────────────────────────────
        FaceLabel {
            bx: 158; by: 32; maxW: 168
            text: face.media && face.media.sourceLabel ? String(face.media.sourceLabel).toUpperCase() : qsTr("NOW PLAYING")
            fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 2
        }
        FaceLabel {
            bx: 158; by: 54; maxW: 168
            text: face.media && face.media.displayTitle ? face.media.displayTitle : qsTr("Nothing playing")
            px: 13; w: 600; color: FaceKit.text
        }
        FaceLabel {
            bx: 158; by: 72; maxW: 168
            text: face.media ? (face.media.displaySubtitle || "") : ""
            px: 10; color: FaceKit.muted
        }
        Item {
            visible: face.hasTimeline
            x: 158; y: 82; width: 168; height: 26
            RxSegBar {
                x: 0; y: 2; width: 168; height: 6
                n: 24; frac: face.frac; gapPx: 1.5
                on: FaceKit.l5; off: FaceKit.a(FaceKit.l4, 0.2)
            }
            TapHandler {
                enabled: face.media ? face.media.canSeek === true : false
                onTapped: function (pt) { face.media.seekFraction(Math.max(0, Math.min(1, pt.position.x / 168))); }
            }
            FaceLabel {
                bx: 0; by: 22
                text: face.host ? face.host.fmt(face.host.posSec) : ""
                fam: "num"; px: 9; color: FaceKit.dim
            }
            FaceLabel {
                bx: 168; by: 22; align: "right"
                text: face.host ? face.host.fmt(face.host.lenSec) : ""
                fam: "num"; px: 9; color: FaceKit.dim
            }
        }

        // ── transport ───────────────────────────────────────────────
        readonly property real ty: 140
        MediaGlyph {
            readonly property bool can: face.media ? face.media.canGoPrevious === true : false
            x: Theme.px(190 - width / 2); y: Theme.px(m.ty - height / 2)
            name: "prev"; size: 15
            color: can ? FaceKit.muted : FaceKit.seam
            TapHandler { enabled: parent.can; onTapped: face.media.previous() }
        }
        FaceArc {
            cx: 236; cy: m.ty; r: 15; lw: 2; a0: -90; sweep: 360; n: 12
            frac: face.playing ? 1 : 0
            on: FaceKit.a(FaceKit.l0, 0.8); off: FaceKit.a(FaceKit.l4, 0.3)
        }
        MediaGlyph {
            readonly property bool can: face.media ? face.media.canTogglePlaying === true : false
            x: Theme.px(236 - width / 2); y: Theme.px(m.ty - height / 2)
            name: face.playing ? "pause" : "play"; size: 18
            color: can ? FaceKit.l0 : FaceKit.seam
            TapHandler { enabled: parent.can; onTapped: face.media.togglePlaying() }
        }
        MediaGlyph {
            readonly property bool can: face.media ? face.media.canGoNext === true : false
            x: Theme.px(282 - width / 2); y: Theme.px(m.ty - height / 2)
            name: "next"; size: 15
            color: can ? FaceKit.muted : FaceKit.seam
            TapHandler { enabled: parent.can; onTapped: face.media.next() }
        }
        MediaGlyph {
            x: Theme.px(318 - width / 2); y: Theme.px(m.ty - height / 2)
            name: "more"; size: 15
            color: FaceKit.dim
            TapHandler { onTapped: Bus.openMedia() }
        }
    }
}
