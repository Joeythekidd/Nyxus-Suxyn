// PhoneLabel.qml — phone-hub-1211: a label in tracked caps (MxLabel's sizes), in the look that is on (PhoneT).
import QtQuick

PhoneT {
    id: l
    property bool head: false
    px: l.head ? 11 : 10
    tone: l.head ? 2 : 3
    font.weight: Theme.mxBleed ? Font.Medium : Font.DemiBold
    font.letterSpacing: l.head ? 2.4 : 2.0
    font.capitalization: Font.AllUppercase
    lineHeight: 16
}
