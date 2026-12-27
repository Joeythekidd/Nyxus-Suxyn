// Nyxus Suxyn — SNAP LAYOUTS.   audit batch 3 · A6 · 2026-12-02
// The Windows 11 layout picker. Rest the pointer on a window's maximise button and six layouts appear under it;
// point at a cell to see where the window would go (the snap preview), click to put it there. From the keyboard
// (`qs ipc call winsnap layouts`, a chord of the owner's choice) the same picker opens for the active window —
// that is how a window without a Nyxus title bar gets it: arrows / Tab move, Enter picks, 1-6 jump to a layout,
// Esc closes.
//
// SNAP ASSIST (T-0120, 2026-12-22) is the same card in the space a snap left free: your other windows with their
// pictures; choose one and it fills that space, and the next free one is offered until none is left. After a key it
// has the keyboard (arrows, Enter, Esc, any other key closes it); after a drag it leaves the keyboard alone, and a
// click anywhere else closes it. WinCtl decides when there is something to offer.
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

    // ── Snap Assist ──────────────────────────────────────────────────────
    property bool assist: false
    property var ask: null              // { a, mon, ws, cells: [zone], key }
    property var offers: []             // [{ address, title, app, icon, mini, ratio }]
    property int offerAt: 0
    property int fills: 0
    property bool filling: false
    property string lastFill: ""
    readonly property var assistRect: {
        var r = root.assist && root.ask ? WinCtl.zoneRect(root.ask.cells[0], root.ask.mon) : null;
        return r ? { x: r.x - root.ask.mon.x + 8, y: r.y - root.ask.mon.y + 8, w: r.w - 16, h: r.h - 16 } : { x: 0, y: 0, w: 0, h: 0 };
    }
    function _offer(w) {
        var nyx = w.cls.toLowerCase() === "org.quickshell", own = WinCtl.owners[w.address];
        var key = nyx ? Tasks.qsTitleKey(w.title) : "", de = nyx ? null : DesktopEntries.heuristicLookup(w.cls);
        return { address: w.address, title: w.title.length ? w.title : w.cls, mini: w.mini,
                 app: key.length ? key.charAt(0).toUpperCase() + key.slice(1) : (de && de.name ? de.name : (nyx ? "Nyxus" : w.cls)),
                 icon: own && own.iconName ? own.iconName : (key.length ? Tasks.qsIconFor(key) : (de && de.icon ? de.icon : w.cls.toLowerCase())) };
    }
    function showAssist(ask) {
        if (root.open && !root.assist && root.keyMode) return;      // the layout picker is up: it was asked for
        root.dismiss();
        root.address = ask.a;
        root.ask = ask;
        root.offers = WinCtl.candidates(ask).map(root._offer);
        root.offerAt = 0;
        root.lastFill = "";
        root.assist = true;
        root.keyMode = ask.key === true;
        root._aimScreen();
        root.open = true;
    }
    function choose(i) {
        var it = root.offers[i], q = root.ask;
        if (!root.assist || root.filling || !it) return;
        root.filling = true;
        root.lastFill = it.address;
        root.fills++;
        WinCtl.fill(it.address, q.cells[0], q.mon, function () {
            root.filling = false;
            if (!root.assist || root.ask !== q) return;
            var m = WinCtl.monById(q.mon.id);
            if (!m || m.wsId !== q.ws) { root.dismiss(); return; }      // you went to another desktop meanwhile
            var next = Object.assign({}, q, { cells: q.cells.slice(1) });
            next.cells = WinCtl.freeCells(next);
            var left = next.cells.length ? WinCtl.candidates(next).map(root._offer) : [];
            if (!left.length) { root.dismiss(true); return; }
            root.ask = next;
            root.offers = left;
            root.offerAt = 0;
        });
    }
    // The window chosen last gets the keyboard, once this surface has let it go: after Esc, or when every space is
    // filled. Not if its desktop is no longer the one in sight: focusing it would pull you back there.
    Timer {
        id: goTo
        property var to: null           // { a, mon, ws }
        interval: 45
        onTriggered: {
            var to = goTo.to;
            WinCtl.sync(function () {
                if (!to || goTo.to !== to) return;
                goTo.to = null;
                var m = WinCtl.monById(to.mon);
                if (m && m.wsId === to.ws) WinCtl.focus(to.a);
            });
        }
    }
    function offerKey(k) {
        var n = root.offers.length, c = offerGrid.columns, i = root.offerAt;
        switch (k) {
        case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: root.choose(i); return;
        case Qt.Key_Right: case Qt.Key_Tab: root.offerAt = (i + 1) % n; break;
        case Qt.Key_Left: case Qt.Key_Backtab: root.offerAt = (i - 1 + n) % n; break;
        case Qt.Key_Down: if (i + c < n) root.offerAt = i + c; break;
        case Qt.Key_Up: if (i - c >= 0) root.offerAt = i - c; break;
        case Qt.Key_Home: root.offerAt = 0; break;
        case Qt.Key_End: root.offerAt = n - 1; break;
        case Qt.Key_Shift: case Qt.Key_Control: case Qt.Key_Alt: case Qt.Key_Meta: case Qt.Key_Super_L: case Qt.Key_Super_R: return;
        case Qt.Key_Escape: root.dismiss(true); return;
        default: root.dismiss(); return;
        }
        offerView.show(root.offerAt);
    }
    function setAssist(on) {
        SettingsStore.setValue("win_snap_assist", on);
        if (!on && root.assist) root.dismiss();
    }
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
    mask: Region { item: root.keyMode && !root.assist ? catcher : card }

    function showFor(address, x, y) {           // hover on a maximise button
        if (!WinCtl.snapLayoutsOn || !WinCtl.haveHypr) return;
        if (root.open && root.keyMode) return;
        if (root.assist) root.dismiss();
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
        root.dismiss();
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
    // `back` (Esc, or the last space filled): the window chosen last gets the keyboard. Every other way out leaves the
    // keyboard where you put it: a click, another window, another desktop, another key.
    function dismiss(back) {
        leave.stop();
        goTo.stop();
        goTo.to = null;
        if (root.open) WinCtl.preview = null;
        if (back === true && root.assist && root.lastFill !== "") {
            goTo.to = { a: root.lastFill, mon: root.ask.mon.id, ws: root.ask.ws };
            goTo.restart();
        }
        root.open = false;
        root.keyMode = false;
        root.assist = false;
        root.filling = false;
        root.lastFill = "";
        root.ask = null;
        root.offers = [];
    }
    // the window switcher is about to open: let the keyboard go, and drop an offer that is still on its way.
    // -> true if the keyboard was held here, or was let go so recently (goTo) that the compositor may not know yet
    function yieldKeys() {
        var held = (root.open && root.keyMode) || goTo.running;
        WinCtl._ask = null;
        root.dismiss();
        return held;
    }
    function _hint(li, ci) {
        var m = root.mon, w = WinCtl.byAddr[root.address];
        if (!m || !w) return;
        var r = WinCtl.zoneRect(root.zoneName(root.layouts[li][ci]), m, root.address);
        if (r) WinCtl.preview = { x: r.x, y: r.y, w: r.w, h: r.h, mon: m.name, zone: "layout", from: null };
    }
    function pick(li, ci) {
        var a = root.address, m = root.mon;
        var zone = root.zoneName(root.layouts[li][ci]), byKey = root.keyMode;
        var others = root.layouts[li].map(root.zoneName).filter(function (z) { return z !== zone; });
        root.dismiss();
        root.picks++;
        WinCtl.sync(function () {
            WinCtl.byKey = byKey;
            WinCtl.snap(a, zone, m, null, others);
            WinCtl.byKey = false;
        });
    }
    function stateJson() {
        return JSON.stringify({ open: root.open, key: root.keyMode, address: root.address, lay: root.kLay,
                                cell: root.kCell, picks: root.picks, assist: root.assist, fills: root.fills,
                                cells: root.ask ? root.ask.cells : [], at: root.offerAt,
                                offers: root.offers.map(function (o) { return o.title; }) });
    }
    Timer { id: leave; interval: 320; onTriggered: if (!root.assist && !cardHov.hovered) root.dismiss() }
    Connections {
        target: WinCtl
        function onLayoutsWanted(address, x, y) { root.showFor(address, x, y); }
        function onLayoutsLeft() { root.leaving(); }
        function onLayoutsClose() { if (!root.keyMode) root.dismiss(); }
        function onAssistWanted(ask) { root.showAssist(ask); }
        function onAssistOver() { if (root.assist) root.dismiss(); }
        // a press outside the card, another window or another desktop: you have moved on
        function onLmbDownChanged() { if (WinCtl.lmbDown && (goTo.to || (root.assist && !cardHov.hovered))) root.dismiss(); }
        function onActiveAddrChanged() {
            if (root.assist && !root.filling && WinCtl.activeAddr !== root.address && WinCtl.activeAddr !== root.lastFill) root.dismiss();
        }
        function onWinsChanged() {
            if (!root.assist || root.filling) return;
            var m = WinCtl.monById(root.ask.mon.id);
            if (!WinCtl.byAddr[root.address] || !m || m.wsId !== root.ask.ws) { root.dismiss(); return; }
            var left = root.offers.filter(function (o) { return !!WinCtl.byAddr[o.address]; });
            if (left.length === root.offers.length) return;
            root.offers = left;
            root.offerAt = Math.min(root.offerAt, left.length - 1);
            if (!left.length) root.dismiss();
        }
    }
    onOpenChanged: if (root.open && root.keyMode) keys.forceActiveFocus()

    // key mode: the dimmed field, a click on it closes
    Rectangle {
        id: catcher
        anchors.fill: parent
        color: Theme.soften(Theme.void_, 0.34)
        visible: root.keyMode && !root.assist
        MouseArea { anchors.fill: parent; onClicked: root.dismiss() }
    }

    FocusScope {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onPressed: function (ev) {
            if (!root.open || !root.keyMode) return;
            if (root.assist) { root.offerKey(ev.key); ev.accepted = true; return; }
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
        width: root.assist ? root.assistRect.w : 3 * card.tileW + 2 * card.gap + 2 * Theme.s6
        height: root.assist ? root.assistRect.h : title.height + Theme.s4 + 2 * card.tileH + card.gap + 2 * Theme.s6 + (root.keyMode ? hint.height + assistSwitch.height + 2 * Theme.s4 : 0)
        readonly property real ox: root.mon ? root.mon.x : 0
        readonly property real oy: root.mon ? root.mon.y : 0
        x: root.assist ? root.assistRect.x : root.keyMode ? Math.round((root.width - card.width) / 2)
                        : Math.max(8, Math.min(root.width - card.width - 8, Math.round(root.ax - card.ox - card.width)))
        y: root.assist ? root.assistRect.y : root.keyMode ? Math.round(Math.max(24, (root.mon ? root.mon.wy - card.oy : 0) + 56))
                        : Math.max(8, Math.min(root.height - card.height - 8, Math.round(root.ay - card.oy)))
        opacity: root.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.openMs(root.open); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.openCurve(root.open) } }

        HoverHandler {
            id: cardHov
            onHoveredChanged: {
                if (hovered) root.staying();
                else { if (!root.keyMode) WinCtl.preview = null; root.leaving(); }
            }
        }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: {} }

        // one-glass-builder-1212: stands on the one shared slab (was its own copy of the floor, paint, swell, edge and seam)
        StartSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 2; seam: !Theme.mxBleed; mirrorStrength: 0; floorOn: true; floorAlpha: Theme.floorAlpha }   // no seam under the look, no mirror edge: as it was
        BoardFrame { anchors.fill: parent; anchors.margins: Theme.s4; pool: false }          // T-0218: the sheet's one wine line, inside its edge

        Text {
            id: title
            x: Theme.s6; y: Theme.s6
            renderType: Theme.textCrisp
            text: root.assist ? qsTr("CHOOSE A WINDOW FOR THIS SPACE") : qsTr("SNAP LAYOUTS")
            color: Theme.swBody
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.letterSpacing: Theme.trackMicro
            font.weight: Font.DemiBold
        }

        Grid {
            id: grid
            visible: !root.assist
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
                        plain: true; bleedPool: true; roseRadius: Theme.rPlate; still: true; edgeInk: (root.keyMode && root.kLay === tile.index) ? (Theme.mxBleed ? Theme.mbW : Theme.ringInk) : "transparent"
                        anchors.fill: parent
                        radius: 8
                        color: Theme.soften(Theme.void_, 0.35)
                        border.width: 1
                        border.color: (root.keyMode && root.kLay === tile.index) ? Theme.soften(Theme.paleInk, 0.6)
                                                                                 : Theme.swSoft(Theme.seamInk, 0.5)
                    }
                    Repeater {
                        model: tile.modelData
                        delegate: RoseFace {
                            plain: true; bleedPool: true; small: true; litHover: 0.8; spillA: 0; roseRadius: 5
                            edgeInk: hot ? Theme.swSoft(Theme.swWeave, 0.95) : "transparent"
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
                            color: cell.hot ? Theme.swSoft(Theme.swWeave, 0.30) : Theme.soften(Theme.paleInk, 0.16)     // copper weave: the cell you are on
                            border.width: 1
                            border.color: cell.hot ? Theme.swSoft(Theme.swWeave, 0.95) : Theme.soften(Theme.paleInk, 0.42)
                            Behavior on color { ColorAnimation { duration: Theme.durInstant } }
                            // drawn here too: under the glass look a plain face draws nothing at rest, and the layouts could not be seen
                            Rectangle {
                                anchors.fill: parent
                                radius: 5
                                antialiasing: true
                                color: cell.hot ? Qt.alpha(Theme.swText, 0.24) : "transparent"
                                border.width: 1
                                border.color: Qt.alpha(Theme.swText, cell.hot ? 0.95 : 0.42)
                            }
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
            visible: root.keyMode && !root.assist
            x: Theme.s6
            y: grid.y + grid.height + Theme.s4
            width: parent.width - 2 * Theme.s6
            renderType: Theme.textCrisp
            text: qsTr("Arrows to move · Enter to snap · 1-6 pick a layout · Esc to close")
            color: Theme.swLabel
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            elide: Text.ElideRight
        }
        // whether a snap offers windows for the space it leaves: here, so that it can be turned on again
        SetButton {
            id: assistSwitch
            visible: root.keyMode && !root.assist
            x: Theme.s6 - Theme.s3
            y: hint.y + hint.height + Theme.s4
            ghost: true
            text: WinCtl.snapAssistOn ? qsTr("Offer windows for the free space: on") : qsTr("Offer windows for the free space: off")
            onClicked: root.setAssist(!WinCtl.snapAssistOn)
        }

        // ── Snap Assist: the windows to choose from ──────────────────────
        Flickable {
            id: offerView
            visible: root.assist
            x: Theme.s6
            y: title.y + title.height + Theme.s5
            width: card.width - 2 * Theme.s6
            height: Math.max(0, assistFoot.y - offerView.y - Theme.s4)
            contentHeight: offerGrid.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height + 1
            function show(i) {
                var it = offerRep.itemAt(i);
                if (!it) return;
                if (it.y < offerView.contentY) offerView.contentY = it.y;
                else if (it.y + it.height > offerView.contentY + offerView.height) offerView.contentY = it.y + it.height - offerView.height;
            }
            Grid {
                id: offerGrid
                columns: Math.max(1, Math.min(4, Math.floor((offerView.width + Theme.s4) / (210 + Theme.s4))))
                spacing: Theme.s4
                readonly property int cw: Math.floor((offerView.width - (offerGrid.columns - 1) * Theme.s4) / offerGrid.columns)
                Repeater {
                    id: offerRep
                    model: root.offers
                    delegate: RoseFace {
                        id: offer
                        required property var modelData
                        required property int index
                        readonly property bool picked: root.keyMode && root.offerAt === offer.index
                        plain: true; bleedPool: true; roseRadius: Theme.rPlate; pressed: offerTap.pressed; hot: offerHov.hovered || offer.picked; litHover: 0.35
                        edgeInk: offer.picked ? Theme.swSoft(Theme.swWeave, 0.92) : "transparent"; edgeInkW: 2
                        width: offerGrid.cw
                        height: Math.round(Math.min(200, offerGrid.cw * 0.6)) + 34
                        radius: Theme.r2
                        color: Theme.swSoft(Theme.swLit5, offerHov.hovered || offer.picked ? 0.13 : 0.06)
                        border.width: offer.picked ? 2 : 1
                        border.color: offer.picked ? Theme.swSoft(Theme.swWeave, 0.92) : Theme.swSoft(Theme.seamInk, 0.7)
                        Accessible.role: Accessible.Button
                        Accessible.name: offer.modelData.title
                        Accessible.description: offer.modelData.mini ? qsTr("Minimised") : offer.modelData.app
                        Item {
                            id: pic
                            x: Theme.s3; y: Theme.s3
                            width: offer.width - 2 * Theme.s3
                            height: offer.height - 34 - Theme.s3
                            readonly property var htop: root.assist ? WinCtl.topFor(offer.modelData.address) : null
                            readonly property var src: pic.htop ? pic.htop.wayland : null
                            property bool has: false
                            SetAppIcon {
                                anchors.centerIn: parent
                                visible: !pic.has
                                size: 44
                                icon: String(offer.modelData.icon || "")
                                name: String(offer.modelData.title || "")
                            }
                            Loader {
                                anchors.fill: parent
                                active: pic.src !== null
                                sourceComponent: ScreencopyView {
                                    anchors.centerIn: parent
                                    constraintSize: Qt.size(pic.width, pic.height)
                                    captureSource: pic.src
                                    live: false
                                    onHasContentChanged: pic.has = hasContent
                                    Component.onCompleted: captureFrame()
                                }
                            }
                        }
                        // the one Enter takes
                        Rectangle {
                            anchors.fill: parent
                            visible: offer.picked
                            radius: Theme.r2
                            antialiasing: true
                            color: "transparent"
                            border.width: 2
                            border.color: Qt.alpha(Theme.swText, 0.9)
                        }
                        Text {
                            x: Theme.s4
                            y: offer.height - 26
                            width: offer.width - 2 * Theme.s4
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: offer.modelData.mini ? qsTr("%1 (minimised)").arg(offer.modelData.title) : offer.modelData.title
                            color: offer.picked ? Theme.swText : Theme.swBody
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight
                        }
                        HoverHandler {
                            id: offerHov
                            cursorShape: Qt.PointingHandCursor
                            onHoveredChanged: if (hovered && root.keyMode) root.offerAt = offer.index
                        }
                        TapHandler { id: offerTap; onTapped: root.choose(offer.index) }
                    }
                }
            }
        }
        Row {
            id: assistFoot
            visible: root.assist
            anchors.right: parent.right
            anchors.rightMargin: Theme.s6
            y: card.height - height - Theme.s5
            spacing: Theme.s3
            SetButton { ghost: true; text: qsTr("Do not offer this"); onClicked: root.setAssist(false) }
            SetButton { text: qsTr("Close"); onClicked: root.dismiss() }
        }
    }
}
