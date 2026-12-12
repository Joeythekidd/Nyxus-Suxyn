// StoreChip — where a package comes from (Arch · extra, AUR, Flathub, Nyxus)
// or a short state (Installed, Restart, Out of date). A 6 px dot and a word,
// the SetChip grammar, in the source's own tone.
import ".."
import QtQuick

Item {
    id: chip
    property string text: ""
    property color tone: Theme.swaAccInk
    property bool strong: false
    implicitWidth: row.implicitWidth + 2 * Theme.s4
    implicitHeight: 20
    visible: chip.text.length > 0

    SmoothRect { property color swaInk: Theme.swaFill(chip.tone, chip.strong ? 0.26 : 0.12); SwaPool {}
        anchors.fill: parent
        radius: Theme.rFull
        color: Theme.mxBleed ? "transparent" : Theme.soften(chip.tone, chip.strong ? 0.26 : 0.12)
        border.width: Theme.hair
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(chip.tone, chip.strong ? 0.85 : 0.45)
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s3
        Rectangle {
            width: 6; height: 6; radius: 3
            anchors.verticalCenter: parent.verticalCenter
            color: chip.tone
        }
        Text {
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: chip.text
            color: Theme.swaText
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tCaption
            font.weight: Font.DemiBold
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
