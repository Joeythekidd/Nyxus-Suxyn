pragma ComponentBehavior: Bound
// Preview only — August 13 magma.frag (molten crust/melt). Not wired to
// the bar until the owner signs off.
import QtQuick
import QtQuick.Layouts

AppWindow {
    id: win
    titleText: qsTr("Magma")
    subtitleText: qsTr("August 13 — molten rock, not orange fluid")
    implicitWidth: 1100
    implicitHeight: 640

    open: Bus.magmaPreviewOpen
    onDismissed: Bus.magmaPreviewOpen = false

    ColumnLayout {
        spacing: Theme.s4
        width: parent.width

        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: qsTr("Bar-height strip (how it would sit on the Line)")
            color: Theme.textMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
        }

        MagmaSlab {
            Layout.fillWidth: true
            Layout.preferredHeight: 48
            barScale: true
        }

        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: qsTr("Full slab — crust, melt rivers, heat shimmer")
            color: Theme.textMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
        }

        MagmaSlab {
            Layout.fillWidth: true
            Layout.preferredHeight: 420
            barScale: false
        }
    }
}
