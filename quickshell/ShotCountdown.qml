pragma ComponentBehavior: Bound
// Nyxus Suxyn — the countdown a delayed capture shows, in the middle of the screen, above everything. Click it
// (or `qs ipc call screenshot cancel`) to abandon the shot. The hub hides this window a beat before grim runs,
// so it is never in the picture. The face is ShotCountdownCard.
import Quickshell
import Quickshell.Wayland
import QtQuick

PanelWindow {
    id: cd

    property bool shown: false
    property int seconds: 0
    property int total: 3
    property string label: ""
    signal cancelled()

    visible: cd.shown
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nyxus-screenshot-countdown"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    implicitWidth: card.implicitWidth
    implicitHeight: card.implicitHeight

    ShotCountdownCard {
        id: card
        anchors.fill: parent
        seconds: cd.seconds
        total: cd.total
        label: cd.label
        onCancelled: cd.cancelled()
    }
}
