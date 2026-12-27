// Nyxus Suxyn — Task View. Numbered virtual desktops WITH THEIR WINDOWS,
// risen from the Line.
//
// AUDIT-PLAN item 7 / HORIZON Phase 2: stations are gone; Windows/macOS users
// expect a Task View that shows desktops as numbered surfaces, not a named
// "OPS/FORGE/GHOST" rail. This swell lists desktops 1–10 (Hyprland's numbered
// set), shows which is active, and switches on click / Enter / digit.
//
// 2026-11-27 (fix-bar): each desktop now shows a card per window (icon,
// title, live picture when the compositor will give one). Click a card = go to
// that window; the x closes it; drag a card onto another desktop to move it;
// arrows + Enter drive all of it from the keyboard; right-click = Close /
// Move to desktop. Windows parked with "Minimise" sit in their own column.
//
// Snap Groups (T-0120, 2026-12-22): windows snapped side by side come first in their desktop as ONE card that shows
// how they stand. Opening it brings all of them back in place; dragging it takes all of them to another desktop.
//
// Desktops are read via `hyprctl activeworkspace` + `hyprctl workspaces -j`
// on open — NEVER on a timer (hyprlock lesson: subprocesses on a short poll
// starve the event loop). Saving is switching; Escape closes.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick

PanelWindow {
    id: root
    visible: Bus.taskViewOpen
    color: "transparent"
    exclusiveZone: 0
    // See Bar.qml: the blur floor only matches ^(nyxus.*)$.
    WlrLayershell.namespace: "nyxus-taskview"

    anchors { left: true; right: true; bottom: true; top: true }

    // The dimmed field. The comment here has promised one since this surface
    // was written and there was never a rectangle to go with it — Task View
    // grabs the keyboard and swallows outside clicks, so it IS modal, and a
    // modal that does not dim reads as a card that has got stuck on top of
    // your desktop. Far lighter than the power menu's 0.90: this one is a
    // place you pass through, not a ceremony.
    Rectangle {
        anchors.fill: parent
        color: Theme.soften(Theme.void_, 0.52)
        opacity: Bus.taskViewOpen ? 1 : 0
        Behavior on opacity {
            NumberAnimation {
                duration: Bus.taskViewOpen ? Theme.durRise : Theme.durSink
                easing.type: Easing.Bezier
                easing.bezierCurve: Bus.taskViewOpen ? Theme.curveRise : Theme.curveSink
            }
        }
    }

    // Click the dimmed field to dismiss — same contract as the power menu.
    MouseArea {
        anchors.fill: parent
        onClicked: Bus.taskViewOpen = false
    }

    HyprlandFocusGrab {
        active: root.visible
        windows: [root]
        onCleared: Bus.taskViewOpen = false
    }

    // Refresh the list every time the surface opens — not while it sits idle.
    onVisibleChanged: if (visible) refresh()

    property int activeId: 1
    property var desks: []

    function refresh() {
        activeProc.running = false
        activeProc.running = true
        listProc.running = false
        listProc.running = true
        clientsProc.running = false
        clientsProc.running = true
    }

    function go(id) {
        HyprCompat.dispatch("workspace " + id)
        Bus.taskViewOpen = false
    }

    // ── the windows ──────────────────────────────────────────────────────
    // One `hyprctl clients -j` on open (never on a timer), plus a refetch
    // after the user closes or moves something.
    property var clients: []
    // Pictures of the windows. Kill switch: settings key `taskview_thumbs`.
    readonly property bool thumbsOn: SettingsStore.boolValue("taskview_thumbs", true)

    function clientIcon(c) {
        var cls = String(c["class"] || "")
        if (cls.toLowerCase() === "org.quickshell") {
            var k = Tasks.qsTitleKey(c.title)
            if (k.length)
                return Tasks.qsIconFor(k)
        }
        var de = DesktopEntries.heuristicLookup(cls)
        if (de && de.icon)
            return de.icon
        return cls.length ? cls.toLowerCase() : "application-x-executable"
    }
    function clientApp(c) {
        var cls = String(c["class"] || "")
        if (cls.toLowerCase() === "org.quickshell") {
            var k = Tasks.qsTitleKey(c.title)
            if (k.length)
                return k.charAt(0).toUpperCase() + k.slice(1)
        }
        var de = DesktopEntries.heuristicLookup(cls)
        return (de && de.name) ? de.name : cls
    }
    // The Wayland toplevel behind a hyprctl address, for the picture.
    function toplFor(addr) {
        var all = (Hyprland.toplevels && Hyprland.toplevels.values) ? Hyprland.toplevels.values : []
        var want = String(addr || "").replace(/^0x/, "")
        for (var i = 0; i < all.length; i++)
            if (String(all[i].address || "").replace(/^0x/, "") === want)
                return all[i].wayland || null
        return null
    }
    function ingestClients(arr) {
        var out = []
        for (var i = 0; i < arr.length; i++) {
            var c = arr[i]
            if (!c || c.mapped === false)
                continue
            var wsId = (c.workspace && typeof c.workspace.id === "number") ? c.workspace.id : 0
            var wsName = (c.workspace && c.workspace.name) ? String(c.workspace.name) : ""
            var mini = wsName.indexOf("special") === 0
            out.push({
                address: String(c.address || ""),
                title: String(c.title || "").trim() || String(c["class"] || ""),
                cls: String(c["class"] || ""),
                app: root.clientApp(c),
                icon: root.clientIcon(c),
                ws: mini ? -1 : wsId,
                focusId: (typeof c.focusHistoryID === "number") ? c.focusHistoryID : 999
            })
        }
        out.sort(function (a, b) { return a.focusId - b.focusId })
        root.clients = out
        root.clampCursor()
    }

    // the windows snapped side by side (WinCtl keeps them), as cards of their own: { group: id, members: [...] }
    readonly property var groupCards: {
        var by = {}, out = []
        root.clients.forEach(function (c) { by[WinCtl.addr(c.address)] = c })
        for (var i = WinCtl.groups.length - 1; i >= 0; i--) {
            var g = WinCtl.groups[i], m = []
            for (var k = 0; k < g.m.length; k++) {
                var c = by[g.m[k]], rec = WinCtl.snapRec[g.m[k]]
                if (c && rec && WinCtl.zoneFr(rec.zone))
                    m.push({ address: c.address, title: c.title, app: c.app, icon: c.icon, ws: c.ws, fr: WinCtl.zoneFr(rec.zone) })
            }
            if (m.length < 2)
                continue
            var up = m.filter(function (x) { return x.ws >= 0 })
            out.push({ group: g.id, address: "group:" + g.id, title: m.map(function (x) { return x.app }).join(" + "),
                       app: qsTr("Snap group"), icon: "", members: m, ws: up.length ? up[0].ws : -1 })
        }
        return out
    }
    function withGroups(ws, windows) {
        return root.groupCards.filter(function (g) { return g.ws === ws }).concat(windows)
    }

    // Columns: every desktop in `desks`, then one for parked (minimised)
    // windows when there are any.
    readonly property var cols: {
        var out = []
        var i, k
        for (i = 0; i < root.desks.length; i++) {
            var d = root.desks[i]
            var ws = []
            for (k = 0; k < root.clients.length; k++)
                if (root.clients[k].ws === d.id)
                    ws.push(root.clients[k])
            out.push({ id: d.id, name: String(d.id), windows: root.withGroups(d.id, ws), count: ws.length, parked: false })
        }
        var parked = []
        for (k = 0; k < root.clients.length; k++)
            if (root.clients[k].ws < 0)
                parked.push(root.clients[k])
        if (parked.length)
            out.push({ id: -1, name: qsTr("Min"), windows: root.withGroups(-1, parked), count: parked.length, parked: true })
        // a window on a desktop the list did not offer (above 10): its own column
        var seen = {}
        for (i = 0; i < out.length; i++)
            seen[out[i].id] = true
        for (k = 0; k < root.clients.length; k++) {
            var w = root.clients[k]
            if (w.ws > 0 && !seen[w.ws]) {
                seen[w.ws] = true
                var more = []
                for (var m = 0; m < root.clients.length; m++)
                    if (root.clients[m].ws === w.ws)
                        more.push(root.clients[m])
                out.push({ id: w.ws, name: String(w.ws), windows: root.withGroups(w.ws, more), count: more.length, parked: false })
            }
        }
        return out
    }

    // ── actions (always addressed to ONE window by its address) ─────────
    function focusClient(c) {
        if (!c)
            return
        if (c.group) {
            Bus.taskViewOpen = false
            WinCtl.sync(function () { WinCtl.restoreGroup(c.group) })
            return
        }
        if (c.ws < 0)       // parked: bring it back to the desktop you are on
            HyprCompat.dispatch("movetoworkspacesilent " + root.activeId + ",address:" + c.address)
        HyprCompat.dispatch("focuswindow address:" + c.address)
        Bus.taskViewOpen = false
    }
    function closeClient(c) {
        if (!c || c.group)      // a group is not a window: its windows have their own cards
            return
        HyprCompat.dispatch("closewindow address:" + c.address)
        // drop the card now; a refetch settles any window that refused
        root.clients = root.clients.filter(function (x) { return x.address !== c.address })
        root.clampCursor()
        refetch.restart()
    }
    function moveClient(c, id) {
        if (!c || id < 1 || c.ws === id)
            return
        if (c.group) {
            WinCtl.moveGroup(c.group, id)
            root.clients = root.clients.map(function (x) {
                return c.members.some(function (m) { return m.address === x.address }) ? Object.assign({}, x, { ws: id }) : x
            })
            refetch.restart()
            return
        }
        HyprCompat.dispatch("movetoworkspacesilent " + id + ",address:" + c.address)
        var next = []
        for (var i = 0; i < root.clients.length; i++) {
            var x = root.clients[i]
            if (x.address === c.address)
                x = { address: x.address, title: x.title, cls: x.cls, app: x.app,
                      icon: x.icon, ws: id, focusId: x.focusId }
            next.push(x)
        }
        root.clients = next
        refetch.restart()
    }
    Timer {
        id: refetch
        interval: 350
        onTriggered: {
            clientsProc.running = false
            clientsProc.running = true
        }
    }
    function cardMenu(c) {
        var rows = c.group ? [
            { label: qsTr("Bring this group back"), action: function () { root.focusClient(c) } },
            { label: qsTr("Ungroup"), action: function () { WinCtl.ungroup(c.group) } },
            { separator: true }
        ] : [
            { label: qsTr("Switch to this window"), action: function () { root.focusClient(c) } },
            { label: qsTr("Close window"), danger: true, confirm: false, why: "closes-window", action: function () { root.closeClient(c) } },
            { separator: true }
        ]
        for (var i = 0; i < root.desks.length; i++)
            (function (id) {
                if (id !== c.ws)
                    rows.push({ label: qsTr("Move to desktop %1").arg(id),
                                action: function () { root.moveClient(c, id) } })
            })(root.desks[i].id)
        return rows
    }

    // ── the keyboard cursor: a column and a row (-1 = the desktop tile) ──
    property int kbCol: 0
    property int kbRow: -1
    function clampCursor() {
        var cs = root.cols
        if (cs.length === 0) {
            root.kbCol = 0
            root.kbRow = -1
            return
        }
        root.kbCol = Math.max(0, Math.min(cs.length - 1, root.kbCol))
        root.kbRow = Math.max(-1, Math.min(cs[root.kbCol].windows.length - 1, root.kbRow))
    }
    function kbMove(dx, dy) {
        var cs = root.cols
        if (cs.length === 0)
            return
        if (dx !== 0) {
            root.kbCol = Math.max(0, Math.min(cs.length - 1, root.kbCol + dx))
            root.clampCursor()
        } else {
            var n = cs[root.kbCol].windows.length
            root.kbRow = Math.max(-1, Math.min(n - 1, root.kbRow + dy))
        }
    }
    function kbActivate() {
        var cs = root.cols
        if (cs.length === 0)
            return
        var c = cs[root.kbCol]
        if (root.kbRow < 0) {
            if (c.parked)
                return
            root.go(c.id)
        } else {
            root.focusClient(c.windows[root.kbRow])
        }
    }
    function kbClose() {
        var cs = root.cols
        if (cs.length && root.kbRow >= 0)
            root.closeClient(cs[root.kbCol].windows[root.kbRow])
    }
    // Start on the desktop you are on.
    function kbHome() {
        root.kbRow = -1
        for (var i = 0; i < root.cols.length; i++)
            if (root.cols[i].id === root.activeId)
                root.kbCol = i
    }

    Process {
        id: clientsProc
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.ingestClients(JSON.parse(text))
                } catch (e) { /* keep what we had */ }
            }
        }
    }

    Process {
        id: activeProc
        command: ["hyprctl", "activeworkspace", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text)
                    root.activeId = j.id || 1
                    root.kbHome()
                } catch (e) { /* keep last */ }
            }
        }
    }

    Process {
        id: listProc
        command: ["hyprctl", "workspaces", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var arr = JSON.parse(text)
                    // Numbered desktops only — named stations (HOME/START/…)
                    // are retired and must not reappear as tiles.
                    var nums = []
                    var seen = {}
                    for (var i = 0; i < arr.length; i++) {
                        var id = arr[i].id
                        if (typeof id !== "number" || id < 1 || id > 10) continue
                        if (seen[id]) continue
                        seen[id] = true
                        nums.push({
                            id: id,
                            windows: arr[i].windows || 0,
                            name: String(id)
                        })
                    }
                    // Always offer 1–4 even if empty, so a fresh session has
                    // somewhere to go without learning hyprctl.
                    for (var n = 1; n <= 4; n++) {
                        if (!seen[n]) nums.push({ id: n, windows: 0, name: String(n) })
                    }
                    nums.sort(function (a, b) { return a.id - b.id })
                    root.desks = nums
                } catch (e) {
                    root.desks = [
                        { id: 1, windows: 0, name: "1" },
                        { id: 2, windows: 0, name: "2" },
                        { id: 3, windows: 0, name: "3" },
                        { id: 4, windows: 0, name: "4" }
                    ]
                }
            }
        }
    }

    // The swell — rises from the horizon, flush bottom, no bottom corners.
    //
    // It did neither of those things. `bottomMargin` was `chromeH - bloomPad`,
    // which is the formula the Launcher and the Flyout apply to their WINDOW
    // (they then push the pane back up by `bloomPad`, so its foot lands
    // exactly on the horizon). Copied onto the pane itself inside a
    // full-screen window it put the card's foot 60 px up — 24 px INSIDE the
    // chrome zone, covering the top of the bar it is supposed to be standing
    // on. It also had `radius: r3` on all four corners and no rise, so it
    // appeared as a floating slab in the middle of the screen: the one shape
    // §2 says this desktop does not contain.
    //
    // Now it is a Swell like the other two — foot on the horizon, rounded only
    // on the corners that face open space, and it grows up out of the seam.
    //
    // The margin is ZERO, measured rather than reasoned: this window does not
    // set `exclusionMode: Ignore`, so the compositor has already shrunk it by
    // the bar's 84 px exclusive zone and `parent.bottom` IS the top of the
    // chrome. Any margin here is counted twice — with `chromeH` the card's
    // foot photographed at y 912, a clear 84 px short of the horizon.
    // one-glass-builder-1212: stands on the one shared slab (was its own pane, paint, swell, edge and mirror; same values).
    // Its own seam stays below: it follows the square bottom corners.
    StartSlab {
        id: card
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 0
        width: Math.min(1280, parent.width - Theme.s10 * 2)
        height: Math.min(520, parent.height - Theme.s10 * 3)
        cornerRadius: Theme.r3; radiusBR: Theme.r0; radiusBL: Theme.r0
        plainCorners: true
        level: 2; seam: false
        floorOn: true; floorAlpha: 1; ground: Theme.elevated
        mirrorDepth: 20; mirrorStrength: 1.0

        transform: Translate {
            y: Bus.taskViewOpen ? 0 : card.height
            Behavior on y {
                NumberAnimation {
                    duration: Bus.taskViewOpen ? Theme.durRise : Theme.durSink
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Bus.taskViewOpen ? Theme.curveRise : Theme.curveSink
                }
            }
        }
        opacity: Bus.taskViewOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }

        // The same glass as the bar, the Start menu and the flyout.
        ReactiveEdge {
            haloAtRest: false
            radiusTL: Theme.r3
            radiusTR: Theme.r3
            radiusBR: Theme.r0
            radiusBL: Theme.r0
        }

        // ── 4 · THE SEAM (TRK-3372) ─────────────────────────────────
        // 1 px glacier[4], on the same mixed radii as the rest of the
        // stack so the seam traces the surface rather than a different
        // outline. Task View is flush with the horizon at the foot, which
        // is why the bottom pair is r0 here too.
        Rectangle {
            anchors.fill: parent
            color: "transparent"
            antialiasing: true
            topLeftRadius: Theme.r3
            topRightRadius: Theme.r3
            bottomRightRadius: Theme.r0
            bottomLeftRadius: Theme.r0
            border.width: 1
            border.color: Theme.swSoft(Theme.seamInk, 0.45)
        }

        // Swallow clicks so the dismiss MouseArea behind does not close us
        // when picking a desktop.
        MouseArea { anchors.fill: parent; onClicked: {} }

        Column {
            anchors.fill: parent
            anchors.margins: Theme.s7
            spacing: Theme.s5

            Row {
                width: parent.width
                // T-0218: the section's name with the Board's wine line after it, out to the words at its far end
                AppCap {
                    id: tvTitle
                    label: qsTr("TASK VIEW")
                    ruled: true; ruleFade: false
                    width: Math.max(implicitWidth, parent.width - tvHelp.width)
                }
                Text {
                    renderType: Theme.textCrisp
                    id: tvHelp
                    height: tvTitle.height
                    verticalAlignment: Text.AlignVCenter
                    text: qsTr("Arrows to move · Enter to open · Del closes a window · drag a window to another desktop · Esc to close")
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    color: Theme.swLabel
                }
            }

            Flickable {
                id: deskScroll
                width: parent.width
                height: parent.height - 40
                contentWidth: deskRow.width
                contentHeight: height
                clip: true
                interactive: contentWidth > width + 1
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.HorizontalFlick

                Row {
                    id: deskRow
                    spacing: Theme.s4
                    height: deskScroll.height
                    readonly property int n: Math.max(1, root.cols.length)
                    readonly property real colW: Math.max(200, Math.min(300,
                        (deskScroll.width - (n - 1) * Theme.s4) / n))
                    width: n * colW + (n - 1) * Theme.s4

                    Repeater {
                        model: root.cols
                        delegate: Item {
                            id: colItem
                            required property var modelData
                            required property int index
                            width: deskRow.colW
                            height: deskRow.height
                            readonly property bool kbHere: root.kbCol === colItem.index

                            // drop target: a card dropped here moves to this desktop
                            DropArea {
                                id: drop
                                anchors.fill: parent
                                enabled: !colItem.modelData.parked
                                keys: ["tv-card"]
                                onDropped: function (ev) {
                                    if (ev.source && ev.source.client)
                                        root.moveClient(ev.source.client, colItem.modelData.id)
                                }
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: 16
                                color: Theme.soften(root.iceFocus, 0.16)
                                visible: drop.containsDrag && !Theme.mxBleed
                            }
                            // T-0218: a desktop is a card of the Board: its name in the wine line, nothing behind it. The line
                            // is lit on the desktop you are on, under the pointer, and while a window is dragged over it
                            BoardFrame {
                                id: deskFrame
                                anchors.fill: parent
                                title: colItem.modelData.parked ? colItem.modelData.name : qsTr("Desktop %1").arg(colItem.modelData.name)
                                lit: drop.containsDrag || desk.hovered || colItem.modelData.id === root.activeId
                            }
                            readonly property int pad: deskFrame.on ? Theme.s4 : 0

                            TaskFace {
                                id: desk
                                x: colItem.pad
                                y: deskFrame.on ? deskFrame.inset : 0
                                width: parent.width - 2 * colItem.pad
                                height: deskFrame.on ? Theme.lhDisplay + Theme.s4 : 72
                                figure: String(colItem.modelData.count)
                                unit: (colItem.modelData.count === 1 ? qsTr(" window") : qsTr(" windows")).trim()
                                ringed: colItem.kbHere && root.kbRow < 0
                                reading: colItem.modelData.name
                                caption: colItem.modelData.count === 0
                                         ? qsTr("empty")
                                         : (colItem.modelData.count
                                            + (colItem.modelData.count === 1 ? qsTr(" window") : qsTr(" windows")))
                                selected: colItem.modelData.id === root.activeId
                                         || (colItem.kbHere && root.kbRow < 0)
                                onActivated: {
                                    if (!colItem.modelData.parked)
                                        root.go(colItem.modelData.id)
                                }
                            }

                            // an empty desktop says so with its picture, standing on the wine line
                            Loader {
                                active: deskFrame.on && colItem.modelData.windows.length === 0
                                anchors.centerIn: cardScroll
                                sourceComponent: Column {
                                    spacing: Theme.s4
                                    EmptyArt { name: "t-taskview"; size: Math.min(144, cardScroll.width); anchors.horizontalCenter: parent.horizontalCenter }
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: qsTr("empty")
                                        color: Theme.swaTextLabel
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tLabel
                                    }
                                }
                            }
                            ScrollRail { flick: cardScroll; anchors.right: parent.right; anchors.top: cardScroll.top; anchors.bottom: cardScroll.bottom }
                            Flickable {
                                id: cardScroll
                                anchors.top: desk.bottom
                                anchors.topMargin: Theme.s3
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: colItem.pad
                                x: colItem.pad
                                width: parent.width - 2 * colItem.pad
                                contentHeight: cardCol.height
                                clip: true
                                interactive: contentHeight > height + 1
                                boundsBehavior: Flickable.StopAtBounds

                                // keep the keyboard cursor in view
                                Connections {
                                    target: root
                                    function onKbRowChanged() {
                                        if (!colItem.kbHere || root.kbRow < 0)
                                            return
                                        var top = root.kbRow * (root.tvCardH + Theme.s3)
                                        if (top < cardScroll.contentY)
                                            cardScroll.contentY = top
                                        else if (top + root.tvCardH > cardScroll.contentY + cardScroll.height)
                                            cardScroll.contentY = top + root.tvCardH - cardScroll.height
                                    }
                                }

                                Column {
                                    id: cardCol
                                    width: cardScroll.width
                                    spacing: Theme.s3

                                    Repeater {
                                        model: colItem.modelData.windows
                                        delegate: Item {
                                            id: slot
                                            required property var modelData
                                            required property int index
                                            width: cardCol.width
                                            height: root.tvCardH

                                            RoseFace {
                                                plain: true; bleedPool: true; roseRadius: Theme.rPlate; pressed: rfTap1.pressed; hot: wcHov.hovered || (colItem.kbHere && root.kbRow === slot.index); litHover: 0.35
                                                edgeInk: colItem.kbHere && root.kbRow === slot.index ? Theme.swSoft(Theme.swWeave, 0.9) : "transparent"; edgeInkW: 2
                                                id: wcard
                                                property var client: slot.modelData
                                                width: slot.width
                                                height: slot.height
                                                radius: 12
                                                color: Theme.soften(root.iceHover, wcHov.hovered ? 0.14 : 0.07)
                                                border.width: (colItem.kbHere && root.kbRow === slot.index) ? 2 : 1
                                                border.color: (colItem.kbHere && root.kbRow === slot.index)
                                                              ? Theme.swSoft(Theme.swWeave, 0.9) : Theme.swSoft(Theme.seamInk, 0.8)     // copper weave: the keyboard-focused window card
                                                clip: true

                                                Drag.active: wcDrag.active
                                                Drag.source: wcard
                                                Drag.keys: ["tv-card"]
                                                Drag.hotSpot.x: width / 2
                                                Drag.hotSpot.y: height / 2
                                                states: State {
                                                    when: wcDrag.active
                                                    ParentChange { target: wcard; parent: dragLayer }
                                                    PropertyChanges { target: wcard; opacity: 0.85; z: 99 }
                                                }
                                                // after a drop the card slides back; if it moved
                                                // desktops the model rebuilds and it reappears there
                                                Behavior on x { enabled: !wcDrag.active; NumberAnimation { duration: Theme.durQuick } }
                                                Behavior on y { enabled: !wcDrag.active; NumberAnimation { duration: Theme.durQuick } }

                                                // the window's own picture, when the compositor gives one
                                                Item {
                                                    id: thumb
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    anchors.margins: Theme.s3
                                                    height: 78
                                                    clip: true
                                                    readonly property var topl: root.thumbsOn && Bus.taskViewOpen && !slot.modelData.group
                                                                                ? root.toplFor(slot.modelData.address) : null
                                                    property bool has: false
                                                    // [iconchip-1206] the no-thumbnail app icon is the flat IconChip (decision #95)
                                                    SetAppIcon {
                                                        anchors.centerIn: parent
                                                        visible: !thumb.has && !slot.modelData.group
                                                        size: 40
                                                        icon: String(slot.modelData.icon || "")
                                                        name: String(slot.modelData.title || slot.modelData.icon || "")
                                                    }
                                                    Loader {
                                                        anchors.fill: parent
                                                        active: thumb.topl !== null
                                                        sourceComponent: ScreencopyView {
                                                            anchors.fill: parent
                                                            captureSource: thumb.topl
                                                            live: false
                                                            onHasContentChanged: thumb.has = hasContent
                                                            Component.onCompleted: captureFrame()
                                                        }
                                                    }
                                                    // a snap group: each window where it stands
                                                    Repeater {
                                                        model: slot.modelData.group ? slot.modelData.members : []
                                                        delegate: Item {
                                                            id: part
                                                            required property var modelData
                                                            readonly property var topl: root.thumbsOn && Bus.taskViewOpen ? root.toplFor(part.modelData.address) : null
                                                            property bool has: false
                                                            x: Math.round(thumb.width * part.modelData.fr[0]) + 1
                                                            y: Math.round(thumb.height * part.modelData.fr[1]) + 1
                                                            width: Math.round(thumb.width * part.modelData.fr[2]) - 2
                                                            height: Math.round(thumb.height * part.modelData.fr[3]) - 2
                                                            clip: true
                                                            Rectangle {
                                                                anchors.fill: parent
                                                                radius: 4
                                                                color: "transparent"
                                                                border.width: 1
                                                                border.color: Theme.swSoft(Theme.seamInk, 0.8)
                                                            }
                                                            SetAppIcon {
                                                                anchors.centerIn: parent
                                                                visible: !part.has
                                                                size: Math.min(28, part.height - 6)
                                                                icon: String(part.modelData.icon || "")
                                                                name: String(part.modelData.title || "")
                                                            }
                                                            Loader {
                                                                anchors.fill: parent
                                                                active: part.topl !== null
                                                                sourceComponent: ScreencopyView {
                                                                    anchors.fill: parent
                                                                    captureSource: part.topl
                                                                    live: false
                                                                    onHasContentChanged: part.has = hasContent
                                                                    Component.onCompleted: captureFrame()
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                                Row {
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.margins: Theme.s3
                                                    spacing: Theme.s3
                                                    Image {
                                                        visible: !slot.modelData.group
                                                        width: 20; height: 20
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        sourceSize.width: 40; sourceSize.height: 40
                                                        source: slot.modelData.group ? "" : Quickshell.iconPath(slot.modelData.icon, "application-x-executable")
                                                        fillMode: Image.PreserveAspectFit
                                                    }
                                                    Column {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: parent.width - (slot.modelData.group ? 0 : 20 + Theme.s3)
                                                        Text {
                                                            renderType: Theme.textCrisp
                                                            width: parent.width
                                                            textFormat: Text.PlainText
                                                            text: slot.modelData.title
                                                            color: Theme.swText
                                                            font.family: Theme.fUi
                                                            font.pixelSize: Theme.tCaption
                                                            elide: Text.ElideRight
                                                        }
                                                        Text {
                                                            renderType: Theme.textCrisp
                                                            width: parent.width
                                                            textFormat: Text.PlainText
                                                            text: slot.modelData.app
                                                            color: Theme.swLabel
                                                            font.family: Theme.fUi
                                                            font.pixelSize: Theme.tMicro
                                                            elide: Text.ElideRight
                                                        }
                                                    }
                                                }

                                                // close: no question for one window, like the title-bar x
                                                Rectangle {
                                                    id: closeBtn
                                                    anchors.top: parent.top
                                                    anchors.right: parent.right
                                                    anchors.margins: Theme.s3
                                                    width: 24; height: 24
                                                    radius: 12
                                                    z: 5
                                                    visible: !slot.modelData.group && (wcHov.hovered || (colItem.kbHere && root.kbRow === slot.index))
                                                    color: closeHov.hovered ? Theme.soften(root.magmaPrimary, 0.55)
                                                                            : Theme.soften(Theme.void_, 0.70)
                                                    Text {
                                                        renderType: Theme.textCrisp
                                                        anchors.centerIn: parent
                                                        text: "✕"
                                                        color: Theme.swText
                                                        font.family: Theme.fUi
                                                        font.pixelSize: Theme.tCaption
                                                    }
                                                    HoverHandler { id: closeHov; cursorShape: Qt.PointingHandCursor }
                                                    KitTip { mx: Theme.mx; hovered: closeHov.hovered; text: qsTr("Close window"); alignEnd: true }
                                                    TapHandler {
                                                        onTapped: root.closeClient(slot.modelData)
                                                    }
                                                }

                                                FocusRing { active: Theme.mxBleed && colItem.kbHere && root.kbRow === slot.index; anchors.fill: parent; z: 6; radius: Theme.rPlate }      // T-0218: the keyboard's place, the one white ring
                                                HoverHandler { id: wcHov; cursorShape: Qt.PointingHandCursor }
                                                TapHandler {
                                                    id: rfTap1
                                                    acceptedButtons: Qt.LeftButton
                                                    onTapped: root.focusClient(slot.modelData)
                                                }
                                                TapHandler {
                                                    acceptedButtons: Qt.MiddleButton
                                                    onTapped: root.closeClient(slot.modelData)
                                                }
                                                TapHandler {
                                                    acceptedButtons: Qt.RightButton
                                                    onTapped: function (pt) {
                                                        var gp = wcard.mapToItem(null, pt.position.x, pt.position.y)
                                                        Menu.openAtPointer(root.cardMenu(slot.modelData),
                                                                           root.screen, slot.modelData.title,
                                                                           gp.x, gp.y)
                                                    }
                                                }
                                                DragHandler {
                                                    id: wcDrag
                                                    target: wcard
                                                    acceptedButtons: Qt.LeftButton
                                                    // a click must stay a click
                                                    dragThreshold: 14
                                                    onActiveChanged: {
                                                        if (!active) {
                                                            wcard.Drag.drop()
                                                            wcard.x = 0
                                                            wcard.y = 0
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Cards being dragged live here so no column clips them.
        Item { id: dragLayer; anchors.fill: parent; z: 100 }
    }

    readonly property int tvCardH: 132
    readonly property color iceFocus: Theme.swLit0
    readonly property color iceHover: Theme.swLit5
    readonly property color magmaPrimary: Theme.swLit0

    // Digit keys jump; Escape closes (FocusGrab also clears on outside click).
    Shortcut {
        sequences: ["Escape"]
        enabled: root.visible
        onActivated: Bus.taskViewOpen = false
    }
    // Arrows + Enter + Delete: the header promises them.
    Shortcut { sequences: ["Left"];  enabled: root.visible; onActivated: root.kbMove(-1, 0) }
    Shortcut { sequences: ["Right"]; enabled: root.visible; onActivated: root.kbMove(1, 0) }
    Shortcut { sequences: ["Up"];    enabled: root.visible; onActivated: root.kbMove(0, -1) }
    Shortcut { sequences: ["Down"];  enabled: root.visible; onActivated: root.kbMove(0, 1) }
    Shortcut { sequences: ["Return", "Enter"]; enabled: root.visible; onActivated: root.kbActivate() }
    Shortcut { sequences: ["Delete"]; enabled: root.visible; onActivated: root.kbClose() }
    // ⚠ The delegate is an `Item` wrapping the Shortcut, not the Shortcut
    // itself. A `Repeater` can only instantiate Items — with a bare `Shortcut`
    // it logged "Delegate must be of Item type" and created NONE of them, so
    // the "digit to jump" the header advertises has never once worked. It is
    // the same class of defect as the `readonly property` that took `Bar.qml`
    // out entirely: a warning in a log nobody reads, and a feature that is
    // simply absent.
    Repeater {
        model: 10
        delegate: Item {
            id: jump
            required property int index
            Shortcut {
                sequences: [String((jump.index + 1) % 10)]
                enabled: root.visible
                onActivated: root.go(jump.index + 1)
            }
        }
    }
}
