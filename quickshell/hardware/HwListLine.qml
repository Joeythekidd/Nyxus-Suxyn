import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// A selectable list row used by Devices, Drivers, Sensors and Search.
Item {
    required property var win
    id: ll
    property string icon: ""
    property string own: ""             // a device category's id: the mark then carries that kind's own colour (HwOwnMark)
    property string title: ""
    property string sub: ""
    property string value: ""
    property string badge: ""
    property bool head: false
    property bool folded: false
    property bool selected: false
    property bool warn: false
    property int indent: 0
    signal clicked(int mods)
    signal doubleClicked()
    signal menu()
    height: ll.head ? 30 : (ll.sub.length ? 40 : 28)
    HoverHandler { id: llHov }
    TapHandler { id: rfTap1; onTapped: ll.clicked(point.modifiers); onDoubleTapped: ll.doubleClicked() }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: ll.menu() }
    RoseFace {
        plain: true; asRow: true; on: ll.selected; pressed: rfTap1.pressed; hot: llHov.hovered; rowLit: ll.ListView.view && ll.ListView.view.activeFocus ? 0.5 : 0.28
        anchors.fill: parent
        anchors.topMargin: 1
        anchors.bottomMargin: 1
        radius: 5
        color: ll.selected ? FaceKit.instWashHot : (llHov.hovered ? FaceKit.instWash : "transparent")
        border.width: ll.selected && ll.ListView.view && ll.ListView.view.activeFocus ? 1 : 0
        border.color: win.iceFocus
    }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.s3 + ll.indent
        anchors.rightMargin: Theme.s4
        spacing: Theme.s3
        GlyphIcon {
            visible: ll.head
            size: 10
            name: ll.folded ? "chev" : "chevd"
            color: FaceKit.instDim
        }
        GlyphIcon {
            visible: ll.icon.length > 0 && ll.own.length === 0
            size: 14
            name: ll.icon.length ? ll.icon : "chip"
            color: ll.warn ? win.heat : (ll.head ? FaceKit.instAcc : FaceKit.instMuted)
        }
        HwOwnMark {
            visible: ll.icon.length > 0 && ll.own.length > 0
            size: 14
            name: ll.icon.length ? ll.icon : "chip"
            mark: ll.win.ownMark(ll.own)
            light: ll.win.ownLight(ll.own)
            wrong: ll.warn
            wrongColor: ll.win.heat
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: ll.title
                color: ll.head ? FaceKit.instDim : Theme.swaText
                font.family: ll.head ? Theme.fUi : Theme.fUi
                font.pixelSize: ll.head ? Theme.tCaption : Theme.tLabel
                font.weight: ll.head ? Theme.wStrong : Font.Normal
                font.letterSpacing: ll.head ? Theme.trackMicro : 0
                elide: Text.ElideRight
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: ll.sub.length > 0
                textFormat: Text.PlainText
                text: ll.sub
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                elide: Text.ElideRight
            }
        }
        Text {
            renderType: Theme.textCrisp
            visible: ll.badge.length > 0
            text: ll.badge
            color: win.heatGlow
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Theme.wStrong
        }
        Text {
            renderType: Theme.textCrisp
            visible: ll.value.length > 0
            text: ll.value
            color: ll.warn ? win.heatGlow : FaceKit.instMuted
            font.family: Theme.swaNum
            font.pixelSize: Theme.tCaption
            font.features: ({ "tnum": 1 })
        }
    }
}
