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
    // Naming a desktop needs the keyboard on THIS surface whatever the compositor's grab does (Q-033).
    WlrLayershell.keyboardFocus: root.renaming !== 0 ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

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
    // The desktops come from Desktops.qml (Q-033): the ones you made and named, plus any that hold windows.
    readonly property var desks: {
        var out = []
        for (var i = 0; i < Desktops.shown.length; i++) {
            var id = Desktops.shown[i]
            out.push({ id: id, windows: Desktops.counts[id] || 0, name: Desktops.label(id) })
        }
        return out
    }
    property int renaming: 0

    function refresh() {
        activeProc.running = false
        activeProc.running = true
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
            out.push({ id: d.id, name: d.name, numbered: String(d.id), windows: ws, parked: false, add: false })
        }
        var parked = []
        for (k = 0; k < root.clients.length; k++)
            if (root.clients[k].ws < 0)
                parked.push(root.clients[k])
        if (parked.length)
            out.push({ id: -1, name: qsTr("Min"), numbered: "", windows: parked, parked: true, add: false })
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
                out.push({ id: w.ws, name: Desktops.label(w.ws), numbered: String(w.ws), windows: more, parked: false, add: false })
            }
        }
        if (Desktops.canAdd)
            out.push({ id: -2, name: qsTr("New desktop"), numbered: "", windows: [], parked: false, add: true })
        return out
    }

    // ── desktop actions (Q-033): add, rename, reorder, remove ──
    function addDesktop() { Desktops.add(); Bus.taskViewOpen = false }
    function beginRename(id) { root.renaming = id }
    function endRename(id, text) {
        if (root.renaming !== id) return
        root.renaming = 0
        Desktops.rename(id, text)
    }
    function deskMenu(c) {
        var n = Desktops.shown.length
        var i = Desktops.shown.indexOf(c.id)
        return [
            { label: qsTr("Go to this desktop"), action: function () { root.go(c.id) } },
            { label: qsTr("Rename"), action: function () { root.beginRename(c.id) } },
            { separator: true },
            { label: qsTr("Move left"), enabled: i > 0, action: function () { Desktops.move(c.id, -1); refetch.restart() } },
            { label: qsTr("Move right"), enabled: i >= 0 && i < n - 1, action: function () { Desktops.move(c.id, 1); refetch.restart() } },
            { separator: true },
            { label: qsTr("Remove desktop"),
              danger: true, confirm: false, why: "closes-window", enabled: n > 1,
              action: function () { Desktops.remove(c.id); refetch.restart() } }
        ]
    }

    // ── actions (always addressed to ONE window by its address) ─────────
    function focusClient(c) {
        if (!c)
            return
        if (c.ws < 0)       // parked: bring it back to the desktop you are on
            HyprCompat.dispatch("movetoworkspacesilent " + root.activeId + ",address:" + c.address)
        HyprCompat.dispatch("focuswindow address:" + c.address)
        Bus.taskViewOpen = false
    }
    function closeClient(c) {
        if (!c)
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
        var rows = [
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
            if (c.add) { root.addDesktop(); return }
            root.go(c.id)
        } else {
            root.focusClient(c.windows[root.kbRow])
        }
    }
    function kbClose() {
        var cs = root.cols
        if (cs.length && root.kbRow >= 0)
            root.closeClient(cs[root.kbCol].windows[root.kbRow])
        else if (cs.length && cs[root.kbCol].id > 0 && !cs[root.kbCol].parked) {
            Desktops.remove(cs[root.kbCol].id)      // Delete on a desktop tile: it goes, its windows move on
            refetch.restart()
        }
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
    Pane {
        id: card
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 0
        width: Math.min(1280, parent.width - Theme.s10 * 2)
        height: Math.min(520, parent.height - Theme.s10 * 3)
        elevation: 2
        // TRK-3651 — no outer glow at rest; see Pane.qml.
        bloomAtRest: false
        // TRK-3370 — the widgets' stack, hand-carried because of the mixed
        // corner radii (SetSlab is uniform-radius): opaque elevated floor as
        // the Pane's own fill, panelMid paint + swellGround ramp as the two
        // Rectangles below. Arithmetic in SetSlab.qml.
        fill: Theme.elevated
        radiusTL: Theme.r3
        radiusTR: Theme.r3
        radiusBR: Theme.r0
        radiusBL: Theme.r0

        Rectangle {
            anchors.fill: parent
            topLeftRadius: Theme.r3; topRightRadius: Theme.r3
            bottomLeftRadius: Theme.r0; bottomRightRadius: Theme.r0
            color: Theme.panelMid
        }
        Rectangle {
            anchors.fill: parent
            topLeftRadius: Theme.r3; topRightRadius: Theme.r3
            bottomLeftRadius: Theme.r0; bottomRightRadius: Theme.r0
            gradient: Gradient {
                GradientStop { position: 0.00; color: Theme.swellGroundTop }
                GradientStop { position: 0.50; color: Theme.swellGroundMid }
                GradientStop { position: 1.00; color: Theme.swellGroundFoot }
            }
        }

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
        GlassEdge {
            // TRK-3653 - page-scale floating pane, SidePanel's rung.
            // It had no `edging`, so it took the component default while
            // the rest of the build had moved off it. Found by
            // docs/proof/audit-0901/glass-consistency.py, not by eye.
            edging: 0.85
            anchors.fill: parent
            radiusTL: Theme.r3
            radiusTR: Theme.r3
            // TRK-3370: body 0 — the slab stack above already carries the
            // ground; a GlassEdge body on top of it is the WIP-259 "dark
            // card on a dark card" failure.
            body: 0
            wash: 0
        }
        // The living border (owner ruling 2026-08-09) — see ReactiveEdge.qml.
        ReactiveEdge {
            // TRK-3649 - no resting outer halo. This pane floats over the
            // desktop, so the always-on 8 px band outside its edge read as a
            // second edge - the widgets never drew it. The beat bloom stays.
            haloAtRest: false
            radiusTL: Theme.r3
            radiusTR: Theme.r3
            radiusBR: Theme.r0
            radiusBL: Theme.r0
        }
        // The mirror rim — Launcher.qml § the mirror rim carries the ruling
        // (2026-08-14, "complete … system wide"). Page weight.
        MirrorEdge {
            radiusTL: Theme.r3; radiusTR: Theme.r3
            radiusBR: Theme.r0; radiusBL: Theme.r0
            depth: 20
            strength: 1.0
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
            border.color: Theme.soften(Theme.lookSeam, 0.45)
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
                Text {
                    renderType: Theme.textCrisp
                    id: tvTitle
                    text: qsTr("TASK VIEW")
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.letterSpacing: Theme.trackMicro
                    font.weight: Font.DemiBold
                    color: Theme.textMuted
                }
                Item { width: parent.width - tvTitle.width - tvHelp.width; height: 1 }
                Text {
                    renderType: Theme.textCrisp
                    id: tvHelp
                    text: qsTr("Arrows to move · Enter to open · Del closes a window · drag a window to another desktop · right-click or double-click a desktop to rename, reorder or remove it · Esc to close")
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    color: Theme.textDim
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
                                visible: drop.containsDrag
                            }

                            TaskFace {
                                id: desk
                                width: parent.width
                                height: 72
                                // while the name field is open the badge steps aside (it showed through the field)
                                reading: colItem.modelData.add ? "+" : (root.renaming === colItem.modelData.id ? "" : colItem.modelData.name)
                                caption: colItem.modelData.add ? qsTr("New desktop")
                                         : root.renaming === colItem.modelData.id ? ""
                                         : colItem.modelData.windows.length === 0
                                         ? qsTr("empty")
                                         : (colItem.modelData.windows.length
                                            + (colItem.modelData.windows.length === 1 ? qsTr(" window") : qsTr(" windows")))
                                selected: colItem.modelData.id === root.activeId
                                         || (colItem.kbHere && root.kbRow < 0)
                                onActivated: {
                                    if (colItem.modelData.add)
                                        root.addDesktop()
                                    else if (!colItem.modelData.parked)
                                        root.go(colItem.modelData.id)
                                }

                                // right-click: rename / move / remove. Double-click: rename.
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    enabled: !colItem.modelData.parked && !colItem.modelData.add
                                    onTapped: function (pt) {
                                        var gp = desk.mapToItem(null, pt.position.x, pt.position.y)
                                        Menu.openAtPointer(root.deskMenu(colItem.modelData), root.screen,
                                                           colItem.modelData.name === String(colItem.modelData.id)
                                                               ? qsTr("Desktop %1").arg(colItem.modelData.id) : colItem.modelData.name,
                                                           gp.x, gp.y)
                                    }
                                }
                                TapHandler {
                                    acceptedButtons: Qt.LeftButton
                                    enabled: !colItem.modelData.parked && !colItem.modelData.add
                                    onDoubleTapped: root.beginRename(colItem.modelData.id)
                                }

                                // the name field, in place
                                Rectangle {
                                    id: renameBox
                                    visible: root.renaming === colItem.modelData.id
                                    anchors.centerIn: parent
                                    width: parent.width - Theme.s5 * 2
                                    height: 36
                                    radius: 18
                                    z: 10
                                    color: Theme.soften(Theme.void_, 0.94)     // solid enough that nothing shows through
                                    border.width: Theme.focusW        // the focus ring width (2, 3 in high contrast): it is the focused field
                                    border.color: root.iceFocus
                                    Text {
                                        renderType: Theme.textCrisp
                                        anchors.centerIn: parent
                                        visible: renameIn.text.length === 0
                                        text: qsTr("Name this desktop")
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tBody
                                        color: Theme.textMuted
                                    }
                                    TextInput {
                                        id: renameIn
                                        renderType: Theme.textCrisp
                                        anchors.fill: parent
                                        anchors.leftMargin: Theme.s4; anchors.rightMargin: Theme.s4
                                        verticalAlignment: TextInput.AlignVCenter
                                        horizontalAlignment: TextInput.AlignHCenter
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tBody
                                        color: Theme.text
                                        selectionColor: Theme.soften(root.iceFocus, 0.5)
                                        maximumLength: 24
                                        clip: true
                                        Accessible.name: qsTr("Desktop name")
                                        onAccepted: root.endRename(colItem.modelData.id, text)
                                        Keys.onEscapePressed: root.renaming = 0
                                        onActiveFocusChanged: if (!activeFocus) root.endRename(colItem.modelData.id, text)
                                    }
                                    onVisibleChanged: if (visible) {
                                        var cur = Desktops.names[String(colItem.modelData.id)]
                                        renameIn.text = cur ? String(cur) : ""
                                        renameIn.forceActiveFocus()
                                        renameIn.selectAll()
                                    }
                                }
                            }

                            Flickable {
                                id: cardScroll
                                anchors.top: desk.bottom
                                anchors.topMargin: Theme.s3
                                anchors.bottom: parent.bottom
                                width: parent.width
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

                                            Rectangle {
                                                id: wcard
                                                property var client: slot.modelData
                                                width: slot.width
                                                height: slot.height
                                                radius: 12
                                                color: Theme.soften(root.iceHover, wcHov.hovered ? 0.14 : 0.07)
                                                border.width: (colItem.kbHere && root.kbRow === slot.index) ? 2 : 1
                                                border.color: (colItem.kbHere && root.kbRow === slot.index)
                                                              ? Theme.soften(Theme.copper, 0.9) : Theme.soften(Theme.lookSeam, 0.8)     // copper weave: the keyboard-focused window card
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
                                                    readonly property var topl: root.thumbsOn && Bus.taskViewOpen
                                                                                ? root.toplFor(slot.modelData.address) : null
                                                    property bool has: false
                                                    Image {
                                                        anchors.centerIn: parent
                                                        visible: !thumb.has
                                                        width: 40; height: 40
                                                        sourceSize: Theme.iconTex(40)
                                                        source: Quickshell.iconPath(slot.modelData.icon, "application-x-executable")
                                                        fillMode: Image.PreserveAspectFit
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
                                                }
                                                Row {
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.margins: Theme.s3
                                                    spacing: Theme.s3
                                                    Image {
                                                        width: 20; height: 20
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        sourceSize: Theme.iconTex(20)
                                                        source: Quickshell.iconPath(slot.modelData.icon, "application-x-executable")
                                                        fillMode: Image.PreserveAspectFit
                                                    }
                                                    Column {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: parent.width - 20 - Theme.s3
                                                        Text {
                                                            renderType: Theme.textCrisp
                                                            width: parent.width
                                                            text: slot.modelData.title
                                                            color: Theme.text
                                                            font.family: Theme.fUi
                                                            font.pixelSize: Theme.tCaption
                                                            elide: Text.ElideRight
                                                        }
                                                        Text {
                                                            renderType: Theme.textCrisp
                                                            width: parent.width
                                                            text: slot.modelData.app
                                                            color: Theme.textDim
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
                                                    visible: wcHov.hovered || (colItem.kbHere && root.kbRow === slot.index)
                                                    color: closeHov.hovered ? Theme.soften(root.magmaPrimary, 0.55)
                                                                            : Theme.soften(Theme.void_, 0.70)
                                                    Text {
                                                        renderType: Theme.textCrisp
                                                        anchors.centerIn: parent
                                                        text: "✕"
                                                        color: Theme.text
                                                        font.family: Theme.fUi
                                                        font.pixelSize: Theme.tCaption
                                                    }
                                                    HoverHandler { id: closeHov; cursorShape: Qt.PointingHandCursor }
                                                    KitTip { hovered: closeHov.hovered; text: qsTr("Close window"); alignEnd: true }
                                                    TapHandler {
                                                        onTapped: root.closeClient(slot.modelData)
                                                    }
                                                }

                                                HoverHandler { id: wcHov; cursorShape: Qt.PointingHandCursor }
                                                TapHandler {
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
    readonly property color iceFocus: Theme.stateLayer[0]
    readonly property color iceHover: Theme.stateLayer[5]
    readonly property color magmaPrimary: Theme.paintLayers.magma[5]

    // Digit keys jump; Escape closes (FocusGrab also clears on outside click).
    Shortcut {
        sequences: ["Escape"]
        enabled: root.visible && root.renaming === 0
        onActivated: Bus.taskViewOpen = false
    }
    // Arrows + Enter + Delete: the header promises them.
    Shortcut { sequences: ["Left"];  enabled: root.visible && root.renaming === 0; onActivated: root.kbMove(-1, 0) }
    Shortcut { sequences: ["Right"]; enabled: root.visible && root.renaming === 0; onActivated: root.kbMove(1, 0) }
    Shortcut { sequences: ["Up"];    enabled: root.visible && root.renaming === 0; onActivated: root.kbMove(0, -1) }
    Shortcut { sequences: ["Down"];  enabled: root.visible && root.renaming === 0; onActivated: root.kbMove(0, 1) }
    Shortcut { sequences: ["Return", "Enter"]; enabled: root.visible && root.renaming === 0; onActivated: root.kbActivate() }
    Shortcut { sequences: ["Delete"]; enabled: root.visible && root.renaming === 0; onActivated: root.kbClose() }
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
                enabled: root.visible && root.renaming === 0
                onActivated: root.go(jump.index + 1)
            }
        }
    }

    // Q-037: `qs ipc call taskview state | key <name> | remove <id>`: the cursor and the same functions the keyboard
    // calls, so a script can walk Task View (keys do not reach a layer window of the nested test compositor).
    // The desktops themselves are Desktops.qml (Q-033; `qs ipc call desktops ...`); `remove` goes through it.
    IpcHandler {
        target: "taskview"
        function state(): string {
            return JSON.stringify({ open: Bus.taskViewOpen, active: root.activeId, col: root.kbCol, row: root.kbRow,
                                    desks: root.cols.map(function (c) { return (c.add === true ? "+" : "") + c.id + ":" + (c.windows ? c.windows.length : 0); }) });
        }
        function key(name: string): string {
            if (!Bus.taskViewOpen) return "closed";
            if (name === "Left") root.kbMove(-1, 0);
            else if (name === "Right") root.kbMove(1, 0);
            else if (name === "Up") root.kbMove(0, -1);
            else if (name === "Down") root.kbMove(0, 1);
            else if (name === "Delete") root.kbClose();
            else if (name === "Enter") root.kbActivate();
            else return "unknown key: " + name;
            return state();
        }
        function remove(id: int): string { return (Desktops.remove(id) ? "removed " : "refused ") + state(); }
    }
}
