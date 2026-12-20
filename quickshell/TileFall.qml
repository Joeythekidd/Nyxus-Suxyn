pragma ComponentBehavior: Bound
// Nyxus Suxyn — the reflection under ONE bar tile (a launcher tile or the NYXUS Start button).
// [barrefl2-1206] Every tile on the bar carries this: the same Reflection.qml recipe, ONE constant gain
// (`gain`, the value the wordmark's fall always used) and ONE constant tint, so every fall is the same
// brightness. Content is a COPY of the tile (the IconChip plate + glyph or label) because a shader cannot draw
// inside Reflection's hidden capture.
import QtQuick

Reflection {
    id: f
    property color tone: rule.icon !== "" ? rule.tone : Qt.color(Theme.lookLayer[0])   // the chip top rule accent (same rule as IconChip)
    AppIconRule { id: rule; icon: f.icon }
    property real tileW: 40
    property real tileH: 40
    property string icon: ""            // launcher tile: the app's icon name, drawn by the Start rule (AppIconRule)
    property string glyphUrl: ""        // launcher tile with NO icon: the etch glyph
    property string name: ""            // the initial fallback
    property string label: ""           // Start button: the wordmark
    property real mark: -1              // Start button: the drawn mark, at this much light (StartMark.p); -1 = none
    property font labelFont
    property color labelColor: Theme.keepTextValue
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
        visible: !rule.ownPlate      // the nyxus-* art carries its own plate
        anchors.fill: parent
        radius: Math.round(f.tileH * Theme.chipRadiusK)
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.chipGroundTop }
            GradientStop { position: 1.0; color: Theme.chipGroundFoot }
        }
        border.width: 1
        border.color: Theme.chipRing
        Rectangle {   // the top bloom, as a plain vertical fade (a shader cannot draw inside the capture)
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
            height: parent.height * 0.6
            radius: parent.radius
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.chipBloom }
                GradientStop { position: 1.0; color: Theme.soften(Theme.chipBloom, 0) }
            }
        }
        Rectangle {   // the fine top highlight
            x: Math.round(f.tileW * Theme.chipArcInsetK); y: Math.round(f.tileH * Theme.chipArcYK)
            width: parent.width - 2 * x; height: Math.max(1, Math.round(f.tileH * Theme.chipArcWK))
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.chipArcA }
                GradientStop { position: 1.0; color: Theme.chipArcB }
            }
        }
    }
    Image {   // the app's art, as IconChip draws it (same size rule, same logo strength)
        visible: rule.src !== ""
        anchors.centerIn: parent
        readonly property real px: rule.ownPlate ? f.tileH : (f.tileH >= Theme.s10 ? Theme.s7 : Theme.s6)
        width: px; height: px
        source: rule.src
        opacity: rule.ownPlate ? 1 : Theme.aLogo
        layer.enabled: Theme.whiteIcons && !rule.ownPlate; layer.effect: IconWhiten {}
        sourceSize: Qt.size(Math.round(px * 2), Math.round(px * 2))
        fillMode: Image.PreserveAspectFit; smooth: true
        onStatusChanged: if (status === Image.Error) rule.dead = true
    }
    Text {   // the app's initial: icon named but the file is dead (as IconChip)
        visible: f.icon !== "" && rule.src === "" && f.glyphUrl === ""
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: f.name.charAt(0).toUpperCase()
        color: Qt.color(Theme.lookLayer[5])
        opacity: Theme.aLogo
        font.family: Theme.fUi; font.weight: Font.DemiBold
        font.pixelSize: f.tileH >= Theme.s10 ? Theme.tHead : Theme.tBody
        renderType: Theme.textCrisp
    }
    Image {
        visible: rule.src === "" && f.glyphUrl !== ""
        anchors.centerIn: parent
        width: Math.round(f.tileH * 0.62); height: width
        sourceSize: Qt.size(Math.round(width * 4), Math.round(width * 4))
        smooth: true; mipmap: true
        source: f.glyphUrl
    }
    StartMark { visible: f.mark >= 0; anchors.fill: parent; p: Math.max(0, f.mark) }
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
