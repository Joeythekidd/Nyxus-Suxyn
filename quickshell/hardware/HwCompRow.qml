import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// A category of the device catalogue (Overview › Components).
Item {
    required property var win
    id: cr
    property var cat: ({})
    readonly property int n: win.catCount(cr.cat.id, false)
    readonly property int bad: win.catCount(cr.cat.id, true)
    Layout.fillWidth: true
    implicitHeight: 26
    visible: cr.n > 0
    HoverHandler { id: crHov; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: rfTap1; onTapped: win.showDevices(cr.cat.id) }
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: Menu.openAtPointer([
            { label: qsTr("Show %1").arg(cr.cat.label), icon: "box", action: function () { win.showDevices(cr.cat.id); } },
            { label: qsTr("Copy this list"), icon: "clip", action: function () {
                var t = [cr.cat.label + " (" + cr.n + ")"];
                for (var i = 0; i < win.devs.length; i++) if (win.devs[i].cat === cr.cat.id) t.push("  " + win.devs[i].name + (win.devs[i].driver ? "  [" + win.devs[i].driver + "]" : ""));
                win.copyText(t.join("\n"));
            } }
        ], null, cr.cat.label, 0, 0)
    }
    RoseFace {
        plain: true; asRow: true; pressed: rfTap1.pressed; hot: crHov.hovered
        anchors.fill: parent
        anchors.leftMargin: -Theme.s2
        anchors.rightMargin: -Theme.s2
        radius: 4
        color: crHov.hovered ? FaceKit.instWash : "transparent"
    }
    RowLayout {
        anchors.fill: parent
        spacing: Theme.s3
        GlyphIcon {
            size: 14
            name: cr.cat.icon || "chip"
            color: cr.bad > 0 ? win.heat : FaceKit.instAcc
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: cr.cat.label || ""
            color: Theme.swaText
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
        Text {
            renderType: Theme.textCrisp
            visible: cr.bad > 0
            text: win.pl(cr.bad, qsTr("needs attention"), qsTr("need attention"))
            color: win.heatGlow
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
        }
        Text {
            renderType: Theme.textCrisp
            Layout.minimumWidth: 22
            horizontalAlignment: Text.AlignRight
            text: String(cr.n)
            color: FaceKit.instMuted
            font.family: Theme.swaNum
            font.pixelSize: Theme.tCaption
            font.features: ({ "tnum": 1 })
        }
    }
}
