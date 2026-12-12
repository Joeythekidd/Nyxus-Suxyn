pragma ComponentBehavior: Bound
// HueWash.qml - THE APP-TILE TINT, extracted and made reusable (polish-1207 D; the owner 12-07 ~05:10, pointing at
// his own bar: "see how the app icons look there, like slightly tinted or something ... I like that ... we might
// be able to use something like that throughout the system").
//
// SOURCE: MatteTile.qml's plate art, lines 54 and 59 — the two things that make that tile look tinted rather
// than painted:
//   bloom  radialGradient cx .5 cy .16 r .7, hue @ Theme.matteBloomA (.30) -> hue @ 0     a pool of the hue at the TOP
//   edge   2 px rounded stroke, hue @ Theme.matteEdgeA (.22)                              the hue as a rim, not a fill
// Both sit on the untouched near-black ground, so the hue reads as LIGHT INSIDE THE MATERIAL. That is the whole
// trick, and it is also the owner's own glass rule ("tones that read as light from inside the glass").
//
// THIS IS NOT THE "CARD TINT WASH" HE DELETED at 12-07 1:30 AM. That was a flat tint laid OVER a card. This is a
// bloom that falls off from the top edge and a rim — the surface is still the same near-black material, lit.
//
// SCALE MATTERS. An icon is 40 px, a window is 1200. The same alpha over 900x the area reads as a coloured
// window, not a tinted one, so `strength` defaults well below the tile's .30 and the pool is held to the top
// `bloomH` instead of r .7 of the whole surface. Defaults are tuned for a window header; a small control passes
// `tile: true` to get the tile's own numbers back.
//
// Put it as a child of the surface, anchors.fill, ABOVE the material and BELOW the content. Nothing animates.
import QtQuick

Item {
    id: hw
    property color hue: Theme.accentIce
    property real radius: Theme.r2
    property bool tile: false                  // the tile's own values (a small control), rather than the surface ones
    property real strength: hw.tile ? Theme.matteBloomA : 0.17
    property real edgeA: hw.tile ? Theme.matteEdgeA : 0.14
    property real bloomH: hw.tile ? hw.height : Math.min(hw.height, 180)
    property bool edge: true

    // the pool of hue at the top edge, falling off to nothing — the tile's `#bloom`, held to the header band.
    // The top corners are rounded to the surface's own radius rather than clipped: `clip` is rectangular, so it
    // would square the bloom off against the glass's rounded corners and show two bright notches.
    Rectangle {
        width: parent.width
        height: hw.bloomH
        topLeftRadius: hw.radius
        topRightRadius: hw.radius
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(hw.hue.r, hw.hue.g, hw.hue.b, hw.strength) }
            GradientStop { position: 0.45; color: Qt.rgba(hw.hue.r, hw.hue.g, hw.hue.b, hw.strength * 0.34) }
            GradientStop { position: 1.0; color: Qt.rgba(hw.hue.r, hw.hue.g, hw.hue.b, 0) }
        }
    }
    // the hue as a rim — the tile's 2 px edge. Analytic, so it holds one weight around the corners.
    SmoothRect {
        visible: hw.edge
        anchors.fill: parent
        radius: hw.radius
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(hw.hue.r, hw.hue.g, hw.hue.b, hw.edgeA)
    }
}
