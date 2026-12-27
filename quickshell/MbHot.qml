// MbHot.qml - BLACK FROM THE GLASS kit: the HOT tag. Hot is never shown by colour: the reading's arc goes to full
// white and this small solid white tag with black letters stands next to its label.
import QtQuick

Rectangle {
    id: h
    property string text: qsTr("HOT")
    width: Math.ceil(hT.implicitWidth) + 10; height: 12; radius: 4; antialiasing: true
    // two-tone-1212: `tint` is the state's colour (hot by default; a failing state passes Theme.lmBad). Under the two-tone
    // look the tag is white words on glass that blends from white into the tint, rimmed in the tint: never a solid block.
    property color tint: Theme.lmHot
    readonly property bool two: Theme.lmTwoTone
    color: h.two ? "transparent" : h.tint      // light-meaning-1212: hot has its own colour (white when the meaning switch is off)
    border.width: h.two ? 1 : 0; border.color: Theme.soften(h.tint, 0.95)
    Rectangle { visible: h.two; anchors.fill: parent; anchors.margins: 1; radius: h.radius - 1; antialiasing: true
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Theme.mbA(Theme.lmTagFrom) }
            GradientStop { position: 1; color: Theme.soften(h.tint, Theme.lmTagTo) } } }
    Text { id: hT; x: 5; height: 12; text: h.text; textFormat: Text.PlainText; color: h.two ? Theme.mbW : Theme.mbK0
        font.family: Theme.fUi; font.pixelSize: Theme.typePx(7); font.weight: Font.DemiBold; font.letterSpacing: 0.14 * 7 * Theme.typeScale
        lineHeightMode: Text.FixedHeight; lineHeight: 12; verticalAlignment: Text.AlignVCenter; renderType: Theme.textCrisp }
}
