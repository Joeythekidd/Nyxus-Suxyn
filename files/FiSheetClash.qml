import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// name clash on copy / move: both sides, then Replace / Skip / Keep both
ColumnLayout {
    id: fiRoot
    required property var win
    visible: win.sheet === "clash"
    Layout.fillWidth: true
    spacing: Theme.s3
    Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        text: (win.sheetData.dir ? qsTr("A folder with this name is already in %1.") : qsTr("A file with this name is already in %1."))
              .arg(win.baseName(win.sheetData.dest || "") || "/")
              + " " + qsTr("Replace moves the old one to the Trash first, so nothing is lost.")
        color: Theme.textSoft
        font.family: Theme.fUi
        font.pixelSize: Theme.tBody
        renderType: Theme.textCrisp
    }
    Repeater {
        model: win.sheetData.c ? [[qsTr("Already there"), win.sheetData.c.old || {}, false],
                                  [win.sheetData.op === "move" ? qsTr("Moving in") : qsTr("Copying in"), win.sheetData.c["new"] || {}, !!win.sheetData.c.newer]] : []
        delegate: Item {
            id: cmpRow
            required property var modelData
            Layout.fillWidth: true
            implicitHeight: 44
            RoseFace {
                asWell: true; roseRadius: Theme.rPlate
                anchors.fill: parent
                radius: Theme.r2
                color: Theme.soften(Theme.void_, 0.35)
                border.width: Theme.hair
                border.color: Theme.soften(Theme.seamInk, Theme.aRule)
            }
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.s5
                anchors.rightMargin: Theme.s5
                spacing: Theme.s4
                SetGlyph { name: win.sheetData.dir ? "folder" : "file"; size: 16; color: Theme.textSoft }
                Text {
                    Layout.preferredWidth: 110
                    text: cmpRow.modelData[0]
                    color: Theme.textLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    renderType: Theme.textCrisp
                }
                Text {
                    Layout.fillWidth: true
                    text: (cmpRow.modelData[1].sizeText || "") + "   " + (cmpRow.modelData[1].mtimeText || "")
                    color: Theme.textValue
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tCaption
                    renderType: Theme.textCrisp
                }
                Text {
                    visible: cmpRow.modelData[2]
                    text: qsTr("newer")
                    color: Theme.accInk
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    font.weight: Font.DemiBold
                    renderType: Theme.textCrisp
                }
            }
        }
    }
    FiCheck {
        visible: (win.sheetData.n || 0) > 1
        label: qsTr("Do this for all %1 that already exist").arg(win.sheetData.n || 0)
        checked: !!win.sheetData.all
        onToggled: win.toggleClashAll()
    }
}
