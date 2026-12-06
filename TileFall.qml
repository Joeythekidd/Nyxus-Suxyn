pragma ComponentBehavior: Bound
// Nyxus Suxyn — the reflection under ONE bar tile (a launcher tile or the NYXUS Start button).
// [barrefl2-1206] Every tile on the bar carries this: the same Reflection.qml recipe, ONE constant gain
// (`gain`, the value the wordmark's fall always used) and ONE constant tint, so every fall is the same
// brightness. Content is a COPY of the tile (glass body + glyph or label) because a shader cannot draw
// inside Reflection's hidden capture.
import QtQuick

Reflection {
    id: f
    property real tileW: 40
    property real tileH: 40
    property int tileRad: 11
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
    Rectangle {
        anchors.fill: parent
        radius: f.tileRad
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.soften(Theme.tealGlow, 0.40) }
            GradientStop { position: 0.55; color: Theme.soften(Theme.text, 0.10) }
            GradientStop { position: 1.0; color: Theme.soften(Theme.copper, 0.45) }
        }
        border.width: 1
        border.color: Theme.soften(Theme.tealGlow, 0.70)
    }
    Image {
        visible: f.glyphUrl !== ""
        anchors.centerIn: parent
        width: 26; height: 26
        sourceSize: Qt.size(104, 104)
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
