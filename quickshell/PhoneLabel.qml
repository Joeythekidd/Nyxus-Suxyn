// PhoneLabel.qml — phone-hub-1211: a label in tracked caps (MxLabel's sizes), in the look that is on (PhoneT).
import QtQuick

PhoneT {
    id: l
    property bool head: false
    property bool ruled: false                   // T-0218: the Board's line runs on after the words, out to the label's own right edge
    px: l.head ? 11 : 10
    tone: l.head ? 2 : 3
    font.weight: Theme.mxBleed ? Font.Medium : Font.DemiBold
    font.letterSpacing: l.head ? 2.4 : 2.0
    font.capitalization: Font.AllUppercase
    lineHeight: 16
    BoardRule { visible: l.ruled; x: Math.min(l.width, l.implicitWidth); width: Math.max(0, l.width - x); height: l.height }
}
