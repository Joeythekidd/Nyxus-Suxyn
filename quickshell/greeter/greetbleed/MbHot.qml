// MbHot.qml - BLACK FROM THE GLASS kit: the HOT tag. Hot is never shown by colour: the reading's arc goes to full
// white and this small solid white tag with black letters stands next to its label.
import QtQuick

Rectangle {
    id: h
    property string text: qsTr("HOT")
    width: Math.ceil(hT.implicitWidth) + 10; height: 12; radius: 4; antialiasing: true
    color: Theme.mbW
    Text { id: hT; x: 5; height: 12; text: h.text; textFormat: Text.PlainText; color: Theme.mbK0
        font.family: Theme.fUi; font.pixelSize: Theme.typePx(7); font.weight: Font.DemiBold; font.letterSpacing: 0.14 * 7 * Theme.typeScale
        lineHeightMode: Text.FixedHeight; lineHeight: 12; verticalAlignment: Text.AlignVCenter; renderType: Theme.textCrisp }
}
