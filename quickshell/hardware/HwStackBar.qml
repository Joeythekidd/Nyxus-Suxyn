import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// A tall segmented bar for the memory breakdown — used, cached, free —
// stacked so the whole of RAM is one honest picture rather than a single
// "used" number that hides the reclaimable cache.
Item {
    id: sbar
    property var segments: []
    implicitHeight: 14
    Layout.fillWidth: true
    Rectangle {
        anchors.fill: parent
        radius: 4
        color: Theme.soften(Theme.tokenAccentPrimary, 0.10)
    }
    Row {
        id: sbarRow
        anchors.fill: parent
        Repeater {
            model: sbar.segments
            Rectangle {
                required property var modelData
                height: sbarRow.height
                width: sbarRow.width * Math.max(0, Math.min(1, Number(modelData.frac) || 0))
                color: modelData.color
                Behavior on width {
                    NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutQuint }
                }
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        radius: 4
        color: Theme.shelfNone
        border.width: 1
        border.color: Theme.soften(win.iceHairline, 0.45)
    }
}
