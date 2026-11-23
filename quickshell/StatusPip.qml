pragma ComponentBehavior: Bound
// Tracking / alert pip. Cyan = live. Amber = waiting or failed. Magma = armed.
import QtQuick

Rectangle {
    id: pip

    property string kind: "ice"   // ice | amber | magma | off
    property bool pulse: false
    // PERF 2026-11-19 · hidden-window gate. An Item's `visible` stays true
    // inside a window that is closed (unmapped), so an animation keyed on
    // `visible` alone kept ticking for a surface nobody could see. True only
    // while this item AND its window are actually on screen.
    readonly property bool _shown: pip.visible && pip.Window.window !== null
                                   && pip.Window.window.visible

    width: 7
    height: 7
    radius: 3.5
    visible: pip.kind !== "off"
    color: pip.kind === "magma" ? Theme.paintLayers.magma[5]
         : pip.kind === "amber" ? Theme.goldGlow
         : Theme.tokenAccentInteractive
    opacity: pip.pulse ? 0.45 : 1.0

    SequentialAnimation on opacity {
        running: pip.pulse && pip._shown
        loops: Animation.Infinite
        NumberAnimation { to: 1.0; duration: Theme.durRise; easing.type: Easing.OutQuint }
        NumberAnimation { to: 0.35; duration: Theme.durSettle; easing.type: Easing.OutQuint }
    }
}
