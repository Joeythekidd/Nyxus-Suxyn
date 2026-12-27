// PhoneDigits.qml — phone-hub-1211: large numerals in the look that is on. Theme Master = MxDigits (lit warm type);
// BLACK FROM THE GLASS (Theme.mxBleed) = plain solid white on the same baseline, in the same box.
import QtQuick

Item {
    id: d
    property string text: ""
    property int pixelSize: 30
    property int lineHeight: pixelSize
    property bool glow: true
    baselineOffset: md.baselineOffset
    width: md.width; height: md.height
    implicitWidth: md.width; implicitHeight: md.height
    MxDigits { id: md; visible: !Theme.mxBleed; text: d.text; pixelSize: d.pixelSize; lineHeight: d.lineHeight; glow: d.glow }
    Text {
        visible: Theme.mxBleed
        y: md.baselineOffset - baselineOffset
        textFormat: Text.PlainText
        text: d.text
        color: Theme.mbW
        font.family: md.family; font.pixelSize: d.pixelSize; font.weight: md.weight
        renderType: Theme.textCrisp
    }
}
