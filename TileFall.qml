pragma ComponentBehavior: Bound
// Nyxus Suxyn — the reflection under ONE bar tile (a launcher tile or the NYXUS Start button).
// [barrefl2-1206] Every tile on the bar carries this: the same Reflection.qml recipe, ONE constant gain
// (`gain`, the value the wordmark's fall always used) and ONE constant tint, so every fall is the same
// brightness. Content is a COPY of the tile (the IconChip plate + glyph or label) because a shader cannot draw
// inside Reflection's hidden capture.
import QtQuick

Reflection {
    id: f
    property color tone: Qt.color(Theme.lookLayer[0])   // the chip top rule accent (same rule as IconChip)
    property real tileW: 40
    property real tileH: 40
    property string glyphUrl: ""        // launcher tile: the etch glyph
    property string label: ""           // Start button: the wordmark
    property font labelFont
    property color labelColor: Theme.text
    property bool hot: false            // hover: same lift + scale the tile makes
    property real lift: hot ? 3 : 0
    property real grow: hot ? 1.08 : 1.0

    width: tileW
    height: tileH
    gain: 1.35
    transform: Scale {
        origin.x: f.tileW / 2
        origin.y: 0
        xScale: f.grow
        yScale: f.grow
    }
    // the IconChip plate, as plain nodes (Rectangle, not CutRectFine/shadow: a shader cannot draw inside the capture)
    Rectangle {
        anchors.fill: parent
        radius: Theme.rPlate
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.plateTop }
            GradientStop { position: 0.5; color: Theme.plateMid }
            GradientStop { position: 1.0; color: Theme.plateFoot }
        }
        border.width: 1
        border.color: Theme.plateEdge
        Rectangle {   // the fine top highlight
            x: Theme.s4; y: Theme.s1; width: parent.width - 2 * Theme.s4; height: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.soften(f.tone, 0) }
                GradientStop { position: 0.5; color: Theme.soften(f.tone, Theme.aFocus) }
                GradientStop { position: 1.0; color: Theme.soften(f.tone, 0) }
            }
        }
    }
    Image {
        visible: f.glyphUrl !== ""
        anchors.centerIn: parent
        width: Math.round(f.tileH * 0.62); height: width
        sourceSize: Qt.size(Math.round(width * 4), Math.round(width * 4))
        smooth: true; mipmap: true
        source: f.glyphUrl
    }
    Text {
        visible: f.label !== ""
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        anchors.centerIn: parent
        text: f.label
        font: f.labelFont
        color: f.labelColor
    }
}
