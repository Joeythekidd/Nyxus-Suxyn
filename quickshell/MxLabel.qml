// MxLabel.qml - THEME MASTER kit: a label in tracked caps. `head` = a card's own name (t2, 11 px, wide tracking);
// otherwise a section label inside a card (t3, 10 px). Never boxed, never the light.
import QtQuick

MxT {
    id: l
    property bool head: false
    px: l.head ? 11 : 10
    tone: l.head ? 2 : 3
    font.weight: Font.DemiBold
    font.letterSpacing: l.head ? 2.4 : 2.0
    font.capitalization: Font.AllUppercase
    lineHeight: 16
}
