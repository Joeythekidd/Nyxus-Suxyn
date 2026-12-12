import QtQuick
import Quickshell

// SurfaceKeeper (Q-010f): keeps a single, always-mapped PanelWindow on screen across a screen unplug.
//
// WHY. When the output a layer surface sits on goes away, the compositor CLOSES that surface. Quickshell
// answers by hiding the window: `visible` reads false and the window emits `closed()`. Nothing asks for it
// again, because the window's own `visible` binding has not changed (it is still `!Prefs.arcadeMode`, or
// "there are cards to show"). A per-screen window in a `Variants` is fine (its delegate goes with its
// screen and a new one comes with the next), but a lone window (the widget column, the Start menu, the
// flyout, the pull-down edge, the Alt+Tab key catcher) stayed gone for the rest of the session. The widget
// column also froze: its clock and every card poll run only while that window is visible, so the columns
// on the other screens kept their last minute for good (Q-010d Gate 2, 2026-12-05).
//
// HOW. Put one inside the window and read `gen` in its `visible` binding:
//     SurfaceKeeper { id: keep; window: root }
//     visible: keep.gen >= 0 && <what it already said>
// `gen` is always >= 0, so the binding means exactly what it meant before. When the window is closed under
// it, the keeper waits a moment (the unplug is still settling: Quickshell.screens and the window's screen
// binding update first) and bumps `gen`. The binding runs again and writes its value, so a window that is
// wanted is shown again, on the screen its `screen` binding names NOW (or where the compositor puts it).
// With no screen at all (every output gone) it waits for the next one. A window that is not wanted stays
// hidden: the binding writes false. It never fights a deliberate hide (setting visible to false does not
// emit closed()), and does nothing at all until a surface is actually closed.
QtObject {
    id: keep

    required property var window
    property int gen: 0
    // a close arrived while no screen existed: try again as soon as one does
    property bool waiting: false

    function again() {
        if (Quickshell.screens.length === 0) { keep.waiting = true; return; }
        keep.waiting = false;
        keep.gen = keep.gen + 1;
    }

    readonly property Timer settle: Timer {
        interval: 350
        onTriggered: keep.again()
    }
    readonly property Connections onClose: Connections {
        target: keep.window
        function onClosed() { keep.settle.restart(); }
    }
    readonly property Connections onScreens: Connections {
        target: Quickshell
        function onScreensChanged() { if (keep.waiting) keep.settle.restart(); }
    }
}
