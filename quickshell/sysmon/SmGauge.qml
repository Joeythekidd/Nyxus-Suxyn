import ".."
import QtQuick
import QtQuick.Layouts

// ONE READING AGAINST ITS LIMIT, as a row (T-0218; the Overview's heat and alert cards, a page's sensors and fans): what
// it is, how full (the system's meter, wine into copper), a mark where its limit stands, and the figure. At the limit
// the meter ends in the danger colour and so does the figure.
RowLayout {
    id: gg
    required property var win
    property string name: ""
    property int nameW: 64
    property string detail: ""      // which one of them, quieter, after the name ("k10temp · Tctl")
    property int detailW: 132
    property real value: 0          // 0..1 of the meter
    property real limit: -1         // 0..1, where the limit stands; below 0: none
    property string reading: ""
    property int readW: 40
    property string aside: ""       // a second, quieter figure (the limit itself)
    property int level: 0
    Layout.fillWidth: true
    Layout.preferredHeight: Theme.typePx(16)
    spacing: Theme.s4
    Text {
        Layout.preferredWidth: Theme.typePx(gg.nameW); Layout.maximumWidth: Theme.typePx(gg.nameW)
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        text: gg.name
        color: gg.detail.length ? Theme.swaText : FaceKit.instMuted
        font.family: Theme.fUi; font.pixelSize: Theme.tCaption
        elide: Text.ElideRight
    }
    Text {
        visible: gg.detail.length > 0
        Layout.preferredWidth: gg.detailW; Layout.maximumWidth: gg.detailW
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        text: gg.detail
        color: FaceKit.instDim
        font.family: Theme.fUi; font.pixelSize: Theme.tCaption
        elide: Text.ElideRight
    }
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: 10
        MbBar {
            visible: Theme.mxBleed
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 6
            trackH: 4; meter: true
            value: Math.max(0, Math.min(1, gg.value)); full: gg.level === 2
        }
        Rectangle {
            visible: !Theme.mxBleed
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 4; radius: 2
            color: Theme.swaMatteTrackOff
            Rectangle { width: parent.width * Math.max(0, Math.min(1, gg.value)); height: parent.height; radius: 2; color: gg.level === 2 ? gg.win.cHot : gg.win.cTeal }
        }
        Rectangle {
            visible: gg.limit >= 0 && gg.limit <= 1
            x: Math.round((parent.width - 1) * gg.limit); width: 1; height: parent.height
            color: Theme.highContrast ? Theme.mbW : Theme.soften(Theme.swaText, 0.5)
        }
    }
    Text {
        Layout.preferredWidth: Theme.typePx(gg.readW)
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        text: gg.reading
        color: gg.level === 2 ? gg.win.cHot : gg.level === 1 ? Theme.lmHot : Theme.swaText
        font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
        font.pixelSize: Theme.tCaption
        horizontalAlignment: Text.AlignRight
    }
    Text {
        visible: gg.aside.length > 0
        Layout.preferredWidth: Theme.typePx(36)
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        text: gg.aside
        color: FaceKit.instDim
        font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
        font.pixelSize: Theme.tCaption
    }
}
