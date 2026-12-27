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
    Rectangle { property color swaInk: Theme.swaFill(Theme.swaIcePrime, 0.10); SwaPool {}
        anchors.fill: parent
        radius: 4
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaIcePrime, 0.10)
    }
    Row {
        id: sbarRow
        anchors.fill: parent
        Repeater {
            model: sbar.segments
            Rectangle {
                id: part
                required property var modelData
                required property int index
                // ROSE: whole pixels, and the ends follow the rounded outline
                topLeftRadius: Theme.rose && part.index === 0 ? 4 : 0; bottomLeftRadius: topLeftRadius
                topRightRadius: Theme.rose && part.index === sbar.segments.length - 1 && part.x + part.width >= sbarRow.width - 2 ? 4 : 0; bottomRightRadius: topRightRadius
                height: sbarRow.height
                readonly property real want: sbarRow.width * Math.max(0, Math.min(1, Number(modelData.frac) || 0))
                width: Theme.rose ? Math.round(want) : want
                // T-0189: under the black glass a part runs from the meters' wine into its own colour, as every meter does
                readonly property color ink: part.modelData.color
                gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Theme.mxBleed ? Theme.meterWine : part.ink } GradientStop { position: 0.65; color: Theme.mxBleed ? Theme.soften(part.ink, 0.5) : part.ink } GradientStop { position: 1; color: part.ink } }
                Behavior on width {
                    NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutQuint }
                }
            }
        }
    }
    // T-0189: this one is only the outline of the older looks. Under the black glass its pool lay over the parts and hid them.
    Rectangle {
        visible: !Theme.mxBleed
        anchors.fill: parent
        radius: 4
        color: Theme.mxBleed ? "transparent" : Theme.swaShelfNone
        border.width: 1
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(win.iceHairline, 0.45)
    }
}
