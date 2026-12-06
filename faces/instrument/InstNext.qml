import QtQuick
import "../.."

// InstNext — the one-line "next" footer of a widget chip: a 1-device-pixel
// divider, a hinted icon, a caption, a bold title and a right-hand mono value.
// Mockup .next. Clips nothing and animates nothing.
Item {
    id: nx
    property string icon: "cal"
    property string caption: ""
    property string title: ""
    property string value: ""
    implicitHeight: Theme.up4(16 + Theme.s5)

    Rectangle {
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Theme.hair
        color: FaceKit.instLineSoft
    }
    Row {
        anchors { left: parent.left; bottom: parent.bottom }
        height: 16
        spacing: Theme.s4
        NyxIcon { name: nx.icon; size: 16; color: FaceKit.instAcc; anchors.verticalCenter: parent.verticalCenter }
        Text {
            textFormat: Text.PlainText   // calendar r2 HF1: event text is never markup
            renderType: Theme.textCrisp
            visible: nx.caption !== ""
            textFormat: Text.PlainText
            text: nx.caption
            anchors.verticalCenter: parent.verticalCenter
            font.family: FaceKit.fNum; font.pixelSize: Theme.typePx(12); color: FaceKit.instMuted
        }
        Text {
            textFormat: Text.PlainText   // calendar r2 HF1: event text is never markup
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: nx.title
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, nx.width - 16 - nx.caption.length * 8 - valueText.implicitWidth - 24)
            elide: Text.ElideRight
            font.family: FaceKit.fNum; font.pixelSize: Theme.typePx(12); font.weight: Font.DemiBold
            color: FaceKit.text
        }
    }
    Text {
        textFormat: Text.PlainText   // calendar r2 HF1: event text is never markup
        renderType: Theme.textCrisp
        id: valueText
        anchors { right: parent.right; bottom: parent.bottom }
        height: 16
        verticalAlignment: Text.AlignVCenter
        text: nx.value
        font.family: FaceKit.fNum; font.pixelSize: Theme.typePx(12); color: FaceKit.instMuted
    }
}
