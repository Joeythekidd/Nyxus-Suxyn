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
    implicitHeight: 25                  // 26 until the vitals stage grew (T-0103): fifteen rows give it 15 px
    readonly property bool roomy: cr.width >= 16 + crName.implicitWidth + crWords.advanceWidth + 22 + 3 * Theme.s3
    TextMetrics { id: crWords; font: crNeed.font; text: crNeed.words }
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
        // the kind's own mark, in its own colour with its light in the glass (T-0103; a kind with a fault keeps the
        // warning colour). 16 px in the 14 px mark's place: the row's text starts where it did, 2 px further right.
        HwOwnMark {
            size: 16
            name: cr.cat.icon || "chip"
            mark: cr.win.ownMark(cr.cat.id)
            light: cr.win.ownLight(cr.cat.id)
            wrong: cr.bad > 0
            wrongColor: cr.win.heat
        }
        Text {
            id: crName
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: cr.cat.label || ""
            color: Theme.swaText
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
        // the kind's name comes first: where the row has no room for the name and the words beside it ("System
        // devices" in the default window), the words step down to the warning sign and the number, and the name is whole
        GlyphIcon {
            visible: cr.bad > 0 && !cr.roomy
            size: 12
            name: "warn"
            color: cr.win.heatGlow
        }
        Text {
            id: crNeed
            renderType: Theme.textCrisp
            visible: cr.bad > 0
            readonly property string words: win.pl(cr.bad, qsTr("needs attention"), qsTr("need attention"))
            text: cr.roomy ? crNeed.words : String(cr.bad)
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
