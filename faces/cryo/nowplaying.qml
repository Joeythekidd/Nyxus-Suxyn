// CRYO BANK · Now Playing (widget themes, 2026-11-20). Designed in the
// family's language (the mockup has no Now Playing study): the cover sits
// in a glass well, and the track's progress is a capsule of fluid lying on
// its side that fills as the song plays, bubbling while it plays and still
// when it is paused. Tap the capsule to seek (only where the player can).
// Coordinates are layer space (348 wide) in `m` at -6,-6.
//
// Host: the Now Playing chip — media (MediaSource), posSec, lenSec,
// hasTimeline, frac, fmt(), artSource, motionOn. Same controls as the
// classic chip: previous / play-pause / next / more (→ Bus.openMedia()),
// each dimmed when the player says it cannot do the thing.
import QtQuick
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 170

    readonly property var media: host ? host.media : null
    readonly property bool motion: host ? host.motionOn === true : false
    readonly property bool playing: media ? media.playing === true : false
    readonly property bool hasTimeline: host ? host.hasTimeline === true : false
    readonly property string art: host && host.artSource ? host.artSource : ""

    FaceAmbient { id: amb; active: face.motion }

    FaceSlab { r: 12 }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        // a faint frost over the pane, like the note
        Rectangle {
            x: 7; y: 7; width: 334; height: face.height - 2
            radius: 11
            gradient: Gradient {
                GradientStop { position: 0; color: FaceKit.a(FaceKit.l5, 0.06) }
                GradientStop { position: 1; color: FaceKit.a(FaceKit.l5, 0.01) }
            }
        }

        // ── the glass well ──────────────────────────────────────────
        Rectangle {
            x: 22; y: 22; width: 64; height: 64; radius: 12
            color: FaceKit.a(FaceKit.void_, 0.6)
        }
        Item {
            x: 26; y: 26; width: 56; height: 56
            clip: true
            Image {
                id: cover
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                source: face.art
                visible: status === Image.Ready
                asynchronous: true
            }
        }
        MediaGlyph {
            x: Theme.px(54 - width / 2); y: Theme.px(54 - height / 2)
            visible: cover.status !== Image.Ready
            name: "note"; size: 22
            color: FaceKit.a(FaceKit.l5, 0.7)
        }
        Rectangle {
            x: 22; y: 22; width: 64; height: 64; radius: 12
            color: "transparent"; border.width: 1; border.color: FaceKit.a(FaceKit.l5, 0.45)
            antialiasing: true
        }
        Rectangle {
            x: 28; y: 32; width: Theme.px(2.5); height: 44; radius: 1
            gradient: Gradient {
                GradientStop { position: 0; color: FaceKit.a(FaceKit.white, 0.28) }
                GradientStop { position: 1; color: FaceKit.a(FaceKit.white, 0.02) }
            }
        }

        // ── the track ───────────────────────────────────────────────
        FaceLabel {
            bx: 100; by: 36; maxW: 226
            text: face.media && face.media.sourceLabel && face.media.sourceLabel.length > 0
                  ? face.media.sourceLabel.toUpperCase() : qsTr("NOW PLAYING")
            fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 2
        }
        FaceLabel {
            bx: 100; by: 58; maxW: 226
            text: face.media && face.media.displayTitle && face.media.displayTitle.length > 0
                  ? face.media.displayTitle : qsTr("Nothing playing")
            px: 13; w: 600; color: FaceKit.text
        }
        FaceLabel {
            visible: text.length > 0
            bx: 100; by: 76; maxW: 226
            text: face.media && face.media.displaySubtitle ? face.media.displaySubtitle : ""
            px: 10; color: FaceKit.muted
        }

        // ── the progress capsule ────────────────────────────────────
        Item {
            visible: face.hasTimeline
            FaceFluid {
                id: capsule
                x: 22; y: 98; width: 304; height: 18
                horizontal: true; radius: 9; seed: 6
                t: amb.t
                level: face.host ? face.host.frac : 0
                bubbles: face.playing ? 5 : 0
                TapHandler {
                    enabled: face.media && face.media.canSeek === true
                    onTapped: function (pt) { face.media.seekFraction(Math.max(0, Math.min(1, pt.position.x / capsule.width))); }
                }
            }
            Repeater {
                model: [0.25, 0.5, 0.75]
                Rectangle {
                    required property var modelData
                    x: 22 + modelData * 304; y: 98; width: 1; height: 4
                    color: FaceKit.a(FaceKit.l6, 0.35)
                }
            }
            FaceLabel {
                bx: 22; by: 130
                text: face.host ? face.host.fmt(face.host.posSec) : ""
                fam: "num"; px: 9; color: FaceKit.dim
            }
            FaceLabel {
                bx: 326; by: 130; align: "right"
                text: face.host ? face.host.fmt(face.host.lenSec) : ""
                fam: "num"; px: 9; color: FaceKit.dim
            }
        }

        // ── transport ───────────────────────────────────────────────
        Row {
            id: transport
            x: Theme.px(174 - width / 2); y: Theme.px(156 - height / 2)
            spacing: 22
            MediaGlyph {
                anchors.verticalCenter: parent.verticalCenter
                name: "prev"; size: Theme.tHead
                color: face.media && face.media.canGoPrevious ? FaceKit.muted : FaceKit.seam
                TapHandler {
                    enabled: face.media && face.media.canGoPrevious === true
                    onTapped: face.media.previous()
                }
            }
            Item {
                anchors.verticalCenter: parent.verticalCenter
                width: 34; height: 34
                // the play button is a small glass bubble of its own
                Rectangle {
                    anchors.fill: parent; radius: 17
                    color: FaceKit.a(FaceKit.l5, face.playing ? 0.14 : 0.06)
                    border.width: 1
                    border.color: FaceKit.a(FaceKit.l5, face.media && face.media.canTogglePlaying ? 0.55 : 0.2)
                    antialiasing: true
                }
                MediaGlyph {
                    anchors.centerIn: parent
                    name: face.playing ? "pause" : "play"; size: Theme.tTitle
                    color: face.media && face.media.canTogglePlaying ? FaceKit.l6 : FaceKit.seam
                }
                TapHandler {
                    enabled: face.media && face.media.canTogglePlaying === true
                    onTapped: face.media.togglePlaying()
                }
            }
            MediaGlyph {
                anchors.verticalCenter: parent.verticalCenter
                name: "next"; size: Theme.tHead
                color: face.media && face.media.canGoNext ? FaceKit.muted : FaceKit.seam
                TapHandler {
                    enabled: face.media && face.media.canGoNext === true
                    onTapped: face.media.next()
                }
            }
        }
        MediaGlyph {
            x: 326 - width; y: Theme.px(156 - height / 2)
            name: "more"; size: Theme.tHead
            color: FaceKit.dim
            TapHandler { onTapped: Bus.openMedia() }
        }
    }
}
