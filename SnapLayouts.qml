// Nyxus Suxyn — SNAP LAYOUTS.   audit batch 3 · A6 · 2026-12-02
// The Windows 11 layout picker. Rest the pointer on a window's maximise button and six layouts appear under it;
// point at a cell to see where the window would go (the snap preview), click to put it there. From the keyboard
// (`qs ipc call winsnap layouts`, a chord of the owner's choice) the same picker opens for the active window —
// that is how a window without a Nyxus title bar gets it: arrows / Tab move, Enter picks, 1-6 jump to a layout,
// Esc closes.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import QtQuick

PanelWindow {
    id: root

    // each layout is a list of cells [fx, fy, fw, fh] in fractions of the work area
    readonly property var layouts: [
        [[0, 0, 0.5, 1], [0.5, 0, 0.5, 1]],
        [[0, 0, 0.6667, 1], [0.6667, 0, 0.3333, 1]],
        [[0, 0, 0.3333, 1], [0.3333, 0, 0.3334, 1], [0.6667, 0, 0.3333, 1]],
        [[0, 0, 0.5, 1], [0.5, 0, 0.5, 0.5], [0.5, 0.5, 0.5, 0.5]],
        [[0, 0, 0.5, 0.5], [0.5, 0, 0.5, 0.5], [0, 0.5, 0.5, 0.5], [0.5, 0.5, 0.5, 0.5]],
        [[0, 0, 0.25, 1], [0.25, 0, 0.5, 1], [0.75, 0, 0.25, 1]]
    ]
    // exact halves and quarters keep their names, so Super+arrows carry on from them
    function zoneName(c) {
        var names = WinCtl.zoneFractions;
        for (var k in names) {
            var f = names[k];
            if (k !== "max" && Math.abs(f[0] - c[0]) < 0.01 && Math.abs(f[1] - c[1]) < 0.01
                    && Math.abs(f[2] - c[2]) < 0.01 && Math.abs(f[3] - c[3]) < 0.01) return k;
        }
        return "f:" + c.join(",");
    }

    property bool open: false
    property bool keyMode: false        // opened from the keyboard: holds the keyboard, dims, Esc closes
    property string address: ""
    property real ax: 0                 // where the card's top-right corner goes (screen px), hover mode
    property real ay: 0
    property int kLay: 0
    property int kCell: 0
    property int picks: 0
    readonly property var mon: {
        var w = WinCtl.byAddr[root.address];
        return (w ? WinCtl.monOfWin(w) : null) || WinCtl.focusedMon();
    }
    property var targetScreen: null
    screen: root.targetScreen
    function _aimScreen() {
        var m = root.mon, all = Quickshell.screens;
        for (var i = 0; m && i < all.length; i++)
            if (all[i].name === m.name) { if (root.targetScreen !== all[i]) root.targetScreen = all[i]; return; }
    }

    visible: root.open
    color: "transparent"
    exclusiveZone: 0
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nyxus-snaplayouts"
    WlrLayershell.keyboardFocus: (root.open && root.keyMode) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors { left: true; right: true; top: true; bottom: true }
    // hover mode: only the card takes the pointer, the windows under the rest stay live
    mask: Region { item: root.keyMode ? catcher : card }

    function showFor(address, x, y) {           // hover on a maximise button
        if (!WinCtl.snapLayoutsOn || !WinCtl.haveHypr) return;
        if (root.open && root.keyMode) return;
        root.address = WinCtl.addr(address);
        if (!WinCtl.byAddr[root.address]) return;
        root.keyMode = false;
        root.ax = x; root.ay = y;
        root._aimScreen();
        leave.stop();
        root.open = true;
    }
    function showKey() {                        // for the active window, from the keyboard
        if (!WinCtl.haveHypr) return "no compositor";
        var a = WinCtl.activeAddr, w = WinCtl.byAddr[a];
        if (!w || w.special) return "no window";
        root.address = a;
        root.keyMode = true;
        root.kLay = 0; root.kCell = 0;
        root._aimScreen();
        leave.stop();
        root.open = true;
        root._hint(0, 0);
        return "open";
    }
    function leaving() { if (root.open && !root.keyMode) leave.restart(); }
    function staying() { leave.stop(); }
    function dismiss() {
        leave.stop();
        if (root.open) WinCtl.preview = null;
        root.open = false;
        root.keyMode = false;
    }
    function _hint(li, ci) {
        var m = root.mon, w = WinCtl.byAddr[root.address];
        if (!m || !w) return;
        var r = WinCtl.zoneRect(root.zoneName(root.layouts[li][ci]), m, root.address);
        if (r) WinCtl.preview = { x: r.x, y: r.y, w: r.w, h: r.h, mon: m.name, zone: "layout", from: null };
    }
    function pick(li, ci) {
        var a = root.address, m = root.mon;
        var zone = root.zoneName(root.layouts[li][ci]);
        root.dismiss();
        root.picks++;
        WinCtl.sync(function () { WinCtl.snap(a, zone, m); });
    }
    function stateJson() {
        return JSON.stringify({ open: root.open, key: root.keyMode, address: root.address, lay: root.kLay,
                                cell: root.kCell, picks: root.picks });
    }
    Timer { id: leave; interval: 320; onTriggered: if (!cardHov.hovered) root.dismiss() }
    Connections {
        target: WinCtl
        function onLayoutsWanted(address, x, y) { root.showFor(address, x, y); }
        function onLayoutsLeft() { root.leaving(); }
        function onLayoutsClose() { if (!root.keyMode) root.dismiss(); }
    }
    onOpenChanged: if (root.open && root.keyMode) keys.forceActiveFocus()

    // key mode: the dimmed field, a click on it closes
    Rectangle {
        id: catcher
        anchors.fill: parent
        color: Theme.soften(Theme.void_, 0.34)
        visible: root.keyMode
        MouseArea { anchors.fill: parent; onClicked: root.dismiss() }
    }

    FocusScope {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onPressed: function (ev) {
            if (!root.open || !root.keyMode) return;
            var nl = root.layouts.length, nc = root.layouts[root.kLay].length;
            switch (ev.key) {
            case Qt.Key_Escape: root.dismiss(); break;
            case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: root.pick(root.kLay, root.kCell); break;
            case Qt.Key_Right: case Qt.Key_Tab:
                if (root.kCell + 1 < nc) root.kCell++;
                else { root.kLay = (root.kLay + 1) % nl; root.kCell = 0; }
                root._hint(root.kLay, root.kCell); break;
            case Qt.Key_Left: case Qt.Key_Backtab:
                if (root.kCell > 0) root.kCell--;
                else { root.kLay = (root.kLay - 1 + nl) % nl; root.kCell = root.layouts[root.kLay].length - 1; }
                root._hint(root.kLay, root.kCell); break;
            case Qt.Key_Down: root.kLay = (root.kLay + 3) % nl; root.kCell = Math.min(root.kCell, root.layouts[root.kLay].length - 1); root._hint(root.kLay, root.kCell); break;
            case Qt.Key_Up: root.kLay = (root.kLay - 3 + nl) % nl; root.kCell = Math.min(root.kCell, root.layouts[root.kLay].length - 1); root._hint(root.kLay, root.kCell); break;
            default:
                if (ev.key >= Qt.Key_1 && ev.key <= Qt.Key_6) {
                    root.kLay = ev.key - Qt.Key_1; root.kCell = 0; root._hint(root.kLay, 0);
                } else return;
            }
            ev.accepted = true;
        }
    }

    Item {
        id: card
        readonly property int tileW: 104
        readonly property int tileH: 64
        readonly property int gap: Theme.s5
        width: 3 * card.tileW + 2 * card.gap + 2 * Theme.s6
        height: title.height + Theme.s4 + 2 * card.tileH + card.gap + 2 * Theme.s6 + (root.keyMode ? hint.height + Theme.s4 : 0)
        readonly property real ox: root.mon ? root.mon.x : 0
        readonly property real oy: root.mon ? root.mon.y : 0
        x: root.keyMode ? Math.round((root.width - card.width) / 2)
                        : Math.max(8, Math.min(root.width - card.width - 8, Math.round(root.ax - card.ox - card.width)))
        y: root.keyMode ? Math.round(Math.max(24, (root.mon ? root.mon.wy - card.oy : 0) + 56))
                        : Math.max(8, Math.min(root.height - card.height - 8, Math.round(root.ay - card.oy)))
        opacity: root.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }

        HoverHandler {
            id: cardHov
            onHoveredChanged: {
                if (hovered) root.staying();
                else { if (!root.keyMode) WinCtl.preview = null; root.leaving(); }
            }
        }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: {} }

        SeptCutRect { anchors.fill: parent; radius: Theme.r2; color: Theme.surface }
        Rectangle { anchors.fill: parent; radius: Theme.r2; color: Theme.panelMid }
        SeptCutRect {
            anchors.fill: parent
            radius: Theme.r2
            gradTop: Theme.swellGroundTop
            gradMid: Theme.swellGroundMid
            gradFoot: Theme.swellGroundFoot
        }
        SeptGlassEdge {
            anchors.fill: parent
            radiusTL: Theme.r2; radiusTR: Theme.r2
            radiusBR: Theme.r2; radiusBL: Theme.r2
            body: 0; wash: 0; glaze: 1.0; edging: 0.85; bleed: 1.0
        }
        Rectangle {
            anchors.fill: parent
            radius: Theme.r2
            color: "transparent"
            antialiasing: true
            border.width: 1
            border.color: Theme.soften(Theme.seamInk, 0.45)
        }

        Text {
            id: title
            x: Theme.s6; y: Theme.s6
            renderType: Theme.textCrisp
            text: qsTr("SNAP LAYOUTS")
            color: Theme.textSoft
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.letterSpacing: Theme.trackMicro
            font.weight: Font.DemiBold
        }

        Grid {
            id: grid
            x: Theme.s6
            y: title.y + title.height + Theme.s4
            columns: 3
            spacing: card.gap
            Repeater {
                model: root.layouts
                delegate: Item {
                    id: tile
                    required property var modelData
                    required property int index
                    width: card.tileW; height: card.tileH
                    RoseFace {
                        plain: true; roseRadius: Theme.rPlate; still: true; edgeInk: (root.keyMode && root.kLay === tile.index) ? Theme.ringInk : "transparent"
                        anchors.fill: parent
                        radius: 8
                        color: Theme.soften(Theme.void_, 0.35)
                        border.width: 1
                        border.color: (root.keyMode && root.kLay === tile.index) ? Theme.soften(Theme.paleInk, 0.6)
                                                                                 : Theme.soften(Theme.seamInk, 0.5)
                    }
                    Repeater {
                        model: tile.modelData
                        delegate: RoseFace {
                            plain: true; small: true; litHover: 0.8; spillA: 0; roseRadius: 5
                            edgeInk: hot ? Theme.soften(Theme.weave, 0.95) : "transparent"
                            id: cell
                            required property var modelData
                            required property int index
                            pressed: rfTap1.pressed; hot: cellHov.hovered
                                || (root.keyMode && root.kLay === tile.index && root.kCell === cell.index)
                            readonly property int pad: 4
                            readonly property int g: Theme.rose ? 4 : 3          // ROSE: whole pixels
                            x: cell.pad + Math.round((tile.width - 2 * cell.pad) * cell.modelData[0]) + (cell.modelData[0] > 0 ? cell.g / 2 : 0)
                            y: cell.pad + Math.round((tile.height - 2 * cell.pad) * cell.modelData[1]) + (cell.modelData[1] > 0 ? cell.g / 2 : 0)
                            width: Math.round((tile.width - 2 * cell.pad) * cell.modelData[2])
                                   - (cell.modelData[0] > 0 ? cell.g / 2 : 0) - (cell.modelData[0] + cell.modelData[2] < 0.99 ? cell.g / 2 : 0)
                            height: Math.round((tile.height - 2 * cell.pad) * cell.modelData[3])
                                    - (cell.modelData[1] > 0 ? cell.g / 2 : 0) - (cell.modelData[1] + cell.modelData[3] < 0.99 ? cell.g / 2 : 0)
                            radius: 5
                            antialiasing: true
                            color: cell.hot ? Theme.soften(Theme.weave, 0.30) : Theme.soften(Theme.paleInk, 0.16)     // copper weave: the cell you are on
                            border.width: 1
                            border.color: cell.hot ? Theme.soften(Theme.weave, 0.95) : Theme.soften(Theme.paleInk, 0.42)
                            Behavior on color { ColorAnimation { duration: 90 } }
                            HoverHandler {
                                id: cellHov
                                cursorShape: Qt.PointingHandCursor
                                onHoveredChanged: {
                                    if (hovered) {
                                        root.staying();
                                        if (root.keyMode) { root.kLay = tile.index; root.kCell = cell.index; }
                                        root._hint(tile.index, cell.index);
                                    }
                                }
                            }
                            TapHandler { id: rfTap1; onTapped: root.pick(tile.index, cell.index) }
                        }
                    }
                }
            }
        }

        Text {
            id: hint
            visible: root.keyMode
            x: Theme.s6
            y: grid.y + grid.height + Theme.s4
            width: parent.width - 2 * Theme.s6
            renderType: Theme.textCrisp
            text: qsTr("Arrows to move · Enter to snap · 1-6 pick a layout · Esc to close")
            color: Theme.textLabel
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            elide: Text.ElideRight
        }
    }
}
