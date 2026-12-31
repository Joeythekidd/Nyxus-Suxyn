// Nyxus Suxyn — PULL-GLANCE: the live top drop-down.
// The edge and the sheet. The one live host that feeds the sheet is DropHost.qml;
// the sheet's two pages are DropGlance.qml (the band on page 1 is DropBand.qml).
//
// T-0248 (owner's design of 2026-12-26): the pull opens on a GLANCE of the day —
// time and what comes next, the sky now and in the next hours, the machine with
// its small live lines, what runs now (song with its controls, scripts, copies,
// downloads, updates, battery), then notices, clipboard and recent files. The
// SCRIPT EDITOR of 2026-11-30 is page 2, one click (or Ctrl+2) away; the chosen
// page is remembered. A click on a reading opens its app. It holds NO toggles:
// the side flyout keeps every control and Start keeps every launch.
//
// The open/close machinery is the proven one (PullDown's, fog-bar work): a 2 px
// edge strip centred on the lit grip, hold-to-open, move-away-to-close, Escape,
// a focus grab, and the full-screen guard. The sheet stays open while a field has
// the caret, a script runs, or the owner pinned it (DropGlance.keepOpen / .pinned),
// so a move of the pointer never costs work.
//
// OPENS:  pointer held on the top edge · a click on the grip · `qs ipc call
//         nyxus pulldown` (Super+N). CLOSES: Escape · a click outside (unless
//         pinned) · pointer away 0.6 s (unless typing/running/pinned) ·
//         flyout/Start/Task View/power opening · a window going full screen.
//         COST AT REST: one 2 px strip, no timers, no polls; the sheet is not
//         built until the first pull and nothing refreshes while it is shut
//         (DropHost reads only when `open` turns true; tests/test_t0248_top_drop.py).
//         The sheet is told the screen's room (maxW / maxH) and never outgrows it.
//
// DATA: see DropHost.qml — every source is one the shell already has.
//
// © 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick

Scope {
    id: pd

    // P1-T5: the desktop's screen (the first that is not the TV), not whichever output enumerates first
    readonly property var screen: Prefs.deskScreen
    readonly property bool open: Bus.pullDownOpen
    // T-0045 (PRP-0077): the open sheet says how far down it reaches and on which screen, so a hero card
    // (Toasts) can start below it. The sheet itself never closes for a card: what is being typed in it stays.
    property var _sheet: body.item      // held as a var: the loader's item has no static type to read sheetH from
    Binding { target: Bus; property: "pullDownSheetH"; value: pd.open ? (pd._sheet ? pd._sheet.sheetH : 320) : 0 }
    Binding { target: Bus; property: "pullDownScreen"; value: pd.screen ? String(pd.screen.name || "") : "" }

    function _fullscreenNow() {
        var mon = pd.screen ? Hyprland.monitorFor(pd.screen) : null;
        var ws = mon ? mon.activeWorkspace : null;
        return !!(ws && ws.hasFullscreen === true);
    }
    readonly property bool fullscreen: pd._fullscreenNow()
    onFullscreenChanged: if (pd.fullscreen) Bus.pullDownOpen = false

    readonly property bool edgeWanted: SettingsStore.boolValue("pulldown_edge", true)
    readonly property bool onTv: Prefs.isTvScreen(pd.screen)
    readonly property bool armed: pd.edgeWanted && !pd.fullscreen && !pd.onTv && !Prefs.arcadeMode

    readonly property int holdMs: 200
    readonly property int awayMs: 600
    readonly property int gripW: 64
    readonly property int stripW: Math.max(pd.gripW + 32, 96)
    readonly property alias edgeWindow: edge
    readonly property alias sheetWindow: win

    property bool _built: false
    onOpenChanged: {
        if (pd.open) pd._built = true;          // the host refreshes itself when `open` turns true (DropHost.qml)
        pd._entered = false;
    }
    property bool _entered: false

    property real t: pd.open ? 1 : 0
    Behavior on t {
        enabled: !Prefs.reducedMotion
        // one-surface-1212: the sheet keeps its own slide out of the top edge; only the timing joins the shared open
        // motion (down on the rise curve, back up quicker on the sink curve), as the menus and the big panels do
        NumberAnimation { duration: Theme.openMs(pd.open, true); easing.type: Easing.BezierSpline; easing.bezierCurve: pd.open ? Theme.curveRise : Theme.curveSink }
    }

    Connections {
        target: Bus
        function onFlyoutOpenChanged()   { if (Bus.flyoutOpen)   Bus.pullDownOpen = false; }
        function onLauncherOpenChanged() { if (Bus.launcherOpen) Bus.pullDownOpen = false; }
        function onTaskViewOpenChanged() { if (Bus.taskViewOpen) Bus.pullDownOpen = false; }
        function onPowerOpenChanged()    { if (Bus.powerOpen)    Bus.pullDownOpen = false; }
    }

    // ══ the live host: everything DropGlance draws and does (DropHost.qml), read from the shell's own
    //    singletons and refreshed only while the sheet is open ══
    DropHost { id: glanceHost; open: pd.open }

    // ══ the edge: a 2 px strip tightly centred over the grip ═════════════
    PanelWindow {
        id: edge
        screen: pd.screen
        anchors { top: true }
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "nyxus-pulldown-edge"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        mask: Region { item: (edge.visible && pd.armed && !pd.open) ? strip : null }
        // Q-010f: mapped again after an unplug closes it (see SurfaceKeeper.qml)
        SurfaceKeeper { id: edgeKeep; window: edge }
        visible: edgeKeep.gen >= 0 && pd.armed && !pd.open && pd.t < 0.001
        implicitWidth: pd.stripW
        implicitHeight: 8

        Item {
            id: strip
            x: Math.round((parent.width - width) / 2)
            width: pd.stripW
            height: 2
            HoverHandler { id: edgeHover }
            TapHandler { id: edgeTap; onTapped: Bus.togglePullDown() }
        }
        readonly property bool hot: pd.armed && edgeHover.hovered && !pd.open
        onHotChanged: edge.hot ? holdTimer.restart() : holdTimer.stop()
        Timer { id: holdTimer; interval: pd.holdMs; onTriggered: if (edge.hot) Bus.togglePullDown() }
        Rectangle {
            x: Math.round((parent.width - pd.gripW) / 2)
            y: 3
            width: pd.gripW; height: 2; radius: 1
            color: edgeTap.pressed ? Theme.swLight : (edgeHover.hovered ? Theme.swWeave : Theme.swSoft(Theme.seamInk, 0.72))     // copper accent (aud-J1): hover / press; rest stays the seam
            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
        }
    }

    // ══ the sheet ════════════════════════════════════════════════════════
    PanelWindow {
        id: win
        screen: pd.screen
        anchors { top: true }
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "nyxus-pulldown"
        WlrLayershell.keyboardFocus: pd.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        mask: Region { item: pd.open ? catcher : null }
        // Phase 10: the grab steps aside while a right-click menu is up (the menu is its own surface, so a click
        // on one of its rows used to clear the grab and fold the sheet away before Pin / Delete could be seen).
        HyprlandFocusGrab { windows: [win]; active: pd.open && !Menu.open
            onCleared: if (!(body.item && body.item.pinned) && !Menu.open) Bus.pullDownOpen = false }
        visible: pd.open || pd.t > 0.001
        implicitWidth: (body.item ? body.item.sheetW : 1258) + Theme.bloomPad * 2
        implicitHeight: (body.item ? body.item.sheetH : 320) + Theme.bloomPad

        Shortcut { sequence: "Escape"; enabled: pd.open && !Menu.open; onActivated: Bus.pullDownOpen = false }

        readonly property bool away: pd.open && pd._entered && !sheetHover.hovered && !holding.active
                                     && !(body.item && body.item.keepOpen) && !Menu.open
        onAwayChanged: win.away ? awayTimer.restart() : awayTimer.stop()
        Timer { id: awayTimer; interval: pd.awayMs; onTriggered: if (win.away) Bus.pullDownOpen = false }

        Item {
            id: catcher
            x: Theme.bloomPad
            y: 0
            width: body.item ? body.item.sheetW : 0
            height: body.item ? Math.max(0, body.item.y + body.item.sheetH) : 0
            HoverHandler { id: sheetHover; onHoveredChanged: if (hovered) pd._entered = true }
            PointHandler { id: holding; acceptedButtons: Qt.LeftButton }
            Loader {
                id: body
                active: pd._built
                sourceComponent: sheetComp
            }
        }
    }

    Component {
        id: sheetComp
        DropGlance {
            id: sheet
            host: glanceHost
            // T-0248: the sheet holds on the narrow screen too (1366 wide, and large text)
            maxW: pd.screen ? pd.screen.width - Theme.s8 * 2 : 1920
            // … and never reaches down into the taskbar: the lists give up height first
            maxH: pd.screen ? pd.screen.height - 120 : 1200
            // 0 shut, 1 down — slides the whole sheet down from behind the edge
            y: -Math.round((1 - pd.t) * (sheet.sheetH + Theme.s8))
            opacity: Math.min(1, pd.t * 3)
        }
    }
}
